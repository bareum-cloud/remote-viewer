import Foundation

// 앱을 모두 종료한 뒤 실행한다. 현재 목록을 그대로 보관하고 언어 설정만 변환한다.
func exportList(_ file: URL) throws {
    umask(0o077)
    let source = try Data(contentsOf: file)
    guard var list = try JSONSerialization.jsonObject(with: source) as? [String: Any],
          list["formatVersion"] as? Int == 1, var rows = list["servers"] as? [[String: Any]]
    else { throw CocoaError(.fileReadCorruptFile) }
    for index in rows.indices where rows[index]["languageKey"] as? String == "auto" {
        rows[index]["languageKey"] = "control-option-space"
    }
    list["servers"] = rows
    list.removeValue(forKey: "formatVersion")
    let output = try JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted, .sortedKeys])
    let backup = file.deletingLastPathComponent().appendingPathComponent("servers.1.2-\(UUID()).json")
    try source.write(to: backup, options: .withoutOverwriting)
    print(backup.lastPathComponent)
    try output.write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
}

do {
    guard CommandLine.arguments.count == 2 else { exit(2) }
    try exportList(URL(fileURLWithPath: CommandLine.arguments[1]))
} catch {
    fputs("Cannot convert server list.\n", stderr)
    exit(1)
}
