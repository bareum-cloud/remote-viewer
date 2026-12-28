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
        XCTAssertNil(try AccessLedger().begin(sessionID: 1, document: "a", server: server, kind: .single, codes: store))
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
        try exercise(KeychainAccessCodes(keychain: chain, service: "viewer-test-" + UUID().uuidString))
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
            XCTAssertNil(try AccessLedger().begin(sessionID: 2, document: "b", server: server, kind: .six, link: link, codes: codes))
        }
        let different = try XCTUnwrap(ledger.begin(sessionID: 2, document: "b", server: server, kind: .six,
                                                  link: "123456", codes: codes))
        XCTAssertEqual(try ledger.complete(different, .accepted, live: server, codes: codes), .none)
        XCTAssertEqual(try ledger.complete(first, .denied, live: server, codes: codes), .edit)
        XCTAssertNil(try ledger.begin(sessionID: 3, document: "c", server: server, kind: .six, link: "abcdef", codes: codes))
        let manual = try XCTUnwrap(ledger.begin(sessionID: 3, document: "c", server: server, kind: .six,
                                               manual: "ABCDEF", codes: codes))
        XCTAssertEqual(try ledger.complete(manual, .accepted, live: server, codes: codes), .none)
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
            XCTAssertEqual(try ledger.complete(first, .unknown, live: server, codes: codes), .none)
            for link in [nil, saved] {
                XCTAssertTrue(try AccessLedger().begin(sessionID: 2, document: "b", server: server,
                                                       kind: kind, link: link, codes: codes) == nil)
            }
            for outcome in [AccessOutcome.unsent, .expired, .retry] {
                let retry = try manual()
                XCTAssertEqual(codes.get(server)?.pending, retry.id)
                XCTAssertEqual(try ledger.complete(retry, outcome, live: server, codes: codes), .none)
                XCTAssertEqual(codes.get(server)?.pending, first.id)
            }
            let last = try manual()
            XCTAssertEqual(try ledger.complete(first, .denied, live: server, codes: codes), .none)
            XCTAssertEqual(codes.get(server)?.pending, last.id)
            XCTAssertEqual(try ledger.complete(last, .accepted, live: server, codes: codes), .none)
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
        XCTAssertEqual(try ledger.complete(other, .accepted, live: server, codes: codes), .ask)
    }

    func testLegacyAndUncertainCompletion() throws {
        let codes = MemoryAccessCodes(), ledger = AccessLedger()
        let data = try JSONSerialization.data(withJSONObject: ["code":sample, "rejected":false])
        let original = try JSONDecoder().decode(AccessCode.self, from: data)
        XCTAssertNil(original.pending)
        codes.put(original, for: server)
        for outcome in [AccessOutcome.unsent, .retry, .expired, .unknown] {
            let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: codes))
            XCTAssertEqual(try ledger.complete(attempt, outcome, live: server, codes: codes), .none)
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
        XCTAssertEqual(try ledger.complete(second, .accepted, live: server, codes: codes), .ask)
        XCTAssertEqual(try ledger.complete(first, .accepted, live: server, codes: codes), .none)
        ledger.changed(server)
        XCTAssertFalse(try ledger.valid(second, live: server, codes: codes))
        codes.put(AccessCode(sample), for: server)
        let third = try start(sample)
        codes.put(nil, for: server)
        ledger.changed(server)
        codes.put(AccessCode(sample), for: server)
        ledger.changed(server)
        XCTAssertEqual(try ledger.complete(third, .denied, live: server, codes: codes), .none)
        XCTAssertTrue(codes.get(server)?.rejected == false)
    }

    func testWriteFailureAndManualRecovery() throws {
        final class FailingStore: AccessCodeStore {
            var record: AccessCode?
            var writable = false
            func get(_ server: Server) -> AccessCode? { record }
            func put(_ value: AccessCode?, for server: Server) throws {
                if !writable { throw KeychainFailure(status: errSecNotAvailable) }
                record = value
            }
        }
        let store = FailingStore(), ledger = AccessLedger()
        store.record = AccessCode(sample)
        func begin() throws -> AccessAttempt? {
            try ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: store)
        }
        XCTAssertThrowsError(try begin())
        XCTAssertThrowsError(try ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                                              manual: sample, codes: store))
        XCTAssertNil(store.record?.pending)
        store.writable = true
        let attempt = try XCTUnwrap(begin())
        store.writable = false
        XCTAssertThrowsError(try ledger.complete(attempt, .denied, live: server, codes: store))
        XCTAssertNil(try begin())
        XCTAssertTrue(store.record?.pending == attempt.id && store.record?.rejected == false)
        store.writable = true
        let manual = try XCTUnwrap(ledger.begin(sessionID: 2, document: "b", server: server, kind: .single,
                                               manual: sample, codes: store))
        XCTAssertEqual(try ledger.complete(manual, .accepted, live: server, codes: store), .none)
        XCTAssertEqual(try ledger.complete(attempt, .denied, live: server, codes: store), .none)
        XCTAssertTrue(store.record == AccessCode(sample))
    }
}
