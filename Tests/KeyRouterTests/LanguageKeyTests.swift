import XCTest
@testable import CokacRemoteViewer

/// 한/영 전환. 라우터의 출력이 아니라 **페이지로 가는 값**(KeyboardEvent 에 실리는 값)으로 본다.
final class LanguageKeyTests: XCTestCase {
    struct Sent: Equatable, CustomStringConvertible {
        let code: String
        let down: Bool
        let modifiers: String
        let caps: Bool
        var description: String { "\(down ? "+" : "-")\(code)[\(modifiers)\(caps ? " caps" : "")]" }
    }

    private struct Signal {
        let ms: Int
        let event: KeyRouter.Event
        let flags: KeyRouter.Flags
    }

    private var sent: [Sent] = []

    private func capture(_ key: LanguageKey) -> KeyCapture {
        sent = []
        let capture = KeyCapture(simulated: true)
        capture.languageKey = key
        capture.capsLockAvailable = true
        capture.onForward = { [unowned self] script, _ in self.sent.append(Self.parse(script)) }
        capture.setAppActive(true)
        capture.setViewerFocused(true)
        capture.openScreen()
        capture.setRemoteShowing(true)
        XCTAssertTrue(capture.armed)
        return capture
    }

    static func parse(_ script: String) -> Sent {
        let start = script.range(of: "})({")!.lowerBound
        let json = script[script.index(start, offsetBy: 3)...].dropLast(2)
        let value = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]
        let names = ["ctrl", "alt", "shift", "meta"].filter { value[$0] as! Bool }
        return Sent(code: value["code"] as! String, down: value["type"] as! String == "keydown",
                    modifiers: names.joined(separator: "+"), caps: value["caps"] as! Bool)
    }

    private func recording() throws -> [Signal] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("capslock-recording.txt")
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
            let part = line.split(separator: " ").map(String.init)
            let number = Int(part[2])!
            let event: KeyRouter.Event
            switch part[1] {
            case "media": event = .media(nxKey: number, down: part[3] == "down", isRepeat: false)
            case "flagsChanged": event = .flagsChanged(keyCode: Int64(number))
            default: event = part[3] == "down" ? .keyDown(keyCode: Int64(number), isRepeat: false) : .keyUp(keyCode: Int64(number))
            }
            return Signal(ms: Int(part[0])!, event: event, flags: .init(rawValue: UInt64(part[4].dropFirst(2), radix: 16)!))
        }
    }

    func testRecordingHasLongPressesAndQuickDoublePresses() throws {
        let signals = try recording()
        let downs = signals.filter { $0.event == .media(nxKey: 4, down: true, isRepeat: false) }.map(\.ms)
        let ups = signals.filter { $0.event == .media(nxKey: 4, down: false, isRepeat: false) }.map(\.ms)
        XCTAssertEqual(downs.count, 15)
        XCTAssertTrue(zip(downs, ups).contains { $1 - $0 > 1000 }, "길게 누름이 있어야 한다")
        XCTAssertTrue(zip(downs, downs.dropFirst()).contains { $1 - $0 < 250 }, "0.2초 연타가 있어야 한다")
    }

    func testRecordingSwitchesAndCapsOnlyReachLettersWhileLocked() throws {
        let signals = try recording()
        let expectedLocks = [false, false, false, false, false, true, true, false, false, true, true, false, false, false, false]
        let release = KeyRouter.Event.media(nxKey: 4, down: false, isRepeat: false)
        for (key, supported) in LanguageKey.allCases.map({ ($0, false) }) + [(.auto, true)] {
            let capture = capture(key)
            capture.hostSupportsCapsLock = supported
            let resolved = key.resolved(hostSupportsCapsLock: supported)
            var locks: [Bool] = []
            for signal in signals {
                let start = sent.count
                XCTAssertTrue(capture.process(signal.event, flags: signal.flags, timestamp: Double(signal.ms) / 1000))
                XCTAssertTrue(sent[start...].allSatisfy { !$0.caps })
                guard signal.event == release else { continue }
                let expected = expectedLocks[locks.count]
                locks.append(capture.capsLockOn)
                // 호스트에 보낼 상태와 이 Mac 이 실어 온 상태를 일부러 다르게 한다.
                let flags: KeyRouter.Flags = expected ? [] : [.capsLock]
                for event in [KeyRouter.Event.keyDown(keyCode: 0, isRepeat: false),
                              .keyDown(keyCode: 0, isRepeat: true), .keyUp(keyCode: 0),
                              .keyDown(keyCode: 18, isRepeat: false), .keyUp(keyCode: 18)] {
                    capture.process(event, flags: flags)
                }
                XCTAssertEqual(sent.suffix(5).map(\.caps), [expected, expected, expected, false, false])
            }
            XCTAssertEqual(locks, expectedLocks)
            let last = KeyMap.keys[resolved.keyCodes.last!]!.code
            // 기록에는 사람이 직접 누른 Control+Space 가 한 번 있다.
            let typed = resolved == .controlSpace ? 1 : 0
            let presses = sent.filter { sentKey in
                sentKey.code == last && sentKey.down && (resolved != .controlOptionSpace || sentKey.modifiers == "ctrl+alt")
            }
            XCTAssertEqual(presses.count, 9 + typed, "\(key)")
        }
    }

    private func caps(_ capture: KeyCapture, down: Bool, at time: TimeInterval, repeatKey: Bool = false) {
        XCTAssertTrue(capture.process(.media(nxKey: 4, down: down, isRepeat: repeatKey), flags: [.capsLock], timestamp: time))
    }

    private func tapCaps(_ capture: KeyCapture) {
        caps(capture, down: true, at: 1)
        caps(capture, down: false, at: 1.1)
    }

    func testCapsLockNeedsAPairAndNotifiesOnlyWhenLockChanges() {
        let capture = capture(.auto)
        var lockChanges: [Bool] = []
        capture.onStateChange = { [weak capture] in
            if let capture { lockChanges.append(capture.capsLockOn) }
        }
        caps(capture, down: false, at: 0)
        caps(capture, down: true, at: 1)
        caps(capture, down: true, at: 1.4, repeatKey: true)
        XCTAssertTrue(sent.isEmpty)
        caps(capture, down: false, at: 1.5)
        caps(capture, down: false, at: 1.6)
        XCTAssertTrue(sent.isEmpty)
        XCTAssertTrue(capture.capsLockOn)
        capture.process(.media(nxKey: 0, down: true, isRepeat: false), flags: [.capsLock])
        capture.process(.flagsChanged(keyCode: 56), flags: [.capsLock, .shift])
        XCTAssertEqual(sent.map(\.caps), [false, false])
        caps(capture, down: true, at: 2)
        caps(capture, down: false, at: 2.1)
        XCTAssertEqual(lockChanges, [true, false])
        XCTAssertEqual(sent.map(\.code), ["AudioVolumeUp", "ShiftLeft"])
    }

    func testCaptureBoundariesClearLockAndPendingPress() {
        let boundaries: [(KeyCapture) -> Void] = [
            { _ = $0.stopRemoteInput(); $0.setRemoteShowing(true) },
            { _ = $0.closeScreen(); $0.openScreen() },
            { $0.setAppActive(false); $0.setAppActive(true) },
            { $0.setViewerFocused(false); $0.setViewerFocused(true) },
        ]
        for boundary in boundaries {
            let capture = capture(.auto)
            caps(capture, down: true, at: 1)
            caps(capture, down: false, at: 2)
            XCTAssertTrue(capture.capsLockOn)
            caps(capture, down: true, at: 3)
            boundary(capture)
            XCTAssertFalse(capture.capsLockOn)
            caps(capture, down: false, at: 4)
            XCTAssertFalse(capture.capsLockOn)
            XCTAssertTrue(sent.isEmpty)
            tapCaps(capture)
            XCTAssertEqual(sent.filter(\.down).map(\.code), ["ControlLeft", "AltLeft", "Space"])
        }
    }

    func testWindowsKeepsShortSwitchAndDoesNotShowAnUnsupportedLock() {
        let capture = capture(.lang1)
        capture.capsLockAvailable = false
        caps(capture, down: true, at: 0)
        caps(capture, down: false, at: 0.8)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertTrue(sent.isEmpty)
        tapCaps(capture)
        XCTAssertEqual(sent.map(\.description), ["+Lang1[]", "-Lang1[]"])
    }

    func testOverlapSwitchesBeforeLettersAndUnlocksBeforePassword() {
        let capture = capture(.controlSpace)
        caps(capture, down: true, at: 1)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [.capsLock], timestamp: 1.1)
        XCTAssertEqual(sent.map(\.description), [
            "+ControlLeft[ctrl]", "+Space[ctrl]", "-Space[ctrl]", "-ControlLeft[]", "+KeyA[]",
        ])
        capture.process(.keyDown(keyCode: 1, isRepeat: false), flags: [], timestamp: 1.2)
        capture.process(.keyDown(keyCode: 1, isRepeat: true), flags: [], timestamp: 1.3)
        capture.process(.keyUp(keyCode: 0), flags: [], timestamp: 1.4)
        caps(capture, down: false, at: 1.8)
        capture.process(.keyUp(keyCode: 1), flags: [], timestamp: 1.9)
        XCTAssertEqual(sent.dropFirst(5).map(\.description), ["+KeyS[]", "+KeyS[]", "-KeyA[]", "-KeyS[]"])
        XCTAssertFalse(capture.capsLockOn)

        sent = []
        caps(capture, down: true, at: 2)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [], timestamp: 2.5)
        capture.process(.keyUp(keyCode: 0), flags: [], timestamp: 2.6)
        caps(capture, down: false, at: 2.7)
        XCTAssertFalse(capture.capsLockOn)
        caps(capture, down: true, at: 3)
        caps(capture, down: false, at: 3.5)
        caps(capture, down: true, at: 4)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [.capsLock], timestamp: 4.1)
        caps(capture, down: false, at: 4.2)
        capture.process(.keyUp(keyCode: 0), flags: [.capsLock], timestamp: 4.3)
        XCTAssertEqual(sent.map(\.description), ["+KeyA[]", "-KeyA[]", "+KeyA[]", "-KeyA[]"])
    }

    func testMissingCapsReleaseLeavesLettersAndShortcutsInTheirCurrentState() {
        for locked in [false, true] {
            let capture = capture(.lang1)
            if locked {
                caps(capture, down: true, at: 1)
                caps(capture, down: false, at: 1.5)
            }
            caps(capture, down: true, at: 2)
            capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [], timestamp: 3)
            capture.process(.keyUp(keyCode: 0), flags: [], timestamp: 3.1)
            XCTAssertEqual(capture.capsLockOn, locked)
            caps(capture, down: true, at: 4)
            capture.process(.flagsChanged(keyCode: 55), flags: [.command], timestamp: 4.9)
            capture.process(.keyDown(keyCode: 8, isRepeat: false), flags: [.command], timestamp: 5)
            capture.process(.flagsChanged(keyCode: 55), flags: [], timestamp: 5.1)
            capture.process(.keyUp(keyCode: 8), flags: [], timestamp: 5.2)
            XCTAssertEqual(capture.capsLockOn, locked)
            XCTAssertEqual(sent.map(\.code), ["KeyA", "KeyA", "MetaLeft", "KeyC", "MetaLeft", "KeyC"])
            XCTAssertEqual(sent.map(\.caps), [locked, locked, false, false, false, false])
            caps(capture, down: true, at: 6)
            caps(capture, down: false, at: 6.1)
            XCTAssertFalse(capture.capsLockOn)
            XCTAssertEqual(sent.dropFirst(6).map(\.code), locked ? [] : ["Lang1", "Lang1"])
        }
    }

    func testDelayedReleaseLetterAndMissingReleaseUseRecordedTimes() {
        let capture = capture(.lang1)
        // 이미 0.5초가 지난 눌림을 먼저 처리하고 메인 큐를 비운 뒤 밀린 이벤트를 보낸다.
        func delayedDown(_ start: TimeInterval) {
            caps(capture, down: true, at: start)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        delayedDown(1)
        caps(capture, down: false, at: 1.45)
        XCTAssertEqual(sent.map(\.description), ["+Lang1[]", "-Lang1[]"])
        sent = []
        delayedDown(2)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [.capsLock], viaApp: true, timestamp: 2.3)
        caps(capture, down: false, at: 2.8)
        capture.process(.keyUp(keyCode: 0), flags: [], timestamp: 2.9)
        XCTAssertEqual(sent.map(\.description), ["+Lang1[]", "-Lang1[]", "+KeyA[]", "-KeyA[]"])
        sent = []
        delayedDown(3)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertTrue(sent.isEmpty)
        caps(capture, down: true, at: 4)
        caps(capture, down: false, at: 4.1)
        XCTAssertEqual(sent.map(\.description), ["+Lang1[]", "-Lang1[]"])
        sent = []
        caps(capture, down: true, at: 5)
        caps(capture, down: false, at: 5.5)
        XCTAssertTrue(capture.capsLockOn)
        delayedDown(6)
        caps(capture, down: false, at: 6.45)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertTrue(sent.isEmpty)
    }

    func testLockedShortcutsAndPasteStayClean() {
        let capture = capture(.auto)
        var pastes = 0
        capture.onNativePaste = { pastes += 1 }
        caps(capture, down: true, at: 1)
        caps(capture, down: false, at: 2)
        for (code, modifier) in [(Int64(15), KeyRouter.Flags.command), (8, .command), (9, .command),
                                 (8, .control), (0, .option), (15, [.command, .shift]), (0, .shift)] {
            let flags = modifier.union(.capsLock)
            capture.process(.keyDown(keyCode: code, isRepeat: false), flags: flags)
            capture.process(.keyUp(keyCode: code), flags: flags)
        }
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [])
        caps(capture, down: true, at: 3)
        caps(capture, down: false, at: 3.1)
        capture.process(.keyUp(keyCode: 0), flags: [])
        XCTAssertEqual(sent.map(\.caps), Array(repeating: false, count: 12) + [true, true, true, true])
        XCTAssertEqual(pastes, 1)
    }

    func testComboIsCleanWhileModifiersAreHeld() {
        let capture = capture(.controlOptionSpace)
        // 왼쪽 Shift 와 왼쪽 Command 를 누른 채 한/영. 미디어 신호의 플래그에도 둘이 실려 온다.
        capture.process(.flagsChanged(keyCode: 56), flags: .init(rawValue: 0x0002_0102))
        capture.process(.flagsChanged(keyCode: 55), flags: .init(rawValue: 0x0012_010A))
        sent = []
        tapCaps(capture)
        XCTAssertEqual(sent.map(\.description), [
            "-MetaLeft[shift]", "-ShiftLeft[]",
            "+ControlLeft[ctrl]", "+AltLeft[ctrl+alt]", "+Space[ctrl+alt]",
            "-Space[ctrl+alt]", "-AltLeft[ctrl]", "-ControlLeft[]",
            "+MetaLeft[meta]", "+ShiftLeft[shift+meta]",
        ])
        // 되돌린 뒤에도 실제로 떼면 원격에서 떼어진다.
        sent = []
        capture.process(.flagsChanged(keyCode: 55), flags: .init(rawValue: 0x0002_0102))
        capture.process(.flagsChanged(keyCode: 56), flags: .init(rawValue: 0x0000_0100))
        XCTAssertEqual(sent.map(\.description), ["-MetaLeft[shift]", "-ShiftLeft[]"])
    }

    /// 누르고 있는 Control 이 조합의 Control 과 같은 키여도 짝이 맞고, 끝에 다시 눌린 채로 남는다.
    func testComboSharingAHeldControl() {
        for held in [Int64(59), 62] {
            let capture = capture(.controlSpace)
            let flags = KeyRouter.Flags(rawValue: held == 59 ? 0x0004_0101 : 0x0004_2100)
            capture.process(.flagsChanged(keyCode: held), flags: flags)
            tapCaps(capture)
            var down = Set<String>()
            for key in sent {
                if key.down { XCTAssertTrue(down.insert(key.code).inserted, "\(key) 를 두 번 눌렀다") }
                else { XCTAssertNotNil(down.remove(key.code), "\(key) 를 누르지 않고 뗐다") }
            }
            XCTAssertEqual(down, [KeyMap.keys[held]!.code])
            XCTAssertEqual(sent.filter { $0.code == "Space" }.map(\.modifiers), ["ctrl", "ctrl"])
        }
    }

    func testWhatEachServerSends() {
        let expected: [LanguageKey: [String]] = [
            .controlOptionSpace: ["+ControlLeft[ctrl]", "+AltLeft[ctrl+alt]", "+Space[ctrl+alt]",
                                  "-Space[ctrl+alt]", "-AltLeft[ctrl]", "-ControlLeft[]"],
            .controlSpace: ["+ControlLeft[ctrl]", "+Space[ctrl]", "-Space[ctrl]", "-ControlLeft[]"],
            .lang1: ["+Lang1[]", "-Lang1[]"],
            .capsLock: ["+CapsLock[]", "-CapsLock[]"],
        ]
        for (key, want) in expected {
            let capture = capture(key)
            tapCaps(capture)
            XCTAssertEqual(sent.map(\.description), want)
        }
        XCTAssertEqual(Server.Kind.mac.defaultLanguageKey, .auto)
        XCTAssertEqual(Server.Kind.windows.defaultLanguageKey, .lang1)
    }

    func testAutoUsesOnlyTheCurrentHostsKnownCapability() {
        let automatic = capture(.auto)
        tapCaps(automatic)
        XCTAssertEqual(sent.filter { $0.down }.map(\.code), ["ControlLeft", "AltLeft", "Space"])
        sent = []
        automatic.hostSupportsCapsLock = true
        tapCaps(automatic)
        XCTAssertEqual(sent.map(\.description), ["+CapsLock[]", "-CapsLock[]"])
        sent = []
        automatic.hostSupportsCapsLock = false
        tapCaps(automatic)
        XCTAssertEqual(sent.filter { $0.down }.map(\.code), ["ControlLeft", "AltLeft", "Space"])
    }

    func testLeftoverCapsStateDoesNotReachVolumeKeys() {
        let mac = capture(.controlOptionSpace)
        mac.process(.media(nxKey: 0, down: true, isRepeat: false), flags: [.capsLock])
        XCTAssertEqual(sent.map(\.caps), [false])
    }
}
