import SwiftUI

struct BatteryCard: View {
    let store: VitalsStore

    var body: some View {
        let battery = store.battery
        MetricCard(title: "Battery", symbol: battery?.isCharging == true ? "battery.100percent.bolt" : "battery.75percent",
                   tint: .mint) {
            if let temperature = battery?.tempC {
                MetricValue(value: temperature.formatted(.number.precision(.fractionLength(1))), suffix: " °C")
            } else if let percent = battery?.percent {
                MetricValue(value: percent.formatted(), suffix: "% charge")
            } else {
                MetricValue(value: "—")
            }
            if let health = battery?.health {
                MetricDetail(title: health.isEstimated ? "Estimated health" : "Health",
                             value: health.percent.formatted(.number.precision(.fractionLength(0))) + "%")
            }
            if let cycles = battery?.cycles {
                MetricDetail(title: "Cycles", value: cycles.formatted())
            }
            if let battery, let percent = battery.percent, battery.tempC != nil || battery.isCharging == true {
                MetricDetail(title: battery.isCharging == true ? "Charging" : "Charge", value: "\(percent.formatted())%")
            }
        }
    }
}
