import Foundation

/// 가로채기 한 번의 실제 Caps 상태, 원격 고정과 키별 비트를 함께 관리한다.
final class BareumCapsLock {
    private static let longPressDuration: TimeInterval = 0.5
    private var upstream = KeyRouter()
    private let local: BareumLocalCaps?
    private var initial: Bool?
    private var press: (start: TimeInterval, canLock: Bool)?
    // 글자와 겹쳐 이미 판정했어도 실제 키는 아직 눌려 있을 수 있다.
    private var held = false
    private var restoreUntil: TimeInterval?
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

    func setArmed(_ armed: Bool, canObserve: Bool = false) {
        guard armed != upstream.armed else { return }
        upstream.setArmed(armed)
        if armed {
            checkRestore()
            restoreUntil = nil
            if initial == nil { initial = readLocal() }
            return
        }
        press = nil
        capsLockOn = false
        let changed = restoreLocal()
        guard held, initial != nil, canObserve || !changed else { return closeLocal() }
        restoreUntil = ProcessInfo.processInfo.systemUptime + 2
    }

    private func closeLocal() {
        restoreUntil = nil
        held = false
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

    @discardableResult
    private func restoreLocal() -> Bool {
        guard let initial, let local, let state = readLocal(), state != initial else { return false }
        let restored = local.write(initial) && readLocal() == initial
        if !restored && self.initial != nil { Log.write("Caps Lock: HID restore failed") }
        return true
    }

    // 가로채기가 끝난 뒤에는 원격으로 보내지 않는다. 탭을 끈 동안에는 기존 상태 점검에서 한 번만 복원한다.
    func checkRestore(_ event: KeyRouter.Event? = nil, canObserve: Bool = false,
                      now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let restoreUntil else { return }
        guard now < restoreUntil else { return closeLocal() }
        switch event {
        case .media(KeyRouter.capsLockMediaKey, let down, false):
            if !down { restoreLocal() }
            closeLocal()
        case .flagsChanged(KeyRouter.capsLockKeyCode), .flagsChanged(255), nil:
            if restoreLocal() && !canObserve { closeLocal() }
        default: break
        }
    }

    func passLocal(_ event: KeyRouter.Event) -> Bool {
        checkRestore(event)
        return false
    }

    func forgetSwallowedKeys() { upstream.forgetSwallowedKeys() }

    func isTracking(_ event: KeyRouter.Event) -> Bool { upstream.isTracking(event) }

    func releaseHeldKeys(eatRest: Bool = false) -> [KeyRouter.Forward] {
        upstream.releaseHeldKeys(eatRest: eatRest)
    }

    func route(_ event: KeyRouter.Event, flags: KeyRouter.Flags, timestamp: TimeInterval) -> KeyRouter.Outcome {
        let flags = flags.subtracting(.capsLock)
        guard upstream.armed else {
            checkRestore(event, canObserve: true)
            return upstream.route(event, flags: flags)
        }

        switch event {
        case let .media(key, down, repeated) where key == KeyRouter.capsLockMediaKey:
            restoreLocal()
            guard !repeated else { return .swallow }
            held = down
            if !down { return resolve(at: timestamp, flags: flags) }
            press = (timestamp, capsLockAvailable && (local == nil || initial != nil))
            retryHost?()
            return .swallow
        case .flagsChanged(keyCode: KeyRouter.capsLockKeyCode), .flagsChanged(keyCode: 255):
            // 실제 기록에는 눌림과 뗌 사이뿐 아니라 뗀 뒤에도 255로 상태가 바뀐다.
            restoreLocal()
        default: break
        }

        var outcome = upstream.route(event, flags: flags)
        guard let key = outcome.forwards.first, key.entry.code.hasPrefix("Key") else { return outcome }
        // 원본이 받아들인 글자 눌림만 판정한다. 되풀이와 뗌은 원래 짝을 따라간다.
        if key.down && !key.isRepeat && press != nil {
            let prefix = resolve(at: timestamp, flags: flags)
            outcome.forwards.insert(contentsOf: prefix.forwards, at: 0)
        }
        if capsLockOn && key.flags.isDisjoint(with: [.command, .control, .option]) {
            outcome.forwards = [KeyRouter.Forward(entry: key.entry, down: key.down, isRepeat: key.isRepeat,
                                                  flags: key.flags.union(.capsLock))]
        }
        return outcome
    }

    private func resolve(at timestamp: TimeInterval, flags: KeyRouter.Flags) -> KeyRouter.Outcome {
        guard let press else { return .swallow }
        self.press = nil
        guard timestamp >= press.start else { return .swallow }
        if timestamp - press.start >= Self.longPressDuration {
            capsLockOn = press.canLock
            return .swallow
        }
        if capsLockOn {
            capsLockOn = false
            return .swallow
        }
        return upstream.route(.media(nxKey: KeyRouter.capsLockMediaKey, down: true, isRepeat: false), flags: flags)
    }
}
