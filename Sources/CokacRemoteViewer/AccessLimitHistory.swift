import Foundation

struct AccessLimitHistory: Codable {
    struct Entry: Codable {
        let id: UUID
        let address: String
        let sent: Date
    }

    var entries: [String: [Entry]] = [:]
    var blocked: [String: Date] = [:]
    var observedAt: Date

    static func read(from file: URL?, at time: Date) throws -> Self {
        guard let file else { return Self(observedAt: time) }
        do {
            let data = try Data(contentsOf: file)
            return try JSONDecoder().decode(Self.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Self(observedAt: time)
        }
    }

    mutating func prune(at time: Date) -> Bool {
        var changed = false
        for (host, all) in entries {
            let recent = all.filter { time.timeIntervalSince($0.sent) < 60 }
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
