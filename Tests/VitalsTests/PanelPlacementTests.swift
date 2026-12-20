import CoreGraphics
import Testing
@testable import Vitals

struct PanelPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let size = CGSize(width: 444, height: 448)

    @Test func anchorsToTheBottomDockAndClampsNearBothEdges() {
        let visible = CGRect(x: 0, y: 80, width: 1440, height: 790)
        let middle = PanelPlacement.resolve(cursor: CGPoint(x: 900, y: 30), screen: screen,
                                            visible: visible, dockOrientation: "bottom", size: size)
        #expect(middle.midX == 900)
        #expect(middle.minY == 80)
        for x in [1.0, 1439.0] {
            let edge = PanelPlacement.resolve(cursor: CGPoint(x: x, y: 30), screen: screen,
                                              visible: visible, dockOrientation: "bottom", size: size)
            #expect(visible.contains(edge))
            #expect(edge.minX == (x < 720 ? visible.minX : visible.maxX - size.width))
        }
    }

    @Test(arguments: ["left", "right"])
    func centersForVisibleAndAutoHiddenSideDocks(orientation: String) {
        let visible = CGRect(x: orientation == "left" ? 70 : 0, y: 0, width: 1370, height: 870)
        for area in [visible, screen] {
            let placement = PanelPlacement.resolve(cursor: CGPoint(x: 40, y: 25), screen: screen,
                                                   visible: area, dockOrientation: orientation, size: size)
            #expect(placement.midX == area.midX)
        }
    }

    @Test func onlyDockEdgeClicksNeedToWaitForAReopen() {
        #expect(!PanelPlacement.isNearDock(CGPoint(x: 720, y: 450), screen: screen,
                                          visible: screen, dockOrientation: "bottom"))
        #expect(PanelPlacement.isNearDock(CGPoint(x: 720, y: 40), screen: screen,
                                         visible: screen, dockOrientation: "bottom"))
        #expect(PanelPlacement.isNearDock(CGPoint(x: 40, y: 450), screen: screen,
                                         visible: screen, dockOrientation: "left"))
        #expect(PanelPlacement.isNearDock(CGPoint(x: 1410, y: 450), screen: screen,
                                         visible: screen, dockOrientation: "right"))
    }

    @Test func hitTestingRejectsTransparentMarginsAndRoundedCorners() {
        let glass = CGRect(x: 112, y: 80, width: 420, height: 400)
        #expect(PanelPlacement.contains(CGPoint(x: 150, y: 100), in: glass, radius: 28))
        #expect(!PanelPlacement.contains(CGPoint(x: 110, y: 200), in: glass, radius: 28))
        #expect(!PanelPlacement.contains(CGPoint(x: 113, y: 81), in: glass, radius: 28))
    }

    @Test func honorsAnOffsetScreenAndAutoHiddenBottomDock() {
        let offset = CGRect(x: -1280, y: 600, width: 1280, height: 800)
        let placement = PanelPlacement.resolve(cursor: CGPoint(x: -500, y: 601), screen: offset,
                                               visible: offset, dockOrientation: nil, size: size)
        #expect(placement.midX == -500)
        #expect(placement.minY == 600)
        let constrained = CGRect(x: -1280, y: 600, width: 390, height: 400)
        let clamped = PanelPlacement.resolve(cursor: CGPoint(x: -900, y: 601), screen: offset,
                                             visible: constrained, dockOrientation: "bottom", size: size)
        #expect(clamped == constrained)
    }

    @Test func hangsUnderAMenuBarIconAndClampsToTheScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let middle = PanelPlacement.resolveBelow(anchorX: 1000, visible: visible, size: size)
        #expect(middle.midX == 1000)
        #expect(middle.maxY <= visible.maxY, "never under the menu bar")
        #expect(visible.maxY - middle.maxY < 12, "close to the menu bar")
        #expect(PanelPlacement.resolveBelow(anchorX: 1435, visible: visible, size: size).maxX == visible.maxX)
        #expect(PanelPlacement.resolveBelow(anchorX: 3, visible: visible, size: size).minX == visible.minX)
    }
}
