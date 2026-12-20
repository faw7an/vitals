import Foundation
import OSLog

enum HistoryRange: String, CaseIterable, Identifiable {
    case quarterHour = "15 min"
    case hour = "1 h"
    case day = "24 h"

    var id: Self { self }
    var usesLiveUpdates: Bool { self == .quarterHour }
    var duration: TimeInterval {
        switch self {
        case .quarterHour: 900
        case .hour: 3600
        case .day: 86_400
        }
    }
}

enum HistoryMetric: String {
    case temperature, charge, load, die, memory, thermal, swap, storage
}

struct HistoryReading: Codable, Equatable, Sendable {
    let date: Date
    var temperature: Double?
    var charge: Double?
    var load: Double?
    var die: Double?
    var memory: Double?
    var thermal: Double?
    /// Swap in use, GiB.
    var swap: Double?
    /// Data volume in use, decimal GB.
    var storage: Double?

    subscript(metric: HistoryMetric) -> Double? {
        switch metric {
        case .temperature: temperature
        case .charge: charge
        case .load: load
        case .die: die
        case .memory: memory
        case .thermal: thermal
        case .swap: swap
        case .storage: storage
        }
    }

    init(date: Date, temperature: Double? = nil, charge: Double? = nil, load: Double? = nil,
         die: Double? = nil, memory: Double? = nil, thermal: Double? = nil,
         swap: Double? = nil, storage: Double? = nil) {
        self.date = date
        self.temperature = temperature
        self.charge = charge
        self.load = load
        self.die = die
        self.memory = memory
        self.thermal = thermal
        self.swap = swap
        self.storage = storage
    }

    init(date: Date, snapshot: VitalsSnapshot) {
        self.init(date: date, temperature: snapshot.battery?.tempC,
                  charge: snapshot.battery?.percent.map(Double.init), load: snapshot.cpu?.percent.map(Double.init),
                  die: snapshot.cpu?.tempC, memory: snapshot.memory?.usedGiB, thermal: Double(snapshot.thermal.rawValue),
                  swap: snapshot.memory?.swapUsedGiB, storage: snapshot.storage?.usedGB)
    }
}

