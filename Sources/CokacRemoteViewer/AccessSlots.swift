import Foundation

// 1.3.0도 다시 쓰는 목록에는 위치를 넣지 않는다. 복원 기록에는 전후 위치가 모두 필요하다.
struct AccessSlots {
    let file: URL

    private func locations(_ servers: [Server]) -> [String: UUID] {
        var result: [String: UUID] = [:]
        for server in servers {
            result[server.id.uuidString] = server.accessSlot
        }
        return result
    }

    func load(into servers: inout [Server]) throws {
        let saved = try savedData(at: file).map { try JSONDecoder().decode([String: UUID].self, from: $0) } ?? [:]
        for index in servers.indices {
            if let slot = saved[servers[index].id.uuidString] {
                servers[index].accessSlot = slot
            }
        }
        // 목록에 남은 위치는 목록을 다시 쓰기 전에 옮긴다. 옛 버전이 지운 서버의 위치도 뺀다.
        if locations(servers) != saved { try write(servers) }
    }

    func write(_ servers: [Server]) throws {
        try PrivateFile.write(JSONEncoder().encode(locations(servers)), to: file)
    }

    static func listRows(_ servers: [Server]) -> [Server] {
        var rows = servers
        for index in rows.indices { rows[index].accessSlot = nil }
        return rows
    }
}
