import Foundation

/// 앱의 이름과 자료 폴더. 값은 `Packaging/app.env` 한 곳에서 정하고, 여기서는 묶음의
/// Info.plist 에 들어간 것을 읽기만 한다.
enum AppInfo {
    static let name = string("CFBundleName") ?? ProcessInfo.processInfo.processName

    /// 묶음 밖에서 돌 때(시험)는 실제 자료를 건드리지 않게 임시 폴더를 쓴다.
    static let dataDirectory: URL = {
        guard let folder = string("RVDataFolder") else {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("remote-viewer-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(folder, isDirectory: true)
    }()

    private static func string(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else { return nil }
        return value
    }
}
