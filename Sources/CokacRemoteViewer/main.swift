import AppKit

CapsLockRemap.runHelperIfRequested() // Bareum
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
// 먼저 알림을 등록해 기존 창을 여는 요청이 시작 도중에도 들어오게 한다.
let notifications = DistributedNotificationCenter.default()
notifications.addObserver(appDelegate, selector: #selector(AppDelegate.reopenViewer(_:)),
                          name: SingleInstance.reopenNotification, object: nil,
                          suspensionBehavior: .deliverImmediately)
do {
    if let instance = try SingleInstance.acquire(in: AppInfo.dataDirectory) {
        // 잠금을 도입하기 전에 만든 사본이 이미 떠 있으면 그 사본을 앞으로 보낸다.
        let running = Bundle.main.bundleIdentifier.flatMap { identifier in
            NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first {
                $0.processIdentifier != getpid() && $0.isFinishedLaunching && !$0.isTerminated
            }
        }
        if let running {
            running.unhide()
            running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        } else {
            app.setActivationPolicy(.regular)
            withExtendedLifetime(instance) { app.run() }
        }
    } else {
        notifications.postNotificationName(SingleInstance.reopenNotification, object: nil,
                                           userInfo: nil, deliverImmediately: true)
    }
} catch {
    fputs(Strings.lockFailure, stderr) // Bareum
    exit(EXIT_FAILURE)
}
