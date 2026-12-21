import Foundation
import Network
#if os(macOS)
import AppKit
#endif

/// Only discretionary reads use this policy. Capture, local writes and monitoring have independent deadlines.
public struct RuntimeConditions: Sendable, Equatable {
    public var online: Bool
    public var conserving: Bool
    public init(online: Bool = true, conserving: Bool = false) {
        self.online = online
        self.conserving = conserving
    }

    public func delay(for base: Duration, failures: Int = 0) -> Duration {
        let minimum: Duration = !online ? .seconds(120) : conserving ? .seconds(60) : .zero
        let factor = 1 << min(5, max(0, failures))
        return max(minimum, base, min(.seconds(300), base * factor))
    }
}

@MainActor public final class AppRuntime {
    public enum Event: String, Sendable { case suspended, resumed, refresh, reconnected, disconnected }
    @MainActor public static var onEvent: (Event) -> Void = { _ in }

    public static let shared = AppRuntime()
    nonisolated public static let page: Duration = .seconds(15)
    private let monitor = NWPathMonitor()
    private var online = true
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var activation = 0
    public var conditions: RuntimeConditions {
        let process = ProcessInfo.processInfo
        return RuntimeConditions(online: online, conserving: process.isLowPowerModeEnabled || process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
    }

    public var visible: Bool {
        #if os(macOS)
        guard let app = NSApp, !app.isHidden else { return false }
        return app.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) && $0.level == .normal }
        #else
        return true // The scene's task owns cancellation on iOS.
        #endif
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status != .unsatisfied
            Task { @MainActor in
                guard let self, connected != self.online else { return }
                self.online = connected
                Self.onEvent(connected ? .reconnected : .disconnected)
                self.wake(activate: connected)
            }
        }
        monitor.start(queue: DispatchQueue(label: "AppRuntime.path", qos: .utility))
        observe(.NSProcessInfoPowerStateDidChange)
        observe(ProcessInfo.thermalStateDidChangeNotification)
        #if os(macOS)
        observe(NSApplication.didBecomeActiveNotification, activate: true)
        observe(NSWindow.didChangeOcclusionStateNotification)
        observe(NSApplication.didUnhideNotification)
        observe(NSApplication.didHideNotification)
        observe(NSWorkspace.didWakeNotification, center: NSWorkspace.shared.notificationCenter, activate: true)
        #endif
    }

    private func observe(_ name: Notification.Name, center: NotificationCenter = .default, activate: Bool = false) {
        _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.wake(activate: activate) }
        }
    }

    public func reconsider(activate: Bool = false) { wake(activate: activate) }

    private func wake(activate: Bool) {
        if activate { activation &+= 1 }
        for continuation in listeners.values { continuation.yield() }
    }

    private func wait(_ duration: Duration?) async {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        let alarm = duration.map { delay in
            Task {
                do { try await Task.sleep(for: delay, tolerance: .milliseconds(300)) } catch { return }
                continuation.finish()
            }
        }
        defer { alarm?.cancel(); listeners[id] = nil; continuation.finish() }
        for await _ in stream { break }
    }

    public func waitForWindow() async {
        while !Task.isCancelled && !visible { await wait(nil) }
    }

    /// A local or cached first load still works when there is no network route.
    public func poll(every interval: @MainActor () -> Duration = { AppRuntime.page },
                     visible isVisible: (() -> Bool)? = nil,
                     local: Bool = false,
                     failures: () -> Int = { 0 },
                     _ work: @MainActor () async -> Void) async {
        let clock = ContinuousClock()
        var last: ContinuousClock.Instant?
        var observed = activation
        var suspended = false
        while !Task.isCancelled {
            guard isVisible?() ?? visible else {
                if !suspended { Self.onEvent(.suspended) }
                suspended = true
                await wait(nil)
                continue
            }
            if suspended { Self.onEvent(.resumed); suspended = false }
            if let last {
                let elapsed = last.duration(to: clock.now)
                var state = conditions
                if local { state.online = true }
                let delay = observed == activation ? state.delay(for: interval(), failures: failures()) : state.delay(for: .seconds(5))
                if elapsed < delay {
                    await wait(delay - elapsed)
                    continue
                }
            }
            observed = activation
            Self.onEvent(.refresh)
            await work()
            last = clock.now
        }
    }
}
