import Testing
@testable import NotchIsland

@Suite("Permissions page copy")
struct PermissionsCopyTests {
    /// The Allow All card said Full Disk Access was the only permission you turn on yourself, but Accessibility has to
    /// be switched on in System Settings too (Allow All only opens its pane). The note names both, and never "only".
    @Test func allowAllNamesEveryPermissionYouTurnOnYourself() {
        let note = Permissions.allowAllNote
        for name in ["Full Disk Access", "Accessibility"] { #expect(note.contains(name), "missing \(name)") }
        #expect(!note.contains("only one"))
    }
}
