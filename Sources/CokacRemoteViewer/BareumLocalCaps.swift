import IOKit.hidsystem

protocol BareumLocalCaps: AnyObject {
    func read() -> Bool?
    func write(_ enabled: Bool) -> Bool
    func close()
}

/// 가로채는 동안에만 IOHIDSystem의 설정 연결을 쓴다.
final class BareumHIDCaps: BareumLocalCaps {
    private var handle: io_connect_t = 0
    private let selector = Int32(kIOHIDCapsLockState)

    func read() -> Bool? {
        if handle == 0 {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
            guard service != 0 else { return nil }
            defer { IOObjectRelease(service) }
            guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &handle) == KERN_SUCCESS
            else { return nil }
        }
        var enabled = false
        guard IOHIDGetModifierLockState(handle, selector, &enabled) == KERN_SUCCESS else { return nil }
        return enabled
    }

    func write(_ enabled: Bool) -> Bool {
        IOHIDSetModifierLockState(handle, selector, enabled) == KERN_SUCCESS
    }

    func close() {
        guard handle != 0 else { return }
        IOServiceClose(handle)
        handle = 0
    }

    deinit { close() }
}
