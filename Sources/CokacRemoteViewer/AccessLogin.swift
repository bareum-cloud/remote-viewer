// Bareum — 자동 요청은 격리된 환경에서만 보내고 수동 요청은 호스트의 응답을 보존한다.
import WebKit

enum AccessLogin {
    static let handler = "bareumAuth"

    static let shared = #"""
    const origin = new URL(expected).origin;
    function allowed() {
      try {
        return location.origin === origin && new URL(document.URL).origin === origin &&
          new URL(document.baseURI).origin === origin;
      } catch { return false; }
    }
    function authTarget(input, options) {
      const method = options?.method ?? (input instanceof Request ? input.method : 'GET');
      if (String(method).toUpperCase() !== 'POST') return;
      const url = new URL(input instanceof Request ? input.url : input, document.baseURI);
      if (url.pathname !== '/api/auth') return;
      if (!allowed() || url.origin !== origin || url.username || url.password) throw new TypeError();
      url.hash = '';
      return url.href;
    }
    const fixed = {mode:'same-origin', credentials:'same-origin', redirect:'error', cache:'no-store'};
    async function classify(response, target) {
      if (response.redirected || response.url !== target) return 'unknown';
      if (response.status === 429) {
        const raw = response.headers?.get('Retry-After')?.trim();
        const seconds = /^\d+$/.test(raw) ? Number(raw) : Math.ceil((Date.parse(raw) - Date.now()) / 1000);
        return 'limited:' + (Number.isSafeInteger(seconds) && seconds >= 0 ? seconds : 60);
      }
      if (response.status >= 500) return 'retry';
      if (![200,401].includes(response.status)) return 'unknown';
      try {
        const body = await response.json();
        if (!body || typeof body !== 'object' || Array.isArray(body)) return 'unknown';
        if (response.status === 200) {
          if (body.ok !== true && Object.keys(body).length) return 'unknown';
          if (body.codeVerified === true) return 'verified';
          return 'codeVerified' in body ? 'bypassed' : 'accepted';
        }
        if (body.error === 'Authentication required.') return 'ambiguous';
        if (body.error === 'Direct access has expired.') return 'expired';
        if (['Incorrect passcode.', 'Invalid access token.'].includes(body.error))
          return 'denied';
      } catch {}
      return 'unknown';
    }
    """#

    static let automatic = #"""
    const box = accessForm(ticket);
    if (!box || box.kind !== kind || box.fields.some(f => f.value !== '') || !allowed()) return 'unsent';
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), 10000);
    try {
      const options = {...fixed, method:'POST', headers:{'Content-Type':'application/json'},
        body:JSON.stringify({token:code}), signal:abort.signal};
      const target = authTarget(origin + '/api/auth', options);
      return await classify(await window.fetch(target, options), target);
    } catch { return 'unknown'; }
    finally { clearTimeout(timer); }
    """#

    static let manual = #"""
    async function authenticate(target, input, options) {
      if (leaving || held) throw new TypeError();
      const event = submission;
      submission = null;
      let token, id, outcome = 'unsent';
      if (event?.event.eventPhase && typeof options?.body === 'string') {
        try { token = JSON.parse(options.body)?.token; } catch {}
      }
      const bridge = window.webkit.messageHandlers.bareumAuth;
      if (typeof token === 'string' && token) {
        id = await bridge.postMessage({doc,kind:event.kind,token});
        if (id === false) throw new TypeError();
      }
      try {
        if (leaving || held || !allowed()) throw new TypeError();
        outcome = 'unknown';
        const response = await fetch(input instanceof Request ? input : target, {...options,...fixed});
        if (id) outcome = await classify(response.clone(), target);
        return response;
      } finally {
        if (id) await bridge.postMessage({doc,id,outcome});
      }
    }
    """#

    static var send: String { [AccessCodeForm.shared, shared, automatic].joined(separator: "\n") }

    static func install(_ content: WKUserContentController, bridge: PageBridge, origin: URL) {
        let copy = Strings.loginHelp(serverName: "")
        let configuration = """
        const expected = \(Strings.javascriptLiteral(origin.absoluteString));
        const remotePort = \(HostDefaults.defaultPort), lanPorts = \(HostDefaults.lanPorts);
        const differentAddress = \(Strings.javascriptLiteral(copy["differentAddress"] ?? ""));
        const noCode = \(Strings.javascriptLiteral(copy["noCode"] ?? ""));
        """
        let script = ["(() => {", configuration, shared, AccessCodeForm.shared, SessionLogout.observe,
                      AccessCodeForm.page, LoginHelp.paste, manual, "})();"].joined(separator: "\n")
        content.addScriptMessageHandler(bridge, contentWorld: .page, name: handler)
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
}
