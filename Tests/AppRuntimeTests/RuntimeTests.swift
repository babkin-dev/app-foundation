import XCTest
import AppRuntime

final class RuntimeTests: XCTestCase {
    func testCadenceAndBoundedRetry() {
        XCTAssertEqual(RuntimeConditions().delay(for: .seconds(15)), .seconds(15))
        XCTAssertEqual(RuntimeConditions(conserving: true).delay(for: .seconds(5)), .seconds(60))
        XCTAssertEqual(RuntimeConditions(online: false).delay(for: .seconds(5)), .seconds(120))
        XCTAssertEqual(RuntimeConditions(online: false).delay(for: .seconds(15)), .seconds(120))
        XCTAssertEqual(RuntimeConditions().delay(for: .seconds(15), failures: 99), .seconds(300))
        XCTAssertEqual(RuntimeConditions(conserving: true).delay(for: .seconds(600)), .seconds(600))
    }

    @MainActor func testHiddenTaskSleepsUntilSignalAndCancels() async throws {
        let runtime = AppRuntime.shared
        var visible = false
        var calls = 0
        let task = Task {
            await runtime.poll(visible: { visible }) { calls += 1 }
        }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(calls, 0)
        visible = true
        runtime.reconsider()
        for _ in 0..<100 where calls == 0 { try await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        await task.value
        XCTAssertEqual(calls, 1)
    }
}
