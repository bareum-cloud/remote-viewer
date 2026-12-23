import AppKit

/// 시작 화면. 위에 주소 칸, 아래에 「내 서버」와 「최근 접속」.
/// 화살표로 고르고 Return 으로 연결, Delete 로 지운다.
final class ServerListView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
    enum Row: Equatable {
        case heading(String, canAdd: Bool)
        case server(Server)
        case recent(String)
        case empty

        /// 목록이 바뀐 뒤에도 고른 줄을 다시 찾는 열쇠.
        var key: String? {
            switch self {
            case let .server(server): return server.id.uuidString
            case let .recent(address): return address
            case .heading, .empty: return nil
            }
        }
    }

    var onConnectText: ((String) -> Void)?
    var onConnect: ((Server) -> Void)?
    var onEdit: ((Server) -> Void)?
    var onTogglePin: ((Server) -> Void)?
    var onDelete: ((Server) -> Void)?
    var onAdd: ((String) -> Void)?
    var onDeleteRecent: ((String) -> Void)?
    var onBack: (() -> Void)?

    let addressField = NSTextField()
    let table = ServerTable()
    let probe = ServerProbePoll() // Bareum
    private var probeStatuses: [String: ServerProbe.Status] = [:] // Bareum
    private(set) var rows: [Row] = []
    private(set) var message: String?
    private let messageBar = NoticeBar(symbol: "exclamationmark.triangle.fill", tint: .systemOrange)
    private let openBar = NoticeBar(symbol: "display", tint: .controlAccentColor)

    override init(frame: NSRect) {
        super.init(frame: frame)

        addressField.placeholderString = Strings.addressHint // Bareum
        addressField.controlSize = .large
        addressField.font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
        addressField.lineBreakMode = .byTruncatingTail
        addressField.usesSingleLineMode = true
        addressField.cell?.isScrollable = true
        addressField.setAccessibilityLabel(Strings.connectAddress) // Bareum
        addressField.target = self
        addressField.action = #selector(connectText(_:))
        addressField.cell?.sendsActionOnEndEditing = false

        let connect = NSButton(title: Strings.connect, target: self, action: #selector(connectText(_:))) // Bareum
        connect.controlSize = .large
        connect.setAccessibilityLabel(Strings.connectEntered) // Bareum
        connect.setContentHuggingPriority(.required, for: .horizontal)
        let addressRow = NSStackView(views: [addressField, connect])
        addressRow.spacing = 8

        let column = NSTableColumn(identifier: .init("server"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.floatsGroupRows = false
        table.allowsEmptySelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(connectClicked(_:))
        table.onReturn = { [weak self] in self?.connectSelection() }
        table.onDelete = { [weak self] in self?.deleteSelection() }
        table.setAccessibilityLabel(Strings.servers) // Bareum
        table.setAccessibilityHelp(Strings.listHelp) // Bareum
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        table.backgroundColor = .clear

        messageBar.isHidden = true
        openBar.isHidden = true
        let stack = NSStackView(views: [openBar, messageBar, addressRow, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let fill = stack.widthAnchor.constraint(equalTo: widthAnchor, constant: -48)
        // 창 크기를 지키는 힘(500)보다 약해야 한다. 세면 목록 너비가 창을 좁혀 버린다.
        fill.priority = .init(490)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 760),
            fill,
        ])
        for view in [openBar, messageBar, addressRow, scroll] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }

    // MARK: - 보이기

    func showProbeStatuses(_ statuses: [String: ServerProbe.Status]) { // Bareum
        probeStatuses = statuses // Bareum
        table.reloadData(forRowIndexes: IndexSet(integersIn: rows.indices), columnIndexes: IndexSet(integer: 0)) // Bareum
    } // Bareum

    func show(servers: [Server], recent: [String]) {
        let selected = selectedRow?.key
        let index = table.selectedRow
        rows = [.heading(Strings.savedServers, canAdd: true)] // Bareum
        rows += servers.isEmpty ? [.empty] : servers.map(Row.server)
        if !recent.isEmpty { rows += [.heading(Strings.recent, canAdd: false)] + recent.map(Row.recent) } // Bareum
        table.reloadData()
        // 고른 줄이 지워졌으면 그 자리의 다음 줄을 고른다. 키보드로 이어서 쓸 수 있다.
        let same = selected.flatMap { key in rows.firstIndex { $0.key == key } }
        select(same ?? nearestSelectable(to: index))
    }

    /// 글을 보이고 VoiceOver 로도 읽어 준다. nil 이면 거둔다.
    func showMessage(_ text: String?, retry: (() -> Void)? = nil) {
        message = text
        messageBar.isHidden = text == nil
        guard let text else {
            messageBar.clearAction()
            return
        }
        messageBar.show(text, button: retry == nil ? Strings.close : Strings.retry) { [weak self] in // Bareum
            self?.showMessage(nil)
            retry?()
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    /// 연결을 둔 채 목록을 보는 중이면 돌아가는 길을 보인다.
    func showOpenConnection(_ name: String?) {
        openBar.isHidden = name == nil
        guard let name else { return }
        openBar.show(Strings.connectedTo(name), button: Strings.backToScreen) { [weak self] in self?.onBack?() } // Bareum
    }

    func clearAddress() {
        addressField.abortEditing()
        addressField.stringValue = ""
        window?.undoManager?.removeAllActions()
    }

    // MARK: - 고르기

    var selectedRow: Row? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil }
    var selectedServer: Server? {
        if case let .server(server)? = selectedRow { return server }
        return nil
    }
    var hasSelection: Bool { selectedRow?.key != nil }

    /// 고를 줄이 있으면 목록, 없으면 주소 칸.
    var preferredFocus: NSView {
        guard rows.contains(where: { $0.key != nil }) else { return addressField }
        if !hasSelection { select(nearestSelectable(to: 0)) }
        return table
    }

    private func nearestSelectable(to index: Int) -> Int? {
        guard index >= 0 else { return nil }
        return rows.indices.first { $0 >= index && rows[$0].key != nil } ?? rows.indices.last { rows[$0].key != nil }
    }

    private func select(_ row: Int?) {
        guard let row else { return table.deselectAll(nil) }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    // MARK: - 하기

    @objc private func connectText(_ sender: Any?) {
        guard !addressField.stringValue.trimmingCharacters(in: .whitespaces).isEmpty else {
            window?.makeFirstResponder(addressField)
            return
        }
        onConnectText?(addressField.stringValue)
    }

    @objc private func connectClicked(_ sender: Any?) {
        guard rows.indices.contains(table.clickedRow) else { return }
        connect(rows[table.clickedRow])
    }

    func connectSelection() { selectedRow.map(connect) }
    func deleteSelection() { selectedRow.map(delete) }

    private func connect(_ row: Row) {
        switch row {
        case let .server(server): onConnect?(server)
        case let .recent(address): onConnectText?(address)
        case .heading, .empty: break
        }
    }

    private func delete(_ row: Row) {
        switch row {
        case let .server(server): onDelete?(server)
        case let .recent(address): onDeleteRecent?(address)
        case .heading, .empty: break
        }
    }

    /// ⋯ 단추와 오른쪽 클릭이 함께 쓴다.
    func menuItems(for row: Row) -> [NSMenuItem] {
        switch row {
        case let .server(server):
            return [
                ActionItem(Strings.connect) { [weak self] in self?.onConnect?(server) }, // Bareum
                ActionItem(Strings.editActionMenu) { [weak self] in self?.onEdit?(server) }, // Bareum
                ActionItem(server.pinned ? Strings.unpin : Strings.pin) { [weak self] in self?.onTogglePin?(server) }, // Bareum
                .separator(),
                ActionItem(Strings.removeMenu) { [weak self] in self?.onDelete?(server) }, // Bareum
            ]
        case let .recent(address):
            return [
                ActionItem(Strings.connect) { [weak self] in self?.onConnectText?(address) }, // Bareum
                ActionItem(Strings.addToSaved) { [weak self] in self?.onAdd?(address) }, // Bareum
                .separator(),
                ActionItem(Strings.removeRecent) { [weak self] in self?.onDeleteRecent?(address) }, // Bareum
            ]
        case .heading, .empty:
            return []
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard rows.indices.contains(table.clickedRow) else { return }
        menuItems(for: rows[table.clickedRow]).forEach(menu.addItem)
    }

    // MARK: - 표

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .heading: return 36
        case .empty: return 64
        case .server, .recent: return 54
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].key != nil }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        let row = rows[index]
        switch row {
        case let .heading(title, canAdd):
            return HeadingCell(title: title, onAdd: canAdd ? { [weak self] in self?.onAdd?("") } : nil)
        case .empty:
            return EmptyCell(text: Strings.emptyList) // Bareum
        case let .server(server):
            return ServerCell(
                symbol: server.kind == .mac ? "desktopcomputer" : "pc", name: server.name,
                detail: HostAddress.displayText(server.address), pinned: server.pinned, kind: server.kind.label,
                status: probeStatuses[server.address], // Bareum
                second: Strings.edit, onConnect: { [weak self] in self?.connect(row) }, // Bareum
                onSecond: { [weak self] in self?.onEdit?(server) },
                menu: { [weak self] in self?.menuItems(for: row) ?? [] })
        case let .recent(address):
            return ServerCell(
                symbol: "clock", name: HostAddress.displayText(address), detail: nil, pinned: false, kind: Strings.recent, // Bareum
                status: probeStatuses[address], // Bareum
                second: Strings.add, onConnect: { [weak self] in self?.connect(row) }, // Bareum
                onSecond: { [weak self] in self?.onAdd?(address) },
                menu: { [weak self] in self?.menuItems(for: row) ?? [] })
        }
    }
}

/// Return 과 Delete 를 듣는 표.
final class ServerTable: NSTableView {
    var onReturn: (() -> Void)?
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        switch event.keyCode {
        case 36 where plain && !event.isARepeat, 76 where plain && !event.isARepeat: onReturn?()
        case 51 where plain && !event.isARepeat, 117 where plain && !event.isARepeat: onDelete?()
        default: super.keyDown(with: event)
        }
    }
}

