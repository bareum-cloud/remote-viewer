import AppKit

enum AccessLink {
    // 현재 호스트의 여섯 글자와 이전 호스트의 열여섯 바이트를 담은 링크를 읽는다.
    static let codePattern = #"^(?:[0-9A-HJKMNP-TV-Z]{6}|[a-f0-9]{32})$"#

    static func code(in parts: URLComponents) -> String? {
        let path = parts.percentEncodedPath
        let candidate: String?
        if path.lowercased().hasPrefix("/t/") {
            var segment = path.dropFirst(3)
            if segment.hasSuffix("/") { segment.removeLast() }
            candidate = segment.removingPercentEncoding
        } else {
            let tokens = parts.queryItems?.filter { $0.name.lowercased() == "token" }
            candidate = tokens?.count == 1 ? tokens?.first?.value : nil
        }
        guard let candidate, candidate.utf8.allSatisfy({ $0 < 128 }),
              candidate.range(of: codePattern, options: [.regularExpression, .caseInsensitive]) == candidate.startIndex..<candidate.endIndex
        else { return nil }
        return candidate
    }
}

final class AccessAddressField: NSTextField {
    override class var cellClass: AnyClass? {
        get { AccessAddressCell.self }
        set { super.cellClass = newValue }
    }
}

final class AccessAddressCell: NSTextFieldCell {
    var didPaste: (() -> Void)?
    private lazy var editor = AddressFieldEditor()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        editor.isFieldEditor = true
        editor.isRichText = false
        editor.didPaste = didPaste
        return editor
    }
}

private final class AddressFieldEditor: NSTextView {
    var didPaste: (() -> Void)?

    override func paste(_ sender: Any?) {
        let previous = string
        super.paste(sender)
        if string != previous { didPaste?() }
    }
}
