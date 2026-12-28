import Darwin

enum BareumEventTime {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    static func seconds(from raw: UInt64) -> Double {
        seconds(raw: raw, nowTicks: mach_absolute_time(),
                nowNanoseconds: clock_gettime_nsec_np(CLOCK_UPTIME_RAW),
                numer: timebase.numer, denom: timebase.denom)
    }

    static func seconds(raw: UInt64, nowTicks: UInt64, nowNanoseconds: UInt64,
                        numer: UInt32, denom: UInt32) -> Double {
        let nanosecondsPerSecond = 1_000_000_000.0
        guard raw != 0 else { return Double(nowNanoseconds) / nanosecondsPerSecond }

        // HID 탭의 하드웨어 이벤트는 mach 눈금일 수 있고, 같은 탭의 주입 이벤트는 나노초일 수 있다.
        let value = Double(raw)
        if abs(value - Double(nowTicks)) < abs(value - Double(nowNanoseconds)) {
            return value * Double(numer) / Double(denom) / nanosecondsPerSecond
        }
        return value / nanosecondsPerSecond
    }
}
