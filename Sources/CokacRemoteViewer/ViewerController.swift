import AppKit
import WebKit

/// 창 하나. 서버 목록과, 있으면 지금 연결 하나의 화면을 번갈아 보인다.
///
/// 연결은 `current` 하나뿐이고 번호(`currentID`)로 가린다. 떠나기 시작하는 순간 번호를 버리므로
/// 그 뒤에는 이미 시작한 인증의 저장 결과만 받는다.
final class ViewerController: NSObject, NSWindowDelegate, NSMenuItemValidation {
    let window: BareumViewerWindow // Bareum
    let list: ServerListView
    let access: AccessLedger // Bareum
    let codes: AccessCodeStore // Bareum
    let store: ServerStore
    /// 연결하기 전에 묻는다. 거짓이면 연결하지 않는다(손쉬운 사용 권한이 아직 없다).
    var mayConnect: ((ConnectionTarget) -> Bool)?

    private(set) var current: RemoteSession?
    var currentID: Int? { current?.id }
    var currentName: String? { target?.name }
    /// 목록이 아니라 연결의 화면을 보이는 중.
    private(set) var screenVisible = false
    private(set) var leaving: [RemoteSession] = []

    private let capture: KeyCapture
    let dataStore: WKWebsiteDataStore // Bareum
    private var logoutResults: [String: LogoutResult] = [:]
    var cookieCleanup = CookieCleanup()
    var decidingOpen = false // Bareum
    private var pendingReloadID: Int?
    var cleaningAccess = false { didSet { if !cleaningAccess { resumeReload() } } } // Bareum
    var afterAccessCleanup: (() -> Void)? // Bareum
    let isThisMac: (String) -> Bool
    private let requestLocalNetwork: () -> Void
    private var requestedLocalNetwork = false
    private let clipboard: NSPasteboard
    private let toolbar = RemoteToolbar()
    private let cover = ConnectingView()
    private var target: ConnectionTarget?
    private var nextID = 1
    private var whenLeft: [() -> Void] = []
    private var recorded = false
    private(set) var quitting = false
    private var lastContentProcessExit: TimeInterval?
    private var editor: ServerEditor?
    private var accessWarningID: Int?

