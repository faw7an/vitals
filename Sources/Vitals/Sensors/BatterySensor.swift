import Foundation
import IOKit

struct BatterySnapshot: Equatable, Sendable {
    struct Health: Equatable, Sendable {
        let percent: Double
        let isEstimated: Bool
    }

    let tempC: Double?
    let health: Health?
    let cycles: Int?
    let isCharging: Bool?
    let percent: Int?
    let nominalCapacity: Int?
    let designCapacity: Int?
    let externalConnected: Bool?
    let fullyCharged: Bool?

    init(tempC: Double?, health: Health?, cycles: Int?, isCharging: Bool?, percent: Int?,
         nominalCapacity: Int? = nil, designCapacity: Int? = nil, externalConnected: Bool? = nil,
         fullyCharged: Bool? = nil) {
        self.tempC = tempC
        self.health = health
        self.cycles = cycles
        self.isCharging = isCharging
        self.percent = percent
        self.nominalCapacity = nominalCapacity
        self.designCapacity = designCapacity
        self.externalConnected = externalConnected
        self.fullyCharged = fullyCharged
    }

    /// - Parameter reportedHealth: Apple's own Maximum Capacity percentage (see `BatteryHealthReader`).
    static func parse(_ properties: [String: Any], hidTemperature: Double?, reportedHealth: Int? = nil) -> Self? {
        if properties["BatteryInstalled"] as? Bool == false { return nil }

        let data = properties["BatteryData"] as? [String: Any] ?? [:]
        func integer(_ key: String) -> Int? {
            properties[key] as? Int ?? data[key] as? Int
        }
        let current = integer("CurrentCapacity")
        let scale = integer("MaxCapacity")
        var percent: Int?
        if let current, let scale, current >= 0, scale > 0 {
            percent = Int((100 * min(1, Double(current) / Double(scale))).rounded())
        }

        var health: Health?
        if let maximum = reportedHealth ?? integer("Maximum Capacity Percent"), (1...100).contains(maximum) {
            health = Health(percent: Double(maximum), isEstimated: false)
        } else if let design = integer("DesignCapacity"), design > 0 {
            let nominal = integer("NominalChargeCapacity") ?? 0
            let capacity = nominal > 0 ? nominal : integer("AppleRawMaxCapacity") ?? 0
            if capacity > 0 {
                health = Health(percent: min(100, 100 * Double(capacity) / Double(design)), isEstimated: true)
            }
        }

        // AppleSmartBattery's Temperature field is in hundredths of a degree Celsius.
        let registryTemp = integer("Temperature").map { Double($0) / 100 }
            .flatMap { (0.01...100).contains($0) ? $0 : nil }
        let cycles = integer("CycleCount").flatMap { $0 >= 0 ? $0 : nil }
        let charging = properties["IsCharging"] as? Bool
        let temperature = hidTemperature ?? registryTemp
        guard temperature != nil || health != nil || cycles != nil || charging != nil || percent != nil else {
            return nil
        }
        return Self(tempC: temperature, health: health, cycles: cycles, isCharging: charging, percent: percent,
                    nominalCapacity: integer("NominalChargeCapacity"), designCapacity: integer("DesignCapacity"),
                    externalConnected: properties["ExternalConnected"] as? Bool,
                    fullyCharged: properties["FullyCharged"] as? Bool)
    }
}

final class BatterySensor {
    private var service: io_service_t = IO_OBJECT_NULL

    deinit {
        if service != IO_OBJECT_NULL { IOObjectRelease(service) }
    }

    func read(hidTemperature: Double?, reportedHealth: Int? = nil) -> BatterySnapshot? {
        if service == IO_OBJECT_NULL {
            service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        }

        var result: Unmanaged<CFMutableDictionary>?
        if service != IO_OBJECT_NULL,
           IORegistryEntryCreateCFProperties(service, &result, kCFAllocatorDefault, 0) != KERN_SUCCESS {
            IOObjectRelease(service)
            service = IO_OBJECT_NULL
        }
        let properties = result?.takeRetainedValue() as? [String: Any] ?? [:]
        return BatterySnapshot.parse(properties, hidTemperature: hidTemperature, reportedHealth: reportedHealth)
    }
}
