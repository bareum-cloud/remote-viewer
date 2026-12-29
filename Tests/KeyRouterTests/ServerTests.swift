import XCTest
@testable import CokacRemoteViewer

final class HostAddressTests: XCTestCase {
    private func origin(_ text: String) -> String? { HostAddress.parse(text)?.originText }

    func testSchemeAndPort() {
        XCTAssertEqual(origin("my-mac.example.ts.net"), "https://my-mac.example.ts.net:7443/")
        XCTAssertEqual(origin("My-Mac.example.ts.net:9000"), "https://my-mac.example.ts.net:9000/")
        XCTAssertEqual(origin("192.0.2.7:7444"), "http://192.0.2.7:7444/")
        XCTAssertEqual(origin("192.0.2.7:7443"), "https://192.0.2.7:7443/")
        // 스킴을 적었으면 적은 대로 연다.
        XCTAssertEqual(origin("https://my-mac.example.ts.net"), "https://my-mac.example.ts.net/")
        XCTAssertEqual(origin("https://my-mac.example.ts.net:443"), "https://my-mac.example.ts.net/")
        XCTAssertEqual(origin("http://192.0.2.7"), "http://192.0.2.7/")
        XCTAssertEqual(origin("https://192.0.2.7:7444"), "https://192.0.2.7:7444/")
        XCTAssertEqual(origin("  my-mac:7443/  "), "https://my-mac:7443/")
        XCTAssertEqual(origin("2001:db8::7"), "https://[2001:db8::7]:7443/")
        XCTAssertEqual(origin("[2001:db8::7]:7444"), "http://[2001:db8::7]:7444/")
        for bad in ["", "   ", "ftp://my-mac", "file:///etc/hosts", "https://", "my-mac:0", "my-mac:70000", "두 낱말 주소"] {
            XCTAssertNil(origin(bad), bad)
        }
    }

    func testCodeIsSplitFromTheAddress() {
        for text in ["http://192.0.2.7:7444/t/SECRET", "http://192.0.2.7:7444/T/SECRET", "192.0.2.7:7444/t/SECRET",
                     "http://192.0.2.7:7444/t/SECRET/", "http://192.0.2.7:7444/?token=SECRET",
                     "http://192.0.2.7:7444/x?a=1&Token=SECRET#frag", "http://user:pw@192.0.2.7:7444/t/SECRET"] {
            let address = HostAddress.parse(text)
            XCTAssertEqual(address?.code, "SECRET", text)
            XCTAssertEqual(address?.originText, "http://192.0.2.7:7444/", text)
        }
        XCTAssertNil(HostAddress.parse("http://192.0.2.7:7444/")?.code)
        XCTAssertNil(HostAddress.parse("http://192.0.2.7:7444/t/")?.code)
    }

    func testSharedLoginHelpAddresses() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ViewerHelpAddresses.json")
        let examples = try JSONDecoder().decode([[String?]].self, from: Data(contentsOf: fixture))
        for example in examples {
            let text = try XCTUnwrap(example[0])
            XCTAssertEqual(HostAddress.parse(text)?.originText, example[2], text)
            XCTAssertEqual(HostAddress.parse(text)?.code, example[1], text)
        }
    }

    func testRecognizesOnlyCompleteGeneratedLinkCodes() {
        let origin = "https://example.org/"
        for bad in ["A", "AB4C9", "AB4C900", "AB4C9U", "AB4C9I", "AB4%2FC90",
                    "AB4C90/extra", "/AB4C90", "AB4C90%20", String(repeating: "a", count: 31),
                    String(repeating: "g", count: 32)] {
            let path = HostAddress.parse(origin + "t/" + bad)
            XCTAssertEqual(path?.originText, origin)
            XCTAssertNil(path?.code, bad)
        }
        for bad in ["A", "AB4C9U", "AB4C90%20"] {
            XCTAssertNil(HostAddress.parse(origin + "?token=" + bad)?.code)
        }
        let legacy = String(repeating: "ab01234f", count: 4)
        XCTAssertEqual(HostAddress.parse(origin + "t/" + legacy)?.code, legacy)
    }

    func testRefusesThisMac() {
        let names: Set<String> = ["my-mac", "my-mac.local"]
        let local: Set<String> = ["127.0.0.1", "192.0.2.10", "100.64.0.1", "fe80::1"]
        let table = ["tail-name.example.ts.net": ["100.64.0.1"], "other.example.ts.net": ["100.64.0.2"]]
        func refused(_ host: String) -> Bool {
            ThisMac.isSelf(host, names: names, local: local, resolve: { table[$0] ?? [$0] })
        }
        for host in ["localhost", "LOCALHOST", "a.localhost", "My-Mac", "my-mac.local.", "127.0.0.1", "127.8.8.8", "::1",
                     "0.0.0.0", "192.0.2.10", "100.64.0.1", "tail-name.example.ts.net", "fe80::1"] {
            XCTAssertTrue(refused(host), host)
        }
        for host in ["other.example.ts.net", "192.0.2.11", "100.64.0.2"] { XCTAssertFalse(refused(host), host) }
    }

    /// 실제 이 기계에서: 줄여 쓴 루프백과 이 기계의 이름 · 주소를 모두 알아본다. 밖으로 묻지 않는다.
    func testRefusesThisMacForReal() {
        for host in ["localhost", "127.0.0.1", "127.1", "0x7f000001", "2130706433", "::1", "::ffff:127.0.0.1", "0"] {
            XCTAssertTrue(ThisMac.isSelf(host), host)
        }
        XCTAssertTrue(ThisMac.isSelf(ProcessInfo.processInfo.hostName))
        XCTAssertFalse(ThisMac.isSelf("192.0.2.1"))
    }
}

