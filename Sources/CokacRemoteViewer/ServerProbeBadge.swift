import AppKit

enum ServerProbeBadge {
    static func make(_ status: ServerProbe.Status) -> NSTextField {
        let title: String
        let color: NSColor
        let help: String
        switch status {
        case .online:
            title = "켜짐"; color = .systemGreen; help = "서버가 응답했습니다."
        case .offline:
            title = "꺼짐"; color = .systemRed; help = "서버가 연결을 받지 않거나 응답하지 않았습니다."
        case let .unknownHTTP(code):
            title = "확인 못 함"; color = .systemOrange; help = "상태 요청에 HTTP \(code) 응답이 왔습니다."
        case let .unknownNetwork(code):
            title = "확인 못 함"; color = .systemOrange
            help = URLError(.init(rawValue: code)).localizedDescription
        case .invalidAddress:
            title = "확인 못 함"; color = .systemOrange; help = "서버 주소를 읽지 못했습니다."
        }
        let label = NSTextField(labelWithString: "● \(title)")
        label.font = .preferredFont(forTextStyle: .caption1)
        label.textColor = color
        label.toolTip = help
        label.setAccessibilityLabel(title)
        label.setAccessibilityHelp(help)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }
}
