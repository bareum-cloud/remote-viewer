import AppKit

/// 연결 중 제목줄에 뜨는 도구 막대: 연결 끊기 · 서버 바꾸기 · 새로고침.
/// 원격 화면이 키를 모두 가져가는 동안에도 마우스로 늘 눌린다.
final class RemoteToolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "remote")
    let servers = NSPopUpButton()
    var onDisconnect: (() -> Void)?
    var onReload: (() -> Void)?
    var onPick: ((Server) -> Void)?

    private static let disconnect = NSToolbarItem.Identifier("disconnect")
    private static let picker = NSToolbarItem.Identifier("servers")
    private static let reload = NSToolbarItem.Identifier("reload")

    override init() {
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.isVisible = false
        servers.setAccessibilityLabel(Strings.switchServer) // Bareum
        servers.toolTip = Strings.switchServerHelp // Bareum
        servers.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
    }

    /// 지금 서버가 목록에 없으면 맨 위에 그 이름을 보인다.
    func show(servers list: [Server], current: String?, name: String) {
        let menu = NSMenu()
        if !list.contains(where: { $0.address == current }) {
            menu.addItem(NSMenuItem(title: name, action: nil, keyEquivalent: ""))
            if !list.isEmpty { menu.addItem(.separator()) }
        }
        var selected = menu.items.first
        for server in list {
            let item = ActionItem(server.name) { [weak self] in self?.onPick?(server) }
            item.image = NSImage(systemSymbolName: server.kind == .mac ? "desktopcomputer" : "pc",
                                 accessibilityDescription: server.kind.label)
            menu.addItem(item)
            if server.address == current { selected = item }
        }
        servers.menu = menu
        servers.select(selected)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.picker, Self.reload, Self.disconnect]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        switch identifier {
        case Self.disconnect:
            let button = ActionButton(Strings.disconnect) { [weak self] in self?.onDisconnect?() } // Bareum
            button.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.bezelStyle = .toolbar
            item.view = button
            item.label = Strings.disconnect // Bareum
            item.toolTip = Strings.disconnectHelp // Bareum
            // 창이 좁아져도 끝까지 남는다.
            item.visibilityPriority = .high
        case Self.picker:
            item.view = servers
            item.label = Strings.server // Bareum
        case Self.reload:
            let button = ActionButton("", accessibility: Strings.reload) { [weak self] in self?.onReload?() } // Bareum
            button.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: Strings.reload) // Bareum
            button.imagePosition = .imageOnly
            button.bezelStyle = .toolbar
            item.view = button
            item.label = Strings.reload // Bareum
            item.toolTip = Strings.reloadHelp // Bareum
        default:
            return nil
        }
        return item
    }
}
