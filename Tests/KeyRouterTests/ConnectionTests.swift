import AppKit
import WebKit
import XCTest
@testable import CokacRemoteViewer

/// 연결 → 끊기 → 다시 연결. 창을 화면에 올리지 않고, 이 Mac 의 키보드 · 단축키 · 클립보드 ·
/// 보안 입력을 건드리지 않는다.
final class ConnectionTests: XCTestCase {
    private var host: FakeHost!
    private var folder: URL!
    private var viewer: ViewerController!
    private var capture: KeyCapture!
    private var clipboard: NSPasteboard!
    /// 이 앱이 쥔 보안 입력을 흉내 낸다.
    private var secureInputOn = false
    private var accessibilityTrusted = true
    private var eventTapEnabled = true
    private var shortcutRestores = 0

    override func setUpWithError() throws {
        _ = NSApplication.shared
        host = try FakeHost()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("viewer-\(UUID().uuidString)")
        clipboard = NSPasteboard(name: .init("remote-viewer-test-\(UUID().uuidString)"))
        capture = KeyCapture(simulated: true, secureInput: .init(
            isOn: { [unowned self] in self.secureInputOn }, ownerPID: { getpid() },
            releaseOwn: { [unowned self] in self.secureInputOn = false }),
            trusted: { [unowned self] in self.accessibilityTrusted },
            simulatedTapEnabled: { [unowned self] in self.eventTapEnabled },
            restoreShortcuts: { [unowned self] in self.shortcutRestores += 1 })
        viewer = makeViewer()
        capture.setAppActive(true)
    }

    override func tearDown() {
        viewer.disconnect()
        wait("떠남") { self.viewer.leaving.isEmpty }
        clipboard.releaseGlobally()
        host.stop()
        viewer = nil
    }

    private func makeViewer(codes: AccessCodeStore = MemoryAccessCodes(), isThisMac: @escaping (String) -> Bool = { _ in false },
                            requestLocalNetwork: @escaping () -> Void = {}) -> ViewerController {
        let made = ViewerController(codes: codes, store: ServerStore(file: folder.appendingPathComponent("servers.json")), capture: capture,
                                    dataStore: .nonPersistent(), clipboard: clipboard, isThisMac: isThisMac,
                                    requestLocalNetwork: requestLocalNetwork)
        capture.onForward = { [weak made] script, release in made?.forward(script, release: release) }
        capture.onStateChange = { [weak made] in made?.captureStateChanged() }
        return made
    }

