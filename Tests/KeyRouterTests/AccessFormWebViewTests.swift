// Bareum — 창을 표시하지 않고 실제 웹 모듈과 격리된 자동 요청을 함께 검사한다.
import AppKit
import WebKit
import XCTest
@testable import CokacRemoteViewer

final class AccessFormWebViewTests: XCTestCase {
    private var host: FakeHost!
    private var viewer: ViewerController!
    private var server: Server!
    private var page: WKWebView { viewer.current!.webView }
    private var posts: [FakeHost.Request] { host.requests.filter { $0.path == "/api/auth" } }

    private func setup(_ sample: String? = nil, codes: AccessCodeStore = MemoryAccessCodes()) throws {
        _ = NSApplication.shared
        host = try FakeHost()
        if let sample {
            guard let root = ProcessInfo.processInfo.environment["VIEWER_WEB_ROOT"] else {
                host.stop()
                throw XCTSkip("VIEWER_WEB_ROOT 아래 old, new, bareum-1.2, bareum의 web 폴더가 필요합니다")
            }
            host.web = URL(fileURLWithPath: root).appendingPathComponent(sample + "/web")
            host.extraScript = """
            <script>
            // 호스트의 실제 offer 뒤에는 영상과 입력 채널만 모의 처리한다.
            const proto = RTCPeerConnection.prototype, create = proto.createDataChannel;
            proto.createDataChannel = function (...args) {
              const channel = create.apply(this,args);
              if (channel.label === 'input') this.testInput = channel;
              return channel;
            };
            proto.setRemoteDescription = async function () {
              const video = document.getElementById('screen');
              const track = {readyState:'live', muted:false};
              Object.defineProperties(video, {
                videoWidth:{value:800}, readyState:{value:2}, paused:{value:false},
                srcObject:{value:{getVideoTracks:()=>[track]},writable:true}
              });
              this.getReceivers = () => [{track}];
              Object.defineProperty(this,'connectionState',{value:'connected'});
              Object.defineProperty(this.testInput,'readyState',{value:'open'});
              this.testInput.send = () => {};
              this.testInput.dispatchEvent(new Event('open'));
              video.dispatchEvent(new Event('playing'));
            };
            window.edits = 0;
            window.addEventListener('input', e => { if (e.target.form?.id === 'authForm') edits++; }, true);
            </script>
            """
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/servers.json")
        let capture = KeyCapture(simulated: true, secureInput: .init(isOn: { false }, ownerPID: { nil }, releaseOwn: {}))
        viewer = ViewerController(codes: codes, store: ServerStore(file: file), capture: capture, dataStore: .nonPersistent(),
                                  isThisMac: { _ in false })
        server = Server(name: "Test", address: host.origin.absoluteString)
        try viewer.store.save(server)
    }

    private func close() {
        if let sheet = viewer.window.attachedSheet { viewer.window.endSheet(sheet, returnCode: .alertSecondButtonReturn) }
        viewer.disconnect()
        until { self.viewer.leaving.isEmpty }
        host.stop()
    }

    private func until(_ seconds: Double = 5, line: UInt = #line, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { return XCTFail("조건 대기 시간 초과", line: line) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func check(_ script: String) -> Bool {
        var result: Bool?
        page.evaluateJavaScript(script) { value, _ in result = (value as? Bool) ?? false }
        until { result != nil }
        return result == true
    }

    func testOriginalPages() throws {
        for (sample, digits) in [("old", false), ("new", true), ("bareum-1.2", false), ("bareum", true)] {
            for mode in ["saved", "link", "manual"] {
                try setup(sample)
                defer { close() }
                if mode != "manual" {
                    try viewer.codes.put(AccessCode(mode == "link" ? "unused" : FakeHost.code), for: server)
                }
                if mode == "link" { viewer.connect(text: server.address + "t/" + FakeHost.code) }
                else { viewer.connect(server: server) }
                if mode == "manual" {
                    until { self.viewer.current?.loginShowing == true }
                    XCTAssertTrue(check("document.querySelectorAll('#authForm .authCode input').length === \(digits ? 6 : 0)"), sample)
                    XCTAssertTrue(check("""
                    (() => {
                      const first = document.getElementById('authToken');
                      first.value = '\(FakeHost.code)';
                      first.dispatchEvent(new Event('input', {bubbles:true}));
                      if (!first.closest('.authCode')) first.form.requestSubmit();
                      return true;
                    })()
                    """))
                    until { self.viewer.window.attachedSheet != nil }
                    if let sheet = viewer.window.attachedSheet { viewer.window.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
                    until { (try? self.viewer.codes.get(self.server)) != nil }
                }
                until { self.viewer.current?.remoteShowing == true }
                XCTAssertTrue(host.requests.contains { $0.path == "/api/offer" })
                XCTAssertEqual(posts.count, 1, sample + mode)
                XCTAssertTrue(posts.first?.token == (digits ? FakeHost.code.uppercased() : FakeHost.code))
                XCTAssertTrue(host.requests.contains { $0.path == "/api/status" && $0.cookie.contains("fake=yes") })
                if mode != "manual" { XCTAssertTrue(check("edits === 0")) }
                if mode == "link" { XCTAssertTrue(try viewer.codes.get(server)?.code == "unused") }
            }
        }
    }

    func testDirectSubmissionWithoutStoragePreservesHostResponse() throws {
        for link in [false, true] {
            for fault in [FaultStore.Fault.read, .write] {
                let codes = FaultStore()
                try setup(codes: codes)
                defer { close() }
                let original = AccessCode("wrong")
                if !link {
                    viewer.connect(server: server)
                    until { self.viewer.current?.loginShowing == true && self.viewer.current?.loginSerial != nil }
                }
                codes.memory.put(original, for: server)
                codes.fault = fault
                func submit(_ value: String) {
                    if link { viewer.connect(text: server.address + "t/" + value) }
                    else { XCTAssertTrue(check("authToken.value = '\(value)'; authForm.requestSubmit(); true")) }
                }
                submit(original.code)
                until { self.posts.count == 1 && self.check("!authError.hidden") }
                XCTAssertTrue(check(link ? "authError.textContent.length > 0" : "authError.textContent.includes('Incorrect')"))
                XCTAssertNil(viewer.window.attachedSheet)
                XCTAssertFalse(viewer.window.subtitle.isEmpty)
                let calls = codes.calls
                codes.fault = nil
                viewer.disconnect()
                viewer.connect(server: server)
                until { self.viewer.current?.loginShowing == true && self.viewer.current?.loginSerial != nil }
                XCTAssertEqual(posts.count, 1)
                XCTAssertTrue(viewer.window.subtitle.isEmpty)
                submit(FakeHost.code)
                until { self.viewer.current?.remoteShowing == true }
                XCTAssertEqual(posts.count, 2)
                XCTAssertEqual(codes.calls, calls)
                XCTAssertNil(viewer.window.attachedSheet)
                XCTAssertTrue(codes.memory.get(server) == original)
            }
        }
    }

    func testOriginalFormsAcceptManualRetryDuringOutage() throws {
        for sample in ["old", "new"] {
            for fault in [FaultStore.Fault.read, .write] {
                let codes = FaultStore()
                try setup(sample, codes: codes)
                defer { close() }
                let original = AccessCode("otherz", rejected: true)
                codes.memory.put(original, for: server)
                codes.fault = fault
                viewer.connect(server: server)
                until { self.viewer.current?.loginSerial != nil }
                XCTAssertTrue(posts.isEmpty)
                XCTAssertNil(viewer.window.attachedSheet)
                func enter(_ value: String) {
                    XCTAssertTrue(check("""
                    authToken.value = '\(value)';
                    authToken.dispatchEvent(new Event('input', {bubbles:true}));
                    if (!authToken.closest('.authCode')) authForm.requestSubmit();
                    true
                    """))
                }
                enter(original.code)
                let denied = sample == "new" ? "authForm.classList.contains('invalid')" : "!authError.hidden"
                until { self.posts.count == 1 && self.check(denied) }
                XCTAssertTrue(viewer.window.subtitle.contains(Strings.accessStorageFailure))
                XCTAssertNil(viewer.window.attachedSheet)
                let calls = codes.calls
                enter(FakeHost.code)
                until { self.viewer.current?.remoteShowing == true }
                XCTAssertEqual(posts.count, 2)
                XCTAssertEqual(codes.calls, calls)
                XCTAssertTrue(codes.memory.get(server) == original)
                XCTAssertNil(viewer.window.attachedSheet)
            }
        }
    }

    func testSaveConsentFailureDoesNotBlockConnection() throws {
        for fault in [FaultStore.Fault.read, .write] {
            let codes = FaultStore()
            try setup(codes: codes)
            defer { close() }
            let original = AccessCode("wrong", rejected: true)
            codes.memory.put(original, for: server)
            viewer.connect(server: server)
            until { self.viewer.current?.loginSerial != nil }
            XCTAssertTrue(check("authToken.value = '\(FakeHost.code)'; authForm.requestSubmit(); true"))
            until { self.viewer.window.attachedSheet != nil }
            codes.fault = fault
            let sheet = try XCTUnwrap(viewer.window.attachedSheet)
            viewer.window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
            until { self.viewer.current?.remoteShowing == true && self.viewer.access.isPaused(self.server) }
            XCTAssertTrue(viewer.window.subtitle.contains(Strings.accessStorageFailure))
            XCTAssertNil(viewer.window.attachedSheet)
            XCTAssertTrue(codes.memory.get(server) == original)
        }
    }

    func testOnlySuccessfulEditorWriteResumesSavedLogin() throws {
        let codes = FaultStore()
        try setup(codes: codes)
        defer { close() }
        codes.memory.put(AccessCode(FakeHost.code), for: server)
        codes.fault = .write
        let ledger = viewer.access
        func automatic(_ target: Server) -> AccessAttempt? {
            ledger.begin(sessionID: 2, document: "b", server: target, kind: .single, codes: codes)
        }
        let direct = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                                                manual: FakeHost.code, codes: codes))
        XCTAssertThrowsError(try viewer.applyEdit(old: server, next: server, change: .replace(FakeHost.code)))
        XCTAssertThrowsError(try viewer.applyEdit(old: server, next: server, change: .keep))
        codes.fault = nil
        codes.memory.put(nil, for: server)
        try viewer.applyEdit(old: server, next: server, change: .keep)
        try viewer.writeAccess(AccessCode(FakeHost.code), for: server)
        XCTAssertTrue(automatic(server) == nil)
        let other = Server(name: "Other", address: "https://example.org/")
        codes.memory.put(AccessCode(FakeHost.code), for: other)
        XCTAssertTrue(automatic(other) != nil)
        let editor = ServerEditor(server: server)
        try viewer.configureAccess(editor)
        codes.fault = .write
        XCTAssertThrowsError(try editor.onSave?(server))
        XCTAssertTrue(ledger.isPaused(server))
        codes.fault = nil
        try editor.onSave?(server)
        let next = try XCTUnwrap(automatic(server))
        XCTAssertEqual(ledger.complete(direct, .denied, live: server, codes: codes), .none)
        XCTAssertEqual(codes.memory.get(server)?.pending, next.id)
    }

