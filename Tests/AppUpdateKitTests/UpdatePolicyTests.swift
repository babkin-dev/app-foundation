import XCTest
import AppUpdateKit

final class UpdatePolicyTests: XCTestCase {
    func testUpdateCheck() {
        for manual in [true, false] {
            XCTAssertFalse(UpdatePolicy.allowsCheck(manual: manual, automatic: true, pending: true, busy: false, online: true, conserving: false))
            XCTAssertEqual(UpdatePolicy.allowsCheck(manual: manual, automatic: false, pending: false, busy: true, online: false, conserving: true), manual)
        }
        let now = Date()
        XCTAssertTrue(UpdatePolicy.due(last: now.addingTimeInterval(-900), now: now))
        XCTAssertFalse(UpdatePolicy.due(last: now.addingTimeInterval(-899), now: now))
    }

    @MainActor func testWorkStartingDuringBackupBlocksRelaunch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appending(path: "test.app")
        let previous = folder.appending(path: "backup/test.previous")
        try Data([1]).write(to: app)
        let task = Task {
            try await UpdatePolicy.prepare(app: app, folder: previous.deletingLastPathComponent(), name: "test.previous",
                                           busy: { FileManager.default.fileExists(atPath: previous.path) })
        }
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: previous.path) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(try Data(contentsOf: previous), Data([1]))
        task.cancel()
        do { try await task.value; XCTFail("An active job must hold relaunch") }
        catch is CancellationError {}
    }

    @MainActor func testOnlyAnExplicitRequestCanStartOneCheck() {
        let gate = UpdateCheckGate()
        XCTAssertThrowsError(try gate.admit())
        gate.request {
            do { try gate.admit() } catch { XCTFail("Requested check refused") }
            do { try gate.admit(); XCTFail("Duplicate admitted") } catch {}
        }
        XCTAssertThrowsError(try gate.admit())
    }

    func testSchedulingDoesNotDisableRollbackChecks() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer {
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
            defaults.removePersistentDomain(forName: name)
        }
        UpdatePolicy.useAppScheduler(automatic: true, defaults: defaults)
        XCTAssertFalse(defaults.bool(forKey: "SUEnableAutomaticChecks"))
        XCTAssertEqual(defaults.persistentDomain(forName: name)?["SUEnableAutomaticChecks"] as? Bool, true)
    }

    func testPreferenceMigrationHonoursOptOut() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertFalse(UpdatePolicy.automatic(legacy: false, defaults: defaults))
        UpdatePolicy.saveAutomatic(false, defaults: defaults)
        XCTAssertFalse(UpdatePolicy.automatic(legacy: true, defaults: defaults))
        XCTAssertEqual(defaults.object(forKey: "SUEnableAutomaticChecks") as? Bool, false)
        UpdatePolicy.saveAutomatic(true, legacyKey: "example.automaticChecks", defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: "example.automaticChecks"))
    }
}
