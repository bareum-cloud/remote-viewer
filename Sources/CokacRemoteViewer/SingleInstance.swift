import Darwin
import Foundation

/// 목록을 읽기 전에 같은 자료 폴더를 쓰는 프로세스를 하나로 제한한다.
final class SingleInstance {
    private let descriptor: Int32

    static let reopenNotification = Notification.Name(
        "RemoteViewer.reopen.\(getuid()).\(AppInfo.dataDirectory.lastPathComponent)"
    )

    static func acquire(in directory: URL) throws -> SingleInstance? {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("viewer.lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return SingleInstance(fd) }
        let error = errno
        close(fd)
        if error == EWOULDBLOCK { return nil }
        throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
    }

    private init(_ descriptor: Int32) { self.descriptor = descriptor }

    // 파일은 그대로 둔다. 지우면 다음 실행이 다른 파일을 잠글 수 있다.
    deinit { close(descriptor) }
}
