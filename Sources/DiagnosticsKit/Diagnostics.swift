import Foundation
import Darwin
#if os(macOS)
import AppKit
#endif

/// Closed categories keep URLs, user data and underlying errors out of support reports.
public final class Diagnostics: @unchecked Sendable {
    public enum Event: String, CaseIterable, Sendable {
        case refresh, suspended, resumed, disconnected, reconnected, requestFailed
        case uploadDeferred, uploadAttempt, evidenceConflict, uploadSaved
        case updateCheck, updateHeld, backupFailed, updateReady, updateFailed
    }

    public static let shared = Diagnostics()
    private let lock = NSLock()
    private var counts: [Event: Int] = [:]
    private var latest: Event?
    public init() {}

    /// Only known event names enter the report, including when an app supplies its own enum.
    public func observe<T: RawRepresentable>(_ event: T) where T.RawValue == String {
        if let known = Event(rawValue: event.rawValue) { record(known) }
    }

    public func record(_ event: Event) {
        lock.withLock {
            counts[event, default: 0] += 1
            latest = event
        }
    }

    public func report() -> String {
        let (totals, last) = lock.withLock { (counts, latest) }
        let process = ProcessInfo.processInfo
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        var usage = rusage()
        var rows = ["\(process.processName) \(version)", process.operatingSystemVersionString,
                    "Low power: \(process.isLowPowerModeEnabled), thermal level: \(process.thermalState.rawValue)"]
        if getrusage(RUSAGE_SELF, &usage) == 0 {
            let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
            rows.append(String(format: "Process CPU seconds: %.2f, peak memory: %ld MiB", cpu, usage.ru_maxrss / 1_048_576))
        }
        rows.append("Latest event: " + (last?.rawValue ?? "none"))
        rows += Event.allCases.map { "\($0.rawValue): \(totals[$0, default: 0])" }
        return rows.joined(separator: "\n")
    }

    #if os(macOS)
    @MainActor public func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report(), forType: .string)
    }
    #endif
}
