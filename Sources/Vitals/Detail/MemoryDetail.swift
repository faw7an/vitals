import SwiftUI

struct MemoryDetail: View {
    let memory: MemorySnapshot?

    var body: some View {
        if let memory {
            VStack(spacing: 3) {
                MetricDetail(title: "Total", value: memory.totalGiB.formatted() + " GiB")
                if let swap = memory.swapUsedGiB {
                    let total = memory.swapTotalGiB.map { $0 > 0.05 ? " of " + $0.formatted(.number.precision(.fractionLength(1))) + " GiB" : "" } ?? ""
                    MetricDetail(title: "Swap used", value: MemoryCard.swapText(swap) + (swap < 0.05 ? "" : total))
                }
                if let pressure = memory.pressure {
                    MetricDetail(title: "Pressure", value: pressure.rawValue)
                }
            }
        }
    }
}
