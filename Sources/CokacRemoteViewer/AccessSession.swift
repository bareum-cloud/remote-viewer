// Bareum — 페이지의 양식 예약과 Swift의 저장 시도 번호를 분리한다.
import WebKit

extension RemoteSession {
    func receiveLogin(_ body: [String:Any]) -> Any {
        guard acceptingResults, let owner, let document = body["doc"] as? String else { return false }
        if let key = body["id"] as? String, let id = UUID(uuidString: key),
           let attempt = manualLogins[id], attempt.document == document,
           let name = body["outcome"] as? String {
            let reply = AccessReply(name)
            manualLogins[id] = nil
            owner.completeLogin(attempt, outcome: reply.outcome, retryAfter: reply.retryAfter)
            return true
        }
        guard owner.current === self, let name = body["kind"] as? String, let kind = AccessFormKind(rawValue: name),
              let token = body["token"] as? String, !token.isEmpty else { return false }
        accessFlow.use = .manual
        code = nil
        accessFlow.cancelWait()
        guard let attempt = owner.access.begin(sessionID: id, document: document, server: owner.loginServer(self),
                                               kind: kind, manual: token, codes: owner.codes,
                                               origin: origin.absoluteString) else { return "" }
        manualLogins[attempt.id] = attempt
        return attempt.id.uuidString
    }

    func prepareLogin() {
        let wasWaiting = accessFlow.waiting != nil
        accessFlow.cancelWait()
        let state = loginState
        guard loginShowing, !accessFlow.used, !accessFlow.reserving, let document = loginDocument,
              state?["ready"] as? Bool == true, let serial = state?["serial"] as? Int, serial != loginSerial,
              let name = state?["kind"] as? String, let kind = AccessFormKind(rawValue: name) else { return }
        guard let owner, let delay = owner.access.delay(server: owner.loginServer(self), origin: origin.absoluteString,
                                                       kind: kind, link: code, codes: owner.codes) else {
            if wasWaiting { showCountdown("", document: document) }
            loginSerial = serial
            return
        }
        if delay > 0 {
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.owner?.current === self, self.loginDocument == document else { return }
                self.prepareLogin()
            }
            accessFlow.waiting = item
            let seconds = Int(min(ceil(delay), Double(Int32.max)))
            showCountdown(Strings.accessWait(seconds), document: document)
            DispatchQueue.main.asyncAfter(deadline: .now() + min(1, delay), execute: item)
            return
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
            guard let attempt = owner.access.begin(sessionID: self.id, document: document, server: owner.loginServer(self),
                                                   kind: kind, link: self.code, codes: owner.codes, origin: self.origin.absoluteString) else {
                return self.releaseLogin(ticket, .unsent)
            }
            self.sendLogin(owner, attempt, ticket: ticket, kind: kind)
        }
    }

    private func showCountdown(_ message: String, document: String) {
        webView.callAsyncJavaScript("window.bareumLogin?.countdown(doc, message)",
                                    arguments: ["doc": document, "message": message],
                                    in: nil, in: .page, completionHandler: nil)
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
            let reply = AccessReply(try? result.get() as? String)
            let outcome = reply.outcome
            owner.completeLogin(attempt, outcome: outcome, retryAfter: reply.retryAfter)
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
                                    arguments: ["ticket":ticket, "outcome":outcome.success ? "accepted" : outcome.rawValue, "message":outcome.message],
                                    in: nil, in: .page, completionHandler: nil)
    }
}
