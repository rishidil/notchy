import AppKit

/// The demo's apps (`--demo`): fixed names and icons, the same on every Mac. Their IDs aren't real bundle IDs, and
/// nothing here looks an app up on this Mac. The demo once showed whichever apps the Mac that rendered it had installed
/// (the website's clips showed one Mac's own apps).
enum SampleApps {
    struct App {
        let name: String
        let symbol: String
        let color: NSColor
    }

    static let all: [String: App] = [
        "sample.notchy.files": App(name: "Files", symbol: "folder.fill", color: .systemBlue),
        "sample.notchy.browser": App(name: "Browser", symbol: "globe", color: .systemTeal),
        "sample.notchy.mail": App(name: "Mail", symbol: "envelope.fill", color: .systemIndigo),
        "sample.notchy.messages": App(name: "Messages", symbol: "message.fill", color: .systemGreen),
        "sample.notchy.chat": App(name: "Team Chat", symbol: "bubble.left.and.bubble.right.fill", color: .systemPurple),
        "sample.notchy.music": App(name: "Music", symbol: "music.note", color: .systemPink),
        "sample.notchy.notes": App(name: "Notes", symbol: "note.text", color: .systemYellow),
        "sample.notchy.calendar": App(name: "Calendar", symbol: "calendar", color: .systemRed),
        "sample.notchy.reminders": App(name: "Reminders", symbol: "checklist", color: .systemOrange),
        "sample.notchy.editor": App(name: "Code Editor", symbol: "chevron.left.forwardslash.chevron.right", color: .systemGray),
    ]

    /// The demo's app shelf, in order.
    static let shelf = ["sample.notchy.files", "sample.notchy.browser", "sample.notchy.mail", "sample.notchy.messages",
                        "sample.notchy.chat", "sample.notchy.music", "sample.notchy.notes", "sample.notchy.calendar"]
    /// The shelf's apps shown as open (the dot under the icon).
    static let running: Set<String> = ["sample.notchy.files", "sample.notchy.browser", "sample.notchy.music"]

    static func app(_ id: String) -> App? { all[id] }

    private static var icons: [String: NSImage] = [:]

    /// A sample app's icon: its symbol in white on a rounded square of its color. Drawn once, then reused.
    static func icon(_ id: String) -> NSImage? {
        guard let app = all[id] else { return nil }
        if let cached = icons[id] { return cached }
        let size = NSSize(width: 64, height: 64)
        let image = NSImage(size: size, flipped: false) { rect in
            let tile = rect.insetBy(dx: 4, dy: 4)
            let path = NSBezierPath(roundedRect: tile, xRadius: 13, yRadius: 13)
            NSGradient(starting: app.color.blended(withFraction: 0.25, of: .white) ?? app.color,
                       ending: app.color.blended(withFraction: 0.2, of: .black) ?? app.color)?.draw(in: path, angle: -90)
            let config = NSImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            if let symbol = NSImage(systemSymbolName: app.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                let s = symbol.size
                symbol.draw(in: NSRect(x: tile.midX - s.width / 2, y: tile.midY - s.height / 2, width: s.width, height: s.height))
            }
            return true
        }
        icons[id] = image
        return image
    }

    /// The demo's file icon for a kind of file (by extension): a page with the kind's symbol, the same on every Mac.
    static func fileIcon(_ ext: String) -> NSImage {
        let key = "file." + ext.lowercased()
        if let cached = icons[key] { return cached }
        let (symbol, color): (String, NSColor) = switch ext.lowercased() {
        case "pdf": ("doc.richtext.fill", .systemRed)
        case "mov", "mp4": ("film.fill", .systemPurple)
        case "png", "jpg", "jpeg", "heic": ("photo.fill", .systemBlue)
        case "zip": ("doc.zipper", .systemGray)
        default: ("doc.text.fill", .systemGray)
        }
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let page = NSRect(x: rect.midX - 22, y: rect.minY + 4, width: 44, height: 56)
            NSColor(white: 0.96, alpha: 1).setFill()
            NSBezierPath(roundedRect: page, xRadius: 5, yRadius: 5).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .semibold).applying(.init(paletteColors: [color]))
            if let s = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                s.draw(in: NSRect(x: page.midX - s.size.width / 2, y: page.midY - s.size.height / 2, width: s.size.width, height: s.size.height))
            }
            return true
        }
        icons[key] = image
        return image
    }
}
