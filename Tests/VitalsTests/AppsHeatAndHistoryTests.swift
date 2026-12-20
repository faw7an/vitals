import Foundation
import Testing
@testable import Vitals

struct AppsHeatAndHistoryTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Heat notification policy

    @Test func notifiesOnlyWhenTheLevelRises() {
        var policy = HeatNotificationPolicy()
        #expect(policy.level(after: .normal, at: origin) == nil)
        #expect(policy.level(after: .warm, at: origin) == .warm)
        #expect(policy.level(after: .warm, at: origin.addingTimeInterval(20)) == nil)
        #expect(policy.level(after: .hot, at: origin.addingTimeInterval(40)) == .hot)
        #expect(policy.level(after: .warm, at: origin.addingTimeInterval(60)) == nil, "cooling down is not an alert")
    }

    @Test func aHoveringTemperatureCannotRepeatTheSameAlertWithinTheCooldown() {
        var policy = HeatNotificationPolicy()
        #expect(policy.level(after: .hot, at: origin) == .hot)
        #expect(policy.level(after: .warm, at: origin.addingTimeInterval(60)) == .none)
        #expect(policy.level(after: .hot, at: origin.addingTimeInterval(120)) == nil, "inside the cooldown")
        #expect(policy.level(after: .normal, at: origin.addingTimeInterval(180)) == nil)
        let later = origin.addingTimeInterval(HeatNotificationPolicy.cooldown + 300)
        #expect(policy.level(after: .hot, at: later) == .hot, "after the cooldown it may alert again")
    }

    // MARK: Apps

    @Test func groupsHelpersWithTheirAppAndConvertsCPUTime() {
        let usage = ProcessSampler.group([
            ("Chrome", 1_000_000_000, 200 << 20), ("Chrome", 500_000_000, 100 << 20), ("Xcode", 250_000_000, 50 << 20),
        ], elapsed: 2)
        let chrome = usage.first { $0.name == "Chrome" }
        #expect(usage.count == 2)
        #expect(chrome?.cpuPercent == 75, "1.5 s of CPU over 2 s is 75% of one core")
        #expect(chrome?.memoryMiB == 300)
        #expect(ProcessSampler.group([("A", 5, 1)], elapsed: 0).first?.cpuPercent == 0)
    }

    @Test func namesAnAppByItsBundleNotItsHelper() {
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        #expect(ProcessSampler.appName(path: helper, fallback: "helper") == "Google Chrome")
        #expect(ProcessSampler.appName(path: "/usr/sbin/cfprefsd", fallback: "cfprefsd") == "cfprefsd")
        #expect(ProcessSampler.appName(path: "", fallback: "pid 7") == "pid 7")
    }

    @Test func ranksByTheRequestedResource() {
        let usage = [ProcessUsage(name: "A", cpuPercent: 10, memoryMiB: 900), ProcessUsage(name: "B", cpuPercent: 80, memoryMiB: 100),
                     ProcessUsage(name: "C", cpuPercent: 40, memoryMiB: 500)]
        #expect(ProcessRanking.cpu.top(usage, count: 2).map(\.name) == ["B", "C"])
        #expect(ProcessRanking.memory.top(usage, count: 2).map(\.name) == ["A", "C"])
    }

    @Test func formatsAppValues() {
        #expect(AppsView.text(ProcessUsage(name: "A", cpuPercent: 142.4, memoryMiB: 10), ranking: .cpu) == "142%")
        #expect(AppsView.text(ProcessUsage(name: "A", cpuPercent: 0, memoryMiB: 512), ranking: .memory) == "512 MB")
        #expect(AppsView.text(ProcessUsage(name: "A", cpuPercent: 0, memoryMiB: 1536), ranking: .memory) == "1.5 GB")
    }

    @Test func liveSamplingSeesThisProcess() async {
        let usage = await ProcessSampler().sample()
        #expect(usage.count > 5)
        #expect(usage.allSatisfy { $0.memoryMiB >= 0 && $0.cpuPercent >= 0 })
        #expect(usage.contains { $0.memoryMiB > 10 })
    }

    // MARK: Swap and storage history

    @Test func oldHistoryFilesWithoutSwapOrStorageStillLoad() throws {
        let json = #"[{"date": 790000000, "temperature": 36, "memory": 5.1}]"#
        let readings = try JSONDecoder().decode([HistoryReading].self, from: Data(json.utf8))
        #expect(readings.count == 1 && readings[0].swap == nil && readings[0].storage == nil)
        #expect(readings[0].memory == 5.1)
    }

    @Test func recordsSwapAndStorageFromASnapshot() {
        let memory = MemorySnapshot(usedGiB: 5.9, totalGiB: 8, pressure: .warning, swapUsedGiB: 4.8, swapTotalGiB: 6)
        let snapshot = VitalsSnapshot(dock: DockSnapshot(degrees: 36, sensorName: nil, alert: .normal), battery: nil, cpu: nil,
                                      memory: memory, thermal: .nominal, storage: StorageSensor.make(totalBytes: 245_000_000_000, availableBytes: 58_000_000_000))
        let reading = HistoryReading(date: origin, snapshot: snapshot)
        #expect(reading[.swap] == 4.8 && reading[.storage] == 187)
    }

    @Test func storageChartZoomsToTheDataAndNeverPassesTheDiskSize() {
        let flat = DetailView.storageScale(.init(minimum: 186, average: 186.5, maximum: 187), total: 245)
        #expect(flat == 185...188)
        #expect(DetailView.storageScale(.init(minimum: 244, average: 244, maximum: 244.5), total: 245).upperBound == 245)
        #expect(DetailView.storageScale(nil, total: nil).upperBound > DetailView.storageScale(nil, total: nil).lowerBound)
    }

    @Test func swapChartKeepsZeroWhenSmallAndZoomsWhenLarge() {
        #expect(DetailView.swapScale(.init(minimum: 0, average: 0.2, maximum: 0.4)) == 0...0.75)
        #expect(DetailView.swapScale(.init(minimum: 4.4, average: 4.6, maximum: 4.8)) == 4.0...5.25)
        #expect(DetailView.swapScale(nil).upperBound > 0)
    }

    @Test func detailPagesMatchWhatEachMetricCanShow() {
        #expect(DetailMetric.cpu.pages == [.history, .cores, .apps])
        #expect(DetailMetric.memory.pages == [.history, .apps])
        #expect(DetailMetric.storage.pages == [.history])
        #expect(DetailMetric.memory.secondary == .swap && DetailMetric.storage.main == .storage)
        #expect(DetailMetric.storage.format(187.4) == "187 GB")
    }
}
