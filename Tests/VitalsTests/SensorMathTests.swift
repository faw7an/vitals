import Darwin
import Testing
@testable import Vitals

struct SensorMathTests {
    @Test func computesDeltasAcrossCoresAndResetsWhenTopologyChanges() {
        var cpu = CPUSensor()
        func read(_ ticks: [Int32]) -> Int? {
            ticks.withUnsafeBufferPointer { cpu.consume(ticks: $0) }
        }
        #expect(read([100, 20, 10, 0, 200, 50, 40, 0]) == nil)
        #expect(read([105, 22, 15, 3, 201, 53, 49, 0]) == 50)
        #expect(read([105, 22, 15, 3, 201, 53, 49, 0]) == nil)
        #expect(read([105, 22, 15, 3]) == nil)
        cpu.reset()
        #expect(read([105, 22, 15, 3]) == nil)
    }

    @Test func handlesUnsignedTickRollover() {
        var cpu = CPUSensor()
        let first: [Int32] = [-2, 0, -2, 0]
        let second: [Int32] = [3, 0, 3, 0]
        #expect(first.withUnsafeBufferPointer { cpu.consume(ticks: $0) } == nil)
        #expect(second.withUnsafeBufferPointer { cpu.consume(ticks: $0) } == 50)
    }

    @Test func distinguishesBatteryDieAndOtherHIDSensors() {
        let battery = HIDTemperature.classify("Gas Gauge Battery")
        #expect(battery.battery && !battery.cpu)
        for name in ["PMU2 tdie1", "SoC Die", "CPU Die"] {
            let kind = HIDTemperature.classify(name)
            #expect(!kind.battery && kind.cpu)
        }
        let other = HIDTemperature.classify("NAND CH0 temp")
        #expect(!other.battery && !other.cpu)
    }

    @Test func countsAnonymousWiredAndCompressedPagesWithBounds() {
        let gibibyte: UInt64 = 1 << 30
        let usage = MemorySensor.usage(anonymous: 200_000, purgeable: 100_000, wired: 100_000,
                                       compressed: 62_144, pageSize: 16_384, totalBytes: 8 * gibibyte)
        #expect(usage.used == 4)
        #expect(usage.total == 8)
        let capped = MemorySensor.usage(anonymous: 1, purgeable: 5, wired: 70_000,
                                        compressed: 0, pageSize: 16_384, totalBytes: gibibyte)
        #expect(capped.used == 1)
        let empty = MemorySensor.usage(anonymous: 1, purgeable: 5, wired: 0,
                                        compressed: 0, pageSize: 16_384, totalBytes: gibibyte)
        #expect(empty.used == 0)
    }
}
