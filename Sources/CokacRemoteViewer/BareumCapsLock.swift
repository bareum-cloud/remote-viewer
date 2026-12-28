import Foundation

/// 가로채기 한 번의 실제 Caps 상태, 원격 고정과 키별 비트를 함께 관리한다.
final class BareumCapsLock {
    private static let longPressDuration: TimeInterval = 0.5
    private var upstream = KeyRouter()
    private let local: BareumLocalCaps?
    private var initial: Bool?
    private var press: (start: TimeInterval, canLock: Bool)?
    private var capsLetters = Set<String>()
    var retryHost: (() -> Void)?
    var onChange: (() -> Void)?

    init(local: BareumLocalCaps?) { self.local = local }

    private(set) var capsLockOn = false {
        didSet { if oldValue != capsLockOn { onChange?() } }
    }

    var capsLockAvailable = false {
        didSet {
            if !capsLockAvailable {
                press?.canLock = false
                capsLockOn = false
            }
        }
    }

    var languageKey: LanguageKey {
        get { upstream.languageKey }
        set { upstream.languageKey = newValue }
    }

    var hostSupportsCapsLock: Bool {
        get { upstream.hostSupportsCapsLock }
        set { upstream.hostSupportsCapsLock = newValue }
    }

    func setArmed(_ armed: Bool) {
        guard armed != upstream.armed else { return }
        upstream.setArmed(armed)
        if armed {
            initial = readLocal()
            return
        }
        press = nil
        restoreLocal()
        if initial != nil { closeLocal() }
        capsLockOn = false
    }

    private func closeLocal() {
        initial = nil
        local?.close()
    }

    private func readLocal() -> Bool? {
        guard let local else { return nil }
        if let state = local.read() { return state }
        Log.write("Caps Lock: cannot read HID state")
        closeLocal()
        press?.canLock = false
        capsLockOn = false
        return nil
    }

    private func restoreLocal() {
        guard let initial, let local, let state = readLocal(), state != initial else { return }
        let restored = local.write(initial) && readLocal() == initial
        if !restored && self.initial != nil { Log.write("Caps Lock: HID restore failed") }
    }

    func forgetSwallowedKeys() { upstream.forgetSwallowedKeys() }

    func isTracking(_ event: KeyRouter.Event) -> Bool { upstream.isTracking(event) }

    func releaseHeldKeys(eatRest: Bool = false) -> [KeyRouter.Forward] {
        upstream.releaseHeldKeys(eatRest: eatRest).map(releaseLetter)
    }

    func capsReleaseLogSuffix(for event: KeyRouter.Event, at timestamp: TimeInterval) -> String {
        guard case .media(nxKey: KeyRouter.capsLockMediaKey, down: false, isRepeat: false) = event,
              let press else { return "" }
        return String(format: " held=%.3fs", timestamp - press.start)
    }

    func route(_ event: KeyRouter.Event, flags: KeyRouter.Flags, timestamp: TimeInterval) -> KeyRouter.Outcome {
        let flags = flags.subtracting(.capsLock)
        switch event {
        case let .media(key, down, repeated) where key == KeyRouter.capsLockMediaKey:
            guard upstream.armed else { return .pass }
            restoreLocal()
            guard !repeated else { return .swallow }
            if !down { return resolve(at: timestamp, flags: flags, released: true) }
            press = (timestamp, capsLockAvailable && (local == nil || initial != nil))
            retryHost?()
            return .swallow
        case .flagsChanged(keyCode: KeyRouter.capsLockKeyCode), .flagsChanged(keyCode: 255):
            // 실제 기록에는 눌림과 뗌 사이뿐 아니라 뗀 뒤에도 255로 상태가 바뀐다.
            if upstream.armed { restoreLocal() }
        default: break
        }

        var outcome = upstream.route(event, flags: flags)
        guard let key = outcome.forwards.first, key.entry.code.hasPrefix("Key") else { return outcome }
        if !key.down {
            outcome.forwards[0] = releaseLetter(key)
            return outcome
        }
        let prefix = key.isRepeat ? [] : resolve(at: timestamp, flags: flags, released: false).forwards
        if capsLockOn && key.flags.isDisjoint(with: [.command, .control, .option]) {
            if !key.isRepeat { capsLetters.insert(key.entry.code) }
            outcome.forwards[0] = withCaps(key)
        }
        outcome.forwards.insert(contentsOf: prefix, at: 0)
        return outcome
    }

    private func releaseLetter(_ key: KeyRouter.Forward) -> KeyRouter.Forward {
        capsLetters.remove(key.entry.code) == nil ? key : withCaps(key)
    }

    private func withCaps(_ key: KeyRouter.Forward) -> KeyRouter.Forward {
        KeyRouter.Forward(entry: key.entry, down: key.down, isRepeat: key.isRepeat, flags: key.flags.union(.capsLock))
    }

    private func resolve(at timestamp: TimeInterval, flags: KeyRouter.Flags, released: Bool) -> KeyRouter.Outcome {
        guard let press else { return .swallow }
        self.press = nil
        guard timestamp >= press.start else { return .swallow }
        if timestamp - press.start >= Self.longPressDuration {
            if released { capsLockOn = press.canLock }
            return .swallow
        }
        if capsLockOn {
            capsLockOn = false
            return .swallow
        }
        return upstream.route(.media(nxKey: KeyRouter.capsLockMediaKey, down: true, isRepeat: false), flags: flags)
    }
}