    func testManualResultDuringLeave() throws {
        for action in ["close", "switch", "quit"] {
            for accepted in [false, true] {
                try setup()
                defer { close() }
                host.authDelay = 0.25
                viewer.connect(server: server)
                until { self.viewer.current?.loginShowing == true }
                let code = accepted ? FakeHost.code : "wrong"
                XCTAssertTrue(check("authToken.value = '\(code)'; authToken.dispatchEvent(new Event('input',{bubbles:true})); true"))
                try viewer.codes.put(AccessCode(code, rejected: accepted), for: server)
                XCTAssertTrue(check("authForm.requestSubmit(); true"))
                until { !self.posts.isEmpty }
                let other = try FakeHost()
                defer { other.stop() }
                switch action {
                case "quit": viewer.leaveForQuit {}
                case "switch": viewer.connect(text: other.origin.absoluteString)
                default: viewer.disconnect()
                }
                until { self.viewer.leaving.isEmpty }
                XCTAssertTrue(try viewer.codes.get(server)?.rejected == !accepted, action)
                if !accepted && action != "quit" {
                    viewer.connect(server: server)
                    until { self.viewer.current?.loginShowing == true }
                    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                    XCTAssertEqual(posts.count, 1)
                }
                XCTAssertNil(viewer.window.attachedSheet)
            }
        }
    }

