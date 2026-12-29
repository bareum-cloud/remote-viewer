import XCTest
@testable import CokacRemoteViewer

final class AccessBackupTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "/test.bareumbackup")
    private let server = Server(name: "A", address: "https://example.org/", pinned: true)
    private let password = String(repeating: "한글", count: 5) + " "

    func testRoundTripAndFailureBeforePublish() async throws {
        let codes = MemoryAccessCodes()
        let sample = UUID().uuidString
        codes.put(AccessCode(sample), for: server)
        let backup = try AccessBackup(servers: [server], codes: codes)
        try await backup.write(to: file, password: password.decomposedStringWithCanonicalMapping)
        let decoded = try await AccessBackup.read(from: file, password: password)
        XCTAssertTrue(decoded == backup)
        let raw = try Data(contentsOf: file)
        for value in [sample, password, server.address, server.id.uuidString] {
            XCTAssertNil(raw.range(of: Data(value.utf8)))
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
        XCTAssertThrowsError(try AccessBackup.open(raw, password: String(password.dropLast())))
        XCTAssertThrowsError(try backup.seal(password: "short"))
        XCTAssertThrowsError(try PrivateFile.write(Data(), to: file) { _ in throw CocoaError(.fileWriteUnknown) })
        XCTAssertTrue(try Data(contentsOf: file) == raw)
    }

    func testVersionOneAndLimits() throws {
        // 독립 구현으로 만든 형식 1 표본이다.
        let raw = Data(#"{"format":"bareum-remote-viewer-backup","version":1,"kdf":"PBKDF2-HMAC-SHA256","rounds":600000,"salt":"AAAAAAAAAAAAAAAAAAAAAA==","box":"AAAAAAAAAAAAAAAArERqYSt2+5U/39VDSANce2TKfX8GhF72texXqaAVKi4yIopCLm2DvjD5NyWDUkB1CK8/3btE7Y1KSHiNQM93peLIoXd7AXmx7wRMUDN/A9LbBnSGqMmIjoprHytzvPAevcEtOtpnGTxo24z9Tsuj28mixHEeuBVLgadfQc5qaA=="}"#.utf8)
        let key = String(repeating: "x", count: 10)
        let original = try AccessBackup.open(raw, password: key)
        XCTAssertTrue(original.rows.first?.code == "sample" && original.rows.first?.pinned == true)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
        var box = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(fields["box"] as? String)))
        box[20] ^= 1
        let changes: [String: [Any]] = ["version": [2], "kdf": ["other"], "format": ["other"],
            "rounds": [599999, 600001, 5000001], "salt": [Data(count: 15).base64EncodedString(),
            Data(repeating: 1, count: 16).base64EncodedString()], "box": [box.base64EncodedString()]]
        for (name, values) in changes {
            let initial = fields[name]
            for value in values {
                fields[name] = value
                XCTAssertThrowsError(try AccessBackup.open(JSONSerialization.data(withJSONObject: fields), password: key)) {
                    let expected: AccessBackup.Problem = name == "version" ? .newer : name == "format" ? .wrongFile : .damaged
                    XCTAssertEqual($0 as? AccessBackup.Problem, expected)
                }
            }
            fields[name] = initial
        }
        XCTAssertThrowsError(try AccessBackup.open(Data(count: 1_048_577), password: key))
    }

    func testBackupExplainsRejectedAndUnsavedCodesSeparately() async throws {
        let codes = MemoryAccessCodes()
        let other = Server(name: "B", address: "https://other.example/")
        var rejected = AccessCode("excluded", rejected: true)
        rejected.definite = true
        codes.put(rejected, for: server)
        let backup = try AccessBackup(servers: [server, other], codes: codes)
        XCTAssertEqual(Strings.backupOmissions(backup, korean: true),
                       "접속 코드가 저장되지 않은 서버: B\nA 서버가 거절한 접속 코드는 백업에서 제외합니다.")
        XCTAssertEqual(Strings.backupOmissions(backup, korean: false),
                       "No saved access code: B\nThe backup excludes access codes rejected by A.")
        XCTAssertEqual(backup.codeCount, 0)
        try await backup.write(to: file, password: password)
        let saved = try await AccessBackup.read(from: file, password: password)
        XCTAssertEqual(saved.rows.map(\.name), ["A", "B"])
        XCTAssertTrue(saved.rows.allSatisfy { $0.code == nil })
    }

    func testRejectedMissingAndFailedReads() throws {
        let codes = FaultStore()
        let b = Server(name: "B", address: "https://example.org:444/")
        var rejected = AccessCode("excluded", rejected: true)
        rejected.definite = true
        codes.memory.put(rejected, for: server)
        codes.memory.put(AccessCode("included", rejected: true), for: b)
        let backup = try AccessBackup(servers: [server,b], codes: codes)
        XCTAssertEqual(backup.missingNames, ["A"])
        XCTAssertEqual(Strings.backupOmissions(backup, korean: true), "A 서버가 거절한 접속 코드는 백업에서 제외합니다.")
        XCTAssertEqual(Strings.backupOmissions(backup, korean: false), "The backup excludes access codes rejected by A.")
        XCTAssertEqual(backup.codeCount, 1)
        codes.fault = .read
        XCTAssertThrowsError(try AccessBackup(servers: [server,b], codes: codes))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testCreatingBackupIdentifiesInvalidSavedFieldsWithoutTheirValues() throws {
        let store = ServerStore(file: file.deletingLastPathComponent().appendingPathComponent("servers.json"))
        let codes = MemoryAccessCodes()
        let restore = AccessRestore(store: store, codes: codes, access: AccessLedger())
        let sample = "sample invalid"
        try store.save(server)
        codes.put(AccessCode(sample), for: server)
        XCTAssertThrowsError(try restore.backup()) { error in
            XCTAssertEqual(TransferSheet.text(for: error, restore), error.localizedDescription)
            self.assertValidationMessage(error,
                korean: "「A」 서버에 저장된 접속 코드의 형식이 올바르지 않아 백업할 수 없습니다.",
                english: "Cannot create the backup because the saved access code for “A” has an invalid format.")
        }
        codes.put(nil, for: server)
        var other = Server(name: "B", address: "https://other.example/")
        other.address += "t/synthetic"
        try store.save(other)
        XCTAssertThrowsError(try restore.backup()) { error in
            self.assertValidationMessage(error,
                korean: "「B」 서버에 저장된 주소의 형식이 올바르지 않아 백업할 수 없습니다.",
                english: "Cannot create the backup because the saved address for “B” has an invalid format.")
        }
    }

    func testCreatingBackupIdentifiesDuplicateAddress() throws {
        let duplicate = Server(name: "B", address: server.address)
        XCTAssertThrowsError(try AccessBackup(servers: [server, duplicate], codes: MemoryAccessCodes())) { error in
            self.assertValidationMessage(error,
                korean: "「B」 서버의 주소가 다른 서버와 같아 백업할 수 없습니다.",
                english: "Cannot create the backup because “B” has the same address as another server.")
        }
    }

    private func assertValidationMessage(_ error: Error, korean: String, english: String, line: UInt = #line) {
        XCTAssertEqual(error.localizedDescription, Strings.korean ? korean : english, line: line)
        guard let row = error as? AccessBackup.InvalidRow else {
            return XCTFail("서버 목록 검사 오류가 필요합니다.", line: line)
        }
        XCTAssertEqual(Strings.backupInvalidRow(row, korean: true), korean, line: line)
        XCTAssertEqual(Strings.backupInvalidRow(row, korean: false), english, line: line)
    }
}
