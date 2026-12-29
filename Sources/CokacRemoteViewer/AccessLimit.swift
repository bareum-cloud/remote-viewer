import Foundation

// 횟수는 호스트 전체로 세고 성공한 주소의 기록만 비운다.
final class AccessLimit {
    private struct Entry {
        let id: UUID
        let address: String
        let sent: Date
    }
    private var entries: [String: [Entry]] = [:]
    private var blocked: [String: Date] = [:]
    let now: () -> Date
    let started: Date

    init(now: @escaping () -> Date) {
        self.now = now
        started = now()
    }

    func delay(_ address: String) -> TimeInterval {
        guard let host = HostAddress.parse(address)?.host else { return 0 }
        let time = now()
        let recent = (entries[host] ?? []).filter { time.timeIntervalSince($0.sent) < 60 }
        entries[host] = recent
        let retry = blocked[host]?.timeIntervalSince(time) ?? 0
        let wait = recent.count < 3 ? 0 : recent[recent.count - 3].sent.addingTimeInterval(60).timeIntervalSince(time)
        return max(0, retry, wait)
    }

    func start(_ id: UUID, _ address: String) {
        guard let host = HostAddress.parse(address)?.host else { return }
        _ = delay(address)
        entries[host, default: []].append(Entry(id: id, address: address, sent: now()))
    }

    func finish(_ attempt: AccessAttempt, _ outcome: AccessOutcome, retryAfter: TimeInterval?) {
        guard let host = HostAddress.parse(attempt.origin)?.host else { return }
        if let seconds = retryAfter {
            let until = now().addingTimeInterval(seconds)
            blocked[host] = max(until, blocked[host] ?? until)
        }
        if outcome.success {
            guard let sent = entries[host]?.first(where: { $0.id == attempt.id })?.sent else { return }
            entries[host]?.removeAll { $0.address == attempt.origin && $0.sent <= sent }
        } else if [.retry, .expired, .unsent].contains(outcome) {
            entries[host]?.removeAll { $0.id == attempt.id }
        }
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
