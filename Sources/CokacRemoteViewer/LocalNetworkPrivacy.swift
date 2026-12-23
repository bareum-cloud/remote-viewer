import Darwin
import Dispatch

enum LocalNetworkPrivacy {
    /// TN3179의 방법으로 허용 창을 요청한다. UDP connect는 자료를 보내지 않는다.
    static func request() {
        DispatchQueue.global(qos: .userInitiated).async {
            var results: [Int32] = []
            defer { Log.write("local network request attempted=\(results.count) errno=\(results)") }
            var interfaces: UnsafeMutablePointer<ifaddrs>?
            guard getifaddrs(&interfaces) == 0, let first = interfaces else { return }
            defer { freeifaddrs(first) }

            for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
                let interface = entry.pointee
                guard interface.ifa_flags & UInt32(IFF_BROADCAST) != 0,
                      let address = interface.ifa_addr,
                      address.pointee.sa_family == AF_INET6,
                      address.pointee.sa_len >= MemoryLayout<sockaddr_in6>.size else { continue }
                var endpoint = UnsafeRawPointer(address).load(as: sockaddr_in6.self)
                let linkLocal = withUnsafeBytes(of: endpoint.sin6_addr) {
                    $0[0] == 0xfe && $0[1] & 0xc0 == 0x80
                }
                guard linkLocal else { continue }
                endpoint.sin6_port = UInt16(9).bigEndian
                if endpoint.sin6_scope_id == 0 { endpoint.sin6_scope_id = if_nametoindex(interface.ifa_name) }
                for _ in 0..<2 {
                    withUnsafeMutableBytes(of: &endpoint.sin6_addr) { bytes in
                        bytes[8...].copyBytes(from: (0..<8).map { _ in UInt8.random(in: .min ... .max) })
                    }
                    if let result = request(at: endpoint) { results.append(result) }
                }
            }
        }
    }

    private static func request(at endpoint: sockaddr_in6) -> Int32? {
        let descriptor = socket(AF_INET6, SOCK_DGRAM, 0)
        guard descriptor >= 0 else { return nil }
        defer { _ = close(descriptor) }
        return withUnsafePointer(to: endpoint) { address in
            address.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t($0.pointee.sa_len)) == 0 ? 0 : errno
            }
        }
    }
}
