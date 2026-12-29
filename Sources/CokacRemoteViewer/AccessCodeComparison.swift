import Foundation

extension AccessCode {
    // 양쪽 다 사용자가 입력한 후보이므로 받는 앱의 DirectNetworkConfig 규칙을 양쪽에 적용한다.
    // 정규화한 값이 발급 가능한 여섯 자리가 아니면 원래 바이트가 같아야 한다.
    static func equivalent(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return lhs == nil && rhs == nil }
        if lhs.utf8.elementsEqual(rhs.utf8) { return true }
        guard let short = shortCode(lhs) else { return false }
        return short == shortCode(rhs)
    }

    private static func shortCode(_ candidate: String) -> String? {
        guard candidate.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let compact = candidate.uppercased().filter { !" \t\r\n-".contains($0) }
            .replacingOccurrences(of: "O", with: "0")
            .replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "L", with: "1")
        guard compact.utf8.count == 6, compact.allSatisfy({ "0123456789ABCDEFGHJKMNPQRSTVWXYZ".contains($0) })
        else { return nil }
        return compact
    }
}