/// 닫힘을 부르는 메뉴 항목.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire(_:)), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }

    @objc private func fire(_ sender: Any?) { run() }
}

/// 닫힘을 부르는 단추.
final class ActionButton: NSButton {
    private var run: () -> Void = {}

    convenience init(_ title: String, accessibility: String? = nil, run: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.run = run
        target = self
        action = #selector(fire(_:))
        if let accessibility { setAccessibilityLabel(accessibility) }
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @objc private func fire(_ sender: Any?) { run() }
}

/// 남는 너비를 혼자 가져간다.
func spacer() -> NSView {
    let view = NSView()
    view.setContentHuggingPriority(.init(1), for: .horizontal)
    view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    return view
}

private func pin(_ stack: NSStackView, in view: NSView, left: CGFloat = 6, right: CGFloat = 6) {
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: left),
        stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -right),
        stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
}

private final class HeadingCell: NSTableCellView {
    init(title: String, onAdd: (() -> Void)?) {
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: title)
        label.font = .preferredFont(forTextStyle: .headline)
        label.textColor = .secondaryLabelColor
        var views: [NSView] = [label, spacer()]
        if let onAdd { views.append(ActionButton(Strings.addServerMenu, run: onAdd)) } // Bareum
        pin(NSStackView(views: views), in: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }
}

