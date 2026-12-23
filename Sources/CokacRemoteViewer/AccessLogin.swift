import AppKit
import WebKit

enum AccessLogin {
    static let handler = "bareumAuth"

    // TailRemote는 submit 처리 중 바로 fetch를 호출한다. 그 호출에만 제출 당시의
    // 값과 출처를 묶는다. 응답 순서가 바뀌어도 다른 제출의 값을 쓰지 않는다.
    static let script = #"""
    (() => {
      const fetch = window.fetch;
      let automatic = false, pending;
      window.addEventListener('bareumAutoStart', () => { automatic = true; });
      window.addEventListener('bareumAutoEnd', () => { automatic = false; });
      window.addEventListener('submit', event => {
        pending = null;
        const form = document.getElementById('authForm');
        const field = document.getElementById('authToken');
        if (event.target !== form || !field || field.form !== form ||
            field.getAttribute('data-i18n-placeholder') !== 'conn.authPlaceholder') return;
        if (automatic) event.preventDefault();
        const attempt = {event, automatic, code: field.value.trim()};
        pending = attempt;
        setTimeout(() => { if (pending === attempt) pending = null; }, 0);
      }, true);
      window.fetch = function(url, options) {
        const attempt = pending;
        if (!attempt || !attempt.event.eventPhase || !attempt.code || url !== '/api/auth' ||
            options?.method !== 'POST')
          return fetch.apply(this, arguments);
        pending = null;
        const {code, automatic} = attempt;
        // 응답을 검사하기 전에 요청 본문이 다른 주소로 전달될 수 있으므로 리디렉트를 막는다.
        const endpoint = location.origin + '/api/auth';
        const response = fetch.call(this, endpoint, {...options, mode:'same-origin', redirect:'error'});
        response.then(r => {
          if (r.redirected || r.url !== endpoint ||
              (r.status !== 200 && r.status !== 401)) return;
          window.webkit.messageHandlers.bareumAuth.postMessage({code, automatic, status:r.status});
        }, () => {});
        return response;
      };
    })();
    """#

    static func install(_ content: WKUserContentController, bridge: PageBridge) {
        content.add(bridge, name: handler)
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
}

extension ViewerController {
    func loginServer(_ session: RemoteSession) -> Server? {
        guard session === current, let id = session.serverID, let server = store.server(id: id),
              server.address == session.origin.absoluteString else { return nil }
        return server
    }

    func loginCode(_ session: RemoteSession, link: String?) -> String? {
        guard let server = loginServer(session) else { return link }
        do { return try codes.automatic(for: server, link: link) }
        catch { tell(error.localizedDescription); return nil }
    }

    func loginResult(_ session: RemoteSession, body: [String: Any]) {
        guard let server = loginServer(session), let status = body["status"] as? Int,
              let automatic = body["automatic"] as? Bool, let code = body["code"] as? String else { return }
        do {
            switch try codes.result(for: server, code: code, automatic: automatic, status: status) {
            case .none: break
            case .edit: edit(server)
            case .ask:
                let alert = NSAlert()
                alert.messageText = Strings.saveAccess
                alert.informativeText = HostAddress.displayText(server.address)
                alert.addButton(withTitle: Strings.save)
                alert.addButton(withTitle: Strings.skipSave)
                present(alert) { [weak self, weak session] response in
                    guard response == .alertFirstButtonReturn, let self, let session,
                          let live = self.loginServer(session), live.id == server.id else { return }
                    do { try self.codes.put(AccessCode(code), for: live) }
                    catch { self.tell(error.localizedDescription) }
                }
            }
        } catch { tell(error.localizedDescription) }
    }
}
