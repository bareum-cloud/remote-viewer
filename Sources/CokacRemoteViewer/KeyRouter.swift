/// 한/영 전환으로 원격에 보낼 것. 서버마다 정한다.
enum LanguageKey: String, Codable, CaseIterable {
    case auto // Bareum
    case controlOptionSpace = "control-option-space"
    case controlSpace = "control-space"
    case lang1
    case capsLock = "caps-lock"

    var label: String {
        switch self {
        case .auto: return "Caps Lock" // Bareum
        case .controlOptionSpace: return "Control + Option + Space"
        case .controlSpace: return "Control + Space"
        case .lang1: return Strings.lang1 // Bareum
        case .capsLock: return Strings.rawCapsLock // Bareum
        }
    }

    /// 누르는 차례대로의 키 코드. 뗄 때는 거꾸로다.
    var keyCodes: [Int64] {
        switch self {
        case .auto, .controlOptionSpace: return [59, 58, 49] // Bareum
        case .controlSpace: return [59, 49]
        case .lang1: return [104]
        case .capsLock: return [57]
        }
    }
}

/// Decides, for every keyboard event, whether macOS may see it or whether it goes to the
/// host. Pure Swift (no AppKit / CoreGraphics) so the rules can be unit tested anywhere.
///
/// Rule: while `armed`, nothing reaches macOS. Every key, modifier, Caps Lock, Fn and media
/// key is consumed; keys the host understands are forwarded, the rest are dropped. The one
/// exception is the release chord ⌃⌥⇧⌘⎋, which hands the keyboard back to macOS.
struct KeyRouter {
    /// CGEventFlags raw values, including the device-dependent left/right bits.
    struct Flags: OptionSet, Equatable {
        let rawValue: UInt64
        static let capsLock = Flags(rawValue: 0x0001_0000)
        static let shift = Flags(rawValue: 0x0002_0000)
        static let control = Flags(rawValue: 0x0004_0000)
        static let option = Flags(rawValue: 0x0008_0000)
        static let command = Flags(rawValue: 0x0010_0000)
        static let function = Flags(rawValue: 0x0080_0000)

        var isReleaseChord: Bool { contains([.command, .control, .option, .shift]) }
        /// The chord the viewer treats as a native paste (it then waits for a paste event).
        var isNativePasteChord: Bool {
            contains(.command) && !contains(.control) && !contains(.option) && !contains(.shift)
        }
    }

    enum Event: Equatable {
        case keyDown(keyCode: Int64, isRepeat: Bool)
        case keyUp(keyCode: Int64)
        case flagsChanged(keyCode: Int64)
        /// NX_SYSDEFINED aux-control-button event (volume, play, brightness, ...).
        case media(nxKey: Int, down: Bool, isRepeat: Bool)
    }

    struct Forward: Equatable {
        let entry: KeyMap.Entry
        let down: Bool
        let isRepeat: Bool
        /// 이 이벤트가 페이지에 싣고 갈 수식키. 합성한 조합은 그 단계의 것만 담고,
        /// 그때 실제로 누르고 있는 키의 값을 빌리지 않는다.
        let flags: Flags
    }

    struct Outcome: Equatable {
        var consume = false
        var forwards: [Forward] = []
        /// The release chord was pressed: hand the keyboard back to macOS.
        var release = false
        /// Cmd+V was forwarded: the app should also trigger a native paste in the page.
        var nativePaste = false

        static let pass = Outcome()
        static let swallow = Outcome(consume: true)
    }

    static let releaseKeyCode: Int64 = 53 // Escape
    static let capsLockKeyCode: Int64 = 57
    static let fnKeyCode: Int64 = 63
    static let vKeyCode: Int64 = 9
    /// NX_KEYTYPE_CAPS_LOCK. Caps Lock 을 한 번 누르면 정확히 한 번 「눌림」이 온다.
    /// flagsChanged 57 은 한 번 누를 때 0~2번 오고 켜짐 · 꺼짐도 뒤섞여서 셀 수 없다.
    static let capsLockMediaKey = 4

    private(set) var armed = false
    private var mediaCapsHeld = false // Bareum
    var capsLockRemapState = CapsLockCapture.State.disabled { // Bareum
        didSet {
            if capsLockRemapState != .enabled { mediaCapsHeld = false }
            if capsLockRemapState == .restoring { swallowedDown.remove(CapsLockCapture.standInKeyCode) }
        }
    }
    /// Keys whose press was forwarded: repeats and release follow, even after disarming.
    private(set) var forwardedDown = Set<Int64>()
    private var forwardedMediaDown = Set<Int>()
    /// Keys whose press was eaten without forwarding: their repeats and release are eaten too.
    private(set) var swallowedDown = Set<Int64>()
    var languageKey = LanguageKey.controlOptionSpace
    var hostSupportsCapsLock = false // Bareum

    mutating func setArmed(_ value: Bool) {
        armed = value
    }

