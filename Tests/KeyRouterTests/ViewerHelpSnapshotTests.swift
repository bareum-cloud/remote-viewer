import AppKit
import WebKit
import XCTest
@testable import CokacRemoteViewer

final class ViewerHelpSnapshotTests: XCTestCase {
    /// VIEWER_HELP_WEB의 원본 화면을 VIEWER_HELP_SHOTS에 그린다. 호스트에 연결하지 않는다.
    func testDrawViewerHelp() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let source = environment["VIEWER_HELP_WEB"], let output = environment["VIEWER_HELP_SHOTS"] else {
            throw XCTSkip("VIEWER_HELP_WEB과 VIEWER_HELP_SHOTS가 필요합니다")
        }
        _ = NSApplication.shared
        let destination = URL(fileURLWithPath: output, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let assets = URL(fileURLWithPath: source, isDirectory: true)
        let pages = [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)].map { name, appearance in
            (name, HelpPreview(assets: assets, appearance: appearance))
        }
        defer { pages.forEach { $0.1.window.orderOut(nil) } }
        for (name, page) in pages {
            awaitCompletion("호스트 화면 로드") { done in page.whenLoaded = done }
            XCTAssertEqual(try page.script("""
            const form = document.getElementById('authForm');
            const connection = document.getElementById('connection');
            document.getElementById('viewer').classList.remove('booting');
            connection.getAnimations().forEach(animation => animation.finish());
            connection.classList.add('failed');
            document.getElementById('connectionTitle').textContent = 'Enter access token to connect';
            form.hidden = false;
            return getComputedStyle(form).display === 'flex' &&
              matchMedia('(prefers-color-scheme: dark)').matches === dark;
            """, ["dark": name == "dark"]) as? Bool, true)
            _ = try page.script(PageBridge.loginHelpScript, ["serverName": "작업실 Mac"])
            XCTAssertEqual(try page.script("return !!document.getElementById('bareum-login-help');") as? Bool, true)
            try page.snapshot(to: destination.appendingPathComponent("login-\(name).png"))
        }
        for (_, page) in pages {
            _ = try page.script("""
            document.getElementById('authForm').hidden = true;
            document.getElementById('connection').classList.remove('failed');
            document.getElementById('connectionTitle').textContent = 'Connecting to your desktop…';
            """ + "\n" + PageBridge.connectionHelpScript)
        }
        for (name, page) in pages {
            awaitCompletion("15초 연결 안내", timeout: 25) { done in
                page.webView.callAsyncJavaScript("""
                if (!document.getElementById('bareum-connection-help')) {
                  await new Promise(resolve => new MutationObserver((_, observer) => {
                    if (!document.getElementById('bareum-connection-help')) return;
                    observer.disconnect();
                    resolve();
                  }).observe(document.querySelector('.connectionCard'), {childList: true}));
                }
                """, arguments: [:], in: nil, in: .defaultClient) { _ in done() }
            }
            XCTAssertEqual(try page.script("return document.getElementById('bareum-connection-help')?.hidden === false;") as? Bool, true)
            try page.snapshot(to: destination.appendingPathComponent("connection-\(name).png"))
            _ = try page.script("document.getElementById('connection').hidden = true;")
            XCTAssertEqual(try page.script("return document.getElementById('bareum-connection-help')?.hidden === true;") as? Bool, true)
        }
    }
}

private func awaitCompletion(_ name: String, timeout: TimeInterval = 10, start: (@escaping () -> Void) -> Void) {
    let complete = XCTestExpectation(description: name)
    start { complete.fulfill() }
    XCTAssertEqual(XCTWaiter.wait(for: [complete], timeout: timeout), .completed)
}

private final class HelpPreview: NSObject, WKNavigationDelegate {
    let window: NSWindow
    let webView: WKWebView
    private var loaded = false
    var whenLoaded: (() -> Void)? { didSet { if loaded { whenLoaded?() } } }

    init(assets: URL, appearance: NSAppearance.Name) {
        let frame = NSRect(x: 0, y: 0, width: 860, height: 580)
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // 구성에 핸들러를 넣은 뒤 웹 뷰를 만든다.
        let handler = PreviewAssets(folder: assets)
        config.setURLSchemeHandler(handler, forURLScheme: "viewer-preview")
        webView = WKWebView(frame: frame, configuration: config)
        super.init()
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = webView
        window.center()
        window.orderFrontRegardless()
        webView.navigationDelegate = self
        webView.load(URLRequest(url: URL(string: "viewer-preview://host/index.html")!))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        whenLoaded?()
    }

    func script(_ code: String, _ arguments: [String: Any] = [:]) throws -> Any? {
        var result: Result<Any, Error>?
        awaitCompletion("화면 준비") { done in
            webView.callAsyncJavaScript(code, arguments: arguments, in: nil, in: .defaultClient) {
                result = $0
                done()
            }
        }
        return try XCTUnwrap(result).get()
    }

    func snapshot(to url: URL) throws {
        var snapshot: NSImage?
        awaitCompletion("WKWebView.takeSnapshot") { done in
            webView.takeSnapshot(with: nil) { image, _ in
                snapshot = image
                done()
            }
        }
        let tiff = try XCTUnwrap(snapshot?.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        XCTAssertNotEqual(bitmap.colorAt(x: 5, y: 5), bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: url)
    }
}

private final class PreviewAssets: NSObject, WKURLSchemeHandler {
    private let folder: URL

    init(folder: URL) { self.folder = folder }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let mime: String
        switch url.path {
        case "/index.html": mime = "text/html"
        case "/style.css": mime = "text/css"
        case "/icon.svg": mime = "image/svg+xml"
        case "/app.js": mime = "text/javascript"
        default: return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        do {
            // 원본 JS의 접속 요청 없이, 원본 HTML과 CSS에 실제 안내를 얹는다.
            let data = url.path == "/app.js" ? Data() : try Data(contentsOf: folder.appendingPathComponent(url.lastPathComponent))
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8"))
            task.didReceive(data)
            task.didFinish()
        } catch {
            task.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
