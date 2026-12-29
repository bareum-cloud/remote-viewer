import Darwin
import Foundation

/// 저장한 서버 하나. 주소는 origin 만 담는다(접속 코드는 키체인에 따로 저장한다).
struct Server: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case mac, windows

        var label: String { self == .mac ? "Mac" : "Windows" }
        var defaultLanguageKey: LanguageKey { self == .mac ? .auto : .lang1 } // Bareum
    }

    var id = UUID()
    var accessSlot: UUID? // Bareum — 읽지 못한 항목을 보존한 채 새 코드로 바꾼 경우만 쓴다.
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
    init(from decoder: Decoder) throws { // Bareum
        try self.init(from: decoder, legacyList: false) // Bareum
    } // Bareum

    fileprivate init(from decoder: Decoder, legacyList: Bool) throws { // Bareum
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        accessSlot = try box.decodeIfPresent(UUID.self, forKey: .accessSlot) // Bareum
        name = try box.decode(String.self, forKey: .name)
        address = try box.decode(String.self, forKey: .address)
        kind = try box.decodeIfPresent(Kind.self, forKey: .kind) ?? .mac
        languageKey = try box.decodeIfPresent(LanguageKey.self, forKey: .languageKey) ?? (legacyList && kind == .mac ? .controlOptionSpace : kind.defaultLanguageKey) // Bareum
        pinned = try box.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        // 코드가 든 주소를 적어 두었으면 읽는 자리에서 뗀다.
        // 저장할 때는 항상 origin을 쓴다. 예전 목록의 생략된 포트만 원본 기본값으로 복원한다.
        if let parsed = HostAddress.parse(address, defaultPort: HostDefaults.originalPort) { address = parsed.originText }
    }
}

/// 서버 목록과 최근 접속. 파일 하나(0600)에 담고 바뀔 때마다 통째로 바꿔 쓴다.
final class ServerStore {
    enum Problem: LocalizedError {
        case duplicate(String)
        case cannotSave

        var errorDescription: String? {
            switch self {
            case let .duplicate(name): return Strings.duplicate(name) // Bareum
            case .cannotSave: return Strings.cannotSave // Bareum
            }
        }
    }

    private struct Contents: Codable {
        var servers: [Server] = []
        var recent: [String] = []
        var formatVersion: Int? = ServerListMigration.version // Bareum

