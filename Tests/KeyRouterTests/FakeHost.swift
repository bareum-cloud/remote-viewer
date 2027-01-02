import Foundation
import Network

/// 루프백에만 뜨는 가짜 호스트. 진짜 페이지에서 이 앱이 기대는 것만 흉내 낸다: 로그인 양식과 쿠키,
/// 받은 키 이벤트, `pagehide` 때 세션 삭제, 화면 상태를 바꾸는 `hidden`.
final class FakeHost {
    struct Request: Equatable {
        let method: String
        let path: String
        let body: String
        let cookie: String
        let origin: String
        var token: String? { // Bareum
            (try? JSONDecoder().decode([String:String].self, from: Data(body.utf8)))?["token"]
        }
    }

    static let code = "Ab4c90"

    enum DeleteReply { case ok, hold, denied, missing, failure, disconnect, redirect(URL) }
    private let deleteReply: DeleteReply
    private var held: NWConnection?
    private var heldAuth: [(NWConnection, Request)]?
    private let deletesOnExit: Bool
    private let authRedirect: URL?
    private let frame: URL?
    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake-host")
    private let lock = NSLock()
    private var log: [Request] = []
    private var sessions = 0
    private let platform: String
    private let password: Bool
    private let probeStatus: String?
    // Bareum — 실제 웹 모듈과 지연 응답도 같은 루프백에서 시험한다.
    var web: URL?
    var locked = false
    var authDelay: TimeInterval = 0
    var offerDelay: TimeInterval = 0
    var redirectStatus = 307
    var extraScript = ""

    var requests: [Request] { lock.withLock { log } }
    var origin: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")! }

