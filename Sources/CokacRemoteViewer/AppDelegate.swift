import AppKit
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewer: ViewerController?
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
        let viewer = ViewerController()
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
        viewer?.connect(target)
    }

    private func showPermissionGate() {
        guard permissionAlert == nil, let window = viewer?.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "손쉬운 사용 권한이 필요합니다"
        alert.informativeText = "누른 키를 모두 원격 컴퓨터로 보내려면 이 권한이 있어야 합니다.\n\n"
            + "시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 「\(AppInfo.name)」을(를) 켜 주세요. 켜면 저절로 이어서 연결합니다."
        alert.addButton(withTitle: "시스템 설정 열기")
        alert.addButton(withTitle: "취소")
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

    /// 끝내기 전에 호스트가 세션을 놓게 한다. 페이지가 멎어 있어도 2초 안에 끝난다.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        prepareToTerminate { NSApp.reply(toApplicationShouldTerminate: true) }
    }

    func prepareToTerminate(_ reply: @escaping () -> Void) -> NSApplication.TerminateReply {
        if terminationPending { return .terminateLater }
        waitingTarget = nil
        guard let viewer, viewer.current != nil || !viewer.leaving.isEmpty else { return .terminateNow }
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

    private func buildMenu(_ viewer: ViewerController) {
        let name = AppInfo.name
        let mainMenu = NSMenu()

        let appMenu = NSMenu(title: name)
        appMenu.addItem(withTitle: "\(name) 정보",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let chordInfo = NSMenuItem(title: "Mac으로 돌아가기: \(KeyCapture.releaseChordLabel)", action: nil, keyEquivalent: "")
        chordInfo.isEnabled = false
        appMenu.addItem(chordInfo)
        let accessibility = NSMenuItem(title: "손쉬운 사용 권한 허용…",
                                       action: #selector(openAccessibilitySettings(_:)), keyEquivalent: "")
        accessibility.target = self
        appMenu.addItem(accessibility)
        accessibilityItem = accessibility
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "\(name) 가리기", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "\(name) 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        addSubmenu(appMenu, to: mainMenu)

        // 단축키는 가로채기가 꺼져 있을 때(서버 목록)만 듣는다. 원격 화면에서는 마우스로 누른다.
        let connectionMenu = NSMenu(title: "연결")
        func add(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = viewer
            connectionMenu.addItem(item)
        }
        add("연결 끊기", #selector(ViewerController.disconnectFromMenu(_:)), "d", [.command, .shift])
        add("서버 목록 보기", #selector(ViewerController.showListFromMenu(_:)), "l", [.command, .shift])
        add("이 서버를 목록에 추가…", #selector(ViewerController.addCurrentServer(_:)))
        add("새로고침", #selector(ViewerController.reloadFromMenu(_:)), "r", [.command, .shift])
        connectionMenu.addItem(.separator())
        add("서버 추가…", #selector(ViewerController.addServerFromMenu(_:)), "n")
        add("고른 서버 고치기…", #selector(ViewerController.editSelected(_:)), "e")
        add("맨 위에 고정", #selector(ViewerController.togglePinSelected(_:)), "p")
        add("고른 서버 지우기…", #selector(ViewerController.deleteSelected(_:)))
        addSubmenu(connectionMenu, to: mainMenu)

        // Needed for typing in local dialogs (connect sheet) and the page's own forms.
        let editMenu = NSMenu(title: "편집")
        editMenu.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "실행 복귀", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "오려두기", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "복사하기", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "붙여넣기", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "모두 선택", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        addSubmenu(editMenu, to: mainMenu)

        let viewMenu = NSMenu(title: "보기")
        viewMenu.addItem(withTitle: "영상 다시 표시", action: #selector(ViewerController.refreshVideo(_:)), keyEquivalent: "").target = viewer
        let fullScreen = NSMenuItem(title: "전체 화면", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreen)
        addSubmenu(viewMenu, to: mainMenu)

        let windowMenu = NSMenu(title: "윈도우")
        windowMenu.addItem(withTitle: "최소화", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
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
