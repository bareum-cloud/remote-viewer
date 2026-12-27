import XCTest
@testable import CokacRemoteViewer

final class BareumCapsLockTests: XCTestCase {
    private final class Local: BareumLocalCaps {
        var enabled: Bool
        var readable = true
        var writable = true
        var writes: [Bool] = []
        var closed = 0

        init(_ enabled: Bool) { self.enabled = enabled }
        func read() -> Bool? { readable ? enabled : nil }
        func write(_ value: Bool) -> Bool {
            writes.append(value)
            if writable { enabled = value }
            return writable
        }
        func close() { closed += 1 }
    }

    private let down = KeyRouter.Event.media(nxKey: 4, down: true, isRepeat: false)
    private let up = KeyRouter.Event.media(nxKey: 4, down: false, isRepeat: false)
    private var trusted = true
    private var tap = true

    private func arm(_ local: Local) -> KeyCapture {
        trusted = true
        tap = true
        let capture = KeyCapture(simulated: true, secureInput: .init(isOn: { false }),
                                 trusted: { [unowned self] in self.trusted },
                                 simulatedTapEnabled: { [unowned self] in self.tap }, localCaps: local)
        capture.setAppActive(true)
        capture.setViewerFocused(true)
        capture.openScreen()
        capture.setRemoteShowing(true)
        return capture
    }

    func testRestoreEveryExitAndResnapshotOnNextCapture() {
        let exits: [(String, (KeyCapture) -> Void)] = [
            ("앱 전환", { $0.setAppActive(false) }),
            ("초점", { $0.setViewerFocused(false) }),
            ("끊기", { _ = $0.closeScreen() }),
            ("끊김", { _ = $0.stopRemoteInput() }),
            ("해제 단축키", { $0.process(.keyDown(keyCode: 53, isRepeat: false),
                                      flags: [.control, .option, .shift, .command]) }),
            ("탭", { self.tap = false; $0.checkHealth() }),
            ("권한", { self.trusted = false; $0.checkHealth() }),
            ("서버 편집", { $0.beginSuspend("server editor") }),
            ("종료", { $0.shutdown() }),
        ]
        for (name, exit) in exits {
            for initial in [true, false] {
                let local = Local(initial)
                let capture = arm(local)
                capture.capsLockAvailable = true
                XCTAssertTrue(capture.armed, name)
                capture.process(down, flags: [], timestamp: 1)
                capture.process(up, flags: [], timestamp: 2)
                XCTAssertTrue(capture.capsLockOn, name)
                capture.process(down, flags: [], timestamp: 3)
                local.enabled.toggle()
                exit(capture)
                XCTAssertFalse(capture.armed, name)
                XCTAssertFalse(capture.capsLockOn, name)
                XCTAssertEqual(local.writes, [initial], name)
                XCTAssertEqual(local.enabled, initial, name)
                XCTAssertEqual(local.closed, 1, name)
            }
        }

        let local = Local(false)
        let capture = arm(local)
        capture.setViewerFocused(false)
        local.enabled = true
        capture.setViewerFocused(true)
        local.enabled = false
        capture.shutdown()
        XCTAssertEqual(local.writes, [true])
    }

    func testPhysicalToggleDuringPressAfterReleaseAndSecondHold() {
        for initial in [true, false] {
            for mac in [true, false] {
                let local = Local(initial)
                let capture = arm(local)
                capture.capsLockAvailable = mac
                for t in [1.0, 3.0] {
                    local.enabled.toggle()
                    capture.process(down, flags: [.capsLock], timestamp: t)
                    XCTAssertEqual(local.enabled, initial)
                    local.enabled.toggle()
                    capture.process(.flagsChanged(keyCode: 57), flags: [], timestamp: t)
                    XCTAssertEqual(local.enabled, initial)
                    local.enabled.toggle()
                    capture.process(up, flags: [.capsLock], timestamp: t + 1)
                    XCTAssertEqual(local.enabled, initial)
                    XCTAssertEqual(capture.capsLockOn, mac)
                    local.enabled.toggle()
                    capture.process(.flagsChanged(keyCode: 255), flags: [], timestamp: t + 1.01)
                    XCTAssertEqual(local.enabled, initial)
                }
                capture.process(down, flags: [], timestamp: 5)
                capture.process(up, flags: [], timestamp: 5.1)
                XCTAssertFalse(capture.capsLockOn)
                capture.shutdown()
                XCTAssertEqual(local.writes, Array(repeating: initial, count: 8))
            }
        }
    }

    func testReadFailureDoesNotGuessAndWriteFailureRetriesOnExit() {
        let local = Local(true)
        local.readable = false
        let capture = arm(local)
        XCTAssertFalse(capture.armed)
        XCTAssertEqual(capture.status, .tapUnavailable)
        XCTAssertTrue(local.writes.isEmpty)
        local.readable = true
        XCTAssertTrue(capture.installTapIfPossible(prompt: false))
        XCTAssertTrue(capture.armed)
        local.writable = false
        local.enabled = false
        capture.process(down, flags: [])
        XCTAssertFalse(local.enabled)
        local.writable = true
        capture.shutdown()
        XCTAssertTrue(local.enabled)
        XCTAssertEqual(local.writes, [true, true])
    }

    func testUnconfirmedHostOnlySwitchesOnShortPress() {
        let capture = arm(Local(false))
        var sent: [String] = []
        capture.onForward = { script, _ in sent.append(LanguageKeyTests.parse(script).code) }
        XCTAssertFalse(capture.capsLockAvailable)
        capture.process(down, flags: [], timestamp: 1)
        capture.process(up, flags: [], timestamp: 2)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertTrue(sent.isEmpty)
        capture.process(down, flags: [], timestamp: 3)
        capture.process(up, flags: [], timestamp: 3.1)
        XCTAssertEqual(sent, ["ControlLeft", "AltLeft", "Space", "Space", "AltLeft", "ControlLeft"])
        capture.process(down, flags: [], timestamp: 4)
        capture.capsLockAvailable = true
        capture.process(up, flags: [], timestamp: 5)
        XCTAssertFalse(capture.capsLockOn)
    }
}