final class ServerStoreTests: XCTestCase {
    private var folder: URL!
    private var file: URL { folder.appendingPathComponent("servers.json") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func mode() throws -> Int {
        try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as! Int
    }

    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

    func testAddEditPinDeleteSurviveReopening() throws {
        let store = ServerStore(file: file)
        var a = Server(name: "가", address: "https://a.example:7443/")
        let b = Server(name: "나", address: "https://b.example:7443/", kind: .windows)
        try store.save(a)
        try store.save(b)
        XCTAssertEqual(try mode(), 0o600)
        XCTAssertEqual(ServerStore(file: file).servers, [a, b])

        a.name = "다"
        a.languageKey = .controlSpace
        try store.save(a)
        try store.setPinned(true, id: b.id)
        XCTAssertEqual(ServerStore(file: file).servers.map(\.name), ["나", "다"])
        XCTAssertEqual(ServerStore(file: file).server(id: a.id)?.languageKey, .controlSpace)

        try store.setPinned(false, id: b.id)
        XCTAssertEqual(store.servers.map(\.name), ["다", "나"])
        try store.remove(id: a.id)
        XCTAssertEqual(ServerStore(file: file).servers.map(\.name), ["나"])
        XCTAssertEqual(try names(), ["servers.json"], "임시 파일이 남았다")
    }

    func testSameAddressIsRefused() throws {
        let store = ServerStore(file: file)
        try store.save(Server(name: "가", address: "https://a.example:7443/"))
        XCTAssertThrowsError(try store.save(Server(name: "나", address: "https://a.example:7443/")))
        XCTAssertEqual(store.servers.count, 1)
    }

    func testRecentHidesSavedAndForgetsDeleted() throws {
        let store = ServerStore(file: file)
        for n in 0..<12 { try store.addRecent("https://h\(n).example/") }
        XCTAssertEqual(store.recent.count, ServerStore.recentLimit)
        XCTAssertEqual(store.recent.first, "https://h11.example/")
        let saved = Server(name: "가", address: "https://h11.example/")
        try store.save(saved)
        XCTAssertFalse(store.recent.contains(saved.address))
        try store.remove(id: saved.id)
        XCTAssertFalse(store.recent.contains(saved.address), "지운 서버가 최근 접속으로 되살아났다")
        try store.removeRecent("https://h10.example/")
        XCTAssertEqual(ServerStore(file: file).recent.first, "https://h9.example/")
    }

    func testBrokenFileIsSetAside() throws {
        try Data("{ 깨짐".utf8).write(to: file)
        let store = ServerStore(file: file)
        XCTAssertTrue(store.servers.isEmpty)
        let aside = try XCTUnwrap(store.setAside)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(aside), encoding: .utf8), "{ 깨짐")
        try store.save(Server(name: "가", address: "https://a.example/"))
        XCTAssertEqual(try names(), [aside, "servers.json"].sorted())
    }

    /// 옮길 수도 없는 깨진 파일은 덮어쓰지 않는다.
    func testUnmovableBrokenFileIsNotOverwritten() throws {
        try Data("{ 깨짐".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let store = ServerStore(file: file)
        XCTAssertThrowsError(try store.save(Server(name: "가", address: "https://a.example/")))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "{ 깨짐")
    }

    /// 설치할 때 손으로 넣는 파일: 이름과 주소만 적어도 되고, 섞여 든 코드는 디스크에서도 지운다.
    func testHandWrittenFile() throws {
        let text = #"{"servers":[{"name":"가","address":"http://192.0.2.7:7444/t/SECRET"},"#
            + #"{"name":"나","address":"b.example","kind":"windows","pinned":true}]}"#
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let store = ServerStore(file: file)
        XCTAssertEqual(store.servers.map(\.name), ["나", "가"])
        XCTAssertEqual(store.servers.map(\.address), ["https://b.example:7443/", "http://192.0.2.7:7444/"])
        XCTAssertEqual(store.servers.map(\.languageKey), [.lang1, .auto])
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("SECRET"))
        XCTAssertEqual(try mode(), 0o600)
    }

    func testSavedImplicitPortsKeepTheirOriginalDestination() throws {
        try Data(#"{"formatVersion":1,"servers":[{"name":"Mac","address":"mac.example"}],"recent":["old.example","https://other.example"]}"#.utf8).write(to: file)
        for _ in 0..<2 {
            let store = ServerStore(file: file)
            XCTAssertEqual(store.servers.first?.address, "https://mac.example:7443/")
            XCTAssertEqual(store.recent, ["https://old.example:7443/", "https://other.example/"])
        }
        XCTAssertTrue(try String(contentsOf: file).contains("mac.example:7443"))
    }

    func testLegacyMappingOnceWithPrivateSanitizedBackup() throws {
        let keys = [LanguageKey.controlOptionSpace, .controlSpace, .lang1, .capsLock]
        let kinds = Server.Kind.allCases
        let rows = kinds.flatMap { kind in keys.map { key in
            ["name": "\(kind)-\(key)", "kind": kind.rawValue, "languageKey": key.rawValue,
             "address": "http://\(kind)-\(key.rawValue).example/t/EXAMPLE"]
        } }
        let raw = try JSONSerialization.data(withJSONObject: ["servers": rows, "recent": ["http://recent.example/?token=EXAMPLE"]])
        try raw.write(to: file)
        let first = ServerStore(file: file)
        XCTAssertEqual(first.servers.map(\.languageKey), [.auto, .controlSpace, .lang1, .capsLock] + keys)
        let backup = try XCTUnwrap(try names().first { $0.hasPrefix("servers.before-1.2-") })
        let backupURL = folder.appendingPathComponent(backup)
        let sanitized = try Data(contentsOf: backupURL)
        XCTAssertFalse(String(decoding: sanitized, as: UTF8.self).contains("EXAMPLE"))
        XCTAssertFalse(String(decoding: try Data(contentsOf: file), as: UTF8.self).contains("EXAMPLE"))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: backupURL.path)[.posixPermissions] as? Int, 0o600)
        let old = try JSONSerialization.jsonObject(with: sanitized) as? [String: Any]
        XCTAssertNil(old?["formatVersion"])
        XCTAssertEqual((old?["servers"] as? [[String: Any]])?.compactMap { $0["languageKey"] as? String },
                       (keys + keys).map(\.rawValue))
        var changed = try XCTUnwrap(first.servers.first)
        changed.languageKey = .controlOptionSpace
        try first.save(changed)
        let second = ServerStore(file: file)
        XCTAssertEqual(second.servers.map(\.languageKey), keys + keys)
        XCTAssertEqual(try names(), [backup, "servers.json"])
    }

    func testUnwritableBackupLeavesLegacyFileUnchanged() throws {
        let original = Data(#"{"servers":[{"name":"Mac","address":"mac.example","languageKey":"control-option-space"}]}"#.utf8)
        try original.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let store = ServerStore(file: file)
        XCTAssertEqual(store.servers.first?.languageKey, .controlOptionSpace)
        XCTAssertThrowsError(try store.save(XCTUnwrap(store.servers.first)))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testFailedSaveKeepsTheList() throws {
        let store = ServerStore(file: file)
        let a = Server(name: "가", address: "https://a.example/")
        try store.save(a)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        XCTAssertThrowsError(try store.remove(id: a.id))
        XCTAssertEqual(store.servers, [a])
    }
}
