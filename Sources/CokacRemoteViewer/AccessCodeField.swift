import AppKit

enum AccessChange: Equatable {
    case keep, clear, replace(String)

    func requiresLogout(old: Server?, next: Server?) -> Bool {
        guard let old else { return false }
        return self == .clear || next?.address != old.address
    }
}

struct InvalidAccessCode: LocalizedError {
    var errorDescription: String? { Strings.invalidAccess }
}

final class AccessCodeField: NSObject, NSTextFieldDelegate {
    let hidden = NSSecureTextField()
    let visible = NSTextField()
    let hint = NSTextField(labelWithString: "")
    private let reveal = NSButton(title: Strings.revealAccess, target: nil, action: nil)
    private let remove = NSButton(title: Strings.remove, target: nil, action: nil)
    private var original: String?
    private var cleared = false
    private var field: NSTextField { hidden.isHidden ? visible : hidden }

    lazy var row: NSStackView = {
        let row = NSStackView(views: [hidden, visible, reveal, remove])
        row.widthAnchor.constraint(equalToConstant: 350).isActive = true
        return row
    }()

    override init() {
        super.init()
        for field in [hidden, visible] {
            field.delegate = self
            field.usesSingleLineMode = true
            field.cell?.isScrollable = true
            field.setAccessibilityLabel(Strings.accessKey)
            field.setContentHuggingPriority(.defaultLow, for: .horizontal)
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        visible.isHidden = true
        reveal.target = self
        reveal.action = #selector(toggle)
        remove.target = self
        remove.action = #selector(clear)
        hint.lineBreakMode = .byTruncatingMiddle
        hint.font = .preferredFont(forTextStyle: .caption1)
        hint.widthAnchor.constraint(equalToConstant: 350).isActive = true
    }

    func load(_ saved: AccessCode?) {
        original = saved?.code
        hidden.stringValue = original ?? ""
        hint.textColor = saved?.rejected == true ? .systemRed : .secondaryLabelColor
        hint.stringValue = saved?.rejected == true ? Strings.accessRejected :
            (saved?.pending != nil ? Strings.accessPending : "") // Bareum
    }

    @objc func toggle() {
        let current = field
        let next = current === hidden ? visible : hidden
        let window = current.window
        window?.makeFirstResponder(nil)
        next.stringValue = current.stringValue
        current.stringValue = ""
        current.isHidden = true
        next.isHidden = false
        reveal.title = next === hidden ? Strings.revealAccess : Strings.hideAccess
        window?.makeFirstResponder(next)
    }

    @objc func clear() {
        field.window?.makeFirstResponder(nil)
        hidden.stringValue = ""
        visible.stringValue = ""
        hint.stringValue = ""
        cleared = true
    }

    func controlTextDidChange(_ notification: Notification) {
        hint.stringValue = ""
        if let address = HostAddress.parse(field.stringValue), let code = address.code {
            field.stringValue = code
            hint.textColor = .secondaryLabelColor
            hint.stringValue = Strings.importedAccess(HostAddress.displayText(address.originText))
        }
    }

    func change() throws -> AccessChange {
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return cleared || original != nil ? .clear : .keep }
        guard !value.contains(where: { $0.isWhitespace || "/?#".contains($0) }) else { throw InvalidAccessCode() }
        return value == original ? .keep : .replace(value)
    }

    func confirm(in window: NSWindow, save: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = Strings.confirmAccessRemoval
        alert.informativeText = Strings.logoutHelp
        alert.addButton(withTitle: Strings.cancel)
        alert.addButton(withTitle: Strings.save).hasDestructiveAction = true
        alert.beginSheetModal(for: window) { response in
            if response == .alertSecondButtonReturn { save() }
        }
    }
}
