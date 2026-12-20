import Darwin
import Foundation

final class HIDTemperature {
    struct Reading {
        let name: String
        let celsius: Double
    }

    struct Temperatures {
        var battery: Reading?
        var cpu: Reading?
        var hottest: Reading?
        /// Every valid sensor reading; only filled when `read(includeAll:)` is asked for it.
        var all: [Reading] = []
    }

    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias Match = @convention(c) (CFTypeRef, CFDictionary) -> Void
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias FloatValue = @convention(c) (CFTypeRef, UInt32) -> Double

    private struct Sensor {
        let reference: CFTypeRef
        let name: String
        let isBattery: Bool
        let isCPU: Bool
    }

    private static let temperatureEvent: Int64 = 15
    private static let temperatureField: UInt32 = 15 << 16

    private let client: CFTypeRef
    private let copyServices: CopyServices
    private let copyProperty: CopyProperty
    private let copyEvent: CopyEvent
    private let floatValue: FloatValue
    private var sensors: [Sensor] = []
    private var nextDiscovery: ContinuousClock.Instant?

    init?() {
        // IOKit is already linked. Resolve the private symbols individually so missing
        // symbols on a future macOS release only disable HID temperatures.
        let processSymbols = UnsafeMutableRawPointer(bitPattern: -2)
        func load<T>(_ name: String, as type: T.Type) -> T? {
            dlsym(processSymbols, name).map { unsafeBitCast($0, to: type) }
        }

        guard let create = load("IOHIDEventSystemClientCreate", as: Create.self),
              let match = load("IOHIDEventSystemClientSetMatching", as: Match.self),
              let copyServices = load("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = load("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = load("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let floatValue = load("IOHIDEventGetFloatValue", as: FloatValue.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue()
        else { return nil }

        self.client = client
        self.copyServices = copyServices
        self.copyProperty = copyProperty
        self.copyEvent = copyEvent
        self.floatValue = floatValue
        match(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
    }

    func rediscover() {
        sensors.removeAll(keepingCapacity: true)
        nextDiscovery = nil
    }

    func read(needCPU: Bool, needFallback: Bool, includeAll: Bool = false) -> Temperatures {
        discoverIfNeeded()
        var temperatures = Temperatures()
        for sensor in sensors where includeAll || sensor.isBattery || (needCPU && sensor.isCPU) {
            guard let reading = read(sensor) else { continue }
            if includeAll { temperatures.all.append(reading) }
            if sensor.isBattery {
                keepHottest(reading, in: &temperatures.battery)
            }
            if needCPU && sensor.isCPU {
                keepHottest(reading, in: &temperatures.cpu)
            }
            // The "hottest sensor" fallback is only used when there is no battery reading, and it must
            // not change just because every sensor is being listed.
            if sensor.isBattery || (needCPU && sensor.isCPU) { keepHottest(reading, in: &temperatures.hottest) }
        }
        if needFallback && temperatures.battery == nil {
            for sensor in sensors where !sensor.isBattery && !(needCPU && sensor.isCPU) {
                if includeAll {
                    // Already read above; reuse the reading instead of querying the sensor again.
                    if let reading = temperatures.all.first(where: { $0.name == sensor.name }) {
                        keepHottest(reading, in: &temperatures.hottest)
                    }
                    continue
                }
                guard let reading = read(sensor) else { continue }
                keepHottest(reading, in: &temperatures.hottest)
            }
        }
        if temperatures.hottest == nil, !sensors.isEmpty { sensors.removeAll(keepingCapacity: true) }
        return temperatures
    }

    private func discoverIfNeeded() {
        let now = ContinuousClock.now
        guard sensors.isEmpty, nextDiscovery.map({ now >= $0 }) ?? true else { return }
        nextDiscovery = now.advanced(by: .seconds(20))
        guard let services = copyServices(client)?.takeRetainedValue() as NSArray? else { return }

        for service in services {
            let reference = service as CFTypeRef
            guard let name = copyProperty(reference, "Product" as CFString)?.takeRetainedValue() as? String,
                  !name.isEmpty else { continue }
            let kind = Self.classify(name)
            sensors.append(Sensor(reference: reference, name: name, isBattery: kind.battery, isCPU: kind.cpu))
        }
    }

    static func classify(_ name: String) -> (battery: Bool, cpu: Bool) {
        let normalized = name.lowercased()
        return (normalized.contains("battery"),
                normalized.contains("cpu") || normalized.contains("tdie") || normalized.contains("soc die"))
    }

    private func read(_ sensor: Sensor) -> Reading? {
        guard let event = copyEvent(sensor.reference, Self.temperatureEvent, 0, 0)?.takeRetainedValue()
        else { return nil }
        let celsius = floatValue(event, Self.temperatureField)
        guard (0.01...125).contains(celsius) else { return nil }
        return Reading(name: sensor.name, celsius: celsius)
    }

    private func keepHottest(_ candidate: Reading, in current: inout Reading?) {
        if let current, current.celsius > candidate.celsius ||
            (current.celsius == candidate.celsius && current.name <= candidate.name) { return }
        current = candidate
    }
}