    /// `delay`: 첫 페이지를 이만큼 늦게 준다. `password`: 접속 코드가 아니라 암호를 묻는 CokacRemote 모양의 양식을 준다.
    init(delay: TimeInterval = 0, readDelay: TimeInterval = 0, password: Bool = false, platform: String = "macos", probeStatus: String? = nil,
         deleteReply: DeleteReply = .ok, deletesOnExit: Bool = true, authRedirect: URL? = nil, frame: URL? = nil) throws {
        self.deleteReply = deleteReply
        self.deletesOnExit = deletesOnExit
        self.authRedirect = authRedirect
        self.frame = frame
        self.probeStatus = probeStatus
        self.platform = platform
        self.password = password
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + readDelay) {
                self.read(connection, Data(), delay)
            }
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else { throw CocoaError(.fileReadUnknown) }
    }

    func stop() {
        listener.cancel()
        queue.async {
            self.held?.cancel()
            self.held = nil
            self.heldAuth?.forEach { connection, _ in connection.cancel() }
            self.heldAuth = nil
        }
    }

    func holdAuthReplies() { queue.sync { heldAuth = [] } }

    func releaseAuthReplies() {
        queue.async {
            let replies = self.heldAuth ?? []
            self.heldAuth = nil
            for (connection, request) in replies { self.reply(request, to: connection) }
        }
    }

    func replyToDelete() {
        queue.async {
            guard let connection = self.held else { return }
            self.held = nil
            connection.send(content: Data("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n".utf8),
                            completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private func read(_ connection: NWConnection, _ buffer: Data, _ delay: TimeInterval) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = buffer + (data ?? Data())
            if let request = Self.parse(all) {
                self.lock.withLock { self.log.append(request) }
                if request.method == "DELETE" {
                    switch self.deleteReply {
                    case .hold: self.held = connection; return
                    case .disconnect: connection.cancel(); return
                    default: break
                    }
                }
                if request.path == "/api/auth", self.heldAuth != nil {
                    self.heldAuth?.append((connection, request))
                    return
                }
                let wait = request.path == "/" ? delay : request.path == "/api/auth" ? self.authDelay :
                    request.path == "/api/offer" ? self.offerDelay : 0
                self.queue.asyncAfter(deadline: .now() + wait) {
                    self.reply(request, to: connection)
                }
            } else if done {
                connection.cancel()
            } else {
                self.read(connection, all, delay)
            }
        }
    }

    private func reply(_ request: Request, to connection: NWConnection) {
        connection.send(content: answer(request), completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func parse(_ data: Data) -> Request? {
        guard let text = String(data: data, encoding: .utf8), let end = text.range(of: "\r\n\r\n") else { return nil }
        let lines = text[..<end.lowerBound].components(separatedBy: "\r\n")
        func header(_ name: String) -> String {
            lines.first { $0.lowercased().hasPrefix(name + ":") }.map { String($0.dropFirst(name.count + 1)) } ?? ""
        }
        let body = String(text[end.upperBound...])
        guard body.utf8.count >= Int(header("content-length").trimmingCharacters(in: .whitespaces)) ?? 0 else { return nil }
        let first = lines[0].split(separator: " ").map(String.init)
        return Request(method: first[0], path: first[1], body: body, cookie: header("cookie"),
                       origin: header("origin").trimmingCharacters(in: .whitespaces))
    }

    private func answer(_ request: Request) -> Data {
        var status = "200 OK", type = "application/json", extra = "", body = "{}"
        if let web, request.method == "GET", !request.path.hasPrefix("/api/") {
            let path = request.path == "/" ? "index.html" : String(request.path.dropFirst()).components(separatedBy: "?")[0]
            let file = web.appendingPathComponent(path).standardizedFileURL
            guard file.path.hasPrefix(web.standardizedFileURL.path + "/"), let data = try? Data(contentsOf: file)
            else { return Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".utf8) }
            type = ["js":"text/javascript", "html":"text/html", "css":"text/css", "svg":"image/svg+xml",
                    "png":"image/png"][file.pathExtension] ?? "application/json"
            let bytes = file.pathExtension == "html" ? data + Data(extraScript.utf8) : data
            return Data("HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n".utf8) + bytes
        }
        switch (request.method, request.path) {
        case ("OPTIONS", _):
            extra = "Access-Control-Allow-Origin: \(request.origin)\r\nAccess-Control-Allow-Methods: POST\r\nAccess-Control-Allow-Headers: content-type\r\nAccess-Control-Allow-Credentials: true\r\n"
        case ("GET", "/"):
            type = "text/html; charset=utf-8"
            body = Self.page(deletesOnExit: deletesOnExit)
            if let frame {
                body = """
                <!doctype html><div id="connection"><form id="authForm" hidden>\(Self.codeField)</form></div>
                <iframe src="\(frame.absoluteString)"></iframe>
                <script>
                window.addEventListener('message', e => { window.report = e.data; });
                </script>
                """
            }
            if password { body = body.replacingOccurrences(of: Self.codeField, with: Self.passwordField) }
        case ("GET", "/frame"):
            type = "text/html; charset=utf-8"
            body = """
            <!doctype html><div id="connection"><form id="authForm">\(Self.codeField)</form></div>
            <script>
            authForm.onsubmit = e => { e.preventDefault(); fetch('/frame-submit', {method:'POST',body:authToken.value}); };
            window.webkit.messageHandlers.trvState.postMessage({login:true});
            window.addEventListener('message', () => parent.postMessage(authToken.value === '' ? 'empty' : 'filled', '*'));
            parent.postMessage('ready', '*');
            </script>
            """
        case ("DELETE", _):
            switch deleteReply {
            case .denied: status = "401 Unauthorized"
            case .missing: status = "404 Not Found"
            case .failure: status = "500 Internal Server Error"
            case .redirect(let url):
                status = "307 Temporary Redirect"
                extra = "Location: \(url.absoluteString)\r\n"
            default: break
            }
        case ("GET", "/api/status"):
            if let probeStatus {
                status = probeStatus
                extra = "Location: /redirected\r\nSet-Cookie: probe=yes; Path=/\r\n"
            }
            sessions += 1
            let authenticated = request.cookie.contains("fake=yes")
            body = "{\"ok\":\(authenticated),\"platform\":\"\(platform)\",\"id\":\"s\(sessions)\"}"
            if web != nil {
                if authenticated {
                    body = """
                    {"platform":"macos","name":"Test","codecs":["H264"],"screenRecording":true,"sessionLocked":\(locked),"canUnlock":true,
                     "displays":[{"id":"1","name":"Test","primary":true,"width":800,"height":600,"pixelWidth":800,"pixelHeight":600}]}
                    """
                } else {
                    status = "401 Unauthorized"
                    body = #"{"error":"Authentication required.","authRequired":true}"#
                }
            }
        case ("POST", "/api/offer"):
            body = "{\"sessionID\":\"s\(sessions)\"}"
        case ("POST", "/api/auth"):
            if let authRedirect {
                status = "\(redirectStatus) Temporary Redirect"
                extra = "Location: \(authRedirect.absoluteString)\r\n"
            } else if request.token == Self.code || request.token == Self.code.uppercased() {
                body = #"{"ok":true,"codeVerified":true}"#
                extra = "Set-Cookie: fake=yes; Path=/; Max-Age=31536000; HttpOnly\r\n"
            } else {
                status = request.token == "limited" ? "429 Too Many Requests" : "401 Unauthorized"
                body = request.token == "limited" ? "Too many attempts" : #"{"error":"Incorrect passcode."}"#
            }
        default:
            break
        }
        return Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\n\(extra)Connection: close\r\n\r\n\(body)".utf8)
    }

    private static let codeField = #"<input id="authToken" type="password" autocomplete="current-password" data-i18n-placeholder="conn.authPlaceholder">"#
    private static let passwordField = #"<input id="authToken" type="password" autocomplete="off" placeholder="비밀번호">"#
    private static func page(deletesOnExit: Bool) -> String {
        """
    <!doctype html><title>Fake</title>
    <main id="viewer"><div id="stage" tabindex="0"><video id="screen"></video></div></main>
    <div id="connection"><div class="connectionCard"><form id="authForm" hidden>
      \(codeField)<button id="authSubmit" type="submit">Connect</button><p id="authError" hidden></p>
    </form></div></div>
    <button id="reconnect" hidden></button>
    <script>
    window.keys = [];
    var session = null, $ = function (id) { return document.getElementById(id); };
    var peer = new RTCPeerConnection(), channel = peer.createDataChannel('input');
    Object.defineProperty(peer, 'connectionState', {value:'new', writable:true});
    Object.defineProperty(channel, 'readyState', {value:'connecting', writable:true});
    var oldTrack = {readyState: 'live'}, receiverTrack = oldTrack;
    peer.getReceivers = () => [{ track: receiverTrack }];
    Object.defineProperties($('screen'), {
      videoWidth: {value: 10},
      readyState: {value: 2, writable: true},
      paused: {value: false},
      srcObject: {value: {getVideoTracks: () => [oldTrack]}}
    });
    function transport(peerState, channelState) {
      peer.connectionState = peerState;
      const event = channel.readyState !== channelState ? channelState : null;
      channel.readyState = channelState;
      peer.dispatchEvent(new Event('connectionstatechange'));
      if (event) channel.dispatchEvent(new Event(event === 'closed' ? 'close' : event));
    }
    ['keydown', 'keyup'].forEach(function (n) {
      $('stage').addEventListener(n, function (e) {
        var line = (n === 'keydown' ? '+' : '-') + e.code + (e.ctrlKey ? ' ctrl' : '') + (e.altKey ? ' alt' : '') +
          (e.shiftKey ? ' shift' : '') + (e.metaKey ? ' meta' : '') + (e.getModifierState('CapsLock') ? ' caps' : '');
        keys.push(line);
        fetch('/api/key', { method: 'POST', body: session + ' ' + line, keepalive: true });
      });
    });
    function load() {
      return fetch('/api/status').then(function (r) { return r.json(); }).then(function (s) {
        $('authForm').hidden = s.ok;
        $('connection').hidden = s.ok;
        if (s.ok) return fetch('/api/offer', {method:'POST', body:'{}'}).then(r => r.json()).then(answer => {
          session = answer.sessionID;
          transport('connected', 'open');
        });
      });
    }
    $('reconnect').onclick = load;
    $('authForm').onsubmit = function (e) {
      e.preventDefault();
      const error = $('authError');
      error.hidden = true;
      fetch('/api/auth', { method: 'POST', body: JSON.stringify({token:$('authToken').value.trim()}) }).then(async function (r) {
        if (r.ok) {
          $('authToken').value = '';
          load();
        } else {
          error.textContent = await r.text();
          error.hidden = false;
        }
      }, function () {
        error.textContent = 'Disconnected';
        error.hidden = false;
      });
    };
    window.addEventListener('pagehide', function () {
      if (\(deletesOnExit) && session) fetch('/api/sessions/' + session, { method: 'DELETE', keepalive: true }).catch(() => {});
      // 떠나면서도 「원격 화면을 보이는 중」이라고 우긴다.
      try { window.webkit.messageHandlers.trvState.postMessage({ remote: true, login: false }); } catch (e) {}
    });
    load();
    </script>
    """
    }
}