        init() {}

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            formatVersion = try box.decodeIfPresent(Int.self, forKey: .formatVersion) // Bareum
            var rows = try box.nestedUnkeyedContainer(forKey: .servers) // Bareum
            while !rows.isAtEnd { // Bareum
                servers.append(try Server(from: rows.superDecoder(), legacyList: formatVersion == nil)) // Bareum
            } // Bareum
            recent = (try box.decodeIfPresent([String].self, forKey: .recent) ?? [])
                .compactMap { HostAddress.parse($0, defaultPort: HostDefaults.originalPort)?.originText }
        }
    }

    static let recentLimit = 8

    let restoreState = RestoreState() // Bareum
    let file: URL
    private var slots: AccessSlots { AccessSlots(file: file.appendingPathExtension("slots")) } // Bareum
    var onChange: (() -> Void)?
    /// 깨진 파일을 옆으로 옮겼으면 그 이름. 화면이 한 번 알린다.
    private(set) var setAside: String?
    private(set) var migrationFailed = false // Bareum
    private enum ListState { case loaded, missing, setAside, unreadable }
    private var listState = ListState.unreadable
    var listAvailable: Bool {
        listState == .loaded || ((listState == .missing || listState == .setAside) && restoreState.status != .blocked)
    }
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
        try restoreState.check(server.id) // Bareum
        if let other = contents.servers.first(where: { $0.address == server.address && $0.id != server.id }) {
            throw Problem.duplicate(other.name)
        }
        // 위치는 복원만 바꾼다. 지운 서버의 사본을 다시 등록해도 지난 위치를 되살리지 않는다.
        var server = server
        server.accessSlot = self.server(id: server.id)?.accessSlot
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
        try restoreState.check(id) // Bareum
        let hasSlot = server(id: id)?.accessSlot != nil // Bareum
        try change { contents in
            let address = contents.servers.first { $0.id == id }?.address
            contents.servers.removeAll { $0.id == id }
            contents.recent.removeAll { $0 == address }
        }
        if hasSlot {
            // 목록 삭제는 끝났으므로 키 삭제도 계속한다. 남은 위치는 다음에 목록을 읽을 때 정리한다.
            do { try slots.write(contents.servers) }
            catch { Log.write("access slot cleanup pending: \((error as NSError).code)") }
        }
    }

    func setPinned(_ pinned: Bool, id: UUID) throws {
        try restoreState.check(id) // Bareum
        try change { contents in
            guard let index = contents.servers.firstIndex(where: { $0.id == id }) else { return }
            contents.servers[index].pinned = pinned
        }
    }

    // Bareum — 목록과 위치는 따로 쓴다. 두 쓰기 사이에 중단돼도 복원 기록으로 되돌린다.
    func restoreServers(adding: [Server] = [], removing: Set<UUID> = [], replacing: [Server] = []) throws {
        if !adding.isEmpty || !removing.isEmpty {
            try change { contents in
                contents.servers.removeAll { removing.contains($0.id) }
                contents.servers.append(contentsOf: adding)
            }
        }
        guard !replacing.isEmpty else { return }
        guard !locked, listAvailable else { throw Problem.cannotSave }
        var next = contents.servers
        for server in replacing {
            guard let index = next.firstIndex(where: { $0.id == server.id }) else { throw AccessRestore.Problem.stale }
            next[index].accessSlot = server.accessSlot
        }
        try slots.write(next)
        contents.servers = next
        onChange?()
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
        guard listAvailable || restoreState.status != .blocked else { throw AccessRestore.Problem.unfinished } // Bareum
        var next = contents
        edit(&next)
        do {
            try write(next)
        } catch {
            Log.write("server list not saved: \((error as NSError).domain) \((error as NSError).code)")
            throw Problem.cannotSave
        }
        contents = next
        listState = .loaded // Bareum
        onChange?()
    }

    func requireLoadedList(existing: Bool = false, allowSetAside: Bool = false) throws { // Bareum
        // 기존 서버를 되돌릴 때는 처음 읽은 뒤 사라지거나 달라진 목록도 확인한다.
        guard existing || listState != .loaded else { return }
        let previous = contents
        load()
        let empty = listState == .missing || (allowSetAside && listState == .setAside)
        guard listState == .loaded || (!existing && empty) else {
            throw AccessRestore.Problem.unfinished
        }
        if contents.servers != previous.servers || contents.recent != previous.recent { onChange?() }
    }

    private func load() {
        let data: Data
        listState = .unreadable
        let result = readSaved {
            try savedData(at: file).map { (try JSONDecoder().decode(Contents.self, from: $0), $0) }
        }
        switch result {
        case let .value(pair):
            var next = pair.0
            do { try slots.load(into: &next.servers) } // Bareum
            catch {
                locked = true
                Log.write("access slots not loaded: \((error as NSError).code)")
                return
            }
            (contents, data) = (next, pair.1)
        case .missing:
            checkMissingList() // Bareum
            return
        case let .unreadable(error) where error is DecodingError:
            moveAside()
            return
        case let .unreadable(error):
            locked = true
            Log.write("server list not read: \((error as NSError).domain) \((error as NSError).code)")
            return
        }
        setAside = nil
        locked = false
        migrationFailed = false
        if contents.formatVersion == nil {
            migrateLegacyList()
            if !migrationFailed { listState = .loaded }
            return
        }
        listState = .loaded
        // 손으로 넣은 파일의 권한과 주소에 든 코드를 여기서 바로잡는다.
        do {
            if try encoded(contents) != data { try write(contents) }
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            Log.write("server list not tidied: \((error as NSError).domain) \((error as NSError).code)")
        }
    }

    private func checkMissingList() { // Bareum
        do {
            let names = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
            let name = names.sorted().last { $0.hasPrefix("servers.broken-") && $0.hasSuffix(".json") }
            startEmptyList(setAside: name)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            startEmptyList()
        } catch {
            locked = true
            Log.write("server list folder not read: \((error as NSError).domain) \((error as NSError).code)")
        }
    }

    private func startEmptyList(setAside name: String? = nil) {
        contents = Contents()
        setAside = name
        listState = name == nil ? .missing : .setAside
        locked = false
        migrationFailed = false
    }

    private func migrateLegacyList() { // Bareum
        do {
            var backup = contents
            for index in backup.servers.indices where HostAddress.parse(backup.servers[index].address) == nil {
                backup.servers[index].address = ""
            }
            try write(backup, to: ServerListMigration.backupURL(nextTo: file))
            var next = contents
            next.servers = ServerListMigration.upgrade(next.servers)
            next.formatVersion = ServerListMigration.version
            try write(next)
            contents = next
        } catch {
            locked = true
            migrationFailed = true
            Log.write("server list migration not saved: \((error as NSError).domain) \((error as NSError).code)")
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
            startEmptyList(setAside: name)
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
        var list = contents
        list.servers = AccessSlots.listRows(contents.servers) // Bareum
        return try encoder.encode(list)
    }

    /// 처음부터 0600 인 새 파일에 다 쓴 뒤 이름을 바꾼다. 중간에 꺼져도 옛 파일이 온전하다.
    private func write(_ contents: Contents, to destination: URL? = nil) throws { // Bareum
        try PrivateFile.write(encoded(contents), to: destination ?? file) // Bareum
    }
}
