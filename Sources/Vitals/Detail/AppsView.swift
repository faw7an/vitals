import SwiftUI

/// The apps using the most CPU or memory right now, grouped by app bundle.
struct AppsView: View {
    let ranking: ProcessRanking
    let usage: [ProcessUsage]
    private static let rows = 6

    var body: some View {
        let top = ranking.top(usage, count: Self.rows)
        VStack(alignment: .leading, spacing: 5) {
            if top.isEmpty {
                Text("Measuring apps…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                let peak = max(1, top.map(value).max() ?? 1)
                ForEach(top) { app in
                    HStack(spacing: 8) {
                        Text(app.name)
                            .font(.system(size: 11))
                            .lineLimit(1)
                            .frame(width: 118, alignment: .leading)
                        Capsule()
                            .fill(.white.opacity(0.10))
                            .frame(height: 6)
                            .overlay(alignment: .leading) {
                                GeometryReader { proxy in
                                    Capsule()
                                        .fill((ranking == .cpu ? Color.cyan : Color.purple).gradient)
                                        .frame(width: max(4, proxy.size.width * value(app) / peak))
                                }
                            }
                            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: value(app) / peak)
                        Text(Self.text(app, ranking: ranking))
                            .font(.system(size: 11).monospacedDigit())
                            .frame(width: 58, alignment: .trailing)
                            .contentTransition(.numericText())
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(app.name)
                    .accessibilityValue(Self.text(app, ranking: ranking))
                }
                Text(ranking == .cpu ? "% of one core, like Activity Monitor" : "Memory footprint, apps grouped with their helpers")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
        .padding(.top, 4)
    }

    private func value(_ app: ProcessUsage) -> Double {
        ranking == .cpu ? app.cpuPercent : app.memoryMiB
    }

    static func text(_ app: ProcessUsage, ranking: ProcessRanking) -> String {
        switch ranking {
        case .cpu:
            return Int(app.cpuPercent.rounded()).formatted() + "%"
        case .memory:
            return app.memoryMiB >= 1024
                ? (app.memoryMiB / 1024).formatted(.number.precision(.fractionLength(1))) + " GB"
                : Int(app.memoryMiB.rounded()).formatted() + " MB"
        }
    }
}
