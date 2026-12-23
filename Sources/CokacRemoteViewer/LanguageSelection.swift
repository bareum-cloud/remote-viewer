import Foundation

extension LanguageKey {
    func resolved(hostSupportsCapsLock: Bool) -> LanguageKey {
        guard self == .auto else { return self }
        return hostSupportsCapsLock ? .capsLock : .controlOptionSpace
    }
}

enum ServerListMigration {
    static let version = 1

    static func upgrade(_ servers: [Server]) -> [Server] {
        servers.map { server in
            guard server.kind == .mac, server.languageKey == .controlOptionSpace else { return server }
            var updated = server
            updated.languageKey = .auto
            return updated
        }
    }

    static func backupURL(nextTo file: URL) -> URL {
        file.deletingLastPathComponent().appendingPathComponent("servers.before-1.2-\(UUID().uuidString).json")
    }
}
