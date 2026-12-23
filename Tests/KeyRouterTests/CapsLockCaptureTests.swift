import XCTest
@testable import CokacRemoteViewer

final class CapsLockCaptureTests: XCTestCase {
    func testF20UsesSelectedSignalAndEatsRepeatAndRelease() {
        var router = KeyRouter()
        router.languageKey = .lang1
        router.setArmed(true)
        router.capsLockRemapState = .enabled
        let f20: Int64 = 90
        XCTAssertEqual(router.route(.keyDown(keyCode: f20, isRepeat: false), flags: .capsLock)
            .forwards.map(\.entry.code), ["Lang1", "Lang1"])
        XCTAssertEqual(router.route(.media(nxKey: 4, down: true, isRepeat: false), flags: []), .swallow)
        XCTAssertEqual(router.route(.keyDown(keyCode: f20, isRepeat: true), flags: []), .swallow)
        router.setArmed(false)
        router.capsLockRemapState = .disabled
        XCTAssertEqual(router.route(.keyUp(keyCode: f20), flags: []), .swallow)
        XCTAssertEqual(router.route(.keyDown(keyCode: f20, isRepeat: false), flags: []), .pass)
    }

    func testFailedToolLeavesMediaFallbackEnabled() {
        let remap = CapsLockRemap(tool: "/nonexistent/hidutil") { _ in }
        let capture = CapsLockCapture(remap: remap)
        let done = expectation(description: "가짜 도구 실패")
        capture.start { state in
            if state == .disabled { done.fulfill() }
        }
        wait(for: [done], timeout: 2)
        var router = KeyRouter()
        router.setArmed(true)
        XCTAssertEqual(router.route(.media(nxKey: 4, down: true, isRepeat: false), flags: [])
            .forwards.filter { $0.entry.code == "Space" && $0.down }.count, 1)
    }
}
