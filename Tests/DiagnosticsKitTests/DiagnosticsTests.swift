import XCTest
import DiagnosticsKit

final class DiagnosticsTests: XCTestCase {
    func testReportIsLocalAndBounded() {
        enum Signal: String { case suspended, other }
        let log = Diagnostics()
        log.observe(Signal.suspended)
        log.observe(Signal.other)
        XCTAssertTrue(log.report().contains("suspended: 1"))
        XCTAssertFalse(log.report().contains("other"))
        for _ in 0..<100 { log.record(.requestFailed) }
        XCTAssertTrue(log.report().contains("requestFailed: 100"))
        XCTAssertFalse(log.report().contains("https://"))
    }
}