    private func wait(_ what: String, _ seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
                      until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            if Date() > end { return XCTFail("기다리다 지침: \(what)", file: file, line: line) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    /// 창이 화면에 없어 키 창이 될 수 없으므로 그 값만 대신 준다.
    private func focus() { capture.setViewerFocused(true) }

    private func js(_ script: String, in webView: WKWebView) -> Any? {
        var result: Any??
        webView.evaluateJavaScript(script) { value, _ in result = .some(value) }
        wait("스크립트") { result != nil }
        return result!
    }

    private func connectWithCode() {
        viewer.connect(text: host.origin.absoluteString + "t/" + FakeHost.code)
        wait("원격 화면") { self.viewer.current?.remoteShowing == true }
        focus()
        XCTAssertTrue(capture.armed)
    }

    private var deleted: [String] { host.requests.filter { $0.method == "DELETE" }.map(\.path) }

    // MARK: -

    func testCapsLockPassesImmediatelyWhenDisconnectedOrInactive() {
        connectWithCode()
        let press = KeyRouter.Event.media(nxKey: 4, down: true, isRepeat: false)
        let flags = KeyRouter.Flags.capsLock
        XCTAssertTrue(capture.process(press, flags: flags))
        capture.setAppActive(false)
        XCTAssertFalse(capture.process(press, flags: flags))
        XCTAssertFalse(capture.process(.flagsChanged(keyCode: 57), flags: flags))
        capture.setAppActive(true)
        XCTAssertTrue(capture.process(press, flags: flags))
        viewer.disconnect()
        XCTAssertFalse(capture.process(press, flags: flags))
        XCTAssertFalse(capture.process(.flagsChanged(keyCode: 57), flags: flags))
    }

    func testCapsLockAndLetterOutputForEveryLanguageKey() throws {
        connectWithCode()
        let page = try XCTUnwrap(viewer.current?.webView)
        wait("Mac 상태 응답") { self.capture.capsLockAvailable }
        let settings: [(LanguageKey, Bool, String)] = [
            (.auto, false, "Space ctrl alt"),
            (.auto, true, "CapsLock"),
            (.controlOptionSpace, false, "Space ctrl alt"),
            (.controlSpace, false, "Space ctrl"),
            (.lang1, false, "Lang1"),
            (.capsLock, false, "CapsLock"),
        ]
        XCTAssertEqual(Set(settings.map { $0.0 }), Set(LanguageKey.allCases))
        for (key, supported, switchKey) in settings {
            capture.languageKey = key
            capture.hostSupportsCapsLock = supported
            for locked in [false, true] {
                let before = js("keys.length", in: page) as? Int ?? 0
                capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [.capsLock], timestamp: 1)
                capture.process(.flagsChanged(keyCode: 57), flags: [.capsLock])
                if locked {
                    capture.process(.media(nxKey: 4, down: true, isRepeat: true), flags: [.capsLock], timestamp: 1.2)
                }
                let flags: KeyRouter.Flags = locked ? [.capsLock] : []
                capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: flags, timestamp: locked ? 2 : 1.1)
                capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: flags)
                capture.process(.keyUp(keyCode: 0), flags: flags)

                let events = try XCTUnwrap(js("keys.slice(\(before))", in: page) as? [String])
                XCTAssertEqual(events.filter { $0 == "+" + switchKey }.count, locked ? 0 : 1, "\(key), \(locked): \(events)")
                let suffix = locked ? " caps" : ""
                XCTAssertEqual(Array(events.suffix(2)), ["+KeyA" + suffix, "-KeyA" + suffix], "\(key), \(locked)")
                if locked {
                    capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [], timestamp: 3)
                    capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: [], timestamp: 3.1)
                }
            }
        }
    }

    func testCapsHostAndIndicatorAfterReloadAndReconnect() throws {
        connectWithCode()
        let content = try XCTUnwrap(viewer.window.contentView)
        func lockAndCheck() throws {
            wait("현재 연결의 Mac 확인") { self.capture.capsLockAvailable }
            focus()
            capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [], timestamp: 1)
            capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: [], timestamp: 2)
            let indicator = try XCTUnwrap(content.subviews.last as? BareumCapsLockIndicator)
            XCTAssertEqual(content.subviews.filter { $0 is BareumCapsLockIndicator }.count, 1)
            for edge in [NSLayoutConstraint.Attribute.top, .trailing] {
                XCTAssertTrue(content.constraints.contains {
                    $0.firstItem === indicator && $0.secondItem === content.safeAreaLayoutGuide &&
                    $0.firstAttribute == edge && $0.secondAttribute == edge
                })
            }
        }
        try lockAndCheck()
        viewer.reload()
        XCTAssertFalse(capture.capsLockAvailable)
        XCTAssertFalse(content.subviews.contains { $0 is BareumCapsLockIndicator })
        try lockAndCheck()

        let web = try XCTUnwrap(viewer.current?.webView)
        _ = js("transport('disconnected', 'open')", in: web)
        wait("단절") { !self.capture.armed }
        XCTAssertFalse(capture.capsLockAvailable)
        XCTAssertFalse(content.subviews.contains { $0 is BareumCapsLockIndicator })
        _ = js("transport('connected', 'open')", in: web)
        try lockAndCheck()

        // 이미 떠 있는 표시 위에 새 웹 화면이 붙은 경우도 갱신 한 번에 복구한다.
        content.addSubview(web, positioned: .above, relativeTo: nil)
        viewer.captureStateChanged()
        XCTAssertTrue(content.subviews.last is BareumCapsLockIndicator)
        XCTAssertEqual(content.subviews.filter { $0 is BareumCapsLockIndicator }.count, 1)
    }

    func testUnsavedWindowsAndSavedMacLabelDoNotEnableCaps() throws {
        host.stop()
        host = try FakeHost(platform: "windows")
        connectWithCode()
        wait("로그인 뒤 상태 확인") {
            self.host.requests.filter { $0.path == "/api/status" && $0.cookie.contains("fake=yes") }.count >= 2
        }
        XCTAssertFalse(capture.capsLockAvailable)
        try viewer.store.save(Server(name: "Mac", address: host.origin.absoluteString, kind: .mac))
        XCTAssertFalse(capture.capsLockAvailable)
        capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [], timestamp: 1)
        capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: [], timestamp: 2)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertFalse(viewer.window.contentView!.subviews.contains { $0 is BareumCapsLockIndicator })
    }

    func testConnectDisconnectConnectAgain() throws {
        connectWithCode()
        let first = try XCTUnwrap(viewer.current)
        XCTAssertTrue(host.requests.filter { $0.path == "/api/auth" }.map(\.token) == [FakeHost.code], "코드는 한 번만 넣는다")

        // Shift 와 A 를 누른 채 끊는다.
        capture.process(.flagsChanged(keyCode: 56), flags: .init(rawValue: 0x0002_0102))
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: .init(rawValue: 0x0002_0102))
        viewer.disconnect()

        // 기다리지 않은 바로 이 자리에서: 가로채기가 꺼졌고, 목록이 보이고, 입력 대상이 목록 쪽이다.
        XCTAssertFalse(capture.armed)
        XCTAssertNil(viewer.currentID)
        XCTAssertFalse(viewer.list.isHidden)
        XCTAssertNil(first.webView.window, "떠나는 웹 화면이 창에 남아 있다")
        XCTAssertTrue((viewer.window.firstResponder as? NSView)?.isDescendant(of: viewer.list) == true)
        XCTAssertFalse(capture.process(.keyDown(keyCode: 1, isRepeat: false), flags: []), "목록에서 친 키를 삼켰다")
        XCTAssertEqual(viewer.leaving.count, 1)

        wait("떠남") { self.viewer.leaving.isEmpty }
        wait("세션 삭제") { self.deleted == ["/api/sessions/s2"] }
        let keys = host.requests.filter { $0.path == "/api/key" }.map(\.body)
        XCTAssertEqual(Set(keys), ["s2 +ShiftLeft shift", "s2 +KeyA shift", "s2 -KeyA", "s2 -ShiftLeft"])
        XCTAssertFalse(capture.armed)
        XCTAssertTrue(viewer.window.toolbar?.isVisible == false)

        // 다시 연결: 쿠키가 남아 코드를 묻지 않는다.
        viewer.connect(text: host.origin.absoluteString)
        wait("두 번째 원격 화면") { self.viewer.current?.remoteShowing == true }
        let second = try XCTUnwrap(viewer.current)
        XCTAssertNotEqual(second.id, first.id)
        XCTAssertFalse(second.webView === first.webView)
        XCTAssertEqual(host.requests.filter { $0.path == "/api/auth" }.count, 1)
        XCTAssertTrue(capture.armed)
    }

    func testLateMessagesFromALeftConnectionAreIgnored() throws {
        connectWithCode()
        let old = try XCTUnwrap(viewer.current)
        viewer.disconnect()

        func late() {
            old.receive(PageBridge.stateHandler, ["remote": true, "login": false])
            old.receive(PageBridge.clipboardHandler, ["text": "늦은 글"])
            old.webView(old.webView, didStartProvisionalNavigation: nil)
            old.webView(old.webView, didCommit: nil)
            old.webView(old.webView, didFail: nil, withError: URLError(.timedOut))
            old.webView(old.webView, didFailProvisionalNavigation: nil, withError: URLError(.cannotConnectToHost))
        }
        late()
        XCTAssertFalse(capture.armed)
        XCTAssertFalse(capture.remoteInFront)
        XCTAssertFalse(viewer.screenVisible)
        XCTAssertNil(viewer.list.message)
        XCTAssertNil(clipboard.string(forType: .string))
        XCTAssertNil(old.localClipboardText())

        // 같은 서버에 다시 붙은 뒤에 와도 같다. 새 연결은 아직 로그인 전이라 가로채면 안 된다.
        viewer.connect(text: host.origin.absoluteString)
        late()
        XCTAssertFalse(capture.armed)
        XCTAssertNil(viewer.list.message)
        XCTAssertNotNil(viewer.currentID)
        wait("새 원격 화면") { self.viewer.current?.remoteShowing == true }
        old.receive(PageBridge.stateHandler, ["remote": false, "login": true])
        XCTAssertTrue(capture.armed, "옛 연결이 새 연결의 가로채기를 껐다")
    }

    func testCodeLeavesNoTrace() throws {
        viewer.list.addressField.stringValue = host.origin.absoluteString + "t/" + FakeHost.code
        connectWithCode()
        let session = try XCTUnwrap(viewer.current)
        XCTAssertNil(session.code)
        let history = session.webView.backForwardList
        for item in history.backList + [try XCTUnwrap(history.currentItem)] + history.forwardList {
            XCTAssertEqual(item.url, host.origin)
            XCTAssertEqual(item.initialURL, host.origin)
        }
        XCTAssertFalse(host.requests.contains { $0.path.contains(FakeHost.code) }, "코드가 든 주소를 열었다")
        XCTAssertFalse((viewer.window.title + viewer.window.subtitle).contains(FakeHost.code))
        XCTAssertEqual(viewer.list.addressField.stringValue, "")
        wait("최근 접속") { !self.viewer.store.recent.isEmpty }
        XCTAssertEqual(viewer.store.recent, [host.origin.absoluteString])
        XCTAssertFalse(try String(contentsOf: viewer.store.file, encoding: .utf8).contains(FakeHost.code))
        Log.flush()
        let log = try String(contentsOf: Log.url, encoding: .utf8)
        XCTAssertTrue(log.contains("authentication request completed"), "기록을 엉뚱한 곳에서 읽고 있다")
        XCTAssertFalse(log.contains(FakeHost.code))
    }

    /// 틀린 코드는 한 번만 넣고 사람에게 맡긴다. 안내가 뜨고, 끊으면 남은 보안 입력이 꺼진다.
    func testWrongCodeIsTriedOnceThenDisconnectAtTheForm() throws {
        viewer.connect(text: host.origin.absoluteString + "?token=wrong")
        wait("코드 확인") { self.host.requests.contains { $0.path == "/api/auth" } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertTrue(host.requests.filter { $0.path == "/api/auth" }.map(\.token) == ["wrong"])
        XCTAssertEqual(viewer.current?.loginShowing, true)
        let page = try XCTUnwrap(viewer.current?.webView)
        XCTAssertEqual(js("document.querySelectorAll('#authForm #bareum-login-help').length", in: page) as? Int, 1)
        XCTAssertEqual(js("$('authError').textContent", in: page) as? String, Strings.accessRejected)
        XCTAssertEqual(js("$('authError').hidden", in: page) as? Bool, false)
        focus()
        XCTAssertFalse(capture.armed, "로그인 양식에서는 이 Mac 이 키를 받아야 한다")

        secureInputOn = true
        capture.checkHealth()
        XCTAssertTrue(secureInputOn, "양식에 암호를 치는 동안은 두어야 한다")
        viewer.disconnect()
        XCTAssertFalse(secureInputOn)
        XCTAssertEqual(viewer.window.subtitle, "")
    }

    func testLoginHelpEscapesNameAndSurvivesHostErrorsAndRepeatedState() throws {
        let name = "<b>시험</b> \" \\ \n 이 줄"
        var server = Server(name: name, address: host.origin.absoluteString)
        viewer.connect(server: server)
        wait("로그인 양식") { self.viewer.current?.loginShowing == true }
        let session = try XCTUnwrap(viewer.current)
        let page = session.webView
        let title = Strings.loginHelp(serverName: name)["title"]
        XCTAssertEqual(js("$('bareum-login-help')?.firstElementChild.textContent", in: page) as? String, title)
        XCTAssertEqual(js("$('bareum-login-help')?.querySelector('b') === null", in: page) as? Bool, true)
        XCTAssertEqual(js("$('authToken').getAttribute('aria-describedby')", in: page) as? String, "bareum-login-help")

        _ = js("$('authToken').value = 'limited'; $('authForm').requestSubmit(); true", in: page)
        wait("호스트 제한 문구") { self.js("$('authError').textContent", in: page) as? String == "Too many attempts" }
        session.receive(PageBridge.stateHandler, ["login": true, "generation": 7])
        XCTAssertEqual(js("document.querySelectorAll('#bareum-login-help').length", in: page) as? Int, 1)
        XCTAssertEqual(js("$('authError').hidden", in: page) as? Bool, false)
        XCTAssertEqual(js("$('bareum-login-help')?.firstElementChild.textContent", in: page) as? String, title)

        _ = js("window.fetch = () => Promise.reject(new TypeError()); $('authForm').requestSubmit(); true", in: page)
        wait("호스트 끊김 문구") { self.js("$('authError').textContent", in: page) as? String == "Disconnected" }
        XCTAssertEqual(js("$('bareum-login-help')?.firstElementChild.textContent", in: page) as? String, title)

        server.name = "새 이름"
        try viewer.store.save(server)
        XCTAssertTrue(viewer.window.title.hasPrefix(server.name))
        XCTAssertEqual(js("$('bareum-login-help')?.firstElementChild.textContent", in: page) as? String,
                       Strings.loginHelp(serverName: server.name)["title"])
        XCTAssertEqual(js("document.querySelectorAll('#bareum-login-help').length", in: page) as? Int, 1)

        _ = js("$('authToken').remove(); $('bareum-login-help')?.remove(); $('authForm').hidden = true; true", in: page)
        wait("양식이 닫힌 상태") { self.viewer.current?.loginShowing == false }
        _ = js("$('authForm').hidden = false; true", in: page)
        wait("입력칸이 없어도 로그인 상태를 알림") { self.viewer.current?.loginShowing == true }
        XCTAssertEqual(js("$('bareum-login-help') === null", in: page) as? Bool, true)
        XCTAssertFalse(capture.armed)
    }

    func testLoginEditButtonOpensSavedServersEditorThroughIsolatedBridge() throws {
        let saved = Server(name: "편집 시험", address: host.origin.absoluteString)
        try viewer.store.save(saved)
        viewer.connect(server: saved)
        wait("로그인 안내") { self.viewer.current?.loginShowing == true }
        let page = try XCTUnwrap(viewer.current?.webView)
        XCTAssertEqual(js("$('bareum-login-help')?.querySelector('button')?.textContent", in: page) as? String,
                       Strings.editServer)
        XCTAssertEqual(js("typeof window.webkit?.messageHandlers?.trvEditServer", in: page) as? String, "undefined")
        let sent = expectation(description: "격리된 웹 화면에서 수정 요청")
        page.callAsyncJavaScript("window.webkit.messageHandlers.trvEditServer.postMessage({});",
                                 arguments: [:], in: nil, in: .defaultClient) { result in
            if case let .failure(error) = result { XCTFail(error.localizedDescription) }
            sent.fulfill()
        }
        wait(for: [sent], timeout: 3)
        wait("서버 수정 창") { self.viewer.window.attachedSheet != nil }
        if let sheet = viewer.window.attachedSheet { viewer.window.endSheet(sheet, returnCode: .cancel) }
    }

    func testPastingAddressAfterWrongCodeReplacesWholeFieldWithoutLoggingIt() throws {
        viewer.connect(text: host.origin.absoluteString + "?token=wrong")
        wait("로그인 양식") { self.viewer.current?.loginShowing == true }
        let page = try XCTUnwrap(viewer.current?.webView)
        wait("잘못된 코드") { self.js("!$('authError').hidden", in: page) as? Bool == true }
        // Bareum — 자동 제출이 끝나도 입력칸에 값이 남지 않는다.
        XCTAssertTrue(js("$('authToken').value === '' && !$('authForm').inert", in: page) as? Bool == true)
        _ = js("$('authToken').value = 'wrong'; true", in: page)
        func paste(_ text: String) -> Any? { js("""
        (() => {
          const field = $('authToken'), data = new DataTransfer();
          data.setData('text/plain', '\(text)');
          let edits = 0;
          field.addEventListener('input', () => edits++);
          field.setSelectionRange(2, 2);
          const event = new ClipboardEvent('paste', {clipboardData: data, bubbles: true, cancelable: true});
          field.dispatchEvent(event);
          return event.defaultPrevented + ' ' + edits + ' ' + field.value;
        })()
        """, in: page) }
        XCTAssertEqual(paste("http://other.example:7444/T/" + FakeHost.code) as? String, "true 0 wrong")
        XCTAssertEqual(js("$('bareum-login-help').lastElementChild.textContent", in: page) as? String,
                       Strings.loginHelp(serverName: "Mac")["differentAddress"])
        XCTAssertEqual(paste(host.origin.absoluteString + "T/" + FakeHost.code) as? String, "true 1 " + FakeHost.code)
        XCTAssertEqual(js("$('bareum-login-help').lastElementChild.textContent", in: page) as? String, "")
        wait("붙여넣은 코드로 원격 화면 연결") { self.viewer.current?.remoteShowing == true }
        Log.flush()
        let log = try String(contentsOf: Log.url, encoding: .utf8)
        XCTAssertFalse(log.contains(FakeHost.code))
    }

    /// 암호를 묻는 호스트에는 접속 코드 안내를 붙이지 않고, 주소에 든 코드를 암호로 보내지 않는다.
    func testPasswordFormIsLeftAlone() throws {
        let other = try FakeHost(password: true)
        defer { other.stop() }
        Log.flush()
        let before = try String(contentsOf: Log.url, encoding: .utf8).components(separatedBy: "authentication request completed").count
        viewer.connect(text: other.origin.absoluteString + "t/" + FakeHost.code)
        wait("암호 양식") { self.viewer.current?.loginShowing == true }
        let session = try XCTUnwrap(viewer.current)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertNil(session.code)
        XCTAssertFalse(other.requests.contains { $0.path == "/api/auth" })
        XCTAssertEqual(js("$('authToken').value", in: session.webView) as? String, "")
        XCTAssertEqual(js("$('bareum-login-help') === null", in: session.webView) as? Bool, true)
        XCTAssertEqual(js("$('authToken').hasAttribute('aria-describedby')", in: session.webView) as? Bool, false)
        Log.flush()
        let log = try String(contentsOf: Log.url, encoding: .utf8)
        XCTAssertEqual(log.components(separatedBy: "authentication request completed").count, before, "넣지 않은 코드를 넣었다고 기록했다")
        XCTAssertFalse(log.contains(FakeHost.code))
    }

    func testLocalNetworkRequestRunsOnceAndDoesNotGateConnection() {
        var requests = 0
        viewer = makeViewer(requestLocalNetwork: { requests += 1 })
        // Bareum — 창 표시를 생략하고 권한 요청 횟수만 검사한다.
        XCTAssertEqual(requests, 0)
        viewer.showWindow(orderFront: false)
        viewer.showWindow(orderFront: false)
        XCTAssertEqual(requests, 1)
        viewer.connect(text: host.origin.absoluteString)
        wait("확인 결과 없이도 로그인 양식") { self.viewer.current?.loginShowing == true }
        XCTAssertEqual(requests, 1)
    }

    /// 양식이 뜨기 전에 끊으면 메모리의 코드도 사라지고, 다음 연결에 쓰이지 않는다.
    func testUnusedCodeIsDroppedOnDisconnect() throws {
        let slow = try FakeHost(delay: 0.5)
        defer { slow.stop() }
        viewer.connect(text: slow.origin.absoluteString + "t/" + FakeHost.code)
        let session = try XCTUnwrap(viewer.current)
        XCTAssertEqual(session.code, FakeHost.code)
        wait("요청") { !slow.requests.isEmpty }
        viewer.disconnect()
        XCTAssertNil(session.code)
        wait("떠남") { self.viewer.leaving.isEmpty }
        viewer.connect(text: slow.origin.absoluteString)
        wait("로그인 양식") { self.viewer.current?.loginShowing == true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertFalse(slow.requests.contains { $0.path == "/api/auth" })
    }

    func testSwitchingServersLeavesTheOldOneFirst() throws {
        connectWithCode()
        let other = try FakeHost()
        defer { other.stop() }
        viewer.connect(server: Server(name: "둘째", address: other.origin.absoluteString, kind: .windows))
        XCTAssertFalse(capture.armed)
        XCTAssertEqual(capture.languageKey, .lang1)
        XCTAssertTrue(viewer.window.title.hasPrefix("둘째"))
        // 쿠키는 포트를 가리지 않아 같은 루프백의 둘째 호스트는 코드를 묻지 않는다.
        wait("둘째의 화면") { self.viewer.current?.remoteShowing == true }
        XCTAssertEqual(other.requests.filter { $0.path == "/" }.count, 1)
        XCTAssertEqual(deleted.count, 1)
        XCTAssertTrue(viewer.leaving.isEmpty)
    }

    /// 새로고침도 새 연결이다. 호스트는 앞 세션의 삭제를 새 페이지 요청보다 먼저 받는다.
    func testReloadDeletesBeforeLoading() throws {
        connectWithCode()
        let old = viewer.currentID
        viewer.reload()
        wait("새 화면") { self.viewer.current?.remoteShowing == true }
        XCTAssertNotEqual(viewer.currentID, old)
        let lines = host.requests.map { $0.method + " " + $0.path }
        let delete = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("DELETE") })
        let pages = lines.indices.filter { lines[$0] == "GET /" }
        XCTAssertEqual(pages.count, 2)
        XCTAssertLessThan(delete, pages[1])
    }

    /// 목록을 보는 동안 연결은 살아 있고 키는 이 Mac 의 것이다.
    func testListWhileConnected() throws {
        connectWithCode()
        let session = try XCTUnwrap(viewer.current)
        capture.process(.flagsChanged(keyCode: 55), flags: .init(rawValue: 0x0010_0108))
        viewer.showList()
        XCTAssertFalse(capture.armed)
        XCTAssertFalse(capture.remoteInFront)
        XCTAssertFalse(viewer.list.isHidden)
        XCTAssertTrue(session.webView.isHidden)
        wait("뗌") { self.host.requests.contains { $0.body.hasSuffix("-MetaLeft") } }
        // 페이지가 다시 「보이는 중」이라 해도 목록에서는 가로채지 않는다.
        session.receive(PageBridge.stateHandler, ["remote": true, "login": false, "generation": session.inputGeneration])
        XCTAssertFalse(capture.armed)

        viewer.connect(text: host.origin.absoluteString)
        XCTAssertTrue(viewer.current === session, "같은 서버를 고르면 그 화면으로 돌아간다")
        XCTAssertTrue(capture.armed)
        XCTAssertTrue(deleted.isEmpty)
    }

    func testRefusesThisMac() {
        viewer = makeViewer(isThisMac: { $0 == "127.0.0.1" })
        viewer.connect(text: host.origin.absoluteString)
        wait("거절") { self.viewer.current == nil }
        XCTAssertEqual(viewer.list.message, "\(host.origin.host!): \(Strings.selfConnection)")
        wait("떠남") { self.viewer.leaving.isEmpty }
        XCTAssertTrue(host.requests.isEmpty, "거절하기 전에 이미 붙었다")
    }

    func testFailureReturnsToTheListWithoutTheAddress() {
        let port = host.origin.port!
        host.stop()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        viewer.connect(text: "http://127.0.0.1:\(port)/t/\(FakeHost.code)")
        wait("실패") { self.viewer.current == nil }
        XCTAssertFalse(viewer.list.isHidden)
        XCTAssertNotNil(viewer.list.message)
        XCTAssertFalse(viewer.list.message!.contains(FakeHost.code))
        XCTAssertTrue(viewer.store.recent.isEmpty, "열리지 않은 주소는 최근 접속에 남기지 않는다")
    }

    /// 페이지가 멎어 있어도 끊기는 그 자리에서 되고, 정한 시간 안에 버려진다.
    func testHungPageStillDisconnects() throws {
        connectWithCode()
        viewer.current?.evaluate("for (;;) {}")
        let began = Date()
        viewer.disconnect()
        XCTAssertFalse(capture.armed)
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.5)
        wait("버림", 4) { self.viewer.leaving.isEmpty }
    }

    /// 실제 웹 화면이 받는 KeyboardEvent 로 조합을 본다. 페이지 요소 전체 화면은 꺼져 있다.
    func testPageReceivesACleanCombo() throws {
        connectWithCode()
        let webView = try XCTUnwrap(viewer.current?.webView)
        capture.process(.flagsChanged(keyCode: 56), flags: .init(rawValue: 0x0003_0102))
        capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: .init(rawValue: 0x0003_0102), timestamp: 1)
        capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: .init(rawValue: 0x0003_0102), timestamp: 1.1)
        XCTAssertEqual(js("keys", in: webView) as? [String], [
            "+ShiftLeft shift", "-ShiftLeft", "+ControlLeft ctrl", "+AltLeft ctrl alt", "+Space ctrl alt",
            "-Space ctrl alt", "-AltLeft ctrl", "-ControlLeft", "+ShiftLeft shift",
        ])
        XCTAssertNotEqual(js("!!document.fullscreenEnabled", in: webView) as? Bool, true)
    }

    func testQuitWaitsForTheHostToLetGo() {
        connectWithCode()
        var done = false
        viewer.leaveForQuit { done = true }
        XCTAssertFalse(done)
        wait("끝낼 준비") { done }
        wait("세션 삭제") { self.deleted.count == 1 }
    }

    /// 켤 때 저절로 연결하지 않는다. 최근 접속이 있어도 같다.
    func testCaptureRequiresPictureAndReliableInputAndReleasesBeforeResuming() throws {
        connectWithCode()
        let webView = try XCTUnwrap(viewer.current?.webView)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [])
        XCTAssertEqual(js("keys", in: webView) as? [String], ["+KeyA"])

        // 연결 안내가 아직 나타나지 않은 짧은 단절이다. 같은 채널이 되살아날 수 있다.
        _ = js("transport('disconnected', 'open')", in: webView)
        wait("단절 때 가로채기 해제", 2) { !self.capture.armed }
        XCTAssertFalse(capture.remoteInFront)
        XCTAssertFalse(capture.process(.keyUp(keyCode: 0), flags: [], viaApp: true))
        XCTAssertEqual(js("keys", in: webView) as? [String], ["+KeyA"])
        _ = js("transport('connected', 'open')", in: webView)
        wait("다시 가로채기") { self.capture.armed }
        XCTAssertFalse(capture.process(.keyDown(keyCode: 0, isRepeat: true), flags: []))
        capture.process(.keyDown(keyCode: 1, isRepeat: false), flags: [])
        XCTAssertEqual(js("keys", in: webView) as? [String], ["+KeyA", "-KeyA", "+KeyS"])

        let interruptions = [
            ("transport('connected', 'closed')", "transport('connected', 'open')"),
            ("receiverTrack = null; peer.dispatchEvent(new Event('connectionstatechange'))",
             "receiverTrack = oldTrack; peer.dispatchEvent(new Event('connectionstatechange'))"),
            ("$('screen').readyState = 0; $('screen').dispatchEvent(new Event('emptied'))",
             "$('screen').readyState = 2; $('screen').dispatchEvent(new Event('loadeddata'))"),
            ("$('connection').hidden = false", "$('connection').hidden = true"),
            ("$('connection').classList.add('failed'); $('connection').hidden = false", "$('connection').hidden = true"),
            ("$('authForm').hidden = $('connection').hidden = false", "$('authForm').hidden = $('connection').hidden = true"),
        ]
        for (interrupt, recover) in interruptions {
            _ = js(interrupt, in: webView)
            wait(interrupt, 2) { !self.capture.armed }
            XCTAssertFalse(capture.process(.keyDown(keyCode: 2, isRepeat: false), flags: [], viaApp: true))
            _ = js(recover, in: webView)
            wait(recover) { self.capture.armed }
        }
    }

    func testRevokedAccessibilityPassesLocalKeysAndRestoresShortcuts() throws {
        connectWithCode()
        let webView = try XCTUnwrap(viewer.current?.webView)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [])
        XCTAssertEqual(js("keys", in: webView) as? [String], ["+KeyA"])
        let prior = shortcutRestores

        accessibilityTrusted = false
        XCTAssertFalse(capture.process(.keyDown(keyCode: 1, isRepeat: false), flags: [], viaApp: true))
        XCTAssertFalse(capture.armed)
        XCTAssertFalse(capture.tapInstalled)
        XCTAssertEqual(shortcutRestores, prior + 1)
        XCTAssertEqual(viewer.window.subtitle, Strings.needsAccessibility)
        XCTAssertEqual(js("keys", in: webView) as? [String], ["+KeyA", "-KeyA"])
        XCTAssertFalse(capture.installTapIfPossible(prompt: false))

        accessibilityTrusted = true
        XCTAssertTrue(capture.installTapIfPossible(prompt: false))
        XCTAssertTrue(capture.armed)
        eventTapEnabled = false
        capture.checkHealth()
        XCTAssertFalse(capture.armed)
        XCTAssertFalse(capture.tapInstalled)
        XCTAssertEqual(shortcutRestores, prior + 2)
        XCTAssertEqual(viewer.window.subtitle, Strings.tapUnavailable)
        XCTAssertFalse(capture.process(.keyDown(keyCode: 1, isRepeat: false), flags: [], viaApp: true))

        eventTapEnabled = true
        XCTAssertTrue(capture.installTapIfPossible(prompt: false))
        XCTAssertTrue(capture.armed)
        XCTAssertEqual(viewer.window.subtitle, "")
        XCTAssertTrue(capture.process(.keyDown(keyCode: 1, isRepeat: false), flags: [], viaApp: true))
    }

    func testWebProcessExitOnListDisconnectsWithoutReopeningScreen() throws {
        connectWithCode()
        let session = try XCTUnwrap(viewer.current)
        viewer.showList()
        session.webViewWebContentProcessDidTerminate(session.webView)
        XCTAssertNil(viewer.current)
        XCTAssertFalse(viewer.list.isHidden)
        XCTAssertFalse(viewer.screenVisible)
        XCTAssertFalse(capture.armed)
        XCTAssertEqual(viewer.list.message, "\(host.origin.host!): \(Strings.contentClosed)")
        wait("떠남") { self.viewer.leaving.isEmpty }
        XCTAssertNil(viewer.current)
        XCTAssertEqual(host.requests.filter { $0.path == "/" }.count, 1)
    }

    private func failBeforeLogin() throws {
        let session = try XCTUnwrap(viewer.current)
        session.webView(session.webView, didFailProvisionalNavigation: nil, withError: URLError(.timedOut))
        XCTAssertNil(viewer.current)
        XCTAssertFalse(viewer.list.message?.contains(FakeHost.code) ?? true)
        XCTAssertNil(session.code)
    }

    private func retryFromList() throws {
        func retryButton(in view: NSView) -> NSButton? {
            if let button = view as? NSButton, button.title == Strings.retry { return button }
            return view.subviews.lazy.compactMap(retryButton).first
        }
        let button = try XCTUnwrap(retryButton(in: viewer.list))
        XCTAssertTrue(NSApp.sendAction(button.action!, to: button.target, from: button))
    }

    func testFailureKeepsUnusedCodeForOneExplicitRetry() throws {
        viewer.connect(text: host.origin.absoluteString + "t/" + FakeHost.code)
        try failBeforeLogin()
        try retryFromList()
        wait("재시도에서 로그인") { self.viewer.current?.remoteShowing == true }
        XCTAssertTrue(host.requests.filter { $0.path == "/api/auth" }.map(\.token) == [FakeHost.code])
        XCTAssertNil(viewer.current?.code)
    }

    func testSecondFailureDiscardsRetryCode() throws {
        viewer.connect(text: host.origin.absoluteString + "t/" + FakeHost.code)
        try failBeforeLogin()
        try retryFromList()
        try failBeforeLogin()
        try retryFromList()
        wait("코드가 없는 로그인 화면") { self.viewer.current?.loginShowing == true }
        XCTAssertTrue(host.requests.filter { $0.path == "/api/auth" }.isEmpty)
    }

    func testSIGTERMUsesQuitPathAndSendsSessionDeletion() {
        connectWithCode()
        let delegate = AppDelegate(viewer: viewer)
        var reply: NSApplication.TerminateReply?
        var done = false
        let prior = signal(SIGTERM, SIG_IGN)
        defer { signal(SIGTERM, prior) }
        delegate.installTerminationSignalHandlers(signals: [SIGTERM]) { [weak delegate] in
            reply = delegate?.prepareToTerminate { done = true }
        }
        // 시험 프로세스에만 보낸다. 종료 응답은 시험이 받아 이 프로세스를 계속 둔다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { kill(getpid(), SIGTERM) }
        wait("종료 준비") { reply != nil }
        XCTAssertEqual(reply, .terminateLater)
        XCTAssertFalse(capture.armed)
        wait("종료 응답", 2) { done }
        wait("루프백 호스트의 삭제 요청") { self.deleted == ["/api/sessions/s2"] }
    }

    func testDoesNotConnectOnLaunch() throws {
        try viewer.store.addRecent(host.origin.absoluteString)
        viewer = makeViewer()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertNil(viewer.current)
        XCTAssertTrue(host.requests.isEmpty)
    }

    /// 권한이 없으면 연결하지 않는다.
    func testAsksBeforeConnecting() {
        var asked: [String] = []
        viewer.mayConnect = { asked.append($0.name); return false }
        viewer.connect(text: host.origin.absoluteString)
        XCTAssertEqual(asked, ["127.0.0.1"])
        XCTAssertNil(viewer.current)
    }
}

