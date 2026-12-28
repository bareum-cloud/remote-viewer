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

/// 첫 클릭을 기다린다는 안내만 표시한다. 입력 여부는 세션에서 정한다.
final class BareumClickShield: NSView {
    weak var session: RemoteSession?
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
        guard visible, let session, session.input == .waiting, session.pageArrived, session.remoteShowing,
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
}

/// 가림막과 별개로 창에서 웹 화면으로 가는 입력을 막는다. 전체 화면에서도 같은 창을 쓴다.
final class BareumViewerWindow: NSWindow {
    weak var session: RemoteSession?

    override func sendEvent(_ event: NSEvent) {
        guard let session, !session.canSendInput, !session.webView.isHiddenOrHasHiddenAncestor,
              !(session.input == .waiting && session.connectionShowing) else {
            return super.sendEvent(event)
        }
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            if let view = firstResponder as? NSView, view.isDescendant(of: session.webView) { return }
        case .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
             .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel,
             .gesture, .magnify, .smartMagnify, .rotate, .swipe, .directTouch, .pressure, .tabletPoint:
            let page = session.webView
            if page.bounds.contains(page.convert(event.locationInWindow, from: nil)) {
                // 페이지가 만든 클릭은 앱 창에 오지 않는다. 첫 누름은 WebKit에 넘기지 않는다.
                if event.type == .leftMouseDown, !event.modifierFlags.contains(.control), attachedSheet == nil {
                    session.didClickScreen()
                }
                return
            }
        default: break
        }
        super.sendEvent(event)
    }
}

enum BareumInput: String {
    case enabled, waiting, paused

    // 새 문서는 앱이 현재 상태를 보낼 때까지 닫아 둔다. 로그인과 재접속은 연결 안내 안에서만 받는다.
    static let script = """
    (() => {
      let mode = 'paused';
      const events = [
        'keydown','keypress','keyup','beforeinput','input','paste','compositionstart','compositionupdate','compositionend',
        'mousedown','mousemove','mouseup','click','dblclick','auxclick','contextmenu','wheel','mousewheel',
        'pointerdown','pointermove','pointerup','pointercancel','pointerrawupdate',
        'touchstart','touchmove','touchend','touchcancel','gesturestart','gesturechange','gestureend',
        'dragstart','dragenter','dragover','drop'
      ];
      function intercept(e) {
        if (mode === 'enabled') return;
        const connection = document.getElementById('connection');
        if (mode === 'waiting' && connection?.hidden === false && e.composedPath().includes(connection)) return;
        e.preventDefault();
        e.stopImmediatePropagation();
      }
      for (const name of events) window.addEventListener(name, intercept, {capture:true, passive:false});
      window.bareumSetInput = value => { mode = value; };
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

    // WebKit의 기본 인증서 검증을 유지하고, 본문 이동과 그 응답은 처음 정한 출처에 한정한다.
    static func allows(_ url: URL?, from origin: URL) -> Bool {
        guard let url, url.user == nil, url.password == nil else { return false }
        return url.scheme == origin.scheme && url.host?.lowercased() == origin.host && url.port == origin.port
    }
}

extension ViewerController {
    func checkExternalHost(_ origin: URL, then answer: @escaping (Bool) -> Void) {
        let check = isThisMac
        DispatchQueue.global(qos: .userInitiated).async {
            let refused = origin.host.map(check) ?? true
            DispatchQueue.main.async { answer(refused) }
        }
    }

    func open(_ request: BareumOpenRequest, bringToFront: () -> Void = {}) {
        guard !quitting, !cleaningAccess, !decidingOpen, window.attachedSheet == nil else { return }
        decidingOpen = true
        let previousID = currentID
        let previousInput = current?.input
        current?.setInput(.paused)
        bringToFront()

        // 전환 성공 뒤에는 새 연결의 첫 클릭 대기를 건드리지 않는다.
        let finish = { [weak self] in
            guard let self else { return }
            self.decidingOpen = false
            if self.currentID == previousID, let previousInput { self.current?.setInput(previousInput) }
            self.resumeReload()
        }
        checkExternalHost(request.origin) { [weak self] refused in
            guard let self, !self.quitting, !self.cleaningAccess, self.currentID == previousID,
                  self.window.attachedSheet == nil else { return finish() }
            if refused {
                self.tell(Strings.selfConnection, done: finish)
                return
            }
            let saved = self.store.server(address: request.origin.absoluteString)
            let action = request.action(current: self.current?.origin, connected: self.current?.remoteShowing == true,
                                        saved: saved != nil)
            guard action != .front else { return finish() }
            let start = { [weak self] in
                guard let self, self.currentID == previousID else { return }
                var target = ConnectionTarget(address: HostAddress(origin: request.origin, code: nil))
                if let saved {
                    target.serverID = saved.id
                    target.name = saved.name
                    target.languageKey = saved.languageKey
                }
                target.requiresScreenClick = true
                self.connect(target, fresh: true, selfChecked: true)
            }
            if action == .connect {
                start()
                return finish()
            }
            let alert = NSAlert()
            alert.messageText = action == .switchServer ? Strings.confirmSwitch : Strings.confirmExternal
            alert.informativeText = HostAddress.displayText(request.origin.absoluteString)
            alert.addButton(withTitle: Strings.cancel).keyEquivalent = "\r"
            alert.addButton(withTitle: Strings.connect)
            self.present(alert) { response in
                if response == .alertSecondButtonReturn { start() }
                finish()
            }
        }
    }
}
