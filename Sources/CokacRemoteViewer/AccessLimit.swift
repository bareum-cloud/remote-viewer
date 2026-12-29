import Foundation

// 횟수는 호스트 전체로 세고 성공한 주소의 기록만 비운다.
final class AccessLimit {
    private let file: URL?
    private let wallTime: () -> Date
    private let uptime: () -> TimeInterval
    private var lastTime: Date
    private var lastUptime: TimeInterval
    private var history: AccessLimitHistory
    private var loaded = false
    private var dirty = false
    private(set) var started: Date

    init(file: URL?, now: @escaping () -> Date, uptime: @escaping () -> TimeInterval) {
        self.file = file
        wallTime = now
        self.uptime = uptime
        let time = now()
        lastUptime = uptime()
        history = AccessLimitHistory(observedAt: time)
        lastTime = time
        started = time
        loadIfNeeded()
        started = lastTime
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        guard let file else { loaded = true; return }
        let result = readSaved {
            try savedData(at: file).map { try JSONDecoder().decode(AccessLimitHistory.self, from: $0) }
        }
        switch result {
        case .value(var saved):
            // 읽기가 막힌 동안 직접 보낸 시도와 받은 대기 시간도 지킨다.
            saved.entries.merge(history.entries, uniquingKeysWith: +)
            saved.blocked.merge(history.blocked, uniquingKeysWith: max)
            history = saved
            lastTime = max(lastTime, saved.observedAt)
        case .missing:
            break
        case let .unreadable(error):
            Log.write("access limit not read: \((error as NSError).domain) \((error as NSError).code)")
            guard error is DecodingError else { return }
            history.recoveryUntil = lastTime.addingTimeInterval(AccessLimitHistory.window)
            dirty = true
        }
        loaded = true
        _ = save(at: lastTime)
    }

    func now() -> Date {
        // 시계가 뒤로 가도 남은 대기는 앱 실행 중 흐른 시간만큼 줄어든다.
        let current = uptime()
        lastTime = max(wallTime(), lastTime.addingTimeInterval(max(0, current - lastUptime)))
        lastUptime = current
        loadIfNeeded()
        return lastTime
    }

    private func save(at time: Date) -> Bool {
        guard loaded else { return false }
        guard dirty else { return true }
        history.observedAt = time
        do {
            if let file { try PrivateFile.write(JSONEncoder().encode(history), to: file) }
            dirty = false
            return true
        } catch {
            Log.write("access limit not saved: \((error as NSError).domain) \((error as NSError).code)")
            return false
        }
    }

    func delay(_ address: String) -> TimeInterval? {
        guard let host = HostAddress.parse(address)?.host else { return 0 }
        let current = now()
        if history.prune(at: current) { dirty = true }
        guard save(at: current) else { return nil }
        let recent = history.entries[host] ?? []
        let retry = history.blocked[host]?.timeIntervalSince(current) ?? 0
        let recovery = history.recoveryUntil?.timeIntervalSince(current) ?? 0
        let wait = recent.count < 3 ? 0 : recent[recent.count - 3].sent.addingTimeInterval(AccessLimitHistory.window).timeIntervalSince(current)
        return max(0, retry, wait, recovery)
    }

    func start(_ id: UUID, _ address: String, manual: Bool) -> Bool {
        guard let parsed = HostAddress.parse(address) else { return true }
        let time = now()
        _ = history.prune(at: time)
        history.entries[parsed.host, default: []].append(.init(id: id, address: parsed.originText, sent: time))
        dirty = true
        if save(at: time) || manual { return true }
        remove(id, host: parsed.host)
        return false
    }

    private func remove(_ id: UUID, host: String) {
        history.entries[host]?.removeAll { $0.id == id }
        if history.entries[host]?.isEmpty == true { history.entries[host] = nil }
    }

    func finish(_ id: UUID, address: String, _ outcome: AccessOutcome, retryAfter: TimeInterval? = nil) {
        guard let parsed = HostAddress.parse(address) else { return }
        let host = parsed.host
        let time = now()
        if let seconds = retryAfter {
            let until = time.addingTimeInterval(seconds)
            let previous = history.blocked[host] ?? until
            history.blocked[host] = max(until, previous)
            dirty = true
        }
        if outcome == .accepted || outcome == .verified {
            if let recent = history.entries[host], let index = recent.firstIndex(where: { $0.id == id }) {
                // 복구 대기 중에는 직접 입력한 시도만 시작할 수 있다.
                history.recoveryUntil = nil
                let older = recent[...index].filter { $0.address != parsed.originText }
                let remaining = older + recent.dropFirst(index + 1)
                history.entries[host] = remaining.isEmpty ? nil : remaining
                dirty = true
            }
        } else if [.retry, .expired, .unsent, .bypassed].contains(outcome) {
            remove(id, host: host)
            dirty = true
        }
        if history.prune(at: time) { dirty = true }
        _ = save(at: time)
    }
}

struct AccessReply {
    let outcome: AccessOutcome
    let retryAfter: TimeInterval?

    init(_ value: String?) {
        if let value, value.hasPrefix("limited:"), let seconds = Double(value.dropFirst(8)),
           seconds.isFinite, seconds >= 0 {
            outcome = .retry
            retryAfter = seconds
        } else {
            outcome = value.flatMap(AccessOutcome.init(rawValue:)) ?? .unknown
            retryAfter = nil
        }
    }
}
