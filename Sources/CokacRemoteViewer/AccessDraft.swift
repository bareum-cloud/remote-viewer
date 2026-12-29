import AppKit

// 자동으로 채운 값만 출처를 묶는다. 저장 직전에도 주소를 다시 대조한다.
struct AccessDraft {
    private var value = ""
    private var origin: String?
    private var edited = false

    mutating func fill(_ code: String, origin: String?, stored: Bool = false) {
        value = code
        self.origin = origin
        edited = !stored
    }

    mutating func edit(_ code: String) { fill(code, origin: nil) }

    func matches(_ address: String?) -> Bool { origin == nil || origin == address }
    func display(at address: String?) -> String { matches(address) ? value : "" }

    static func valid(_ value: String) -> Bool {
        !value.isEmpty && !value.contains { $0.isWhitespace || "/?#".contains($0) || $0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }
    }

    func change(at address: String?) throws -> AccessChange {
        guard edited, matches(address) else { return .keep }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .clear }
        guard Self.valid(trimmed) else { throw InvalidAccessCode() }
        return .replace(trimmed)
    }
}

extension ServerEditor: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        updateAccessAddress()
    }

    func updateAccessAddress() {
        let parsed = HostAddress.parse(addressField.stringValue)
        if let parsed, let code = parsed.code {
            let editor = addressField.currentEditor()
            editor?.undoManager?.removeAllActions()
            addressField.stringValue = parsed.originText
            editor?.string = parsed.originText
            editor?.undoManager?.removeAllActions()
            access.importCode(code, origin: parsed.originText)
        }
        access.addressChanged(parsed?.originText)
    }
}
