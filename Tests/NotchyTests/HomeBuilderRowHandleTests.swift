import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

/// Settings → Home, the switches row's drag handle.
@Suite struct HomeBuilderRowHandleTests {
    /// The handle that moves the switches row was an 18 × 14 pt target, hard to grab. It is now at least 28 × 28 pt
    /// (the size of every control on a Home tile), with the small capsule in its top-right corner.
    @Test @MainActor func theSwitchesRowHandleIsBigEnoughToGrab() {
        let host = NSHostingView(rootView: HomeBuilderRowHandle())
        let size = host.fittingSize
        #expect(size.width >= HomeGrid.controlHeight && size.height >= HomeGrid.controlHeight, "the handle is \(size)")
        #expect(HomeBuilderRowHandle.hitSize.width >= 28 && HomeBuilderRowHandle.hitSize.height >= 28)
        #expect(HomeBuilderRowHandle.iconSize.width <= HomeBuilderRowHandle.hitSize.width
                && HomeBuilderRowHandle.iconSize.height <= HomeBuilderRowHandle.hitSize.height)
        // It never reaches over the tile above or beside the row (tiles drawn earlier sit under it, so a click or a drag
        // there would move the switches row): it sticks out at most half the gap between tiles.
        #expect(HomeBuilderRowHandle.reach <= HomeGrid.rowSpacing / 2 && HomeBuilderRowHandle.reach <= HomeGrid.columnSpacing / 2)
        // The capsule stays on the corner, where it was drawn (its top-right 4 pt out, it was 4 right and 6 up).
        #expect(HomeBuilderRowHandle.reach >= 2)
    }
}
