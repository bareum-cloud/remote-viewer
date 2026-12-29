import XCTest
@testable import CokacRemoteViewer

final class AccessPolicyTests: XCTestCase {
    let server = Server(name: "A", address: "https://example.org/")

    func testFirstSuccessAndConflict() throws {
        for link in [false, true] {
            for old in [nil, AccessCode("existing"), AccessCode("existing", rejected: true)] {
                let ledger = AccessLedger(), codes = MemoryAccessCodes()
                codes.put(old, for: server)
                let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                    manual: link ? nil : "entered", link: link ? "entered" : nil, codes: codes))
                XCTAssertEqual(ledger.complete(attempt, .accepted, live: server, codes: codes), old == nil ? .none : .ask)
                XCTAssertTrue(codes.get(server) == (old ?? AccessCode("entered")))
            }
        }
    }

    func testVerifiedAndUnverifiedMatrix() throws {
        for link in [false, true] {
            for state in ["empty", "certain", "ambiguous", "pending", "normal"] {
                for same in [true, false] {
                    for outcome in [AccessOutcome.accepted, .verified, .bypassed] {
                        let ledger = AccessLedger(), codes = MemoryAccessCodes()
                        var log: [String] = []
                        ledger.log = { log.append($0) }
                        var old = AccessCode("existing", rejected: ["certain", "ambiguous"].contains(state))
                        if state == "certain" { old.definite = true }
                        if state == "pending" { old.pending = UUID() }
                        let before = state == "empty" ? nil : old
                        codes.put(before, for: server)
                        let value = same ? old.code : "replacement"
                        let attempt = ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                            manual: link ? nil : value, link: link ? value : nil, codes: codes)
                        if link && same && (old.rejected || old.pending != nil) {
                            XCTAssertNil(attempt)
                            continue
                        }
                        let action = ledger.complete(try XCTUnwrap(attempt), outcome, live: server, codes: codes)
                        let save = outcome != .bypassed && (before == nil || same || (state == "certain" && outcome == .verified))
                        XCTAssertEqual(action, save || outcome == .bypassed ? .none : .ask)
                        XCTAssertTrue(codes.get(server) == (save ? AccessCode(value) : before))
                        XCTAssertEqual(log.count, 1)
                        XCTAssertFalse(log.joined().contains(value))
                    }
                }
            }
        }
    }

    func testUnregisteredAttempt() throws {
        let codes = FaultStore(), ledger = AccessLedger()
        let a = server.address
        let attempt = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: nil, kind: .single,
            manual: "sample", codes: codes, origin: a))
        XCTAssertEqual(ledger.complete(attempt, .verified, live: nil, codes: codes), .none)
        XCTAssertEqual(codes.calls, 0)
        XCTAssertTrue(attempt.unlisted && attempt.origin == a)
    }

    func testRetriesAndLegacyPending() throws {
        for legacy in [false, true] {
            let codes = MemoryAccessCodes()
            var clock = Date()
            var ledger = AccessLedger(now: { clock }, uptime: { 0 })
            func automatic() -> AccessAttempt? {
                ledger.begin(sessionID: 2, document: "b", server: server, kind: .single, codes: codes)
            }
            var saved = AccessCode("sample")
            if legacy { saved.pending = UUID() }
            codes.put(saved, for: server)
            if !legacy {
                let first = try XCTUnwrap(automatic())
                _ = ledger.complete(first, .unknown, live: server, codes: codes)
                clock.addTimeInterval(5)
                ledger = AccessLedger(now: { clock }, uptime: { 0 })
                clock.addTimeInterval(-5)
            }
            clock.addTimeInterval(59)
            XCTAssertNil(automatic())
            clock.addTimeInterval(1)
            let retry = try XCTUnwrap(automatic())
            _ = ledger.complete(retry, .unknown, live: server, codes: codes)
            clock.addTimeInterval(61)
            XCTAssertNil(automatic())
        }
    }

    func testResumeOnlyOnNewConnectionAndAmbiguousRefusal() throws {
        let ledger = AccessLedger(), flow = AccessFlow(), codes = MemoryAccessCodes()
        ledger.connected(flow, server: server)
        ledger.storageFailed(server)
        ledger.connected(flow, server: server)
        XCTAssertTrue(ledger.isPaused(server))
        ledger.connected(AccessFlow(), server: server)
        XCTAssertFalse(ledger.isPaused(server))
        codes.put(AccessCode("sample"), for: server)
        let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: codes))
        XCTAssertEqual(ledger.complete(sent, .ambiguous, live: server, codes: codes), .edit)
        XCTAssertTrue(codes.get(server)?.rejected == true)
        XCTAssertFalse(codes.get(server)?.confirmedRejection == true)
    }

    func testNewSessionWaitsForUnfinishedRequestAndNeverRepeatsInFlight() throws {
        var clock = Date()
        let ledger = AccessLedger(now: { clock }, uptime: { 0 }), codes = MemoryAccessCodes()
        codes.put(AccessCode("sample"), for: server)
        func automatic() -> AccessAttempt? {
            ledger.begin(sessionID: 2, document: "b", server: server, kind: .single, codes: codes)
        }
        let active = try XCTUnwrap(automatic())
        XCTAssertEqual(ledger.delay(server: server, origin: server.address, kind: .single, link: nil, codes: codes), 60)
        clock.addTimeInterval(61)
        XCTAssertNil(automatic())
        _ = ledger.complete(active, .unknown, live: server, codes: codes)
        XCTAssertNotNil(automatic())
    }

    func testTwoFailuresThenLostResponseAndManualCancel() throws {
        var clock = Date()
        let ledger = AccessLedger(now: { clock }, uptime: { 0 }), codes = MemoryAccessCodes()
        codes.put(AccessCode("sample"), for: server)
        for _ in 0..<2 {
            let wrong = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server,
                                                    kind: .single, manual: "wrong", codes: codes))
            _ = ledger.complete(wrong, .denied, live: server, codes: codes)
        }
        let lost = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: codes))
        _ = ledger.complete(lost, .unknown, live: server, codes: codes)
        clock.addTimeInterval(59)
        XCTAssertNil(ledger.begin(sessionID: 2, document: "b", server: server, kind: .single, codes: codes))
        let item = DispatchWorkItem {}
        let flow = AccessFlow()
        flow.waiting = item
        flow.cancelWait()
        XCTAssertTrue(item.isCancelled)
        XCTAssertNil(flow.waiting)
    }

    func testHostLimitAndManualRecovery() throws {
        let codes = MemoryAccessCodes()
        var clock = Date()
        let ledger = AccessLedger(now: { clock }, uptime: { 0 })
        let other = Server(name: "B", address: "https://example.org:444/")
        codes.put(AccessCode("sample"), for: server)
        func submit(_ target: Server, _ value: String, _ outcome: AccessOutcome) throws {
            let a = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: target, kind: .single,
                manual: value, codes: codes))
            _ = ledger.complete(a, outcome, live: target, codes: codes)
        }
        func auto(_ target: Server, link: String? = nil) -> AccessAttempt? {
            ledger.begin(sessionID: 2, document: "b", server: target, kind: .single, link: link, codes: codes)
        }
        for _ in 0..<4 { try submit(server, "other", .denied) }
        XCTAssertNil(auto(other, link: "sample"))
        try submit(other, "sample", .verified)
        XCTAssertNil(auto(server))
        try submit(server, "sample", .verified)
        let sent = try XCTUnwrap(auto(server))
        _ = ledger.complete(sent, .retry, live: server, codes: codes, retryAfter: 80)
        clock.addTimeInterval(79)
        XCTAssertNil(auto(other))
        clock.addTimeInterval(1)
        XCTAssertNotNil(auto(other))
    }

    func testHostFailuresAndInFlightAttemptSurviveRestart() throws {
        var clock = Date(timeIntervalSinceReferenceDate: 10_000)
        let codes = MemoryAccessCodes()
        let other = "https://example.org:444/"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/access-limits.json")
        var ledger = AccessLedger(limitFile: file, now: { clock }, uptime: { 0 })
        for index in 0..<3 {
            let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: nil,
                                                 kind: .single, manual: "sample", codes: codes, origin: server.address))
            if index < 2 { _ = ledger.complete(sent, .denied, live: nil, codes: codes) }
            clock.addTimeInterval(1)
        }
        let contents = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(contents.contains("sample"))
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
        ledger = AccessLedger(limitFile: file, now: { clock }, uptime: { 0 })
        XCTAssertEqual(ledger.delay(server: nil, origin: other, kind: .single, link: "sample", codes: codes), 57)
        XCTAssertNil(ledger.begin(sessionID: 2, document: "b", server: nil, kind: .single,
                                  link: "sample", codes: codes, origin: other))
        clock.addTimeInterval(57)
        XCTAssertEqual(ledger.delay(server: nil, origin: other, kind: .single, link: "sample", codes: codes), 0)
    }

    func testRetryAfterSurvivesRestartAndBackwardClock() throws {
        var clock = Date(timeIntervalSinceReferenceDate: 10_000)
        var uptime: TimeInterval = 100
        let codes = MemoryAccessCodes()
        let other = "https://example.org:444/"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/access-limits.json")
        var ledger = AccessLedger(limitFile: file, now: { clock }, uptime: { uptime })
        let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: nil,
                                             kind: .single, manual: "sample", codes: codes, origin: server.address))
        _ = ledger.complete(sent, .retry, live: nil, codes: codes, retryAfter: 80)
        clock.addTimeInterval(-120)
        ledger = AccessLedger(limitFile: file, now: { clock }, uptime: { uptime })
        XCTAssertEqual(ledger.delay(server: nil, origin: other, kind: .single, link: "sample", codes: codes), 80)
        clock.addTimeInterval(-20)
        uptime += 79
        XCTAssertNil(ledger.begin(sessionID: 2, document: "b", server: nil, kind: .single,
                                  link: "sample", codes: codes, origin: other))
        uptime += 1
        XCTAssertEqual(ledger.delay(server: nil, origin: other, kind: .single, link: "sample", codes: codes), 0)
        ledger = AccessLedger(limitFile: file, now: { clock }, uptime: { uptime })
        XCTAssertEqual(ledger.delay(server: nil, origin: other, kind: .single, link: "sample", codes: codes), 0)
    }

    // 시도 기록 값은 대기 유지, 없음은 바로 시작, 못 읽음은 재시도하고 손상은 60초 뒤 복구한다.
    func testBrokenHistoryWaitsOneWindowAndRebuilds() throws {
        var clock = Date(timeIntervalSinceReferenceDate: 10_000)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/limits.json")
        let codes = MemoryAccessCodes()
        codes.put(AccessCode("sample"), for: server)
        func open() -> AccessLedger { AccessLedger(limitFile: file, now: { clock }, uptime: { 0 }) }
        var ledger = open()
        func wait() -> TimeInterval? {
            ledger.delay(server: server, origin: server.address, kind: .single, link: nil, codes: codes)
        }
        XCTAssertEqual(wait(), 0)
        try PrivateFile.write(Data("{".utf8), to: file)
        ledger = open()
        XCTAssertEqual(wait(), 60)
        clock.addTimeInterval(59)
        ledger = open()
        XCTAssertEqual(wait(), 1)
        XCTAssertNil(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: codes))
        clock.addTimeInterval(1)
        XCTAssertEqual(wait(), 0)
        ledger = open()
        XCTAssertNotNil(ledger.begin(sessionID: 2, document: "b", server: server, kind: .single, codes: codes))
    }

    func testManualSuccessRepairsBrokenHistoryImmediately() throws {
        let clock = Date(timeIntervalSinceReferenceDate: 10_000)
        let codes = MemoryAccessCodes()
        for outcome in [AccessOutcome.accepted, .verified, .denied, .bypassed, .retry] {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/limits.json")
            try PrivateFile.write(Data("{}".utf8), to: file)
            func open() -> AccessLedger { AccessLedger(limitFile: file, now: { clock }, uptime: { 0 }) }
            let ledger = open()
            let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: nil, kind: .single,
                manual: "sample", codes: codes, origin: server.address))
            _ = ledger.complete(sent, outcome, live: nil, codes: codes, retryAfter: outcome == .retry ? 80 : nil)
            let expected: TimeInterval = outcome == .retry ? 80 : [.accepted, .verified].contains(outcome) ? 0 : 60
            XCTAssertEqual(open().delay(server: nil, origin: server.address, kind: .single, link: "sample", codes: codes), expected)
        }
    }

    func testBrokenHistoryOnlyReleasesTheHostThatSucceededManually() throws {
        var clock = Date(timeIntervalSinceReferenceDate: 10_000)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/limits.json")
        let codes = MemoryAccessCodes()
        codes.put(AccessCode("sample"), for: server)
        let other = "https://other.example/"
        try PrivateFile.write(Data("{".utf8), to: file)
        func open() -> AccessLedger { AccessLedger(limitFile: file, now: { clock }, uptime: { 0 }) }
        var ledger = open()
        func wait(_ address: String) -> TimeInterval? {
            ledger.delay(server: nil, origin: address, kind: .single, link: "sample", codes: codes)
        }
        XCTAssertEqual(wait(server.address), 60)
        clock.addTimeInterval(10)
        let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: nil, kind: .single,
                                              manual: "sample", codes: codes, origin: other))
        _ = ledger.complete(sent, .verified, live: nil, codes: codes)
        XCTAssertEqual(wait("https://other.example:444/"), 0)
        XCTAssertEqual(wait(server.address), 50)
        clock.addTimeInterval(49)
        ledger = open()
        XCTAssertEqual(wait(other), 0)
        XCTAssertEqual(wait(server.address), 1)
        XCTAssertTrue(ledger.begin(sessionID: 2, document: "b", server: server, kind: .single, codes: codes) == nil)
        clock.addTimeInterval(1)
        XCTAssertEqual(wait(server.address), 0)
        XCTAssertNotNil(ledger.begin(sessionID: 3, document: "c", server: server, kind: .single, codes: codes))
    }

    func testEquivalentLinkRespectsRejectionAndManualSuccessMatches() throws {
        let codes = MemoryAccessCodes(), ledger = AccessLedger()
        codes.put(AccessCode("AB01YZ", rejected: true), for: server)
        XCTAssertNil(ledger.delay(server: server, origin: server.address, kind: .single, link: "aboiyz", codes: codes))
        XCTAssertTrue(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, link: "ab01yz", codes: codes) == nil)
        let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single,
                                             manual: "ab-olyz", codes: codes))
        XCTAssertTrue(sent.matches)
        XCTAssertEqual(ledger.complete(sent, .verified, live: server, codes: codes), .none)
        XCTAssertTrue(codes.get(server) == AccessCode("AB01YZ"))
    }

    func testUnavailableAttemptHistoryPreventsAutomaticSend() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = directory.appendingPathComponent("access-limits.json")
        let codes = MemoryAccessCodes()
        codes.put(AccessCode("sample"), for: server)
        var ledger = AccessLedger(limitFile: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        XCTAssertNil(ledger.begin(sessionID: 1, document: "a", server: server, kind: .single, codes: codes))
        XCTAssertNil(codes.get(server)?.pending)
        ledger = AccessLedger(limitFile: file)
        XCTAssertNil(ledger.delay(server: server, origin: server.address, kind: .single, link: nil, codes: codes))
        let sent = try XCTUnwrap(ledger.begin(sessionID: 2, document: "b", server: server, kind: .single,
                                              manual: "sample", codes: codes))
        _ = ledger.complete(sent, .verified, live: server, codes: codes)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeDirectory)
        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("kept"))
        let clock = Date()
        let other = AccessLedger(limitFile: file, now: { clock }, uptime: { 0 })
        let limited = try XCTUnwrap(other.begin(sessionID: 3, document: "c", server: nil, kind: .single,
                                                manual: "sample", codes: codes, origin: server.address))
        _ = other.complete(limited, .retry, live: nil, codes: codes, retryAfter: 80)
        let remaining = try XCTUnwrap(ledger.delay(server: server, origin: server.address, kind: .single, link: nil, codes: codes))
        XCTAssertEqual(remaining, 80, accuracy: 2)
    }

    func testUnverifiedCookieSuccessDoesNotClearFailingAttempts() throws {
        let clock = Date(timeIntervalSinceReferenceDate: 10_000)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/access-limits.json")
        let codes = MemoryAccessCodes()
        let ledger = AccessLedger(limitFile: file, now: { clock }, uptime: { 0 })
        for outcome: AccessOutcome in [.denied, .denied, .denied, .bypassed] {
            let sent = try XCTUnwrap(ledger.begin(sessionID: 1, document: "a", server: nil, kind: .single,
                                                 manual: "sample", codes: codes, origin: server.address))
            _ = ledger.complete(sent, outcome, live: nil, codes: codes)
        }
        let reopened = AccessLedger(limitFile: file, now: { clock }, uptime: { 0 })
        XCTAssertEqual(reopened.delay(server: nil, origin: server.address, kind: .single,
                                      link: "sample", codes: codes), 60)
    }
}
