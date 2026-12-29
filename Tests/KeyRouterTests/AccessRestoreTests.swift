import Security
import XCTest
@testable import CokacRemoteViewer

private final class RestoreFixture: RestoreStorage {
    var values: [String: AccessCode] = [:]
    var journal: Data?
    var changed: (() -> Void)?
    var failAt: Int?
    var writes = 0
    var locked = false
    var unreadable = Set<String>()
    var failJournal = false

    func get(_ server: Server) throws -> AccessCode? {
        if locked || unreadable.contains(server.accessAccount) { throw KeychainFailure(status: errSecNotAvailable) }
        return values[server.accessAccount]
    }

    func put(_ value: AccessCode?, for server: Server) throws {
        writes += 1
        if writes == failAt { throw KeychainFailure(status: errSecNotAvailable) }
        values[server.accessAccount] = value
        changed?()
    }

    func hasJournal() -> Bool { journal != nil }
    func readJournal() throws -> Data? {
        if locked { throw KeychainFailure(status: errSecNotAvailable) }
        return journal
    }
    func putJournal(_ data: Data?) throws {
        if failJournal { throw KeychainFailure(status: errSecNotAvailable) }
        journal = data
        changed?()
    }
}

final class AccessRestoreTests: XCTestCase {
    let a = Server(name: "A", address: "https://example.org/")
    let b = Server(name: "B", address: "https://other.example/", kind: .windows, pinned: true)
    var file: URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/servers.json") }
    let original = AccessCode("previous", rejected: true)

    private func backup(_ servers: [Server], code: String? = "restored") throws -> AccessBackup {
        let memory = MemoryAccessCodes()
        for server in servers { memory.put(code.map { AccessCode($0) }, for: server) }
        return try AccessBackup(servers: servers, codes: memory)
    }

    func testMergeTableAndRepeat() throws {
        var certain = original
        certain.definite = true
        var pending = AccessCode("previous")
        pending.pending = UUID()
        let normal = AccessCode("previous")
        let store = ServerStore(file: file)
        try store.save(a)
        var renamed = a
        renamed.name = "other"
        for old in [nil, certain, original, pending, normal] {
            for code in [nil, "previous", "restored"] {
                for overwrite in [false, true] {
                    let codes = RestoreFixture()
                    codes.values[a.accessAccount] = old
                    let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
                    let data = try backup([renamed], code: code)
                    let plan = try restore.preview(data)
                    let different = code != nil && code != old?.code
                    let fill = different && (old == nil || old == certain)
                    XCTAssertEqual(plan.fills, fill ? 1 : 0)
                    XCTAssertEqual(plan.conflicts, different && !fill ? 1 : 0)
                    try restore.apply(plan, replaceDifferent: overwrite)
                    XCTAssertEqual(store.servers, [a])
                    let expected = fill || (different && overwrite) ? code.map { AccessCode($0) } : old
                    XCTAssertTrue(try codes.get(a) == expected)
                    let writes = codes.writes
                    try restore.apply(restore.preview(data), replaceDifferent: overwrite)
                    XCTAssertEqual(codes.writes, writes)
                    XCTAssertNil(codes.journal)
                }
            }
        }
    }

    func testInvalidRowsAndStalePreview() throws {
        let store = ServerStore(file: file), codes = RestoreFixture()
        try store.save(a)
        let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
        var bad = b
        bad.address += "t/sample"
        XCTAssertThrowsError(try backup([a, bad]))
        XCTAssertThrowsError(try backup([a, a]))
        XCTAssertThrowsError(try backup([a, b], code: "bad/value"))
        let plan = try restore.preview(backup([a,b]))
        XCTAssertEqual(plan.additions, 1)
        codes.values[a.accessAccount] = original
        XCTAssertThrowsError(try restore.apply(plan))
        XCTAssertEqual(store.servers, [a])
        XCTAssertEqual(codes.writes, 0)
        XCTAssertNil(codes.journal)
    }

