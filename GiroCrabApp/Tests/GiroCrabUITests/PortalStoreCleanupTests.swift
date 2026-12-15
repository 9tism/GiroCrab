// test: serial-defaults
import XCTest
@testable import GiroCrabUI

@MainActor
final class PortalStoreCleanupTests: XCTestCase {
    /// Ids that are no UUIDs skip WebKit (not usable in a test process) but go through the same list handling.
    /// Two cleanups at once (unlock + deletion) must neither crash nor leave listed stores (#3210).
    func testConcurrentCleanupsEmptyTheList() async throws {
        let model = AppModel(options: LaunchOptions(arguments: ["--demo-seed"], environment: [:]))
        let key = AppModel.removedPortalStoresKey
        let ids = (0..<3).map { "not-a-store-\($0)" }.joined(separator: "\n")
        _ = try await model.vaultOffMain { try $0.setSetting(key: key, value: ids) }

        async let first: Void = model.removeDeletedPortalStores()
        async let second: Void = model.removeDeletedPortalStores()
        _ = await (first, second)

        let left = (try await model.vaultOffMain { try $0.getSetting(key: key) }) ?? nil
        XCTAssertTrue((left ?? "").isEmpty)
    }
}
