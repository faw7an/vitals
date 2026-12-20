import Charts
import SwiftUI

struct HistoryChart: View {
    let series: HistorySeries
    let title: String
    let tint: Color
    let scale: ClosedRange<Double>
    var heatBands = false
    var reference: Double?
    var compactLabel: String?
    private var compact: Bool { compactLabel != nil }
    @Binding var selection: Date?

    var body: some View {
        Chart {
            if heatBands {
                let warmStart = max(scale.lowerBound, AlertLevel.warmDegrees)
                let warmEnd = min(scale.upperBound, AlertLevel.hotDegrees)
                if warmStart < warmEnd {
                    heatBand(from: warmStart, to: warmEnd, color: .orange)
                }
                let hotStart = max(scale.lowerBound, AlertLevel.hotDegrees)
                if hotStart < scale.upperBound {
                    heatBand(from: hotStart, to: scale.upperBound, color: .red)
                }
                if scale.contains(AlertLevel.warmDegrees) {
                    RuleMark(y: .value("Amber", AlertLevel.warmDegrees)).foregroundStyle(.orange.opacity(0.7))
                }
                if scale.contains(AlertLevel.hotDegrees) {
                    RuleMark(y: .value("Red", AlertLevel.hotDegrees)).foregroundStyle(.red.opacity(0.7))
                }
            }
            if let reference {
                RuleMark(y: .value("Total", reference))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
            }
            ForEach(series.buckets) { bucket in
                AreaMark(x: .value("Time", bucket.date), yStart: .value("Baseline", scale.lowerBound),
                         yEnd: .value(title, bucket.statistics.average), series: .value("Fill segment", bucket.fill * 2))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [tint.opacity(0.25), tint.opacity(0.015)],
                                                     startPoint: .top, endPoint: .bottom))
                AreaMark(x: .value("Time", bucket.date), yStart: .value("Minimum", bucket.statistics.minimum),
                         yEnd: .value("Maximum", bucket.statistics.maximum), series: .value("Band segment", bucket.segment * 2 + 1))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(tint.opacity(0.25))
                LineMark(x: .value("Time", bucket.date), y: .value(title, bucket.statistics.average),
                         series: .value("Segment", bucket.segment))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: compact ? 1 : 1.8, lineCap: .round))
                    .foregroundStyle(tint)
            }
            // Dashed bridge over a short outage (restart, brief sleep): not data, just "same series".
            ForEach(series.links) { link in
                LineMark(x: .value("Time", link.from.date), y: .value(title, link.from.statistics.average),
                         series: .value("Gap", link.id))
                    .lineStyle(StrokeStyle(lineWidth: compact ? 1 : 1.4, lineCap: .round, dash: [2, 5]))
                    .foregroundStyle(tint.opacity(0.5))
                LineMark(x: .value("Time", link.to.date), y: .value(title, link.to.statistics.average),
                         series: .value("Gap", link.id))
                    .lineStyle(StrokeStyle(lineWidth: compact ? 1 : 1.4, lineCap: .round, dash: [2, 5]))
                    .foregroundStyle(tint.opacity(0.5))
            }
            ForEach(singleBuckets) { bucket in
                RuleMark(x: .value("Time", bucket.date), yStart: .value("Minimum", bucket.statistics.minimum),
                         yEnd: .value("Maximum", bucket.statistics.maximum))
                    .foregroundStyle(tint.opacity(0.5))
                PointMark(x: .value("Time", bucket.date), y: .value(title, bucket.statistics.average))
                    .foregroundStyle(tint)
                    .symbolSize(12)
            }
            if let last = series.points.last {
                PointMark(x: .value("Time", last.date), y: .value(title, last.value))
                    .foregroundStyle(tint)
                    .symbolSize(compact ? 14 : 24)
            }
            if let selection, let point = series.nearest(to: selection) {
                RuleMark(x: .value("Selected time", point.date))
                    .foregroundStyle(.white.opacity(0.44))
                PointMark(x: .value("Selected time", point.date), y: .value(title, point.value))
                    .foregroundStyle(.white)
                    .symbolSize(24)
            }
        }
        .modifier(HistoryTimeAxis(domain: series.domain, showsLabels: !compact))
        .chartYScale(domain: scale, range: .plotDimension(startPadding: 4, endPadding: 5))
        .chartYAxis {
            if let compactLabel {
                AxisMarks(position: .leading, values: [(scale.lowerBound + scale.upperBound) / 2]) {
                    AxisValueLabel { axisLabel(compactLabel, alignment: .leading) }
                }
            } else {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            axisLabel(number.formatted(.number.precision(.fractionLength(0...1))))
                        }
                    }
                }
            }
        }
        .chartXSelection(value: $selection)
        .accessibilityLabel(title)
    }

    private func axisLabel(_ text: String, alignment: Alignment = .trailing) -> some View {
        Text(text)
            .font(.caption2.monospacedDigit())
            .lineLimit(1)
            .frame(width: 56, alignment: alignment)
    }

    private var singleBuckets: [HistorySeries.Bucket] {
        let groups = Dictionary(grouping: series.buckets, by: \.segment)
        return series.buckets.filter { groups[$0.segment]?.count == 1 }
    }

    private func heatBand(from: Double, to: Double, color: Color) -> some ChartContent {
        RectangleMark(xStart: .value("Start", series.domain.lowerBound), xEnd: .value("End", series.domain.upperBound),
                      yStart: .value("Threshold", from), yEnd: .value("Upper bound", to))
            .foregroundStyle(color.opacity(0.13))
    }
}

