import AppKit
import XCTest
@testable import CokacRemoteViewer

/// 서버 목록 · 수정 창 · 도구 막대. 창을 화면에 올리지 않는다.
final class ScreenTests: XCTestCase {
    private let servers = [
        Server(name: "작업실 Mac", address: "https://studio.example.ts.net:7443/", pinned: true),
        Server(name: "거실 Mac mini", address: "http://192.0.2.7:7444/"),
        Server(name: "작은 Windows 노트북", address: "https://tiny-laptop.example.ts.net:7443/", kind: .windows),
    ]

    override func setUp() { _ = NSApplication.shared }

    private func list(_ servers: [Server], recent: [String] = []) -> (ServerListView, NSWindow) {
        let view = ServerListView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.show(servers: servers, recent: recent)
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    private func press(_ keyCode: UInt16, _ characters: String, on view: NSView, repeats: Bool = false) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                     context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                     isARepeat: repeats, keyCode: keyCode)!
        view.keyDown(with: event)
    }

    func testKeyboardAlone() {
        let (view, window) = list(servers, recent: ["https://old.example.ts.net:7443/"])
        var did: [String] = []
        view.onConnect = { did.append("연결 \($0.name)") }
        view.onConnectText = { did.append("연결 \($0)") }
        view.onDelete = { did.append("지우기 \($0.name)") }
        view.onDeleteRecent = { did.append("지우기 \($0)") }
        window.makeFirstResponder(view.preferredFocus)
        XCTAssertTrue(window.firstResponder === view.table)
        XCTAssertEqual(view.selectedServer?.name, "작업실 Mac", "처음부터 첫 서버가 골라져 있다")
        let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
        press(36, "\r", on: view.table)
        press(125, down, on: view.table)
        press(51, "\u{7f}", on: view.table)
        press(36, "\r", on: view.table, repeats: true)
        press(125, down, on: view.table)
        press(125, down, on: view.table) // 「최근 접속」 제목 줄은 건너뛴다.
        press(76, "\u{3}", on: view.table)
        press(117, String(UnicodeScalar(NSDeleteFunctionKey)!), on: view.table)
        XCTAssertEqual(did, ["연결 작업실 Mac", "지우기 거실 Mac mini", "연결 https://old.example.ts.net:7443/",
                             "지우기 https://old.example.ts.net:7443/"])
    }

    func testSelectionFollowsTheServerAndSurvivesDeletion() {
        let (view, _) = list(servers)
        view.table.selectRowIndexes([2], byExtendingSelection: false)
        view.show(servers: [servers[1], servers[0], servers[2]], recent: [])
        XCTAssertEqual(view.selectedServer?.name, "거실 Mac mini")
        view.show(servers: [servers[0], servers[2]], recent: [])
        XCTAssertEqual(view.selectedServer?.name, "작업실 Mac")
        view.show(servers: [], recent: [])
        XCTAssertFalse(view.hasSelection)
        XCTAssertTrue(view.preferredFocus === view.addressField)
    }

    func testRowControlsHaveVoiceOverNames() {
        let (view, _) = list(servers, recent: ["https://old.example.ts.net:7443/"])
        func labels(_ row: Int) -> [String] {
            let cell = view.table.view(atColumn: 0, row: row, makeIfNecessary: true)!
            func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
            return [cell.accessibilityLabel() ?? ""] + buttons(cell).map { $0.accessibilityLabel() ?? "" }
        }
        let savedName = "작업실 Mac"
        let recentName = "old.example.ts.net:7443"
        XCTAssertEqual(labels(1), ["\(savedName), studio.example.ts.net:7443, Mac, \(Strings.pinned)",
                                   Strings.connectTo(savedName), Strings.serverAction(savedName, Strings.edit),
                                   Strings.moreFor(savedName)])
        XCTAssertEqual(labels(5), ["\(recentName), \(Strings.recent)", Strings.connectTo(recentName),
                                   Strings.serverAction(recentName, Strings.add), Strings.moreFor(recentName)])
        XCTAssertEqual(view.menuItems(for: .server(servers[0])).map(\.title),
                       [Strings.connect, Strings.editActionMenu, Strings.unpin, "", Strings.removeMenu])
        XCTAssertEqual(view.table.accessibilityLabel(), Strings.servers)
    }

    func testDeleteAlertDoesNotDeleteOnReturn() {
        let alert = ViewerController.deleteAlert(for: servers[0])
        XCTAssertEqual(alert.buttons.map(\.title), [Strings.remove, Strings.cancel])
        XCTAssertEqual(alert.buttons.map(\.keyEquivalent), ["", "\r"])
    }

    func testEditor() {
        let editor = ServerEditor(server: nil)
        var saved: Server?
        editor.onSave = { saved = $0 }
        editor.addressField.stringValue = "여기 저기"
        editor.save(nil)
        XCTAssertNil(saved)
        XCTAssertFalse(editor.errorLabel.isHiddenOrHasHiddenAncestor)
        XCTAssertFalse(editor.errorLabel.stringValue.isEmpty)

        editor.addressField.stringValue = "http://192.0.2.7:7444/t/SECRET"
        editor.kindControl.selectedSegment = 1
        editor.kindChanged(nil)
        editor.save(nil)
        XCTAssertEqual(saved?.name, "192.0.2.7")
        XCTAssertEqual(saved?.address, "http://192.0.2.7:7444/")
        XCTAssertEqual(saved?.languageKey, .lang1)

        let edit = ServerEditor(server: servers[0])
        edit.onSave = { saved = $0 }
        edit.languagePopup.selectItem(withTitle: LanguageKey.controlSpace.label)
        edit.save(nil)
        XCTAssertEqual(saved?.id, servers[0].id)
        XCTAssertEqual(saved?.languageKey, .controlSpace)
        XCTAssertEqual(saved?.pinned, true)
    }

    func testToolbarNamesAnUnsavedServer() {
        let toolbar = RemoteToolbar()
        toolbar.show(servers: servers, current: servers[1].address, name: "거실 Mac mini")
        XCTAssertEqual(toolbar.servers.itemTitles, servers.map(\.name))
        XCTAssertEqual(toolbar.servers.titleOfSelectedItem, "거실 Mac mini")
        var picked: String?
        toolbar.onPick = { picked = $0.name }
        toolbar.servers.menu!.performActionForItem(at: 2)
        XCTAssertEqual(picked, "작은 Windows 노트북")
        toolbar.show(servers: servers, current: "https://old.example/", name: "old.example")
        XCTAssertEqual(toolbar.servers.titleOfSelectedItem, "old.example")
    }

    /// 목록의 너비 제한이 창 크기를 정해 버리지 않는다.
    func testListDoesNotShrinkTheWindow() {
        let (view, window) = list(servers)
        for width in [1600, 900, 640] as [CGFloat] {
            window.setContentSize(NSSize(width: width, height: 600))
            window.layoutIfNeeded()
            XCTAssertEqual(view.frame.width, width)
        }
    }

    func testLongNameDoesNotWidenTheConnectingScreen() {
        let view = ConnectingView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.autoresizingMask = [.width, .height]
        window.contentView!.addSubview(view)
        view.show(name: String(repeating: "아주 긴 이름 ", count: 30))
        window.setContentSize(NSSize(width: 640, height: 420))
        window.layoutIfNeeded()
        XCTAssertEqual(view.frame.width, 640)
    }

    // MARK: - 그림으로 남기기

    /// `SHOTS_DIR=<폴더> swift test --filter ScreenTests/testDrawScreens` 로 PNG 를 만든다.
    func testDrawScreens() throws {
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { throw XCTSkip("SHOTS_DIR 이 없다") }
        let folder = URL(fileURLWithPath: path)
        let recent = ["https://old-imac.example.ts.net:7443/", "http://192.0.2.31:7444/"]
        for (suffix, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let look = NSAppearance(named: name)!
            func shoot(_ window: NSWindow, _ file: String, frame: Bool = false) throws {
                window.appearance = look
                let view = frame ? window.contentView!.superview! : window.contentView!
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                look.performAsCurrentDrawingAppearance {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                    NSColor.windowBackgroundColor.setFill()
                    view.bounds.fill()
                    NSGraphicsContext.restoreGraphicsState()
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                }
                try bitmap.representation(using: .png, properties: [:])!
                    .write(to: folder.appendingPathComponent("\(file)-\(suffix).png"))
            }

            let preview = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                                   styleMask: [.borderless], backing: .buffered, defer: false)
            preview.contentView = BareumClickShield(frame: preview.contentView!.bounds)
            try shoot(preview, "open")

            let (full, fullWindow) = list(servers, recent: recent)
            _ = full.preferredFocus
            try shoot(fullWindow, "list")
            full.showMessage("작업실 Mac: 응답이 없습니다. 그 컴퓨터가 켜져 있는지, Tailscale 이 연결되어 있는지 확인해 주세요.", retry: {})
            full.showOpenConnection("거실 Mac mini")
            try shoot(fullWindow, "list-messages")
            let (_, emptyWindow) = list([])
            try shoot(emptyWindow, "list-empty")
            let long = Server(name: String(repeating: "아주 긴 이름 ", count: 12),
                              address: "https://\(String(repeating: "long-", count: 24))host.example.ts.net:7443/", pinned: true)
            let (narrow, narrowWindow) = list([long] + servers)
            narrowWindow.setContentSize(NSSize(width: 640, height: 420))
            _ = narrow.preferredFocus
            try shoot(narrowWindow, "list-narrow")

            try shoot(ServerEditor(server: servers[2]).window, "editor")
            let wrong = ServerEditor(server: nil)
            wrong.addressField.stringValue = "주소 아님"
            wrong.save(nil)
            try shoot(wrong.window, "editor-error")
            let alert = ViewerController.deleteAlert(for: servers[0])
            alert.layout()
            try shoot(alert.window, "delete")

            let store = ServerStore(file: FileManager.default.temporaryDirectory
                .appendingPathComponent("shots-\(UUID().uuidString)/servers.json"))
            for server in servers { try store.save(server) }
            let host = try FakeHost()
            defer { host.stop() }
            let viewer = ViewerController(store: store, capture: KeyCapture(simulated: true), dataStore: .nonPersistent(),
                                          isThisMac: { _ in false })
            viewer.window.setContentSize(NSSize(width: 1000, height: 560))
            viewer.connect(server: Server(name: "작업실 Mac", address: host.origin.absoluteString))
            try shoot(viewer.window, "connecting", frame: true)
            let end = Date().addingTimeInterval(10)
            while viewer.current?.loginShowing != true, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            XCTAssertEqual(viewer.current?.loginShowing, true)
            XCTAssertEqual(viewer.window.subtitle, "")
            try shoot(viewer.window, "toolbar", frame: true)
            viewer.disconnect()
            while !viewer.leaving.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
    }
}

