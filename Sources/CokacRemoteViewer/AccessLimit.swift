import Foundation

// 횟수는 호스트 전체로 세고 성공한 주소의 기록만 비운다.
final class AccessLimit {
    private let file: URL?
    private let wallTime: () -> Date
    private let uptime: () -> TimeInterval
    private var lastTime: Date
    private var lastUptime: TimeInterval
    private var history: AccessLimitHistory?
    private var dirty = false
    let started: Date

    init(file: URL?, now: @escaping () -> Date, uptime: @escaping () -> TimeInterval) {
        self.file = file
        wallTime = now
        self.uptime = uptime
        let time = now()
        lastUptime = uptime()
        do {
            history = try AccessLimitHistory.read(from: file, at: time)
        } catch {
            Log.write("access limit not read: \((error as NSError).domain) \((error as NSError).code)")
        }
        started = max(time, history?.observedAt ?? time)
        lastTime = started
    }

    func now() -> Date {
        // 시계가 뒤로 가도 남은 대기는 앱 실행 중 흐른 시간만큼 줄어든다.
        let current = uptime()
        lastTime = max(wallTime(), lastTime.addingTimeInterval(max(0, current - lastUptime)))
        lastUptime = current
        return lastTime
    }

    private func save(at time: Date) -> Bool {
        guard var snapshot = history else { return false }
        guard dirty else { return true }
        snapshot.observedAt = time
        do {
            if let file { try PrivateFile.write(JSONEncoder().encode(snapshot), to: file) }
            history = snapshot
            dirty = false
            return true
        } catch {
            Log.write("access limit not saved: \((error as NSError).domain) \((error as NSError).code)")
            return false
        }
    }

    func delay(_ address: String) -> TimeInterval? {
        guard let host = HostAddress.parse(address)?.host else { return 0 }
        let time = now()
        if history?.prune(at: time) == true { dirty = true }
        guard save(at: time), let history else { return nil }
        let recent = history.entries[host] ?? []
        let retry = history.blocked[host]?.timeIntervalSince(time) ?? 0
        let wait = recent.count < 3 ? 0 : recent[recent.count - 3].sent.addingTimeInterval(60).timeIntervalSince(time)
        return max(0, retry, wait)
    }

    func start(_ id: UUID, _ address: String, manual: Bool) -> Bool {
        guard let parsed = HostAddress.parse(address) else { return true }
        let time = now()
        _ = history?.prune(at: time)
        history?.entries[parsed.host, default: []].append(.init(id: id, address: parsed.originText, sent: time))
        dirty = true
        if save(at: time) || manual { return true }
        remove(id, host: parsed.host)
        return false
    }

    private func remove(_ id: UUID, host: String) {
        history?.entries[host]?.removeAll { $0.id == id }
        if history?.entries[host]?.isEmpty == true { history?.entries[host] = nil }
    }

    func finish(_ id: UUID, address: String, _ outcome: AccessOutcome, retryAfter: TimeInterval? = nil) {
        guard let parsed = HostAddress.parse(address), history != nil else { return }
        let host = parsed.host
        let time = now()
        if let seconds = retryAfter {
            let until = time.addingTimeInterval(seconds)
            let previous = history?.blocked[host] ?? until
            history?.blocked[host] = max(until, previous)
            dirty = true
        }
        if outcome == .accepted || outcome == .verified {
            if let recent = history?.entries[host], let index = recent.firstIndex(where: { $0.id == id }) {
                let older = recent[...index].filter { $0.address != parsed.originText }
                let remaining = older + recent.dropFirst(index + 1)
                history?.entries[host] = remaining.isEmpty ? nil : remaining
                dirty = true
            }
        } else if [.retry, .expired, .unsent, .bypassed].contains(outcome) {
            remove(id, host: host)
            dirty = true
        }
        if history?.prune(at: time) == true { dirty = true }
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