    init(codes: AccessCodeStore = MemoryAccessCodes(), // Bareum
         store: ServerStore = ServerStore(), capture: KeyCapture = .shared,
         dataStore: WKWebsiteDataStore = .default(), clipboard: NSPasteboard = .general,
         isThisMac: @escaping (String) -> Bool = { ThisMac.isSelf($0) },
         requestLocalNetwork: @escaping () -> Void = LocalNetworkPrivacy.request) {
        self.codes = codes // Bareum
        self.store = store
        access = AccessLedger(limitFile: store.file.deletingLastPathComponent().appendingPathComponent("access-limits.json")) // Bareum
        access.recoverBeforeOpening(store: store, codes: codes) // Bareum
        self.capture = capture
        self.dataStore = dataStore
        self.clipboard = clipboard
        self.isThisMac = isThisMac
        self.requestLocalNetwork = requestLocalNetwork
        let frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        list = ServerListView(frame: frame)
        window = BareumViewerWindow(contentRect: frame,
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()

        let content = NSView(frame: frame)
        for view in [list, cover] as [NSView] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        window.contentView = content
        window.contentMinSize = NSSize(width: 640, height: 420)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.toolbarStyle = .unified
        window.toolbar = toolbar.toolbar
        window.center()
        _ = window.setFrameAutosaveName("MainWindow")

        // 로그인 응답을 기다리는 동안 시트를 띄우면 입력과 접속이 함께 막힌다.
        access.onWarning = { [weak self] server, show in
            guard let self, !self.quitting else { return }
            if !self.screenVisible {
                if show { self.list.showMessage(Strings.accessStorageFailure) }
            } else if self.current?.serverID == server.id && self.current?.origin.absoluteString == server.address {
                self.accessWarningID = show ? self.currentID : nil
                self.captureStateChanged()
            }
        }
        wireList()
        list.probe.onChange = { [weak list] in list?.showProbeStatuses($0) } // Bareum
        toolbar.onDisconnect = { [weak self] in self?.disconnect() }
        toolbar.onReload = { [weak self] in self?.reload() }
        toolbar.onPick = { [weak self] server in self?.connect(server: server) }
        store.onChange = { [weak self] in self?.storeChanged() }
        list.show(servers: store.servers, recent: store.recent)
        if let name = store.setAside {
            list.showMessage(Strings.listReadFailure(name)) // Bareum
        } else if !store.listAvailable && !store.migrationFailed {
            list.showMessage(Strings.listUnavailable) // Bareum
        }
        if store.migrationFailed { list.showMessage(ServerStore.Problem.cannotSave.localizedDescription) } // Bareum
        showRestoreNotice() // Bareum
        refresh()

        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSApplication.didHideNotification, NSApplication.didUnhideNotification] { // Bareum
            center.addObserver(self, selector: #selector(windowFocusChanged(_:)), name: name, object: NSApp) // Bareum
        } // Bareum
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification] {
            center.addObserver(self, selector: #selector(windowFocusChanged(_:)), name: name, object: nil)
        }
    }

    private func wireList() {
        list.onConnectText = { [weak self] text in self?.connect(text: text) }
        list.onConnect = { [weak self] server in self?.connect(server: server) }
        list.onEdit = { [weak self] server in self?.edit(server) }
        list.onTogglePin = { [weak self] server in
            self?.attempt { try self?.store.setPinned(!server.pinned, id: server.id) }
        }
        list.onDelete = { [weak self] server in self?.confirmDelete(server) }
        list.onAdd = { [weak self] address in self?.addServer(address: address) }
        list.onDeleteRecent = { [weak self] address in self?.attempt { try self?.store.removeRecent(address) } }
        list.onBack = { [weak self] in self?.showScreen() }
    }

    // MARK: - 창

    func showWindow(orderFront: Bool = true) { // Bareum
        if window.isMiniaturized { window.deminiaturize(nil) }
        if orderFront { window.makeKeyAndOrderFront(nil) } // Bareum
        if !screenVisible {
            moveFocusToList()
            if !requestedLocalNetwork {
                requestedLocalNetwork = true
                requestLocalNetwork()
            }
        }
        updateViewerFocus()
    }

    @objc private func windowFocusChanged(_ notification: Notification) {
        updateViewerFocus()
        // Once more after AppKit has settled which window is key.
        DispatchQueue.main.async { [weak self] in self?.updateViewerFocus() }
    }

    /// Keys are captured only while the window showing the page is the key window.
    private func updateViewerFocus() {
        capture.setViewerFocused(window.isKeyWindow && !window.isMiniaturized && window.occlusionState.contains(.visible))
        updateProbes() // Bareum
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Coming back from another app, put the caret back in the sign-in field.
        if screenVisible, let current, current.loginShowing { current.focusLoginField() }
    }

    func windowDidEnterFullScreen(_ notification: Notification) { Log.write("window did enter full screen") }
    func windowDidExitFullScreen(_ notification: Notification) { Log.write("window did exit full screen") }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        updateViewerFocus()
        Log.write("viewer visible=\(window.occlusionState.contains(.visible)) minimized=\(window.isMiniaturized)")
    }

