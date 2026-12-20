import Foundation
import Testing
@testable import Vitals

struct HealthAndCoresTests {
    // Trimmed from `pmset -g batt -xml` on the development Mac (macOS 27, Apple M2).
    private let pmsetXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <array>
        <dict>
            <key>BatteryHealth</key>
            <dict>
                <key>Battery Service Flags</key><integer>4</integer>
                <key>Maximum Capacity Percent</key><integer>86</integer>
                <key>nccAvg</key><integer>3692</integer>
            </dict>
            <key>Current Capacity</key><integer>13</integer>
        </dict>
    </array>
    </plist>
    """

    @Test func readsTheMaximumCapacityPercentThatMacOSReports() {
        #expect(BatteryHealthReader.parse(Data(pmsetXML.utf8)) == 86)
    }

    @Test func ignoresMissingOrImplausibleHealth() {
        let none = #"<?xml version="1.0"?><plist version="1.0"><array><dict><key>x</key><integer>1</integer></dict></array></plist>"#
        let zero = pmsetXML.replacingOccurrences(of: "<integer>86</integer>", with: "<integer>0</integer>")
        #expect(BatteryHealthReader.parse(Data(none.utf8)) == nil)
        #expect(BatteryHealthReader.parse(Data(zero.utf8)) == nil)
        #expect(BatteryHealthReader.parse(Data("not a plist".utf8)) == nil)
    }

    @Test func reportedHealthIsShownAsRealAndTheRatioStaysAnEstimate() throws {
        let registry: [String: Any] = [
            "CurrentCapacity": 44, "MaxCapacity": 100, "CycleCount": 94,
            "BatteryData": ["DesignCapacity": 4563, "NominalChargeCapacity": 3811, "AppleRawMaxCapacity": 3684],
        ]
        let real = try #require(BatterySnapshot.parse(registry, hidTemperature: 35, reportedHealth: 86))
        #expect(real.health == .init(percent: 86, isEstimated: false))
        let estimate = try #require(BatterySnapshot.parse(registry, hidTemperature: 35, reportedHealth: nil))
        #expect(estimate.health?.isEstimated == true)
        #expect(abs((estimate.health?.percent ?? 0) - 83.5) < 0.1)
        // An out-of-range report must not replace the estimate.
        let bogus = try #require(BatterySnapshot.parse(registry, hidTemperature: 35, reportedHealth: 140))
        #expect(bogus.health?.isEstimated == true)
    }

    @Test func reportsEachCoresOwnLoad() {
        var cpu = CPUSensor()
        // Two cores, four states each (user, system, idle, nice).
        func read(_ ticks: [Int32]) -> Int? { ticks.withUnsafeBufferPointer { cpu.consume(ticks: $0) } }
        #expect(read([0, 0, 0, 0, 0, 0, 0, 0]) == nil)
        #expect(cpu.cores.isEmpty)
        // Core 0: 30 busy + 70 idle. Core 1: fully idle.
        #expect(read([20, 10, 70, 0, 0, 0, 100, 0]) == 15)
        #expect(cpu.cores == [30, 0])
        cpu.reset()
        #expect(cpu.cores.isEmpty)
    }

    @Test func groupsThisMacsSensorsByWhatTheyMeasure() {
        let names: [(String, Double)] = [
            ("PMU tdie2", 48.5), ("PMU tdie1", 47.5), ("PMU2 tdie1", 46.8),
            ("NAND CH0 temp", 39), ("gas gauge battery", 35.6), ("gas gauge battery", 35.0),
            ("PMU tdev2", 40.8), ("PMU tcal", 51.9),
        ]
        let groups = TemperatureGroup.make(from: names.map { .init(name: $0.0, celsius: $0.1) })
        #expect(groups.map(\.title) == ["CPU die", "CPU die (PMU 2)", "Storage", "Battery", "Other"])
        #expect(groups[0].values == [47.5, 48.5], "die sensors are ordered by their number")
        #expect(groups[3].values == [35.6, 35.0])
        #expect(TemperatureGroup.make(from: []).isEmpty)
    }

    @Test func formatsSingleSensorsWithADecimalAndListsWithWholeDegrees() {
        #expect(TemperatureGroup(title: "Storage", values: [39]).display == "39.0 °C")
        #expect(TemperatureGroup(title: "CPU die", values: [47.5, 48.5, 47.4]).display == "48  49  47 °C")
    }
}
