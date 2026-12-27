import Foundation

/// 가로채기 한 번의 실제 Caps 상태, 원격 고정과 키별 비트를 함께 관리한다.
final class BareumCapsLock {
    private static let longPressDuration: TimeInterval = 0.5
    private var upstream = KeyRouter()
    private let local: BareumLocalCaps?
    private var initial: Bool?
    private var press: (start: TimeInterval, canLock: Bool, deadline: DispatchWorkItem)?
    var verifyTap: () -> Bool = { true }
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

    @discardableResult
    func setArmed(_ armed: Bool) -> Bool {
        guard armed != upstream.armed else { return true }
        if armed, let local {
            guard let state = local.read() else {
                Log.write("Caps Lock: cannot read initial HID state")
                local.close()
                return false
            }
            initial = state
        }
        upstream.setArmed(armed)
        if !armed {
            cancelPress()
            restoreLocal()
            initial = nil
            local?.close()
            capsLockOn = false
        }
        return true
    }

    private func restoreLocal() {
        guard let initial, let local, local.read() != initial else { return }
        if !local.write(initial) || local.read() != initial {
            Log.write("Caps Lock: HID restore failed")
        }
    }

    func forgetSwallowedKeys() { upstream.forgetSwallowedKeys() }

    func isTracking(_ event: KeyRouter.Event) -> Bool { upstream.isTracking(event) }

    func releaseHeldKeys(eatRest: Bool = false) -> [KeyRouter.Forward] {
        upstream.releaseHeldKeys(eatRest: eatRest)
    }

    func route(_ event: KeyRouter.Event, flags: KeyRouter.Flags, timestamp: TimeInterval) -> KeyRouter.Outcome {
        let flags = flags.subtracting(.capsLock)
        guard upstream.armed else { return upstream.route(event, flags: flags) }

        switch event {
        case let .media(key, down, repeated) where key == KeyRouter.capsLockMediaKey:
            restoreLocal()
            if !down { return resolve(at: timestamp, flags: flags) }
            if !repeated { beginPress(at: timestamp) }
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

    private func beginPress(at timestamp: TimeInterval) {
        cancelPress()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.verifyTap() else { return }
            self.restoreLocal()
            self.finishHold()
        }
        press = (timestamp, capsLockAvailable, work)
        let remaining = timestamp + Self.longPressDuration - ProcessInfo.processInfo.systemUptime
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, remaining), execute: work)
    }

    private func cancelPress() {
        press?.deadline.cancel()
        press = nil
    }

    private func finishHold() {
        guard let press else { return }
        cancelPress()
        capsLockOn = press.canLock
    }

    private func resolve(at timestamp: TimeInterval, flags: KeyRouter.Flags) -> KeyRouter.Outcome {
        guard let start = press?.start else { return .swallow }
        guard timestamp >= start else { cancelPress(); return .swallow }
        // 메인 큐가 바빠 타이머보다 먼저 들어온 글자와 뗌도 같은 경계에서 처리한다.
        if timestamp - start >= Self.longPressDuration {
            finishHold()
            return .swallow
        }
        cancelPress()
        if capsLockOn {
            capsLockOn = false
            return .swallow
        }
        return upstream.route(.media(nxKey: KeyRouter.capsLockMediaKey, down: true, isRepeat: false), flags: flags)
    }
}
