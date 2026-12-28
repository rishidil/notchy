import Foundation
import Testing
@testable import NotchIsland

/// Settings → Features → Notch switches: the logo next to the notch when idle (notch Macs), always show a small logo
/// to click, and music & timer in the menu bar (Macs without a notch). Each is kept, and changes what the closed island
/// shows on the Macs it's offered on, and nothing on the others.
@Suite("Notch switches", .serialized)
struct NotchSwitchTests {
    static let keys = ["showIdleBadge", "showIdleLogoNoNotch", "showMenuBarActivities"]

    /// Runs `body` and puts the three settings back the way they were.
    @MainActor static func keepingSettings(_ body: () -> Void) {
        let saved = keys.map { AppDefaults.store.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { if let v { AppDefaults.store.set(v, forKey: k) } else { AppDefaults.store.removeObject(forKey: k) } } }
        body()
    }

    enum Mac: CaseIterable { case notch, noNotch, dynamicIsland }

    @MainActor static func model(_ mac: Mac) -> NotchViewModel {
        let vm = NotchViewModel(hasDynamicIsland: mac == .dynamicIsland, isolatedForTests: true)
        vm.hasNotch = mac != .noNotch
        vm.notchSize = CGSize(width: 185, height: 32)
        return vm
    }

    /// Every switch, on and off, on every kind of Mac, idle: only the Mac the switch is offered on changes.
    @Test @MainActor func eachSwitchChangesTheIdleIslandOnlyWhereItsOffered() {
        Self.keepingSettings {
            for mac in Mac.allCases {
                for badge in [false, true] {
                    for logo in [false, true] {
                        let vm = Self.model(mac)
                        defer { vm.collapse() }
                        vm.setShowIdleBadge(badge)
                        vm.setShowIdleLogoNoNotch(logo)
                        let name = "\(mac) badge \(badge) logo \(logo)"
                        switch mac {
                        case .notch:
                            #expect(vm.collapsedSize.width == 185 + (badge ? vm.idleBadgeWidth : 0), "[\(name)]")
                            #expect(!vm.isHiddenIdle && !vm.showsNoNotchLogo, "[\(name)]")
                        case .noNotch:
                            #expect(vm.showsNoNotchLogo == logo && vm.isHiddenIdle == !logo, "[\(name)]")
                            #expect(vm.collapsedSize.width == (logo ? vm.bandHeight + 16 : 185), "[\(name)]")
                        case .dynamicIsland:
                            #expect(vm.isHiddenIdle && !vm.showsNoNotchLogo && vm.collapsedSize.width == 185, "[\(name)]")
                        }
                    }
                }
            }
        }
    }

    /// Music & timer in the menu bar (Macs without a notch): off, a running timer doesn't open a live activity there;
    /// on, it does. Notch Macs always show it.
    @Test @MainActor func musicAndTimerInTheMenuBarFollowsTheSwitch() {
        Self.keepingSettings {
            for mac in [Mac.notch, .noNotch] {
                for on in [false, true] {
                    let vm = Self.model(mac)
                    defer { vm.timer.cancel(); vm.collapse() }
                    vm.setShowMenuBarActivities(on)
                    vm.timer.start(seconds: 300)
                    let shows = vm.activity != .none
                    #expect(shows == (mac == .notch || on), "[\(mac) \(on)] \(vm.activity)")
                }
            }
        }
    }

    /// Each switch is kept: a new start reads what was picked.
    @Test @MainActor func theSwitchesAreKept() {
        Self.keepingSettings {
            for on in [false, true] {
                let vm = Self.model(.noNotch)
                vm.setShowIdleBadge(on); vm.setShowIdleLogoNoNotch(on); vm.setShowMenuBarActivities(on)
                let again = Self.model(.noNotch)
                #expect(again.showIdleBadge == on && again.showIdleLogoNoNotch == on && again.showMenuBarActivities == on)
            }
        }
    }
}
