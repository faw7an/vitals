import Foundation
import Testing
@testable import Vitals

struct AlertLevelTests {
    @Test func entersAtTheExactThresholds() {
        #expect(AlertLevel.battery(temperature: nil, previous: .normal) == .normal)
        #expect(AlertLevel.battery(temperature: 38.5, previous: .normal) == .normal)
        #expect(AlertLevel.battery(temperature: 39.99, previous: .normal) == .normal)
        #expect(AlertLevel.battery(temperature: 40, previous: .normal) == .warm)
        #expect(AlertLevel.battery(temperature: 44.99, previous: .warm) == .warm)
        #expect(AlertLevel.battery(temperature: 45, previous: .normal) == .hot)
    }

    @Test func retainsEachAlertUntilItsExitThreshold() {
        #expect(AlertLevel.battery(temperature: 39.01, previous: .warm) == .warm)
        #expect(AlertLevel.battery(temperature: 39, previous: .warm) == .normal)
        #expect(AlertLevel.battery(temperature: 44.01, previous: .hot) == .hot)
        #expect(AlertLevel.battery(temperature: 44, previous: .hot) == .warm)
        #expect(AlertLevel.battery(temperature: 39, previous: .hot) == .normal)
        #expect(AlertLevel.battery(temperature: nil, previous: .hot) == .normal)
    }

    @Test func thermalAlertsDoNotAffectBatteryHysteresis() {
        let battery = AlertLevel.battery(temperature: 39.5, previous: .normal)
        #expect(AlertLevel.evaluate(battery: battery, thermalState: .critical) == .hot)
        #expect(AlertLevel.evaluate(battery: battery, thermalState: .serious) == .warm)
        #expect(AlertLevel.evaluate(battery: battery, thermalState: .nominal) == .normal)
        #expect(AlertLevel.evaluate(battery: .hot, thermalState: .serious) == .hot)
    }
}

extension AlertLevelTests {
    @Test func holdsAmberThroughThreeMissingReadingsAndRecovers() {
        var alert = BatteryAlert()
        #expect(alert.update(temperature: 42) == .warm)
        for _ in 0..<3 {
            #expect(alert.update(temperature: nil) == .warm)
        }
        #expect(alert.update(temperature: 42) == .warm)
        for _ in 0..<3 {
            #expect(alert.update(temperature: nil) == .warm)
        }
        #expect(alert.update(temperature: nil) == .normal)
        #expect(alert.update(temperature: nil) == .normal)
    }

    @Test func validReadingResumesNormalHysteresisAfterAMiss() {
        var alert = BatteryAlert()
        #expect(alert.update(temperature: 46) == .hot)
        #expect(alert.update(temperature: .nan) == .hot)
        #expect(alert.update(temperature: 44.5) == .hot)
        #expect(alert.update(temperature: 44) == .warm)
        #expect(alert.update(temperature: 39) == .normal)
    }
}
