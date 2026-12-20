import Charts
import SwiftUI

struct BatteryDetail: View {
    let battery: BatterySnapshot?
    let series: HistorySeries?
    let wear: [HealthLog.Entry]
    let range: HistoryRange

    var body: some View {
        VStack(spacing: 3) {
            if let battery {
                HStack(spacing: 18) {
                    if let health = battery.health {
                        MetricDetail(title: health.isEstimated ? "Estimated health" : "Health",
                                     value: health.percent.formatted(.number.precision(.fractionLength(0))) + "%")
                    }
                    if let cycles = battery.cycles {
                        MetricDetail(title: "Cycles", value: cycles.formatted())
                    }
                }
                if let state = plugState(battery) {
                    MetricDetail(title: "Power", value: state)
                }
            }
            let warm = series?.duration { $0 >= AlertLevel.warmDegrees } ?? 0
            if warm > 0 {
                MetricDetail(title: "At or above \(AlertLevel.warmDegrees.formatted()) °C · \(range.rawValue)", value: DetailView.durationText(warm))
            }
            if wear.count >= 2 {
                HStack {
                    Text("30-day wear").font(.caption2).foregroundStyle(.secondary)
                    Chart(wear) { entry in
                        LineMark(x: .value("Day", entry.date), y: .value("Estimated health", entry.estimatedHealth))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(.mint)
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 15)
                    .accessibilityLabel("Estimated battery health over 30 days")
                }
            }
        }
    }

    private func plugState(_ battery: BatterySnapshot) -> String? {
        if battery.isCharging == true { return "Charging" }
        if battery.externalConnected == true, battery.fullyCharged == true { return "Plugged in, full" }
        if battery.externalConnected == true, battery.isCharging == false { return "Plugged in, not charging" }
        if battery.externalConnected == true { return "Plugged in" }
        if battery.externalConnected == false { return "On battery" }
        return nil
    }
}
