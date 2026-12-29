// Bareum — 백업과 복원의 메뉴 동작과 창. 파일 형식과 저장 순서는 AccessBackup · AccessRestore 가 맡는다.
import AppKit
import UniformTypeIdentifiers

/// 창 위에 파일 고르기를 띄우고 고른 자리를 돌려준다. 취소하면 nil 이다. 시험에서는 바꿔 끼운다.
typealias FileChooser = (NSWindow, @escaping (URL?) -> Void) -> Void

extension ViewerController {
    /// 연결이 없고 다른 창이나 정리가 없을 때만 한다. 창이 떠 있는 동안에는 새 연결도 시작되지 않는다.
    var canTransfer: Bool {
        guard let restore else { return false }
        return current == nil && leaving.isEmpty && !cleaningAccess && !decidingOpen && !quitting
            && window.attachedSheet == nil && restore.status != .blocked
    }

    /// 지난 실행에서 끝나지 않은 복원을 어떻게 했는지 알린다. 서버 목록을 읽지 못한 까닭이 먼저다.
    func showRestoreNotice() {
        guard list.message == nil else { return }
        switch store.restoreState.status {
        case .clean: break
        case .undone: list.showMessage(Strings.restoreUndone)
        case .blocked: list.showMessage(Strings.restoreUnfinished)
        }
    }

    @objc func backUpServers(_ sender: Any?) { backUp(choose: BackupSheet.savePanel) }
    @objc func restoreServers(_ sender: Any?) { restoreBackup(choose: RestoreSheet.openPanel) }

    /// `present` 는 시험에서 창에 붙이지 않고 받을 때 쓴다.
    func backUp(choose: @escaping FileChooser, present: ((TransferSheet) -> Void)? = nil) {
        guard canTransfer, let restore else { return }
        list.showMessage(nil)
        do {
            let sheet = BackupSheet(try restore.backup(), choose: choose)
            if let present { present(sheet) } else { sheet.begin(on: window) }
        }
        catch { tell(TransferSheet.text(for: error, restore)) }
    }

    func restoreBackup(choose: FileChooser, present: ((TransferSheet) -> Void)? = nil) {
        guard canTransfer, let restore else { return }
        list.showMessage(nil)
        choose(window) { [weak self] file in
            guard let self, let file, self.canTransfer else { return }
            let sheet = RestoreSheet(restore, file: file)
            if let present { present(sheet) } else { sheet.begin(on: self.window) }
        }
    }
}

extension AccessBackup.Problem: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .wrongFile: return Strings.backupWrongFile
        case .newer: return Strings.backupNewer
        case .damaged: return Strings.backupDamaged
        case .shortPassword: return Strings.backupShortPassword
        case .encryption: return Strings.backupFailed
        }
    }
}

extension AccessRestore.Problem: LocalizedError {
    var errorDescription: String? { self == .unfinished ? Strings.restoreUnfinished : Strings.restoreFailed }
}

