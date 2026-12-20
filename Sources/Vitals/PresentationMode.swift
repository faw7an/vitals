import Foundation

/// Whether Vitals has a Dock icon. A Dock icon is also what lists an app in Cmd+Tab; there is no supported
/// way to have one without the other, so the choice is Dock icon or menu-bar icon.
extension UserDefaults {
    /// KVO hook for the "Dock icon" setting; the value itself comes from `PresentationMode`.
    @objc dynamic var showInDock: Bool { PresentationMode.showsDockIcon }
}

enum PresentationMode {
    static let defaultsKey = "showInDock"

    static var showsDockIcon: Bool {
        UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true
    }
}