extension ConnectionTests {
    private func register() throws -> Server {
        let server = Server(name: "Mac", address: host.origin.absoluteString)
        try viewer.store.save(server)
        return server
    }

    func testRefusalPersistsAndNewLinkWins() throws {
        let server = try register()
        try viewer.codes.put(AccessCode("wrong"), for: server)
        viewer.connect(server: server)
        wait("거절된 키 수정") { self.viewer.window.attachedSheet != nil }
        XCTAssertTrue(try viewer.codes.get(server)?.rejected == true)
        if let sheet = viewer.window.attachedSheet { viewer.window.endSheet(sheet, returnCode: .cancel) }
        viewer.disconnect()
        viewer.connect(server: server)
        wait("다시 로그인") { self.viewer.current?.loginShowing == true }
        XCTAssertNil(viewer.current?.code)
        viewer.connect(text: host.origin.absoluteString + "t/" + FakeHost.code)
        wait("링크로 접속") { self.viewer.current?.remoteShowing == true }
        XCTAssertEqual(host.requests.filter { $0.path == "/api/auth" }.count, 2)
        XCTAssertNil(viewer.window.attachedSheet)
        XCTAssertTrue(try viewer.codes.get(server)?.rejected == true)
    }

    func testRateLimitDoesNotReject() throws {
        let server = try register()
        try viewer.codes.put(AccessCode("limited"), for: server)
        viewer.connect(server: server)
        let page = try XCTUnwrap(viewer.current?.webView)
        wait("요청 제한") { self.js("$('authError').textContent", in: page) as? String == Strings.accessRetry }
        XCTAssertTrue(try viewer.codes.get(server)?.rejected == false)
        XCTAssertNil(viewer.window.attachedSheet)
    }

