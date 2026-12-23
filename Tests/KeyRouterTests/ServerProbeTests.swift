import Foundation
import XCTest
@testable import CokacRemoteViewer

final class ServerProbeTests: XCTestCase {
    func testResponseTable() {
        for code in [200, 401] { XCTAssertEqual(ServerProbe.Status(http: code), .online) }
        for code in [502, 504] { XCTAssertEqual(ServerProbe.Status(http: code), .offline) }
        for code in [201, 204, 301, 302, 307, 308, 400, 403, 404, 429, 500, 503] {
            XCTAssertEqual(ServerProbe.Status(http: code), .unknownHTTP(code))
        }
        for code in [URLError.cannotConnectToHost, .timedOut] {
            XCTAssertEqual(ServerProbe.Status(error: URLError(code)), .offline)
        }
        for code in [URLError.cannotFindHost, .dnsLookupFailed, .notConnectedToInternet,
                     .networkConnectionLost, .serverCertificateUntrusted, .secureConnectionFailed,
                     .appTransportSecurityRequiresSecureConnection] {
            XCTAssertEqual(ServerProbe.Status(error: URLError(code)), .unknownNetwork(code.rawValue))
        }
    }

    func testPlainHTTPUsesOnlyOriginAndStatusPath() throws {
        for (input, expected) in [
            ("http://100.127.0.42:7444/t/example", "http://100.127.0.42:7444/api/status"),
            ("http://remote.example:7444/t/example?token=example", "http://remote.example:7444/api/status"),
        ] {
            let request = try XCTUnwrap(ServerProbe.request(address: input))
            XCTAssertEqual(request.url?.absoluteString, expected)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.timeoutInterval, 4)
            XCTAssertFalse(request.httpShouldHandleCookies)
        }
    }

    func testFakeHostRedirectIsNotFollowedAndReceivesNoCookie() throws {
        let host = try FakeHost(probeStatus: "302 Found")
        defer { host.stop() }
        let config = ServerProbe.configuration()
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        let done = expectation(description: "가짜 호스트 상태")
        let probe = ServerProbe()
        probe.check(host.origin.absoluteString) { status in
            XCTAssertEqual(status, .unknownHTTP(302))
            done.fulfill()
        }
        wait(for: [done], timeout: 6)
        XCTAssertEqual(host.requests.map(\.path), ["/api/status"])
        XCTAssertEqual(host.requests.map(\.cookie), [""])
    }

    func testPollOnlyWhileVisibleAndRejectsLateResults() {
        var replies: [(ServerProbe.Status) -> Void] = []
        var cancellations = 0
        var seen: [String: ServerProbe.Status] = [:]
        let address = "http://remote.example/"
        let poll = ServerProbePoll(interval: 0.02) { _, reply in
            replies.append(reply)
            return { cancellations += 1 }
        }
        poll.onChange = { seen = $0 }
        poll.update(addresses: [address], visible: false)
        XCTAssertTrue(replies.isEmpty)
        poll.update(addresses: [address], visible: true)
        XCTAssertEqual(replies.count, 1)
        poll.update(addresses: [address], visible: false)
        XCTAssertEqual(cancellations, 1)
        poll.update(addresses: [address], visible: true)
        replies[0](.online)
        XCTAssertNil(seen[address])
        replies[1](.offline)
        XCTAssertEqual(seen[address], .offline)
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        XCTAssertGreaterThan(replies.count, 2)
        poll.update(addresses: [address], visible: false)
        let stoppedAt = replies.count
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertEqual(replies.count, stoppedAt)
    }

    func testUnknownReasons() {
        for (code, reason) in [(NSURLErrorCannotFindHost, Strings.hostNotFound),
                               (NSURLErrorNotConnectedToInternet, Strings.noNetwork),
                               (NSURLErrorServerCertificateUntrusted, Strings.tlsFailed)] {
            XCTAssertEqual(ServerProbeBadge.make(.unknownNetwork(code)).toolTip, reason)
        }
    }
}
