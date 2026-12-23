import XCTest
@testable import CokacRemoteViewer

final class SingleInstanceTests: XCTestCase {
    func testOneOwnerPerDataDirectoryAndNextLaunchCanTakeOver() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("viewer-lock-\(UUID())")
        var owner = try SingleInstance.acquire(in: directory)
        XCTAssertNotNil(owner)
        XCTAssertNil(try SingleInstance.acquire(in: directory))
        owner = nil
        XCTAssertNotNil(try SingleInstance.acquire(in: directory))
    }
}