    private func setup() throws -> (ServerStore, RestoreFixture, AccessRestore) {
        let store = ServerStore(file: file), codes = RestoreFixture()
        try store.save(a)
        try store.addRecent(b.address)
        codes.values[a.accessAccount] = original
        return (store, codes, AccessRestore(store: store, codes: codes, access: AccessLedger()))
    }

    func testFailureRollsBackAndJournalComesFirst() throws {
        for index in 0...2 {
            let (store, codes, restore) = try setup()
            codes.failJournal = index == 0
            codes.failAt = index
            XCTAssertThrowsError(try restore.apply(restore.preview(backup([a,b])), replaceDifferent: true))
            try assertRestored(store, codes)
            if index == 0 { XCTAssertEqual(codes.writes, 0) }
        }
    }

    private struct Snapshot {
        let list: Data
        let slots: Data?
        let journal: Data
        let values: [String: AccessCode]

        func reopen(_ url: URL) throws -> (ServerStore, RestoreFixture, AccessRestore) {
            try PrivateFile.write(list, to: url)
            if let slots { try PrivateFile.write(slots, to: url.appendingPathExtension("slots")) }
            let store = ServerStore(file: url), codes = RestoreFixture()
            codes.journal = journal
            codes.values = values
            return (store, codes, AccessRestore(store: store, codes: codes, access: AccessLedger()))
        }
    }

    private func capture(_ store: ServerStore, _ codes: RestoreFixture, work: () throws -> Void) throws -> [Snapshot] {
        var snapshots = [Snapshot]()
        let save = {
            guard let journal = codes.journal else { return }
            do {
                snapshots.append(Snapshot(list: try Data(contentsOf: store.file),
                                          slots: try savedData(at: store.file.appendingPathExtension("slots")),
                                          journal: journal, values: codes.values))
            } catch { XCTFail("목록을 읽지 못했습니다") }
        }
        codes.changed = save
        store.onChange = save
        defer { codes.changed = nil; store.onChange = nil }
        try work()
        return snapshots
    }

    private func restoredSnapshots() throws -> [Snapshot] {
        let (store, codes, restore) = try setup()
        let plan = try restore.preview(backup([a,b]))
        let snapshots = try capture(store, codes) { try restore.apply(plan, replaceDifferent: true) }
        XCTAssertEqual(snapshots.count, 4)
        XCTAssertNotEqual(store.server(address: b.address)?.id, b.id)
        XCTAssertFalse(try String(contentsOf: store.file, encoding: .utf8).contains("restored"))
        return snapshots
    }

    private func assertRestored(_ store: ServerStore, _ codes: RestoreFixture) throws {
        XCTAssertEqual(store.servers, [a])
        XCTAssertEqual(store.recent, [b.address])
        XCTAssertTrue(codes.values == [a.accessAccount: original])
        XCTAssertNil(codes.journal)
    }

    func testEveryWriteBoundaryAndRepeatedRecovery() throws {
        for point in try restoredSnapshots() {
            let (store, codes, restore) = try point.reopen(file)
            let recovery = try capture(store, codes) { XCTAssertEqual(restore.recover(), .undone) }
            try assertRestored(store, codes)
            XCTAssertFalse(recovery.isEmpty)
            for interrupted in recovery {
                let (next, vault, retry) = try interrupted.reopen(file)
                XCTAssertEqual(retry.recover(), .undone)
                try assertRestored(next, vault)
                XCTAssertEqual(retry.recover(), .clean)
            }
        }
    }

    // 저장 상태 표 — 목록 값은 복구, 없음은 기존 서버 변경 때 보류, 못 읽음은 항상 보류한다.
    func testMissingListDefersExistingReplacementEvenAfterDecision() throws {
        let point = try XCTUnwrap(restoredSnapshots().last)
        let (first, vault, recovery) = try point.reopen(file)
        let decided = try XCTUnwrap(capture(first, vault) { _ = recovery.recover() }.first)
        for snapshot in [point, decided] {
            let url = file
            let store = ServerStore(file: url), codes = RestoreFixture()
            codes.journal = snapshot.journal
            codes.values = snapshot.values
            let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
            XCTAssertEqual(restore.recover(), .blocked)
            XCTAssertTrue(codes.journal == snapshot.journal && codes.values == snapshot.values)
            XCTAssertThrowsError(try store.addRecent(a.address))
            XCTAssertThrowsError(try store.save(b))
            try PrivateFile.write(snapshot.list, to: url)
            XCTAssertEqual(restore.recover(), .undone)
            try assertRestored(store, codes)
        }
    }

