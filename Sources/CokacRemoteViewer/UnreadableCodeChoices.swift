import AppKit

// 이름이 같은 서버도 주소로 구분한다. 긴 목록은 창 안에서 스크롤한다.
final class UnreadableCodeChoices: NSStackView {
    private(set) var choices: [UUID: NSButton] = [:]

    init(_ servers: [Server], width: CGFloat, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        let label = NSTextField(wrappingLabelWithString: Strings.restoreUnreadable)
        label.preferredMaxLayoutWidth = width
        addArrangedSubview(label)

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let rowHeight: CGFloat = 26
        let height = rowHeight * CGFloat(servers.count)
        let rows = NSView(frame: NSRect(x: 0, y: 0, width: width - 20, height: height))
        for (index, server) in servers.enumerated() {
            let title = "\(server.name) — \(server.address)"
            let button = NSButton(checkboxWithTitle: title, target: target, action: action)
            button.state = .off
            button.toolTip = title
            button.cell?.lineBreakMode = .byTruncatingMiddle
            button.frame = NSRect(x: 0, y: height - CGFloat(index + 1) * rowHeight, width: rows.frame.width, height: rowHeight)
            rows.addSubview(button)
            choices[server.id] = button
        }
        scroll.documentView = rows
        addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: min(height, 5 * rowHeight)).isActive = true
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, height - 5 * rowHeight)))
    }

    required init?(coder: NSCoder) { nil }
}
