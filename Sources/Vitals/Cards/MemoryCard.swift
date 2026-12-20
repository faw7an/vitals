import SwiftUI

struct MemoryCard: View {
    let store: VitalsStore

    var body: some View {
        MetricCard(title: "Memory", symbol: "memorychip", tint: .purple) {
            let memory = store.memory
            MetricValue(value: memory?.usedGiB.formatted(.number.precision(.fractionLength(1))) ?? "—", suffix: " GiB")
            if let memory {
                MetricDetail(title: "Total", value: memory.totalGiB.formatted(.number.precision(.fractionLength(0))) + " GiB")
                if let swap = memory.swapUsedGiB {
                    MetricDetail(title: "Swap", value: Self.swapText(swap))
                }
                if let pressure = memory.pressure {
                    MetricDetail(title: "Pressure", value: pressure.rawValue)
                }
            }
        }
    }

    /// "None" below 0.05 GiB; otherwise one decimal.
    static func swapText(_ gibibytes: Double) -> String {
        gibibytes < 0.05 ? "None" : gibibytes.formatted(.number.precision(.fractionLength(1))) + " GiB"
    }
}
