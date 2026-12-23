import Foundation
import Security

struct AccessCode: Codable, Equatable {
    let code: String
    var rejected: Bool

    init(_ code: String, rejected: Bool = false) {
        self.code = code
        self.rejected = rejected
    }
}

protocol AccessCodeStore: AnyObject {
    func get(_ server: Server) throws -> AccessCode?
    func put(_ value: AccessCode?, for server: Server) throws
}

enum AccessAction { case none, ask, edit }

extension AccessCodeStore {
    func automatic(for server: Server, link: String?) throws -> String? {
        if let link { return link }
        guard let saved = try get(server), !saved.rejected else { return nil }
        return saved.code
    }

    func result(for server: Server, code: String, automatic: Bool, status: Int) throws -> AccessAction {
        guard !code.isEmpty, status == 200 || status == 401 else { return .none }
        // 오래된 응답이나 다른 링크의 실패가 새로 저장한 키를 막지 않게 한다.
        guard var saved = try get(server), saved.code == code else {
            return status == 200 && !automatic ? .ask : .none
        }
        let rejected = status == 401
        guard saved.rejected != rejected else { return .none }
        saved.rejected = rejected
        try put(saved, for: server)
        return rejected ? .edit : .none
    }
}

private extension Server {
    var accessAccount: String { id.uuidString + "|" + address }
}

final class MemoryAccessCodes: AccessCodeStore {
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
final class KeychainAccessCodes: AccessCodeStore {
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

    private func identity(_ server: Server) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: server.accessAccount]
    }

    func get(_ server: Server) throws -> AccessCode? {
        var query = identity(server)
        query[kSecMatchSearchList] = [try keychain()]
        query[kSecReturnData] = true
        var object: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &object)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = object as? Data,
              let record = try? JSONDecoder().decode(AccessCode.self, from: data)
        else { throw KeychainFailure(status: errSecDecode) }
        return record
    }

    func put(_ value: AccessCode?, for server: Server) throws {
        let destination = try keychain()
        var query = identity(server)
        query[kSecMatchSearchList] = [destination]
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
            return
        }
        let data = try JSONEncoder().encode(value)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return try check(status) }

        var item = identity(server)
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
