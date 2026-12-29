import Security
import XCTest
@testable import CokacRemoteViewer

final class AccessCodeTests: XCTestCase {
    private let server = Server(name: "Mac", address: "https://example.org/")
    private let sample = UUID().uuidString

    private func exercise(_ store: AccessCodeStore) throws {
        try store.put(AccessCode(sample), for: server)
        var other = server
        other.address = "https://example.org:444/"
        XCTAssertNil(try store.get(other))
        other = server
        other.id = UUID()
        XCTAssertNil(try store.get(other))
        XCTAssertTrue(try store.get(server)?.code == sample)
        var waiting = AccessCode(sample)
        waiting.pending = UUID()
        try store.put(waiting, for: server)
        XCTAssertTrue(try store.get(server)?.pending == waiting.pending)
        XCTAssertNil(AccessLedger().begin(sessionID: 1, document: "a", server: server, kind: .single, codes: store))
        try store.put(AccessCode(sample, rejected: true), for: server)
        XCTAssertTrue(try store.get(server)?.rejected == true)
        try store.put(nil, for: server)
        XCTAssertNil(try store.get(server))
        try store.put(nil, for: server)
    }

    func testIdentityAndOrigin() throws {
        try exercise(MemoryAccessCodes())
    }

    func testPrivateKeychainRoundTrip() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".keychain").path
        let password = UUID().uuidString
        var created: SecKeychain?
        let result = password.withCString {
            SecKeychainCreate(path, UInt32(password.utf8.count), $0, false, nil, &created)
        }
        XCTAssertEqual(result, errSecSuccess)
        let chain = try XCTUnwrap(created)
        defer { XCTAssertEqual(SecKeychainDelete(chain), errSecSuccess) }
        let store = KeychainAccessCodes(keychain: chain, service: "viewer-test-" + UUID().uuidString)
        XCTAssertFalse(try store.hasJournal())
        let data = Data(UUID().uuidString.utf8)
        try store.putJournal(data)
        XCTAssertTrue(try store.hasJournal())
        try exercise(store)
        XCTAssertTrue(try store.readJournal() == data)
        try store.putJournal(nil)
        XCTAssertNil(try store.readJournal())
    }

    // Bareum — 같은 링크와 저장 값은 하나의 미결만 가질 수 있다.
    func testPendingAndMatchingLink() throws {
        let codes = MemoryAccessCodes(), ledger = AccessLedger()
        let original = AccessCode("ab-cd ef")
        codes.put(original, for: server)
        let first = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .six,
                                              link: "ABCDEF", codes: codes))
        XCTAssertTrue(first.matches && first.token == "ABCDEF" && codes.get(server)?.pending == first.id)
        for link in [nil, "abcdef"] {
            XCTAssertNil(AccessLedger().begin(sessionID: 2, document: "b", server: server, kind: .six, link: link, codes: codes))
        }
        let different = try XCTUnwrap(ledger.begin(sessionID: 2, document: "b", server: server, kind: .six,
                                                  link: "123456", codes: codes))
        XCTAssertEqual(ledger.complete(different, .accepted, live: server, codes: codes), .ask)
        XCTAssertEqual(ledger.complete(first, .denied, live: server, codes: codes), .none)
        XCTAssertNil(ledger.begin(sessionID: 3, document: "c", server: server, kind: .six, link: "abcdef", codes: codes))
        let manual = try XCTUnwrap(ledger.begin(sessionID: 3, document: "c", server: server, kind: .six,
                                               manual: "ABCDEF", codes: codes))
        XCTAssertEqual(ledger.complete(manual, .accepted, live: server, codes: codes), .none)
        XCTAssertTrue(codes.get(server) == original)
    }

    func testUnsentOnlyRestoresItsOwnAutomaticAttempt() {
        let flow = AccessFlow(), automatic = UUID()
        flow.use = .automatic(automatic)
        XCTAssertFalse(flow.undoAutomatic(UUID()))
        XCTAssertTrue(flow.undoAutomatic(automatic))
        XCTAssertFalse(flow.used)
        flow.use = .automatic(automatic)
        flow.use = .manual
        XCTAssertFalse(flow.undoAutomatic(automatic))
        XCTAssertTrue(flow.used)
    }

    func testMatchingManualBlocksAutomaticUntilConfirmed() throws {
        for kind in [AccessFormKind.single, .six] {
            let codes = MemoryAccessCodes(), ledger = AccessLedger()
            let saved = kind == .single ? sample : String(sample.prefix(6))
            let input = kind == .single ? " " + saved : saved.lowercased() + "-"
            let original = AccessCode(saved)
            codes.put(original, for: server)
            func manual() throws -> AccessAttempt {
                try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: kind,
                                           manual: input, codes: codes))
            }
            let first = try manual()
            XCTAssertTrue(first.matches && first.token == input)
            XCTAssertEqual(codes.get(server)?.pending, first.id)
            XCTAssertEqual(ledger.complete(first, .unknown, live: server, codes: codes), .none)
            for link in [nil, saved] {
                XCTAssertTrue(AccessLedger().begin(sessionID: 2, document: "b", server: server,
                                                       kind: kind, link: link, codes: codes) == nil)
            }
            for outcome in [AccessOutcome.unsent, .expired, .retry] {
                let retry = try manual()
                XCTAssertEqual(codes.get(server)?.pending, retry.id)
                XCTAssertEqual(ledger.complete(retry, outcome, live: server, codes: codes), .none)
                XCTAssertEqual(codes.get(server)?.pending, first.id)
            }
            let last = try manual()
            XCTAssertEqual(ledger.complete(first, .denied, live: server, codes: codes), .none)
            XCTAssertEqual(codes.get(server)?.pending, last.id)
            XCTAssertEqual(ledger.complete(last, .accepted, live: server, codes: codes), .none)
            XCTAssertTrue(codes.get(server) == original)
            for outcome in [AccessOutcome.unsent, .expired, .retry] {
                XCTAssertEqual(try ledger.complete(manual(), outcome, live: server, codes: codes), .none)
                XCTAssertTrue(codes.get(server) == original)
            }
            XCTAssertEqual(try ledger.complete(manual(), .denied, live: server, codes: codes), .edit)
            XCTAssertTrue(codes.get(server)?.rejected == true && codes.get(server)?.pending == nil)
        }
    }

    func testDifferentManualDoesNotReserveSavedValue() throws {
        let codes = MemoryAccessCodes(), ledger = AccessLedger()
        let original = AccessCode(String(sample.prefix(8)) + "a")
        codes.put(original, for: server)
        let other = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .six,
                                              manual: original.code.uppercased(), codes: codes))
        XCTAssertFalse(other.matches)
        XCTAssertTrue(codes.get(server) == original)
        XCTAssertEqual(ledger.complete(other, .accepted, live: server, codes: codes), .ask)
    }

    func testLegacyAndUncertainCompletion() throws {
        let codes = MemoryAccessCodes(), ledger = AccessLedger()
        let data = try JSONSerialization.data(withJSONObject: ["code":sample, "rejected":false])
        let original = try JSONDecoder().decode(AccessCode.self, from: data)
        XCTAssertNil(original.pending)
        codes.put(original, for: server)
        for outcome in [AccessOutcome.unsent, .retry, .expired, .unknown] {
            let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: codes))
            XCTAssertEqual(ledger.complete(attempt, outcome, live: server, codes: codes), .none)
            XCTAssertTrue((codes.get(server)?.pending != nil) == (outcome == .unknown))
            XCTAssertFalse(codes.get(server)!.rejected)
        }
        XCTAssertNil(AccessFormKind.six.submitted("abc1234z"))
        XCTAssertNil(AccessFormKind.six.submitted("abc12"))
        XCTAssertTrue(AccessFormKind.six.submitted(" 123aBCf ") == "123aBCf")
        XCTAssertTrue(AccessFormKind.single.submitted(" abc1234z ") == "abc1234z")
    }

    func testStaleAttemptAndConsent() throws {
        let codes = MemoryAccessCodes(), ledger = AccessLedger()
        func start(_ value: String) throws -> AccessAttempt {
            try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, manual: value, codes: codes))
        }
        let first = try start(sample), second = try start("other")
        XCTAssertEqual(ledger.complete(second, .accepted, live: server, codes: codes), .none)
        XCTAssertEqual(ledger.complete(first, .accepted, live: server, codes: codes), .none)
        ledger.changed(server)
        XCTAssertFalse(try ledger.valid(second, live: server, codes: codes))
        codes.put(AccessCode(sample), for: server)
        let third = try start(sample)
        codes.put(nil, for: server)
        ledger.changed(server)
        codes.put(AccessCode(sample), for: server)
        ledger.changed(server)
        XCTAssertEqual(ledger.complete(third, .denied, live: server, codes: codes), .none)
        XCTAssertTrue(codes.get(server)?.rejected == false)
    }

    func testDirectSubmissionDuringStoreFailure() throws {
        var rows = 0
        for fault in [FaultStore.Fault.read, .write] {
            for kind in [AccessFormKind.single, .six] {
                for same in [false, true] {
                    for outcome in [AccessOutcome.accepted, .denied, .expired, .retry, .unknown] {
                        for link in [false, true] {
                            let store = FaultStore(), ledger = AccessLedger()
                            let saved = String(sample.prefix(6))
                            let value = same ? (kind == .single ? saved : saved.lowercased()) : "otherz"
                            let original = AccessCode(saved)
                            store.memory.put(original, for: server)
                            store.fault = fault
                            let row = "\(fault) \(kind) same=\(same) \(outcome) link=\(link)"
                            let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server,
                                kind: kind, manual: link ? nil : value, link: link ? value : nil, codes: store), row)
                            rows += 1
                            XCTAssertTrue(attempt.token == (link ? kind.submitted(value) : value), row)
                            // 다른 값에는 미결을 쓰지 않는다. 저장 동의를 받아야 쓰기 장애를 알 수 있다.
                            let failed = fault == .read || same
                            let calls = store.calls
                            let action = ledger.complete(attempt, outcome, live: server, codes: store)
                            XCTAssertEqual(action, !failed && outcome == .accepted ? .ask : .none, row)
                            if failed {
                                XCTAssertEqual(store.calls, calls, row)
                                store.fault = nil
                                XCTAssertTrue(ledger.begin(sessionID: 2, document: "b", server: server,
                                                           kind: kind, codes: store) == nil, row)
                                XCTAssertEqual(store.calls, calls, row)
                            }
                            XCTAssertTrue(store.memory.get(server) == original, row)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(rows, 80)
    }

    func testRestartRequiresPendingAndPersistsDenial() throws {
        for fault in [FaultStore.Fault.read, .write] {
            let store = FaultStore(), ledger = AccessLedger()
            store.memory.put(AccessCode(sample), for: server)
            store.fault = fault
            func automatic(_ session: AccessLedger) -> AccessAttempt? {
                session.begin(sessionID: 2, document: "b", server: server, kind: .single, codes: store)
            }
            let direct = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                                                    manual: sample, codes: store))
            XCTAssertEqual(ledger.complete(direct, .denied, live: server, codes: store), .none)
            let restarted = AccessLedger()
            var warnings = 0
            restarted.onWarning = { _, show in if show { warnings += 1 } }
            XCTAssertTrue(automatic(restarted) == nil)
            store.fault = .write
            XCTAssertTrue(automatic(restarted) == nil)
            XCTAssertEqual(warnings, 1)
            XCTAssertNil(store.memory.get(server)?.pending)
            store.fault = nil
            XCTAssertTrue(automatic(ledger) == nil)
            let sent = try XCTUnwrap(automatic(restarted))
            XCTAssertEqual(store.memory.get(server)?.pending, sent.id)
            XCTAssertTrue(automatic(AccessLedger()) == nil)
            XCTAssertEqual(restarted.complete(sent, .denied, live: server, codes: store), .edit)
            XCTAssertTrue(store.memory.get(server)?.rejected == true)
            XCTAssertTrue(automatic(AccessLedger()) == nil)
        }
    }

    func testCompletionFailurePreservesPendingAndIgnoresLateResults() throws {
        for fault in [FaultStore.Fault.read, .write] {
            for source in [AccessAttempt.Source.manual, .link, .saved] {
                let store = FaultStore(), ledger = AccessLedger()
                store.memory.put(AccessCode(sample), for: server)
                let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                    manual: source == .manual ? sample : nil, link: source == .link ? sample : nil, codes: store))
                store.fault = fault
                XCTAssertEqual(ledger.complete(attempt, .denied, live: server, codes: store), .none)
                store.fault = nil
                let calls = store.calls
                XCTAssertEqual(ledger.complete(attempt, .accepted, live: server, codes: store), .none)
                let next = try XCTUnwrap(ledger.begin(sessionID: 2, document: "b", server: server, kind: .single,
                                                       manual: sample, codes: store))
                XCTAssertEqual(ledger.complete(next, .accepted, live: server, codes: store), .none)
                XCTAssertEqual(store.calls, calls)
                XCTAssertEqual(store.memory.get(server)?.pending, attempt.id)
                XCTAssertTrue(store.memory.get(server)?.rejected == false)
            }
        }
    }
}

final class FaultStore: AccessCodeStore {
    enum Fault { case read, write }
    let memory = MemoryAccessCodes()
    var fault: Fault?
    private(set) var calls = 0

    func get(_ server: Server) throws -> AccessCode? {
        calls += 1
        if fault == .read { throw KeychainFailure(status: errSecNotAvailable) }
        return memory.get(server)
    }

    func put(_ value: AccessCode?, for server: Server) throws {
        calls += 1
        if fault == .write { throw KeychainFailure(status: errSecNotAvailable) }
        memory.put(value, for: server)
    }
}
