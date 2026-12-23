import Foundation

/// 원본 재매핑의 결과가 다른 캡처 구간에 적용되지 않도록 번호를 둔다.
final class CapsLockCapture {
    enum State { case disabled, starting, enabled, restoring }

    static let standInKeyCode: Int64 = 90

    private let remap: CapsLockRemap
    private var generation = 0

    init(remap: CapsLockRemap = CapsLockRemap(log: Log.write)) {
        self.remap = remap
    }

    func start(report: @escaping (State) -> Void) {
        generation += 1
        let ticket = generation
        report(.starting)
        remap.enable { [weak self] enabled in
            DispatchQueue.main.async {
                guard self?.generation == ticket else { return }
                report(enabled ? .enabled : .disabled)
            }
        }
    }

    func stop(done: @escaping () -> Void = {}) {
        generation += 1
        let ticket = generation
        let finish = { [weak self] in
            guard let self, self.generation == ticket else { return }
            self.generation += 1
            done()
        }
        remap.disable { restored in
            if restored { DispatchQueue.main.async(execute: finish) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: finish)
    }

    func finish() {
        let done = DispatchSemaphore(value: 0)
        remap.disable { _ in done.signal() }
        if done.wait(timeout: .now() + 2) == .timedOut {
            Log.write("Caps Lock restore pending at quit")
        }
    }
    func removeLeftover() { remap.removeLeftover() }
}
