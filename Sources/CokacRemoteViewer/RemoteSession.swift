import AppKit
import WebKit

/// 어디에 어떻게 붙을지. 링크의 코드는 메모리로만 전달한다.
struct ConnectionTarget {
    var origin: URL
    var serverID: UUID? // Bareum
    var code: String?
    var name: String
    var languageKey: LanguageKey
    var keepCodeForRetry = true
    let accessFlow = AccessFlow() // Bareum
    var requiresScreenClick = false // Bareum

    init(server: Server) throws {
        guard let address = HostAddress.parse(server.address) else { throw BadAddress() }
        origin = address.origin
        code = nil
        serverID = server.id // Bareum
        name = server.name
        languageKey = server.languageKey
    }

    init(address: HostAddress) {
        origin = address.origin
        code = address.code
        name = address.host
        languageKey = Server.Kind.mac.defaultLanguageKey
    }

    struct BadAddress: LocalizedError {
        var errorDescription: String? {
            Strings.badAddress // Bareum
        }
    }
}

/// 연결 하나 = 화면 하나. 연결할 때마다 새 WKWebView 와 새 번호로 만들고, 떠나면 버린다.
///
/// 페이지 메시지와 탐색 콜백은 자기 번호가 창의 지금 번호일 때만 듣는다. 그래서 떠난 연결이
/// 늦게 보낸 것이 새 연결이나 서버 목록에 닿을 길이 없다. 창과 공유하는 상태는 두지 않는다.
final class RemoteSession: NSObject, WKNavigationDelegate, WKUIDelegate {
    let serverID: UUID? // Bareum
    let accessFlow: AccessFlow // Bareum
    let automaticLogin = DispatchGroup()
    var loginState: [String:Any]?
    var loginDocument: String? { loginState?["doc"] as? String }
    var loginSerial: Int?
    var manualLogins: [UUID:AccessAttempt] = [:]
    var acceptingResults = true
    let id: Int
    let origin: URL
    let webView: WKWebView
    let clickShield: BareumClickShield? // Bareum
    let requiresScreenClick: Bool // Bareum
    private(set) var input: BareumInput
    var canSendInput: Bool { input == .enabled }
    private(set) var connectionShowing = false
    private(set) var remoteShowing = false
    private(set) var inputGeneration = 0
    private let capsHost = BareumCapsHost() // Bareum
    private(set) var hostSupportsCapsLock = false // Bareum
    /// The host's sign-in form is on screen (reported by the page bridge).
    private(set) var loginShowing = false
    /// 첫 화면이 왔다. 그 전에는 빈 웹 화면 대신 「연결하는 중」을 보인다.
    private(set) var pageArrived = false
    /// 자동 요청에 한 번 쓸 링크 값이다.
    var code: String?

    weak var owner: ViewerController?
    private let capture: KeyCapture
    private let keepCodeForRetry: Bool
    private var openSheets: [NSWindow] = []
    private var logoutClient: URLSession?
    private var leaveResult: LogoutResult? = .unknown
    private var leaveCompletion: ((LogoutResult?) -> Void)?

    private var isCurrent: Bool { owner?.currentID == id }

