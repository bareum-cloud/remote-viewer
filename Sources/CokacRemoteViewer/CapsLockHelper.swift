import Foundation

extension CapsLockRemap {
    // 보조 프로세스가 변경 전 배열을 읽고 적용과 복구를 순서대로 실행한다.
    static func runHelperIfRequested() {
        let args = CommandLine.arguments
        guard args.count == 3, args[1] == "--caps-lock-helper" else { return }
        #if !DEBUG
        guard args[2] == "/usr/bin/hidutil" else { exit(2) }
        #endif
        for sig in [SIGHUP, SIGTERM, SIGINT, SIGPIPE] { signal(sig, SIG_IGN) }
        let driver = CapsLockRemap(tool: args[2]) { _ in }
        exit(driver.holdMapping() ? 0 : 1)
    }

    private func holdMapping() -> Bool {
        guard let before = read(), let saved = original(of: before),
              !saved.contains(where: { $0.source == Self.standIn.source }) else { return false }
        let updated = saved + [Self.standIn]
        if run(["property", "--set", Self.json(updated)]) != nil,
           let now = read(), now.contains(updated) {
            // 부모가 먼저 죽었으면 쓰기가 실패한다. 이때도 반드시 복구한다.
            var ready: UInt8 = 1
            if Darwin.write(STDOUT_FILENO, &ready, 1) == 1 {
                _ = FileHandle.standardInput.readDataToEndOfFile()
            }
        }
        return restore(saved)
    }

    func restore(_ saved: [Pair]) -> Bool {
        for attempt in 0..<3 {
            if attempt > 0 { usleep(100_000) }
            _ = run(["property", "--set", Self.json(saved)])
            if let now = read(), (saved.isEmpty ? now.isEmpty : !now.isEmpty && now.allSatisfy({ $0 == saved })) {
                return true
            }
        }
        return false
    }

    static func helperProcess(tool: String, hold: Pipe, ready: Pipe) -> Process {
        let process = Process()
        let bundle = Bundle(for: CapsLockRemap.self)
        process.executableURL = bundle.bundleURL.pathExtension == "xctest"
            ? bundle.bundleURL.deletingLastPathComponent().appendingPathComponent("CokacRemoteViewer")
            : Bundle.main.executableURL
        process.arguments = ["--caps-lock-helper", tool]
        process.standardInput = hold
        process.standardOutput = ready
        process.standardError = FileHandle.nullDevice
        return process
    }
}
