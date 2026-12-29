// Bareum — 백업과 복원 창을 실제 저장 함수에 이어 시험한다. 파일 고르기 창은 띄우지 않고 자리를 건넨다.
import AppKit
import Security
import XCTest
@testable import CokacRemoteViewer

private final class PanelStore: RestoreStorage {
    let memory = MemoryAccessCodes()
    var readsFail = false
    var unreadable = Set<String>()
    var writesFail = false
    var locksOnFailure = false

    private func check(_ fails: Bool) throws { if fails { throw KeychainFailure(status: errSecNotAvailable) } }
    func get(_ server: Server) throws -> AccessCode? {
        try check(readsFail || unreadable.contains(server.accessAccount))
        return memory.get(server)
    }
    func put(_ value: AccessCode?, for server: Server) throws {
        if writesFail && locksOnFailure { readsFail = true }
        try check(writesFail)
        memory.put(value, for: server)
    }
    func hasJournal() -> Bool { memory.hasJournal() }
    func readJournal() throws -> Data? { try check(readsFail); return memory.readJournal() }
    func putJournal(_ data: Data?) { memory.putJournal(data) }
}

final class BackupPanelTests: XCTestCase {
    private let a = Server(name: "A", address: "https://a.example/")
    private let b = Server(name: "B", address: "https://b.example/", kind: .windows)
    private let c = Server(name: "C", address: "https://c.example/")
    private let password = "correct horse"
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("test.bareumbackup") }
    private var codes: PanelStore!
    private var viewer: ViewerController!

    override func setUpWithError() throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        codes = PanelStore()
        viewer = makeViewer()
    }

    override func tearDown() {
        XCTAssertFalse(viewer.window.isVisible, "시험이 창을 화면에 올렸다")
        viewer = nil
    }

    private func makeViewer() -> ViewerController {
        ViewerController(codes: codes, store: ServerStore(file: folder.appendingPathComponent("servers.json")),
                         capture: KeyCapture(simulated: true), dataStore: .nonPersistent(), isThisMac: { _ in false })
    }

    private func until(line: UInt = #line, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(10)
        while !condition() {
            if Date() > end { return XCTFail("조건 대기 시간 초과", line: line) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private func enabled(_ action: Selector) -> Bool {
        viewer.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
    }
    private let backUp = #selector(ViewerController.backUpServers(_:))
    private let restore = #selector(ViewerController.restoreServers(_:))

    private func write(_ rows: [(Server, String?)]) throws {
        let memory = MemoryAccessCodes()
        for (server, code) in rows { memory.put(code.map { AccessCode($0) }, for: server) }
        try AccessBackup(servers: rows.map(\.0), codes: memory).seal(password: password).write(to: file)
    }

    private func openRestore(_ password: String? = nil) throws -> RestoreSheet {
        // 숨은 창에 시트를 붙이면 AppKit 이 그 창을 화면에 올린다. 붙이지 않고 단추만 누른다.
        var shown: TransferSheet?
        viewer.restoreBackup(choose: { _, done in done(self.file) }, present: { shown = $0 })
        let sheet = try XCTUnwrap(shown as? RestoreSheet)
        sheet.password.stringValue = password ?? self.password
        sheet.proceed(nil)
        XCTAssertFalse(sheet.action.isEnabled || sheet.cancelButton.isEnabled)
        until { !sheet.busy }
        return sheet
    }

    func testMenuPlaceAndWhenItIsOff() throws {
        let previous = NSApp.mainMenu
        defer { NSApp.mainMenu = previous }
        AppDelegate(viewer: viewer).buildMenu(viewer)
        let menu = try XCTUnwrap(NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.title == Strings.connect })
        XCTAssertEqual(menu.items.suffix(4).map(\.title), [Strings.deleteSelected, "", Strings.backUpMenu, Strings.restoreMenu])
        XCTAssertTrue(menu.items.suffix(2).allSatisfy { $0.target === viewer })

        XCTAssertFalse(enabled(backUp), "담을 서버가 없다")
        XCTAssertTrue(enabled(restore))
        try viewer.store.save(a)
        XCTAssertTrue(enabled(backUp))

        func off(line: UInt = #line) { XCTAssertFalse(enabled(backUp) || enabled(restore), line: line) }
        viewer.cleaningAccess = true
        off()
        viewer.cleaningAccess = false
        viewer.decidingOpen = true
        off()
        viewer.decidingOpen = false
        viewer.store.restoreState.status = .blocked
        off()
        viewer.store.restoreState.status = .clean

        let host = try FakeHost()
        defer { host.stop() }
        viewer.connect(text: host.origin.absoluteString)
        off()
        viewer.showList()
        off()
        viewer.disconnect()
        XCTAssertFalse(viewer.leaving.isEmpty)
        off()
        until { self.viewer.leaving.isEmpty }
        XCTAssertTrue(enabled(backUp) && enabled(restore))
    }

    func testBackupChecksPasswordThenSavesAndClears() throws {
        let code = UUID().uuidString
        try viewer.store.save(a)
        try viewer.store.save(b)
        codes.memory.put(AccessCode(code), for: a)
        var asked = 0
        var target: URL? = nil
        var shown: TransferSheet?
        viewer.backUp(choose: { _, done in asked += 1; done(target) }, present: { shown = $0 })
        let sheet = try XCTUnwrap(shown as? BackupSheet)
        XCTAssertEqual(sheet.detail.stringValue, Strings.backupDetail(servers: 2, codes: 1))
        XCTAssertFalse(sheet.missing.isHidden)
        XCTAssertEqual(sheet.missing.stringValue, Strings.backupMissing(["B"]))

        sheet.password.stringValue = "123456789"
        sheet.confirmation.stringValue = "123456789"
        sheet.proceed(nil)
        XCTAssertEqual(sheet.errorLabel.stringValue, Strings.backupShortPassword)
        sheet.password.stringValue = password
        sheet.proceed(nil)
        XCTAssertEqual(sheet.errorLabel.stringValue, Strings.backupPasswordMismatch)
        XCTAssertEqual(asked, 0)

        // 자리를 고르다 취소하면 적은 암호를 그대로 두고 돌아온다.
        sheet.confirmation.stringValue = password
        sheet.proceed(nil)
        XCTAssertEqual(asked, 1)
        XCTAssertTrue(sheet.errorLabel.isHidden && !sheet.busy)
        XCTAssertEqual(sheet.password.stringValue, password)

        // 쓰지 못하면 창이 남아 다른 자리를 고를 수 있다.
        let blocker = folder.appendingPathComponent("file")
        try Data().write(to: blocker)
        target = blocker.appendingPathComponent("inside.bareumbackup")
        sheet.proceed(nil)
        until { !sheet.busy }
        XCTAssertTrue(sheet.errorLabel.stringValue.hasPrefix(Strings.backupFailed))
        XCTAssertFalse(sheet.finished)

        target = file
        sheet.proceed(nil)
        XCTAssertTrue(sheet.busy)
        sheet.cancel(nil)
        XCTAssertFalse(sheet.finished, "쓰는 동안에는 닫지 않는다")
        until { sheet.finished }
        XCTAssertEqual(sheet.password.stringValue + sheet.confirmation.stringValue, "")
        let saved = try AccessBackup.open(Data(contentsOf: file), password: password)
        XCTAssertEqual(saved.codeCount, 1)
        XCTAssertEqual(saved.missingNames, ["B"])

        Log.flush()
        let log = try String(contentsOf: Log.url, encoding: .utf8)
        XCTAssertTrue(log.contains("backup saved servers=2 codes=1"))
        for secret in [code, password, folder.lastPathComponent] { XCTAssertFalse(log.contains(secret)) }
    }

    func testBackupStopsWhenACodeCannotBeRead() throws {
        try viewer.store.save(a)
        codes.readsFail = true
        viewer.backUp(choose: { _, _ in }, present: { _ in XCTFail("창을 열면 안 된다") })
        XCTAssertEqual(viewer.list.message, Strings.keychainError(errSecNotAvailable))
    }

    func testRestoreExplainsFilesItCannotOpen() throws {
        try write([(a, "one")])
        let good = try Data(contentsOf: file)
        let newer = Data(String(decoding: good, as: UTF8.self).replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8)
        for (data, typed, expected) in [(good, "wrong password", Strings.backupDamaged), (good, "", Strings.backupDamaged),
                                        (Data("{}".utf8), password, Strings.backupWrongFile), (newer, password, Strings.backupNewer)] {
            try data.write(to: file)
            let sheet = try openRestore(typed)
            XCTAssertEqual(sheet.errorLabel.stringValue, expected)
            XCTAssertTrue(sheet.action.isEnabled)
            XCTAssertTrue(viewer.store.servers.isEmpty)
            sheet.cancel(nil)
            XCTAssertTrue(sheet.finished)
            XCTAssertEqual(sheet.password.stringValue, "")
        }
    }

    func testCancelledOrInterruptedFileChoiceOpensNothing() throws {
        let never: (TransferSheet) -> Void = { _ in XCTFail("창을 열면 안 된다") }
        viewer.restoreBackup(choose: { _, done in done(nil) }, present: never)
        // 파일을 고르는 사이 다른 일이 시작됐으면 열지 않는다.
        viewer.restoreBackup(choose: { _, done in self.viewer.decidingOpen = true; done(self.file) }, present: never)
    }

    func testRestoreShowsWhatChangesAndKeepsDifferentCodesUnlessAsked() throws {
        try write([(a, "one"), (b, "two"), (c, "three")])
        for replace in [false, true] {
            for server in viewer.store.servers { try viewer.store.remove(id: server.id) }
            try viewer.store.save(a)
            try viewer.store.save(b)
            codes.memory.put(nil, for: a)
            codes.memory.put(AccessCode("mine"), for: b)
            let sheet = try openRestore()
            XCTAssertEqual(sheet.title.stringValue, Strings.restoreConfirm)
            XCTAssertEqual(sheet.detail.stringValue, Strings.restoreDetail(additions: 1, fills: 1))
            XCTAssertTrue(sheet.password.isHiddenOrHasHiddenAncestor && sheet.password.stringValue.isEmpty)
            XCTAssertFalse(sheet.replace.isHidden)
            XCTAssertEqual(sheet.replace.title, Strings.restoreConflicts(1))
            XCTAssertEqual(sheet.replace.state, .off)
            if replace { sheet.replace.performClick(nil) }
            sheet.proceed(nil)
            XCTAssertTrue(sheet.finished)
            XCTAssertEqual(viewer.store.servers.map(\.name), ["A", "B", "C"])
            XCTAssertEqual(viewer.store.servers.map { codes.memory.get($0)?.code }, ["one", replace ? "two" : "mine", "three"])
        }

        // 남은 것이 다른 코드뿐이면 체크해야 누를 수 있고, 같으면 할 일이 없다.
        codes.memory.put(AccessCode("mine"), for: b)
        var sheet = try openRestore()
        XCTAssertEqual(sheet.detail.stringValue, Strings.restoreNothing)
        XCTAssertFalse(sheet.action.isEnabled)
        sheet.replace.performClick(nil)
        XCTAssertTrue(sheet.action.isEnabled)
        sheet.proceed(nil)
        XCTAssertTrue(sheet.finished)
        sheet = try openRestore()
        XCTAssertTrue(sheet.replace.isHidden)
        XCTAssertFalse(sheet.action.isEnabled)
    }

    func testUnreadableChoicesAreIndependentAndInitiallyOff() throws {
        try write([(a, "one"), (b, "two")])
        for server in [a,b] {
            try viewer.store.save(server)
            codes.memory.put(AccessCode("old"), for: server)
            codes.unreadable.insert(server.accessAccount)
        }
        let sheet = try openRestore()
        XCTAssertFalse(sheet.window.isVisible)
        XCTAssertTrue(sheet.replace.isHidden)
        XCTAssertFalse(sheet.action.isEnabled)
        let first = try XCTUnwrap(sheet.unreadableChoices[a.id])
        let second = try XCTUnwrap(sheet.unreadableChoices[b.id])
        XCTAssertEqual(first.state, .off)
        XCTAssertEqual(second.state, .off)
        XCTAssertTrue(first.title.contains(a.name) && first.title.contains("a.example"))
        XCTAssertTrue(second.title.contains(b.name) && second.title.contains("b.example"))
        first.performClick(nil)
        XCTAssertTrue(sheet.action.isEnabled)
        sheet.proceed(nil)
        XCTAssertTrue(sheet.finished)
        XCTAssertTrue(try codes.get(XCTUnwrap(viewer.store.server(id: a.id))) == AccessCode("one"))
        XCTAssertEqual(viewer.store.server(id: b.id), b)
        XCTAssertTrue(codes.memory.get(b) == AccessCode("old"))
    }

    func testUnreadableChoicesShowDistinctOriginsAndScrollFromFirstRow() throws {
        var rows = [Server(name: "Same", address: "https://same.example/"),
                    Server(name: "Same", address: "http://same.example/")]
        rows += (0..<12).map { Server(name: String(repeating: "A", count: 120), address: "https://s\($0).example/") }
        for row in rows {
            try viewer.store.save(row)
            codes.unreadable.insert(row.accessAccount)
        }
        try write(rows.map { ($0, "sample") })
        let sheet = try openRestore()
        let first = try XCTUnwrap(sheet.unreadableChoices[rows[0].id])
        let second = try XCTUnwrap(sheet.unreadableChoices[rows[1].id])
        XCTAssertNotEqual(first.title, second.title)
        XCTAssertFalse(first.isHiddenOrHasHiddenAncestor)
        XCTAssertFalse(first.visibleRect.isEmpty)
        XCTAssertLessThan(sheet.window.contentView?.frame.height ?? .infinity, 460)
        XCTAssertEqual(sheet.window.contentView?.frame.width, TransferSheet.width + 40)
    }

    func testRestoreFailuresSayWhatIsLeft() throws {
        try write([(a, "one"), (c, "three")])
        try viewer.store.save(a)
        var sheet = try openRestore()
        // 확인하는 사이 고정을 바꾸면 다시 대조하고, 다시 누르면 된다.
        try viewer.store.setPinned(true, id: a.id)
        sheet.proceed(nil)
        XCTAssertEqual(sheet.errorLabel.stringValue, Strings.restoreFailed)
        XCTAssertEqual(viewer.store.servers.count, 1)
        XCTAssertTrue(sheet.action.isEnabled)
        sheet.proceed(nil)
        XCTAssertTrue(sheet.finished)
        XCTAssertEqual(viewer.store.servers.count, 2)

        // 쓰기만 막히면 되돌리고, 되돌리기까지 막히면 다시 누르지 못한다.
        for locks in [false, true] {
            codes.readsFail = false
            codes.writesFail = false
            for server in viewer.store.servers {
                try viewer.store.remove(id: server.id)
                codes.memory.put(nil, for: server)
            }
            sheet = try openRestore()
            codes.writesFail = true
            codes.locksOnFailure = locks
            sheet.proceed(nil)
            XCTAssertEqual(viewer.store.restoreState.status, locks ? .blocked : .undone)
            XCTAssertEqual(sheet.errorLabel.stringValue, locks ? Strings.restoreUnfinished : Strings.restoreFailed)
            XCTAssertEqual(sheet.action.isEnabled, !locks)
            if !locks { XCTAssertTrue(viewer.store.servers.isEmpty) }
            sheet.cancel(nil)
            XCTAssertTrue(sheet.finished)
        }
        XCTAssertFalse(enabled(backUp) || enabled(restore))
    }

    func testNextLaunchTellsAboutAnUnfinishedRestore() throws {
        try viewer.store.save(a)
        codes.memory.put(AccessCode("written"), for: a)
        let journal = RestoreJournal(changes: [.init(server: a, added: false, before: AccessCode("before"), code: "written")])
        codes.memory.putJournal(try JSONEncoder().encode(journal))
        codes.readsFail = true
        viewer = makeViewer()
        XCTAssertEqual(viewer.list.message, Strings.restoreUnfinished)
        XCTAssertFalse(enabled(backUp) || enabled(restore))
        // 막힌 서버를 고치려 해도 같은 까닭을 말한다.
        XCTAssertThrowsError(try viewer.store.save(a)) { XCTAssertEqual($0.localizedDescription, Strings.restoreUnfinished) }

        codes.readsFail = false
        viewer = makeViewer()
        XCTAssertEqual(viewer.list.message, Strings.restoreUndone)
        XCTAssertEqual(codes.memory.get(a)?.code, "before")
        XCTAssertTrue(enabled(backUp) && enabled(restore))
        viewer = makeViewer()
        XCTAssertNil(viewer.list.message)
    }

    func testWordsAndFileName() {
        XCTAssertTrue(Strings.backupDetail(servers: 1, codes: 2, korean: false).hasPrefix("Includes 1 server and 2 access codes."))
        XCTAssertTrue(Strings.backupDetail(servers: 3, codes: 1, korean: true).hasPrefix("서버 3개와 접속 코드 1개를 담습니다."))
        XCTAssertTrue(Strings.restoreDetail(additions: 1, fills: 2, korean: false).contains("Adds 1 new server and"))
        XCTAssertTrue(Strings.restoreDetail(additions: 1, fills: 2, korean: true).contains("이미 있는 서버 2개의"))
        XCTAssertEqual(Strings.restoreConflicts(1, korean: false), "Also replace different access codes on 1 server")
        XCTAssertEqual(Strings.backupMissing(["A", "B"], korean: false), "No saved access code: A, B")
        XCTAssertTrue(BackupSheet.fileName(on: Date()).hasSuffix(".bareumbackup"))
    }

    /// SHOTS_DIR 이 있으면 두 창을 PNG 로 남긴다. 창을 화면에 올리지 않는다.
    func testSheetsStaySmallWithManyLongNames() throws {
        var rows = (0..<60).map { (Server(name: "아주 긴 서버 이름 \($0)", address: "https://s\($0).example/"), String?.none) }
        rows.append((a, "one"))
        try write(rows)
        let saved = try AccessBackup.open(Data(contentsOf: file), password: password)
        let backup = BackupSheet(saved) { _, _ in }
        backup.show(Strings.backupPasswordMismatch)
        XCTAssertEqual(backup.window.contentView?.frame.width, TransferSheet.width + 40)
        XCTAssertLessThan(backup.window.contentView?.frame.height ?? .infinity, 420)
        try viewer.store.save(a)
        codes.memory.put(AccessCode("mine"), for: a)
        let compared = try openRestore()
        XCTAssertLessThan(compared.window.contentView?.frame.height ?? .infinity, 300)
        guard let path = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        for (sheet, name) in [(backup, "backup"), (RestoreSheet(viewer.restore!, file: file), "restore-password"),
                              (compared, "restore")] as [(TransferSheet, String)] {
            let view = try XCTUnwrap(sheet.window.contentView)
            sheet.window.appearance = NSAppearance(named: .aqua)
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.white.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: path).appendingPathComponent("sheet-\(name).png"))
        }
    }
}
