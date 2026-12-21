import SwiftUI

enum DetailMetric: String, Hashable, Sendable {
    case battery = "Battery"
    case cpu = "CPU"
    case memory = "Memory"
    case thermal = "Thermal"
    case storage = "Storage"

    var main: HistoryMetric {
        switch self {
        case .battery: .temperature
        case .cpu: .load
        case .memory: .memory
        case .thermal: .thermal
        case .storage: .storage
        }
    }

    var secondary: HistoryMetric? {
        switch self {
        case .battery: .charge
        case .cpu: .die
        case .memory: .swap
        case .thermal, .storage: nil
        }
    }

    var tint: Color {
        switch self {
        case .battery, .thermal: .mint
        case .cpu: .cyan
        case .memory: .purple
        case .storage: .orange
        }
    }

    var unit: String {
        switch self {
        case .battery: " °C"
        case .cpu: "%"
        case .memory: " GiB"
        case .thermal: ""
        case .storage: " GB"
        }
    }

    var precision: Int { self == .cpu || self == .storage ? 0 : 1 }

    static func thermalName(_ number: Double) -> String {
        switch number {
        case 0: "Nominal"
        case 1: "Fair"
        case 2: "Serious"
        case 3: "Critical"
        default: "Unknown"
        }
    }

    static func thermalTint(_ number: Double) -> Color {
        switch number {
        case 0: .mint
        case 1: .yellow
        case 2: .orange
        case 3: .red
        default: .gray
        }
    }

    func format(_ value: Double) -> String {
        self == .thermal ? Self.thermalName(value) : value.formatted(.number.precision(.fractionLength(precision))) + unit
    }
}

enum DetailPage: String, CaseIterable, Identifiable {
    case history = "History"
    case cores = "Cores"
    case apps = "Apps"
    var id: Self { self }
}

extension DetailMetric {
    /// Pages the detail view can switch between; one page means no switcher.
    var pages: [DetailPage] {
        switch self {
        case .cpu: [.history, .cores, .apps]
        case .memory: [.history, .apps]
        default: [.history]
        }
    }
}

struct DetailView: View {
    let metric: DetailMetric
    let store: VitalsStore
    let back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var range = HistoryRange.hour
    @State private var selection: Date?
    @State private var series: [HistoryMetric: HistorySeries] = [:]
    @State private var wear: [HealthLog.Entry] = []
    @State private var loadedRange: HistoryRange?
    @State private var page: DetailPage
    @State private var processes: [ProcessUsage] = []
    @State private var sampler = ProcessSampler()

    init(metric: DetailMetric, store: VitalsStore, page: DetailPage = .history, back: @escaping () -> Void) {
        self.metric = metric
        self.store = store
        self.back = back
        _page = State(initialValue: metric.pages.contains(page) ? page : .history)
    }

    private var showsCores: Bool { metric == .cpu && page == .cores }
    private var showsApps: Bool { metric.pages.contains(.apps) && page == .apps }
    private var showsHistory: Bool { !showsCores && !showsApps }

    private enum Layout {
        static let mainChart: CGFloat = 105
        static let pairedChart: CGFloat = 81
        static let secondaryChart: CGFloat = 26
        static let emptyChart: CGFloat = 96
        static let scrubLabel: CGFloat = 12
    }