    init(id: Int, target: ConnectionTarget, owner: ViewerController, capture: KeyCapture,
         dataStore: WKWebsiteDataStore, frame: NSRect) {
        requiresScreenClick = target.requiresScreenClick // Bareum
        input = target.requiresScreenClick ? .waiting : .enabled
        clickShield = target.requiresScreenClick ? BareumClickShield(frame: frame) : nil // Bareum
        serverID = target.serverID // Bareum
        accessFlow = target.accessFlow // Bareum
        self.id = id
        origin = target.origin
        code = target.code
        self.owner = owner
        self.capture = capture
        self.keepCodeForRetry = target.keepCodeForRetry

        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        // 페이지 요소 전체 화면은 웹 화면을 WebKit 의 별도 창으로 옮겨 도구 막대(연결 끊기)를
        // 없앤다. 끄면 호스트 페이지가 제 전체 화면 단추를 스스로 숨긴다. 창 전체 화면만 쓴다.
        config.preferences.isElementFullscreenEnabled = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.websiteDataStore = dataStore
        webView = WKWebView(frame: frame, configuration: config)
        super.init()

        let bridge = PageBridge(owner: self)
        let content = config.userContentController
        clickShield?.session = self // Bareum
        content.addUserScript(WKUserScript(source: BareumInput.script, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .defaultClient))
        content.addUserScript(WKUserScript(source: PageBridge.externalLinkScript, injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true, in: .defaultClient)) // Bareum
        content.add(bridge, contentWorld: .defaultClient, name: PageBridge.externalLinkHandler) // Bareum
        AccessLogin.install(content, bridge: bridge, origin: origin) // Bareum
        HostCard.install(content, serverName: target.name) // Bareum
        content.add(bridge, name: PageBridge.stateHandler)
        content.add(bridge, name: PageBridge.clipboardHandler)
        content.add(bridge, name: PageBridge.statsHandler)
        content.add(bridge, contentWorld: .defaultClient, name: LoginHelp.editHandler) // Bareum
        content.addScriptMessageHandler(bridge, contentWorld: .page, name: PageBridge.clipboardReadHandler)
        content.addUserScript(WKUserScript(source: StreamMonitor.script,
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addUserScript(WKUserScript(source: PageBridge.clipboardScript,
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addUserScript(WKUserScript(source: PageBridge.stateScript,
                                           injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false
        // Safari's Web Inspector can attach only when asked for:
        //   defaults write <bundle id> WebInspector -bool YES
        if #available(macOS 13.3, *) {
            webView.isInspectable = UserDefaults.standard.bool(forKey: "WebInspector")
        }
    }

    // MARK: - 들어가기 · 떠나기

    /// 인증된 상태 응답을 읽는 쪽에서 지원 여부를 넘긴다. 응답 필드 형식은 호스트 쪽과 함께 정한다.
    func readAuthenticatedCapsLockSupport(_ supported: Bool?) { // Bareum
        guard isCurrent else { return } // Bareum
        hostSupportsCapsLock = supported == true // Bareum
        capture.hostSupportsCapsLock = hostSupportsCapsLock // Bareum
    } // Bareum

    /// 여는 것은 origin 뿐이다. 코드가 든 주소를 열면 WebKit 이력의 `initialURL` 에 남는다.
    func start() {
        guard isCurrent else { return }
        webView.load(URLRequest(url: origin))
    }

    /// 키 뗌을 같은 입력 채널의 복구까지만 보관한다.
    func releaseKeys(_ scripts: [String]) {
        guard canSendInput, !scripts.isEmpty else { return }
        evaluate("window.trvInput?.release(\(inputGeneration), function () {\n\(scripts.joined(separator: "\n"))\n});")
    }

    func forwardKey(_ script: String, release: Bool) {
        guard canSendInput else { return } // Bareum
        if release {
            releaseKeys([script])
        } else {
            evaluate("if (window.trvInput?.generation() === \(inputGeneration) && window.trvPictureReady?.()) { \(script) }")
        }
    }

    // 입력 허용은 세션에서만 바꾼다. 이전 문서의 비동기 응답으로 뒤집지 않는다.
    func setInput(_ mode: BareumInput) { // Bareum
        guard isCurrent, mode != input else { return }
        if canSendInput { releaseKeys(capture.stopRemoteInput()) }
        input = mode
        if pageArrived { syncPageInput() }
        owner?.sessionChanged(self)
    }

    private func syncPageInput() {
        webView.evaluateJavaScript("window.bareumSetInput('\(input.rawValue)')", in: nil, in: .defaultClient,
                                   completionHandler: nil)
    }

    func didClickScreen() {
        guard input == .waiting, owner?.screenVisible == true, isCurrent, pageArrived, remoteShowing else { return }
        setInput(.enabled)
        webView.window?.makeFirstResponder(webView)
    }

    func takeRetryCode() -> String? {
        defer { code = nil }
        return keepCodeForRetry ? code : nil
    }

    func evaluate(_ script: String) {
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    /// 키를 뗀 뒤 진행 중인 인증과 세션 생성을 기다리고, 삭제 응답까지 받은 뒤 화면을 떠난다.
    /// 응답이나 페이지가 멎어도 전체 대기 시간은 limit 안으로 제한한다.
    func leave(releasing scripts: [String], limit: TimeInterval = 2, completion: @escaping (LogoutResult?) -> Void) {
        code = nil
        capsHost.reset(capture) // Bareum
        let hadPicture = remoteShowing
        remoteShowing = false
        accessFlow.leave() // Bareum
        loginShowing = false
        leaveCompletion = completion
        // 창에서 떼어 낸 뒤에도 정리가 끝날 때까지 웹 화면의 처리를 중단하지 않는다.
        if #available(macOS 14, *) { webView.configuration.preferences.inactiveSchedulingPolicy = .none }
        for sheet in openSheets { sheet.sheetParent?.endSheet(sheet, returnCode: .cancel) }
        openSheets.removeAll()

        // Bareum — 이미 시작된 수동 요청의 결과는 페이지가 떠날 때까지 받는다.
        let content = webView.configuration.userContentController
        content.removeAllScriptMessageHandlers(from: .defaultClient)
        for name in [PageBridge.stateHandler, PageBridge.clipboardHandler,
                     PageBridge.clipboardReadHandler, PageBridge.statsHandler] {
            content.removeScriptMessageHandler(forName: name)
        }
        webView.uiDelegate = nil

        clickShield?.removeFromSuperview() // Bareum
        let farewell = ((canSendInput ? scripts : []) + [PageBridge.blurLoginScript + ";"]).joined(separator: "\n")
        let prepare = farewell + """

        if (location.origin !== new URL(expected).origin) return null;
        return await window.bareumLeave();
        """
        webView.callAsyncJavaScript(prepare, arguments: ["expected": origin.absoluteString], in: nil, in: .page) { [weak self] result in
            guard let self, self.leaveCompletion != nil else { return }
            self.stopLoginMessages()
            self.automaticLogin.notify(queue: .main) { [weak self] in
                self?.finishRequests(result, hadPicture: hadPicture)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self] in
            guard let self, self.leaveCompletion != nil else { return }
            Log.write("connection \(self.id): page did not leave in time, dropping it")
            self.stopLoginMessages()
            self.finishLeaving(timedOut: true)
        }
    }

    private func stopLoginMessages() { // Bareum
        acceptingResults = false
        owner?.access.abandon(manualLogins.keys) // Bareum
        manualLogins.removeAll()
        let content = webView.configuration.userContentController
        content.removeAllScriptMessageHandlers()
        content.removeAllUserScripts()
    }

    private func finishRequests(_ result: Result<Any, Error>, hadPicture: Bool) {
        guard leaveCompletion != nil else { return }
        guard case let .success(value) = result, let state = value as? [String: Any],
              let ids = state["ids"] as? [String],
              ids.allSatisfy({ $0.range(of: #"^[a-zA-Z0-9_-]{1,128}$"#, options: .regularExpression) != nil }) else {
            return self.depart(self.pageArrived || hadPicture ? .unknown : nil)
        }
        let known = state["uncertain"] as? Bool == false
        guard !ids.isEmpty else {
            // 로그인 화면만 열었다면 앞 세션의 결과를 유지한다.
            if !known { return self.depart(.unknown) }
            if state["opened"] as? Bool == true { return self.depart(.closed) }
            return self.depart(hadPicture ? .unknown : nil)
        }
        self.webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self, self.leaveCompletion != nil else { return }
            self.logoutClient = SessionLogout.send(ids: ids, origin: self.origin, cookies: cookies) { [weak self] result in
                self?.depart(known ? result : .unknown)
            }
        }
    }

    private func depart(_ result: LogoutResult?) {
        guard leaveCompletion != nil else { return }
        leaveResult = result
        webView.load(URLRequest(url: Self.blank))
    }

    private static let blank = URL(string: "about:blank")!

    private func finishLeaving(timedOut: Bool = false) {
        guard let done = leaveCompletion else { return }
        leaveCompletion = nil
        logoutClient?.invalidateAndCancel()
        logoutClient = nil
        webView.navigationDelegate = nil
        webView.stopLoading()
        // 응답이 오지 않아도 기존 페이지는 내린다. 빈 화면을 기다리며 한도를 넘기지 않는다.
        if timedOut && webView.url != Self.blank { webView.load(URLRequest(url: Self.blank)) }
        owner?.access.finishedLeaving(accessFlow) // Bareum
        done(leaveResult)
    }

    // MARK: - Page bridge

    /// True for a message from the main frame of the host page this session is connected to.
    func isHostPage(_ frame: WKFrameInfo) -> Bool {
        guard frame.isMainFrame else { return false }
        let source = frame.securityOrigin
        return Self.sameOrigin(origin, scheme: source.`protocol`, host: source.host,
                               port: source.port == 0 ? nil : source.port)
    }

    func receive(_ name: String, _ body: [String: Any]) {
        guard isCurrent else { return }
        switch name {
        case PageBridge.stateHandler:
            if body["sessionOpened"] as? Bool == true {
                owner?.sessionOpened(self)
                return
            }
            if let access = body["access"] as? [String:Any] { loginState = access }
            let wasLogin = loginShowing
            let generation = body["generation"] as? Int ?? 0
            let showing = body["remote"] as? Bool == true
            if remoteShowing && (!showing || inputGeneration != generation) {
                releaseKeys(capture.stopRemoteInput())
            }
            capsHost.update(self, capture: capture, showing: showing, generation: generation) // Bareum
            inputGeneration = generation
            connectionShowing = body["connectionShowing"] as? Bool == true // Bareum
            remoteShowing = showing
            loginShowing = body["login"] as? Bool == true
            if body["connected"] as? Bool == true { code = nil } // 쿠키로 들어가 코드가 필요 없었다.
            owner?.sessionChanged(self)
            refreshLoginHelp()
            if loginShowing {
                if !wasLogin { focusLoginField() }
                if loginState?["password"] as? Bool == true { code = nil }
                prepareLogin() // Bareum
            } else if wasLogin {
                accessFlow.cancelWait() // Bareum
                leaveLoginField()
            }
        case LoginHelp.editHandler: // Bareum
            if loginShowing { owner?.editLoginServer(self) } // Bareum
        case PageBridge.externalLinkHandler: // Bareum
            if pageArrived, let address = body["url"] as? String, let url = URL(string: address) { // Bareum
                openExternally(url) // Bareum
            } // Bareum
        case PageBridge.clipboardHandler:
            if let text = body["text"] as? String, text.utf8.count <= 16 * 1024 * 1024 {
                owner?.writeClipboard(text)
            }
        case PageBridge.statsHandler:
            if let line = body["line"] as? String { Log.write("stream " + String(line.prefix(1200))) }
        default:
            break
        }
    }

    func refreshLoginHelp() {
        guard isCurrent, let serverName = owner?.currentName else { return }
        if connectionShowing { HostCard.rename(webView, serverName) } // Bareum
        guard loginShowing else { return }
        let copy = Strings.loginHelp(serverName: HostCard.short(serverName)) // Bareum
        webView.callAsyncJavaScript(LoginHelp.script, arguments: ["copy": copy],
                                    in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// The password form is the one place the page needs real keyboard focus (on the
    /// remote screen keys are injected as events). Hand the keyboard to the web view
    /// again so WebKit treats the page as focused, then focus the field.
    func focusLoginField() {
        guard isCurrent, let host = webView.window, !webView.isHiddenOrHasHiddenAncestor else { return }
        if !host.isKeyWindow && host.isVisible && NSApp.isActive && host.attachedSheet == nil {
            host.makeKeyAndOrderFront(nil)
        }
        host.makeFirstResponder(nil)
        let accepted = host.makeFirstResponder(webView)
        webView.evaluateJavaScript(PageBridge.focusLoginScript) { result, error in
            let page = (result as? String) ?? (error == nil ? "no result" : "error")
            Log.write("login form shown: key=\(host.isKeyWindow) appActive=\(NSApp.isActive) webViewFirstResponder=\(accepted) page[\(page)]")
        }
    }

    /// The sign-in form is gone: take focus off the password field. WebKit can still leave
    /// Secure Event Input on after that (it did until the app was switched away from and
    /// back), so KeyCapture switches this process's own off once the remote screen is up.
    private func leaveLoginField() {
        evaluate(PageBridge.blurLoginScript)
    }

    /// This Mac's clipboard as plain text, for the host page's clipboard sync. Only the
    /// length is logged, never the text. Nil while the remote screen is not in front: what
    /// is copied in other apps while the viewer is in the background stays on this Mac.
    func localClipboardText() -> String? {
        guard isCurrent, canSendInput, capture.remoteInFront else {
            Log.write("clipboard read by page: refused, remote screen not in front")
            return nil
        }
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        guard text.utf8.count <= 16 * 1024 * 1024 else {
            Log.write("clipboard read by page: text too large, returned empty")
            return ""
        }
        Log.write("clipboard read by page: \(text.utf8.count) bytes")
        return text
    }

    // MARK: - Navigation policy

    var openLink: (URL) -> Void = { _ = NSWorkspace.shared.open($0) } // Bareum
    var downloadSaver: WKDownloadDelegate = DownloadSaver.shared
    private var canDownload: Bool { isCurrent && canSendInput && (!requiresScreenClick || pageArrived) } // Bareum

    private static func sameOrigin(_ origin: URL, scheme: String?, host: String?, port: Int?) -> Bool {
        func bare(_ host: String?) -> String? {
            host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        }
        guard let scheme = scheme?.lowercased(), scheme == origin.scheme?.lowercased() else { return false }
        let standard = scheme == "https" ? 443 : 80
        return bare(host) == bare(origin.host) && (port ?? standard) == (origin.port ?? standard)
    }

    // 기본 브라우저에는 격리된 스크립트에서 받은 웹 주소만 넘긴다.
    private func openExternally(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host != nil, url.user == nil, url.password == nil else { return } // Bareum
        openLink(url)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard isCurrent else {
            // 떠나는 중: 빈 화면으로 가는 것만 허락한다.
            decisionHandler(navigationAction.request.url == Self.blank ? .allow : .cancel)
            return
        }
        // 내려받기와 새 창은 현재 문서를 바꾸지 않는다. 처음 여는 주소와 본문 이동만 출처를 확인한다.
        if navigationAction.shouldPerformDownload { // Bareum
            decisionHandler(canDownload ? .download : .cancel)
            return
        }
        if requiresScreenClick, !pageArrived || navigationAction.targetFrame?.isMainFrame == true,
           !BareumOpenRequest.allows(navigationAction.request.url, from: origin) {
            decisionHandler(.cancel)
            return
        }
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" || scheme == "data"
            || Self.sameOrigin(origin, scheme: scheme, host: url.host, port: url.port) {
            decisionHandler(.allow)
            return
        }
        // 페이지 이동으로는 기본 브라우저를 열거나 연결 화면을 바꿀 수 없다.
        if navigationAction.targetFrame?.isMainFrame ?? true {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let http = navigationResponse.response as? HTTPURLResponse
        let attachment = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment")
        if attachment == true || !navigationResponse.canShowMIMEType {
            decisionHandler(canDownload ? .download : .cancel)
            return
        }
        if isCurrent, requiresScreenClick, navigationResponse.isForMainFrame, // Bareum
           !BareumOpenRequest.allows(navigationResponse.response.url, from: origin) {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = downloadSaver
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = downloadSaver
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard isCurrent else { return }
        Log.write("connection \(id): navigation started: \(origin.host ?? "?")")
        releaseKeys(capture.stopRemoteInput())
        capsHost.reset(capture) // Bareum
        loginState = nil // Bareum
        loginSerial = nil
        inputGeneration = 0
        connectionShowing = false // Bareum
        loginShowing = false
        remoteShowing = false
        owner?.sessionChanged(self)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard isCurrent else { return }
        syncPageInput() // Bareum
        pageArrived = true
        owner?.sessionChanged(self)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isCurrent else { return finishLeavingIfBlank() }
        owner?.sessionLoaded(self)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard isCurrent else {
            stopLoginMessages() // Bareum
            return finishLeaving()
        }
        loginState = nil
        pageArrived = false // Bareum
        remoteShowing = false
        loginShowing = false
        owner?.sessionChanged(self)
        owner?.sessionProcessExited(self)
    }

    /// 떠나기 시작하기 전에 열던 화면이 이제야 끝난 것은 떠난 것이 아니다.
    private func finishLeavingIfBlank() {
        if webView.url == Self.blank { finishLeaving() }
    }

    private func failed(_ error: Error) {
        let nsError = error as NSError
        // Cancelled loads and navigations turned into downloads are not failures.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
        guard isCurrent else { return finishLeavingIfBlank() }
        // 오류 글에는 주소가 들어 있을 수 있어 종류와 번호만 남긴다.
        Log.write("connection \(id): load error: \(nsError.domain) \(nsError.code)")
        owner?.session(self, failed: Self.explain(nsError))
    }

    static func explain(_ error: NSError) -> String {
        guard error.domain == NSURLErrorDomain else { return Strings.pageError(error.code) } // Bareum
        switch error.code {
        case NSURLErrorAppTransportSecurityRequiresSecureConnection: return Strings.blockedHTTP // Bareum
        case NSURLErrorTimedOut: return Strings.timedOut // Bareum
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return Strings.hostNotFound // Bareum
        case NSURLErrorCannotConnectToHost: return Strings.hostNotListening // Bareum
        case NSURLErrorNotConnectedToInternet: return Strings.noNetwork // Bareum
        case NSURLErrorNetworkConnectionLost: return Strings.networkLost // Bareum
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateHasUnknownRoot,
             NSURLErrorServerCertificateNotYetValid:
            return Strings.tlsFailed // Bareum
        default: return Strings.connectionError(error.code) // Bareum
        }
    }

    // MARK: - UI delegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        present(alert.window, "page alert", show: { alert.beginSheetModal(for: $0, completionHandler: $1) }) { _ in
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: Strings.ok) // Bareum
        alert.addButton(withTitle: Strings.cancel) // Bareum
        present(alert.window, "page confirm", show: { alert.beginSheetModal(for: $0, completionHandler: $1) }) {
            completionHandler($0 == .alertFirstButtonReturn)
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        present(panel, "file open panel", show: { panel.beginSheetModal(for: $0, completionHandler: $1) }) {
            completionHandler($0 == .OK ? panel.urls : nil)
        }
    }

    /// 페이지가 띄우는 창은 모두 이 연결의 창에 붙인다. 떠날 때 함께 닫혀 WebKit 이 답을 받는다.
    private func present(_ sheet: NSWindow, _ reason: String,
                         show: (NSWindow, @escaping (NSApplication.ModalResponse) -> Void) -> Void,
                         done: @escaping (NSApplication.ModalResponse) -> Void) {
        guard isCurrent, let window = webView.window else { return done(.cancel) }
        openSheets.append(sheet)
        capture.beginSuspend(reason)
        show(window) { [weak self, capture] response in
            capture.endSuspend(reason)
            self?.openSheets.removeAll { $0 === sheet }
            done(response)
        }
    }
}

/// Downloads (host → this Mac file transfer). 받는 중에 연결을 끊어도 끝까지 받도록 연결과 따로 산다.
final class DownloadSaver: NSObject, WKDownloadDelegate {
    static let shared = DownloadSaver()

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        var name = (suggestedFilename as NSString).lastPathComponent
        if name.isEmpty || name == "." || name == ".." { name = "download" }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var destination = directory.appendingPathComponent(name)
        var counter = 1
        while FileManager.default.fileExists(atPath: destination.path) {
            counter += 1
            let candidate = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
            destination = directory.appendingPathComponent(candidate)
        }
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        _ = NSApp.requestUserAttention(.informationalRequest)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        NSSound.beep()
    }
}
