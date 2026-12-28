import XCTest
@testable import CokacRemoteViewer

final class BareumEventTimeTests: XCTestCase {
    func testMeasuredHIDAndSessionTimestamps() {
        let hid = BareumEventTime.seconds(raw: 11_767_242_315_618, nowTicks: 11_767_242_336_882,
                                         nowNanoseconds: 490_301_764_036_791, numer: 125, denom: 3)
        XCTAssertEqual(hid, 490_301.763_150_750, accuracy: 0.000_000_001)

        let session = BareumEventTime.seconds(raw: 490_301_763_581_250, nowTicks: 11_767_242_337_586,
                                             nowNanoseconds: 490_301_764_066_125, numer: 125, denom: 3)
        XCTAssertEqual(session, 490_301.763_581_250, accuracy: 0.000_000_001)

        let injected = BareumEventTime.seconds(raw: 490_308_169_707_833, nowTicks: 11_767_397_730_313,
                                              nowNanoseconds: 490_308_238_763_125, numer: 125, denom: 3)
        XCTAssertEqual(injected, 490_308.169_707_833, accuracy: 0.000_000_001)
    }

    func testZeroUsesCurrentUptime() {
        XCTAssertEqual(BareumEventTime.seconds(raw: 0, nowTicks: 240_000_000,
                                              nowNanoseconds: 10_000_000_000, numer: 125, denom: 3), 10)
    }

    func testDurationsWithBothTimebases() {
        for (numer, denom): (UInt32, UInt32) in [(125, 3), (1, 1)] {
            let nowNanoseconds: UInt64 = 10_000_000_000
            let nowTicks = nowNanoseconds * UInt64(denom) / UInt64(numer)
            let start = BareumEventTime.seconds(raw: nowTicks, nowTicks: nowTicks, nowNanoseconds: nowNanoseconds,
                                               numer: numer, denom: denom)
            XCTAssertEqual(start, 10)
            for (nanoseconds, expected): (UInt64, Double) in [(100_000_000, 0.1), (500_000_000, 0.5), (1_000_000_000, 1)] {
                let ticks = nanoseconds * UInt64(denom) / UInt64(numer)
                let end = BareumEventTime.seconds(raw: nowTicks + ticks, nowTicks: nowTicks,
                                                 nowNanoseconds: nowNanoseconds, numer: numer, denom: denom)
                XCTAssertEqual(end - start, expected, accuracy: 0.000_000_001)
            }
        }
    }
}