    /// Forgets keys whose release macOS will now deliver elsewhere (app went to the back).
    mutating func forgetSwallowedKeys() {
        swallowedDown.removeAll()
    }

    /// Whether the event belongs to a key whose press was forwarded or eaten, so that its
    /// repeats and release are this router's to handle even when not armed.
    func isTracking(_ event: Event) -> Bool {
        switch event {
        case let .keyDown(keyCode, _), let .keyUp(keyCode), let .flagsChanged(keyCode):
            return forwardedDown.contains(keyCode) || swallowedDown.contains(keyCode)
        case .media:
            return false
        }
    }

    /// Releases every key still held on the host (used when handing the keyboard back).
    /// `eatRest`: 이 앱이 계속 앞에 있을 때 쓴다. 아직 누르고 있는 글자 키의 되풀이와 뗌을 삼켜서
    /// 원격에 치던 키가 이 앱의 목록 화면에 이어 들어가지 않게 한다.
    mutating func releaseHeldKeys(eatRest: Bool = false) -> [Forward] {
        let held = forwardedDown.sorted().compactMap { KeyMap.keys[$0] }
            + forwardedMediaDown.sorted().compactMap { KeyMap.media[$0] }
        if eatRest { swallowedDown.formUnion(forwardedDown.filter { Self.modifierGroup($0) == nil }) }
        forwardedDown.removeAll()
        forwardedMediaDown.removeAll()
        return held.map { Forward(entry: $0, down: false, isRepeat: false, flags: []) }
    }

    mutating func route(_ event: Event, flags rawFlags: Flags) -> Outcome {
        // 이 Mac 의 Caps 상태는 한/영을 누를 때마다 뒤집히는 찌꺼기다. 원격에 Caps Lock 을
        // 그대로 보내는 서버가 아니면 어느 키에도 싣지 않는다.
        let flags = languageKey == .capsLock ? rawFlags : rawFlags.subtracting(.capsLock)
        if capsLockRemapState == .restoring { // Bareum
            switch event {
            case .keyDown(CapsLockCapture.standInKeyCode, _), .keyUp(CapsLockCapture.standInKeyCode):
                return .swallow
            default: break
            }
        }
        switch event {
        case let .keyDown(keyCode, isRepeat) where keyCode == CapsLockCapture.standInKeyCode // Bareum
            && armed && capsLockRemapState != .disabled: // Bareum
            swallowedDown.insert(keyCode) // Bareum
            return isRepeat || mediaCapsHeld ? .swallow : switchLanguage(flags: flags) // Bareum
        case let .keyDown(keyCode, isRepeat):
            return keyDown(keyCode, isRepeat: isRepeat, flags: flags)
        case let .keyUp(keyCode):
            return keyUp(keyCode, flags: flags)
        case let .flagsChanged(keyCode):
            return flagsChanged(keyCode, flags: flags)
        case let .media(nxKey, down, isRepeat):
            guard armed else { return .pass }
            if nxKey == Self.capsLockMediaKey {
                mediaCapsHeld = down && capsLockRemapState != .disabled // Bareum
                guard down, !isRepeat else { return .swallow }
                if capsLockRemapState != .disabled && swallowedDown.contains(CapsLockCapture.standInKeyCode) {
                    return .swallow
                }
                return switchLanguage(flags: flags)
            }
            guard let entry = KeyMap.media[nxKey] else { return .swallow }
            if down {
                if isRepeat && !forwardedMediaDown.contains(nxKey) { return .pass }
                forwardedMediaDown.insert(nxKey)
            } else {
                forwardedMediaDown.remove(nxKey)
            }
            return Outcome(consume: true, forwards: [Forward(entry: entry, down: down, isRepeat: isRepeat, flags: flags)])
        }
    }

    /// 한/영 전환 한 번. 원격에서 눌려 있는 수식키를 모두 뗀 것으로 알리고, 조합을 누르고 뗀 뒤,
    /// 아직 누르고 있는 수식키를 되돌린다. 그래서 Shift 나 Command 를 누른 채여도 조합이 깨끗하다.
    private func switchLanguage(flags: Flags) -> Outcome {
        let held = forwardedDown.filter { Self.modifierGroup($0) != nil }.sorted()
        // Caps Lock 을 그대로 보내는 서버는 그 비트를 계속 본다.
        let base = flags.intersection(.capsLock)
        var pressed: [Int64] = held
        var forwards: [Forward] = []
        func send(_ keyCode: Int64, down: Bool) {
            guard let entry = KeyMap.keys[keyCode] else { return }
            if down { pressed.append(keyCode) } else { pressed.removeAll { $0 == keyCode } }
            let now = pressed.reduce(base) { $0.union(Self.modifierGroup($1) ?? []) }
            forwards.append(Forward(entry: entry, down: down, isRepeat: false, flags: now))
        }
        for keyCode in held { send(keyCode, down: false) }
        let codes = languageKey.resolved(hostSupportsCapsLock: hostSupportsCapsLock).keyCodes // Bareum
        for keyCode in codes { send(keyCode, down: true) } // Bareum
        for keyCode in codes.reversed() { send(keyCode, down: false) } // Bareum
        for keyCode in held { send(keyCode, down: true) }
        return Outcome(consume: true, forwards: forwards)
    }

