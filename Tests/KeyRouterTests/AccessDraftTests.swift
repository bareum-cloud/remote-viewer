import XCTest
@testable import CokacRemoteViewer

final class AccessDraftTests: XCTestCase {
    func testBoundAndTypedValues() throws {
        let a = "https://example.org/", b = "https://example.org:444/"
        var draft = AccessDraft()
        draft.fill("sample", origin: a)
        XCTAssertEqual(draft.display(at: b), "")
        XCTAssertEqual(try draft.change(at: b), .keep)
        XCTAssertTrue(draft.display(at: a) == "sample")
        XCTAssertEqual(try draft.change(at: a), .replace("sample"))
        draft.fill("sample", origin: a, stored: true)
        XCTAssertEqual(try draft.change(at: a), .keep)
        XCTAssertEqual(try draft.change(at: b), .keep)
        draft.edit("sample")
        XCTAssertEqual(try draft.change(at: b), .replace("sample"))
        XCTAssertEqual(try draft.change(at: a), .replace("sample"))
        draft.edit("invalid/value")
        XCTAssertThrowsError(try draft.change(at: a))
    }
}
