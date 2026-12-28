import AppKit
import Testing
@testable import NotchIsland

@Suite("File approach to the camera")
struct FileApproachTests {
    let screen = CGRect(x: 0, y: 0, width: 1736, height: 1133)

    @Test func aFinderDragOpensBeforeTheCameraAndAtTheExactTopCenter() {
        for frame in [screen, screen.offsetBy(dx: -1736, dy: 240)] {
            for y in [0, 3, 20, 44, 82, 96, 139, 140] {
                for x in [-120, 0, 120] {
                    let p = CGPoint(x: frame.midX + CGFloat(x), y: frame.maxY - CGFloat(y))
                    #expect(DragClassifier.shouldArm(at: p, screen: frame))
                    #expect(DragClassifier.approachesIsland(p, screen: frame, fileDrag: true))
                    #expect(!DragClassifier.approachesIsland(p, screen: frame, fileDrag: false))
                }
            }
        }
    }

    @Test @MainActor func receiverRequestsFinderFilesOnly() {
        let view = FileApproachView(frame: DragClassifier.approachFrame(screen: screen))
        #expect(view.registeredDraggedTypes == [.fileURL])
        #expect(DragClassifier.shouldArm(at: CGPoint(x: screen.midX, y: screen.maxY - 230), screen: screen))
        #expect(!DragClassifier.shouldArm(at: CGPoint(x: screen.midX, y: screen.maxY + 1), screen: screen))
        #expect(!DragClassifier.shouldArm(at: CGPoint(x: 0, y: screen.maxY - 50), screen: screen))
    }

