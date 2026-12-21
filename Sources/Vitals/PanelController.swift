import AppKit
import SwiftUI
import QuartzCore

private final class VitalsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let store: VitalsStore
    private let presentation = PanelPresentation()
    private var panel: VitalsPanel?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var clickAway: Task<Void, Never>?
    private var opening = false
    private var closing = false
    private var motionID = UUID()
    private var motionLayer: CALayer?
    private var motionAnchor = CGPoint.zero
    private var localHitBounds: CGRect?
    private var previousApp: NSRunningApplication?
    private var focusTarget: NSRunningApplication?
    private var hitBounds: CGRect?
    /// Set while Vitals lives in the menu bar: the icon's screen frame. The panel then hangs below it.
    var statusAnchor: (() -> CGRect?)?

    init(store: VitalsStore) {
        self.store = store
        super.init()
    }

    func toggle() {
        clickAway?.cancel()
        clickAway = nil
        if closing, let panel {
            closing = false
            opening = true
            panel.makeKey()
            animate(panel, scale: 1) { [weak self] in self?.finishOpening() }
        } else if store.panelOpen {
            dismiss()
        } else {
            show()
        }
    }

    func recordActivation(_ application: NSRunningApplication?) {
        guard let application, application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              application.activationPolicy == .regular else { return }
        previousApp = application
    }

    func dismissAfterFocusChange() {
        guard store.panelOpen, !closing, clickAway == nil else { return }
        clickAway = Task { [weak self] in
            // Dock mouse-down precedes the reopen callback on the same click.
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self else { return }
            clickAway = nil
            dismiss(restoreFocus: false)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === panel { dismissAfterFocusChange() }
    }

    private func escape() {
        if presentation.showsSettings {
            presentation.setSettings(false, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        } else if presentation.selected != nil {
            presentation.select(nil, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        } else {
            dismiss()
        }
    }

    func dismiss(restoreFocus: Bool = true) {
        guard let panel, store.panelOpen, !closing else { return }
        clickAway?.cancel()
        clickAway = nil
        opening = false
        closing = true
        panel.ignoresMouseEvents = true
        animate(panel, scale: Self.collapsedScale) { [weak self] in
            self?.finishDismissal(restoreFocus: restoreFocus)
        }
    }

    private func finishDismissal(restoreFocus: Bool) {
        destroyPanel()
        store.setPanelOpen(false)
        defer { focusTarget = nil }
        guard restoreFocus, NSApp.isActive else { return }
        if let focusTarget, !focusTarget.isTerminated {
            NSApp.yieldActivation(to: focusTarget)
            if focusTarget.activate() { return }
        }
        NSApp.deactivate()
    }

    private func show() {
        let anchorFrame = statusAnchor?()
        let cursor = anchorFrame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main
        else { return }

        let dock = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")?["orientation"] as? String
        let size = CGSize(width: PanelView.width, height: PanelView.height)
        let position = anchorFrame != nil
            ? PanelPlacement.resolveBelow(anchorX: cursor.x, visible: screen.visibleFrame, size: size)
            : PanelPlacement.resolve(cursor: cursor, screen: screen.frame, visible: screen.visibleFrame,
                                     dockOrientation: dock, size: size)
        recordActivation(NSWorkspace.shared.frontmostApplication)
        focusTarget = previousApp
        presentation.selected = nil
        presentation.showsSettings = false

        let panel = VitalsPanel(contentRect: position, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.title = "Vitals"
        panel.identifier = NSUserInterfaceItemIdentifier("VitalsPanel")
        panel.setAccessibilityLabel("Vitals")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.acceptsMouseMovedEvents = true
        panel.delegate = self
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = true

        let view = NSHostingView(rootView: PanelView(
            store: store, presentation: presentation,
            dismiss: { [weak self] in self?.dismiss() },
            escape: { [weak self] in self?.escape() },
            panelBoundsChanged: { [weak self] in self?.updateHitShape($0) }
        ))
        view.sizingOptions = []
        let container = NSView(frame: CGRect(origin: .zero, size: position.size))
        container.wantsLayer = true
        view.wantsLayer = true
        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        self.panel = panel
        motionLayer = view.layer
        // From the Dock the panel grows up out of its bottom edge; from the menu bar, down out of its top edge.
        motionAnchor = CGPoint(x: min(max(cursor.x - position.minX, 0), position.width),
                               y: anchorFrame != nil ? position.height - 12 : 12)
        opening = true
        store.setPanelOpen(true, sampleImmediately: false)
        panel.contentView = container
        installMonitors()
        container.layoutSubtreeIfNeeded()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let motionLayer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            motionLayer.transform = transform(on: motionLayer, scale: Self.collapsedScale)
            CATransaction.commit()
        }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        panel.makeKey()
        animate(panel, scale: 1) { [weak self] in self?.finishOpening() }
    }

    private static let collapsedScale: CGFloat = 0.055
    private static let closeDuration: TimeInterval = 0.26

    private func transform(on layer: CALayer, scale: CGFloat) -> CATransform3D {
        let center = CGPoint(x: layer.bounds.width * layer.anchorPoint.x, y: layer.bounds.height * layer.anchorPoint.y)
        return CATransform3DTranslate(CATransform3DMakeScale(scale, scale, 1),
                                      (motionAnchor.x - center.x) * (1 / scale - 1),
                                      (motionAnchor.y - center.y) * (1 / scale - 1), 0)
    }

    private func animate(_ panel: VitalsPanel, scale: CGFloat, completion: @escaping @MainActor () -> Void) {
        let id = UUID()
        motionID = id
        guard let layer = motionLayer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            motionLayer?.removeAllAnimations()
            motionLayer?.transform = CATransform3DIdentity
            completion()
            return
        }

        let collapsing = scale < 1
        let start = layer.presentation()?.transform ?? layer.transform
        let end = transform(on: layer, scale: scale)
        let spring = CASpringAnimation(keyPath: "transform")
        if collapsing {
            // Critically damped and cut to a fixed length: no overshoot, and no long tail where a
            // tiny panel lingers before the window disappears.
            spring.mass = 0.6
            spring.stiffness = 520
            spring.damping = 2 * (spring.mass * spring.stiffness).squareRoot()
            spring.fromValue = NSValue(caTransform3D: start)
            spring.toValue = NSValue(caTransform3D: end)
            spring.duration = Self.closeDuration
        } else {
            spring.mass = 0.75
            spring.stiffness = 360
            spring.damping = 28
            spring.fromValue = NSValue(caTransform3D: start)
            spring.toValue = NSValue(caTransform3D: end)
            spring.duration = spring.settlingDuration
        }

        // Fade the whole window (not the layer, which would flatten the glass). Closing keeps full
        // opacity for most of the collapse and finishes at zero, so removing the window is invisible.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = collapsing ? Self.closeDuration : 0.12
            context.timingFunction = collapsing
                ? CAMediaTimingFunction(controlPoints: 0.45, 0, 0.9, 0.55)
                : CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = collapsing ? 0 : 1
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self, weak panel] in
            Task { @MainActor in
                guard let self, let panel, self.panel === panel, self.motionID == id else { return }
                completion()
            }
        }
        layer.transform = end
        layer.add(spring, forKey: "panelSpring")
        CATransaction.commit()
    }

    private func finishOpening() {
        guard let panel else { return }
        opening = false
        if let localHitBounds { hitBounds = panel.convertToScreen(localHitBounds) }
        updatePointer(at: NSEvent.mouseLocation)
        store.refreshOpenPanel()
    }

    private func updateHitShape(_ bounds: CGRect) {
        guard let panel, let view = panel.contentView else { return }
        let bounds = CGRect(x: bounds.minX, y: view.bounds.height - bounds.maxY,
                            width: bounds.width, height: bounds.height)
        guard bounds != localHitBounds else { return }
        localHitBounds = bounds
        if !opening {
            hitBounds = panel.convertToScreen(bounds)
            updatePointer(at: NSEvent.mouseLocation)
        }
    }

    private func updatePointer(at location: NSPoint) {
        guard !opening, !closing, let panel, hitBounds != nil else { return }
        let ignore = !containsPanelPoint(location)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    private func outsideClick(at location: CGPoint) {
        // A click on our own menu-bar icon is a toggle; let that action handle it.
        if let icon = statusAnchor?(), icon.insetBy(dx: -4, dy: -4).contains(location) {
            dismissAfterFocusChange()
            return
        }
        let dock = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")?["orientation"] as? String
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(location) }),
           PanelPlacement.isNearDock(location, screen: screen.frame, visible: screen.visibleFrame, dockOrientation: dock) {
            dismissAfterFocusChange()
        } else {
            dismiss(restoreFocus: false)
        }
    }

    private func containsPanelPoint(_ location: NSPoint) -> Bool {
        guard let hitBounds else { return false }
        return PanelPlacement.contains(location, in: hitBounds, radius: PanelView.cornerRadius)
    }

    private func installMonitors() {
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: buttons.union([.keyDown, .mouseMoved])) { [weak self] event in
            let shouldConsume = MainActor.assumeIsolated {
                guard let self, self.store.panelOpen else { return false }
                if event.type == .mouseMoved {
                    self.updatePointer(at: NSEvent.mouseLocation)
                    return false
                }
                if event.type == .keyDown, event.keyCode == 53 {
                    if !event.isARepeat { self.escape() }
                    return true
                }
                if event.type != .keyDown {
                    let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
                    if event.window !== self.panel || !self.containsPanelPoint(point) {
                        self.outsideClick(at: point)
                    }
                }
                return false
            }
            return shouldConsume ? nil : event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: buttons.union(.mouseMoved)) { [weak self] event in
            MainActor.assumeIsolated {
                if event.type == .mouseMoved { self?.updatePointer(at: NSEvent.mouseLocation) }
                else { self?.outsideClick(at: NSEvent.mouseLocation) }
            }
        }
    }

    private func destroyPanel() {
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        opening = false
        closing = false
        motionID = UUID()
        motionLayer = nil
        localHitBounds = nil
        hitBounds = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }
}