    func testManualSuccessAndDeclineEvenIfNextScreenFailed() throws {
        let server = try register()
        viewer.connect(server: server)
        wait("직접 입력") { self.viewer.current?.loginShowing == true }
        let page = try XCTUnwrap(viewer.current?.webView)
        _ = js("load = () => {}; $('authToken').value = '\(FakeHost.code)'; $('authForm').requestSubmit()", in: page)
        wait("저장 확인") { self.viewer.window.attachedSheet != nil }
        XCTAssertFalse(viewer.current?.remoteShowing == true)
        if let sheet = viewer.window.attachedSheet { viewer.window.endSheet(sheet, returnCode: .alertSecondButtonReturn) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertNil(try viewer.codes.get(server))
        XCTAssertFalse(try String(contentsOf: viewer.store.file).contains(FakeHost.code))
    }

    func testManualSuccessStoresOnlyOnAcceptance() throws {
        let server = try register()
        viewer.connect(server: server)
        wait("직접 입력") { self.viewer.current?.loginShowing == true }
        let page = try XCTUnwrap(viewer.current?.webView)
        _ = js("$('authToken').value = '\(FakeHost.code)'; $('authForm').requestSubmit()", in: page)
        wait("저장 확인") { self.viewer.window.attachedSheet != nil }
        if let sheet = viewer.window.attachedSheet { viewer.window.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        wait("저장 완료") { (try? self.viewer.codes.get(server))?.code == FakeHost.code }
        Log.flush()
        XCTAssertFalse(try String(contentsOf: Log.url).contains(FakeHost.code))
    }

    func testUnlistedManualSuccessDoesNotAsk() throws {
        viewer.connect(text: host.origin.absoluteString)
        wait("직접 입력") { self.viewer.current?.loginShowing == true }
        let page = try XCTUnwrap(viewer.current?.webView)
        _ = js("$('authToken').value = '\(FakeHost.code)'; $('authForm').requestSubmit()", in: page)
        wait("로그인") { self.viewer.current?.remoteShowing == true }
        XCTAssertNil(viewer.window.attachedSheet)
    }
}

extension ConnectionTests {
    func testCookieCleanupWaitsForLogoutOnOtherPort() throws {
        let saved = try register()
        let other = try FakeHost(readDelay: 0.1)
        defer { other.stop() }
        try viewer.codes.put(AccessCode(FakeHost.code), for: saved)
        viewer.connect(text: other.origin.absoluteString + "t/" + FakeHost.code)
        wait("다른 포트 로그인") { self.viewer.current?.remoteShowing == true }
        let jar = try XCTUnwrap(viewer.current?.webView.configuration.websiteDataStore.httpCookieStore)
        let cookie = try XCTUnwrap(HTTPCookie(properties: [.name:"tr_direct", .value:"sample", .domain:"127.0.0.1", .path:"/"]))
        var added = false
        jar.setCookie(cookie) { added = true }
        wait("쿠키 추가") { added }
        try viewer.applyEdit(old: saved, next: saved, change: .clear)
        XCTAssertNil(viewer.current)
        wait("쿠키 삭제") { !self.viewer.cleaningAccess }
        XCTAssertNil(viewer.list.message)
        let deletes = other.requests.filter { $0.method == "DELETE" }
        XCTAssertEqual(deletes.map(\.path), ["/api/sessions/s2"])
        XCTAssertEqual(deletes.first?.origin, String(other.origin.absoluteString.dropLast()))
        XCTAssertFalse(deletes.first?.cookie.contains("fake=") == true)
        XCTAssertTrue(deletes.first?.cookie.contains("tr_direct=") == true)
        var names: [String]?
        jar.getAllCookies { names = $0.map(\.name) }
        wait("쿠키 확인") { names != nil }
        XCTAssertEqual(names, ["fake"])
        XCTAssertNil(try viewer.codes.get(saved))
        XCTAssertNotNil(viewer.store.server(id: saved.id))
    }

    func testAddressChangeDoesNotTransferAndDeleteRemovesKey() throws {
        let saved = try register()
        try viewer.codes.put(AccessCode(FakeHost.code), for: saved)
        var moved = saved
        moved.address = "https://other.example/"
        try viewer.applyEdit(old: saved, next: moved, change: .keep)
        wait("주소 변경") { !self.viewer.cleaningAccess }
        XCTAssertNil(try viewer.codes.get(saved))
        XCTAssertNil(try viewer.codes.get(moved))
        try viewer.applyEdit(old: moved, next: moved, change: .replace(FakeHost.code))
        XCTAssertTrue(try viewer.codes.get(moved)?.code == FakeHost.code)
        try viewer.applyEdit(old: moved, next: nil, change: .clear)
        wait("서버 삭제") { !self.viewer.cleaningAccess }
        XCTAssertNil(try viewer.codes.get(moved))
        XCTAssertNil(viewer.store.server(id: moved.id))
    }

    func testDuplicateRollsBackKeyChange() throws {
        let saved = try register()
        try viewer.codes.put(AccessCode(FakeHost.code), for: saved)
        var moved = saved
        moved.address = "https://other.example/"
        try viewer.store.save(Server(name: "Other", address: moved.address))
        XCTAssertThrowsError(try viewer.applyEdit(old: saved, next: moved, change: .replace("sample")))
        XCTAssertNil(try viewer.codes.get(moved))
        XCTAssertTrue(try viewer.codes.get(saved)?.code == FakeHost.code)
        XCTAssertEqual(viewer.store.server(id: saved.id), saved)
    }
}

extension ConnectionTests {
    func testEditedLinkRetriesOnRegisteredAddressAndLeavesNoCodeOnDisk() throws {
        let saved = try register()
        try viewer.codes.put(AccessCode("wrong"), for: saved)
        viewer.connect(server: saved)
        wait("키 수정") { self.viewer.window.attachedSheet != nil }
        let sheet = try XCTUnwrap(viewer.window.attachedSheet)
        func allViews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allViews) }
        let views = allViews(try XCTUnwrap(sheet.contentView))
        let field = try XCTUnwrap(views.compactMap { $0 as? NSSecureTextField }.first)
        XCTAssertTrue(views.compactMap { $0 as? NSTextField }.contains { $0.stringValue == Strings.accessRejected })
        XCTAssertTrue(sheet.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("https://other.example/t/" + FakeHost.code, replacementRange: editor.selectedRange())
        XCTAssertTrue(field.stringValue == FakeHost.code)
        let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.title == Strings.save })
        button.performClick(nil)
        wait("저장한 주소에 다시 로그인") { self.viewer.current?.remoteShowing == true }
        XCTAssertEqual(viewer.current?.origin, host.origin)
        XCTAssertTrue(try viewer.codes.get(saved)?.rejected == false)
        XCTAssertEqual(host.requests.filter { $0.path == "/api/auth" }.count, 2)
        XCTAssertFalse(try String(contentsOf: viewer.store.file).contains(FakeHost.code))
    }
}

