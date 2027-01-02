// Bareum — 로그인 화면에서 사람 눈에 보이는 글만 모아 본다. 창을 화면에 올리지 않는다.
import AppKit
import WebKit
import XCTest
@testable import CokacRemoteViewer

final class HostCardTests: XCTestCase {
    private var host: FakeHost!
    private var viewer: ViewerController!
    private var server: Server!
    private let label = "작업실 <b>Mac</b>"
    private var page: WKWebView { viewer.current!.webView }

    /// 두 원본 화면의 머리와 양식을 줄인 것. 2.5.1은 로그인 중에 머리의 span을 숨긴다.
    private func sample(brand: String = "", field: String? = nil, css: String = "") -> String {
        let code = #"<input id="authToken" type="password" autocomplete="current-password" placeholder="Access token" data-i18n-placeholder="conn.authPlaceholder">"#
        return """
        <!doctype html><style>
        .connectionBrand { display:inline-flex } #connectionTitle { font-size:15.5px } [hidden] { display:none !important }
        #authSubmit { font-size:13.5px } \(css)
        </style>
        <main id="viewer"></main>
        <div id="connection"><div class="connectionCard">
          <div class="connectionBrand"><img src="/icon.svg" alt="" width="24" height="24"><span>TailRemote</span>\(brand)</div>
          <div id="connectionTitle">Enter access token to connect</div>
          <script>window.early = !!document.getElementById('bareum-server-name');</script>
          <form id="authForm">\(field ?? code)<button id="authSubmit" type="submit">Connect</button><p id="authError" hidden></p></form>
        </div></div>
        <button id="reconnect" hidden></button>
        <script>reconnect.onclick = () => {}; authForm.onsubmit = e => e.preventDefault();</script>
        """
    }

