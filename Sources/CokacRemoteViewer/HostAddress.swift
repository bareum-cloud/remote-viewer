import Darwin
import Foundation
import SystemConfiguration

enum HostDefaults {
    static let originalPort = 7443
    static let remotePorts = [originalPort, 7453]
    static let defaultPort = originalPort
    static let lanPorts = [7444, 7454]
    static let lanPortsText = lanPorts.map(String.init).joined(separator: ", ")
    static let loginCookies: Set<String> = ["tr_direct", "__Host-bareum-remote", "bareum-remote-lan"]

    static func matches(_ cookie: HTTPCookie, host: String) -> Bool {
        loginCookies.contains(cookie.name) &&
            cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) == host
    }
}

/// 사람이 적은 주소를 「여는 주소(origin)」와 「접속 코드」로 나눈 것.
/// 코드는 이 값 안에만 있고 origin 에는 들어가지 않으므로, origin 만 저장 · 표시 · 기록하면 된다.
struct HostAddress: Equatable {
    /// `scheme://host[:port]/` — 경로 · 질의 · 사용자 정보가 없다.
    let origin: URL
    let code: String?

    var originText: String { origin.absoluteString }
    var host: String { Self.bareHost(origin) }

    /// 목록에 보일 짧은 모양. 스킴과 끝의 `/` 를 뺀다.
    static func displayText(_ originText: String) -> String {
        guard let url = URL(string: originText), let host = url.host else { return originText }
        let shownHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return url.port.map { "\(shownHost):\($0)" } ?? shownHost
    }

    /// 스킴을 적으면 그대로 연다. 생략하면 두 앱의 LAN 포트만 HTTP로 연다.
    static func parse(_ raw: String, defaultPort: Int = HostDefaults.defaultPort) -> HostAddress? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let hasScheme = text.contains("://")
        if !hasScheme {
            if isIPv6(text) { text = "[\(text)]" }
            text = "https://" + text
        }
        guard let parts = URLComponents(string: text),
              var scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        var port = parts.port
        if let port, !(1...65535).contains(port) { return nil }
        if !hasScheme {
            if let port, HostDefaults.lanPorts.contains(port) { scheme = "http" }
            if port == nil { port = defaultPort }
        }
        if port == (scheme == "https" ? 443 : 80) { port = nil }

        var clean = URLComponents()
        clean.scheme = scheme
        clean.host = host
        clean.port = port
        clean.path = "/"
        guard let origin = clean.url else { return nil }
        return HostAddress(origin: origin, code: code(in: parts))
    }

    private static func code(in parts: URLComponents) -> String? {
        var found: String?
        if parts.path.lowercased().hasPrefix("/t/") {
            found = parts.path.dropFirst(3).split(separator: "/").first.map(String.init)
        }
        if found == nil {
            found = parts.queryItems?.first { $0.name.lowercased() == "token" }?.value
        }
        guard let code = found?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty else { return nil }
        return code
    }

    private static func isIPv6(_ text: String) -> Bool {
        var address = in6_addr()
        return inet_pton(AF_INET6, text, &address) == 1
    }

    private static func bareHost(_ url: URL) -> String {
        (url.host ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }
}

/// 이 Mac 자신을 가리키는 주소인지 본다. 자기 자신에게 붙으면 호스트가 만든 키를 이 앱이
/// 다시 잡아 보내 끝없이 돈다.
enum ThisMac {
    /// 이름을 풀어야 하므로 기다릴 수 있다. 주 스레드에서 부르지 않는다.
    static func isSelf(_ host: String) -> Bool {
        isSelf(host, names: names(), local: interfaceAddresses(), resolve: resolve)
    }

    static func isSelf(_ host: String, names: Set<String>, local: Set<String>,
                       resolve: (String) -> [String]) -> Bool {
        let name = normalized(host)
        if name == "localhost" || name.hasSuffix(".localhost") || names.contains(name) { return true }
        return resolve(name).contains { isLoopback($0) || local.contains($0) }
    }

    private static func normalized(_ name: String) -> String {
        var name = name.lowercased()
        while name.hasSuffix(".") { name.removeLast() }
        return name
    }

    /// 루프백과 「아무 주소」(0.0.0.0 · ::). 뒤의 것에 붙어도 이 Mac 으로 온다.
    private static func isLoopback(_ address: String) -> Bool {
        address.hasPrefix("127.") || address.hasPrefix("0.") || address == "::1" || address == "::"
    }

    private static func names() -> Set<String> {
        var found = Set<String>()
        var buffer = [CChar](repeating: 0, count: 256)
        if gethostname(&buffer, buffer.count - 1) == 0 { found.insert(normalized(String(cString: buffer))) }
        if let local = SCDynamicStoreCopyLocalHostName(nil) as String? {
            found.insert(normalized(local))
            found.insert(normalized(local) + ".local")
        }
        found.remove("")
        return found
    }

    private static func interfaceAddresses() -> Set<String> {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var found = Set<String>()
        var next = head
        while let item = next {
            if let address = item.pointee.ifa_addr, let text = text(of: address) { found.insert(text) }
            next = item.pointee.ifa_next
        }
        return found
    }

    private static func resolve(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        var head: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &head) == 0 else { return [] }
        defer { freeaddrinfo(head) }
        var found: [String] = []
        var next = head
        while let item = next {
            if let address = item.pointee.ai_addr, let text = text(of: address) { found.append(text) }
            next = item.pointee.ai_next
        }
        return found
    }

    /// 범위(`%en0`)를 빼고, IPv4 를 담은 IPv6 는 IPv4 로 적는다.
    private static func text(of address: UnsafePointer<sockaddr>) -> String? {
        let family = Int32(address.pointee.sa_family)
        guard family == AF_INET || family == AF_INET6 else { return nil }
        let length = socklen_t(family == AF_INET ? MemoryLayout<sockaddr_in>.size : MemoryLayout<sockaddr_in6>.size)
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, length, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        var text = String(cString: buffer)
        if let scope = text.firstIndex(of: "%") { text = String(text[..<scope]) }
        if text.hasPrefix("::ffff:"), text.contains(".") { text = String(text.dropFirst(7)) }
        return text
    }
}