struct ThermalTimeline: View {
    let series: HistorySeries
    @Binding var selection: Date?

    var body: some View {
        Chart {
            ForEach(series.intervals) { interval in
                RectangleMark(xStart: .value("Start", interval.start), xEnd: .value("End", interval.end),
                              yStart: .value("State", interval.value - 0.32),
                              yEnd: .value("State", interval.value + 0.32))
                    .foregroundStyle(DetailMetric.thermalTint(interval.value).opacity(0.8))
            }
            if let last = series.points.last {
                PointMark(x: .value("Time", last.date), y: .value("State", last.value))
                    .foregroundStyle(DetailMetric.thermalTint(last.value))
                    .symbolSize(20)
            }
            if let selection {
                RuleMark(x: .value("Selected time", selection))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .modifier(HistoryTimeAxis(domain: series.domain, showsLabels: true))
        .chartYScale(domain: -0.5...3.5, range: .plotDimension(startPadding: 4, endPadding: 5))
        .chartYAxis {
            AxisMarks(position: .leading, values: [0.0, 1, 2, 3]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let state = value.as(Double.self) {
                        Text(DetailMetric.thermalName(state)).font(.caption2)
                    }
                }
            }
        }
        .chartXSelection(value: $selection)
        .accessibilityLabel("Thermal state timeline")
    }
}

private struct HistoryTimeAxis: ViewModifier {
    let domain: ClosedRange<Date>
    let showsLabels: Bool

    func body(content: Content) -> some View {
        let labelInset = domain.upperBound.timeIntervalSince(domain.lowerBound) * 0.12
        content
            .chartXScale(domain: domain, range: .plotDimension(startPadding: 5, endPadding: 6))
            .chartXAxis {
                if showsLabels {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        if let date = value.as(Date.self),
                           date >= domain.lowerBound.addingTimeInterval(labelInset),
                           date <= domain.upperBound.addingTimeInterval(-labelInset) {
                            AxisValueLabel(anchor: .top) {
                                Text(date.formatted(.dateTime.hour().minute()))
                                    .font(.caption2.monospacedDigit())
                                    .fixedSize()
                            }
                        }
                    }
                }
            }
    }
}