extension ConnectionTests {
    private func cookieNames(_ host: String = "127.0.0.1") -> Set<String> {
        var result: Set<String>?
        viewer.dataStore.httpCookieStore.getAllCookies { cookies in
            result = Set(cookies.filter { $0.domain == host }.map(\.name))
        }
        wait("쿠키 확인") { result != nil }
        return result ?? []
    }

    private func addCookie(_ name: String, host: String = "127.0.0.1") throws {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .domain: host, .path: "/", .value: "sample"]
        if name.hasPrefix("__Host-") { properties[.secure] = "TRUE" }
        let cookie = try XCTUnwrap(HTTPCookie(properties: properties))
        var done = false
        viewer.dataStore.httpCookieStore.setCookie(cookie) { done = true }
        wait("쿠키 저장") { done }
    }

    private func beginLogout(_ reply: FakeHost.DeleteReply) throws {
        host.stop()
        // 페이지가 삭제를 전혀 요청하지 않아도 앱만으로 정리가 끝나야 한다.
        host = try FakeHost(deleteReply: reply, deletesOnExit: false)
        let server = try register()
        connectWithCode()
        try addCookie("bareum-remote-lan")
        XCTAssertTrue(cookieNames().contains("bareum-remote-lan"))
        try viewer.applyEdit(old: server, next: nil, change: .clear)
        wait("앱의 세션 삭제") { !self.deleted.isEmpty }
        let request = try XCTUnwrap(host.requests.first { $0.method == "DELETE" })
        XCTAssertTrue(request.cookie.contains("bareum-remote-lan="))
        XCTAssertFalse(request.cookie.contains("__Host-bareum-remote="))
    }

    private func checkLogout(warning: Bool) {
        wait("로그아웃 완료") { !self.viewer.cleaningAccess }
        XCTAssertEqual(cookieNames(), ["fake"])
        XCTAssertEqual(viewer.list.message, warning ? Strings.logoutUnconfirmed : nil)
        XCTAssertEqual(deleted, ["/api/sessions/s2"])
    }

    func testImmediateLogout() throws {
        try beginLogout(.ok)
        checkLogout(warning: false)
    }

    func testDelayedLogoutKeepsCookiesUntilResponseAndBlocksQuit() throws {
        try addCookie("__Host-bareum-remote")
        try addCookie("tr_direct", host: "127.0.0.10")
        XCTAssertTrue(cookieNames().contains("__Host-bareum-remote"))
        try beginLogout(.hold)
        var quit = false
        viewer.leaveForQuit { quit = true }
        XCTAssertTrue(viewer.cleaningAccess)
        XCTAssertEqual(cookieNames(), ["fake", "bareum-remote-lan", "__Host-bareum-remote"])
        XCTAssertFalse(quit)
        host.replyToDelete()
        checkLogout(warning: false)
        XCTAssertTrue(quit)
        XCTAssertEqual(cookieNames("127.0.0.10"), ["tr_direct"])
    }

    func testLogoutDenied() throws {
        try beginLogout(.denied)
        checkLogout(warning: false)
        XCTAssertEqual(viewer.logoutResult(on: "127.0.0.1"), .absent)
    }

    func testLogoutMissing() throws {
        try beginLogout(.missing)
        checkLogout(warning: false)
        XCTAssertEqual(viewer.logoutResult(on: "127.0.0.1"), .absent)
    }

    func testLogoutDisconnect() throws {
        try beginLogout(.disconnect)
        checkLogout(warning: true)
    }

    func testLogoutDoesNotFollowRedirect() throws {
        let destination = try FakeHost()
        defer { destination.stop() }
        try beginLogout(.redirect(destination.origin))
        checkLogout(warning: true)
        XCTAssertTrue(destination.requests.isEmpty)
    }

    func testLogoutTimeout() throws {
        try beginLogout(.hold)
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertTrue(cookieNames().contains("bareum-remote-lan"))
        checkLogout(warning: true)
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        XCTAssertGreaterThan(elapsed, 1)
        XCTAssertLessThan(elapsed, 4)
    }

    func testUnreadableKeychainAllowsServerDeletion() throws {
        final class Locked: AccessCodeStore {
            var triedDeletion = false
            func get(_ server: Server) throws -> AccessCode? { throw KeychainFailure(status: -1) }
            func put(_ value: AccessCode?, for server: Server) throws {
                triedDeletion = value == nil
                throw KeychainFailure(status: -1)
            }
        }
        let locked = Locked()
        viewer = makeViewer(codes: locked)
        let saved = try register()
        try addCookie("tr_direct")
        XCTAssertThrowsError(try viewer.applyEdit(old: saved, next: saved, change: .clear))
        try viewer.applyEdit(old: saved, next: nil, change: .clear)
        wait("목록과 쿠키 삭제") { !self.viewer.cleaningAccess }
        XCTAssertTrue(locked.triedDeletion)
        XCTAssertNil(ServerStore(file: viewer.store.file).server(id: saved.id))
        XCTAssertTrue(cookieNames().isEmpty)
        XCTAssertEqual(viewer.list.message, Strings.keyMayRemain)
    }

    func testWebKitAuthRedirectDoesNotForwardCode() throws {
        let destination = try FakeHost()
        defer { destination.stop() }
        host.stop()
        host = try FakeHost(authRedirect: destination.origin)
        let server = try register()
        try viewer.codes.put(AccessCode(FakeHost.code), for: server)
        viewer.connect(server: server)
        let page = try XCTUnwrap(viewer.current?.webView)
        wait("리디렉트 차단") { self.js("document.getElementById('authError')?.textContent", in: page) as? String == Strings.accessPending }
        XCTAssertEqual(host.requests.filter { $0.path == "/api/auth" && $0.token == FakeHost.code }.count, 1)
        XCTAssertTrue(destination.requests.isEmpty)
    }

    func testWebKitIframeCannotRequestOrReceiveCode() throws {
        let child = try FakeHost()
        defer { child.stop() }
        host.stop()
        host = try FakeHost(frame: child.origin.appendingPathComponent("frame"))
        let server = try register()
        try viewer.codes.put(AccessCode(FakeHost.code), for: server)
        viewer.connect(server: server)
        let page = try XCTUnwrap(viewer.current?.webView)
        wait("하위 틀의 로그인 요청") { self.js("window.report", in: page) as? String == "ready" }
        _ = js("frames[0].postMessage('check','*')", in: page)
        wait("하위 틀의 입력칸 확인") { self.js("window.report", in: page) as? String == "empty" }
        XCTAssertFalse(viewer.current?.loginShowing == true)
        XCTAssertEqual(child.requests.map(\.path), ["/frame"])
        XCTAssertFalse(host.requests.contains { $0.path == "/api/auth" })
    }
}

