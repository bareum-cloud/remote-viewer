import AppKit

/// 「서버 추가」 · 「수정」 창. 이름 · 주소 · 종류 · 한/영 방식.
final class ServerEditor: NSObject {
    let window: NSWindow
    let access = AccessCodeField() // Bareum
    let nameField = NSTextField()
    let addressField = AccessAddressField() // Bareum
    let kindControl = NSSegmentedControl(labels: Server.Kind.allCases.map(\.label), trackingMode: .selectOne,
                                         target: nil, action: nil)
    let languagePopup = NSPopUpButton()
    let errorLabel = NSTextField(wrappingLabelWithString: "")
    /// 저장한다. 던진 오류는 창 안에 보이고 창은 닫히지 않는다.
    var afterSave: (() -> Void)? // Bareum
    var onSave: ((Server) throws -> Void)?
    let original: Server?
    private var errorRow: NSGridRow?

    init(server: Server?, name: String = "", address: String = "") {
        original = server
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.titled],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false

        let kind = server?.kind ?? .mac
        nameField.stringValue = server?.name ?? name
        nameField.placeholderString = Strings.nameHint // Bareum
        addressField.stringValue = server?.address ?? address
        configureAddressEditing() // Bareum
        addressField.placeholderString = Strings.addressHint // Bareum
        for field in [nameField, addressField] {
            field.usesSingleLineMode = true
            field.cell?.isScrollable = true
        }
        kindControl.selectedSegment = Server.Kind.allCases.firstIndex(of: kind) ?? 0
        kindControl.target = self
        kindControl.action = #selector(kindChanged(_:))
        languagePopup.addItems(withTitles: LanguageKey.allCases.map(\.label))
        choose(server?.languageKey ?? kind.defaultLanguageKey)
        errorLabel.textColor = .systemRed
        nameField.setAccessibilityLabel(Strings.name) // Bareum
        addressField.setAccessibilityLabel(Strings.address) // Bareum
        kindControl.setAccessibilityLabel(Strings.kind) // Bareum
        languagePopup.setAccessibilityLabel(Strings.languageKey) // Bareum

        let title = NSTextField(labelWithString: server == nil ? Strings.addServer : Strings.editServer) // Bareum
        title.font = .preferredFont(forTextStyle: .headline)
        let hint = NSTextField(wrappingLabelWithString:
            Strings.languageHelp + "\n" + Strings.capsLockHelp) // Bareum
        hint.font = .preferredFont(forTextStyle: .subheadline)
        hint.textColor = .secondaryLabelColor
        for label in [hint, errorLabel] {
            label.preferredMaxLayoutWidth = 350
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        func caption(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }
        let grid = NSGridView(views: [
            [caption(Strings.name), nameField], // Bareum
            [caption(Strings.address), addressField], // Bareum
            [caption(Strings.kind), kindControl], // Bareum
            [caption(Strings.languageSwitch), languagePopup], // Bareum
            [NSGridCell.emptyContentView, hint],
            [caption(Strings.accessKey), access.row], // Bareum
            [NSGridCell.emptyContentView, access.hint], // Bareum
            [NSGridCell.emptyContentView, errorLabel],
        ])
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 10
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.row(at: 4).topPadding = -4
        errorRow = grid.row(at: 7) // Bareum
        errorRow?.isHidden = true
        for field in [nameField, addressField] { field.widthAnchor.constraint(equalToConstant: 350).isActive = true }

        let save = NSButton(title: Strings.save, target: self, action: #selector(save(_:))) // Bareum
        save.keyEquivalent = "\r"
        let cancel = NSButton(title: Strings.cancel, target: self, action: #selector(cancel(_:))) // Bareum
        cancel.keyEquivalent = "\u{1b}"
        for button in [cancel, save] { button.widthAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true }
        let buttons = NSStackView(views: [spacer(), cancel, save])
        buttons.spacing = 10

        let stack = NSStackView(views: [title, grid, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            grid.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        window.contentView = content
        window.initialFirstResponder = server == nil && !address.isEmpty ? nameField : (server == nil ? addressField : nameField)
        fit()
    }

    private var kind: Server.Kind { Server.Kind.allCases[max(0, kindControl.selectedSegment)] }
    private var languageKey: LanguageKey { LanguageKey.allCases[max(0, languagePopup.indexOfSelectedItem)] }

    private func choose(_ key: LanguageKey) {
        languagePopup.selectItem(at: LanguageKey.allCases.firstIndex(of: key) ?? 0)
    }

    private func fit() {
        window.contentView?.layoutSubtreeIfNeeded()
        if let size = window.contentView?.fittingSize { window.setContentSize(size) }
    }

    /// 종류를 바꾸면 그 종류의 기본 방식으로 맞춘다. 그 뒤에 따로 고를 수 있다.
    @objc func kindChanged(_ sender: Any?) {
        choose(kind.defaultLanguageKey)
    }

    @objc func save(_ sender: Any?) {
        do {
            guard window.makeFirstResponder(nil) else { return } // Bareum
            updateAccessAddress() // Bareum
            guard let address = HostAddress.parse(addressField.stringValue) else { throw ConnectionTarget.BadAddress() }
            let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            var server = original ?? Server(name: "", address: "")
            server.name = name.isEmpty ? address.host : name
            server.address = address.originText
            server.kind = kind
            server.languageKey = languageKey
            if try access.change(at: server.address).requiresLogout(old: original, next: server) { // Bareum
                access.confirm(in: window) { [weak self] in self?.commit(server) }
            } else {
                commit(server)
            }
        } catch { show(error) }
    }

    private func commit(_ server: Server) { // Bareum
        do {
            try onSave?(server)
            close(.OK)
        } catch { show(error) }
    }

    private func show(_ error: Error) {
        errorLabel.stringValue = error.localizedDescription
        errorRow?.isHidden = false
        fit()
    }

    @objc func cancel(_ sender: Any?) { close(.cancel) }

    private func close(_ response: NSApplication.ModalResponse) {
        // 코드가 든 주소를 적었을 수 있다. 저장한 것은 주소뿐이고 칸에도 남기지 않는다.
        access.clear() // Bareum
        addressField.stringValue = ""
        window.sheetParent?.endSheet(window, returnCode: response)
    }
}
