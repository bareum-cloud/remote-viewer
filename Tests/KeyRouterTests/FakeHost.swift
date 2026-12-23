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
    }

    static let code = "Ab4c90"

    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake-host")
    private let lock = NSLock()
    private var log: [Request] = []
    private var sessions = 0
    private let password: Bool
    private let probeStatus: String?

    var requests: [Request] { lock.withLock { log } }
    var origin: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")! }

    /// `delay`: 첫 페이지를 이만큼 늦게 준다. `password`: 접속 코드가 아니라 암호를 묻는 CokacRemote 모양의 양식을 준다.
    init(delay: TimeInterval = 0, readDelay: TimeInterval = 0, password: Bool = false, probeStatus: String? = nil) throws {
        self.probeStatus = probeStatus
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

    func stop() { listener.cancel() }

    private func read(_ connection: NWConnection, _ buffer: Data, _ delay: TimeInterval) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, error in
            guard let self, error == nil else { return connection.cancel() }
            let all = buffer + (data ?? Data())
            if let request = Self.parse(all) {
                self.lock.withLock { self.log.append(request) }
                let wait = request.path == "/" ? delay : 0
                self.queue.asyncAfter(deadline: .now() + wait) {
                    connection.send(content: self.answer(request), completion: .contentProcessed { _ in connection.cancel() })
                }
            } else if done {
                connection.cancel()
            } else {
                self.read(connection, all, delay)
            }
        }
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
        return Request(method: first[0], path: first[1], body: body, cookie: header("cookie"))
    }

    private func answer(_ request: Request) -> Data {
        var status = "200 OK", type = "application/json", extra = "", body = "{}"
        switch (request.method, request.path) {
        case ("GET", "/"):
            type = "text/html; charset=utf-8"
            body = Self.page
            if password { body = body.replacingOccurrences(of: Self.codeField, with: Self.passwordField) }
        case ("GET", "/api/status"):
            if let probeStatus {
                status = probeStatus
                extra = "Location: /redirected\r\nSet-Cookie: probe=yes; Path=/\r\n"
            }
            sessions += 1
            body = "{\"ok\":\(request.cookie.contains("fake=yes")),\"id\":\"s\(sessions)\"}"
        case ("POST", "/api/auth"):
            if request.body == Self.code {
                extra = "Set-Cookie: fake=yes; Path=/; Max-Age=31536000; HttpOnly\r\n"
            } else {
                status = request.body == "limited" ? "429 Too Many Requests" : "401 Unauthorized"
                body = request.body == "limited" ? "Too many attempts" : "Invalid access code"
            }
        default:
            break
        }
        return Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\nCache-Control: no-store\r\n\(extra)Connection: close\r\n\r\n\(body)".utf8)
    }

    private static let codeField = #"<input id="authToken" type="password" autocomplete="current-password" data-i18n-placeholder="conn.authPlaceholder">"#
    private static let passwordField = #"<input id="authToken" type="password" autocomplete="off" placeholder="비밀번호">"#
    private static let page = """
    <!doctype html><title>Fake</title>
    <main id="viewer"><div id="stage" tabindex="0"><video id="screen"></video></div></main>
    <div id="connection"><div class="connectionCard"><form id="authForm" hidden>
      \(codeField)<button>Connect</button><p id="authError" hidden></p>
    </form></div></div>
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
        session = s.id;
        $('authForm').hidden = s.ok;
        $('connection').hidden = s.ok;
        if (s.ok) transport('connected', 'open');
      });
    }
    $('authForm').onsubmit = function (e) {
      e.preventDefault();
      const error = $('authError');
      error.hidden = true;
      fetch('/api/auth', { method: 'POST', body: $('authToken').value }).then(async function (r) {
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
      fetch('/api/sessions/' + session, { method: 'DELETE', keepalive: true });
      // 떠나면서도 「원격 화면을 보이는 중」이라고 우긴다.
      try { window.webkit.messageHandlers.trvState.postMessage({ remote: true, login: false }); } catch (e) {}
    });
    load();
    </script>
    """
}
