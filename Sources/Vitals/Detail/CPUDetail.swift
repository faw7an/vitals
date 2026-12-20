import SwiftUI

struct CPUDetail: View {
    let cpu: CPUSnapshot?

    var body: some View {
        if let temperature = cpu?.tempC {
            MetricDetail(title: "Hottest die",
                         value: temperature.formatted(.number.precision(.fractionLength(1))) + " °C")
        }
    }
}