extension ConnectionTests {
    private enum Exit: CaseIterable { case clear, move, switchServer, reload, disconnect, quit }
    private enum Next: CaseIterable { case clear, remove, reconnect, quit }
    private enum Response: CaseIterable {
        case success, delayed, timeout, error, denied, offline

        var reply: FakeHost.DeleteReply {
            switch self {
            case .success, .offline: return .ok
            case .delayed, .timeout: return .hold
            case .error: return .failure
            case .denied: return .denied
            }
        }

        var expected: LogoutResult {
            switch self {
            case .success, .delayed: return .closed
            case .denied: return .absent
            case .timeout, .error, .offline: return .unknown
            }
        }
    }

    func testLogoutMatrix() throws {
        for exit in Exit.allCases {
            for response in Response.allCases {
                for next in Next.allCases {
                    try autoreleasepool { try checkExit(exit, response, next) }
                }
            }
        }
    }

    private func checkExit(_ exit: Exit, _ response: Response, _ next: Next) throws {
        let row = "\(exit) / \(response) / \(next)"
        host.stop()
        host = try FakeHost(deleteReply: response.reply, deletesOnExit: false)
        let other = try FakeHost()
        defer { other.stop() }
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        viewer = makeViewer()
        let saved = try register()
        let sibling = Server(name: "다른 포트", address: other.origin.absoluteString)
        try viewer.store.save(sibling)
        connectWithCode()
        try addCookie("tr_direct")
        // 전환과 새로 고침은 로그인 화면까지만 연다. 새 세션이 앞 결과를 덮지 않게 한다.
        if exit == .switchServer || exit == .reload {
            let jar = viewer.dataStore.httpCookieStore
            var removed = false
            jar.getAllCookies { cookies in
                guard let fake = cookies.first(where: { $0.name == "fake" }) else { return }
                jar.delete(fake) { removed = true }
            }
            wait(row) { removed }
        }
        if response == .offline { host.stop() }
        var quit = false
        let clearing = exit == .clear || exit == .move
        if clearing { try viewer.codes.put(AccessCode(FakeHost.code), for: saved) }
        switch exit {
        case .clear: try viewer.applyEdit(old: saved, next: saved, change: .clear)
        case .move:
            var moved = saved
            moved.address = "https://other.example/"
            try viewer.applyEdit(old: saved, next: moved, change: .keep)
        case .switchServer: viewer.connect(server: sibling)
        case .reload: viewer.reload()
        case .disconnect: viewer.disconnect()
        case .quit: viewer.leaveForQuit { quit = true }
        }
        if response == .delayed || response == .timeout {
            wait(row) { !self.deleted.isEmpty }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            XCTAssertFalse(viewer.leaving.isEmpty, row)
            XCTAssertFalse(quit, row)
            XCTAssertTrue(cookieNames().contains("tr_direct"), row)
            XCTAssertEqual(host.requests.filter { $0.path == "/" }.count, 1, row)
            XCTAssertTrue(other.requests.isEmpty, row)
            if response == .delayed { host.replyToDelete() }
        }
        wait(row) { self.viewer.leaving.isEmpty && !self.viewer.cleaningAccess }
        if exit == .reload && response == .offline {
            wait(row) { self.viewer.current == nil && self.viewer.leaving.isEmpty }
        } else if exit == .switchServer || exit == .reload {
            wait(row) { self.viewer.current?.loginShowing == true }
        }
        XCTAssertEqual(quit, exit == .quit, row)
        XCTAssertEqual(viewer.logoutResult(on: "127.0.0.1"), response.expected, row)
        XCTAssertEqual(viewer.logoutResult(on: "127.0.0.10"), .absent, row)
        XCTAssertEqual(cookieNames().contains("tr_direct"), !clearing, row)
        let warning = response.expected == .unknown ? Strings.logoutUnconfirmed : nil
        if clearing {
            XCTAssertNil(try viewer.codes.get(saved), row)
            XCTAssertEqual(viewer.list.message, warning, row)
        }
        viewer.list.showMessage(nil)
        switch next {
        case .clear, .remove:
            try viewer.codes.put(AccessCode(FakeHost.code), for: sibling)
            try addCookie("tr_direct")
            try viewer.applyEdit(old: sibling, next: next == .clear ? sibling : nil, change: .clear)
            wait(row) { !self.viewer.cleaningAccess }
            XCTAssertEqual(viewer.list.message, warning, row)
            XCTAssertFalse(cookieNames().contains("tr_direct"), row)
            XCTAssertNil(try viewer.codes.get(sibling), row)
            XCTAssertEqual(viewer.store.server(id: sibling.id) == nil, next == .remove, row)
        case .reconnect:
            viewer.connect(text: sibling.address + "t/" + FakeHost.code)
            if quit {
                // 종료 중에는 새 연결을 열지 않는다.
                XCTAssertNil(viewer.current, row)
            } else {
                wait(row) { self.viewer.current?.remoteShowing == true }
                try viewer.applyEdit(old: sibling, next: sibling, change: .clear)
                wait(row) { !self.viewer.cleaningAccess }
                XCTAssertEqual(viewer.logoutResult(on: "127.0.0.1"), .closed, row)
                XCTAssertNil(viewer.list.message, row)
            }
        case .quit:
            var done = false
            viewer.leaveForQuit { done = true }
            wait(row) { done }
            XCTAssertEqual(viewer.logoutResult(on: "127.0.0.1"), response.expected, row)
        }
    }