    private static func modifierGroup(_ keyCode: Int64) -> Flags? {
        keyCode == fnKeyCode ? .function : modifierBits[keyCode]?.group
    }

    private mutating func keyDown(_ keyCode: Int64, isRepeat: Bool, flags: Flags) -> Outcome {
        if forwardedDown.contains(keyCode), let entry = KeyMap.keys[keyCode] {
            return Outcome(consume: true, forwards: [Forward(entry: entry, down: true, isRepeat: true, flags: flags)])
        }
        if swallowedDown.contains(keyCode) { return .swallow }
        guard armed, !isRepeat else { return .pass }

        if keyCode == Self.releaseKeyCode && flags.isReleaseChord {
            swallowedDown.insert(keyCode)
            return Outcome(consume: true, release: true)
        }
        guard let entry = KeyMap.keys[keyCode] else {
            // Keys the host has no code for (Mission Control, Launchpad, Dictation, ...)
            // are still kept away from macOS.
            swallowedDown.insert(keyCode)
            return .swallow
        }
        forwardedDown.insert(keyCode)
        return Outcome(consume: true,
                       forwards: [Forward(entry: entry, down: true, isRepeat: isRepeat, flags: flags)],
                       nativePaste: keyCode == Self.vKeyCode && !isRepeat && flags.isNativePasteChord)
    }

    private mutating func keyUp(_ keyCode: Int64, flags: Flags) -> Outcome {
        if swallowedDown.remove(keyCode) != nil { return .swallow }
        if forwardedDown.remove(keyCode) != nil, let entry = KeyMap.keys[keyCode] {
            return Outcome(consume: true, forwards: [Forward(entry: entry, down: false, isRepeat: false, flags: flags)])
        }
        // A key pressed before arming: macOS saw its press, so let it see the release.
        return .pass
    }

    private mutating func flagsChanged(_ keyCode: Int64, flags: Flags) -> Outcome {
        if keyCode == Self.capsLockKeyCode {
            // 누름은 `capsLockMediaKey` 로 센다. 이것은 삼키기만 한다.
            return armed ? .swallow : .pass
        }

        guard let down = Self.modifierIsDown(keyCode: keyCode, flags: flags,
                                             wasDown: forwardedDown.contains(keyCode)),
              let entry = KeyMap.keys[keyCode] else {
            return armed ? .swallow : .pass
        }
        if down {
            if forwardedDown.contains(keyCode) { return .swallow }
            guard armed else { return .pass }
            forwardedDown.insert(keyCode)
            return Outcome(consume: true, forwards: [Forward(entry: entry, down: true, isRepeat: false, flags: flags)])
        }
        if forwardedDown.remove(keyCode) != nil {
            return Outcome(consume: true, forwards: [Forward(entry: entry, down: false, isRepeat: false, flags: flags)])
        }
        return .pass
    }

    private struct ModifierBits {
        let group: Flags
        let own: UInt64
        let pair: UInt64
    }

    /// NX_DEVICE*KEYMASK left/right bits (IOLLEvent.h).
    private static let modifierBits: [Int64: ModifierBits] = [
        55: ModifierBits(group: .command, own: 0x0008, pair: 0x0018),  // MetaLeft
        54: ModifierBits(group: .command, own: 0x0010, pair: 0x0018),  // MetaRight
        56: ModifierBits(group: .shift, own: 0x0002, pair: 0x0006),    // ShiftLeft
        60: ModifierBits(group: .shift, own: 0x0004, pair: 0x0006),    // ShiftRight
        58: ModifierBits(group: .option, own: 0x0020, pair: 0x0060),   // AltLeft
        61: ModifierBits(group: .option, own: 0x0040, pair: 0x0060),   // AltRight
        59: ModifierBits(group: .control, own: 0x0001, pair: 0x2001),  // ControlLeft
        62: ModifierBits(group: .control, own: 0x2000, pair: 0x2001),  // ControlRight
    ]

    /// Whether the modifier `keyCode` is held after this flagsChanged event; nil if the
    /// key code is not a modifier.
    static func modifierIsDown(keyCode: Int64, flags: Flags, wasDown: Bool) -> Bool? {
        if keyCode == fnKeyCode { return flags.contains(.function) }
        guard let bits = modifierBits[keyCode] else { return nil }
        if !flags.contains(bits.group) { return false }
        if flags.rawValue & bits.own != 0 { return true }
        if flags.rawValue & bits.pair != 0 { return false } // only the other side is held
        return !wasDown // keyboard without side bits: treat the event as a toggle
    }
}
