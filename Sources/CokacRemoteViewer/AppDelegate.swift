import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewer: ViewerController?
    private let openInbox = BareumOpenInbox() // Bareum

    func application(_ application: NSApplication, open urls: [URL]) { // Bareum
        guard !terminationPending, let scheme = BareumOpenRequest.scheme(in: Bundle.main.infoDictionary) else { return }
        openInbox.receive(urls, scheme: scheme)
    }

    private var accessibilityItem: NSMenuItem?
    private var healthTimer: Timer?
    private var lastHealthTick = ProcessInfo.processInfo.systemUptime
    private var signalSources: [DispatchSourceSignal] = []
    private var terminationPending = false
    /// The sheet that stands in the way until Accessibility is granted.
    private var permissionAlert: NSAlert?
    /// 권한을 기다리는 연결. 권한이 켜지면 이어서 연결하고, 취소하면 버린다.
    private var waitingTarget: ConnectionTarget?

    override init() { super.init() }

    init(viewer: ViewerController) {
        self.viewer = viewer
        super.init()
    }

    @objc func reopenViewer(_ notification: Notification) { bringViewerToFront() }

    private func bringViewerToFront() {
        guard let viewer, !terminationPending else { return }
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        viewer.showWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        bringViewerToFront()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.start()
        #if LOCAL_NETWORK_TEST
        Log.write("local network test build")
        #endif
        let info = Bundle.main.infoDictionary
        Log.write("launch \(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?")) macOS \(ProcessInfo.processInfo.operatingSystemVersionString) path=\(Bundle.main.bundlePath) accessibility=\(AXIsProcessTrusted())")
        let capture = KeyCapture.shared
        capture.restoreLeftovers()
        CrashGuard.install()
        installTerminationSignalHandlers()
        let viewer = ViewerController(codes: KeychainAccessCodes()) // Bareum
        self.viewer = viewer
        buildMenu(viewer)
        viewer.mayConnect = { [weak self] target in self?.permitted(target) ?? true }
        capture.onForward = { [weak viewer] script, release in viewer?.forward(script, release: release) }
        capture.onNativePaste = { [weak viewer] in viewer?.pasteFromLocalClipboard() }
        capture.onRelease = { NSApp.hide(nil) }
        capture.onStateChange = { [weak self] in self?.refreshCaptureUI() }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(appDidBecomeActive(_:)),
                           name: NSApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(appDidResignActive(_:)),
                           name: NSApplication.didResignActiveNotification, object: nil)

        _ = capture.installTapIfPossible(prompt: false)
        capture.installLocalMonitor()
        let timer = Timer(timeInterval: 0.25, target: self, selector: #selector(healthTick(_:)),
                          userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer

        viewer.showWindow()
        NSApp.activate(ignoringOtherApps: true)
        capture.setAppActive(NSApp.isActive)
        refreshCaptureUI()
        openInbox.ready { [weak self] request in // Bareum
            guard let self, !self.terminationPending, self.waitingTarget == nil else { return }
            self.viewer?.open(request, bringToFront: self.bringViewerToFront)
        }
    }

    // MARK: - Permission gate

    /// Connects only once the keyboard can be captured. Without Accessibility every key
    /// would be handled by this Mac, which is what the app exists to prevent, so it does
    /// not connect at all until then. 서버 목록은 권한 없이도 쓴다.
    private func permitted(_ target: ConnectionTarget) -> Bool {
        if KeyCapture.shared.installTapIfPossible(prompt: false) { return true }
        waitingTarget = target
        showPermissionGate()
        return false
    }

    private func connectWaiting() {
        guard let target = waitingTarget else { return }
        waitingTarget = nil
        viewer?.connect(target, fresh: target.requiresScreenClick) // Bareum
    }

    private func showPermissionGate() {
        guard permissionAlert == nil, let window = viewer?.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = Strings.accessibilityRequired // Bareum
        alert.informativeText = Strings.accessibilityHelp(AppInfo.name) // Bareum
        alert.addButton(withTitle: Strings.openSettings) // Bareum
        alert.addButton(withTitle: Strings.cancel) // Bareum
        permissionAlert = alert
        Log.write("permission gate shown: not connecting without Accessibility")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            self.permissionAlert = nil
            if KeyCapture.shared.tapInstalled {
                // Granted meanwhile: the health timer closed the sheet.
                self.connectWaiting()
            } else if response == .alertFirstButtonReturn {
                self.openAccessibilitySettings(nil)
                // Stay in the way while the user is in System Settings.
                DispatchQueue.main.async { self.showPermissionGate() }
            } else {
                self.waitingTarget = nil
            }
        }
    }

    private func dismissPermissionGate() {
        guard let sheet = permissionAlert?.window, let parent = sheet.sheetParent else { return }
        parent.endSheet(sheet)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// 끝내기 전에 호스트가 세션을 놓게 한다. 세션 종료와 쿠키 정리는 각각 최대 2초 기다린다.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        prepareToTerminate { NSApp.reply(toApplicationShouldTerminate: true) }
    }

    func prepareToTerminate(_ reply: @escaping () -> Void) -> NSApplication.TerminateReply {
        if terminationPending { return .terminateLater }
        waitingTarget = nil
        guard let viewer, viewer.current != nil || !viewer.leaving.isEmpty || viewer.cleaningAccess else { return .terminateNow }
        terminationPending = true
        viewer.leaveForQuit(reply)
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        KeyCapture.shared.shutdown()
        Log.flush()
    }

    // MARK: - Activation & health

    @objc private func appDidBecomeActive(_ notification: Notification) {
        KeyCapture.shared.setAppActive(true)
    }

    @objc private func appDidResignActive(_ notification: Notification) {
        KeyCapture.shared.setAppActive(false)
    }

    @objc private func healthTick(_ timer: Timer) {
        let capture = KeyCapture.shared
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastHealthTick > 2.5 {
            Log.write("main timer gapMs=\(Int((now - lastHealthTick) * 1000)) active=\(NSApp.isActive)")
        }
        lastHealthTick = now
        if !capture.tapInstalled {
            _ = capture.installTapIfPossible(prompt: false)
        }
        capture.checkHealth()
        if permissionAlert != nil && capture.tapInstalled {
            dismissPermissionGate() // its completion handler connects
        }
    }

    @objc private func openAccessibilitySettings(_ sender: Any?) {
        _ = KeyCapture.shared.installTapIfPossible(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            _ = NSWorkspace.shared.open(url)
        }
    }

    private func refreshCaptureUI() {
        let capture = KeyCapture.shared
        accessibilityItem?.isHidden = capture.tapInstalled
        viewer?.captureStateChanged()
    }

    // MARK: - Setup

    func installTerminationSignalHandlers(signals: [Int32] = [SIGTERM, SIGINT, SIGHUP],
                                          requestQuit: @escaping () -> Void = { NSApp.terminate(nil) }) {
        for sig in signals {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                // 메인 큐 안에서 바로 끝내면 종료를 기다리는 동안 그 큐가 막혀 2초 제한이 돌지 못한다.
                RunLoop.main.perform(inModes: [.common]) {
                    if self?.terminationPending == false { requestQuit() }
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    deinit { signalSources.forEach { $0.cancel() } }

    @objc private func showAbout(_ sender: Any?) { // Bareum
        NSApp.orderFrontStandardAboutPanel(sender) // Bareum
    }

    func buildMenu(_ viewer: ViewerController) { // Bareum
        let name = AppInfo.name
        let mainMenu = NSMenu()

        let appMenu = NSMenu(title: name)
        appMenu.addItem(withTitle: Strings.about(name), // Bareum
                        action: #selector(showAbout(_:)), keyEquivalent: "").target = self // Bareum
        appMenu.addItem(.separator())
        let chordInfo = NSMenuItem(title: Strings.returnToMac(KeyCapture.releaseChordLabel), action: nil, keyEquivalent: "") // Bareum
        chordInfo.isEnabled = false
        appMenu.addItem(chordInfo)
        let accessibility = NSMenuItem(title: Strings.allowAccessibility, // Bareum
                                       action: #selector(openAccessibilitySettings(_:)), keyEquivalent: "")
        accessibility.target = self
        appMenu.addItem(accessibility)
        accessibilityItem = accessibility
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: Strings.hide(name), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h") // Bareum
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: Strings.quit(name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q") // Bareum
        addSubmenu(appMenu, to: mainMenu)

        // 단축키는 가로채기가 꺼져 있을 때(서버 목록)만 듣는다. 원격 화면에서는 마우스로 누른다.
        let connectionMenu = NSMenu(title: Strings.connect) // Bareum
        func add(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = viewer
            connectionMenu.addItem(item)
        }
        add(Strings.disconnect, #selector(ViewerController.disconnectFromMenu(_:)), "d", [.command, .shift]) // Bareum
        add(Strings.showServers, #selector(ViewerController.showListFromMenu(_:)), "l", [.command, .shift]) // Bareum
        add(Strings.addCurrent, #selector(ViewerController.addCurrentServer(_:))) // Bareum
        add(Strings.reload, #selector(ViewerController.reloadFromMenu(_:)), "r", [.command, .shift]) // Bareum
        connectionMenu.addItem(.separator())
        add(Strings.addServerMenu, #selector(ViewerController.addServerFromMenu(_:)), "n") // Bareum
        add(Strings.editSelected, #selector(ViewerController.editSelected(_:)), "e") // Bareum
        add(Strings.pin, #selector(ViewerController.togglePinSelected(_:)), "p") // Bareum
        add(Strings.deleteSelected, #selector(ViewerController.deleteSelected(_:))) // Bareum
        connectionMenu.addItem(.separator()) // Bareum
        add(Strings.backUpMenu, #selector(ViewerController.backUpServers(_:))) // Bareum
        add(Strings.restoreMenu, #selector(ViewerController.restoreServers(_:))) // Bareum
        addSubmenu(connectionMenu, to: mainMenu)

        // Needed for typing in local dialogs (connect sheet) and the page's own forms.
        let editMenu = NSMenu(title: Strings.editMenu) // Bareum
        editMenu.addItem(withTitle: Strings.undo, action: Selector(("undo:")), keyEquivalent: "z") // Bareum
        editMenu.addItem(withTitle: Strings.redo, action: Selector(("redo:")), keyEquivalent: "Z") // Bareum
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: Strings.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x") // Bareum
        editMenu.addItem(withTitle: Strings.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "c") // Bareum
        editMenu.addItem(withTitle: Strings.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v") // Bareum
        editMenu.addItem(withTitle: Strings.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "a") // Bareum
        addSubmenu(editMenu, to: mainMenu)

        let viewMenu = NSMenu(title: Strings.view) // Bareum
        viewMenu.addItem(withTitle: Strings.refreshVideo, action: #selector(ViewerController.refreshVideo(_:)), keyEquivalent: "").target = viewer // Bareum
        let fullScreen = NSMenuItem(title: Strings.fullScreen, action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f") // Bareum
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreen)
        addSubmenu(viewMenu, to: mainMenu)

        let windowMenu = NSMenu(title: Strings.window) // Bareum
        windowMenu.addItem(withTitle: Strings.minimize, action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m") // Bareum
        addSubmenu(windowMenu, to: mainMenu)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func addSubmenu(_ submenu: NSMenu, to menu: NSMenu) {
        let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }
}
