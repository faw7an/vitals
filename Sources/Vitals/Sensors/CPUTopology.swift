import Foundation
import IOKit

enum CoreKind: Sendable {
    case efficiency, performance, unknown

    var letter: String {
        switch self {
        case .efficiency: "E"
        case .performance: "P"
        case .unknown: "C"
        }
    }
}

struct CoreLoad: Equatable, Sendable, Identifiable {
    let index: Int
    let kind: CoreKind
    let percent: Int
    var id: Int { index }
}

/// One row of the temperature list: a set of sensors that belong together.
struct TemperatureGroup: Equatable, Sendable, Identifiable {
    let title: String
    /// One value per sensor, in sensor order (die sensors 1…N).
    let values: [Double]
    var id: String { title }

    /// A single sensor shows one decimal; a list of die sensors shows whole degrees so it fits one line.
    var display: String {
        if values.count == 1 { return values[0].formatted(.number.precision(.fractionLength(1))) + " °C" }
        // `rounded()` rounds halves away from zero (48.5 -> 49); the number formatter would round to even.
        return values.map { String(Int($0.rounded())) }.joined(separator: "  ") + " °C"
    }

    /// Groups the raw HID readings by what they measure. Names are Apple's own sensor names, for
    /// example `PMU tdie3` (a die sensor on the main PMU) or `NAND CH0 temp` (the SSD). Apple does not
    /// document which die sensor sits next to which core, so they are shown as sensors, not as cores.
    static func make(from readings: [HIDTemperature.Reading]) -> [TemperatureGroup] {
        func numbered(prefix: String) -> [Double] {
            readings
                .compactMap { reading -> (Int, Double)? in
                    guard reading.name.hasPrefix(prefix), let number = Int(reading.name.dropFirst(prefix.count))
                    else { return nil }
                    return (number, reading.celsius)
                }
                .sorted { $0.0 < $1.0 }
                .map(\.1)
        }
        func matching(_ test: (String) -> Bool) -> [Double] {
            readings.filter { test($0.name.lowercased()) }.map(\.celsius)
        }

        let groups: [(String, [Double])] = [
            ("CPU die", numbered(prefix: "PMU tdie")),
            ("CPU die (PMU 2)", numbered(prefix: "PMU2 tdie")),
            ("Storage", matching { $0.contains("nand") }),
            ("Battery", matching { $0.contains("battery") }),
            ("Other", matching { $0.contains("tdev") }),
        ]
        return groups.filter { !$1.isEmpty }.map { TemperatureGroup(title: $0, values: $1) }
    }
}

enum CPUTopology {
    /// Efficiency / performance type of each logical CPU, from the device tree (`/cpus/cpuN`,
    /// `cluster-type` = "E" or "P"). The index matches the order `host_processor_info` reports.
    static func kinds(count: Int) -> [CoreKind] {
        (0..<count).map { index in
            let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus/cpu\(index)")
            guard entry != IO_OBJECT_NULL else { return .unknown }
            defer { IOObjectRelease(entry) }
            guard let value = IORegistryEntryCreateCFProperty(entry, "cluster-type" as CFString,
                                                              kCFAllocatorDefault, 0)?.takeRetainedValue() as? Data,
                  let letter = value.first else { return .unknown }
            switch letter {
            case UInt8(ascii: "E"): return .efficiency
            case UInt8(ascii: "P"): return .performance
            default: return .unknown
            }
        }
    }
}