private final class EmptyCell: NSTableCellView {
    init(text: String) {
        super.init(frame: .zero)
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        pin(NSStackView(views: [label]), in: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }
}

private final class ServerCell: NSTableCellView {
    private let menuItems: () -> [NSMenuItem]

    init(symbol: String, name: String, detail: String?, pinned: Bool, kind: String,
         status: ServerProbe.Status?, second: String, // Bareum
         onConnect: @escaping () -> Void, onSecond: @escaping () -> Void, menu: @escaping () -> [NSMenuItem]) {
        menuItems = menu
        super.init(frame: .zero)

        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: kind) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: 19, weight: .regular)
        icon.contentTintColor = .secondaryLabelColor
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true

        let title = NSTextField(labelWithString: name)
        title.font = .systemFont(ofSize: 14, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = title
        let titleRow = NSStackView(views: [title])
        titleRow.spacing = 5
        if pinned {
            let star = NSImageView(image: NSImage(systemSymbolName: "star.fill", accessibilityDescription: Strings.pinned) ?? NSImage()) // Bareum
            star.symbolConfiguration = .init(pointSize: 10, weight: .regular)
            star.contentTintColor = .systemYellow
            titleRow.addArrangedSubview(star)
        }
        if let status { titleRow.addArrangedSubview(ServerProbeBadge.make(status)) } // Bareum
        let texts = NSStackView(views: [titleRow])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        if let detail {
            let label = NSTextField(labelWithString: detail)
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = detail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            texts.addArrangedSubview(label)
        }

        let more = ActionButton("", accessibility: Strings.moreFor(name)) {} // Bareum
        more.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: Strings.more) // Bareum
        more.imagePosition = .imageOnly
        more.target = self
        more.action = #selector(showMenu(_:))
        let row = NSStackView(views: [
            icon, texts, spacer(),
            ActionButton(Strings.connect, accessibility: Strings.connectTo(name), run: onConnect), // Bareum
            ActionButton(second, accessibility: Strings.serverAction(name, second), run: onSecond), // Bareum
            more,
        ])
        row.spacing = 8
        row.setCustomSpacing(12, after: icon)
        pin(row, in: self)
        setAccessibilityLabel([name, detail, kind, pinned ? Strings.pinned : nil].compactMap { $0 }.joined(separator: ", ")) // Bareum
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }

    @objc private func showMenu(_ sender: NSButton) {
        let menu = NSMenu()
        menuItems().forEach(menu.addItem)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }
}

/// 목록 위에 뜨는 한 줄 알림.
final class NoticeBar: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let row = NSStackView()
    private var button: ActionButton?

    init(symbol: String, tint: NSColor) {
        super.init(frame: .zero)
        let box = NSBox()
        box.boxType = .custom
        box.borderWidth = 1
        box.cornerRadius = 8
        box.borderColor = tint.withAlphaComponent(0.45)
        box.fillColor = tint.withAlphaComponent(0.12)
        box.titlePosition = .noTitle
        box.translatesAutoresizingMaskIntoConstraints = false
        addSubview(box)

        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = tint
        icon.setContentHuggingPriority(.required, for: .horizontal)
        label.isSelectable = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.init(1), for: .horizontal)
        row.setViews([icon, label], in: .leading)
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            box.leadingAnchor.constraint(equalTo: leadingAnchor), box.trailingAnchor.constraint(equalTo: trailingAnchor),
            box.topAnchor.constraint(equalTo: topAnchor), box.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) 는 쓰지 않는다") }

    func clearAction() {
        button?.removeFromSuperview()
        button = nil
    }

    func show(_ text: String, button title: String, run: @escaping () -> Void) {
        label.stringValue = text
        clearAction()
        let button = ActionButton(title, run: run)
        self.button = button
        row.addArrangedSubview(button)
    }
}