    func testCookieStoreTimeoutAndLateReply() throws {
        let saved = try register()
        try addCookie("tr_direct")
        let jar = viewer.dataStore.httpCookieStore
        for reading in [true, false] {
            var late: (() -> Void)?
            viewer.cookieCleanup = CookieCleanup(limit: 0.1)
            if reading {
                viewer.cookieCleanup.read = { _, reply in late = { jar.getAllCookies(reply) } }
            } else {
                viewer.cookieCleanup.delete = { _, _, reply in late = reply }
            }
            viewer.list.showMessage(nil)
            try viewer.applyEdit(old: saved, next: saved, change: .clear)
            var replies = 0
            viewer.leaveForQuit { replies += 1 }
            wait("쿠키 한도", 1) { replies == 1 }
            XCTAssertFalse(viewer.cleaningAccess)
            XCTAssertEqual(viewer.list.message, Strings.cookiesUnconfirmed)
            XCTAssertEqual(viewer.logoutResult(on: "127.0.0.1"), .unknown)
            try XCTUnwrap(late)()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            XCTAssertEqual(replies, 1)
            XCTAssertTrue(cookieNames().contains("tr_direct"))
        }
    }
}

extension ConnectionTests {
    func testExternalScreenRequiresNativeClickBeforeKeysPasteAndCaps() throws {
        let session = try externalSession()
        let saved = try XCTUnwrap(viewer.store.server(address: session.origin.absoluteString))
        let page = session.webView
        var pasteCount = 0
        capture.onNativePaste = { pasteCount += 1 }
        func typeKeys() {
            capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [])
            capture.process(.keyUp(keyCode: 0), flags: [])
            capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [.capsLock], timestamp: 1)
            capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: [], timestamp: 1.1)
            capture.process(.flagsChanged(keyCode: 55), flags: [.command])
            capture.process(.keyDown(keyCode: 9, isRepeat: false), flags: [.command])
            capture.process(.keyUp(keyCode: 9), flags: [.command])
            capture.process(.flagsChanged(keyCode: 55), flags: [])
        }
        XCTAssertFalse(capture.armed)
        XCTAssertFalse(capture.remoteInFront)
        XCTAssertNil(session.localClipboardText())
        typeKeys()
        viewer.forward("keys.push('unexpected')", release: false)
        viewer.forward("keys.push('unexpected')", release: true)
        viewer.pasteFromLocalClipboard()
        let events = """
        window.addEventListener('paste', () => keys.push('paste'));
        $('stage').click();
        $('stage').dispatchEvent(new KeyboardEvent('keydown', {bubbles:true, code:'KeyA'}));
        $('stage').dispatchEvent(new Event('paste', {bubbles:true}));
        keys.length
        """
        XCTAssertEqual(js(events, in: page) as? Int, 0)
        XCTAssertEqual(pasteCount, 0)
        XCTAssertFalse(capture.capsLockOn)
        XCTAssertFalse(host.requests.contains { $0.path == "/api/key" })
        viewer.showList()
        viewer.connect(server: saved)
        XCTAssertFalse(capture.armed)
        let shield = try XCTUnwrap(viewer.window.contentView?.subviews.compactMap { $0 as? BareumClickShield }.first)
        try clickScreen()
        wait("조작 시작") { self.capture.armed }
        XCTAssertNil(shield.superview)
        typeKeys()
        XCTAssertEqual(pasteCount, 1)
        XCTAssertTrue((js("keys.length", in: page) as? Int ?? 0) > 0)
        viewer.reload()
        wait("새 연결의 원격 화면") { self.viewer.current !== session && self.viewer.current?.remoteShowing == true }
        XCTAssertFalse(capture.armed)
        viewer.disconnect()
        viewer.connect(server: saved)
        wait("목록에서 연결") { self.viewer.current?.remoteShowing == true }
        XCTAssertTrue(capture.armed)
    }
}

extension ConnectionTests {
    private func openRequest() throws -> BareumOpenRequest {
        let scheme = "bareum-remote-viewer"
        let url = try XCTUnwrap(URL(string: "\(scheme)://connect?address=desk.example.ts.net:7453"))
        return try XCTUnwrap(BareumOpenRequest(url: url, scheme: scheme))
    }

    private func openFromBackground(_ request: BareumOpenRequest) {
        capture.setAppActive(false)
        var activated = false
        viewer.open(request) {
            activated = true
            capture.setAppActive(true)
            focus()
            XCTAssertFalse(capture.armed)
            XCTAssertFalse(capture.remoteInFront)
            XCTAssertNil(viewer.current?.localClipboardText())
            XCTAssertFalse(capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: []))
            capture.process(.keyUp(keyCode: 0), flags: [])
            XCTAssertFalse(capture.process(.media(nxKey: 4, down: true, isRepeat: false), flags: [.capsLock]))
            capture.process(.media(nxKey: 4, down: false, isRepeat: false), flags: [])
            viewer.forward("keys.push('unexpected')", release: false)
            viewer.pasteFromLocalClipboard()
        }
        XCTAssertTrue(activated)
    }

    func testSameServerFromBackgroundRestoresWithoutSwitching() throws {
        let request = try openRequest()
        // 실제 주소로 나가지 않도록 첫 연결의 검사를 붙잡고, 화면 준비 보고만 대신 보낸다.
        let first = DispatchSemaphore(value: 1)
        let checking = expectation(description: "직접 연결 검사")
        let resume = DispatchSemaphore(value: 0)
        viewer = makeViewer(isThisMac: { _ in
            if first.wait(timeout: .now()) == .success {
                defer { first.signal() }
                checking.fulfill()
                resume.wait()
                return true
            }
            return false
        })
        defer {
            viewer.disconnect()
            resume.signal()
        }
        viewer.connect(text: request.origin.absoluteString)
        wait(for: [checking], timeout: 3)
        let original = try XCTUnwrap(viewer.current)
        original.webView(original.webView, didCommit: nil)
        original.receive(PageBridge.stateHandler, ["remote": true, "connected": true])
        focus()
        XCTAssertTrue(capture.armed)
        var forwards = 0
        capture.onForward = { _, _ in forwards += 1 }
        openFromBackground(request)
        XCTAssertEqual(forwards, 0)
        wait("같은 연결 입력 복구") { self.capture.armed }
        XCTAssertNil(viewer.window.attachedSheet)
        XCTAssertTrue(viewer.current === original)
        capture.process(.keyDown(keyCode: 0, isRepeat: false), flags: [])
        capture.process(.keyUp(keyCode: 0), flags: [])
        XCTAssertEqual(forwards, 2)
    }

    func testExternalSavedUsesOnlySavedIdentityAndUnsavedCanCancel() throws {
        var attempts: [ConnectionTarget] = []
        viewer.mayConnect = { attempts.append($0); return false }
        let request = try openRequest()
        try viewer.store.addRecent(request.origin.absoluteString)
        viewer.open(request)
        wait("저장 안 된 주소 확인") { self.viewer.window.attachedSheet != nil }
        XCTAssertTrue(attempts.isEmpty)
        viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: .alertFirstButtonReturn)
        wait("확인 취소") { self.viewer.window.attachedSheet == nil }
        let saved = Server(name: "책상", address: request.origin.absoluteString, kind: .windows)
        try viewer.store.save(saved)
        viewer.open(request)
        wait("저장된 주소 연결") { !attempts.isEmpty }
        XCTAssertEqual(attempts.count, 1)
        XCTAssertEqual(attempts.first?.serverID, saved.id)
        XCTAssertEqual(attempts.first?.languageKey, saved.languageKey)
        XCTAssertEqual(attempts.first?.origin, request.origin)
        XCTAssertTrue(attempts.first?.code == nil)
        XCTAssertEqual(attempts.first?.requiresScreenClick, true)
        XCTAssertNil(viewer.window.attachedSheet)
    }

    func testExternalSwitchWaitsForConsentAndKeepsOldSessionOnCancel() throws {
        connectWithCode()
        let original = try XCTUnwrap(viewer.current)
        let request = try openRequest()
        try viewer.store.save(Server(name: "책상", address: request.origin.absoluteString))
        var attempts = 0
        viewer.mayConnect = { _ in attempts += 1; return false }
        for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn] {
            openFromBackground(request)
            wait("연결 전환 확인") { self.viewer.window.attachedSheet != nil }
            XCTAssertTrue(viewer.current === original)
            XCTAssertEqual(js("keys.length", in: original.webView) as? Int, 0)
            XCTAssertEqual(try pageInputs(original), 0)
            XCTAssertEqual(attempts, 0)
            viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: response)
            wait("전환 응답 처리") { self.viewer.window.attachedSheet == nil && self.capture.armed }
            XCTAssertTrue(viewer.current === original)
            XCTAssertEqual(attempts, response == .alertSecondButtonReturn ? 1 : 0)
        }
    }

    func testExternalSelfRejectedBeforeSwitchEvenWithConfirmation() throws {
        viewer = makeViewer(isThisMac: { $0 == "desk.example.ts.net" })
        connectWithCode()
        let original = try XCTUnwrap(viewer.current)
        var attempts = 0
        viewer.mayConnect = { _ in attempts += 1; return false }
        openFromBackground(try openRequest())
        wait("자기 자신 거절 안내") { self.viewer.window.attachedSheet != nil }
        XCTAssertEqual(js("keys.length", in: original.webView) as? Int, 0)
        XCTAssertEqual(try pageInputs(original), 0)
        viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: .alertSecondButtonReturn)
        wait("안내 닫기") { self.capture.armed }
        XCTAssertTrue(viewer.current === original)
        XCTAssertEqual(attempts, 0)
        XCTAssertTrue(deleted.isEmpty)
    }
}

