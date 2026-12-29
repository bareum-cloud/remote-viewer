import Foundation
import Security

struct AccessCode: Codable, Equatable {
    let code: String
    var rejected: Bool
    var pending: UUID? // Bareum — 이전 레코드는 미결 없음으로 읽는다.

    var definite: Bool?
    var pendingCount: Int?
    var sentAt: Date?
    var confirmedRejection: Bool { rejected && definite == true }

    init(_ code: String, rejected: Bool = false) {
        self.code = code
        self.rejected = rejected
    }
}

protocol AccessCodeStore: AnyObject {
    func get(_ server: Server) throws -> AccessCode?
    func put(_ value: AccessCode?, for server: Server) throws
}

extension Server {
    var accessAccount: String {
        id.uuidString + "|" + (accessSlot.map { $0.uuidString + "|" } ?? "") + address
    }
}

final class MemoryAccessCodes: RestoreStorage {
    private var journal: Data?
    func hasJournal() -> Bool { journal != nil }
    func readJournal() -> Data? { journal }
    func putJournal(_ data: Data?) { journal = data }

    private var values: [String: AccessCode] = [:]
    func get(_ server: Server) -> AccessCode? { values[server.accessAccount] }
    func put(_ value: AccessCode?, for server: Server) { values[server.accessAccount] = value }
}

struct KeychainFailure: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { Strings.keychainError(status) }
}

/// 자체 서명에는 데이터 보호 키체인의 앱 접근 그룹이 없다.
/// 조회·수정·삭제도 지정한 파일 하나에 한정한다. 기본 검색 목록을 쓰지 않는다.
final class KeychainAccessCodes: RestoreStorage {
    private let service: String
    private var chain: SecKeychain?

    init(keychain: SecKeychain? = nil, service: String = "cloud.bareum.remote.access") {
        chain = keychain
        self.service = service
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainFailure(status: status) }
    }

    private func keychain() throws -> SecKeychain {
        if let chain { return chain }
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Keychains/login.keychain-db").path
        try check(SecKeychainOpen(path, &chain))
        guard let chain else { throw KeychainFailure(status: errSecNoSuchKeychain) }
        return chain
    }

    private func identity(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    func get(_ server: Server) throws -> AccessCode? {
        guard let data = try read(server.accessAccount) else { return nil }
        guard let record = try? JSONDecoder().decode(AccessCode.self, from: data)
        else { throw KeychainFailure(status: errSecDecode) }
        return record
    }

    func hasJournal() throws -> Bool {
        var query = identity("restore")
        query[kSecMatchSearchList] = [try keychain()]
        query[kSecReturnAttributes] = true
        var attributes: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &attributes)
        if status == errSecItemNotFound { return false }
        try check(status)
        return true
    }

    func readJournal() throws -> Data? { try read("restore") }
    func putJournal(_ data: Data?) throws { try write(data, account: "restore") }

    private func read(_ account: String) throws -> Data? {
        var query = identity(account)
        query[kSecMatchSearchList] = [try keychain()]
        query[kSecReturnData] = true
        var object: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &object)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = object as? Data else { throw KeychainFailure(status: errSecDecode) }
        return data
    }

    func put(_ value: AccessCode?, for server: Server) throws {
        try write(value.map { try JSONEncoder().encode($0) }, account: server.accessAccount)
    }

    private func write(_ data: Data?, account: String) throws {
        let destination = try keychain()
        var query = identity(account)
        query[kSecMatchSearchList] = [destination]
        guard let data else {
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
            return
        }
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return try check(status) }

        var item = identity(account)
        item[kSecUseKeychain] = destination
        item[kSecValueData] = data
        var access: SecAccess?
        // nil 신뢰 목록은 생성한 앱 하나만 확인 없이 읽을 수 있게 한다.
        try check(SecAccessCreate(service as CFString, nil, &access))
        guard let access else { throw KeychainFailure(status: errSecAuthFailed) }
        item[kSecAttrAccess] = access
        try check(SecItemAdd(item as CFDictionary, nil))
    }
}
