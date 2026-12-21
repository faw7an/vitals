import SwiftUI

@MainActor
@Observable
final class PanelPresentation {
    var selected: DetailMetric?
    /// Page the next opened detail view starts on; always History when a card is tapped.
    var page: DetailPage = .history
    /// The Settings page replaces the cards (or a detail view) until it is closed.
    var showsSettings = false

    func select(_ metric: DetailMetric?, reduceMotion: Bool) {
        page = .history
        withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : PanelView.spring) {
            showsSettings = false
            selected = metric
        }
    }

    func setSettings(_ shown: Bool, reduceMotion: Bool) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : PanelView.spring) {
            if shown { selected = nil }
            showsSettings = shown
        }
    }
}

struct PanelView: View {
    static let width: CGFloat = 444
    static let height: CGFloat = 494
    private static let gridHeight: CGFloat = 294
    static let cornerRadius: CGFloat = 28
    static let spring = Animation.spring(response: 0.44, dampingFraction: 0.78)

    let store: VitalsStore
    let presentation: PanelPresentation
    let dismiss: () -> Void
    let escape: () -> Void
    let panelBoundsChanged: (CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass

    var body: some View {
        GlassEffectContainer(spacing: 16) {
            panel
                .frame(width: Self.width, height: Self.height, alignment: .bottom)
        }
        .coordinateSpace(.named("VitalsPanelFrame"))
        .preferredColorScheme(.dark)
        .onExitCommand(perform: escape)
    }

    private var panel: some View {
        VStack(spacing: 12) {
            PanelHeader(store: store, dismiss: dismiss)
            ZStack {
                if presentation.showsSettings {
                    SettingsView {
                        presentation.setSettings(false, reduceMotion: reduceMotion)
                    }
                    .glassEffect(.regular.tint(.white.opacity(0.06)), in: .rect(cornerRadius: 18))
                    .transition(.opacity)
                } else if let selected = presentation.selected {
                    DetailView(metric: selected, store: store, page: presentation.page) {
                        presentation.select(nil, reduceMotion: reduceMotion)
                    }
                    .id(selected)
                    .glassEffect(.regular.tint(selected.tint.opacity(0.10)), in: .rect(cornerRadius: 18))
                    .glassEffectID(reduceMotion ? nil : selected, in: glass)
                    .transition(.opacity)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        if store.cards.contains(.battery) {
                            card(.battery) { BatteryCard(store: store) }
                        }
                        if store.cards.contains(.cpu) {
                            card(.cpu) { CPUCard(store: store) }
                        }
                        if store.cards.contains(.memory) {
                            card(.memory) { MemoryCard(store: store) }
                        }
                        if store.cards.contains(.thermal) {
                            card(.thermal) { ThermalCard(store: store) }
                        }
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: Self.gridHeight, alignment: .top)
            if store.cards.contains(.storage) {
                card(.storage) { StorageStrip(storage: store.storage) }
            }
            SettingsButton(isOn: presentation.showsSettings) {
                presentation.setSettings(!presentation.showsSettings, reduceMotion: reduceMotion)
            }
        }
        .padding(15)
        .background {
            RoundedRectangle(cornerRadius: Self.cornerRadius)
                .fill(.black.opacity(0.35))
                .overlay {
                    RoundedRectangle(cornerRadius: Self.cornerRadius)
                        .fill(LinearGradient(colors: [.cyan.opacity(0.14), .clear, .indigo.opacity(0.18)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .glassEffect(.regular.tint(Color(red: 0.07, green: 0.13, blue: 0.22).opacity(0.48)),
                     in: .rect(cornerRadius: Self.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGRect.self) { geometry in
            geometry.frame(in: .named("VitalsPanelFrame"))
        } action: { bounds in
            panelBoundsChanged(bounds)
        }
        .padding([.horizontal, .bottom], 12)
    }

    private func card<Content: View>(_ metric: DetailMetric, @ViewBuilder content: () -> Content) -> some View {
        DetailCardButton(action: { presentation.select(metric, reduceMotion: reduceMotion) }, content: content())
            .glassEffectID(reduceMotion ? nil : metric, in: glass)
            .accessibilityHint("Shows recent history")
    }

}

private struct DetailCardButton<Content: View>: View {
    let action: () -> Void
    let content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content
                .contentShape(.rect(cornerRadius: 18))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.48))
                        .padding(13)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(.white.opacity(hovering ? 0.35 : 0), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

private struct PanelHeader: View {
    let store: VitalsStore
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.path")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.mint)
                .frame(width: 34, height: 34)
                .background(.mint.opacity(0.13), in: .rect(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Vitals").font(.system(size: 23, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let fallback = store.dock.sensorName, let degrees = store.dock.degrees {
                    Text("\(fallback) · \(degrees)°C")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            Spacer()
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .background(.white.opacity(0.10), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Vitals")
        }
    }
}

private struct SettingsButton: View {
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(isOn ? "Done" : "Settings", systemImage: isOn ? "checkmark" : "gearshape")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.78))
                .padding(.horizontal, 14)
                .frame(height: 26)
                .background(.white.opacity(hovering ? 0.12 : 0.06), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityLabel(isOn ? "Close settings" : "Open settings")
    }
}

struct MetricCard<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .padding(12)
        .glassEffect(.regular.tint(tint.opacity(0.10)), in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.white.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
    }
}

struct MetricValue: View {
    let value: String
    var suffix = ""

    var body: some View {
        let figure = Text(value).font(.system(size: 26, weight: .semibold, design: .rounded))
        let unit = Text(suffix).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.78))
        Text("\(figure)\(unit)")
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.65)
        .contentTransition(.numericText())
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: value)
    }
}

struct MetricDetail: View {
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.white.opacity(0.78))
            Spacer(minLength: 2)
            Text(value)
                .lineLimit(1)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: value)
        }
        .font(.system(size: 11))
    }
}

/// Slim full-width disk usage bar under the cards. Tapping it opens the storage history.
struct StorageStrip: View {
    let storage: StorageSnapshot?

    static func size(_ gigabytes: Double) -> String {
        gigabytes >= 1000
            ? (gigabytes / 1000).formatted(.number.precision(.fractionLength(2))) + " TB"
            : gigabytes.formatted(.number.precision(.fractionLength(0))) + " GB"
    }

    static func summary(_ storage: StorageSnapshot) -> String {
        "\(size(storage.freeGB)) free of \(size(storage.totalGB))"
    }

    var body: some View {
        HStack(spacing: 10) {
            Label("Storage", systemImage: "internaldrive")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.orange)
            Capsule()
                .fill(.white.opacity(0.10))
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill((storage?.usedFraction ?? 0) > 0.9 ? Color.red.gradient : Color.orange.gradient)
                            .frame(width: max(6, proxy.size.width * (storage?.usedFraction ?? 0)))
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: storage?.usedFraction)
            Text(storage.map(Self.summary) ?? "—")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.leading, 14)
        .padding(.trailing, 30)
        .frame(height: 34)
        .glassEffect(.regular.tint(.orange.opacity(0.08)), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Storage")
        .accessibilityValue(storage.map(Self.summary) ?? "Unavailable")
    }
}
