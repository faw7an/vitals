import Darwin
import Foundation
import Observation

struct DockSnapshot: Equatable, Sendable {
    let degrees: Int?
    let sensorName: String?
    let alert: AlertLevel
}

struct VitalsSnapshot: Equatable, Sendable {
    let dock: DockSnapshot
    let battery: BatterySnapshot?
    let cpu: CPUSnapshot?
    let memory: MemorySnapshot?
    let thermal: ProcessInfo.ThermalState
    var storage: StorageSnapshot?
}

struct VitalsSample: Sendable {
    let snapshot: VitalsSnapshot
    let date: Date
}

protocol VitalsSampling: Sendable {
    /// `detailed` is true while the panel is open: only then are the full sensor list and fresh storage needed.
    func read(resetSensors: Bool, detailed: Bool) async -> VitalsSample
}

private actor VitalsSampler: VitalsSampling {
    private let host = mach_host_self()
    private var cpu = CPUSensor()
    private let battery = BatterySensor()
    private lazy var hid = HIDTemperature()
    private var batteryAlert = BatteryAlert()
    private lazy var coreKinds = CPUTopology.kinds(count: ProcessInfo.processInfo.processorCount)
    // Apple's own Maximum Capacity %, cached: it moves over weeks, and reading it runs `pmset`.
    private var reportedHealth: Int?
    private var healthCheckedAt: ContinuousClock.Instant?
    private var healthCycles: Int?
    private static let healthRefresh: Duration = .seconds(6 * 3600)
    private static let healthRetry: Duration = .seconds(30 * 60)

    deinit { mach_port_deallocate(mach_task_self_, host) }

    // Free space moves slowly and the volume query costs ~5 ms, so it is re-read at most twice a minute.
    private var storage: StorageSnapshot?
    private var storageReadAt: ContinuousClock.Instant?

    private func cachedStorage() -> StorageSnapshot? {
        let now = ContinuousClock.now
        if let storageReadAt, now - storageReadAt < .seconds(30) { return storage }
        storage = StorageSensor.read()
        storageReadAt = now
        return storage
    }

    private func refreshHealth(cycles: Int?) {
        let now = ContinuousClock.now
        let due = healthCheckedAt.map { now - $0 >= Self.healthRefresh } ?? true
        guard due || (cycles != nil && cycles != healthCycles) else { return }
        healthCycles = cycles
        if let value = BatteryHealthReader.read() {
            reportedHealth = value
            healthCheckedAt = now
        } else {
            // Keep any earlier value and try again in half an hour.
            healthCheckedAt = now - (Self.healthRefresh - Self.healthRetry)
        }
    }

    func read(resetSensors: Bool, detailed: Bool) -> VitalsSample {
        if resetSensors { cpu.reset() }
        if resetSensors { hid?.rediscover() }
        if healthCheckedAt == nil { refreshHealth(cycles: nil) }

        let sampledAt = Date.now
        let cpuLoad = cpu.read(host: host)
        let temperatures = hid?.read(needCPU: true, needFallback: true, includeAll: detailed)
        let battery = battery.read(hidTemperature: temperatures?.battery?.celsius, reportedHealth: reportedHealth)
        // A changed cycle count means the capacity figure may have moved; refresh it for the next sample.
        refreshHealth(cycles: battery?.cycles)
        let thermal = ThermalSensor.read()
        let batteryLevel = batteryAlert.update(temperature: battery?.tempC)
        let fallback = battery?.tempC == nil ? temperatures?.hottest : nil
        let dock = DockSnapshot(
            degrees: (battery?.tempC ?? fallback?.celsius).map { Int($0.rounded()) },
            sensorName: fallback?.name,
            alert: AlertLevel.evaluate(battery: batteryLevel, thermalState: thermal)
        )

        let cores = cpu.cores.enumerated().map { index, percent in
            CoreLoad(index: index, kind: index < coreKinds.count ? coreKinds[index] : .unknown, percent: percent)
        }
        let details = CPUSnapshot(
            percent: cpuLoad, tempC: temperatures?.cpu.map { ($0.celsius * 10).rounded() / 10 },
            cores: cores, sensors: TemperatureGroup.make(from: temperatures?.all ?? [])
        )
        let memory = MemorySensor.read(host: host)
        let storage = cachedStorage()

        return VitalsSample(snapshot: VitalsSnapshot(dock: dock, battery: battery, cpu: details, memory: memory,
                                                      thermal: thermal, storage: storage), date: sampledAt)
    }
}

@MainActor
@Observable
final class VitalsStore {
    struct Cards: OptionSet {
        let rawValue: Int

