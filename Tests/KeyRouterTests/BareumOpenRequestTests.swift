import XCTest
@testable import CokacRemoteViewer

final class BareumOpenRequestTests: XCTestCase {
    private let scheme = "bareum-remote-viewer"
    private let valid = "desk-2.example.ts.net:7453"

    private func request(_ value: String) -> BareumOpenRequest? {
        URL(string: value).flatMap { BareumOpenRequest(url: $0, scheme: scheme) }
    }

    func testSchemeAndVersion() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let env = try String(contentsOf: root.appendingPathComponent("Packaging/app.env"))
        XCTAssertTrue(env.contains("OPEN_SCHEME=\"\(scheme)\"")) // Bareum
        XCTAssertNotNil(env.range(of: #"(?m)^VERSION="\d+\.\d+\.\d+"$"#, options: .regularExpression)) // Bareum
        XCTAssertNotNil(env.range(of: #"(?m)^BUILD_NUMBER="[1-9]\d*"$"#, options: .regularExpression)) // Bareum
        let template = try String(contentsOf: root.appendingPathComponent("Packaging/Info.plist"))
        let data = Data(template.replacingOccurrences(of: "@OPEN_SCHEME@", with: scheme).utf8)
        let info = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(BareumOpenRequest.scheme(in: info), scheme)
        XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "@VERSION@") // Bareum
        XCTAssertEqual(info["CFBundleVersion"] as? String, "@BUILD_NUMBER@") // Bareum
    }

    func testOnlyRemoteHTTPSOrigins() throws {
        for port in [7443, 7453] {
            let url = "\(scheme)://connect?address=Desk-2.Example.ts.net:\(port)"
            let parsed = try XCTUnwrap(request(url))
            XCTAssertEqual(parsed.origin.absoluteString, "https://desk-2.example.ts.net:\(port)/")
        }
    }

    func testRejectsEverythingOutsideGrammar() {
        let base = "\(scheme)://connect?address="
        let invalid = ["", "desk.example.ts.net", "desk.example.ts.net:7444", "desk.example.ts.net:7454",
                       "desk.example.ts.net:07453", "desk.example.ts.net:443", "desk.ts.net:7453",
                       "desk.local:7453", "192.0.2.1:7453", "[::1]:7453", "desk.example.ts.net.evil:7453",
                       "a..example.ts.net:7453", ".example.ts.net:7453", "-a.example.ts.net:7453",
                       "a.example-.ts.net:7453", "a_b.example.ts.net:7453", "가.example.ts.net:7453",
                       String(repeating: "a", count: 64) + ".example.ts.net:7453", "%64" + valid,
                       "http://" + valid, "https://" + valid, "user@" + valid, valid + "/", valid + "/t/",
                       valid + "?token=", valid + "&token=", valid + "&address=" + valid, valid + "&",
                       valid + "#", valid + "#part", valid + "%23", valid + "%2Ft%2F", valid + "%0A"]
        for (i, value) in invalid.enumerated() {
            XCTAssertNil(request(base + value), "주소 사례 \(i)")
        }
        for prefix in ["https://connect", "\(scheme)://user@connect", "\(scheme)://connect:443",
                       "\(scheme)://other", "\(scheme)://connect/", "\(scheme)://connect/t/"] {
            XCTAssertNil(request(prefix + "?address=" + valid))
        }
        XCTAssertNil(request("\(scheme)://connect?x=&address=" + valid))
    }

    func testDeliveryWaitsForWindowAndConsumesOnce() throws {
        let inbox = BareumOpenInbox()
        var received: [URL] = []
        let url = try XCTUnwrap(URL(string: "\(scheme)://connect?address=" + valid))
        inbox.receive([url], scheme: scheme)
        inbox.receive([url], scheme: scheme)
        XCTAssertTrue(received.isEmpty)
        inbox.ready { received.append($0.origin) }
        inbox.ready { received.append($0.origin) }
        inbox.receive([url, url], scheme: scheme)
        XCTAssertEqual(received.map(\.absoluteString), ["https://\(valid)/"])
        inbox.receive([url], scheme: scheme)
        XCTAssertEqual(received.count, 2)
    }
}

extension BareumOpenRequestTests {
    func testOpenDecisions() throws {
        let parsed = try XCTUnwrap(request("\(scheme)://connect?address=" + valid))
        let other = try XCTUnwrap(URL(string: "https://other.example.ts.net:7453/"))
        for saved in [true, false] {
            XCTAssertEqual(parsed.action(current: nil, connected: false, saved: saved), saved ? .connect : .ask)
            XCTAssertEqual(parsed.action(current: parsed.origin, connected: true, saved: saved), .front)
            XCTAssertEqual(parsed.action(current: parsed.origin, connected: false, saved: saved), .switchServer)
            for connected in [true, false] {
                XCTAssertEqual(parsed.action(current: other, connected: connected, saved: saved), .switchServer)
            }
        }
    }

    func testExternalNavigationCannotDowngradeOrChangeServer() throws {
        let parsed = try XCTUnwrap(request("\(scheme)://connect?address=" + valid))
        XCTAssertTrue(BareumOpenRequest.allows(parsed.origin, from: parsed.origin))
        for url in ["http://" + valid, "https://other.example.ts.net:7453/",
                    "https://desk-2.example.ts.net:7443/", "https://user@" + valid] {
            XCTAssertFalse(BareumOpenRequest.allows(URL(string: url), from: parsed.origin))
        }
    }
}
