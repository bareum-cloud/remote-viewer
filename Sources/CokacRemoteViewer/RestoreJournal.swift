import Foundation

struct RestoreJournal: Codable {
    struct Change: Codable {
        let server: Server
        let added: Bool
        let before: AccessCode?
        let code: String?
        var unreadableSource: Server?
        var conflict: Bool { !added && before != nil && before?.confirmedRejection != true }
    }

    struct Decision: Codable {
        enum Action: String, Codable { case keep, replace, remove, relink }
        let action: Action
        let from: String?
        let to: String?

        // 이전 앱의 접속으로 거절이나 미결 표시만 달라질 수 있다.
        func matches(_ code: String?) -> Bool {
            AccessCode.equivalent(code, from) || AccessCode.equivalent(code, to)
        }
    }

    let changes: [Change]
    var decisions: [Decision]?
}

extension AccessRestore {
    @discardableResult
    func recover() -> RestoreState.Status {
        let state = store.restoreState
        do {
            let result = readSaved { () throws -> RestoreJournal? in
                guard try codes.hasJournal() else { return nil }
                guard let data = try codes.readJournal() else { throw Problem.unfinished }
                return try JSONDecoder().decode(RestoreJournal.self, from: data)
            }
            var journal: RestoreJournal
            switch result {
            case let .value(record): journal = record
            case .missing:
                state.status = .clean
                state.affected = nil
                return .clean
            case let .unreadable(error):
                state.affected = nil
                throw error
            }
            state.affected = Set(journal.changes.map { $0.server.id })
            try store.requireLoadedList(existing: journal.changes.contains { !$0.added })
            if journal.decisions == nil {
                journal.decisions = try journal.changes.map(decide)
                try codes.putJournal(JSONEncoder().encode(journal))
            }
            guard let decisions = journal.decisions, decisions.count == journal.changes.count else {
                throw Problem.unfinished
            }
            let pairs = zip(journal.changes, decisions)
            for (change, decision) in pairs where decision.action == .replace {
                let server = change.server
                guard store.server(id: server.id)?.accessAccount == server.accessAccount,
                      decision.matches(try codes.get(server)?.code) else { continue }
                try write(change.before, for: server)
            }
            // 목록을 먼저 지운 뒤 꺼져도 기록의 서버 번호로 나머지 코드를 찾는다.
            let removals = try pairs.compactMap { change, decision -> Server? in
                guard decision.action == .remove else { return nil }
                let current = store.server(id: change.server.id)
                guard current == nil || current == change.server,
                      decision.matches(try codes.get(change.server)?.code) else { return nil }
                return change.server
            }
            // 이미 원래 항목으로 돌아간 뒤 꺼졌다면 새 항목 정리만 마친다.
            var sources: [Server] = []
            var discarded: [Server] = []
            for (change, decision) in pairs where decision.action == .relink {
                guard let source = change.unreadableSource else { throw Problem.unfinished }
                let current = store.server(id: source.id)
                guard current == source || current == change.server,
                      decision.matches(try codes.get(change.server)?.code) else { continue }
                if current == change.server { sources.append(source) }
                discarded.append(change.server)
            }
            try store.restoreServers(removing: Set(removals.compactMap { store.server(id: $0.id)?.id }),
                                     replacing: sources)
            for server in removals + discarded where try codes.get(server) != nil {
                try write(nil, for: server)
            }
            try codes.putJournal(nil)
            state.affected = nil
            state.status = .undone
        } catch {
            state.status = .blocked
            access.log("restore blocked \((error as NSError).code)")
        }
        return state.status
    }

    private func decide(_ change: RestoreJournal.Change) throws -> RestoreJournal.Decision {
        let server = change.server
        let current = store.server(id: server.id)
        if change.unreadableSource != nil {
            guard current == server else { return .init(action: .keep, from: nil, to: nil) }
            let code = try codes.get(server)?.code
            let unchanged = code == nil || AccessCode.equivalent(code, change.code)
            return .init(action: unchanged ? .relink : .keep, from: code, to: nil)
        }
        let code = try codes.get(server)?.code
        if change.added, current == server, code == nil || AccessCode.equivalent(code, change.code) {
            return .init(action: .remove, from: code, to: nil)
        }
        if !change.added, current?.accessAccount == server.accessAccount, AccessCode.equivalent(code, change.code) {
            return .init(action: .replace, from: code, to: change.before?.code)
        }
        return .init(action: .keep, from: code, to: code)
    }
}
