import Foundation

protocol RestoreStorage: AccessCodeStore {
    func hasJournal() throws -> Bool
    func readJournal() throws -> Data?
    func putJournal(_ data: Data?) throws
}

final class RestoreState {
    enum Status { case clean, undone, blocked }
    var status: Status = .clean
    // 기록 자체를 읽지 못한 때만 대상 서버를 알 수 없다.
    var affected: Set<UUID>?

    func blocks(_ id: UUID) -> Bool { status == .blocked && (affected?.contains(id) ?? true) }

    func check(_ id: UUID) throws {
        if blocks(id) { throw AccessRestore.Problem.unfinished }
    }
}

extension AccessLedger {
    func writeAccess(_ value: AccessCode?, for server: Server, codes: AccessCodeStore) throws {
        try codes.put(value, for: server)
        changed(server)
    }

    func recoverBeforeOpening(store: ServerStore, codes: AccessCodeStore) {
        guard let vault = codes as? RestoreStorage else { return }
        _ = AccessRestore(store: store, codes: vault, access: self).recover()
    }
}

extension ViewerController {
    var restore: AccessRestore? {
        guard let vault = codes as? RestoreStorage else { return nil }
        return AccessRestore(store: store, codes: vault, access: access)
    }
}

struct AccessRestore {
    enum Problem: Error { case stale, failed, unfinished }
    let store: ServerStore
    let codes: RestoreStorage
    let access: AccessLedger
    var status: RestoreState.Status { store.restoreState.status }

    init(store: ServerStore, codes: RestoreStorage, access: AccessLedger) {
        self.store = store
        self.codes = codes
        self.access = access
        access.restoreState = store.restoreState
    }

    private func checkReady() throws {
        guard status != .blocked, try !codes.hasJournal() else { throw Problem.unfinished }
        try store.requireLoadedList()
    }

    func backup() throws -> AccessBackup {
        try checkReady()
        return try AccessBackup(servers: store.servers, codes: codes)
    }

    struct Preview {
        fileprivate let changes: [RestoreJournal.Change]
        var additions: Int { changes.filter(\.added).count }
        var fills: Int { changes.filter { !$0.added && !$0.conflict }.count }
        var conflicts: Int { changes.filter(\.conflict).count }
    }

    func preview(_ backup: AccessBackup) throws -> Preview {
        try checkReady()
        var changes: [RestoreJournal.Change] = []
        for row in backup.rows {
            if let existing = store.server(address: row.address) {
                guard let value = row.code else { continue }
                let old = try codes.get(existing)
                guard !AccessCode.equivalent(old?.code, value) else { continue }
                changes.append(.init(server: existing, added: false, before: old, code: value))
            } else {
                changes.append(.init(server: row.server, added: true, before: nil, code: row.code))
            }
        }
        return Preview(changes: changes)
    }

    func apply(_ preview: Preview, replaceDifferent: Bool = false) throws {
        try checkReady()
        let changes = preview.changes.filter { replaceDifferent || !$0.conflict }
        guard !changes.isEmpty else { return }
        // 확인 창을 띄운 사이에 달라진 값을 덮지 않는다.
        for change in changes {
            let server = change.server
            guard store.server(address: server.address) == (change.added ? nil : server),
                  store.server(id: server.id) == (change.added ? nil : server),
                  try codes.get(server) == change.before else { throw Problem.stale }
        }
        let journal = RestoreJournal(changes: changes)
        try codes.putJournal(JSONEncoder().encode(journal))
        do {
            try store.restoreServers(adding: changes.filter(\.added).map(\.server))
            for change in changes {
                if let code = change.code {
                    try write(AccessCode(code), for: change.server)
                }
            }
            try codes.putJournal(nil)
        } catch {
            guard recover() == .undone else { throw Problem.unfinished }
            throw Problem.failed
        }
    }

    func write(_ value: AccessCode?, for server: Server) throws {
        try access.writeAccess(value, for: server, codes: codes)
        access.savedInEditor(server)
    }
}
