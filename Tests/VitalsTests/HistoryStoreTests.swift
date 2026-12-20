import Foundation
import Testing
@testable import Vitals

struct HistoryStoreTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func time(_ seconds: TimeInterval) -> Date { origin.addingTimeInterval(seconds) }

    @Test func downsamplesWithoutLosingPeaksOrJoiningGaps() throws {
        let resume = 20 + HistorySeries.gap + 5
        let readings = [
            HistoryReading(date: time(0), temperature: 35),
            HistoryReading(date: time(20), temperature: 49),
            HistoryReading(date: time(40)),
            HistoryReading(date: time(resume), temperature: 40),
            HistoryReading(date: time(resume + 20), temperature: 36),
        ]
        let series = HistorySeries(readings: readings, metric: .temperature,
                                   domain: time(0)...time(resume + 40), limit: 1)
        #expect(series.buckets.map(\.segment) == [0, 1])
        #expect(series.buckets.map(\.statistics.maximum) == [49, 40])
        #expect(series.statistics == .init(minimum: 35, average: 40, maximum: 49))
        #expect(series.duration { $0 >= 40 } == 20)
        #expect(series.nearest(to: time(40))?.value == 49)
        #expect(series.nearest(to: time(20 + HistorySeries.gap / 2 + 1)) == nil)
    }

    @Test func timerJitterDoesNotBreakTheLine() {
        // 20 s ticks that slip to ~45 s apart (timer coalescing, a panel toggle) must stay one segment.
        let readings = [0.0, 20, 65, 85, 130].map { HistoryReading(date: time($0), temperature: 36) }
        let series = HistorySeries(readings: readings, metric: .temperature, domain: time(0)...time(140), limit: 200)
        #expect(Set(series.buckets.map(\.segment)).count == 1)
        #expect(series.links.isEmpty)
    }

    @Test func shortOutagesAreBridgedWithAFillAndLongOnesAreLeftEmpty() {
        let readings = [
            HistoryReading(date: time(0), temperature: 35), HistoryReading(date: time(20), temperature: 35),
            // 140 s restart gap: bridged.
            HistoryReading(date: time(160), temperature: 36), HistoryReading(date: time(180), temperature: 36),
            // 2 h of sleep: a real break.
            HistoryReading(date: time(7_380), temperature: 37), HistoryReading(date: time(7_400), temperature: 37),
        ]
        let series = HistorySeries(readings: readings, metric: .temperature, domain: time(0)...time(7_500), limit: 400)
        #expect(series.buckets.map(\.segment) == [0, 0, 1, 1, 2, 2])
        #expect(series.buckets.map(\.fill) == [0, 0, 0, 0, 1, 1], "only the long sleep breaks the fill")
        #expect(series.links.count == 1)
        #expect(series.links.first?.from.date == time(20))
        #expect(series.links.first?.to.date == time(160))
    }

    @Test func combinesThermalIntervalsButExcludesTheGap() {
        let readings = [
            HistoryReading(date: time(0), thermal: 1),
            HistoryReading(date: time(20), thermal: 1),
            HistoryReading(date: time(40), thermal: 2),
            HistoryReading(date: time(80), thermal: 3),
            HistoryReading(date: time(80 + HistorySeries.gap + 1), thermal: 3),
        ]
        let series = HistorySeries(readings: readings, metric: .thermal,
                                   domain: time(10)...time(80 + HistorySeries.gap + 10), limit: 10)
        #expect(series.intervals.count == 2)
        #expect(series.duration { $0 == 1 } == 30)
        #expect(series.duration { $0 == 2 } == 40)
        #expect(series.duration { $0 == 3 } == 0)
    }

    @Test func persistsOnlyArchiveOnTheThirtiethTickAndRoundTrips() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(directory: folder)
        for index in 0..<30 {
            await store.record(HistoryReading(date: time(Double(index) * 20), load: Double(index)),
                               battery: nil, isOpen: false)
        }
        await store.record(HistoryReading(date: time(582), load: 99), battery: nil, isOpen: true)
        await store.save(now: time(582))
        let reload = HistoryStore(directory: folder)
        let archived = await reload.series([.load], range: .hour, now: time(582))
        let current = await store.series([.load], range: .quarterHour, now: time(582))
        let longer = await store.series([.load], range: .day, now: time(582))
        #expect(archived[.load]?.points.map(\.value) == (0..<30).map(Double.init))
        #expect(current[.load]?.points.last?.value == 99)
        #expect(longer[.load]?.points.last?.value == 29)
    }

    @Test func lateTicksDoNotSkipTheNextScheduledSample() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(directory: folder)
        // The last reading arrives after a real outage (more than `gap` after the previous one).
        let resume = 61.1 + HistorySeries.gap + 10
        let times = [0.0, 20.9, 40.1, 61.1, resume]
        for seconds in times {
            await store.record(HistoryReading(date: time(seconds), temperature: 36), battery: nil, isOpen: false)
        }
        let result = await store.series([.temperature], range: .quarterHour, now: time(resume + 1))
        let series = try #require(result[.temperature])
        let recordedTimes = series.points.map(\.date)
        let segments = series.buckets.map(\.segment)
        #expect(recordedTimes == times.map(time))
        #expect(segments == [0, 0, 0, 0, 1])
    }

    @Test func mergesInOrderAndPrefersLiveOnIdenticalTimestamps() {
        let a = HistoryReading(date: time(0), load: 10)
        let archived = HistoryReading(date: time(20), load: 25)
        let live = HistoryReading(date: time(20), load: 31)
        let middle = HistoryReading(date: time(10), load: 20)
        let end = HistoryReading(date: time(40), load: 42)
        #expect(HistoryStore.merge(archived: [a, archived, end], live: [middle, live]) == [a, middle, live, end])
        #expect(HistoryStore.merge(archived: [], live: [live]) == [live])
    }

    @Test func archivesAnAverageAndExposesActualChangesForRefresh() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(directory: folder)
        let first = await store.record(HistoryReading(date: time(0), load: 10), battery: nil, isOpen: false)
        let open = await store.record(HistoryReading(date: time(16), load: 20), battery: nil, isOpen: true)
        let extra = await store.record(HistoryReading(date: time(16.4), load: 30), battery: nil, isOpen: true)
        let end = await store.record(HistoryReading(date: time(20), load: 70), battery: nil, isOpen: true)
        #expect(first == HistoryStore.Update(live: false, archive: true))
        #expect(open == HistoryStore.Update(live: true, archive: false))
        #expect(extra == HistoryStore.Update(live: false, archive: false))
        #expect(end == HistoryStore.Update(live: true, archive: true))
        let short = await store.series([.load], range: .quarterHour, now: time(20))
        let long = await store.series([.load], range: .hour, now: time(20))
        #expect(short[.load]?.points.last?.value == 70)
        #expect(long[.load]?.points.last?.value == 40)
    }

    @Test func resumesArchivingAfterTheClockMovesBack() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(directory: folder)
        for seconds in [0.0, 20, 40, 10, 30] {
            await store.record(HistoryReading(date: time(seconds), load: seconds), battery: nil, isOpen: true)
        }
        let series = await store.series([.load], range: .quarterHour, now: time(50))
        let values = series[.load]?.points.map { $0.value }
        #expect(values == [0, 10, 30])
    }

    @Test func boundsTheArchiveAndIgnoresCorruptFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("history.json")
        try Data("corrupt".utf8).write(to: file)
        let empty = await HistoryStore(directory: folder).series([.memory], range: .day, now: time(0))
        #expect(empty[.memory]?.points.isEmpty == true)
        let unordered = (0...4_322).reversed().map {
            HistoryReading(date: time(-Double($0) * 20), memory: Double($0))
        }
        try JSONEncoder().encode(unordered).write(to: file)
        let restored = await HistoryStore(directory: folder).series([.memory], range: .day, now: time(0))
        #expect(restored[.memory]?.points.count == 4_320)
        #expect(restored[.memory]?.points.first?.value == 4_319)
        #expect(restored[.memory]?.points.last?.value == 0)
    }

    @Test func writesAtMostOneWearEntryPerDay() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(directory: folder)
        let first = Calendar.current.startOfDay(for: origin).addingTimeInterval(3600)
        let second = try #require(Calendar.current.date(byAdding: .day, value: 1, to: first))
        let battery = BatterySnapshot(tempC: 38, health: nil, cycles: 93, isCharging: false, percent: 40,
                                      nominalCapacity: 3800, designCapacity: 4560)
        for date in [first, first.addingTimeInterval(30), second] {
            await store.record(HistoryReading(date: date), battery: battery, isOpen: false)
        }
        let restored = await HistoryStore(directory: folder).healthTrend(now: second)
        #expect(restored.count == 2)
        #expect(restored.map(\.cycles) == [93, 93])
        #expect(abs((restored.first?.estimatedHealth ?? 0) - 83.33) < 0.01)
    }
}