struct HistorySeries: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        let date: Date
        let value: Double
    }

    struct Statistics: Equatable, Sendable {
        let minimum: Double
        let average: Double
        let maximum: Double
    }

    struct Bucket: Equatable, Identifiable, Sendable {
        var id: Date { date }
        let date: Date
        /// Solid-line segment: breaks wherever readings are more than `gap` apart.
        let segment: Int
        /// Fill segment: only breaks across gaps longer than `bridgeLimit`, so a short outage
        /// (an app restart, a brief sleep) does not leave a hard vertical cut in the fill.
        let fill: Int
        let statistics: Statistics
    }

    /// A short stretch with no data, drawn dashed between two solid segments. It claims nothing about
    /// what happened in between; it only shows that the two sides belong together.
    struct Link: Equatable, Identifiable, Sendable {
        var id: Int { from.segment }
        let from: Bucket
        let to: Bucket
    }

    struct Interval: Equatable, Identifiable, Sendable {
        var id: Date { start }
        let start: Date
        let end: Date
        let value: Double
    }

    let domain: ClosedRange<Date>
    let points: [Point]
    let buckets: [Bucket]
    let links: [Link]
    let intervals: [Interval]
    let statistics: Statistics?

    /// Readings arrive every 20 s; a timer can slip by several seconds, so a break needs clearly more
    /// than two missed ticks.
    static let gap: TimeInterval = 90
    /// Gaps up to this long are bridged with a dashed link; longer ones are left empty.
    static let bridgeLimit: TimeInterval = 15 * 60

    init(readings: [HistoryReading], metric: HistoryMetric, domain: ClosedRange<Date>, limit: Int) {
        self.domain = domain
        let values = readings.compactMap { reading -> Point? in
            guard let value = reading[metric], value.isFinite else { return nil }
            return Point(date: reading.date, value: value)
        }
        let points = values.filter { domain.contains($0.date) }
        self.points = points
        statistics = Self.stats(points.map(\.value))

        let spans: [Interval] = zip(values, values.dropFirst()).compactMap { previous, next in
            let span = next.date.timeIntervalSince(previous.date)
            let start = max(previous.date, domain.lowerBound)
            let end = min(next.date, domain.upperBound)
            guard span <= Self.gap, start < end else { return nil }
            return Interval(start: start, end: end, value: previous.value)
        }

        if metric == .thermal {
            var joined: [Interval] = []
            for span in spans {
                if let previous = joined.last, previous.end == span.start, previous.value == span.value {
                    joined[joined.count - 1] = Interval(start: previous.start, end: span.end, value: span.value)
                } else {
                    joined.append(span)
                }
            }
            intervals = joined
        } else {
            intervals = spans
        }

        let width = max(1, domain.upperBound.timeIntervalSince(domain.lowerBound)) / Double(max(1, limit))
        var bins: [Bucket] = []
        var valuesInBin: [Double] = []
        var first: Date?
        var last: Date?
        var previousBin: Int?
        var segment = 0
        var fill = 0

        func flush() {
            guard let first, let last, let summary = Self.stats(valuesInBin) else { return }
            let date = first.addingTimeInterval(last.timeIntervalSince(first) / 2)
            bins.append(Bucket(date: date, segment: segment, fill: fill, statistics: summary))
            valuesInBin.removeAll(keepingCapacity: true)
        }

        for point in points {
            let index = min(max(0, limit - 1), Int(point.date.timeIntervalSince(domain.lowerBound) / width))
            let elapsed = last.map { point.date.timeIntervalSince($0) }
            let separated = elapsed.map { $0 > Self.gap } ?? false
            if previousBin != index || separated {
                flush()
                first = point.date
                if separated { segment += 1 }
                if elapsed.map({ $0 > Self.bridgeLimit }) ?? false { fill += 1 }
            }
            last = point.date
            previousBin = index
            valuesInBin.append(point.value)
        }
        flush()
        buckets = bins
        links = zip(bins, bins.dropFirst()).compactMap { before, after in
            before.segment != after.segment && before.fill == after.fill ? Link(from: before, to: after) : nil
        }
    }

    func duration(where predicate: (Double) -> Bool) -> TimeInterval {
        intervals.reduce(0) { $0 + (predicate($1.value) ? $1.end.timeIntervalSince($1.start) : 0) }
    }

    func nearest(to date: Date) -> Point? {
        var low = 0
        var high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].date < date { low = middle + 1 } else { high = middle }
        }
        // Written step by step: older Swift toolchains cannot type-check the chained version in time.
        var best: Point?
        var bestDistance = TimeInterval.infinity
        for index in [low - 1, low] where points.indices.contains(index) {
            let distance = abs(points[index].date.timeIntervalSince(date))
            if distance < bestDistance {
                best = points[index]
                bestDistance = distance
            }
        }
        return bestDistance <= Self.gap / 2 ? best : nil
    }

    private static func stats(_ values: [Double]) -> Statistics? {
        guard let low = values.min(), let high = values.max() else { return nil }
        return Statistics(minimum: low, average: values.reduce(0, +) / Double(values.count), maximum: high)
    }
}

private struct ReadingRing {
    private var storage: [HistoryReading?]
    private var next = 0
    private var count = 0

    init(capacity: Int) { storage = Array(repeating: nil, count: capacity) }

    mutating func append(_ reading: HistoryReading) {
        storage[next] = reading
        next = (next + 1) % storage.count
        count = min(count + 1, storage.count)
    }

    mutating func remove(atOrAfter date: Date) {
        let retained = values.filter { $0.date < date }
        self = ReadingRing(capacity: storage.count)
        for reading in retained { append(reading) }
    }

    var values: [HistoryReading] {
        let start = (next + storage.count - count) % storage.count
        return (0..<count).compactMap { storage[(start + $0) % storage.count] }
    }

    func values(in window: ClosedRange<Date>) -> [HistoryReading] {
        var newestFirst: [HistoryReading] = []
        for offset in 0..<count {
            let index = (next + storage.count - 1 - offset) % storage.count
            guard let reading = storage[index] else { continue }
            if reading.date < window.lowerBound { break }
            if reading.date <= window.upperBound { newestFirst.append(reading) }
        }
        return Array(newestFirst.reversed())
    }
}