extension ConnectionTests {
    private func externalSession() throws -> RemoteSession {
        connectWithCode()
        viewer.disconnect()
        wait("앞 연결 종료") { self.viewer.leaving.isEmpty }
        var target = try ConnectionTarget(server: register())
        target.requiresScreenClick = true
        viewer.connect(target)
        wait("원격 화면") { self.viewer.current?.remoteShowing == true && self.capture.capsLockAvailable }
        focus()
        return try XCTUnwrap(viewer.current)
    }

    // 호스트는 화면뿐 아니라 창 전체에서도 이동과 붙여넣기를 받는다.
    private func pageInputs(_ session: RemoteSession) throws -> Int {
        let script = """
        (() => {
          const names = ['mousemove','mousedown','mouseup','wheel','contextmenu','auxclick',
                         'pointerdown','pointermove','pointerup','touchstart','touchmove','touchend',
                         'gesturestart','gesturechange','gestureend','paste','keydown','keyup','click'];
          let count = 0;
          const record = () => ++count;
          const button = document.createElement('button');
          button.id = 'pasteButton';
          document.body.append(button);
          for (const name of names) {
            window.addEventListener(name, record);
            const target = name === 'click' ? button : $('stage');
            const Type = name === 'wheel' ? WheelEvent : name.startsWith('mouse') ? MouseEvent :
                         name.startsWith('key') ? KeyboardEvent : name.startsWith('pointer') ? PointerEvent : Event;
            target.dispatchEvent(new Type(name, {bubbles:true, cancelable:true, deltaY:12, clientX:10, code:'KeyA'}));
            window.removeEventListener(name, record);
          }
          button.remove();
          return count;
        })()
        """
        return try XCTUnwrap(js(script, in: session.webView) as? Int)
    }

    func testExternalPointerStaysBlockedAcrossPauseAndReconnect() throws {
        let session = try externalSession()
        let page = session.webView
        XCTAssertEqual(try pageInputs(session), 0)
        for (stop, start) in [
            ("$('screen').readyState=0; $('screen').dispatchEvent(new Event('pause'))",
             "$('screen').readyState=2; $('screen').dispatchEvent(new Event('playing'))"),
            ("transport('disconnected','open')", "transport('connected','open')")
        ] {
            _ = js(stop, in: page)
            wait("영상 정지") { !session.remoteShowing }
            XCTAssertNil(session.clickShield?.superview)
            try clickScreen()
            XCTAssertFalse(session.canSendInput)
            XCTAssertEqual(try pageInputs(session), 0)
            _ = js(start, in: page)
            wait("영상 복구") { session.remoteShowing }
            XCTAssertEqual(try pageInputs(session), 0)
            XCTAssertFalse(capture.armed)
        }
    }

    func testExternalFormAndReconnectRemainLocalWhileWaitingForClick() throws {
        var target = try ConnectionTarget(server: register())
        target.requiresScreenClick = true
        viewer.connect(target)
        wait("로그인 양식") { self.viewer.current?.loginShowing == true }
        let session = try XCTUnwrap(viewer.current)
        let page = session.webView
        XCTAssertEqual(js("""
        (() => {
          const button = document.createElement('button');
          $('connection').append(button);
          let count = 0;
          button.onclick = () => ++count;
          button.click();
          $('authToken').addEventListener('keydown', () => ++count);
          $('authToken').dispatchEvent(new KeyboardEvent('keydown', {bubbles:true, code:'KeyA'}));
          return count;
        })()
        """, in: page) as? Int, 2)
        var links: [URL] = []
        session.openLink = { links.append($0) }
        // 실제 클릭은 격리된 스크립트에서 처리한다. 여기서는 그 스크립트의 메시지를 흉내 낸다.
        page.evaluateJavaScript(
            "window.webkit.messageHandlers.bareumExternalLink.postMessage({url: 'https://example.org/source'})",
            in: nil, in: .defaultClient, completionHandler: nil
        )
        wait("로그인 화면의 바깥 링크") { links.count == 1 }
        XCTAssertEqual(links.map(\.absoluteString), ["https://example.org/source"])
        XCTAssertFalse(session.canSendInput)
        XCTAssertEqual(try pageInputs(session), 0)
        XCTAssertFalse(capture.armed)
    }

    func testCancelPreservesFirstClickWaitAndDropsOverlappingRequests() throws {
        let session = try externalSession()
        let request = try openRequest()
        viewer.open(request)
        viewer.open(request) { XCTFail("판단 중인 요청에 겹쳤습니다") }
        wait("전환 확인") { self.viewer.window.attachedSheet != nil }
        viewer.open(request) { XCTFail("확인 창이 떠 있습니다") }
        viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: .alertFirstButtonReturn)
        wait("첫 클릭 대기 복구") { session.input == .waiting }
        XCTAssertEqual(try pageInputs(session), 0)
        try clickScreen()
        XCTAssertTrue(capture.armed)
    }

    func testPendingReloadCannotReplaceNewSession() throws {
        let original = try externalSession()
        viewer.open(try openRequest())
        wait("전환 확인") { self.viewer.window.attachedSheet != nil }
        original.webViewWebContentProcessDidTerminate(original.webView)
        viewer.disconnect()
        viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: .alertFirstButtonReturn)
        viewer.connect(text: host.origin.absoluteString)
        let replacement = try XCTUnwrap(viewer.current)
        wait("다른 연결의 화면") { !self.viewer.decidingOpen && self.viewer.current?.remoteShowing == true }
        XCTAssertTrue(viewer.current === replacement)
        focus()
        XCTAssertTrue(capture.armed)
    }

    func testExternalExitDuringSwitchReloadsOnCancel() throws {
        let original = try externalSession()
        try clickScreen()
        XCTAssertTrue(capture.armed)
        viewer.open(try openRequest())
        wait("전환 확인") { self.viewer.window.attachedSheet != nil }
        original.webViewWebContentProcessDidTerminate(original.webView)
        XCTAssertTrue(viewer.current === original)
        viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: .alertFirstButtonReturn)
        wait("취소 뒤 다시 연결", 4) { self.viewer.current !== original && self.viewer.current?.remoteShowing == true }
        XCTAssertTrue(viewer.current?.input == .waiting)
        XCTAssertFalse(capture.armed)
    }

    func testBackgroundConnectionSuspendsBeforeHostCheck() throws {
        let resume = DispatchSemaphore(value: 0)
        viewer = makeViewer(isThisMac: { host in
            if host == "desk.example.ts.net" { resume.wait() }
            return false
        })
        connectWithCode()
        let original = try XCTUnwrap(viewer.current)
        openFromBackground(try openRequest())
        XCTAssertEqual(try pageInputs(original), 0)
        XCTAssertEqual(js("keys.length", in: original.webView) as? Int, 0)
        resume.signal()
        wait("전환 확인") { self.viewer.window.attachedSheet != nil }
        viewer.window.endSheet(try XCTUnwrap(viewer.window.attachedSheet), returnCode: .alertFirstButtonReturn)
        wait("취소 뒤 복구") { self.capture.armed }
        XCTAssertTrue(viewer.current === original)
        XCTAssertEqual(try pageInputs(original), 19)
    }
}

private final class TestDownload: NSObject, WKDownloadDelegate {
    let file: URL
    var finished = false

    init(file: URL) { self.file = file }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) { finished = true }
}

extension ConnectionTests {
    private func clickScreen(_ type: NSEvent.EventType = .leftMouseDown, flags: NSEvent.ModifierFlags = []) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: 50, y: 50),
            modifierFlags: flags, timestamp: 2, windowNumber: viewer.window.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        viewer.window.sendEvent(event)
    }

    func testExternalFrameMayLoadButCannotReplaceViewer() throws {
        let child = try FakeHost()
        defer { child.stop() }
        let session = try externalSession()
        try clickScreen()
        let page = session.webView
        var links: [URL] = []
        session.openLink = { links.append($0) }
        let url = child.origin.appendingPathComponent("frame").absoluteString
        _ = js("""
        window.addEventListener('message', e => window.report = e.data);
        const frame = document.createElement('iframe');
        frame.src = '\(url)';
        document.body.append(frame);
        """, in: page)
        wait("하위 틀 로드", 3) { self.js("window.report", in: page) as? String == "ready" }
        _ = js("location.assign('\(url)')", in: page)
        _ = js("frames[0].postMessage('check','*')", in: page)
        wait("본문 유지", 3) { self.js("window.report", in: page) as? String == "empty" }
        XCTAssertEqual(child.requests.map(\.path), ["/frame"])
        XCTAssertEqual(page.url, session.origin)
        XCTAssertTrue(links.isEmpty)
    }

    func testExternalClickEnablesBlobDownloadButPageCannotLaunchBrowser() throws {
        let session = try externalSession()
        let page = session.webView
        let download = TestDownload(file: folder.appendingPathComponent("received.txt"))
        session.downloadSaver = download
        session.openLink = { _ in XCTFail("페이지가 기본 브라우저를 열었습니다") }
        try clickScreen(.rightMouseDown)
        try clickScreen(flags: .control)
        XCTAssertFalse(session.canSendInput)
        try clickScreen()
        XCTAssertTrue(session.canSendInput)
        XCTAssertEqual(try pageInputs(session), 19)
        _ = js("""
        const link = document.createElement('a');
        link.download = 'received.txt';
        link.href = URL.createObjectURL(new Blob(['viewer'], {type:'text/plain'}));
        document.body.append(link);
        link.click();
        """, in: page)
        wait("blob 내려받기", 4) { download.finished }
        XCTAssertEqual(try Data(contentsOf: download.file), Data("viewer".utf8))
        XCTAssertEqual(js("""
        link.removeAttribute('download');
        link.href = 'https://other.example.org/';
        link.click();
        link.target = '_blank';
        link.click();
        window.open(link.href);
        typeof window.webkit.messageHandlers.bareumExternalLink;
        """, in: page) as? String, "undefined")
        XCTAssertEqual(page.url, session.origin)
        XCTAssertTrue(viewer.current === session)
    }
}
