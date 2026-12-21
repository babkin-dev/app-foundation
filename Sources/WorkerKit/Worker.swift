import Foundation

/// Missing activity and health are unsafe for replacement.
public struct WorkerReport: Equatable, Sendable {
    public enum Activity: String, Codable, Sendable { case idle, busy, unknown }
    public let id: String
    public let product: String
    public let platform: String
    public let version: String
    public let build: UInt64
    public let protocolVersion: UInt16
    public let activity: Activity
    public let healthy: Bool
    public let observedAt: Date

    /// The controller timestamps the response. A worker clock cannot extend the freshness window.
    public init(receiving data: Data, at receipt: Date = .now) throws {
        struct Payload: Decodable {
            let id, product, platform, version: String
            let build: UInt64
            let protocolVersion: UInt16
            let activity: String?
            let healthy: Bool?
        }
        let value = try JSONDecoder().decode(Payload.self, from: data)
        self.init(id: value.id, product: value.product, platform: value.platform, version: value.version,
                  build: value.build, protocolVersion: value.protocolVersion,
                  activity: value.activity.flatMap(Activity.init(rawValue:)) ?? .unknown,
                  healthy: value.healthy ?? false, observedAt: receipt)
    }

    public init(id: String, product: String, platform: String, version: String, build: UInt64,
                protocolVersion: UInt16, activity: Activity, healthy: Bool, observedAt: Date) {
        self.id = id
        self.product = product
        self.platform = platform
        self.version = version
        self.build = build
        self.protocolVersion = protocolVersion
        self.activity = activity
        self.healthy = healthy
        self.observedAt = observedAt
    }
}

public enum InstallDecision: String, Equatable, Sendable {
    case incompatible, offline, current, newerInstalled, waiting, ready
}

public struct WorkerTarget: Sendable {
    public let product: String
    public let platform: String
    public let build: UInt64
    public let protocols: ClosedRange<UInt16>

    public init(product: String, platform: String, build: UInt64, protocols: ClosedRange<UInt16>) {
        self.product = product
        self.platform = platform
        self.build = build
        self.protocols = protocols
    }

    /// This is scheduling advice. The worker must verify the package and recheck activity at activation.
    public func decision(for report: WorkerReport?, now: Date = .now, freshness: TimeInterval = 60) -> InstallDecision {
        guard let report, !report.id.isEmpty, freshness.isFinite, freshness > 0,
              (0...freshness).contains(now.timeIntervalSince(report.observedAt)) else { return .offline }
        guard !product.isEmpty, !platform.isEmpty, product == report.product, platform == report.platform,
              protocols.contains(report.protocolVersion), report.protocolVersion > 0 else { return .incompatible }
        if report.build > build { return .newerInstalled }
        if report.build == build { return .current }
        return report.healthy && report.activity == .idle ? .ready : .waiting
    }
}
