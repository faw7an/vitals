import Testing
@testable import Vitals

struct BatteryParsingTests {
    private let fixture: [String: Any] = [
        "CurrentCapacity": 44, "MaxCapacity": 100,
        "CycleCount": 93, "IsCharging": false,
        "BatteryData": [
            "DesignCapacity": 4563, "AppleRawMaxCapacity": 3676, "NominalChargeCapacity": 3803,
        ],
    ]

    @Test func usesNominalCapacityForEstimatedHealth() throws {
        let battery = try #require(BatterySnapshot.parse(fixture, hidTemperature: 37.2))
        #expect(battery.percent == 44)
        #expect(battery.cycles == 93)
        #expect(battery.isCharging == false)
        #expect(battery.tempC == 37.2)
        let health = try #require(battery.health)
        #expect(health.isEstimated)
        #expect(abs(health.percent - 83.34) < 0.02)
    }

    @Test func reportedMaximumCapacityTakesPrecedenceOverAnEstimate() throws {
        var properties = fixture
        properties["Maximum Capacity Percent"] = 86
        let battery = try #require(BatterySnapshot.parse(properties, hidTemperature: nil))
        #expect(battery.health == BatterySnapshot.Health(percent: 86, isEstimated: false))
    }

    @Test func fallsBackToRawCapacityWithFlatRegistryFields() throws {
        let battery = try #require(BatterySnapshot.parse([
            "CurrentCapacity": 44, "MaxCapacity": 100,
            "DesignCapacity": 4563, "AppleRawMaxCapacity": 3676,
            "Temperature": 3720, "IsCharging": true,
        ], hidTemperature: nil))
        let health = try #require(battery.health)
        #expect(abs(health.percent - 80.56) < 0.02)
        #expect(battery.tempC == 37.2)
        #expect(battery.isCharging == true)
    }

    @Test func discardsUnavailableMeasurements() throws {
        let battery = try #require(BatterySnapshot.parse([
            "CurrentCapacity": 44, "MaxCapacity": 100,
            "Temperature": 0, "BatteryData": ["DesignCapacity": 4563, "MaxCapacity": 100],
            "DeadBatteryBootData": ["AverageBattVirtualTemp": 3750],
        ], hidTemperature: nil))
        #expect(battery.tempC == nil)
        #expect(battery.health == nil)
        #expect(BatterySnapshot.parse(["BatteryInstalled": false], hidTemperature: nil) == nil)
    }
}
