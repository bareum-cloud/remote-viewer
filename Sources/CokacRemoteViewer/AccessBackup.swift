import CommonCrypto
import CryptoKit
import Foundation
import Security

struct AccessBackup: Equatable, Sendable {
    enum Problem: Error { case wrongFile, newer, damaged, shortPassword, encryption }

    struct InvalidRow: LocalizedError {
        enum Reason { case address, duplicateAddress, code }
        let name: String
        let reason: Reason

        var errorDescription: String? { Strings.backupInvalidRow(self) }
    }

    struct Row: Codable, Equatable, Sendable {
        let name: String
        let address: String
        let kind: Server.Kind
        let languageKey: LanguageKey
        let pinned: Bool
        let code: String?

        var server: Server {
            Server(name: name, address: address, kind: kind, languageKey: languageKey, pinned: pinned)
        }
    }

    let rows: [Row]
    // 거절 여부는 백업 전 안내에만 쓴다. 파일과 쓰기 검증의 비교 대상은 서버와 코드뿐이다.
    private(set) var rejectedAddresses = Set<String>()
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.rows == rhs.rows }

    var missingNames: [String] { rows.filter { $0.code == nil }.map(\.name) }
    var codeCount: Int { rows.count - missingNames.count }

    init(servers: [Server], codes: AccessCodeStore) throws {
        var rejected = Set<String>()
        try self.init(rows: servers.map { server in
            var record = try codes.get(server)
            if record?.confirmedRejection == true {
                rejected.insert(server.address)
                record = nil
            }
            return Row(name: server.name, address: server.address, kind: server.kind, languageKey: server.languageKey,
                       pinned: server.pinned, code: record?.code)
        })
        rejectedAddresses = rejected
    }

    init(rows: [Row]) throws {
        var addresses = Set<String>()
        for row in rows {
            guard HostAddress.parse(row.address)?.originText == row.address else {
                throw InvalidRow(name: row.name, reason: .address)
            }
            guard addresses.insert(row.address).inserted else {
                throw InvalidRow(name: row.name, reason: .duplicateAddress)
            }
            if let code = row.code, !AccessDraft.valid(code) {
                throw InvalidRow(name: row.name, reason: .code)
            }
        }
        self.rows = rows
    }

    private static let sizeLimit = 1 << 20
    private static let format = "bareum-remote-viewer-backup"
    private static let kdf = "PBKDF2-HMAC-SHA256"
    private static let rounds = 600_000

    private struct Header: Decodable {
        let format: String
        let version: Int
    }

    private struct Envelope: Codable {
        let format: String
        let version: Int
        let kdf: String
        let rounds: Int
        let salt: Data
        var box: Data

        var aad: Data {
            Data([format, String(version), kdf, String(rounds), salt.base64EncodedString()].joined(separator: "\n").utf8)
        }

        func key(_ password: String) throws -> SymmetricKey {
            let bytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
            guard !bytes.isEmpty else { throw Problem.shortPassword }
            var output = [UInt8](repeating: 0, count: 32)
            let status = bytes.withUnsafeBytes { raw in
                salt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), raw.bindMemory(to: Int8.self).baseAddress,
                                          bytes.count, saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &output, 32)
                }
            }
            guard status == kCCSuccess else { throw Problem.encryption }
            return SymmetricKey(data: output)
        }
    }

    func seal(password: String) throws -> Data {
        guard password.count >= 10 else { throw Problem.shortPassword }
        var salt = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &salt) == errSecSuccess else { throw Problem.encryption }
        var envelope = Envelope(format: Self.format, version: 1, kdf: Self.kdf, rounds: Self.rounds,
                                salt: Data(salt), box: Data())
        let sealed = try AES.GCM.seal(JSONEncoder().encode(rows), using: envelope.key(password),
                                      authenticating: envelope.aad)
        guard let box = sealed.combined else { throw Problem.encryption }
        envelope.box = box
        let data = try JSONEncoder().encode(envelope)
        guard data.count <= Self.sizeLimit else { throw Problem.damaged }
        return data
    }

    static func open(_ data: Data, password: String) throws -> AccessBackup {
        guard data.count <= sizeLimit else { throw Problem.damaged }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format
        else { throw Problem.wrongFile }
        guard header.version <= 1 else { throw Problem.newer }
        do {
            let envelope = try decoder.decode(Envelope.self, from: data)
            guard envelope.version == 1, envelope.kdf == kdf, (rounds...5_000_000).contains(envelope.rounds),
                  envelope.salt.count == 16 else { throw Problem.damaged }
            let box = try AES.GCM.SealedBox(combined: envelope.box)
            let clear = try AES.GCM.open(box, using: envelope.key(password), authenticating: envelope.aad)
            return try AccessBackup(rows: decoder.decode([Row].self, from: clear))
        } catch { throw Problem.damaged }
    }

    private static func load(_ file: URL, password: String) throws -> AccessBackup {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= sizeLimit, let part = try handle.read(upToCount: sizeLimit + 1 - data.count), !part.isEmpty {
            data.append(part)
        }
        return try open(data, password: password)
    }

    static func read(from file: URL, password: String) async throws -> AccessBackup {
        try await Task.detached { try load(file, password: password) }.value
    }

    func write(to file: URL, password: String) async throws {
        try await Task.detached {
            try PrivateFile.write(seal(password: password), to: file) { temporary in
                guard try Self.load(temporary, password: password) == self else { throw Problem.damaged }
            }
        }.value
    }
}