    private func open(html: String? = nil, web: URL? = nil, name: String? = nil) throws {
        _ = NSApplication.shared
        host = try FakeHost()
        if let html {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(html.utf8).write(to: folder.appendingPathComponent("index.html"))
            host.web = folder
        } else {
            host.web = web
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/servers.json")
        let capture = KeyCapture(simulated: true, secureInput: .init(isOn: { false }, ownerPID: { nil }, releaseOwn: {}))
        viewer = ViewerController(store: ServerStore(file: file), capture: capture, dataStore: .nonPersistent(),
                                  isThisMac: { _ in false })
        server = Server(name: name ?? self.label, address: host.origin.absoluteString)
        try viewer.store.save(server)
        viewer.connect(server: server)
        until { self.viewer.current?.loginShowing == true }
    }

    private func close() {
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

    private func js(_ script: String) -> Any? {
        var result: Any??
        page.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { answer in
            switch answer {
            case let .success(value): result = .some(value)
            case let .failure(error):
                result = .some(nil)
                XCTFail("\((error as NSError).userInfo["WKJavaScriptExceptionMessage"] ?? error)")
            }
        }
        until { result != nil }
        return result ?? nil
    }

    private func check(_ script: String) -> Bool { js(script) as? Bool == true }

    /// 숨긴 것 · 크기가 0인 글 · 투명한 안내를 뺀 글. 단추에 그린 글도 넣는다.
    private var seen: [String] {
        js(#"""
        const clear = color => /^(transparent|rgba\(.*, 0\)|.*\/ 0\))$/.test(color);
        const shown = node => {
          for (let e = node; e; e = e.parentElement) {
            const s = getComputedStyle(e);
            if (s.display === 'none' || s.visibility !== 'visible' || s.opacity === '0') return false;
          }
          return true;
        };
        const out = [], root = document.getElementById('connection');
        root.getAnimations().forEach(a => a.finish()); // 화면 밖에서는 나타나는 효과가 멈춰 있다.
        const walk = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
        while (walk.nextNode()) {
          const e = walk.currentNode.parentElement, s = getComputedStyle(e), text = walk.currentNode.data.trim();
          if (text && !['SCRIPT','STYLE'].includes(e.tagName) && shown(e) && s.fontSize !== '0px' && !clear(s.color)) out.push(text);
        }
        for (const e of root.querySelectorAll('input,button,img')) {
          if (!shown(e)) continue;
          if (e.tagName === 'IMG') out.push('<img>');
          const after = getComputedStyle(e,'::after').content;
          if (!['none','normal',''].includes(after)) out.push(JSON.parse(after));
        }
        return out;
        """#) as? [String] ?? []
    }

    private func snapshot(_ configuration: WKSnapshotConfiguration? = nil) throws -> Data {
        var result: Result<NSImage, Error>?
        page.takeSnapshot(with: configuration) { image, error in
            result = Result { try XCTUnwrap(image, error?.localizedDescription ?? "") }
        }
        until { result != nil }
        let image = try XCTUnwrap(result).get()
        let bitmap = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func visiblePlaceholders() throws -> [String] {
        let inputs = try XCTUnwrap(js(#"""
        return [...document.querySelectorAll('#connection input[placeholder]')].flatMap(input => {
          if (!input.matches(':placeholder-shown') || !input.placeholder) return [];
          for (let e = input; e; e = e.parentElement) {
            const s = getComputedStyle(e);
            if (s.display === 'none' || s.visibility !== 'visible' || s.opacity === '0') return [];
          }
          const {x, y, width, height} = input.getBoundingClientRect();
          return width && height ? [{text: input.placeholder, rect: [x, y, width, height]}] : [];
        });
        """#) as? [[String: Any]])
        return try inputs.compactMap { input in
            let rect = try XCTUnwrap(input["rect"] as? [Double])
            let configuration = WKSnapshotConfiguration()
            configuration.rect = CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3])
            let before = try snapshot(configuration)
            // WebKit의 입력 안내 색 조회는 입력칸 자체의 색을 돌려줄 수 있다.
            _ = js("""
            const style = document.createElement('style');
            style.id = 'test-hide-placeholder';
            style.textContent = '#connection input::placeholder { opacity: 0 !important; color: transparent !important }';
            document.head.append(style);
            """)
            defer { _ = js("document.getElementById('test-hide-placeholder').remove()") }
            guard before != (try snapshot(configuration)) else { return nil }
            return try XCTUnwrap(input["text"] as? String)
        }
    }

    private func title(_ name: String) -> String { Strings.loginHelp(serverName: name)["title"]! }
    private let hostWords = ["TailRemote", "Bareum Remote", "Enter access token to connect", "Access token", "Access code", "Connect",
                             "액세스 토큰", "<img>"]

    private func assertOurCard(_ name: String, button: Bool, _ note: String = "", line: UInt = #line) throws {
        let words = try seen + visiblePlaceholders()
        XCTAssertEqual(words.filter { $0 == name }.count, 1, "\(note) \(words)", line: line)
        XCTAssertEqual(words.filter { $0 == title(name) }.count, 1, "\(note) \(words)", line: line)
        XCTAssertEqual(words.filter { $0 == Strings.connect }.count, button ? 1 : 0, "\(note) \(words)", line: line)
        XCTAssertFalse(words.contains(js("return connectionTitle.textContent") as? String ?? ""), "\(note) \(words)", line: line)
        for word in hostWords where word != Strings.connect {
            XCTAssertFalse(words.contains(word), "\(note) \(words)", line: line)
        }
    }

    func testCardShowsServerNameAndOurTitle() throws {
        let hides = ".connectionCard:has(#authForm:not([hidden])) .connectionBrand span { display:none }"
        for css in ["", hides] {
            try open(html: sample(css: css))
            defer { close() }
            until { self.check("return !!document.getElementById('bareum-login-help')") }
            try assertOurCard(label, button: true)
            XCTAssertTrue(check("return early"), "페이지를 읽는 동안 머리를 바꿔야 원래 이름이 비치지 않는다")
            XCTAssertTrue(check("return document.querySelector('#bareum-server-name b') === null"))
            // 호스트가 언어를 바꾸며 글을 다시 써도 그대로다.
            _ = js("connectionTitle.textContent = 'Access code'; authSubmit.textContent = 'Connect'; authToken.placeholder = 'Access token'")
            try assertOurCard(label, button: true)
            XCTAssertTrue(check("return authSubmit.textContent === 'Connect' && document.querySelector('.connectionBrand span').textContent === 'TailRemote'"))

            // 로그인 양식이 닫히면 호스트의 연결 안내가 보이고 머리는 서버 이름이다.
            _ = js("authForm.hidden = true; connectionTitle.textContent = 'Connecting…'")
            XCTAssertEqual(seen, [label, "Connecting…"])
            until { self.viewer.current?.loginShowing == false }
            server.name = "새 이름"
            try viewer.store.save(server)
            until { self.seen == ["새 이름", "Connecting…"] }
        }
    }

    func testMessagesDoNotNameAnotherProduct() {
        XCTAssertFalse(Strings.hostNotListening.contains("TailRemote"))
        XCTAssertEqual(HostCard.short("작업실 Mac"), "작업실 Mac")
        XCTAssertEqual(HostCard.short(String(repeating: "가", count: 200)).count, 24)
    }

    func testUnknownShapesKeepTheHostScreen() throws {
        // 머리에 모르는 것이 있으면 머리만, 양식을 모르면 제목과 단추를 그대로 둔다.
        try open(html: sample(brand: "<em>Beta</em>"))
        until { self.check("return !!document.getElementById('bareum-login-help')") }
        var words = seen
        XCTAssertTrue(words.contains("TailRemote") && words.contains("<img>") && words.contains("Beta"))
        XCTAssertFalse(words.contains(label))
        XCTAssertTrue(words.contains(title(label)))
        close()

        try open(html: sample(field: #"<input id="authToken" type="password" autocomplete="off" placeholder="Password">"#))
        until { self.seen.contains(self.label) }
        words = try seen + visiblePlaceholders()
        XCTAssertTrue(words.contains("Enter access token to connect") && words.contains("Password") && words.contains("Connect"))
        XCTAssertFalse(words.contains(title(label)))
        close()

        // 나중에 늘어난 머리도 원래대로 돌아간다.
        try open(html: sample())
        defer { close() }
        until { self.seen.contains(self.label) }
        _ = js("document.querySelector('.connectionBrand').append(Object.assign(document.createElement('em'), {textContent:'Beta'}))")
        words = seen
        XCTAssertTrue(words.contains("TailRemote") && words.contains("Beta"))
        XCTAssertFalse(words.contains(label))
    }

    /// SHOTS_DIR이 있으면 같은 화면을 PNG로도 남긴다.
    func testOriginalPages() throws {
        guard let root = ProcessInfo.processInfo.environment["VIEWER_WEB_ROOT"] else {
            throw XCTSkip("VIEWER_WEB_ROOT 아래 old, new, bareum-1.2, bareum의 web 폴더가 필요합니다")
        }
        let long = String(repeating: "아주 긴 서버 이름 long-name-", count: 9)
        for (sample, six) in [("old", false), ("new", true), ("bareum-1.2", false), ("bareum", true)] {
            let web = URL(fileURLWithPath: root).appendingPathComponent(sample + "/web")
            try open(web: web)
            until { self.check("return !!document.getElementById('bareum-login-help')") }
            try assertOurCard(label, button: !six, sample)
            for language in ["en", "ko"] {
                _ = js("for (const [k,v] of [['language','\(language)'],['languages',['\(language)']]]) Object.defineProperty(navigator, k, {value:v, configurable:true}); window.dispatchEvent(new Event('languagechange'))")
                until { self.check("return document.documentElement.lang.startsWith('\(language)')") }
                try assertOurCard(label, button: !six, sample + language)
            }
            try shoot("card-\(sample)")
            host.offerDelay = 3
            _ = js("""
            authToken.value = '\(FakeHost.code)';
            authToken.dispatchEvent(new Event('input', {bubbles:true}));
            if (!authToken.closest('.authCode')) authForm.requestSubmit();
            """)
            until { self.check("return authForm.hidden && getComputedStyle(connectionTitle).display !== 'none' && connectionTitle.textContent.length > 0") }
            let words = seen
            XCTAssertTrue(words.contains(label) && !words.contains("TailRemote"), "\(sample) \(words)")
            close()

            // 가장 작은 창과 긴 이름에서도 누를 것이 모두 화면 안에 있다.
            try open(web: web, name: long)
            viewer.window.setContentSize(viewer.window.contentMinSize)
            until { self.check("return !!document.getElementById('bareum-login-help') && innerWidth <= 640") }
            XCTAssertTrue(check("""
            return [...document.querySelectorAll('#authForm input, #authForm button')].every(e => {
              const r = e.getBoundingClientRect();
              return r.width > 0 && r.top >= 0 && r.left >= 0 && r.bottom <= innerHeight && r.right <= innerWidth;
            })
            """), sample + " \(js("return JSON.stringify([innerWidth, innerHeight, ...[...document.querySelectorAll('#connection, .connectionCard, .connectionBrand, #authForm input, #authForm button, #bareum-login-help > *')].map(e => { const r = e.getBoundingClientRect(); return [e.id || e.className || e.tagName, Math.round(r.top), Math.round(r.bottom)]; })])") ?? "")")
            try shoot("card-long-\(sample)")
            close()
        }
    }

    private func shoot(_ file: String) throws {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        _ = seen // 나타나는 효과를 끝낸다.
        try snapshot().write(to: URL(fileURLWithPath: path).appendingPathComponent(file + ".png"))
    }
}
