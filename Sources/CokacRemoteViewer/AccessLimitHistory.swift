import Foundation

struct AccessLimitHistory: Codable {
    static let window: TimeInterval = 60
    struct Entry: Codable {
        let id: UUID
        let address: String
        let sent: Date
    }

    var entries: [String: [Entry]] = [:]
    var blocked: [String: Date] = [:]
    var observedAt: Date

    // 손상된 기록을 대신하는 대기 기한도 저장해 재시작 때 처음부터 기다리지 않는다.
    var recoveryUntil: Date?
    var recoveredHosts: Set<String>?

    func recoveryDelay(for host: String, at time: Date) -> TimeInterval {
        guard let recoveryUntil, recoveredHosts?.contains(host) != true else { return 0 }
        return recoveryUntil.timeIntervalSince(time)
    }

    mutating func recover(_ host: String) {
        guard recoveryUntil != nil else { return }
        if recoveredHosts == nil { recoveredHosts = [] }
        recoveredHosts?.insert(host)
    }

    mutating func prune(at time: Date) -> Bool {
        var changed = false
        if let recoveryUntil, recoveryUntil <= time {
            self.recoveryUntil = nil
            recoveredHosts = nil
            changed = true
        }
        for (host, all) in entries {
            let recent = all.filter { time.timeIntervalSince($0.sent) < Self.window }
            if recent.count != all.count {
                entries[host] = recent.isEmpty ? nil : recent
                changed = true
            }
        }
        let active = blocked.filter { $0.value > time }
        if active.count != blocked.count {
            blocked = active
            changed = true
        }
        return changed
    }
}
