import Foundation
import Testing
@testable import NotchIsland

@Suite("Pop-ups don't block the notch")
struct PopUpHoverTests {
    @Test func hoveringANotificationBannerKeepsItsButtons() {
        #expect(!NotchViewModel.hoverOpens(transientIsInteractive: true, overNotch: false))
    }

    @Test func movingIntoTheNotchOpensTheIsland() {
        #expect(NotchViewModel.hoverOpens(transientIsInteractive: true, overNotch: true))
    }

    @Test func hoveringOverTheLinkPopUpKeepsItsQuestion() {
        #expect(NotchViewModel.linkQuestionToRestore(offered: "What is a notch?", aiOn: true) == "What is a notch?")
        #expect(NotchViewModel.linkQuestionToRestore(offered: nil, aiOn: true) == nil) // another pop-up: nothing to restore
        #expect(NotchViewModel.linkQuestionToRestore(offered: "What is a notch?", aiOn: false) == nil) // AI tab off: dropped
    }

    @Test func otherPopUpsStillOpenOnHover() {
        #expect(NotchViewModel.hoverOpens(transientIsInteractive: false, overNotch: false))
        #expect(NotchViewModel.hoverOpens(transientIsInteractive: false, overNotch: true))
    }

    @Test(arguments: [(32.0 as CGFloat), 37, 24]) // notch, Dynamic Island, no notch (menu bar height)
    func notchBandIsTheTopStrip(height: CGFloat) {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(NotchViewModel.isInNotchBand(CGPoint(x: 756, y: 982), screenFrame: screen, notchHeight: height))
        #expect(NotchViewModel.isInNotchBand(CGPoint(x: 756, y: 982 - height), screenFrame: screen, notchHeight: height))
        #expect(!NotchViewModel.isInNotchBand(CGPoint(x: 756, y: 982 - height - 1), screenFrame: screen, notchHeight: height))
        // A second display above the main one: coordinates are offset, the band follows the screen's own top.
        let upper = CGRect(x: 0, y: 982, width: 1920, height: 1080)
        #expect(NotchViewModel.isInNotchBand(CGPoint(x: 960, y: 2062), screenFrame: upper, notchHeight: height))
        #expect(!NotchViewModel.isInNotchBand(CGPoint(x: 960, y: 1500), screenFrame: upper, notchHeight: height))
    }
}
