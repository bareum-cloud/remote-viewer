import XCTest
@testable import CokacRemoteViewer

final class StringsTests: XCTestCase {
    func testUsesFirstSupportedSystemLanguage() {
        XCTAssertTrue(Strings.usesKorean(["ko-KR", "en-US"]))
        XCTAssertTrue(Strings.usesKorean(["fr-FR", "ko-KR"]))
        XCTAssertFalse(Strings.usesKorean(["en-US", "ko-KR"]))
        XCTAssertFalse(Strings.usesKorean(["de-DE"]))
    }

    func testBothLoginTranslationsAndAboutAttribution() throws {
        let korean = Strings.loginHelp(serverName: "Mac", korean: true)
        let english = Strings.loginHelp(serverName: "Mac", korean: false)
        XCTAssertEqual(korean["edit"], "서버 수정")
        XCTAssertEqual(english["edit"], "Edit Server")
        XCTAssertTrue(try XCTUnwrap(korean["detail"]).contains("/t/"))
        XCTAssertTrue(try XCTUnwrap(english["detail"]).contains("Access Key"))
        XCTAssertTrue(try XCTUnwrap(english["title"]).contains("Mac"))
        XCTAssertTrue(Strings.upstreamCredit.contains("CokacRemote Viewer 1.0.10"))
    }
}
