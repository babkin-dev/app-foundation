import XCTest
import WorkerKit

final class WorkerTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 123456)
    let target = WorkerTarget(product: "example", platform: "mac", build: 5, protocols: 1...2)
    func report(_ activity: WorkerReport.Activity = .idle, age: Double = 0, healthy: Bool = true,
                build: UInt64 = 4, product: String = "example", proto: UInt16 = 1) -> WorkerReport {
        WorkerReport(id: "one", product: product, platform: "mac", version: "1.0.0",
                     build: build, protocolVersion: proto, activity: activity, healthy: healthy,
                     observedAt: now.addingTimeInterval(-age))
    }
    func testNewWorkerUsesLocalReceiptTimeAndWaits() throws {
        let body = #"{"id":"one","product":"example","platform":"mac","version":"1.0.0","build":3,"protocolVersion":1,"activity":"finishing","observedAt":999999999}"#
        let received = try WorkerReport(receiving: Data(body.utf8), at: now)
        XCTAssertEqual(received.observedAt, now)
        XCTAssertEqual(received.activity, .unknown)
        XCTAssertFalse(received.healthy)
        XCTAssertEqual(target.decision(for: received, now: now), .waiting)
    }
    func testDeferWhenUncertain() {
        for value in [nil, report(age: 61), report(age: -1)] {
            XCTAssertEqual(target.decision(for: value, now: now), .offline)
        }
        for value in [report(.busy), report(.unknown), report(healthy: false)] {
            XCTAssertEqual(target.decision(for: value, now: now), .waiting)
        }
    }
    func testOnlyCompatibleForwardUpdates() {
        XCTAssertEqual(target.decision(for: report(), now: now), .ready)
        XCTAssertEqual(target.decision(for: report(product: "other"), now: now), .incompatible)
        XCTAssertEqual(target.decision(for: report(proto: 3), now: now), .incompatible)
        XCTAssertEqual(target.decision(for: report(build: 5), now: now), .current)
        XCTAssertEqual(target.decision(for: report(build: 6), now: now), .newerInstalled)
    }
}
