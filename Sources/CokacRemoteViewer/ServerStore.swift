import Darwin
import Foundation

/// 저장한 서버 하나. 주소는 origin 만 담는다(접속 코드는 어디에도 저장하지 않는다).
struct Server: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case mac, windows

        var label: String { self == .mac ? "Mac" : "Windows" }
        var defaultLanguageKey: LanguageKey { self == .mac ? .controlOptionSpace : .lang1 }
    }

    var id = UUID()
    var name: String
    var address: String
    var kind: Kind = .mac
    var languageKey: LanguageKey
    var pinned = false

    init(name: String, address: String, kind: Kind = .mac, languageKey: LanguageKey? = nil, pinned: Bool = false) {
        self.name = name
        self.address = address
        self.kind = kind
        self.languageKey = languageKey ?? kind.defaultLanguageKey
        self.pinned = pinned
    }

    /// 손으로 만든 파일도 읽는다: 이름과 주소만 있으면 나머지는 기본값이다.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try box.decode(String.self, forKey: .name)
        address = try box.decode(String.self, forKey: .address)
        kind = try box.decodeIfPresent(Kind.self, forKey: .kind) ?? .mac
        languageKey = try box.decodeIfPresent(LanguageKey.self, forKey: .languageKey) ?? kind.defaultLanguageKey
        pinned = try box.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        // 코드가 든 주소를 적어 두었으면 읽는 자리에서 뗀다.
        if let parsed = HostAddress.parse(address) { address = parsed.originText }
    }
}

/// 서버 목록과 최근 접속. 파일 하나(0600)에 담고 바뀔 때마다 통째로 바꿔 쓴다.
final class ServerStore {
    enum Problem: LocalizedError {
        case duplicate(String)
        case cannotSave

        var errorDescription: String? {
            switch self {
            case let .duplicate(name): return "같은 주소가 이미 「\(name)」(으)로 목록에 있습니다."
            case .cannotSave: return "서버 목록을 저장하지 못했습니다. 디스크 여유 공간과 폴더 권한을 확인해 주세요."
            }
        }
    }

    private struct Contents: Codable {
        var servers: [Server] = []
        var recent: [String] = []

        init() {}

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            servers = try box.decode([Server].self, forKey: .servers)
            recent = (try box.decodeIfPresent([String].self, forKey: .recent) ?? [])
                .compactMap { HostAddress.parse($0)?.originText }
        }
    }

    static let recentLimit = 8

    let file: URL
    var onChange: (() -> Void)?
    /// 깨진 파일을 옆으로 옮겼으면 그 이름. 화면이 한 번 알린다.
    private(set) var setAside: String?
    private var contents = Contents()
    private var locked = false

    init(file: URL = AppInfo.dataDirectory.appendingPathComponent("servers.json")) {
        self.file = file
        load()
    }

    /// 고정한 것이 위로, 그 안에서는 더한 차례대로.
    var servers: [Server] { contents.servers.filter(\.pinned) + contents.servers.filter { !$0.pinned } }

    /// 목록에 없는 최근 접속만.
    var recent: [String] {
        let saved = Set(contents.servers.map(\.address))
        return contents.recent.filter { !saved.contains($0) }
    }

    func server(id: UUID) -> Server? { contents.servers.first { $0.id == id } }
    func server(address: String) -> Server? { contents.servers.first { $0.address == address } }

    /// 새 서버면 더하고, 같은 id 가 있으면 고친다.
    func save(_ server: Server) throws {
        if let other = contents.servers.first(where: { $0.address == server.address && $0.id != server.id }) {
            throw Problem.duplicate(other.name)
        }
        try change { contents in
            if let index = contents.servers.firstIndex(where: { $0.id == server.id }) {
                contents.servers[index] = server
            } else {
                contents.servers.append(server)
            }
        }
    }

    /// 지운 서버가 「최근 접속」으로 되살아나지 않게 그 주소도 함께 뺀다.
    func remove(id: UUID) throws {
        try change { contents in
            let address = contents.servers.first { $0.id == id }?.address
            contents.servers.removeAll { $0.id == id }
            contents.recent.removeAll { $0 == address }
        }
    }

    func setPinned(_ pinned: Bool, id: UUID) throws {
        try change { contents in
            guard let index = contents.servers.firstIndex(where: { $0.id == id }) else { return }
            contents.servers[index].pinned = pinned
        }
    }

    func addRecent(_ address: String) throws {
        try change { contents in
            contents.recent.removeAll { $0 == address }
            contents.recent.insert(address, at: 0)
            contents.recent = Array(contents.recent.prefix(Self.recentLimit))
        }
    }

    func removeRecent(_ address: String) throws {
        try change { $0.recent.removeAll { $0 == address } }
    }

    // MARK: - 파일

    /// 저장에 성공한 것만 화면에 반영한다. 실패하면 앞의 목록이 그대로 남는다.
    private func change(_ edit: (inout Contents) -> Void) throws {
        guard !locked else { throw Problem.cannotSave }
        var next = contents
        edit(&next)
        do {
            try write(next)
        } catch {
            Log.write("server list not saved: \((error as NSError).domain) \((error as NSError).code)")
            throw Problem.cannotSave
        }
        contents = next
        onChange?()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let data: Data
        do {
            data = try Data(contentsOf: file)
            contents = try JSONDecoder().decode(Contents.self, from: data)
        } catch {
            moveAside()
            return
        }
        // 손으로 넣은 파일의 권한과 주소에 든 코드를 여기서 바로잡는다.
        do {
            if try encoded(contents) != data { try write(contents) }
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            Log.write("server list not tidied: \((error as NSError).domain) \((error as NSError).code)")
        }
    }

    private func moveAside() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "servers.broken-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(4)).json"
        do {
            try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(name))
            setAside = name
            Log.write("server list unreadable, moved to \(name)")
        } catch {
            // 옮기지 못한 파일을 빈 목록으로 덮어쓰지 않는다.
            locked = true
            Log.write("server list unreadable and could not be moved aside")
        }
    }

    private func encoded(_ contents: Contents) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(contents)
    }

    /// 처음부터 0600 인 새 파일에 다 쓴 뒤 이름을 바꾼다. 중간에 꺼져도 옛 파일이 온전하다.
    private func write(_ contents: Contents) throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let temporary = folder.appendingPathComponent(".servers-\(UUID().uuidString).tmp")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try handle.write(contentsOf: encoded(contents))
            try handle.synchronize()
            try handle.close()
            guard rename(temporary.path, file.path) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }
}
