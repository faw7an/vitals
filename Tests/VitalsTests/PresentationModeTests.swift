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
