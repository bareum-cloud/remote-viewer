// Bareum — 페이지의 양식 예약과 Swift의 저장 시도 번호를 분리한다.
import WebKit

extension RemoteSession {
    func receiveLogin(_ body: [String:Any]) -> Any {
        guard acceptingResults, let owner, let document = body["doc"] as? String else { return false }
        if let key = body["id"] as? String, let id = UUID(uuidString: key),
           let attempt = manualLogins[id], attempt.document == document,
           let name = body["outcome"] as? String, let outcome = AccessOutcome(rawValue: name) {
            manualLogins[id] = nil
            owner.completeLogin(attempt, outcome: outcome)
            return true
        }
        guard owner.current === self, let name = body["kind"] as? String, let kind = AccessFormKind(rawValue: name),
              let token = body["token"] as? String, !token.isEmpty else { return false }
        accessFlow.use = .manual
        code = nil
        guard let server = owner.loginServer(self) else { return "" }
        do {
            guard let attempt = try owner.access.begin(sessionID: id, document: document, server: server,
                                                       kind: kind, manual: token, codes: owner.codes) else { return false }
            manualLogins[attempt.id] = attempt
            return attempt.id.uuidString
        } catch {
            owner.tell(error.localizedDescription)
            return false // 등록 서버의 미결 기록을 보장할 수 없으면 전송하지 않는다.
        }
    }

    func prepareLogin() {
        let state = loginState
        guard loginShowing, !accessFlow.used, !accessFlow.reserving, let document = loginDocument,
              state?["ready"] as? Bool == true, let serial = state?["serial"] as? Int, serial != loginSerial,
              let name = state?["kind"] as? String, let kind = AccessFormKind(rawValue: name) else { return }
        // 저장 값이 없으면 첫 키 입력을 막지 않는다. 예약 뒤 실제 레코드를 다시 확인한다.
        if code == nil {
            do {
                guard let owner, let server = owner.loginServer(self), let record = try owner.codes.get(server),
                      !record.rejected, record.pending == nil, kind.submitted(record.code) != nil else {
                    loginSerial = serial
                    return
                }
            } catch {
                loginSerial = serial
                owner?.tell(error.localizedDescription)
                return
            }
        }
        accessFlow.reserving = true
        let ticket = UUID().uuidString
        webView.callAsyncJavaScript("return window.bareumLogin?.reserve(doc, serial, ticket)",
                                    arguments: ["doc":document, "serial":serial, "ticket":ticket],
                                    in: nil, in: .page) { [weak self, accessFlow] result in
            accessFlow.reserving = false
            guard let self, let owner = self.owner, owner.current === self else { return }
            guard case .success(let held) = result, held as? Bool == true, self.loginDocument == document,
                  !accessFlow.used else {
                self.releaseLogin(ticket, .unsent)
                if self.loginDocument != document || self.loginState?["serial"] as? Int != serial { self.prepareLogin() }
                return
            }
            self.loginSerial = serial
            do {
                guard let attempt = try owner.access.begin(sessionID: self.id, document: document, server: owner.loginServer(self),
                                                           kind: kind, link: self.code, codes: owner.codes) else {
                    return self.releaseLogin(ticket, .unsent)
                }
                self.sendLogin(owner, attempt, ticket: ticket, kind: kind)
            } catch {
                self.releaseLogin(ticket, .unsent)
                owner.tell(error.localizedDescription)
            }
        }
    }

    private func sendLogin(_ owner: ViewerController, _ attempt: AccessAttempt, ticket: String, kind: AccessFormKind) {
        let originalLink = code
        accessFlow.use = .automatic(attempt.id)
        code = nil
        automaticLogin.enter()
        webView.callAsyncJavaScript(AccessLogin.send, arguments: [
            "expected": origin.absoluteString, "code": attempt.token, "kind": kind.rawValue, "ticket": ticket
        ], in: nil, in: .defaultClient) { [weak self, automaticLogin, accessFlow] result in
            defer { automaticLogin.leave() }
            let outcome = (try? result.get() as? String).flatMap(AccessOutcome.init(rawValue:)) ?? .unknown
            owner.completeLogin(attempt, outcome: outcome)
            let restore = outcome == .unsent && accessFlow.undoAutomatic(attempt.id)
            if outcome != .unsent { Log.write("authentication request completed") }
            guard let self, owner.current === self else { return }
            if self.loginDocument == attempt.document { self.releaseLogin(ticket, outcome) }
            if restore {
                self.code = originalLink
                self.prepareLogin()
            }
        }
    }

    private func releaseLogin(_ ticket: String, _ outcome: AccessOutcome) {
        webView.callAsyncJavaScript("window.bareumLogin?.finish(ticket, outcome, message)",
                                    arguments: ["ticket":ticket, "outcome":outcome.rawValue, "message":outcome.message],
                                    in: nil, in: .page, completionHandler: nil)
    }
}
