// Bareum — 한 연결의 재시도와 서버에 저장된 한 레코드의 수명은 서로 다르다.
import AppKit

final class AccessFlow {
    enum Use: Equatable { case automatic(UUID), manual }
    var use: Use?
    var used: Bool { use != nil }
    var reserving = false

    func undoAutomatic(_ id: UUID) -> Bool {
        guard use == .automatic(id) else { return false }
        use = nil
        return true
    }
}

enum AccessFormKind: String {
    case single, six

    func submitted(_ source: String) -> String? {
        let raw = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if self == .single { return raw }
        if raw.utf8.count > 6 && raw.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            return raw
        }
        let compact = raw.filter { !$0.isWhitespace && $0 != "-" }
        guard compact.utf8.count == 6, compact.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return compact.uppercased()
    }
}

enum AccessOutcome: String {
    case accepted, denied, expired, retry, unknown, unsent

    var message: String {
        switch self {
        case .accepted: return Strings.connecting
        case .denied: return Strings.accessRejected
        case .expired: return Strings.accessExpired
        case .retry: return Strings.accessRetry
        case .unknown: return Strings.accessPending
        case .unsent: return ""
        }
    }
}

struct AccessAttempt {
    enum Source { case manual, link, saved }
    let id: UUID
    let document: String
    let sessionID: Int
    let source: Source
    let token: String
    let server: Server?
    let generation: Int
    let record: AccessCode?
    let previousPending: UUID?
    let matches: Bool
}

// 저장소 변경과 최신 요청 번호는 메인 스레드에서만 바꾼다.
final class AccessLedger {
    private var generations: [String:Int] = [:]
    private var latest: [String:UUID] = [:]

    func changed(_ server: Server) {
        generations[server.accessAccount, default: 0] += 1
        latest[server.accessAccount] = nil
    }

    func begin(sessionID: Int, document: String, server: Server?, kind: AccessFormKind,
               manual: String? = nil, link: String? = nil, codes: AccessCodeStore) throws -> AccessAttempt? {
        var record = try server.flatMap { try codes.get($0) }
        let saved = record.flatMap { kind.submitted($0.code) }
        let automatic = link.map { kind.submitted($0) } ?? saved
        guard let token = manual ?? automatic, !token.isEmpty else { return nil }
        // 수동 요청 본문은 그대로 보존하고 비교할 때만 양쪽에 같은 규칙을 적용한다.
        let matches = saved != nil && kind.submitted(token) == saved
        let id = UUID()
        let previousPending = record?.pending
        if let server, matches {
            // 직접 입력만 보류 중인 값을 다시 시도할 수 있다. 전송 전 기록은 모두 같다.
            guard manual != nil || (record?.rejected == false && record?.pending == nil) else { return nil }
            record?.pending = id
            try codes.put(record, for: server)
            changed(server)
        }
        if let server, matches || manual != nil { latest[server.accessAccount] = id }
        return AccessAttempt(id: id, document: document, sessionID: sessionID,
                             source: manual != nil ? .manual : link == nil ? .saved : .link,
                             token: token, server: server, generation: server.flatMap { generations[$0.accessAccount] } ?? 0,
                             record: record, previousPending: previousPending, matches: matches)
    }

    func valid(_ attempt: AccessAttempt, live: Server?, codes: AccessCodeStore) throws -> Bool {
        guard let server = attempt.server, server.id == live?.id, server.address == live?.address,
              generations[server.accessAccount, default: 0] == attempt.generation,
              latest[server.accessAccount] == attempt.id else { return false }
        return try codes.get(server) == attempt.record
    }

    enum Action { case none, ask, edit }

    func complete(_ attempt: AccessAttempt, _ outcome: AccessOutcome, live: Server?,
                  codes: AccessCodeStore) throws -> Action {
        guard try valid(attempt, live: live, codes: codes), let live else { return .none }
        guard attempt.matches, var record = attempt.record else {
            return outcome == .accepted && attempt.source == .manual ? .ask : .none
        }
        guard record.pending == attempt.id else { return .none }
        switch outcome {
        case .accepted, .denied:
            record.rejected = outcome == .denied
            record.pending = nil
        case .expired, .retry, .unsent:
            // 직접 재시도에 대한 일시 오류로 앞선 미결을 풀지 않는다.
            record.pending = attempt.previousPending
        case .unknown: return .none
        }
        try codes.put(record, for: live)
        changed(live)
        return outcome == .denied ? .edit : .none
    }
}

extension ViewerController {
    func writeAccess(_ value: AccessCode?, for server: Server) throws {
        try codes.put(value, for: server)
        access.changed(server)
    }

    func loginServer(_ session: RemoteSession) -> Server? {
        guard session === current, let id = session.serverID, let server = store.server(id: id),
              server.address == session.origin.absoluteString else { return nil }
        return server
    }

    private func showing(_ attempt: AccessAttempt) -> Bool {
        currentID == attempt.sessionID && current?.loginDocument == attempt.document && screenVisible && !quitting
    }

    // 떠나는 중에도 저장부터 끝낸다. 새 값은 같은 화면에서 동의받아야 한다.
    func completeLogin(_ attempt: AccessAttempt, outcome: AccessOutcome) {
        guard let server = attempt.server else { return }
        do {
            let action = try access.complete(attempt, outcome, live: store.server(id: server.id), codes: codes)
            guard showing(attempt), window.attachedSheet == nil, let live = store.server(id: server.id) else { return }
            switch action {
            case .none: break
            case .edit: edit(live)
            case .ask:
                let alert = NSAlert()
                alert.messageText = Strings.saveAccess
                alert.informativeText = HostAddress.displayText(live.address)
                alert.addButton(withTitle: Strings.save)
                alert.addButton(withTitle: Strings.skipSave)
                present(alert) { [weak self] response in
                    guard response == .alertFirstButtonReturn, let self, self.showing(attempt) else { return }
                    do {
                        guard try self.access.valid(attempt, live: self.store.server(id: server.id), codes: self.codes) else { return }
                        try self.writeAccess(AccessCode(attempt.token), for: server)
                    } catch { self.tell(error.localizedDescription) }
                }
            }
        } catch { if showing(attempt) { tell(error.localizedDescription) } }
    }
}
