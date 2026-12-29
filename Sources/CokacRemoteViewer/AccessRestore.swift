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
        // 새 작업은 옮겨 둔 목록에서 시작할 수 있다. 복원 기록을 되돌릴 때는 옮겨 둔 목록을 믿지 않는다.
        try store.requireLoadedList(allowSetAside: true)
    }

    func backup() throws -> AccessBackup {
        try checkReady()
        return try AccessBackup(servers: store.servers, codes: codes)
    }

    struct Preview {
        fileprivate let changes: [RestoreJournal.Change]
        var additions: Int { changes.filter(\.added).count }
        var fills: Int { changes.filter { !$0.added && !$0.conflict && $0.unreadableSource == nil }.count }
        var conflicts: Int { changes.filter(\.conflict).count }
        var unreadable: [Server] { changes.compactMap(\.unreadableSource) }
    }

    func preview(_ backup: AccessBackup) throws -> Preview {
        try checkReady()
        var changes: [RestoreJournal.Change] = []
        for row in backup.rows {
            if let existing = store.server(address: row.address) {
                guard let value = row.code else { continue }
                switch readSaved({ try codes.get(existing) }) {
                case let .value(old):
                    guard !AccessCode.equivalent(old.code, value) else { continue }
                    changes.append(.init(server: existing, added: false, before: old, code: value))
                case .missing:
                    changes.append(.init(server: existing, added: false, before: nil, code: value))
                case .unreadable:
                    // 이전 값을 기록할 수 없으므로 새 항목에만 쓴다. 되돌릴 때는 원래 항목을 다시 가리킨다.
                    var destination = existing
                    destination.accessSlot = UUID()
                    changes.append(.init(server: destination, added: false, before: nil, code: value,
                                         unreadableSource: existing))
                }
            } else {
                changes.append(.init(server: row.server, added: true, before: nil, code: row.code))
            }
        }
        return Preview(changes: changes)
    }

    func apply(_ preview: Preview, replaceDifferent: Bool = false, replaceUnreadable: Set<UUID> = []) throws {
        try checkReady()
        let changes = preview.changes.filter { change in
            if let source = change.unreadableSource { return replaceUnreadable.contains(source.id) }
            return replaceDifferent || !change.conflict
        }
        guard !changes.isEmpty else { return }
        // 확인 창을 띄운 사이에 달라진 값을 덮지 않는다.
        for change in changes {
            let server = change.server
            let expected = change.added ? nil : (change.unreadableSource ?? server)
            guard store.server(address: server.address) == expected,
                  store.server(id: server.id) == expected else { throw Problem.stale }
            if let source = change.unreadableSource {
                guard case .unreadable = readSaved({ try codes.get(source) }) else { throw Problem.stale }
            }
            guard try codes.get(server) == change.before else { throw Problem.stale }
        }
        let journal = RestoreJournal(changes: changes)
        try codes.putJournal(JSONEncoder().encode(journal))
        do {
            try store.restoreServers(adding: changes.filter(\.added).map(\.server),
                                     replacing: changes.filter { $0.unreadableSource != nil }.map(\.server))
            for change in changes {
                if let code = change.code {
                    try write(AccessCode(code), for: change.server)
                    if let source = change.unreadableSource { access.changed(source) }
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
