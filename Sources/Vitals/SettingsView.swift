import ServiceManagement
import SwiftUI

/// The panel's Settings page: every switch in one place.
struct SettingsView: View {
    let back: () -> Void

    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?
    @AppStorage(HeatNotifier.defaultsKey) private var heatAlerts = true
    @AppStorage(PresentationMode.defaultsKey) private var showInDock = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: back) {
                Label("Settings", systemImage: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back from settings to vitals")

            VStack(spacing: 0) {
                row("Launch at login", "Start Vitals when you log in.", isOn: Binding(
                    get: { status == .enabled },
                    // A closure literal: Xcode 26.6's compiler crashes on a method-reference thunk here.
                    set: { enabled in update(enabled) }
                ))
                divider
                row("Heat alerts", "Notify at 40 °C (warm) and 45 °C (hot).", isOn: $heatAlerts)
                divider
                row("Dock icon", "Off hides Vitals from the Dock and Cmd+Tab; it moves to the menu bar.", isOn: $showInDock)
            }
            .background(.white.opacity(0.05), in: .rect(cornerRadius: 12))

            if status == .requiresApproval {
                Button("Open Login Items Settings", action: SMAppService.openSystemSettingsLoginItems)
                    .buttonStyle(.link)
                    .font(.caption)
            }
            if let failure {
                Text(failure).font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text("Vitals \(Self.version)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    private var divider: some View {
        Rectangle().fill(.white.opacity(0.08)).frame(height: 1).padding(.leading, 12)
    }

    private func row(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private func update(_ enabled: Bool) {
        let service = SMAppService.mainApp
        failure = nil
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            failure = error.localizedDescription
        }
        status = service.status
    }
}
