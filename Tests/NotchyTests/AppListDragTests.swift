import Foundation
import Testing
@testable import NotchIsland

@Suite("Apps list drags")
struct AppListDragTests {
    /// In Settings → Home, dragging an app in the apps list put it before the row it was dropped on, so an app dropped on
    /// the next one stayed put and none could be dragged to the end. Now a dropped app takes that row's place, as tiles
    /// do on the grid. Sweeps every app dropped on every row of lists up to 6 long.
    @Test func anAppCanBeDraggedToEveryPlaceInTheList() {
        for n in 1...6 {
            let ids = (0..<n).map { "com.example.app\($0)" }
            for from in 0..<n {
                for to in 0..<n {
                    var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.apps, .wide)]), dynamicIsland: false, apps: ids)
                    d.moveApp(ids[from], onto: ids[to])
                    #expect(d.apps.firstIndex(of: ids[from]) == to, "\(n) apps: \(from) dropped on \(to) → \(d.apps)")
                    #expect(Set(d.apps) == Set(ids) && d.apps.count == n, "nothing lost or doubled")
                }
            }
        }
        // A drag that isn't one of the list's apps changes nothing.
        var d = HomeBuilderDraft(saved: HomeLayout(tiles: [HomeTile(.apps, .wide)]), dynamicIsland: false, apps: ["a.b", "c.d"])
        d.moveApp("e.f", onto: "a.b")
        d.moveApp("a.b", onto: "e.f")
        #expect(d.apps == ["a.b", "c.d"])
    }
}
