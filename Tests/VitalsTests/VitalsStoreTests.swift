import Foundation
import Testing
@testable import Vitals

private actor ControlledSampler: VitalsSampling {
    struct Request: Equatable {
        let resetSensors: Bool
        var detailed = false
    }

    private(set) var requests: [Request] = []
    private var replies: [Int: CheckedContinuation<VitalsSnapshot, Never>] = [:]

    func read(resetSensors: Bool, detailed: Bool) async -> VitalsSample {
        let index = requests.count
        let date = Date.now
        requests.append(Request(resetSensors: resetSensors, detailed: detailed))
        let snapshot = await withCheckedContinuation { replies[index] = $0 }
        return VitalsSample(snapshot: snapshot, date: date)
    }

    func complete(_ index: Int, with snapshot: VitalsSnapshot) {
        replies.removeValue(forKey: index)?.resume(returning: snapshot)
    }
}

@MainActor
struct VitalsStoreTests {
    private func snapshot(degrees: Int = 42, cpu: Int? = nil, memory: MemorySnapshot? = nil) -> VitalsSnapshot {
        VitalsSnapshot(dock: DockSnapshot(degrees: degrees, sensorName: nil, alert: .warm),
                       battery: BatterySnapshot(tempC: Double(degrees), health: nil, cycles: nil,
                                                isCharging: nil, percent: nil),
                       cpu: cpu.map { CPUSnapshot(percent: $0, tempC: nil) },
                       memory: memory, thermal: .nominal)
    }

    private func waitFor(_ condition: () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        repeat {
            if await condition() { return true }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        } while ContinuousClock.now < deadline
        return false
    }

    @Test func opensWithFixedCardsAndPrimesCPUOnce() async {
        let sampler = ControlledSampler()
        let store = VitalsStore(sampler: sampler)
        defer { store.stop() }
        store.setPanelOpen(true)
        #expect(store.cards == [.battery, .cpu, .memory, .thermal, .storage])
        #expect(store.memory == nil)
        guard await waitFor({ await sampler.requests.count == 1 }) else {
            Issue.record("The opening sample did not start")
            return
        }
        // The full sensor list and fresh storage are only requested while the panel is open.
        #expect(await sampler.requests.first?.detailed == true)
        await sampler.complete(0, with: snapshot())
        guard await waitFor({ await sampler.requests.count == 2 }) else {
            Issue.record("The CPU follow-up did not start")
            return
        }
        let memory = MemorySnapshot(usedGiB: 4, totalGiB: 8, pressure: .normal)
        await sampler.complete(1, with: snapshot(cpu: 24, memory: memory))
        #expect(await waitFor { store.cpu?.percent == 24 })
        #expect(store.memory == memory)
        #expect(store.cards == [.battery, .cpu, .memory, .thermal, .storage])
        store.setPanelOpen(false)
        #expect(store.cpu == nil && store.memory == nil)
        #expect(store.cards.isEmpty)
        if await waitFor({ await sampler.requests.count == 3 }) {
            let close = await sampler.requests.last
            #expect(close == ControlledSampler.Request(resetSensors: false, detailed: false))
            await sampler.complete(2, with: snapshot())
        } else {
            Issue.record("The closed sample did not start")
        }
    }

    @Test func discardsInFlightDataAcrossSleepAndResetsOnWake() async {
        let sampler = ControlledSampler()
        let store = VitalsStore(sampler: sampler)
        defer { store.stop() }
        store.start()
        guard await waitFor({ await sampler.requests.count == 1 }) else {
            Issue.record("The initial sample did not start")
            return
        }
        store.sleep()
        store.wake()
        await sampler.complete(0, with: snapshot(degrees: 44))
        guard await waitFor({ await sampler.requests.count == 2 }) else {
            Issue.record("The wake sample did not start")
            return
        }
        #expect(store.dock.degrees == nil)
        let wake = await sampler.requests.last
        #expect(wake == ControlledSampler.Request(resetSensors: true))
        await sampler.complete(1, with: snapshot(degrees: 41))
        #expect(await waitFor { store.dock.degrees == 41 })
    }

    @Test func displaysClosedReadingsBeforeStartingTheOpeningRefresh() async {
        let sampler = ControlledSampler()
        let store = VitalsStore(sampler: sampler)
        defer { store.stop() }
        store.start()
        guard await waitFor({ await sampler.requests.count == 1 }) else {
            Issue.record("The initial sample did not start")
            return
        }
        let memory = MemorySnapshot(usedGiB: 3, totalGiB: 8, pressure: .normal)
        await sampler.complete(0, with: snapshot(cpu: 17, memory: memory))
        #expect(await waitFor { store.dock.degrees == 42 })

        store.setPanelOpen(true, sampleImmediately: false)
        #expect(store.cpu?.percent == 17)
        #expect(store.memory == memory)
        await Task.yield()
        #expect(await sampler.requests.count == 1)

        store.refreshOpenPanel()
        guard await waitFor({ await sampler.requests.count == 2 }) else {
            Issue.record("The refresh did not start")
            return
        }
        await sampler.complete(1, with: snapshot(cpu: 24, memory: memory))
        #expect(await waitFor { store.cpu?.percent == 24 })
    }
}
