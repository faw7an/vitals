import AppKit
import QuartzCore
import Testing
@testable import Vitals

@MainActor
@Suite(.serialized, .disabled(if: ProcessInfo.processInfo.environment["CI"] != nil, "Measures real window animation; needs a display compositor"))
struct PanelMotionTests {
    private struct Sample {
        let time: TimeInterval
        let scale: CGFloat
        let alpha: CGFloat
    }

    private func panelWindow() -> NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == "VitalsPanel" && $0.isVisible }
    }

    private func sample(for duration: TimeInterval, until stop: (() -> Bool)? = nil) async -> [Sample] {
        let start = CACurrentMediaTime()
        var samples: [Sample] = []
        while CACurrentMediaTime() - start < duration {
            if let window = panelWindow(), let layer = window.contentView?.subviews.first?.layer {
                let transform = layer.presentation()?.transform ?? layer.transform
                samples.append(Sample(time: CACurrentMediaTime() - start, scale: transform.m11, alpha: window.alphaValue))
            }
            if stop?() == true { break }
            try? await Task.sleep(for: .milliseconds(6))
        }
        return samples
    }

    @Test func closingFadesOutWithoutOvershootOrALingeringTail() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController(store: VitalsStore())
        controller.toggle()
        _ = await sample(for: 1.2)
        #expect(panelWindow() != nil)

        controller.dismiss()
        let closing = await sample(for: 2) { panelWindow() == nil }

        #expect(panelWindow() == nil, "the panel window must be removed after the collapse")
        let last = try #require(closing.last)
        #expect(last.time < 0.7, "the collapse must finish promptly, not linger")
        // Nothing may be left to pop: the window is (almost) fully transparent before it disappears.
        #expect(closing.map(\.alpha).min() ?? 1 <= 0.25)
        // Critically damped: it never goes meaningfully past the collapsed size.
        #expect(closing.map(\.scale).min() ?? 0 >= 0.05)
    }

    @Test func reopeningDuringACollapseRestoresTheFullPanel() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let controller = PanelController(store: VitalsStore())
        controller.toggle()
        _ = await sample(for: 1.2)

        controller.dismiss()
        _ = await sample(for: 0.09)
        controller.toggle()
        let reopening = await sample(for: 1.0)

        let window = try #require(panelWindow(), "the panel must survive a Dock click mid-collapse")
        #expect(window.alphaValue > 0.99)
        #expect(abs((reopening.last?.scale ?? 0) - 1) < 0.02)

        controller.dismiss()
        _ = await sample(for: 2) { panelWindow() == nil }
        #expect(panelWindow() == nil)
    }
}
