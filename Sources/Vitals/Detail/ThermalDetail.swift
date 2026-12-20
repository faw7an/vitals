import SwiftUI

struct ThermalDetail: View {
    let series: HistorySeries?

    var body: some View {
        if let series, !series.intervals.isEmpty {
            VStack(spacing: 3) {
                ForEach(0..<4) { state in
                    let value = Double(state)
                    MetricDetail(title: DetailMetric.thermalName(value),
                                 value: DetailView.durationText(series.duration { $0 == value }))
                }
            }
        }
    }
}