    private func updateProbes() { // Bareum
        list.probe.update(addresses: store.servers.map(\.address) + store.recent,
                          visible: !quitting && !screenVisible && NSApp.isActive && !NSApp.isHidden
                              && window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)) // Bareum
    } // Bareum

    /// 전체 화면에서는 도구 막대를 메뉴 막대와 함께 감추고, 위 끝에 마우스를 대면 내보인다.
    func window(_ window: NSWindow,
                willUseFullScreenPresentationOptions proposed: NSApplication.PresentationOptions = [])
        -> NSApplication.PresentationOptions {
        [.fullScreen, .autoHideToolbar, .autoHideMenuBar, .autoHideDock]
    }

    /// 화면 · 도구 막대 · 제목을 지금 상태에 맞춘다. 상태가 바뀔 때마다 이것 하나만 부른다.
    private func refresh() {
        let waiting = screenVisible && current?.pageArrived != true
        list.isHidden = screenVisible
        updateProbes() // Bareum
        cover.isHidden = !waiting
        cover.show(name: target?.name ?? "")
        current?.webView.isHidden = !screenVisible || waiting
        current?.clickShield?.update(visible: screenVisible) // Bareum
        toolbar.toolbar.isVisible = current != nil
        toolbar.show(servers: store.servers, current: current?.origin.absoluteString, name: target?.name ?? "")
        list.showOpenConnection(current == nil ? nil : target?.name)
        window.title = target.map { "\($0.name) — \(AppInfo.name)" } ?? AppInfo.name
        capture.secureEntryExpected = screenVisible && current?.loginShowing == true
        captureStateChanged() // Bareum
    }

    /// 키가 원격으로 가지 않는 상태와 웹 화면을 기다리는 상태를 알린다.
    private func subtitle(waiting: Bool) -> String {
        switch capture.status {
        case .needsPermission:
            return Strings.needsAccessibility // Bareum
        case .tapUnavailable:
            return Strings.tapUnavailable // Bareum
        case .secureInputBlocked:
            let holder = capture.secureInputHolder ?? Strings.anotherApp // Bareum
            return Strings.secureInput(holder) // Bareum
        case .armed, .localScreen, .released, .inactive:
            return waiting ? Strings.connecting : "" // Bareum
        }
    }

    func captureStateChanged() {
        let status = subtitle(waiting: screenVisible && current?.pageArrived != true)
        let warning = screenVisible && accessWarningID == currentID ? Strings.accessStorageFailure : ""
        window.subtitle = [status, warning].filter { !$0.isEmpty }.joined(separator: " · ")
        BareumCapsLockIndicator.update(in: window.contentView, enabled: capture.capsLockOn) // Bareum
    }

    // MARK: - 연결

    func connect(text: String) {
        guard let address = HostAddress.parse(text) else {
            list.showMessage(ConnectionTarget.BadAddress().localizedDescription)
            return
        }
        // 코드가 든 주소를 화면과 되돌리기 이력에 남기지 않는다.
        list.clearAddress()
        var target = ConnectionTarget(address: address)
        if let saved = store.server(address: address.originText) {
            target.serverID = saved.id // Bareum
            target.name = saved.name
            target.languageKey = saved.languageKey
        }
        connect(target)
    }

    func connect(server: Server) {
        attempt { connect(try ConnectionTarget(server: server)) }
    }

    /// 이미 그 서버에 붙어 있으면 그 화면으로 돌아간다. 아니면 지금 연결을 떠나고 새로 만든다.
    func connect(_ target: ConnectionTarget, fresh: Bool = false, selfChecked: Bool = false) { // Bareum
        guard !quitting, !cleaningAccess else { return } // Bareum
        if !fresh, target.code == nil, let current, current.origin == target.origin {
            showScreen()
            return
        }
        if target.requiresScreenClick && !selfChecked { // Bareum
            // 권한 대기, 새로고침, 재시도도 앞 연결을 떠나기 전에 확인한다.
            let previous = currentID
            checkExternalHost(target.origin) { [weak self] refused in
                guard let self, !self.quitting, self.currentID == previous else { return }
                if self.reloadBlocked {
                    if fresh, self.current?.origin == target.origin { self.pendingReloadID = previous }
                    return
                }
                if refused { self.tell(Strings.selfConnection) }
                else { self.connect(target, fresh: fresh, selfChecked: true) }
            }
            return
        }
        list.showMessage(nil)
        guard mayConnect?(target) ?? true else { return }
        leaveCurrent()

        let session = RemoteSession(id: nextID, target: target, owner: self, capture: capture,
                                    dataStore: dataStore, frame: window.contentView!.bounds)
        nextID += 1
        self.target = target
        self.target?.code = nil // 코드는 연결 하나에만 준다.
        recorded = false
        current = session
        access.connected(session.accessFlow, server: loginServer(session)) // Bareum
        window.session = session // Bareum
        session.webView.autoresizingMask = [.width, .height]
        window.contentView!.addSubview(session.webView)
        capture.languageKey = target.languageKey
        capture.capsLockAvailable = false // Bareum
        capture.hostSupportsCapsLock = false // Bareum
        Log.write("connection \(session.id): \(target.origin.host ?? "?")")
        showScreen()

        if selfChecked { // Bareum
            afterLeaving { [weak session] in session?.start() }
            return
        }
        // 자기 자신인지 본 뒤, 앞 연결이 떠난 뒤에 연다. 같은 서버를 새로 고칠 때 호스트가 앞 세션의
        // 삭제보다 새 연결을 먼저 받지 않게 한다.
        let host = target.origin.host ?? ""
        let isThisMac = self.isThisMac
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak session] in
            let refused = isThisMac(host)
            DispatchQueue.main.async {
                guard let self, let session, self.currentID == session.id else { return }
                if refused {
                    self.session(session, failed: Strings.selfConnection, // Bareum
                                 canRetry: false)
                } else {
                    self.afterLeaving { [weak session] in session?.start() }
                }
            }
        }
    }

    func logoutResult(on host: String) -> LogoutResult {
        logoutResults[host] ?? .absent
    }

    func markLogoutUnknown(on host: String) {
        logoutResults[host] = .unknown
    }

    // 새 화면이 아니라 실제 세션이 열린 때부터 새 결과를 기다린다.
    func sessionOpened(_ session: RemoteSession) {
        guard session === current else { return }
        markLogoutUnknown(on: HostAddress(origin: session.origin, code: nil).host)
    }

    // 새 요청은 버릴 수 있지만, 기존 세션의 복구는 확인이 끝날 때까지 보관한다.
    private var reloadBlocked: Bool { decidingOpen || cleaningAccess || window.attachedSheet != nil } // Bareum

    func reload() {
        pendingReloadID = currentID
        resumeReload()
    }

    func resumeReload() {
        guard !reloadBlocked, let id = pendingReloadID else { return }
        pendingReloadID = nil
        if id == currentID, var target { // Bareum
            target.code = current?.code
            connect(target, fresh: true)
        }
    }

    func windowDidEndSheet(_ notification: Notification) {
        // 시트 응답에서 연결을 바꿀 수 있으므로 응답 처리가 끝난 뒤 다시 본다.
        DispatchQueue.main.async { [weak self] in self?.resumeReload() }
    }

    /// 끊고 서버 목록으로 돌아온다. 앱은 끝나지 않는다.
    func disconnect() {
        guard current != nil else { return }
        leaveCurrent()
    }

    /// ① 그 자리에서 가로채기를 끄고 연결 번호를 버린 뒤, 입력 대상을 목록으로 옮긴다 ② 눌린 키의 뗌과
    /// ③ 페이지 떠나기는 떠나는 그 연결의 웹 화면에만 실행한다 ④ 다 떠나면 버린다.
    /// ②~④ 가 늦어도 ① 은 이미 끝나 있다.
    private func leaveCurrent() {
        guard let session = current else { return }
        let releases = capture.closeScreen()
        current = nil
        window.session = nil // Bareum
        pendingReloadID = nil
        target = nil
        screenVisible = false
        capture.setRemoteShowing(false)
        refresh()
        moveFocusToList()
        session.webView.removeFromSuperview()
        capture.checkHealth() // 로그인 양식에서 끊었으면 남은 보안 입력을 끈다.
        Log.write("connection \(session.id): leaving")

        leaving.append(session)
        let host = HostAddress(origin: session.origin, code: nil).host
        session.leave(releasing: releases) { [weak self, unowned session] result in
            guard let self else { return }
            if let result { self.logoutResults[host] = result }
            Log.write("connection \(session.id): left")
            self.leaving.removeAll { $0 === session }
            guard self.leaving.isEmpty else { return }
            let waiting = self.whenLeft
            self.whenLeft = []
            waiting.forEach { $0() }
        }
    }

    func afterLeaving(_ work: @escaping () -> Void) {
        if leaving.isEmpty { work() } else { whenLeft.append(work) }
    }

    /// 앱을 끝내기 전에 호스트가 세션을 놓게 한다. `done` 은 늦어도 몇 초 안에 불린다.
    func leaveForQuit(_ done: @escaping () -> Void) {
        quitting = true
        list.showMessage(nil)
        leaveCurrent()
        afterLeaving { [self] in if cleaningAccess { afterAccessCleanup = done } else { done() } } // Bareum
    }

    private func moveFocusToList() {
        window.makeFirstResponder(list.preferredFocus)
    }

    /// 연결을 둔 채 서버 목록을 본다. 목록을 보는 동안 키는 이 Mac 의 것이다.
    func showList() {
        guard screenVisible, let current else { return }
        let releases = capture.closeScreen()
        screenVisible = false
        refresh()
        moveFocusToList()
        capture.checkHealth()
        current.releaseKeys(releases)
    }

    private func showScreen() {
        guard let current else { return }
        screenVisible = true
        refresh()
        if current.input != .waiting || !current.remoteShowing { // Bareum
            window.makeFirstResponder(current.pageArrived ? current.webView : nil)
        }
        capture.openScreen()
        if current.loginShowing { current.focusLoginField() }
    }

    // MARK: - 지금 연결이 알려 오는 것 (번호는 RemoteSession 이 먼저 본다)

    func sessionChanged(_ session: RemoteSession) {
        let arrived = session.pageArrived && session.webView.isHidden && screenVisible
        refresh()
        if arrived && session.canSendInput { window.makeFirstResponder(session.webView) }
        capture.setRemoteShowing(session.pageArrived && session.remoteShowing && session.canSendInput) // Bareum
    }

    /// 한 번이라도 열린 주소만 최근 접속에 남긴다. 잘못 친 주소는 남지 않는다.
    func sessionLoaded(_ session: RemoteSession) {
        guard !recorded else { return }
        recorded = true
        attempt { try store.addRecent(session.origin.absoluteString) }
    }

    func session(_ session: RemoteSession, failed reason: String, canRetry: Bool = true) {
        guard session.id == currentID, var retryTarget = target else { return }
        if canRetry { retryTarget.code = session.takeRetryCode() }
        retryTarget.keepCodeForRetry = false
        disconnect()
        list.showMessage("\(retryTarget.name): \(reason)", retry: canRetry ? { [weak self] in
            self?.connect(retryTarget)
        } : nil)
    }

    func sessionProcessExited(_ session: RemoteSession) {
        guard session.id == currentID else { return }
        if !screenVisible {
            self.session(session, failed: Strings.contentClosed) // Bareum
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let again = lastContentProcessExit.map { now - $0 < 15 } ?? false
        lastContentProcessExit = now
        Log.write("web content process terminated\(again ? " again, not reloading" : ", reloading")")
        if again {
            self.session(session, failed: Strings.contentClosedAgain) // Bareum
        } else {
            reload()
        }
    }

    func writeClipboard(_ text: String) {
        clipboard.clearContents()
        clipboard.setString(text, forType: .string)
    }

    /// 가로챈 키를 지금 연결에 보낸다.
    func forward(_ script: String, release: Bool) {
        current?.forwardKey(script, release: release)
    }

    /// Performs a real paste in the page so the viewer receives a native `paste` event
    /// with this Mac's clipboard (its Cmd+V clipboard sync waits for that event).
    func pasteFromLocalClipboard() {
        guard screenVisible, let current, current.canSendInput else { return } // Bareum
        let webView = current.webView
        let responder = window.firstResponder as? NSView
        if responder == nil || !responder!.isDescendant(of: webView) {
            window.makeFirstResponder(webView)
        }
        NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
    }

    // MARK: - 목록 고치기

    private func storeChanged() {
        list.show(servers: store.servers, recent: store.recent)
        // 붙어 있는 서버를 고쳤으면 이름과 한/영 방식을 바로 쓴다.
        if let origin = current?.origin.absoluteString, let saved = store.server(address: origin) {
            let nameChanged = target?.name != saved.name
            target?.name = saved.name
            target?.languageKey = saved.languageKey
            capture.languageKey = saved.languageKey
            if nameChanged { current?.refreshLoginHelp() }
        }
        refresh()
    }

    func attempt(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            tell(error.localizedDescription)
        }
    }

    func tell(_ message: String, done: @escaping () -> Void = {}) { // Bareum
        guard screenVisible else {
            list.showMessage(message)
            return done()
        }
        let alert = NSAlert()
        alert.messageText = message
        present(alert) { _ in done() }
    }

    func present(_ alert: NSAlert, done: @escaping (NSApplication.ModalResponse) -> Void) {
        capture.beginSuspend("alert")
        alert.beginSheetModal(for: window) { [capture] response in
            capture.endSuspend("alert")
            done(response)
        }
    }

    func editLoginServer(_ session: RemoteSession) { // Bareum
        guard session === current, screenVisible, session.loginShowing else { return }
        let address = session.origin.absoluteString
        if let saved = store.server(address: address) { edit(saved) }
        else { addServer(address: address, name: currentName ?? "") }
    }

    func addServer(address: String = "", name: String = "") {
        openEditor(ServerEditor(server: nil, name: name, address: address))
    }

    func edit(_ server: Server) {
        openEditor(ServerEditor(server: server))
    }

    func openEditor(_ editor: ServerEditor, afterDenial: Bool = false) {
        guard window.attachedSheet == nil else { return }
        do { try configureAccess(editor) } // Bareum
        catch {
            if afterDenial, let server = editor.original { access.storageFailed(server) }
            else { tell(error.localizedDescription) }
            return
        }
        self.editor = editor
        capture.beginSuspend("server editor")
        window.beginSheet(editor.window) { [weak self] _ in
            self?.capture.endSuspend("server editor")
            self?.editor = nil
            editor.afterSave?() // Bareum
        }
    }

    private func confirmDelete(_ server: Server) {
        guard window.attachedSheet == nil else { return }
        present(Self.deleteAlert(for: server)) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.attempt { try self?.applyEdit(old: server, next: nil, change: .clear) }
            self?.moveFocusToList()
        }
    }

    static func deleteAlert(for server: Server) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = Strings.confirmRemove(server.name) // Bareum
        alert.informativeText = HostAddress.displayText(server.address) + "\n" + Strings.logoutHelp // Bareum
        let delete = alert.addButton(withTitle: Strings.remove) // Bareum
        delete.hasDestructiveAction = true
        // Return 한 번에 지워지지 않게 한다. Return 은 취소다.
        delete.keyEquivalent = ""
        alert.addButton(withTitle: Strings.cancel).keyEquivalent = "\r" // Bareum
        return alert
    }

    // MARK: - 메뉴 「연결」

    @objc func disconnectFromMenu(_ sender: Any?) { disconnect() }
    @objc func showListFromMenu(_ sender: Any?) { showList() }
    @objc func reloadFromMenu(_ sender: Any?) { reload() }
    @objc func refreshVideo(_ sender: Any?) {
        Log.write("manual video refresh requested")
        current?.evaluate("window.dispatchEvent(new Event('trv-refresh-video'))")
    }
    @objc func addCurrentServer(_ sender: Any?) {
        guard let current else { return }
        addServer(address: current.origin.absoluteString, name: target?.name ?? "")
    }
    @objc func addServerFromMenu(_ sender: Any?) { addServer() }
    @objc func editSelected(_ sender: Any?) { list.selectedServer.map(edit) }
    @objc func togglePinSelected(_ sender: Any?) { list.selectedServer.map { list.onTogglePin?($0) } }
    @objc func deleteSelected(_ sender: Any?) { list.deleteSelection() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let selected = screenVisible ? nil : list.selectedServer
        switch item.action {
        case #selector(disconnectFromMenu), #selector(reloadFromMenu): return current != nil
        case #selector(showListFromMenu), #selector(refreshVideo): return screenVisible
        case #selector(addCurrentServer):
            return current.map { store.server(address: $0.origin.absoluteString) == nil } ?? false
        case #selector(editSelected): return selected != nil
        case #selector(togglePinSelected):
            item.title = selected?.pinned == true ? Strings.unpin : Strings.pin // Bareum
            return selected != nil
        case #selector(deleteSelected): return !screenVisible && list.hasSelection
        case #selector(backUpServers): return canTransfer && !store.servers.isEmpty // Bareum
        case #selector(restoreServers): return canTransfer // Bareum
        default: return true
        }
    }
}

/// 첫 화면이 오기 전, 빈 웹 화면 대신 보인다.
final class ConnectingView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()

    override init(frame: NSRect) {
        super.init(frame: frame)
        spinner.style = .spinning
        label.font = .preferredFont(forTextStyle: .title3)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) // Bareum — 긴 이름이 창보다 넓은 화면을 만들지 않게 한다.
        let stack = NSStackView(views: [spinner, label])
        stack.orientation = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -48),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }

    func show(name: String) {
        label.stringValue = Strings.connectingTo(name) // Bareum
        if isHidden { spinner.stopAnimation(nil) } else { spinner.startAnimation(nil) }
    }
}
