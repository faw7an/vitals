import SwiftUI

/// Live load of every core plus every temperature sensor, for the CPU detail view's "Cores" page.
struct CPUCoresView: View {
    let cpu: CPUSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let cores = cpu?.cores, !cores.isEmpty {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(columns(cores), id: \.title) { column in
                        CoreColumn(title: column.title, cores: column.cores)
                    }
                }
            } else {
                Text("Measuring cores…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            if let groups = cpu?.sensors, !groups.isEmpty {
                VStack(spacing: 3) {
                    ForEach(groups) { group in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(group.title).foregroundStyle(.white.opacity(0.78))
                            Spacer(minLength: 4)
                            Text(group.display)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .contentTransition(.numericText())
                        }
                        .font(.system(size: 11))
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func columns(_ cores: [CoreLoad]) -> [(title: String, cores: [CoreLoad])] {
        let kinds: [(CoreKind, String)] = [(.efficiency, "Efficiency"), (.performance, "Performance"), (.unknown, "Cores")]
        return kinds.compactMap { kind, title in
            let matching = cores.filter { $0.kind == kind }
            return matching.isEmpty ? nil : (title, matching)
        }
    }

}

private struct CoreColumn: View {
    let title: String
    let cores: [CoreLoad]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.78))
            ForEach(Array(cores.enumerated()), id: \.element.id) { position, core in
                HStack(spacing: 6) {
                    Text("\(core.kind.letter)\(position + 1)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(width: 20, alignment: .leading)
                    LoadBar(fraction: Double(core.percent) / 100, tint: core.kind == .efficiency ? .teal : .cyan)
                    Text("\(core.percent)%")
                        .font(.system(size: 10).monospacedDigit())
                        .frame(width: 32, alignment: .trailing)
                        .contentTransition(.numericText())
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title) core \(position + 1)")
                .accessibilityValue("\(core.percent) percent")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LoadBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.10))
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint.gradient)
                        .frame(width: max(6, proxy.size.width * min(1, max(0, fraction))))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: fraction)
    }
}