    func testSavedStatePolicyTable() throws {
        enum Input { case value, missing, unreadable }
        typealias Status = RestoreState.Status
        // 기존 서버를 바꾼 복원 중의 목록, 정상 목록에서의 복원 기록, 시도 기록을 각각 검사한다.
        let table: [(input: Input, list: Status, journal: Status, delay: TimeInterval)] = [
            // 읽기 결과        목록       복원 기록     시도 기록
            (.value,          .undone,   .undone,     25),
            (.missing,        .blocked,  .clean,       0),
            (.unreadable,     .blocked,  .blocked,    60)
        ]
        let snapshot = try XCTUnwrap(restoredSnapshots().last)
        let bad = Data("{".utf8)
        let now = Date(timeIntervalSinceReferenceDate: 10_000)
        let host = try XCTUnwrap(HostAddress.parse(a.address)?.host)
        let limits = AccessLimitHistory(blocked: [host: now.addingTimeInterval(25)], observedAt: now)
        for row in table {
            let (store, vault, recovery) = try snapshot.reopen(file)
            let (_, keys, journal) = try snapshot.reopen(file)
            let history = file.deletingLastPathComponent().appendingPathComponent("limits.json")
            switch row.input {
            case .value:
                try PrivateFile.write(JSONEncoder().encode(limits), to: history)
            case .missing:
                try FileManager.default.moveItem(at: store.file, to: store.file.appendingPathExtension("kept"))
                keys.journal = nil
            case .unreadable:
                try PrivateFile.write(bad, to: store.file)
                keys.journal = bad
                try PrivateFile.write(bad, to: history)
            }
            XCTAssertEqual(recovery.recover(), row.list)
            if row.list == .blocked {
                XCTAssertTrue(vault.journal == snapshot.journal && vault.values == snapshot.values)
                XCTAssertThrowsError(try store.addRecent(a.address))
            }
            XCTAssertEqual(journal.recover(), row.journal)
            let limit = AccessLimit(file: history, now: { now }, uptime: { 0 })
            XCTAssertEqual(limit.delay(a.address), row.delay)
        }
    }

    // 복원 기록 값은 되돌림, 없음은 정상, 못 읽음은 쓰기 없이 보류한다.
    func testMissingListWithOnlyAdditionsAndBrokenJournal() throws {
        let store = ServerStore(file: file), codes = RestoreFixture()
        let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
        XCTAssertEqual(restore.recover(), .clean)
        let broken = Data("{".utf8)
        codes.journal = broken
        XCTAssertEqual(restore.recover(), .blocked)
        XCTAssertThrowsError(try store.addRecent(a.address))
        XCTAssertTrue(codes.journal == broken)
        codes.journal = try JSONEncoder().encode(RestoreJournal(changes: [
            .init(server: a, added: true, before: nil, code: nil)
        ]))
        XCTAssertEqual(restore.recover(), .undone)
        XCTAssertNil(codes.journal)
        try store.save(a)
    }

    func testReceiverShortCodeEquivalenceAndExactLongCodes() throws {
        let (_, codes, restore) = try setup()
        for (local, other, same) in [("AB01YZ", "ab01yz", true), ("ab-oiyz", "AB01YZ", true),
                                     ("ab0lyz", "ab-oiyz", true), ("ABU1YZ", "abu1yz", false),
                                     ("abcdef0123456789abcdef0123456789", "ABCDEF0123456789ABCDEF0123456789", false)] {
            codes.values[a.accessAccount] = AccessCode(local)
            let plan = try restore.preview(backup([a], code: other))
            XCTAssertEqual(plan.conflicts, same ? 0 : 1)
            XCTAssertEqual(plan.fills, 0)
        }
    }