    /// The receiver catches clicks while it's up. A click held still near the camera, or a drag that hasn't moved
    /// past the slop, must never arm it, or the second click of a double-click could land on it.
    @Test func aClickHeldInPlaceNeverArmsTheDropReceiver() {
        for frame in [screen, screen.offsetBy(dx: -1736, dy: 240)] {
            for y in stride(from: 0, through: 360, by: 20) {
                for x in stride(from: -400, through: 400, by: 50) {
                    let p = CGPoint(x: frame.midX + CGFloat(x), y: frame.maxY - CGFloat(y))
                    #expect(!DragClassifier.shouldArm(at: p, screen: frame, pressedAt: p))
                    #expect(!DragClassifier.shouldArm(at: p, screen: frame, pressedAt: nil))
                    let jitter = CGPoint(x: p.x + 2, y: p.y - 2)
                    #expect(!DragClassifier.shouldArm(at: jitter, screen: frame, pressedAt: p))
                    let dragged = CGPoint(x: p.x, y: p.y - DragClassifier.dragSlop)
                    #expect(DragClassifier.shouldArm(at: dragged, screen: frame, pressedAt: p) ==
                            DragClassifier.shouldArm(at: dragged, screen: frame))
                    // Text, a link or another app's drag changes the drag pasteboard: the receiver stays down, so it
                    // can't take a drop meant for the window below (a browser's address bar, a Finder toolbar).
                    #expect(!DragClassifier.shouldArm(at: dragged, screen: frame, pressedAt: p, pasteboardChanged: true))
                }
            }
        }
    }

    @Test func anotherDisplayAndOrdinaryFinderDragsStayOutside() {
        for point in [CGPoint(x: 868, y: 1134), CGPoint(x: 868, y: 900),
                      CGPoint(x: 600, y: 1120), CGPoint(x: 1190, y: 1133)] {
            #expect(!DragClassifier.approachesIsland(point, screen: screen, fileDrag: true))
        }
    }

    @Test @MainActor func approachingShowsBothDestinationsWithoutDroppingAnything() {
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.setDemoTabs([.home, .shelf, .timer])
        let items = vm.files.items
        vm.fileDragMoved(to: nil)
        #expect(vm.isExpanded && vm.showsDropActions)
        #expect(vm.availableDropActions.contains(.shelf))
        #expect(vm.availableDropActions.contains(.airDrop))
        #expect(vm.dropHover == nil)
        vm.dropTileFrames = [.shelf: CGRect(x: 10, y: 100, width: 90, height: 90),
                             .airDrop: CGRect(x: 110, y: 100, width: 90, height: 90)]
        vm.fileDragMoved(to: CGPoint(x: 40, y: 140))
        #expect(vm.dropHover == .shelf)
        vm.fileDragMoved(to: CGPoint(x: 140, y: 140))
        #expect(vm.dropHover == .airDrop)
        vm.fileDragMoved(to: nil)
        #expect(vm.dropHover == nil && vm.showsDropActions)
        vm.fileDragLeft()
        #expect(!vm.fileDragActive && !vm.showsDropActions && vm.files.items == items)
        vm.collapse()
    }

    @Test @MainActor func releasingOnShelfKeepsEveryFile() async throws {
        for finder in [true, false] { try await checkShelfDrop(finder: finder) }
    }

    @MainActor private func checkShelfDrop(finder: Bool) async throws {
        // The test model's shelf is its own: it starts empty and saves nothing, so no settings need saving here.
        let saved = AppDefaults.store.stringArray(forKey: "fileShelfPaths")
        defer { #expect(AppDefaults.store.stringArray(forKey: "fileShelfPaths") == saved, "the drop reached the saved shelf") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = ["First file.txt", "Second file.txt"].map { folder.appendingPathComponent($0) }
        for url in urls { try Data("Test file".utf8).write(to: url) }
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        vm.setDemoTabs([.home, .shelf])
        let initial = Set(vm.files.items.map(\.url))
        #expect(initial.isEmpty, "a test model read the saved shelf: \(initial)")
        vm.fileDragMoved(to: nil)
        defer { vm.collapse() }
        vm.dropTileFrames = [.shelf: CGRect(x: 10, y: 100, width: 90, height: 90)]
        let point = CGPoint(x: 40, y: 140)
        vm.fileDragMoved(to: point)
        #expect(vm.dropHover == .shelf)
        if finder {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.setString("text only", forType: .string)
            #expect(!vm.performFinderDrop(board, at: point))
            // A web link dragged in is not a file: nothing is kept, shared or sent.
            board.clearContents()
            try #require(board.writeObjects([URL(string: "https://example.com/file.txt")! as NSURL]))
            #expect(!vm.performFinderDrop(board, at: point))
            board.clearContents()
            try #require(board.writeObjects(urls.map { $0 as NSURL }))
            try #require(vm.performFinderDrop(board, at: point))
        } else {
            let providers = urls.map { NSItemProvider(object: $0 as NSURL) }
            try #require(vm.performDrop(providers, at: point))
        }
        #expect(await waitUntil { vm.files.items.count >= initial.count + urls.count })
        #expect(Set(vm.files.items.map(\.url)) == initial.union(urls))
        #expect(vm.tab == .shelf && !vm.showsDropActions)
        #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    /// The shelf tests saved and restored the shelf in the test runner's own settings, which every test model shared:
    /// two running at once could see each other's files, and a crash mid-test left files behind for the next run. A
    /// test model's shelf now starts empty and never writes, whatever is added, removed or cleared.
    @Test @MainActor func aTestModelNeverReadsOrWritesTheSavedShelf() throws {
        let saved = AppDefaults.store.stringArray(forKey: "fileShelfPaths")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = ["One.txt", "Two.txt"].map { folder.appendingPathComponent($0) }
        for url in urls { try Data("Test file".utf8).write(to: url) }
        let shelf = FileShelf(persists: false)
        #expect(shelf.items.isEmpty)
        shelf.add(urls)
        #expect(shelf.items.map(\.url) == urls)
        shelf.remove(shelf.items[0])
        shelf.clear()
        #expect(AppDefaults.store.stringArray(forKey: "fileShelfPaths") == saved, "the test shelf wrote to the saved one")
        let vm = NotchViewModel(hasDynamicIsland: true, isolatedForTests: true)
        defer { vm.collapse() }
        vm.files.add(urls)
        #expect(AppDefaults.store.stringArray(forKey: "fileShelfPaths") == saved, "a test model wrote to the saved shelf")
    }
}