    private struct Request: Equatable {
        let range: HistoryRange
        let archiveRevision: Int
        let liveRevision: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            if metric.pages.count > 1 { pagePicker }
            MetricValue(value: currentValue, suffix: currentUnit)
            if showsCores {
                CPUCoresView(cpu: store.cpu)
            } else if showsApps {
                AppsView(ranking: metric == .memory ? .memory : .cpu, usage: processes)
            } else {
                traces
                if let main = series[metric.main], metric != .thermal, let stats = main.statistics {
                    HStack {
                        statistic("Min", stats.minimum)
                        Spacer()
                        statistic("Avg", stats.average)
                        Spacer()
                        statistic("Max", stats.maximum)
                    }
                }
                details
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: showsApps) {
            guard showsApps else {
                await sampler.reset()
                return
            }
            while !Task.isCancelled {
                let usage = await sampler.sample()
                guard !Task.isCancelled else { return }
                processes = usage
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .task(id: Request(range: range, archiveRevision: store.archiveHistoryRevision,
                          liveRevision: range.usesLiveUpdates ? store.liveHistoryRevision : 0)) {
            guard let history = store.history else { return }
            let selectedRange = range
            let metrics = [metric.main, metric.secondary].compactMap { $0 }
            let next = await history.series(metrics, range: selectedRange)
            let health = metric == .battery ? await history.healthTrend() : []
            guard !Task.isCancelled else { return }
            let animate = loadedRange != nil && loadedRange != selectedRange && !reduceMotion
            withAnimation(animate ? .easeInOut(duration: 0.20) : nil) {
                series = next
                if wear.map(\.date) != health.map(\.date) { wear = health }
                loadedRange = selectedRange
            }
        }
    }

    /// History / Cores / Apps on a row of its own: sharing the header row with the back button and the
    /// range picker left no slack, and the controls ran into each other.
    private var pagePicker: some View {
        HStack {
            Picker("Page", selection: $page) {
                ForEach(metric.pages) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.bottom, 2)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: back) {
                Label(metric.rawValue, systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(metric.tint)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .accessibilityLabel("Back from \(metric.rawValue) to vitals")
            Spacer()
            if showsHistory {
                Picker("Time range", selection: Binding(
                    get: { range },
                    set: { newRange in
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.20)) { range = newRange }
                        selection = nil
                    }
                )) {
                    ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 158)
            }
        }
    }

    private var currentValue: String {
        switch metric {
        case .battery:
            store.battery?.tempC.map { $0.formatted(.number.precision(.fractionLength(1))) }
                ?? store.battery?.percent?.formatted() ?? "—"
        case .cpu: store.cpu?.percent?.formatted() ?? "—"
        case .memory: store.memory?.usedGiB.formatted(.number.precision(.fractionLength(1))) ?? "—"
        case .thermal: store.thermal.map { DetailMetric.thermalName(Double($0.rawValue)) } ?? "—"
        case .storage: store.storage?.usedGB.formatted(.number.precision(.fractionLength(0))) ?? "—"
        }
    }

    private var currentUnit: String {
        if metric == .battery, store.battery?.tempC == nil {
            return store.battery?.percent == nil ? "" : "% charge"
        }
        return metric.unit
    }

    @ViewBuilder private var traces: some View {
        let main = series[metric.main]
        let extra = metric.secondary.flatMap { series[$0] }
        if main?.points.isEmpty != false && extra?.points.isEmpty != false {
            Text("Collecting data…")
                .foregroundStyle(.secondary)
                .font(.callout)
                .frame(maxWidth: .infinity, minHeight: Layout.emptyChart)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                if let main, !main.points.isEmpty {
                    if metric == .thermal {
                        ThermalTimeline(series: main, selection: $selection)
                            .frame(height: Layout.mainChart)
                    } else {
                        HistoryChart(series: main, title: metric.rawValue + metric.unit, tint: metric.tint,
                                     scale: primaryScale(main), heatBands: metric == .battery,
                                     reference: reference,
                                     selection: $selection)
                            .frame(height: extra?.points.isEmpty == false ? pairedMainHeight : Layout.mainChart)
                    }
                }
                if let extra, !extra.points.isEmpty {
                    HistoryChart(series: extra, title: extraTraits.title, tint: .teal, scale: extraScale(extra),
                                 compactLabel: extraTraits.label, selection: $selection)
                        .frame(height: secondaryHeight)
                }
                HStack(spacing: 8) {
                    Text(scrubText(main: main, extra: extra))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let outsideHeatThresholds, selection == nil {
                        Text(outsideHeatThresholds).fixedSize()
                            .accessibilityLabel("Heat thresholds outside this chart: \(outsideHeatThresholds)")
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(height: Layout.scrubLabel, alignment: .leading)
            }
        }
    }

    /// Swap is a trace worth reading, so Memory splits the chart area roughly 60/40 instead of 75/25.
    private var secondaryHeight: CGFloat { metric == .memory ? 46 : Layout.secondaryChart }
    private var pairedMainHeight: CGFloat { metric == .memory ? 61 : Layout.pairedChart }

    private var reference: Double? {
        switch metric {
        case .memory: store.memory?.totalGiB
        default: nil
        }
    }

    /// The small second trace under the main chart.
    private var extraTraits: (title: String, label: String, suffix: String, decimals: Int) {
        switch metric {
        case .battery: ("Battery charge", "Charge %", "% charge", 0)
        case .memory: ("Swap used", "Swap GiB", " GiB swap", 1)
        default: ("CPU die temperature", "Die °C", " °C die", 1)
        }
    }

    private func extraScale(_ series: HistorySeries) -> ClosedRange<Double> {
        switch metric {
        case .battery: 0...100
        case .memory: Self.swapScale(series.statistics)
        default: temperatureScale(series)
        }
    }

    private func scrubText(main: HistorySeries?, extra: HistorySeries?) -> String {
        guard let selection else { return "Hover or drag to inspect" }
        let point = main?.nearest(to: selection)
        let other = extra?.nearest(to: selection)
        guard let date = point?.date ?? other?.date else { return "No reading at this time" }
        var fields = [date.formatted(.dateTime.hour().minute().second())]
        if let point { fields.append(metric.format(point.value)) }
        if let other {
            fields.append(other.value.formatted(.number.precision(.fractionLength(extraTraits.decimals))) + extraTraits.suffix)
        }
        return fields.joined(separator: "  ·  ")
    }

    @ViewBuilder private var details: some View {
        switch metric {
        case .battery:
            BatteryDetail(battery: store.battery, series: series[.temperature], wear: wear, range: range)
        case .cpu:
            CPUDetail(cpu: store.cpu)
        case .memory:
            MemoryDetail(memory: store.memory)
        case .thermal:
            ThermalDetail(series: series[.thermal])
        case .storage:
            StorageDetail(storage: store.storage)
        }
    }

    private func statistic(_ label: String, _ value: Double) -> some View {
        Text("\(label) \(metric.format(value))")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.78))
    }

