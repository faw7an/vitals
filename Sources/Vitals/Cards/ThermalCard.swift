import SwiftUI

struct ThermalCard: View {
    let store: VitalsStore

    var body: some View {
        let state = store.thermal.map(display) ?? ("—", Color.gray)
        MetricCard(title: "Thermal", symbol: "thermometer.medium", tint: state.1) {
            MetricValue(value: state.0)
        }
    }

    private func display(_ state: ProcessInfo.ThermalState) -> (label: String, tint: Color) {
        switch state {
        case .nominal: return ("Normal", .mint)
        case .fair: return ("Fair", .yellow)
        case .serious: return ("Serious", .orange)
        case .critical: return ("Critical", .red)
        @unknown default: return ("Unknown", .gray)
        }
    }
}
