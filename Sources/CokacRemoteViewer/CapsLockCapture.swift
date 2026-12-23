import Foundation

/// 원본 재매핑의 결과가 다른 캡처 구간에 적용되지 않도록 번호를 둔다.
final class CapsLockCapture {
    enum State { case disabled, starting, enabled }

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

    func stop() {
        generation += 1
        remap.disable()
    }

    func finish() { remap.finish() }
    func removeLeftover() { remap.removeLeftover() }
}
