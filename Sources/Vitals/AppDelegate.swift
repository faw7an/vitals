import AppKit
import CoreFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = VitalsStore(history: HistoryStore(
        directory: URL.applicationSupportDirectory.appendingPathComponent("Vitals", isDirectory: true)
    ))
    private lazy var panel = PanelController(store: store)
    private let notifier = HeatNotifier()
    private var statusItem: StatusItemController?
    private var appliedDockIcon: Bool?
    private var dockIconObservation: NSKeyValueObservation?
    private var quitTimeout: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.disableAutomaticTermination("Keep the Vitals Dock tile up to date")
        NSApp.applicationIconImage = DockTileView.appIcon()
        installMenu()

        let tile = NSApp.dockTile
        let view = DockTileView(frame: NSRect(origin: .zero, size: tile.size))
        tile.contentView = view
        view.update(store.dock)
        tile.display()
        notifier.activate()
        store.onDockChange = { [weak self, weak view, weak tile] reading in
            view?.update(reading)
            tile?.display()
            self?.statusItem?.update(reading)
            self?.notifier.handle(reading)
        }
        panel.statusAnchor = { [weak self] in self?.statusItem?.screenFrame }
        applyPresentationMode()
        // KVO sees the in-app switch and writes from outside the app (`defaults write`) alike.
        dockIconObservation = UserDefaults.standard.observe(\.showInDock, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.applyPresentationMode() }
        }

        let workspace = NSWorkspace.shared.notificationCenter
        panel.recordActivation(NSWorkspace.shared.frontmostApplication)
        workspace.addObserver(self, selector: #selector(didActivateApplication(_:)),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(willSleep),
                              name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(didWake),
                              name: NSWorkspace.didWakeNotification, object: nil)
        store.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.toggle()
        return false
    }

    func applicationDidResignActive(_ notification: Notification) {
        panel.dismissAfterFocusChange()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard quitTimeout == nil else { return .terminateLater }
        store.stop()
        guard let history = store.history else { return .terminateNow }
        let timeout = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishQuit() }
        }
        quitTimeout = timeout
        RunLoop.main.add(timeout, forMode: .modalPanel)
        RunLoop.main.add(timeout, forMode: .default)
        Task.detached { [weak self] in
            await history.save()
            // AppKit can run its modal loop while waiting for this reply.
            let loop = CFRunLoopGetMain()
            let modes = [RunLoop.Mode.modalPanel.rawValue, RunLoop.Mode.default.rawValue] as CFArray
            CFRunLoopPerformBlock(loop, modes) {
                MainActor.assumeIsolated { self?.finishQuit() }
            }
            CFRunLoopWakeUp(loop)
        }
        return .terminateLater
    }

    private func finishQuit() {
        guard let quitTimeout else { return }
        quitTimeout.invalidate()
        self.quitTimeout = nil
        NSApp.reply(toApplicationShouldTerminate: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func willSleep() {
        store.sleep()
        panel.dismiss(restoreFocus: false)
        if let history = store.history {
            Task { await history.save() }
        }
    }

    @objc private func didWake() { store.wake() }

    @objc private func didActivateApplication(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.activationPolicy == .regular else { return }
        panel.recordActivation(app)
        panel.dismissAfterFocusChange()
    }

    private func installMenu() {
        let main = NSMenu()
        let application = NSMenuItem()
        let actions = NSMenu()
        actions.addItem(withTitle: "Show or Hide Vitals", action: #selector(togglePanel), keyEquivalent: "0")
            .target = self
        actions.addItem(withTitle: "Send Test Heat Alert", action: #selector(sendTestHeatAlert), keyEquivalent: "")
            .target = self
        actions.addItem(.separator())
        actions.addItem(withTitle: "Quit Vitals", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        application.submenu = actions
        main.addItem(application)
        NSApp.mainMenu = main
    }

    @objc private func togglePanel() { panel.toggle() }

    /// Dock icon (and Cmd+Tab entry) or menu-bar icon, following the "Dock icon" setting.
    private func applyPresentationMode() {
        let dockIcon = PresentationMode.showsDockIcon
        guard dockIcon != appliedDockIcon else { return }
        appliedDockIcon = dockIcon
        if dockIcon {
            statusItem = nil
            NSApp.setActivationPolicy(.regular)
            NSApp.dockTile.display()
        } else {
            NSApp.setActivationPolicy(.accessory)
            let controller = StatusItemController(
                toggle: { [weak self] in self?.panel.toggle() },
                showInDock: { UserDefaults.standard.set(true, forKey: PresentationMode.defaultsKey) },
                quit: { NSApp.terminate(nil) }
            )
            controller.update(store.dock)
            statusItem = controller
        }
    }

    @objc private func sendTestHeatAlert() { notifier.sendTest() }
}
