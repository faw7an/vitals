import AppKit

/// The menu-bar icon used when Vitals runs without a Dock icon. Showing in the Dock is what puts an app in
/// the Cmd+Tab switcher, so hiding it from there means living here instead.
@MainActor
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let toggle: () -> Void
    private let showInDock: () -> Void
    private let quit: () -> Void

    init(toggle: @escaping () -> Void, showInDock: @escaping () -> Void, quit: @escaping () -> Void) {
        self.toggle = toggle
        self.showInDock = showInDock
        self.quit = quit
        super.init()
        guard let button = item.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(clicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityLabel("Vitals")
        update(DockSnapshot(degrees: nil, sensorName: nil, alert: .normal))
    }

    deinit { MainActor.assumeIsolated { NSStatusBar.system.removeStatusItem(item) } }

    /// The icon's rectangle in screen coordinates, so the panel can hang from it.
    var screenFrame: CGRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    func update(_ reading: DockSnapshot) {
        guard let button = item.button else { return }
        button.image = Self.image(for: reading)
        button.setAccessibilityValue(reading.degrees.map { "\($0) degrees Celsius" } ?? "No reading")
    }

    /// The menu bar flattens coloured text on a status button, so the icon and number are drawn into one
    /// image. Normal is a template image (it follows light and dark menu bars); amber and red keep their colour.
    static func image(for reading: DockSnapshot) -> NSImage {
        let tint: NSColor? = switch reading.alert {
        case .normal: nil
        case .warm: .systemOrange
        case .hot: .systemRed
        }
        let ink = tint ?? .black
        let text = NSAttributedString(string: title(reading), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: ink,
        ])
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [ink]))
        let symbol = NSImage(systemSymbolName: "waveform.path", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        let symbolSize = symbol?.size ?? .zero
        let textSize = text.size()
        let size = NSSize(width: ceil(symbolSize.width + 5 + textSize.width), height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            symbol?.draw(in: NSRect(x: 0, y: (size.height - symbolSize.height) / 2,
                                    width: symbolSize.width, height: symbolSize.height))
            text.draw(at: NSPoint(x: symbolSize.width + 5, y: (size.height - textSize.height) / 2))
            return true
        }
        image.isTemplate = tint == nil
        return image
    }

    nonisolated static func title(_ reading: DockSnapshot) -> String {
        reading.degrees.map { "\($0)°" } ?? "—"
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "Show Vitals", action: #selector(menuToggle), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Show in Dock", action: #selector(menuShowInDock), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Vitals", action: #selector(menuQuit), keyEquivalent: "").target = self
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
        } else {
            toggle()
        }
    }

    @objc private func menuToggle() { toggle() }
    @objc private func menuShowInDock() { showInDock() }
    @objc private func menuQuit() { quit() }
}