        static let battery = Self(rawValue: 1 << 0)
        static let cpu = Self(rawValue: 1 << 1)
        static let memory = Self(rawValue: 1 << 2)
        static let thermal = Self(rawValue: 1 << 3)
        static let storage = Self(rawValue: 1 << 4)
    }

    private(set) var cards: Cards = []
    private(set) var battery: BatterySnapshot?
    private(set) var cpu: CPUSnapshot?
    private(set) var memory: MemorySnapshot?
    private(set) var storage: StorageSnapshot?
    private(set) var thermal: ProcessInfo.ThermalState?
    private(set) var dock = DockSnapshot(degrees: nil, sensorName: nil, alert: .normal)
    private(set) var panelOpen = false
    private(set) var liveHistoryRevision = 0
    private(set) var archiveHistoryRevision = 0
    let history: HistoryStore?

    @ObservationIgnored var onDockChange: ((DockSnapshot) -> Void)?
    @ObservationIgnored private let sampler: any VitalsSampling
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var cpuFollowUp: Task<Void, Never>?
    @ObservationIgnored private var current: VitalsSnapshot?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var samplingTask: Task<Void, Never>?
    @ObservationIgnored private var pending = false
    @ObservationIgnored private var sleeping = false
    @ObservationIgnored private var resetSensors = false
    @ObservationIgnored private var shouldPrimeCPU = false

    init(sampler: any VitalsSampling = VitalsSampler(), history: HistoryStore? = nil) {
        self.sampler = sampler
        self.history = history
    }

    func start() {
        schedule()
    }

    func setPanelOpen(_ open: Bool, sampleImmediately: Bool = true) {
        guard open != panelOpen else { return }
        panelOpen = open
        if !open {
            cpu = nil
            memory = nil
            storage = nil
        }
        if open {
            if !sampleImmediately {
                cpu = current?.cpu
                memory = current?.memory
                storage = current?.storage
            }
            cards = [.cpu, .memory, .thermal, .storage]
            if battery != nil || current == nil { cards.insert(.battery) }
        } else {
            cards = []
        }
        schedule(sampleImmediately: sampleImmediately)
    }

    func refreshOpenPanel() {
        if panelOpen { sample() }
    }

    func sleep() {
        sleeping = true
        generation += 1
        timer?.invalidate()
        timer = nil
        cpuFollowUp?.cancel()
        cpuFollowUp = nil
    }

    func wake() {
        sleeping = false
        resetSensors = true
        schedule()
    }

    func stop() {
        sleep()
    }

    private func schedule(sampleImmediately: Bool = true) {
        generation += 1
        timer?.invalidate()
        cpuFollowUp?.cancel()
        cpuFollowUp = nil
        shouldPrimeCPU = panelOpen
        guard !sleeping else { return }
        let interval: TimeInterval = panelOpen ? 2 : 20
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if sampleImmediately { sample() }
    }

    private func sample() {
        guard !sleeping else { return }
        guard samplingTask == nil else {
            pending = true
            return
        }

        pending = false
        let includeDetails = panelOpen
        let ticket = generation
        let reset = resetSensors
        let followUpAt = shouldPrimeCPU ? ContinuousClock.now.advanced(by: .milliseconds(400)) : nil
        resetSensors = false
        shouldPrimeCPU = false

        samplingTask = Task { [weak self, sampler] in
            let sample = await sampler.read(resetSensors: reset, detailed: includeDetails)
            guard let self else { return }
            let snapshot = sample.snapshot
            if ticket == generation, snapshot != current {
                current = snapshot
                if dock != snapshot.dock {
                    dock = snapshot.dock
                    onDockChange?(snapshot.dock)
                }
            }
            if ticket == generation {
                if battery != snapshot.battery { battery = snapshot.battery }
                if thermal != snapshot.thermal { thermal = snapshot.thermal }
                if includeDetails {
                    if cpu != snapshot.cpu { cpu = snapshot.cpu }
                    if memory != snapshot.memory { memory = snapshot.memory }
                    if storage != snapshot.storage { storage = snapshot.storage }
                }

                if let followUpAt, snapshot.cpu?.percent == nil {
                    cpuFollowUp = Task { [weak self] in
                        try? await Task.sleep(until: followUpAt, clock: .continuous)
                        guard let self, !Task.isCancelled, generation == ticket, cpu?.percent == nil else { return }
                        self.sample()
                    }
                }
                if let history {
                    let reading = HistoryReading(date: sample.date, snapshot: snapshot)
                    let update = await history.record(reading, battery: snapshot.battery, isOpen: includeDetails)
                    if update.archive { archiveHistoryRevision &+= 1 }
                    if update.live { liveHistoryRevision &+= 1 }
                }
            }
            samplingTask = nil
            if pending { self.sample() }
        }
    }
}
