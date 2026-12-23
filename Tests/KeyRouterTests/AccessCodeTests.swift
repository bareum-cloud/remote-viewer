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

    func testRejectOnlyMatchingSavedValueAndPreferLink() throws {
        let store: AccessCodeStore = MemoryAccessCodes()
        try store.put(AccessCode(sample), for: server)
        for status in [0, 200, 403, 429, 503] {
            XCTAssertEqual(try store.result(for: server, code: sample, automatic: true, status: status), .none)
            XCTAssertNotNil(try store.automatic(for: server, link: nil))
        }
        XCTAssertEqual(try store.result(for: server, code: "different", automatic: true, status: 401), .none)
        XCTAssertEqual(try store.result(for: server, code: sample, automatic: true, status: 401), .edit)
        XCTAssertNil(try store.automatic(for: server, link: nil))
        XCTAssertTrue(try store.automatic(for: server, link: "replacement") == "replacement")
        XCTAssertEqual(try store.result(for: server, code: "new", automatic: false, status: 401), .none)
        XCTAssertEqual(try store.result(for: server, code: "new", automatic: false, status: 200), .ask)
        XCTAssertTrue(try store.get(server)?.rejected == true)
        XCTAssertEqual(try store.result(for: server, code: sample, automatic: false, status: 200), .none)
        XCTAssertTrue(try store.get(server)?.rejected == false)
    }
}
