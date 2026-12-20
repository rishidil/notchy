import CoreBluetooth
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

/// What a 14" MacBook Pro with M5 Pro (Mac17,13, macOS 27) reports, and the fixes made while testing on one.
@Suite("New Macs")
struct NewMacTests {
    private func defaults() -> UserDefaults {
        let name = "NotchyTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    private func source(_ name: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent("Sources/NotchIsland/\(name)"), encoding: .utf8)
    }

    /// Measured on the machine at its default "looks like" size: the screen is 1512×993 pt, the camera band 40 pt with
    /// a 59 pt cutout (the closed pill), and macOS 27's menu bar 45 pt. The band follows the taller menu bar, so the
    /// title, battery and gear sit in it rather than straddling its bottom edge.
    @Test func the14InchM5ProIsADynamicIslandMacWithA45PointBand() throws {
        let display = DynamicIsland.Display(builtIn: true, multiTouch: false, safeTop: 40, cameraWidth: 59, menuBar: 45)
        let p = try #require(DynamicIsland.placement(displays: [display], mainIndex: 0, model: "Mac17,13", defaults: defaults()))
        #expect(p.detection == .model && p.hasDynamicIsland && p.hasNotch)
        #expect(p.size == CGSize(width: 59, height: 45))
        // "More Space" keeps the same band in points; a reading under the pill's size falls back to the estimate.
        let lens = DynamicIsland.Display(builtIn: true, safeTop: 40, cameraWidth: 24, menuBar: 45)
        let q = try #require(DynamicIsland.placement(displays: [lens], mainIndex: 0, model: "Mac17,13", defaults: defaults()))
        #expect(q.size == CGSize(width: DynamicIsland.closedWidth, height: 45))
    }

    /// The tab buttons and their row never go under Apple's island: the open island reserves at least the estimate
    /// of the closed pill, and the battery and gear always fit beside it.
    @Test func theOpenIslandLeavesRoomForThePillOnThisMac() {
        let gap = DynamicIsland.reservedWidth(cutout: 59, measured: nil, musicPlaying: false)
        #expect(gap >= DynamicIsland.closedWidth + 2 * DynamicIsland.margin)
        let tabs: [NotchTab] = [.home, .claude, .calendar, .timer, .weather, .todo, .agents, .bluetooth, .system]
        for size in [NotchSize.large, .medium, .small] {
            let width = IslandLayout.panelWidth(tabs: tabs, gap: gap, floating: false, dropActions: false, size: size)
            #expect(width <= NotchViewModel.maxExpandedWidth)
            #expect(width >= gap + 2 * IslandLayout.controlsWidth)
        }
    }

    /// IOBluetooth waits on the main thread for an unanswered permission prompt: launching with Bluetooth on but not
    /// yet allowed froze the whole notch (forever on a locked screen). It only starts once the question is decided.
    @Test func bluetoothNeverStartsWhileItsPermissionIsUndecided() throws {
        #expect(!BluetoothService.startsWithoutPrompt(.notDetermined))
        #expect(BluetoothService.startsWithoutPrompt(.allowedAlways))
        #expect(BluetoothService.startsWithoutPrompt(.denied))
        #expect(BluetoothService.startsWithoutPrompt(.restricted))
        // Asking is always something the user did, and goes through the non-blocking request.
        #expect(try source("SettingsView.swift").contains("vm.bluetooth.requestAccess()"))
        #expect(try source("Permissions.swift").contains("vm.bluetooth.requestAccess()"))
        #expect(try source("FeatureTabs.swift").contains("bluetooth.requestAccess()"))
    }

    /// CLAUDE.md: text is never smaller than 9.5 pt. Symbols may be smaller; text views may not.
    @Test func noTextIsSmallerThanNineAndAHalfPoints() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.root.appendingPathComponent("Sources/NotchIsland").path)
        let pattern = try NSRegularExpression(pattern: #"Text\([^\n]*?\.font\(\.system\(size: *([0-9.]+)"#)
        var small: [String] = []
        for file in files where file.hasSuffix(".swift") {
            let text = try source(file)
            for line in text.split(separator: "\n") {
                let s = String(line)
                for m in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                    if let r = Range(m.range(at: 1), in: s), let size = Double(s[r]), size < 9.5 { small.append("\(file): \(s)") }
                }
            }
        }
        #expect(small.isEmpty, "\(small)")
    }
}