enum PanelPlacement {
    static func isNearDock(_ point: CGPoint, screen: CGRect, visible: CGRect, dockOrientation: String?) -> Bool {
        // An auto-hidden Dock can receive a click even when it reserves no visible frame.
        let edge: CGFloat = 96
        switch dockOrientation {
        case "left": return point.x < max(visible.minX, screen.minX + edge)
        case "right": return point.x > min(visible.maxX, screen.maxX - edge)
        default: return point.y < max(visible.minY, screen.minY + edge)
        }
    }

    static func contains(_ point: CGPoint, in bounds: CGRect, radius: CGFloat) -> Bool {
        guard bounds.contains(point) else { return false }
        let radius = min(radius, bounds.width / 2, bounds.height / 2)
        let dx = max(bounds.minX + radius - point.x, point.x - bounds.maxX + radius, 0)
        let dy = max(bounds.minY + radius - point.y, point.y - bounds.maxY + radius, 0)
        return dx * dx + dy * dy <= radius * radius
    }

    /// Panel hanging under a menu-bar icon: centred on it, clamped to the screen, touching the menu bar.
    static func resolveBelow(anchorX: CGFloat, visible: CGRect, size: CGSize) -> CGRect {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        let x = min(max(anchorX - width / 2, visible.minX), visible.maxX - width)
        // The glass sits at the window's top edge; leave a small gap under the menu bar.
        return CGRect(x: x, y: visible.maxY - height - 6, width: width, height: height)
    }

    static func resolve(cursor: CGPoint, screen: CGRect, visible: CGRect,
                        dockOrientation: String?, size: CGSize) -> CGRect {
        let width = min(size.width, visible.width)
        let height = min(size.height, visible.height)
        let sideDock = dockOrientation == "left" || dockOrientation == "right"
            || visible.minX - screen.minX > 12 || screen.maxX - visible.maxX > 12
        let nearBottom = cursor.y < visible.minY + 56
        let centerX = nearBottom && !sideDock ? cursor.x : visible.midX
        let x = min(max(centerX - width / 2, visible.minX), visible.maxX - width)
        return CGRect(x: x, y: visible.minY, width: width, height: height)
    }
}
