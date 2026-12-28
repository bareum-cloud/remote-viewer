import AppKit

/// 바깥에서 받은 원문은 보관하지 않는다. 검증된 호스트와 포트로만 새 주소를 만든다.
struct BareumOpenRequest {
    let origin: URL

    static func scheme(in info: [String: Any]?) -> String? {
        guard let types = info?["CFBundleURLTypes"] as? [[String: Any]], types.count == 1,
              let schemes = types[0]["CFBundleURLSchemes"] as? [String], schemes.count == 1 else { return nil }
        return schemes[0]
    }

    init?(url: URL, scheme: String) {
        // 디코딩이나 주소 정규화 전에 사용자 정보, 경로, 추가 질의, 조각까지 함께 걸러낸다.
        let raw = url.absoluteString
        let prefix = scheme + "://connect?address="
        guard raw.utf8.count <= prefix.utf8.count + 253 + 5, raw.hasPrefix(prefix) else { return nil }
        let parts = raw.dropFirst(prefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, HostDefaults.remotePorts.contains(where: { String($0) == parts[1] }),
              parts[0].utf8.count <= 253 else { return nil }
        let labels = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 4, labels.allSatisfy({ label in
            (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        let host = parts[0].lowercased()
        guard host.hasSuffix(".ts.net"), let origin = URL(string: "https://\(host):\(parts[1])/") else { return nil }
        self.origin = origin
    }
}

/// 창 하나에 시작 중 받은 마지막 유효 요청 하나만 넘긴다.
final class BareumOpenInbox {
    private var pending: BareumOpenRequest?
    private var deliver: ((BareumOpenRequest) -> Void)?

    func receive(_ urls: [URL], scheme: String) {
        guard urls.count == 1, let request = BareumOpenRequest(url: urls[0], scheme: scheme) else { return }
        if let deliver { deliver(request) } else { pending = request }
    }

    func ready(_ deliver: @escaping (BareumOpenRequest) -> Void) {
        self.deliver = deliver
        if let request = pending {
            pending = nil
            deliver(request)
        }
    }
}
