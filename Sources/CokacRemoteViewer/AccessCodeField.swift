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
    private var draft = AccessDraft()
    private var address: String?
    private var linkOrigin: String?
    private var originalHint = ""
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

    func load(_ saved: AccessCode?, origin: String? = nil) {
        address = origin
        linkOrigin = nil
        if let saved { draft.fill(saved.code, origin: origin, stored: true) }
        hidden.stringValue = saved?.code ?? ""
        hint.textColor = saved?.rejected == true ? .systemRed : .secondaryLabelColor
        hint.stringValue = saved?.rejected == true ? Strings.accessRejected :
            (saved?.pending != nil ? Strings.accessPending : "") // Bareum
        originalHint = hint.stringValue
    }

    func importCode(_ code: String, origin: String) {
        linkOrigin = nil
        draft.fill(code, origin: origin)
        originalHint = Strings.importedAccess(HostAddress.displayText(origin))
        addressChanged(origin)
    }

    func addressChanged(_ next: String?) {
        address = next
        field.stringValue = draft.display(at: next)
        updateHint()
    }

    private func updateHint() {
        hint.textColor = .secondaryLabelColor
        if !draft.matches(address) {
            hint.stringValue = Strings.accessAddressChanged
        } else if let linkOrigin {
            let source = HostAddress.displayText(linkOrigin)
            if let address, address != linkOrigin {
                hint.textColor = .systemOrange
                hint.stringValue = Strings.accessLinkAddressMismatch(linkOrigin)
            } else {
                hint.stringValue = Strings.importedAccess(source)
            }
        } else {
            hint.stringValue = originalHint
        }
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
        originalHint = ""
        linkOrigin = nil
        draft.edit("")
    }

    func controlTextDidChange(_ notification: Notification) {
        let text = field.currentEditor()?.string ?? field.stringValue
        let link = HostAddress.parse(text)
        let code = link?.code
        linkOrigin = code == nil ? nil : link?.originText
        originalHint = ""
        draft.edit(code ?? text)
        updateHint()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        if linkOrigin != nil {
            let editor = field.currentEditor()
            editor?.undoManager?.removeAllActions()
            field.stringValue = draft.display(at: address)
            editor?.string = field.stringValue
            editor?.undoManager?.removeAllActions()
        }
    }

    func change(at origin: String? = nil) throws -> AccessChange {
        try draft.change(at: origin ?? address)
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