extension ScreenTests {
    func testAddressLinkIsLeftIntactUntilEditingEnds() throws {
        let editor = ServerEditor(server: servers[0])
        let field = editor.addressField
        let origin = servers[0].address
        let code = String(repeating: "ab01234f", count: 4)
        editor.access.load(AccessCode("previous"), origin: origin)
        field.stringValue = origin + "t/"
        field.selectText(nil)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.setSelectedRange(NSRange(location: input.string.utf16.count, length: 0))
        for (index, character) in code.enumerated() {
            input.insertText(String(character), replacementRange: input.selectedRange())
            XCTAssertEqual(input.string, origin + "t/" + code.prefix(index + 1))
            XCTAssertEqual(try editor.access.change(at: origin), .keep)
        }
        XCTAssertTrue(editor.window.makeFirstResponder(editor.nameField))
        XCTAssertEqual(field.stringValue, origin)
        XCTAssertEqual(try editor.access.change(at: origin), .replace(code))
    }

    func testKeyLinkShowsDifferentAddressAndCanStillBeSaved() throws {
        let editor = ServerEditor(server: servers[0])
        let access = editor.access
        let origin = servers[0].address
        access.load(nil, origin: origin)
        access.hidden.stringValue = "https://other.example:444/t/" + FakeHost.code
        access.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: access.hidden))
        XCTAssertEqual(access.hint.stringValue, Strings.accessLinkAddressMismatch("https://other.example:444/"))
        XCTAssertFalse(access.hint.stringValue.contains(FakeHost.code))
        XCTAssertEqual(try access.change(at: origin), .replace(FakeHost.code))
        access.addressChanged("https://other.example:444/")
        XCTAssertEqual(access.hint.stringValue, Strings.importedAccess("other.example:444"))
    }

    func testAccessFieldHidesValueAndSplitsPastedLink() throws {
        let sample = UUID().uuidString
        let editor = ServerEditor(server: servers[0])
        let access = editor.access
        access.load(AccessCode(sample, rejected: true))
        XCTAssertTrue(access.hint.stringValue == Strings.accessRejected)
        XCTAssertFalse((access.hidden.accessibilityValue() ?? "").contains(sample))
        XCTAssertTrue(access.visible.stringValue.isEmpty)
        access.toggle()
        XCTAssertTrue(access.visible.stringValue == sample)
        access.toggle()
        XCTAssertTrue(access.visible.stringValue.isEmpty)
        access.hidden.stringValue = "https://other.example:444/t/" + FakeHost.code
        access.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: access.hidden))
        access.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: access.hidden))
        XCTAssertTrue(access.hidden.stringValue == FakeHost.code)
        XCTAssertTrue(access.hint.stringValue.contains("other.example:444"))
        XCTAssertFalse(access.hint.stringValue.contains(FakeHost.code))
        XCTAssertTrue(try access.change() == .replace(FakeHost.code))
        access.clear()
        XCTAssertTrue(try access.change() == .clear)
        XCTAssertTrue(access.hidden.stringValue.isEmpty)
        Log.flush()
        XCTAssertFalse(try String(contentsOf: Log.url).contains(sample))
    }
}
