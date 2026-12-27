import AppKit

final class BareumCapsLockIndicator: NSVisualEffectView {
    static func update(in content: NSView?, enabled: Bool) {
        guard let content else { return }
        let current = content.subviews.first { $0 is BareumCapsLockIndicator }
        guard enabled else {
            current?.removeFromSuperview()
            return
        }
        guard current == nil else { return }

        let indicator = BareumCapsLockIndicator()
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.material = .hudWindow
        indicator.blendingMode = .withinWindow
        indicator.state = .active
        indicator.wantsLayer = true
        indicator.layer?.cornerRadius = 6
        indicator.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: Strings.capsLockOn)
        label.font = .preferredFont(forTextStyle: .callout)
        label.translatesAutoresizingMaskIntoConstraints = false
        indicator.addSubview(label)
        content.addSubview(indicator, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            indicator.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            indicator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: indicator.topAnchor, constant: 6),
            label.bottomAnchor.constraint(equalTo: indicator.bottomAnchor, constant: -6),
            label.leadingAnchor.constraint(equalTo: indicator.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: indicator.trailingAnchor, constant: -10),
        ])
    }

    // 상태 표시 아래에 있는 원격 화면도 클릭할 수 있다.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
