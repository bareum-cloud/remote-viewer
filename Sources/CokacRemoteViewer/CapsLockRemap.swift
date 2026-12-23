import Foundation

/// Makes the keyboard driver report Caps Lock as another key while the keyboard is captured.
///
/// With "Use the Caps Lock key to switch to and from ABC" macOS switches this Mac's input
/// source from the keyboard itself, before any event tap. Under another key code there is no
/// Caps Lock press for it to act on. The change is made with `hidutil`, which needs no
/// special permission; mappings the user already has are kept.
///
/// A helper process holds the way back: it waits on a pipe from this app and restores the
/// earlier mapping when the pipe closes, which also happens if the app crashes or is killed.
final class CapsLockRemap: @unchecked Sendable {
    struct Pair: Equatable {
        let source: UInt64
        let destination: UInt64
    }

    /// Caps Lock to F20: a key Apple keyboards do not have, with a macOS key code (90).
    static let standIn = Pair(source: 0x7_0000_0039, destination: 0x7_0000_006F)

    private let tool: String
    private let log: (String) -> Void
    private let queue = DispatchQueue(label: "com.cokacdir.cokacremote.viewer.capslock", qos: .userInitiated)
    // Touched only on the queue.
    private var helper: (process: CapsLockProcess, hold: FileHandle)? // Bareum

    init(tool: String = "/usr/bin/hidutil", log: @escaping (String) -> Void) {
        self.tool = tool
        self.log = log
    }

    /// `completion` gets whether Caps Lock is now reported as the stand-in key.
    func enable(completion: @escaping (Bool) -> Void) {
        queue.async { completion(self.start()) }
    }

    func disable(done: @escaping (Bool) -> Void = { _ in }) { // Bareum
        queue.async { done(self.stop()) } // Bareum
    }

    /// Returns once everything asked for so far has been done. Call on quit.
    func finish() {
        queue.sync {}
    }

    /// Removes a mapping left behind by an earlier run (its helper was killed as well).
    func removeLeftover() {
        queue.async {
            guard self.helper == nil, let current = self.read(), self.isRemapped(current),
                  let original = self.original(of: current) else { return }
            self.log(self.restore(original) ? "Caps Lock leftover removed" : "Caps Lock restore failed") // Bareum
        }
    }

    private func start() -> Bool { // Bareum
        if helper != nil { return true }
        let hold = Pipe(), ready = Pipe()
        let process = Self.helperProcess(tool: tool, hold: hold, ready: ready)
        guard let running = try? CapsLockProcess(process) else { return false }
        helper = (running, hold.fileHandleForWriting)
        guard ready.fileHandleForReading.readData(ofLength: 1) == Data([1]) else {
            _ = stop()
            return false
        }
        log("Caps Lock remapped")
        return true
    }

    private func stop() -> Bool { // Bareum
        guard let (process, hold) = helper else { return true }
        helper = nil
        try? hold.close()
        let restored = process.waitForExit() == 0 // Bareum
        log("Caps Lock mapping \(restored ? "restored" : "could not be restored")") // Bareum
        return restored // Bareum
    }

    private func isRemapped(_ mappings: [[Pair]]) -> Bool {
        mappings.contains { $0.contains(Self.standIn) }
    }

    /// The user's own mapping. Setting one applies to every keyboard, so nil if they differ.
    func original(of mappings: [[Pair]]) -> [Pair]? {
        let own = mappings.map { $0.filter { $0 != Self.standIn } }.filter { !$0.isEmpty }
        guard let first = own.first else { return [] }
        return own.allSatisfy { $0 == first } ? first : nil
    }

    func read() -> [[Pair]]? {
        guard let output = run(["property", "--get", "UserKeyMapping"]) else {
            log("hidutil could not read the key mapping")
            return nil
        }
        guard let mappings = Self.parse(output) else {
            log("hidutil's answer was not understood: \(output.prefix(600))")
            return nil
        }
        return mappings
    }

    func run(_ arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard let running = try? CapsLockProcess(process) else { return nil } // Bareum
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return running.waitForExit() == 0 ? String(decoding: data, as: UTF8.self) : nil // Bareum
    }

    // MARK: - hidutil's formats

    private static let sourceKey = "HIDKeyboardModifierMappingSrc"
    private static let destinationKey = "HIDKeyboardModifierMappingDst"

    static func json(_ pairs: [Pair]) -> String {
        let items = pairs.map { "{\"\(sourceKey)\":\($0.source),\"\(destinationKey)\":\($0.destination)}" }
        return "{\"UserKeyMapping\":[" + items.joined(separator: ",") + "]}"
    }

    /// The mapping of each keyboard that has one. Up to macOS 26 `--get` prints one list for
    /// all of them; macOS 27 prints a table with one row, and list, for every HID service:
    ///
    ///     RegistryID  Key                   Value
    ///     100000baa   UserKeyMapping   (null)
    ///     1000007ee   UserKeyMapping   (
    ///             {
    ///             HIDKeyboardModifierMappingDst = 30064771183;
    ///             HIDKeyboardModifierMappingSrc = 30064771129;
    ///         }
    ///     )
    ///
    /// Nil for anything not understood in full, so that a user's mapping is never lost.
    static func parse(_ output: String) -> [[Pair]]? {
        var lists: [[Pair]] = []
        var list: [Pair]?
        var entry: (source: UInt64?, destination: UInt64?)?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if entry != nil {
                if line == "}" || line == "}," {
                    guard let source = entry?.source, let destination = entry?.destination else { return nil }
                    list?.append(Pair(source: source, destination: destination))
                    entry = nil
                    continue
                }
                let parts = line.components(separatedBy: " = ")
                guard parts.count == 2, parts[1].hasSuffix(";"), let value = number(String(parts[1].dropLast())) else { return nil }
                switch parts[0] {
                case sourceKey: entry?.source = value
                case destinationKey: entry?.destination = value
                default: return nil
                }
            } else if let found = list {
                if line == "{" {
                    entry = (nil, nil)
                } else if line == ")" {
                    if !found.isEmpty { lists.append(found) }
                    list = nil
                } else {
                    return nil
                }
            } else if line == "(" || line.hasSuffix(" (") {
                list = []
            } else if !(line.isEmpty || line.hasSuffix("(null)") || line.hasPrefix("RegistryID")) {
                return nil
            }
        }
        return list == nil ? lists : nil
    }

    private static func number(_ text: String) -> UInt64? {
        text.hasPrefix("0x") ? UInt64(text.dropFirst(2), radix: 16) : UInt64(text)
    }
}
