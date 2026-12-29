// Bareum — 한 연결의 재시도와 서버에 저장된 한 레코드의 수명은 서로 다르다.
import AppKit

final class AccessFlow {
    enum Use: Equatable { case automatic(UUID), manual }
    var use: Use?
    var used: Bool { use != nil }
    var reserving = false
    var acceptedCode: String?
    var waiting: DispatchWorkItem?
    var started = false

    func leave() {
        cancelWait()
        acceptedCode = nil
    }

    func cancelWait() {
        waiting?.cancel()
        waiting = nil
    }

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
    case accepted, verified, bypassed, denied, ambiguous, expired, retry, unknown, unsent

    var success: Bool { self == .accepted || self == .verified || self == .bypassed }

    var message: String {
        switch self {
        case .accepted, .verified, .bypassed: return Strings.connecting
        case .denied, .ambiguous: return Strings.accessRejected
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
    let before: AccessCode?
    let matches: Bool
    let origin: String
    let unlisted: Bool
}

// 저장소 변경과 최신 요청 번호는 메인 스레드에서만 바꾼다.
final class AccessLedger {
    var restoreState: RestoreState?
    private let limit: AccessLimit
    private var active = Set<UUID>()
    var log: (String) -> Void = Log.write

    init(limitFile: URL? = nil, now: @escaping () -> Date = Date.init,
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        limit = AccessLimit(file: limitFile, now: now, uptime: uptime)
    }

    func connected(_ flow: AccessFlow, server: Server?) {
        guard !flow.started else { return }
        flow.started = true
        if let server { savedInEditor(server) }
    }

    private var generations: [String:Int] = [:]
    private var latest: [String:UUID] = [:]
    private var paused: Set<String> = []
    private var warned: Set<String> = []
    var onWarning: ((Server, Bool) -> Void)?

    func changed(_ server: Server) {
        generations[server.accessAccount, default: 0] += 1
        latest[server.accessAccount] = nil
    }

    func isPaused(_ server: Server) -> Bool {
        paused.contains(server.accessAccount) || restoreState?.blocks(server.id) == true
    }

    func storageFailed(_ server: Server, pause: Bool = true, error: Error? = nil) {
        if let failure = error as? KeychainFailure { log("access storage error \(failure.status)") }
        if pause, paused.insert(server.accessAccount).inserted {
            changed(server) // 장애 전의 응답과 저장 동의도 무효로 한다.
        }
        if warned.insert(server.accessAccount).inserted { onWarning?(server, true) }
    }

    func savedInEditor(_ server: Server) {
        paused.remove(server.accessAccount)
        if warned.remove(server.accessAccount) != nil { onWarning?(server, false) }
    }

    // 대기 중에는 양식을 잠그지 않는다. 예약 뒤에도 같은 조건을 검사한다.
    func delay(server: Server?, origin: String, kind: AccessFormKind, link: String?,
               codes: AccessCodeStore) -> TimeInterval? {
        guard let wait = limit.delay(origin) else { return nil }
        guard let server, !isPaused(server) else { return link == nil ? nil : wait }
        do {
            guard let record = try codes.get(server), let saved = kind.submitted(record.code) else {
                return link == nil ? nil : wait
            }
            if let link, !AccessCode.equivalent(kind.submitted(link), saved) { return wait }
            return retryDelay(record, wait: wait)
        } catch {
            storageFailed(server, pause: link != nil, error: error)
            return link == nil ? nil : wait
        }
    }

    private func retryDelay(_ record: AccessCode, wait: TimeInterval) -> TimeInterval? {
        guard !record.rejected else { return nil }
        guard let pending = record.pending else { return wait }
        guard (record.pendingCount ?? 1) < 2 else { return nil }
        let remaining = (record.sentAt ?? limit.started).addingTimeInterval(60).timeIntervalSince(limit.now())
        return max(wait, remaining, active.contains(pending) ? 1 : 0)
    }

    func begin(sessionID: Int, document: String, server: Server?, kind: AccessFormKind,
               manual: String? = nil, link: String? = nil, codes: AccessCodeStore, origin: String = "") -> AccessAttempt? {
        let source: AccessAttempt.Source = manual != nil ? .manual : link == nil ? .saved : .link
        let direct = manual ?? link.flatMap(kind.submitted)
        let address = server?.address ?? origin
        guard source == .saved || direct?.isEmpty == false else { return nil }
        guard source == .manual || limit.delay(address) == 0 else { return nil }
        let id = UUID()
        var reserved = false
        func reserve() -> Bool {
            if !reserved { reserved = limit.start(id, address, manual: source == .manual) }
            return reserved
        }
        func withoutStorage() -> AccessAttempt? {
            guard let direct, reserve() else { return nil }
            return AccessAttempt(id: id, document: document, sessionID: sessionID, source: source,
                                 token: direct, server: nil, generation: 0, record: nil, before: nil,
                                 matches: false, origin: address, unlisted: server == nil)
        }
        guard let server, !isPaused(server) else { return withoutStorage() }
        do {
            var record = try codes.get(server)
            let before = record
            let saved = record.flatMap { kind.submitted($0.code) }
            guard let token = direct ?? saved else { return nil }
            let matches = source == .saved || (saved != nil && AccessCode.equivalent(kind.submitted(token), saved))
            let matchingRecord = matches ? record : nil
            if let matchingRecord, source != .manual, retryDelay(matchingRecord, wait: 0) != 0 { return nil }
            guard reserve() else { return nil }
            if let old = matchingRecord {
                record?.pending = id
                record?.sentAt = limit.now()
                record?.pendingCount = old.pending == nil ? 1 : 2
                try codes.put(record, for: server)
                active.insert(id)
                changed(server)
            }
            latest[server.accessAccount] = id
            return AccessAttempt(id: id, document: document, sessionID: sessionID, source: source,
                                 token: token, server: server, generation: generations[server.accessAccount, default: 0],
                                 record: record, before: before, matches: matches, origin: address, unlisted: false)
        } catch {
            storageFailed(server, pause: source != .saved, error: error)
            if reserved && direct == nil { limit.finish(id, address: address, .unsent) }
            return withoutStorage()
        }
    }

    func finishedLeaving(_ flow: AccessFlow) {
        if case let .automatic(id) = flow.use { active.remove(id) }
    }

    func abandon(_ ids: Dictionary<UUID, AccessAttempt>.Keys) {
        active.subtract(ids)
    }

    func valid(_ attempt: AccessAttempt, live: Server?, codes: AccessCodeStore) throws -> Bool {
        guard let server = attempt.server, !isPaused(server), server.accessAccount == live?.accessAccount,
              generations[server.accessAccount, default: 0] == attempt.generation,
              latest[server.accessAccount] == attempt.id else { return false }
        return try codes.get(server) == attempt.record
    }

    enum Action { case none, ask, edit }

    func complete(_ attempt: AccessAttempt, _ outcome: AccessOutcome, live: Server?,
                  codes: AccessCodeStore, retryAfter: TimeInterval? = nil) -> Action {
        active.remove(attempt.id)
        limit.finish(attempt.id, address: attempt.origin, outcome, manual: attempt.source == .manual,
                     retryAfter: retryAfter)
        var reason = "skipped stale"
        defer { log("access \(attempt.source) \(outcome.rawValue) \(reason)") }
        guard attempt.server != nil else {
            reason = attempt.unlisted ? "skipped unlisted" : "skipped unavailable"
            return .none
        }
        guard let live else { return .none }
        do {
            guard try valid(attempt, live: live, codes: codes) else { return .none }
            let next: AccessCode?
            if attempt.matches, let record = attempt.record, record.pending == attempt.id {
                switch outcome {
                case .accepted, .verified:
                    next = AccessCode(record.code)
                    reason = "saved matching"
                case .denied, .ambiguous:
                    var denied = AccessCode(record.code, rejected: true)
                    denied.definite = outcome == .denied
                    next = denied
                    reason = "saved refusal"
                case .expired, .retry, .unsent, .bypassed:
                    next = attempt.before
                    reason = "skipped unverified"
                case .unknown:
                    reason = "skipped pending"
                    return .none
                }
            } else {
                guard outcome == .accepted || outcome == .verified else {
                    reason = "skipped unconfirmed"
                    return .none
                }
                // 옛 응답은 빈 곳만 채운다. 다른 값은 대조와 기존 값의 확실한 거절이 모두 필요하다.
                guard attempt.before == nil || (attempt.before?.confirmedRejection == true && outcome == .verified) else {
                    reason = "skipped conflict"
                    return .ask
                }
                next = AccessCode(attempt.token)
                reason = attempt.before == nil ? "saved first" : "saved after refusal"
            }
            try codes.put(next, for: live)
            changed(live)
            return outcome == .denied || outcome == .ambiguous ? .edit : .none
        } catch {
            reason = "skipped storage"
            storageFailed(live, error: error)
            return .none
        }
    }
}

extension ViewerController {
    func writeAccess(_ value: AccessCode?, for server: Server) throws {
        try store.restoreState.check(server.id)
        try access.writeAccess(value, for: server, codes: codes)
    }

    func loginServer(_ session: RemoteSession) -> Server? {
        guard session === current else { return nil }
        return store.server(address: session.origin.absoluteString)
    }

    private func showing(_ attempt: AccessAttempt) -> Bool {
        currentID == attempt.sessionID && current?.loginDocument == attempt.document && screenVisible && !quitting
    }

    // 떠나는 중에도 저장부터 끝낸다. 충돌 확인만 같은 화면에서 한다.
    func completeLogin(_ attempt: AccessAttempt, outcome: AccessOutcome, retryAfter: TimeInterval? = nil) {
        let live = attempt.server.flatMap { store.server(id: $0.id) }
        let action = access.complete(attempt, outcome, live: live, codes: codes, retryAfter: retryAfter)
        if attempt.unlisted, currentID == attempt.sessionID, current?.origin.absoluteString == attempt.origin,
           outcome == .accepted || outcome == .verified {
            current?.accessFlow.acceptedCode = attempt.token
        }
        guard let server = attempt.server else { return }
        guard showing(attempt), window.attachedSheet == nil, let live = store.server(id: server.id) else { return }
        switch action {
        case .none: break
        case .edit: openEditor(ServerEditor(server: live), afterDenial: true)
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
                    self.access.log("access saved confirmed replacement")
                } catch { self.access.storageFailed(server, error: error) }
            }
        }
    }
}
