import SwiftUI

struct CPUCard: View {
    let store: VitalsStore

    var body: some View {
        MetricCard(title: "CPU", symbol: "cpu", tint: .cyan) {
            MetricValue(value: store.cpu?.percent?.formatted() ?? "—", suffix: "% load")
            if let temperature = store.cpu?.tempC {
                let formatted = temperature.formatted(.number.precision(.fractionLength(1)))
                MetricDetail(title: "Hottest die", value: formatted + " °C")
            }
        }
    }
}
