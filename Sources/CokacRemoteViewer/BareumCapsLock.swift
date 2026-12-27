import Foundation

struct BareumKeyRouter {
    private static let longPressDuration: TimeInterval = 0.5

    private var upstream = KeyRouter()
    private var capsPressedAt: TimeInterval?
    private(set) var capsLockOn = false

    var capsLockAvailable = true {
        didSet {
            if capsLockAvailable != oldValue { resetCapsLock() }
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

    mutating func setArmed(_ armed: Bool) {
        upstream.setArmed(armed)
        if !armed { resetCapsLock() }
    }

    mutating func forgetSwallowedKeys() { upstream.forgetSwallowedKeys() }

    func isTracking(_ event: KeyRouter.Event) -> Bool { upstream.isTracking(event) }

    mutating func releaseHeldKeys(eatRest: Bool = false) -> [KeyRouter.Forward] {
        upstream.releaseHeldKeys(eatRest: eatRest)
    }

    mutating func route(_ event: KeyRouter.Event, flags: KeyRouter.Flags, timestamp: TimeInterval)
        -> (outcome: KeyRouter.Outcome, capsChanged: Bool) {
        let flags = flags.subtracting(.capsLock)
        if case let .media(nxKey, down, isRepeat) = event, nxKey == KeyRouter.capsLockMediaKey, upstream.armed {
            let wasOn = capsLockOn
            let outcome = handleCapsLock(down: down, isRepeat: isRepeat, flags: flags, timestamp: timestamp)
            return (outcome, wasOn != capsLockOn)
        }

        var outcome = upstream.route(event, flags: flags)
        if capsLockOn {
            outcome.forwards = outcome.forwards.map { key in
                guard key.entry.code.hasPrefix("Key") else { return key }
                return KeyRouter.Forward(entry: key.entry, down: key.down, isRepeat: key.isRepeat,
                                         flags: key.flags.union(.capsLock))
            }
        }
        return (outcome, false)
    }

    private mutating func handleCapsLock(down: Bool, isRepeat: Bool,
                                         flags: KeyRouter.Flags, timestamp: TimeInterval) -> KeyRouter.Outcome {
        if down {
            if !isRepeat { capsPressedAt = timestamp }
            return .swallow
        }
        defer { capsPressedAt = nil }
        guard let started = capsPressedAt, timestamp >= started else { return .swallow }
        if timestamp - started >= Self.longPressDuration {
            capsLockOn = capsLockAvailable
            return .swallow
        }
        if capsLockOn {
            capsLockOn = false
            return .swallow
        }

        // 원본 라우터는 눌림에서 현재 서버의 한/영 키 조합을 만든다.
        return upstream.route(.media(nxKey: KeyRouter.capsLockMediaKey, down: true, isRepeat: false), flags: flags)
    }

    private mutating func resetCapsLock() {
        capsPressedAt = nil
        capsLockOn = false
    }
}