    private func primaryScale(_ series: HistorySeries) -> ClosedRange<Double> {
        switch metric {
        case .battery:
            return Self.batteryScale(series.statistics)
        case .cpu: return 0...100
        case .memory: return 0...max(1, store.memory?.totalGiB ?? 0, series.statistics?.maximum ?? 0)
        case .thermal: return 0...3
        case .storage: return Self.storageScale(series.statistics, total: store.storage?.totalGB)
        }
    }

    /// Swap grows and shrinks slowly; keep zero in view when it is small, otherwise zoom to the data.
    static func swapScale(_ statistics: HistorySeries.Statistics?) -> ClosedRange<Double> {
        let low = statistics?.minimum ?? 0
        let high = statistics?.maximum ?? low
        let padding = max(0.25, (high - low) * 0.3)
        let lower = low < 1 ? 0 : max(0, floor((low - padding) * 4) / 4)
        return lower...max(lower + 0.5, ceil((high + padding) * 4) / 4)
    }

    /// Disk use moves slowly, so a 0...total scale would draw a flat line; zoom to the data instead.
    static func storageScale(_ statistics: HistorySeries.Statistics?, total: Double?) -> ClosedRange<Double> {
        let low = statistics?.minimum ?? 0
        let high = statistics?.maximum ?? low
        let padding = max(1, (high - low) * 0.3)
        let lower = max(0, floor(low - padding))
        let upper = max(lower + 2, min(total ?? .infinity, ceil(high + padding)))
        return lower...upper
    }

    static func batteryScale(_ statistics: HistorySeries.Statistics?) -> ClosedRange<Double> {
        let low = statistics?.minimum ?? AlertLevel.warmDegrees
        let high = statistics?.maximum ?? low
        let padding = max(0.6, (high - low) * 0.20)
        return (floor((low - padding) * 2) / 2)...(ceil((high + padding) * 2) / 2)
    }

    private var outsideHeatThresholds: String? {
        guard metric == .battery, let main = series[metric.main], !main.points.isEmpty else { return nil }
        let scale = primaryScale(main)
        let marks = [AlertLevel.warmDegrees, AlertLevel.hotDegrees].compactMap { threshold -> String? in
            guard !scale.contains(threshold) else { return nil }
            return "\(threshold.formatted())°C \(threshold > scale.upperBound ? "↑" : "↓")"
        }
        return marks.isEmpty ? nil : marks.joined(separator: "  ·  ")
    }

    private func temperatureScale(_ series: HistorySeries) -> ClosedRange<Double> {
        ((series.statistics?.minimum ?? 0) - 1)...((series.statistics?.maximum ?? 1) + 1)
    }

    static func durationText(_ seconds: TimeInterval) -> String {
        let seconds = Int(seconds)
        if seconds < 60 { return "\(seconds) s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        let remainder = minutes % 60
        return remainder == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(remainder) min"
    }
}
