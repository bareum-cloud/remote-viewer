import AppKit

/// 바깥에서 받은 원문은 보관하지 않는다. 검증된 호스트와 포트로만 새 주소를 만든다.
struct BareumOpenRequest {
    let origin: URL

    static func scheme(in info: [String: Any]?) -> String? {
        guard let types = info?["CFBundleURLTypes"] as? [[String: Any]], types.count == 1,
              let schemes = types[0]["CFBundleURLSchemes"] as? [String], schemes.count == 1 else { return nil }
        return schemes[0]
    }

    init?(url: URL, scheme: String) {
        // 디코딩이나 주소 정규화 전에 사용자 정보, 경로, 추가 질의, 조각까지 함께 걸러낸다.
        let raw = url.absoluteString
        let prefix = scheme + "://connect?address="
        guard raw.utf8.count <= prefix.utf8.count + 253 + 5, raw.hasPrefix(prefix) else { return nil }
        let parts = raw.dropFirst(prefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, HostDefaults.remotePorts.contains(where: { String($0) == parts[1] }),
              parts[0].utf8.count <= 253 else { return nil }
        let labels = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 4, labels.allSatisfy({ label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        let host = parts[0].lowercased()
        guard host.hasSuffix(".ts.net"), let origin = URL(string: "https://\(host):\(parts[1])/") else { return nil }
        self.origin = origin
    }
}

/// 창 하나에 시작 중 받은 마지막 유효 요청 하나만 넘긴다.
final class BareumOpenInbox {
    private var pending: BareumOpenRequest?
    private var deliver: ((BareumOpenRequest) -> Void)?

    func receive(_ urls: [URL], scheme: String) {
        guard urls.count == 1, let request = BareumOpenRequest(url: urls[0], scheme: scheme) else { return }
        if let deliver { deliver(request) } else { pending = request }
    }

    func ready(_ deliver: @escaping (BareumOpenRequest) -> Void) {
        self.deliver = deliver
        if let request = pending {
            pending = nil
            deliver(request)
        }
    }
}

/// 원격 화면을 덮는 동안 첫 클릭은 이 앱만 받는다. 웹 페이지가 만든 클릭은 여기까지 오지 않는다.
final class BareumClickShield: NSView {
    weak var session: RemoteSession?
    private(set) var locked = true
    override var acceptsFirstResponder: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        let message = NSTextField(labelWithString: Strings.clickToControl)
        message.font = .systemFont(ofSize: 15, weight: .semibold)
        message.textColor = .white
        let box = NSStackView(views: [message])
        box.edgeInsets = NSEdgeInsets(top: 9, left: 16, bottom: 9, right: 16)
        box.wantsLayer = true
        box.layer?.cornerRadius = 9
        box.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.8).cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        addSubview(box)
        NSLayoutConstraint.activate([
            box.centerXAnchor.constraint(equalTo: centerXAnchor),
            box.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    func update(visible: Bool) {
        guard visible, locked, let session, session.pageArrived, session.remoteShowing,
              let content = session.webView.superview else {
            removeFromSuperview()
            return
        }
        if superview == nil {
            frame = content.bounds
            content.addSubview(self, positioned: .above, relativeTo: nil)
            window?.makeFirstResponder(self)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard locked, let session, session.remoteShowing, let window, window.attachedSheet == nil,
              window === session.webView.window, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        session.webView.evaluateJavaScript("window.bareumEnableInput()", in: nil, in: .defaultClient) { [weak self] result in
            guard let self, self.locked, self.window != nil, case .success = result else { return }
            self.locked = false
            self.session?.didClickScreen()
        }
    }

    // 로그인에서 영상으로 바뀌는 순간에도 WebKit이 먼저 받은 키와 붙여넣기가 페이지로 새지 않게 한다.
    static let script = """
    (() => {
      const events = ['keydown', 'keypress', 'keyup', 'beforeinput', 'input', 'paste'];
      function stop(e) {
        if (e.target === document.getElementById('authToken') &&
            document.getElementById('authForm')?.hidden === false &&
            document.getElementById('connection')?.hidden === false) return;
        e.preventDefault();
        e.stopImmediatePropagation();
      }
      events.forEach(name => window.addEventListener(name, stop, true));
      window.bareumEnableInput = () => events.forEach(name => window.removeEventListener(name, stop, true));
    })();
    """
}

extension BareumOpenRequest {
    enum Action { case front, connect, ask, switchServer }

    func action(current: URL?, connected: Bool, saved: Bool) -> Action {
        if current == origin && connected { return .front }
        if current != nil { return .switchServer }
        return saved ? .connect : .ask
    }

    // WebKit의 기본 인증서 검증을 유지하고, 이동과 응답 모두 처음 정한 출처에 한정한다.
    static func allows(_ url: URL?, from origin: URL) -> Bool {
        guard let url, url.user == nil, url.password == nil else { return false }
        return url.scheme == origin.scheme && url.host?.lowercased() == origin.host && url.port == origin.port
    }
}

extension ViewerController {
    func checkExternalHost(_ origin: URL, then proceed: @escaping () -> Void) {
        guard !quitting, !cleaningAccess, window.attachedSheet == nil, let host = origin.host else { return }
        let previous = currentID
        let check = isThisMac
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let refused = check(host)
            DispatchQueue.main.async {
                // 이름을 푸는 동안 사용자가 고른 다른 연결을 뒤늦게 바꾸지 않는다.
                guard let self, !self.quitting, !self.cleaningAccess, self.currentID == previous,
                      self.window.attachedSheet == nil else { return }
                if refused { self.tell(Strings.selfConnection) }
                else { proceed() }
            }
        }
    }

    func open(_ request: BareumOpenRequest) {
        checkExternalHost(request.origin) { [weak self] in
            guard let self else { return }
            let saved = self.store.server(address: request.origin.absoluteString)
            let action = request.action(current: self.current?.origin, connected: self.current?.remoteShowing == true,
                                        saved: saved != nil)
            guard action != .front else { return }
            let previous = self.currentID
            let start = { [weak self] in
                guard let self, self.currentID == previous else { return }
                var target = ConnectionTarget(address: HostAddress(origin: request.origin, code: nil))
                if let saved {
                    target.serverID = saved.id
                    target.name = saved.name
                    target.languageKey = saved.languageKey
                }
                target.requiresScreenClick = true
                self.connect(target, fresh: true, selfChecked: true)
            }
            if action == .connect { return start() }
            let alert = NSAlert()
            alert.messageText = action == .switchServer ? Strings.confirmSwitch : Strings.confirmExternal
            alert.informativeText = HostAddress.displayText(request.origin.absoluteString)
            alert.addButton(withTitle: Strings.cancel).keyEquivalent = "\r"
            alert.addButton(withTitle: Strings.connect)
            self.present(alert) { response in
                if response == .alertSecondButtonReturn { start() }
            }
        }
    }
}