    func testRecoveryComparesShortCodeBeforeAndAfterDecision() throws {
        for decided in [false, true] {
            let (_, codes, restore) = try setup()
            let change = RestoreJournal.Change(server: a, added: false, before: original, code: "AB01YZ")
            var journal = RestoreJournal(changes: [change])
            if decided { journal.decisions = [.init(action: .replace, from: change.code, to: original.code)] }
            codes.journal = try JSONEncoder().encode(journal)
            codes.values[a.accessAccount] = AccessCode("ab-oiyz")
            XCTAssertEqual(restore.recover(), .undone)
            XCTAssertTrue(codes.values[a.accessAccount] == original)
        }
    }

    // 접속 코드 값은 대조, 없음은 채움, 못 읽음은 서버마다 따로 선택한다.
    func testUnreadableCodeDoesNotStopOtherRows() throws {
        let (store, codes, restore) = try setup()
        codes.unreadable.insert(a.accessAccount)
        let plan = try restore.preview(backup([a,b]))
        XCTAssertEqual(plan.fills + plan.conflicts, 0)
        try restore.apply(plan, replaceDifferent: true)
        XCTAssertEqual(store.server(id: a.id), a)
        XCTAssertTrue(codes.values[a.accessAccount] == original)
        XCTAssertNotNil(store.server(address: b.address))
        XCTAssertThrowsError(try restore.backup())
    }


    func testUnselectedAndStaleUnreadableCodesStayIntact() throws {
        let (store, codes, restore) = try setup()
        try store.save(b)
        codes.values[b.accessAccount] = original
        codes.unreadable = [a.accessAccount, b.accessAccount]
        let plan = try restore.preview(backup([a,b]))
        XCTAssertEqual(plan.unreadable, [a,b])
        try restore.apply(plan, replaceDifferent: true)
        XCTAssertEqual(codes.writes, 0)
        codes.unreadable.remove(a.accessAccount)
        XCTAssertThrowsError(try restore.apply(plan, replaceUnreadable: [a.id]))
        XCTAssertNil(codes.journal)
        XCTAssertEqual(codes.writes, 0)
        codes.unreadable.insert(a.accessAccount)
        try restore.apply(plan, replaceUnreadable: [a.id])
        let reopened = ServerStore(file: store.file)
        let replaced = try XCTUnwrap(reopened.server(id: a.id))
        XCTAssertTrue(try codes.get(replaced) == AccessCode("restored"))
        XCTAssertTrue(codes.values[a.accessAccount] == original)
        XCTAssertEqual(reopened.server(id: b.id), b)
        XCTAssertThrowsError(try codes.get(b))
        XCTAssertEqual(codes.writes, 1)
        XCTAssertTrue(try restore.preview(backup([a,b])).unreadable == [b])
        XCTAssertTrue(try restore.preview(backup([a,b], code: nil)).unreadable.isEmpty)
    }

    func testReplacementSurvivesVersion130ListRewrite() throws {
        // 1.3.0이 아는 필드만 읽고 최근 접속을 바꿔 다시 쓴다.
        struct OldList: Codable {
            struct Row: Codable {
                let id: UUID
                let name, address: String
                let kind: Server.Kind
                let languageKey: LanguageKey
                let pinned: Bool
            }
            let formatVersion: Int
            let servers: [Row]
            var recent: [String]
        }
        let (store, codes, restore) = try setup()
        codes.unreadable.insert(a.accessAccount)
        try restore.apply(restore.preview(backup([a])), replaceUnreadable: [a.id])
        let replaced = try XCTUnwrap(store.server(id: a.id))
        XCTAssertNotEqual(replaced.accessAccount, a.accessAccount)
        let data = try Data(contentsOf: store.file)
        XCTAssertNil(data.range(of: Data("accessSlot".utf8)))
        var old = try JSONDecoder().decode(OldList.self, from: data)
        old.recent = []
        try PrivateFile.write(JSONEncoder().encode(old), to: store.file)

        let reopened = ServerStore(file: store.file)
        let current = try XCTUnwrap(reopened.server(id: a.id))
        XCTAssertEqual(current.accessAccount, replaced.accessAccount)
        XCTAssertTrue(try codes.get(current) == AccessCode("restored"))
        XCTAssertTrue(reopened.recent.isEmpty)
        try reopened.remove(id: a.id)
        let slots = store.file.appendingPathExtension("slots")
        XCTAssertNil(try Data(contentsOf: slots).range(of: Data(a.id.uuidString.utf8)))
        try reopened.save(current)
        XCTAssertEqual(reopened.server(id: a.id), a)
        XCTAssertEqual(ServerStore(file: store.file).server(id: a.id), a)
    }

