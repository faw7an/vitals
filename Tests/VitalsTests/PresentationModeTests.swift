import Foundation
import Testing
@testable import Vitals

struct PresentationModeTests {
    @Test func menuBarTitleShowsWholeDegreesOrADash() {
        #expect(StatusItemController.title(DockSnapshot(degrees: 35, sensorName: nil, alert: .normal)) == "35°")
        #expect(StatusItemController.title(DockSnapshot(degrees: nil, sensorName: nil, alert: .normal)) == "—")
    }

    @Test func dockIconIsOnUnlessTheUserTurnedItOff() {
        let key = PresentationMode.defaultsKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(PresentationMode.showsDockIcon)
        UserDefaults.standard.set(false, forKey: key)
        #expect(!PresentationMode.showsDockIcon)
    }
}

@MainActor
struct SettingsPresentationTests {
    @Test func settingsReplacesADetailViewAndSelectingACardClosesSettings() {
        let presentation = PanelPresentation()
        presentation.select(.cpu, reduceMotion: true)
        presentation.setSettings(true, reduceMotion: true)
        #expect(presentation.showsSettings && presentation.selected == nil)
        presentation.select(.memory, reduceMotion: true)
        #expect(!presentation.showsSettings && presentation.selected == .memory)
        presentation.setSettings(false, reduceMotion: true)
        #expect(!presentation.showsSettings)
    }
}
