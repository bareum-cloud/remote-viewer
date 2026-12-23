import AppKit

enum ServerProbeBadge {
    static func make(_ status: ServerProbe.Status) -> NSTextField {
        let title: String
        let color: NSColor
        let help: String
        switch status {
        case .online:
            title = Strings.online; color = .systemGreen; help = Strings.onlineHelp // Bareum
        case .offline:
            title = Strings.offline; color = .systemRed; help = Strings.offlineHelp // Bareum
        case let .unknownHTTP(code):
            title = Strings.unknown; color = .systemOrange; help = Strings.probeHTTP(code) // Bareum
        case let .unknownNetwork(code):
            title = Strings.unknown; color = .systemOrange // Bareum
            help = RemoteSession.explain(NSError(domain: NSURLErrorDomain, code: code))
        case .invalidAddress:
            title = Strings.unknown; color = .systemOrange; help = Strings.invalidProbeAddress // Bareum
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
