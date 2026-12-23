import Foundation

/// 종료 통지를 미리 등록한다. 복구 큐를 기다리는 주 스레드의 실행 루프에 기대지 않는다.
final class CapsLockProcess {
    private let process: Process
    private let exited = DispatchSemaphore(value: 0)

    init(_ process: Process) throws {
        self.process = process
        process.terminationHandler = { [exited] _ in exited.signal() }
        try process.run()
    }

    func waitForExit() -> Int32 {
        exited.wait()
        return process.terminationStatus
    }
}
