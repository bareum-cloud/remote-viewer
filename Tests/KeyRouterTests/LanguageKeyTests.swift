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

    func testFifteenRealPressesSwitchExactlyFifteenTimes() throws {
        for key in LanguageKey.allCases {
            let capture = capture(key)
            for signal in try recording() {
                XCTAssertTrue(capture.process(signal.event, flags: signal.flags), "\(signal) 이 이 Mac 에 샜다")
            }
            let last = KeyMap.keys[key.keyCodes.last!]!.code
            // 기록에는 사람이 직접 누른 Control+Space 가 한 번 있다.
            let typed = key == .controlSpace ? 1 : 0
            let presses = sent.filter { sentKey in
                sentKey.code == last && sentKey.down && ((key != .controlOptionSpace && key != .auto) || sentKey.modifiers == "ctrl+alt")
            }
            XCTAssertEqual(presses.count, 15 + typed, "\(key)")
            if key != .capsLock {
                XCTAssertFalse(sent.contains { $0.caps }, "\(key): Caps 비트가 원격으로 갔다")
            }
        }
    }

    func testComboIsCleanWhileModifiersAreHeld() {
        let capture = capture(.controlOptionSpace)
        // 왼쪽 Shift 와 왼쪽 Command 를 누른 채 한/영. 미디어 신호의 플래그에도 둘이 실려 온다.
        capture.process(.flagsChanged(keyCode: 56), flags: .init(rawValue: 0x0002_0102))
        capture.process(.flagsChanged(keyCode: 55), flags: .init(rawValue: 0x0012_010A))
        sent = []
        capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: .init(rawValue: 0x0013_010A))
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
            capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: flags)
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
            .capsLock: ["+CapsLock[ caps]", "-CapsLock[ caps]"],
        ]
        for (key, want) in expected {
            let capture = capture(key)
            capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [.capsLock])
            capture.process(.media(nxKey: 4, down: true, isRepeat: true), flags: [.capsLock])
            capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: [.capsLock])
            XCTAssertEqual(sent.map(\.description), want)
        }
        XCTAssertEqual(Server.Kind.mac.defaultLanguageKey, .auto)
        XCTAssertEqual(Server.Kind.windows.defaultLanguageKey, .lang1)
    }

    func testAutoUsesOnlyTheCurrentHostsKnownCapability() {
        let automatic = capture(.auto)
        automatic.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [.capsLock])
        XCTAssertEqual(sent.filter { $0.down }.map(\.code), ["ControlLeft", "AltLeft", "Space"])
        sent = []
        automatic.hostSupportsCapsLock = true
        automatic.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [.capsLock])
        XCTAssertEqual(sent.map(\.description), ["+CapsLock[]", "-CapsLock[]"])
        sent = []
        automatic.hostSupportsCapsLock = false
        automatic.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [])
        XCTAssertEqual(sent.filter { $0.down }.map(\.code), ["ControlLeft", "AltLeft", "Space"])
    }

    /// 길게 누른 뒤 이 Mac 의 Caps 가 켜진 채로 남아도 원격에 대문자가 찍히지 않는다.
    func testLeftoverCapsStateDoesNotReachOrdinaryKeys() {
        let mac = capture(.controlOptionSpace)
        mac.process(.keyDown(keyCode: 0, isRepeat: false), flags: [.capsLock])
        mac.process(.keyUp(keyCode: 0), flags: [.capsLock])
        mac.process(.media(nxKey: 0, down: true, isRepeat: false), flags: [.capsLock])
        XCTAssertEqual(sent.map(\.caps), [false, false, false])

        let plain = capture(.capsLock)
        plain.process(.keyDown(keyCode: 0, isRepeat: false), flags: [.capsLock])
        XCTAssertEqual(sent.map(\.caps), [true])
    }
}