    func testAutomaticRejectionDuringLeave() throws {
        try setup()
        defer { close() }
        host.authDelay = 0.3
        try viewer.codes.put(AccessCode("wrong"), for: server)
        viewer.connect(server: server)
        until { !self.posts.isEmpty }
        viewer.disconnect()
        until { self.viewer.leaving.isEmpty }
        XCTAssertTrue(try viewer.codes.get(server)?.rejected == true)
        XCTAssertNil(viewer.window.attachedSheet)
        viewer.connect(server: server)
        until { self.viewer.current?.loginShowing == true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        XCTAssertEqual(posts.count, 1)
    }

    func testLockedAfterLogin() throws {
        try setup("new")
        defer { close() }
        host.locked = true
        try viewer.codes.put(AccessCode(FakeHost.code), for: server)
        viewer.connect(server: server)
        until { self.check("document.getElementById('unlockForm')?.hidden === false") }
        XCTAssertTrue(check("authForm.hidden && !authForm.inert && !unlockForm.querySelector('#bareum-login-help')"))
        XCTAssertEqual(posts.count, 1)
        XCTAssertFalse(host.requests.contains { $0.path == "/api/offer" })
    }

    func testSixCellPasteAndLegacyCase() throws {
        try setup("new")
        defer { close() }
        viewer.connect(server: server)
        until { self.check("!!document.getElementById('bareum-login-help')") }
        XCTAssertTrue(check("""
        window.pasteTest = (index,text) => {
          const data = new DataTransfer();
          data.setData('text/plain', text);
          const event = new ClipboardEvent('paste',{clipboardData:data, bubbles:true, cancelable:true});
          const fields = document.querySelectorAll('.authCode input');
          fields[index].dispatchEvent(event);
          return event.defaultPrevented;
        };
        [...document.querySelectorAll('.authCode input')].every(f =>
          f.getAttribute('aria-describedby') === 'connectionTitle authError bareum-login-help')
        """))
        XCTAssertTrue(check("""
        authDigit4.value = 'Z';
        [location.origin+'/t/abcdef?token=abcdef',location.origin+'/t/abcdef/t/abcdef',
         'https://example.org/t/abcdef', 'abcdefg', location.origin+'/t/abc123z'].every(t => pasteTest(3,t))
          && authDigit4.value === 'Z' && edits === 0
        """))
        XCTAssertEqual(posts.count, 0)
        for index in 0..<6 {
            let text = index == 4 ? "abcDEF0123456789" : "00aa0\(index)"
            XCTAssertTrue(check("pasteTest(\(index),location.origin + '/t/\(text)')"))
            until { self.posts.count == index + 1 && self.check("!authForm.classList.contains('pending')") }
            XCTAssertTrue(posts.last?.token == (index == 4 ? text : text.uppercased()))
            XCTAssertTrue(check("edits === \(index+1)"))
        }
        XCTAssertEqual(posts.count, 6)
        XCTAssertNil(viewer.window.attachedSheet)
    }

    func testOtherBaseAfterModulesAndRedirects() throws {
        let other = try FakeHost()
        defer { other.stop() }
        for sample in ["old","new"] {
            try setup(sample)
            defer { close() }
            viewer.connect(server: server)
            until { self.check("!!document.getElementById('bareum-login-help')") }
            try viewer.writeAccess(AccessCode(FakeHost.code), for: server)
            XCTAssertTrue(check("""
            const base = document.createElement('base');
            base.href = '\(other.origin.absoluteString)';
            document.head.append(base);
            authForm.hidden = true;
            true
            """))
            until { self.viewer.current?.loginShowing == false }
            XCTAssertTrue(check("authForm.hidden = false; true"))
            until { self.viewer.current?.loginShowing == true }
            XCTAssertTrue(check("""
            const post = {method:'POST',headers:{'Content-Type':'application/json'},body:'{}'};
            fetch('/api/auth',post).catch(()=>{});
            fetch(new Request(location.origin+'/api/auth',post)).catch(()=>{});
            authToken.value = 'abcdef';
            authToken.dispatchEvent(new Event('input',{bubbles:true}));
            authForm.requestSubmit();
            true
            """))
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            XCTAssertTrue(posts.isEmpty)
            XCTAssertTrue(other.requests.isEmpty)
        }
        for status in [307,308] {
            try setup()
            host.stop()
            host = try FakeHost(authRedirect: other.origin)
            defer { close() }
            host.redirectStatus = status
            viewer.connect(text: host.origin.absoluteString + "t/" + FakeHost.code)
            until { self.check("document.getElementById('authError')?.hidden === false") }
            XCTAssertEqual(posts.count, 1)
            XCTAssertTrue(other.requests.isEmpty)
        }
    }

    func testOfferDoesNotDelayManualResultAndLateReplyIsDropped() throws {
        for late in [false,true] {
            try setup()
            defer { close() }
            host.authDelay = late ? 2.5 : 0.2
            host.offerDelay = 3
            viewer.connect(server: server)
            until { self.viewer.current?.loginShowing == true }
            try viewer.writeAccess(AccessCode("wrong"), for: server)
            XCTAssertTrue(check("""
            fetch('/api/offer',{method:'POST'}).catch(()=>{});
            authToken.value = 'wrong'; authForm.requestSubmit(); true
            """))
            until { !self.posts.isEmpty && self.host.requests.contains { $0.path == "/api/offer" } }
            XCTAssertNotNil(try viewer.codes.get(server)?.pending)
            let retiring = page
            viewer.disconnect()
            var loginOnly: Bool?
            retiring.evaluateJavaScript("""
            (() => {
              const handlers = window.webkit.messageHandlers;
              return !!handlers.bareumAuth && !handlers.trvClipboardRead && !handlers.trvClipboard &&
                !handlers.trvStats && !handlers.trvState;
            })()
            """) { value, _ in loginOnly = value as? Bool ?? false }
            until { loginOnly != nil }
            XCTAssertTrue(loginOnly == true)
            if !late {
                until(1) { (try? self.viewer.codes.get(self.server))?.rejected == true }
                XCTAssertFalse(viewer.leaving.isEmpty)
            }
            until { self.viewer.leaving.isEmpty }
            if late { RunLoop.main.run(until: Date().addingTimeInterval(0.7)) }
            XCTAssertTrue(try viewer.codes.get(server)?.rejected == !late)
            XCTAssertEqual(try viewer.codes.get(server)?.pending != nil, late)
            if late {
                viewer.connect(server: server)
                until { self.viewer.current?.loginShowing == true }
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                XCTAssertEqual(posts.count, 1)
            }
            XCTAssertNil(viewer.window.attachedSheet)
        }
    }

    func testDelayedHandlersLockAndEarlyUserInput() throws {
        for early in ["none", "input", "compositionstart", "paste"] {
            try setup("new")
            defer { close() }
            viewer.connect(server: server)
            until { self.check("!!document.getElementById('bareum-login-help')") }
            XCTAssertTrue(check("""
            const submit = authForm.onsubmit;
            authForm.onsubmit = null;
            unlockForm.hidden = false;
            true
            """))
            try viewer.writeAccess(AccessCode(FakeHost.code), for: server)
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            XCTAssertTrue(check("unlockForm.hidden = true; true"))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            XCTAssertTrue(posts.isEmpty)
            if early != "none" {
                XCTAssertTrue(check("""
                authDigit3.dispatchEvent(new Event('\(early)', {bubbles:true,cancelable:true}));
                true
                """))
            }
            XCTAssertTrue(check("authForm.onsubmit = submit; true"))
            if early == "none" { until { self.posts.count == 1 } }
            else {
                RunLoop.main.run(until: Date().addingTimeInterval(0.6))
                XCTAssertTrue(posts.isEmpty)
            }
        }
    }

    func testReloadAndProcessRecoveryDoNotRepeatSentRequest() throws {
        try setup()
        defer { close() }
        try viewer.writeAccess(AccessCode("limited"), for: server)
        viewer.connect(server: server)
        until { self.posts.count == 1 && (try? self.viewer.codes.get(self.server))?.pending == nil }
        for processExit in [false,true] {
            let old = try XCTUnwrap(viewer.current)
            if processExit { old.webViewWebContentProcessDidTerminate(old.webView) }
            else { viewer.reload() }
            until { self.viewer.current !== old && self.viewer.current?.loginShowing == true }
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            XCTAssertEqual(posts.count, 1)
        }
        viewer.disconnect()
        viewer.connect(server: server)
        until { self.posts.count == 2 }
    }

    func testUnconfirmedAutomaticRequestBlocksSameLink() throws {
        try setup()
        defer { close() }
        host.authDelay = 3
        try viewer.writeAccess(AccessCode("wrong"), for: server)
        viewer.connect(text: server.address + "t/wrong")
        until { self.posts.count == 1 }
        viewer.disconnect()
        until { self.viewer.leaving.isEmpty }
        XCTAssertNotNil(try viewer.codes.get(server)?.pending)
        viewer.connect(text: server.address + "t/wrong")
        until { self.viewer.current?.loginShowing == true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(posts.count, 1)
        XCTAssertNil(viewer.window.attachedSheet)
    }

    func testMalformedFormsAndPartialInputDoNotSubmit() throws {
        try setup("new")
        defer { close() }
        viewer.connect(server: server)
        until { self.check("!!document.getElementById('bareum-login-help')") }
        XCTAssertTrue(check("""
        (() => {
          const inspect = window.bareumLogin.inspect;
          if (!inspect().ready) return false;
          for (const key of ['hidden','disabled','readOnly','inert']) {
            authDigit4[key] = true;
            if (inspect().ready) return false;
            authDigit4[key] = false;
          }
          const extra = authDigit4.cloneNode();
          document.body.append(extra);
          if (inspect().ready) return false;
          extra.remove();
          if (!inspect().ready) return false;
          authDigit3.value = 'X';
          return !inspect().ready;
        })()
        """))
        try viewer.writeAccess(AccessCode(FakeHost.code), for: server)
        XCTAssertTrue(check("authForm.classList.toggle('invalid'); true"))
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(posts.isEmpty)
    }
}
