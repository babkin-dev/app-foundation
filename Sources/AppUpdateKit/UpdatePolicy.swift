import Foundation

/// The feed adapter authenticates and validates assets. Sparkle verifies the download.
public enum UpdatePolicy {
    public enum Event: String, Sendable { case updateHeld, backupFailed }
    @MainActor public static var onEvent: (Event) -> Void = { _ in }

    public static let interval: TimeInterval = 15 * 60

    private static let preference = "AppUpdateKit.automaticChecks"

    public static func automatic(legacy: @autoclosure () -> Bool, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: preference) as? Bool ?? legacy()
    }

    public static func saveAutomatic(_ enabled: Bool, legacyKey: String = "SUEnableAutomaticChecks",
                                     defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: preference)
        defaults.set(enabled, forKey: legacyKey)
    }

    /// Only this process defers Sparkle's timer to the app. The rollback build sees the saved preference.
    public static func useAppScheduler(automatic: Bool, defaults: UserDefaults = .standard) {
        saveAutomatic(automatic, defaults: defaults)
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["SUEnableAutomaticChecks"] = false
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    public static func due(last: Date?, now: Date = .now, interval: TimeInterval = interval) -> Bool {
        guard let last else { return true }
        return last > now || now.timeIntervalSince(last) >= interval
    }

    public static func allowsCheck(manual: Bool, automatic: Bool, pending: Bool, busy: Bool,
                                   online: Bool, conserving: Bool) -> Bool {
        !pending && (manual || (automatic && !busy && online && !conserving))
    }

    @MainActor public static func waitUntilIdle(_ busy: () -> Bool) async throws {
        if busy() { onEvent(.updateHeld) }
        while busy() { try await Task.sleep(for: .seconds(1)) }
        try Task.checkCancellation()
    }

    /// Check again after the copy because a recording can start during a large backup.
    @MainActor public static func prepare(app: URL, folder: URL, name: String, stale: [String] = [],
                                          busy: () -> Bool) async throws {
        try await waitUntilIdle(busy)
        do {
            try await Task.detached(priority: .utility) {
                try PreviousCopy.keep(app, in: folder, named: name, removing: stale)
            }.value
        } catch {
            onEvent(.backupFailed)
            throw error
        }
        try await waitUntilIdle(busy)
    }
}

/// Sparkle asks its delegate before starting a check, including those initiated by its own timer.
/// Keep the user's preference intact for rollback while only admitting app-scheduled checks.
@MainActor public final class UpdateCheckGate {
    private var deadline: ContinuousClock.Instant?
    public init() {}

    public func request(_ check: () -> Void) {
        // Sparkle can consult the delegate on a later main-actor turn.
        deadline = .now.advanced(by: .seconds(10))
        check()
    }

    public func admit() throws {
        defer { deadline = nil }
        guard let deadline, deadline >= .now else { throw CancellationError() }
    }
}