    func testInlineSlotsMigrateBeforeListRewriteAndDamagedSlotsBlockFallback() throws {
        let (store, codes, _) = try setup()
        var moved = a
        moved.accessSlot = UUID()
        var list = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.file)) as? [String: Any])
        list["servers"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([moved]))
        try PrivateFile.write(JSONSerialization.data(withJSONObject: list), to: store.file)
        let slots = store.file.appendingPathExtension("slots")
        let loaded = ServerStore(file: store.file)
        XCTAssertEqual(loaded.servers, [moved])
        XCTAssertNil(try Data(contentsOf: store.file).range(of: Data("accessSlot".utf8)))
        XCTAssertEqual(ServerStore(file: store.file).servers, [moved])
        let data = try Data(contentsOf: slots)
        XCTAssertNil(data.range(of: Data(a.address.utf8)))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: slots.path)[.posixPermissions] as? Int, 0o600)
        try PrivateFile.write(Data("{".utf8), to: slots)
        let broken = ServerStore(file: store.file)
        XCTAssertNil(broken.server(id: a.id))
        XCTAssertThrowsError(try broken.save(a))
        XCTAssertThrowsError(try AccessRestore(store: broken, codes: codes, access: AccessLedger()).backup())
        try PrivateFile.write(data, to: slots)
        try broken.requireLoadedList()
        XCTAssertEqual(broken.servers, [moved])
    }

    func testUnreadableReplacementRollsBackAtEveryWrite() throws {
        let (store, codes, restore) = try setup()
        codes.unreadable.insert(a.accessAccount)
        let plan = try restore.preview(backup([a,b]))
        let points = try capture(store, codes) { try restore.apply(plan, replaceUnreadable: [a.id]) }
        XCTAssertEqual(points.count, 5)
        for point in points {
            let (list, vault, undo) = try point.reopen(file)
            vault.unreadable.insert(a.accessAccount)
            let more = try capture(list, vault) { XCTAssertEqual(undo.recover(), .undone) }
            try assertRestored(list, vault)
            for interrupted in more {
                let (again, keys, retry) = try interrupted.reopen(file)
                keys.unreadable.insert(a.accessAccount)
                XCTAssertEqual(retry.recover(), .undone)
                try assertRestored(again, keys)
            }
        }
        let (next, keys, retry) = try XCTUnwrap(points.last).reopen(file)
        let replaced = try XCTUnwrap(next.server(id: a.id))
        keys.values[replaced.accessAccount] = AccessCode("edited")
        XCTAssertEqual(retry.recover(), .undone)
        XCTAssertEqual(next.server(id: a.id), replaced)
        XCTAssertTrue(try keys.get(replaced) == AccessCode("edited"))
    }

    func testUnreadableListDefersRecoveryAcrossLaunches() throws {
        let snapshot = try XCTUnwrap(restoredSnapshots().last)
        let url = file
        try PrivateFile.write(Data("{".utf8), to: url)
        for _ in 0..<2 {
            let store = ServerStore(file: url), codes = RestoreFixture()
            codes.journal = snapshot.journal
            codes.values = snapshot.values
            let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
            XCTAssertEqual(restore.recover(), .blocked)
            XCTAssertEqual(codes.journal, snapshot.journal)
            XCTAssertEqual(codes.values, snapshot.values)
            XCTAssertThrowsError(try store.addRecent(b.address))
        }
        let (store, codes, restore) = try snapshot.reopen(url)
        XCTAssertEqual(restore.recover(), .undone)
        try assertRestored(store, codes)
    }

    func testListSetAsideIsAnEmptyBackupAndRestoreTarget() throws {
        let broken = Data("{".utf8)
        let incoming = try backup([a])
        for reopen in [false, true] {
            let url = file
            try PrivateFile.write(broken, to: url)
            let first = ServerStore(file: url)
            let name = try XCTUnwrap(first.setAside)
            let aside = url.deletingLastPathComponent().appendingPathComponent(name)
            let store = reopen ? ServerStore(file: url) : first
            let codes = RestoreFixture()
            let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
            XCTAssertEqual(restore.recover(), .clean)
            XCTAssertTrue(store.listAvailable)
            XCTAssertTrue(try restore.backup().rows.isEmpty)
            let plan = try restore.preview(incoming)
            XCTAssertEqual(plan.additions, 1)
            try restore.apply(plan)
            let saved = try XCTUnwrap(ServerStore(file: url).server(address: a.address))
            XCTAssertTrue(try codes.get(saved)?.code == "restored")
            XCTAssertNil(codes.journal)
            XCTAssertEqual(try Data(contentsOf: aside), broken)
        }
    }

    func testListSetAsideDoesNotClearAnAdditionsOnlyJournal() throws {
        let url = file
        try PrivateFile.write(Data("{".utf8), to: url)
        let journal = try JSONEncoder().encode(RestoreJournal(changes: [
            .init(server: a, added: true, before: nil, code: "restored"),
        ]))
        let incoming = try backup([b])
        for _ in 0..<2 {
            let store = ServerStore(file: url), codes = RestoreFixture()
            codes.journal = journal
            let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
            XCTAssertNotNil(store.setAside)
            XCTAssertThrowsError(try restore.preview(incoming))
            XCTAssertEqual(restore.recover(), .blocked)
            XCTAssertThrowsError(try restore.preview(incoming))
            XCTAssertEqual(codes.journal, journal)
            XCTAssertEqual(codes.writes, 0)
        }
    }

    func testUnmovableOrUnreadableListIsNotARestoreTarget() throws {
        let broken = Data("{".utf8)
        let url = file
        let folder = url.deletingLastPathComponent()
        try PrivateFile.write(broken, to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }
        let unreadable = file
        try FileManager.default.createDirectory(at: unreadable, withIntermediateDirectories: true)
        let incoming = try backup([a])
        for file in [url, unreadable] {
            let store = ServerStore(file: file), codes = RestoreFixture()
            let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
            XCTAssertNil(store.setAside)
            XCTAssertFalse(store.listAvailable)
            XCTAssertThrowsError(try restore.preview(incoming))
            XCTAssertNil(codes.journal)
        }
        XCTAssertEqual(try Data(contentsOf: url), broken)
    }

    func testReadErrorKeepsListInPlaceAndRecoveryCanRetry() throws {
        let snapshot = try XCTUnwrap(restoredSnapshots().last)
        let url = file
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let store = ServerStore(file: url), codes = RestoreFixture()
        codes.journal = snapshot.journal
        codes.values = snapshot.values
        let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
        XCTAssertEqual(restore.recover(), .blocked)
        XCTAssertNil(store.setAside)
        XCTAssertEqual(codes.journal, snapshot.journal)
        XCTAssertEqual(codes.writes, 0)
        try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent("kept"))
        try PrivateFile.write(snapshot.list, to: url)
        XCTAssertEqual(restore.recover(), .undone)
        try assertRestored(store, codes)
    }

    func testOldVersionChangesAndCodeOnlyComparison() throws {
        let last = try XCTUnwrap(restoredSnapshots().last)
        let (store, codes, restore) = try last.reopen(file)
        let added = try XCTUnwrap(store.server(address: b.address))
        var marked = AccessCode("restored", rejected: true)
        marked.pending = UUID()
        codes.values[a.accessAccount] = marked
        codes.values[added.accessAccount] = marked
        let snapshots = try capture(store, codes) { XCTAssertEqual(restore.recover(), .undone) }
        try assertRestored(store, codes)
        XCTAssertEqual(snapshots.count, 4)
        for point in [last, try XCTUnwrap(snapshots.first)] {
            let (next, vault, retry) = try point.reopen(file)
            let edited = AccessCode("edited")
            vault.values[added.accessAccount] = edited
            vault.values[a.accessAccount] = edited
            XCTAssertEqual(retry.recover(), .undone)
            XCTAssertEqual(next.server(id: added.id), added)
            XCTAssertTrue(try vault.get(added) == edited && vault.get(a) == edited)
        }
    }

    func testServerChangesPreserveThePairAndEmptyBackupAddsOnlyServer() throws {
        let last = try XCTUnwrap(restoredSnapshots().last)
        let (store, codes, restore) = try last.reopen(file)
        var changed = try XCTUnwrap(store.server(address: b.address))
        changed.name = "Edited"
        try store.save(changed)
        XCTAssertEqual(restore.recover(), .undone)
        XCTAssertEqual(store.server(id: changed.id), changed)
        XCTAssertTrue(try codes.get(changed)?.code == "restored")
        let extra = Server(name: "C", address: "https://new.example/")
        let empty = try backup([extra], code: nil)
        let plan = try restore.preview(empty)
        XCTAssertEqual(plan.additions, 1)
        try restore.apply(plan)
        let added = try XCTUnwrap(store.server(address: extra.address))
        XCTAssertNil(try codes.get(added))
        XCTAssertEqual(try restore.preview(empty).additions, 0)
    }

    func testRecoveryWriteFailureKeepsJournalAndProtectsOnlyAffectedServers() throws {
        let last = try XCTUnwrap(restoredSnapshots().last)
        let (store, codes, restore) = try last.reopen(file)
        codes.failAt = 2
        XCTAssertEqual(restore.recover(), .blocked)
        XCTAssertNotNil(codes.journal)
        XCTAssertThrowsError(try store.remove(id: a.id))
        let other = Server(name: "C", address: "https://new.example/")
        try store.save(other)
        XCTAssertEqual(restore.recover(), .undone)
        XCTAssertEqual(store.servers, [a, other])
        XCTAssertTrue(codes.values == [a.accessAccount: original])
        XCTAssertNil(codes.journal)
    }

    func testLateResponseCannotOverwriteRestoredCode() throws {
        let (_, codes, restore) = try setup()
        let ledger = restore.access
        let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: a,
                                                 kind: .single, manual: "late", codes: codes))
        ledger.storageFailed(a)
        try restore.apply(restore.preview(backup([a])), replaceDifferent: true)
        XCTAssertFalse(ledger.isPaused(a))
        XCTAssertEqual(ledger.complete(attempt, .verified, live: a, codes: codes), .none)
        XCTAssertTrue(try codes.get(a)?.code == "restored")
    }

    func testLockedRecoveryBlocksWritesButNotManualAccess() throws {
        let snapshot = try XCTUnwrap(restoredSnapshots().last)
        let (store, codes, restore) = try snapshot.reopen(file)
        codes.locked = true
        XCTAssertEqual(restore.recover(), .blocked)
        codes.locked = false
        XCTAssertThrowsError(try restore.backup())
        XCTAssertThrowsError(try restore.preview(backup([a])))
        XCTAssertThrowsError(try store.setPinned(true, id: a.id))
        let attempt = try XCTUnwrap(restore.access.begin(sessionID: 1, document: "a", server: a, kind: .single,
                                                         manual: "manual", codes: codes))
        _ = restore.access.complete(attempt, .verified, live: a, codes: codes)
        XCTAssertEqual(codes.writes, 0)
        XCTAssertNotNil(codes.journal)
        XCTAssertEqual(restore.recover(), .undone)
        try assertRestored(store, codes)
    }
}