actor HistoryStore {
    static let cadence: TimeInterval = 20
    private static let retention: TimeInterval = 86_400

    private let directory: URL
    private let logger = Logger(subsystem: "com.faw7an.vitals", category: "History")
    private var archive = ReadingRing(capacity: 4_320)
    private var live = ReadingRing(capacity: 90)
    private var health: HealthLog?
    private var nextArchive: Date?
    private var lastLive: Date?
    private var lastSeen: Date?
    private var liveCPUSum = 0.0
    private var liveCPUCount = 0
    private var nextHealthRetry: ContinuousClock.Instant?
    private var unsaved = 0

    init(directory: URL) { self.directory = directory }

    struct Update: Equatable, Sendable {
        var live = false
        var archive = false
    }

    @discardableResult
    func record(_ reading: HistoryReading, battery: BatterySnapshot?, isOpen: Bool) -> Update {
        loadIfNeeded(now: reading.date)
        let date = reading.date
        var update = Update()
        if let lastSeen, date < lastSeen {
            archive.remove(atOrAfter: date)
            live.remove(atOrAfter: date)
            nextArchive = nil
            lastLive = live.values.last?.date
            liveCPUSum = 0
            liveCPUCount = 0
            unsaved += 1
            update.archive = true
            update.live = true
        } else if let lastSeen, date.timeIntervalSince(lastSeen) > HistorySeries.gap {
            liveCPUSum = 0
            liveCPUCount = 0
        }
        lastSeen = date
        if isOpen, let load = reading.load {
            liveCPUSum += load
            liveCPUCount += 1
        }
        if isOpen, lastLive.map({ date.timeIntervalSince($0) >= 1.5 }) ?? true {
            live.append(reading)
            lastLive = date
            update.live = true
        }
        let scheduled = nextArchive ?? date
        // Anchor to the scheduled cadence so a late tick cannot cause the next tick to be skipped.
        let lead = isOpen ? 0.25 : Self.cadence * 0.15
        if date >= scheduled.addingTimeInterval(-lead) {
            var archivedReading = reading
            // Closed ticks already cover a long delta. While open use the short
            // samples collected since the preceding archive point.
            if isOpen, liveCPUCount > 0 { archivedReading.load = liveCPUSum / Double(liveCPUCount) }
            archive.append(archivedReading)
            liveCPUSum = 0
            liveCPUCount = 0
            update.archive = true
            let elapsedTicks = max(0, floor(date.timeIntervalSince(scheduled) / Self.cadence))
            nextArchive = scheduled.addingTimeInterval((elapsedTicks + 1) * Self.cadence)
            unsaved += 1
            recordHealth(battery, at: date)
            if unsaved >= 30 { save(now: date) }
        }
        return update
    }

    private func recordHealth(_ battery: BatterySnapshot?, at date: Date) {
        let now = ContinuousClock.now
        guard nextHealthRetry.map({ now >= $0 }) ?? true else { return }
        do {
            try health?.record(battery, at: date)
            nextHealthRetry = nil
        } catch {
            if nextHealthRetry == nil {
                logger.error("Could not save battery health: \(error.localizedDescription, privacy: .public)")
            }
            nextHealthRetry = now.advanced(by: .seconds(300))
        }
    }

    func series(_ metrics: [HistoryMetric], range: HistoryRange, now: Date = .now, limit: Int = 256) -> [HistoryMetric: HistorySeries] {
        loadIfNeeded(now: now)
        let lower = now.addingTimeInterval(-range.duration)
        let domain = lower...now
        let window = lower.addingTimeInterval(-HistorySeries.gap)...now
        let archived = archive.values(in: window)
        let readings = range.usesLiveUpdates
            ? Self.merge(archived: archived, live: live.values(in: window))
            : archived
        return Dictionary(uniqueKeysWithValues: Set(metrics).map {
            ($0, HistorySeries(readings: readings, metric: $0, domain: domain, limit: limit))
        })
    }

    static func merge(archived: [HistoryReading], live: [HistoryReading]) -> [HistoryReading] {
        var result: [HistoryReading] = []
        result.reserveCapacity(archived.count + live.count)
        var a = 0
        var b = 0
        while a < archived.count && b < live.count {
            if archived[a].date < live[b].date {
                result.append(archived[a])
                a += 1
            } else {
                if archived[a].date == live[b].date { a += 1 }
                result.append(live[b])
                b += 1
            }
        }
        result.append(contentsOf: archived[a...])
        result.append(contentsOf: live[b...])
        return result
    }

    func healthTrend(now: Date = .now) -> [HealthLog.Entry] {
        loadIfNeeded(now: now)
        return health?.recent(now: now) ?? []
    }

    func save(now: Date = .now) {
        guard unsaved > 0 else { return }
        let values = archive.values.filter { now.timeIntervalSince($0.date) <= Self.retention }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(values).write(to: directory.appendingPathComponent("history.json"), options: .atomic)
            unsaved = 0
        } catch {
            logger.error("Could not save vitals history: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func loadIfNeeded(now: Date) {
        guard health == nil else { return }
        health = HealthLog(file: directory.appendingPathComponent("health.json"))
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("history.json")),
              let readings = try? JSONDecoder().decode([HistoryReading].self, from: data) else { return }
        var lastDate: Date?
        for reading in readings.sorted(by: { $0.date < $1.date })
            where reading.date <= now && now.timeIntervalSince(reading.date) <= Self.retention && reading.date != lastDate {
            archive.append(reading)
            lastDate = reading.date
        }
        lastSeen = lastDate
        nextArchive = lastDate?.addingTimeInterval(Self.cadence)
    }
}
