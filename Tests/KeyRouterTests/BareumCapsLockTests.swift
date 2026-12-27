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
                XCTAssertFalse(capture.process(up, flags: [], timestamp: 4), name)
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

    func testReadFailureKeepsWindowsAndMacCaptureAndShortPress() {
        for mac in [false, true] {
            let local = Local(true)
            local.readable = false
            let capture = arm(local)
            capture.capsLockAvailable = mac
            capture.languageKey = mac ? .controlSpace : .lang1
            var sent: [LanguageKeyTests.Sent] = []
            capture.onForward = { script, _ in sent.append(LanguageKeyTests.parse(script)) }
            XCTAssertTrue(capture.armed)
            XCTAssertEqual(capture.status, .armed)
            XCTAssertTrue(capture.process(down, flags: [], timestamp: 1))
            capture.process(up, flags: [], timestamp: 1.1)
            XCTAssertEqual(sent.filter(\.down).map(\.code), mac ? ["ControlLeft", "Space"] : ["Lang1"])
            sent = []
            capture.process(down, flags: [], timestamp: 2)
            capture.process(up, flags: [], timestamp: 3)
            XCTAssertFalse(capture.capsLockOn)
            for code: Int64 in [12, 13, 48] {
                XCTAssertTrue(capture.process(.keyDown(keyCode: code, isRepeat: false), flags: [.command, .capsLock]))
                XCTAssertTrue(capture.process(.keyUp(keyCode: code), flags: [.command, .capsLock]))
            }
            XCTAssertTrue(capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [.capsLock]))
            XCTAssertEqual(sent.filter(\.down).map(\.code), ["KeyQ", "KeyW", "Tab", "KeyA"])
            XCTAssertFalse(sent.contains(where: \.caps))
            XCTAssertTrue(local.writes.isEmpty)
            local.readable = true
            capture.setViewerFocused(false)
            capture.setViewerFocused(true)
            capture.process(down, flags: [], timestamp: 4)
            capture.process(up, flags: [], timestamp: 5)
            XCTAssertEqual(capture.capsLockOn, mac)
        }
    }

    func testReadFailureDuringPressDisablesLockWithoutGuessingLocalState() {
        let local = Local(false)
        let capture = arm(local)
        capture.capsLockAvailable = true
        capture.process(down, flags: [], timestamp: 1)
        local.readable = false
        capture.process(.flagsChanged(keyCode: 255), flags: [.capsLock], timestamp: 1.505)
        capture.process(up, flags: [.capsLock], timestamp: 2)
        XCTAssertTrue(capture.armed)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertTrue(local.writes.isEmpty)
    }

    func testSwitchAppWhileHeldRestoresLateChangeOnlyOnceWithoutTap() {
        for overlap in [false, true] {
            let local = Local(false)
            let capture = arm(local)
            capture.capsLockAvailable = true
            capture.process(down, flags: [], timestamp: 2115.953)
            capture.process(.flagsChanged(keyCode: 57), flags: [], timestamp: 2115.953)
            if overlap { capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [], timestamp: 2116.1) }
            capture.setAppActive(false)
            XCTAssertEqual(local.closed, 0)
            capture.checkHealth()
            local.enabled = true
            capture.checkHealth()
            XCTAssertFalse(local.enabled)
            XCTAssertEqual(local.closed, 1)
            local.enabled = true
            capture.checkHealth()
            XCTAssertEqual(local.writes, [false])
            XCTAssertTrue(local.enabled)
            XCTAssertFalse(capture.capsLockOn)
        }
    }

    func testReleaseOrNewPressAfterCaptureEndsStopsRestoration() {
        for event in [up, down] {
            let local = Local(false)
            let capture = arm(local)
            capture.process(down, flags: [], timestamp: 2115.953)
            capture.setAppActive(false)
            local.enabled = true
            XCTAssertFalse(capture.process(event, flags: [.capsLock], timestamp: 2117.200))
            XCTAssertEqual(local.enabled, event == down)
            XCTAssertEqual(local.closed, 1)
            local.enabled = true
            capture.checkHealth()
            XCTAssertTrue(local.enabled)
        }
    }

    func testRestoreExpiresWithoutTouchingAnotherAppsCaps() {
        let local = Local(false)
        let router = BareumCapsLock(local: local)
        router.setArmed(true)
        _ = router.route(down, flags: [], timestamp: 1)
        router.setArmed(false)
        local.enabled = true
        router.checkRestore(now: ProcessInfo.processInfo.systemUptime + 2)
        XCTAssertEqual(local.closed, 1)
        XCTAssertTrue(local.writes.isEmpty)
    }

    func testLateFlagsAndReleaseRestoreUntilPhysicalKeyIsUp() {
        let local = Local(false)
        let capture = arm(local)
        capture.process(down, flags: [], timestamp: 2115.953)
        capture.process(.flagsChanged(keyCode: 57), flags: [], timestamp: 2115.953)
        capture.setViewerFocused(false)
        local.enabled = true
        XCTAssertFalse(capture.process(.flagsChanged(keyCode: 255), flags: [.capsLock], timestamp: 2116.458))
        XCTAssertFalse(local.enabled)
        local.enabled = true
        XCTAssertFalse(capture.process(up, flags: [.capsLock], timestamp: 2117.200))
        XCTAssertEqual(local.writes, [false, false])
        XCTAssertEqual(local.closed, 1)
    }

    func testWriteFailureRetriesOnExit() {
        let local = Local(true)
        let capture = arm(local)
        local.writable = false
        local.enabled = false
        capture.process(down, flags: [])
        XCTAssertFalse(local.enabled)
        local.writable = true
        capture.shutdown()
        XCTAssertTrue(local.enabled)
        XCTAssertEqual(local.writes, [true, true])
    }

    func testHostRetriesOnlyFailedChecksAndIgnoresStaleResponses() {
        let capture = arm(Local(false))
        let host = BareumCapsHost()
        var requests: [(Bool?) -> Void] = []
        host.query(capture) { requests.append($0) }
        requests[0](nil)
        capture.process(down, flags: [], timestamp: 1)
        capture.process(.media(nxKey: 4, down: true, isRepeat: true), flags: [], timestamp: 1.1)
        guard requests.count == 2 else { return XCTFail("실패 뒤 한 번만 다시 확인해야 합니다.") }
        requests[1](true)
        capture.process(up, flags: [], timestamp: 2)
        XCTAssertFalse(capture.capsLockOn)
        capture.process(down, flags: [], timestamp: 3)
        capture.process(up, flags: [], timestamp: 4)
        XCTAssertTrue(capture.capsLockOn)
        XCTAssertEqual(requests.count, 2)

        host.reset(capture)
        host.query(capture) { requests.append($0) }
        host.reset(capture)
        host.query(capture) { requests.append($0) }
        requests[3](false)
        requests[2](true)
        capture.process(down, flags: [], timestamp: 5)
        capture.process(up, flags: [], timestamp: 6)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertEqual(requests.count, 4)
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