/// 두 창의 뼈대: 제목 · 설명 · 내용 · 오류 · 단추.
class TransferSheet: NSObject, NSWindowDelegate {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 240), styleMask: [.titled],
                          backing: .buffered, defer: false)
    let title = NSTextField(wrappingLabelWithString: "")
    let detail = NSTextField(wrappingLabelWithString: "")
    let body = NSStackView()
    let errorLabel = NSTextField(wrappingLabelWithString: "")
    let action = NSButton(title: "", target: nil, action: nil)
    let cancelButton = NSButton(title: Strings.cancel, target: nil, action: nil)
    private let spinner = NSProgressIndicator()
    static let width: CGFloat = 420

    /// 파일을 다루는 동안에는 닫거나 다시 누르지 못한다.
    private(set) var busy = false
    private(set) var finished = false

    override init() {
        super.init()
        window.isReleasedWhenClosed = false
        window.delegate = self
        title.font = .preferredFont(forTextStyle: .headline)
        errorLabel.textColor = .systemRed
        for label in [title, detail, errorLabel] { label.preferredMaxLayoutWidth = Self.width }
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 8
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        action.target = self
        action.action = #selector(proceed(_:))
        action.keyEquivalent = "\r"
        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))
        cancelButton.keyEquivalent = "\u{1b}"
        for button in [cancelButton, action] { button.widthAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true }
        let buttons = NSStackView(views: [spinner, spacer(), cancelButton, action])
        buttons.spacing = 10

        let stack = NSStackView(views: [title, detail, body, errorLabel, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.widthAnchor.constraint(equalToConstant: Self.width),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        window.contentView = content
        show(nil)
    }

    /// 창이 닫힐 때까지 붙들고 있는 것은 이 완료 처리뿐이다.
    func begin(on parent: NSWindow) {
        parent.beginSheet(window) { _ in self.closed() }
    }

    /// 닫히면 적은 암호를 비운다.
    func closed() { finished = true }
    @objc func proceed(_ sender: Any?) {}

    @objc func cancel(_ sender: Any?) {
        if !busy { close() }
    }

    func close() {
        if let parent = window.sheetParent { parent.endSheet(window) } else { closed() }
    }

    func show(_ message: String?) {
        errorLabel.stringValue = message ?? ""
        errorLabel.isHidden = message == nil
        fit()
        if let message {
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
    }

    func fit() {
        window.contentView?.layoutSubtreeIfNeeded()
        if let size = window.contentView?.fittingSize { window.setContentSize(size) }
    }

    /// 열쇠 계산과 파일 쓰기는 뒤에서 하고 결과만 화면에서 받는다.
    func run<Value>(_ work: @escaping () async throws -> Value, then done: @escaping (Result<Value, Error>) -> Void) {
        setBusy(true)
        Task { @MainActor in
            let result: Result<Value, Error>
            do { result = .success(try await work()) } catch { result = .failure(error) }
            self.setBusy(false)
            done(result)
        }
    }

    private func setBusy(_ on: Bool) {
        busy = on
        action.isEnabled = !on
        cancelButton.isEnabled = !on
        if on { show(nil); spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    static func text(for error: Error, _ restore: AccessRestore) -> String {
        // 목록을 못 읽은 것도 「끝나지 않음」으로 온다. 까닭을 바로 알린다.
        restore.store.listAvailable ? error.localizedDescription : Strings.listUnavailable
    }

    /// 기록에는 오류의 종류와 번호만 남긴다. 파일 경로와 서버 이름은 적지 않는다.
    static func log(_ what: String, _ error: Error) {
        let error = error as NSError
        Log.write("\(what): \(error.domain) \(error.code)")
    }

    static func passwordField(_ label: String) -> (NSSecureTextField, NSView) {
        let field = NSSecureTextField()
        field.setAccessibilityLabel(label)
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        let stack = NSStackView(views: [NSTextField(labelWithString: label), field])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return (field, stack)
    }
}

final class BackupSheet: TransferSheet {
    let password: NSSecureTextField
    let confirmation: NSSecureTextField
    let missing = NSTextField(wrappingLabelWithString: "")
    private let backup: AccessBackup
    private let choose: FileChooser
    private var choosing = false

    init(_ backup: AccessBackup, choose: @escaping FileChooser) {
        self.backup = backup
        self.choose = choose
        let first = Self.passwordField(Strings.backupPassword), second = Self.passwordField(Strings.confirmPassword)
        password = first.0
        confirmation = second.0
        super.init()
        title.stringValue = Strings.backupTitle
        detail.stringValue = Strings.backupDetail(servers: backup.rows.count, codes: backup.codeCount)
        action.title = Strings.backUp
        missing.stringValue = Strings.backupMissing(backup.missingNames)
        missing.isHidden = backup.missingNames.isEmpty
        missing.textColor = .secondaryLabelColor
        missing.preferredMaxLayoutWidth = Self.width
        // 서버가 많아도 창이 화면보다 커지지 않게 한다. 다 보려면 마우스를 올린다.
        missing.maximumNumberOfLines = 4
        missing.cell?.truncatesLastVisibleLine = true
        missing.toolTip = backup.missingNames.joined(separator: "\n")
        for view in [missing, first.1, second.1] { body.addArrangedSubview(view) }
        window.initialFirstResponder = password
        fit()
    }

    override func proceed(_ sender: Any?) {
        guard !busy, !choosing else { return }
        let value = password.stringValue
        guard value.count >= 10 else { return show(Strings.backupShortPassword) }
        guard value == confirmation.stringValue else { return show(Strings.backupPasswordMismatch) }
        show(nil)
        choosing = true
        choose(window) { file in
            self.choosing = false
            guard let file else { return }
            let backup = self.backup
            self.run({ try await backup.write(to: file, password: value) }) { result in
                switch result {
                case .success:
                    Log.write("backup saved servers=\(backup.rows.count) codes=\(backup.codeCount)")
                    self.close()
                case let .failure(error):
                    Self.log("backup not saved", error)
                    // 형식 오류의 글은 여는 쪽의 말이다. 디스크 오류만 까닭을 덧붙인다.
                    let reason = error is AccessBackup.Problem ? "" : "\n" + error.localizedDescription
                    self.show(Strings.backupFailed + reason)
                }
            }
        }
    }

    override func closed() {
        super.closed()
        password.stringValue = ""
        confirmation.stringValue = ""
    }

    static func fileName(on date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return "Bareum Remote Viewer \(format.string(from: date)).\(fileExtension)"
    }

    static let fileExtension = "bareumbackup"

    static func savePanel(_ window: NSWindow, done: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName()
        if let type = UTType(filenameExtension: fileExtension) { panel.allowedContentTypes = [type] }
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { response in
            panel.orderOut(nil)
            done(response == .OK ? panel.url : nil)
        }
    }
}

/// 암호를 받아 파일을 연 뒤, 같은 창에서 지금 목록과 대조한 결과를 보이고 복원한다.
final class RestoreSheet: TransferSheet {
    let password: NSSecureTextField
    let replace = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private var unreadableGroup: UnreadableCodeChoices?
    var unreadableChoices: [UUID: NSButton] { unreadableGroup?.choices ?? [:] }
    private let passwordRow: NSView
    private let restore: AccessRestore
    private let file: URL
    private var backup: AccessBackup?
    private var preview: AccessRestore.Preview?

    init(_ restore: AccessRestore, file: URL) {
        self.restore = restore
        self.file = file
        (password, passwordRow) = Self.passwordField(Strings.password)
        super.init()
        title.stringValue = Strings.restoreTitle
        detail.stringValue = file.lastPathComponent
        action.title = Strings.openBackup
        replace.target = self
        replace.action = #selector(replaceChanged(_:))
        replace.isHidden = true
        for view in [passwordRow, replace] { body.addArrangedSubview(view) }
        window.initialFirstResponder = password
        fit()
    }

    override func proceed(_ sender: Any?) {
        guard !busy else { return }
        if let backup, let preview { apply(backup, preview) } else { open() }
    }

    private func open() {
        let file = file, value = password.stringValue
        run({ try await AccessBackup.read(from: file, password: value) }) { result in
            do {
                let backup = try result.get()
                try self.compare(backup)
                self.password.stringValue = ""
                self.window.makeFirstResponder(nil)
            } catch {
                Self.log("backup not opened", error)
                self.show(Self.text(for: error, self.restore))
                self.password.selectText(nil)
            }
        }
    }

    /// 더할 것 · 채울 것은 글로, 다른 것은 체크 칸으로 보인다. 체크 칸은 늘 꺼진 채로 나온다.
    private func compare(_ backup: AccessBackup) throws {
        let preview = try restore.preview(backup)
        self.backup = backup
        self.preview = preview
        title.stringValue = Strings.restoreConfirm
        detail.stringValue = preview.additions + preview.fills == 0 ? Strings.restoreNothing :
            Strings.restoreDetail(additions: preview.additions, fills: preview.fills)
        passwordRow.isHidden = true
        replace.title = Strings.restoreConflicts(preview.conflicts)
        replace.isHidden = preview.conflicts == 0
        replace.state = .off
        showUnreadable(preview.unreadable)
        action.title = Strings.restore
        replaceChanged(nil)
        show(nil)
    }

    private func showUnreadable(_ servers: [Server]) {
        unreadableGroup?.removeFromSuperview()
        unreadableGroup = nil
        guard !servers.isEmpty else { return }
        let group = UnreadableCodeChoices(servers, width: Self.width, target: self, action: #selector(replaceChanged(_:)))
        unreadableGroup = group
        body.addArrangedSubview(group)
    }

    private var selectedUnreadable: Set<UUID> {
        Set(unreadableChoices.compactMap { $0.value.state == .on ? $0.key : nil })
    }

    @objc func replaceChanged(_ sender: Any?) {
        guard let preview else { return }
        action.isEnabled = preview.additions + preview.fills > 0 || (preview.conflicts > 0 && replace.state == .on)
            || !selectedUnreadable.isEmpty
    }

    private func apply(_ backup: AccessBackup, _ preview: AccessRestore.Preview) {
        let replaceDifferent = replace.state == .on
        do {
            let selected = selectedUnreadable
            try restore.apply(preview, replaceDifferent: replaceDifferent, replaceUnreadable: selected)
            let replaced = (replaceDifferent ? preview.conflicts : 0) + selected.count
            Log.write("backup restored added=\(preview.additions) filled=\(preview.fills) replaced=\(replaced)")
            close()
        } catch {
            Self.log("backup not restored", error)
            guard restore.status != .blocked else {
                action.isEnabled = false
                return show(Strings.restoreUnfinished)
            }
            // 확인하는 사이 목록이 달라졌을 수 있다. 다시 대조해 지금 숫자를 보이고, 사람이 다시 누르게 한다.
            do { try compare(backup) } catch { action.isEnabled = false }
            show(restore.store.listAvailable ? Strings.restoreFailed : Strings.listUnavailable)
        }
    }

    override func closed() {
        super.closed()
        password.stringValue = ""
    }

    static func openPanel(_ window: NSWindow, done: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        // 확장자가 바뀐 파일도 고를 수 있게 둔다. 백업인지는 열 때 확인한다.
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { response in
            panel.orderOut(nil)
            done(response == .OK ? panel.url : nil)
        }
    }
}
