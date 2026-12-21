import AppKit
import SwiftUI

// MARK: - Home's controls: labelled switches and fill sliders
//
// One set of controls for every Home tile, on the island and in Settings → Home's preview, so both look the same.
// Every control is at least 28 × 28 pt to click (`HomeGrid.controlHeight`). Nothing here animates on its own.

/// How a switch is laid out: its disc beside the label and state line, or (when that doesn't fit the width it has) the
/// disc above the label alone. A tile decides once for all its switches, so a row never mixes the two.
enum HomeSwitchStyle: Equatable {
    case beside
    case above
}

/// The sizes a switch is drawn at, and the widths they need (measured with the system font, so a label is never cut
/// off: when it doesn't fit beside its disc, the switch is drawn the other way).
enum HomeSwitchMetrics {
    static let disc: CGFloat = HomeGrid.controlHeight
    static let smallDisc: CGFloat = 24
    static let labelSize: CGFloat = 11
    static let stateSize: CGFloat = 10
    /// The label under a disc (Medium's segments, and anywhere the label doesn't fit beside its disc).
    static let aboveLabelSize: CGFloat = 10
    static let gap: CGFloat = 6
    static let inset: CGFloat = 6
    /// Between the segments of a Medium or Wide tile.
    static let segmentSpacing: CGFloat = 6

    static func textWidth(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    /// The width a switch needs with its disc beside the label and state.
    static func besideWidth(_ face: HomeSwitchFace) -> CGFloat {
        let text = max(textWidth(face.label, size: labelSize, weight: .medium), textWidth(face.state, size: stateSize))
        return inset + disc + gap + text + inset
    }

    /// The width a switch needs with its disc above the label.
    static func aboveWidth(_ face: HomeSwitchFace) -> CGFloat {
        max(smallDisc, textWidth(face.label, size: aboveLabelSize)) + 2 * 4
    }

    /// The width each switch gets on a switches tile `width` wide.
    static func itemWidth(size: HomeTileSize, count: Int, width: CGFloat) -> CGFloat {
        switch size {
        case .small: return width
        case .large: return (width - HomeGrid.columnSpacing) / 2
        case .medium, .wide, .tallWide:
            let n = CGFloat(max(1, count))
            return (width - segmentSpacing * (n - 1)) / n
        }
    }

    /// How a tile of `size`, `width` wide, draws `faces`: beside when every one of them fits that way (Medium's three
    /// segments are always drawn above: a disc above a short label is what fits three to a Medium).
    static func style(size: HomeTileSize, faces: [HomeSwitchFace], width: CGFloat) -> HomeSwitchStyle {
        if size == .medium { return .above }
        let item = itemWidth(size: size, count: faces.count, width: width)
        return faces.allSatisfy { besideWidth($0) <= item } ? .beside : .above
    }
}

/// The disc a switch's symbol sits in: white at 12% while off, white at 0.9 with a black symbol while on.
struct HomeSwitchDisc: View {
    let face: HomeSwitchFace
    var size: CGFloat = HomeSwitchMetrics.disc

    var body: some View {
        Image(systemName: face.symbol)
            .font(.system(size: size >= 28 ? 12 : 11, weight: .semibold))
            .foregroundStyle(face.isOn ? Color.black : Color.white.opacity(0.9))
            .frame(width: size, height: size)
            .background(Circle().fill(face.isOn ? Color.white.opacity(0.9) : Color.white.opacity(0.12)))
    }
}

/// One labelled switch on its own card. The whole card is the button, so it's easy to hit.
struct HomeSwitchButton: View {
    let face: HomeSwitchFace
    let style: HomeSwitchStyle
    let action: () -> Void

    /// The card: white at 6%, continuous 12 pt corners.
    private static let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: style == .beside ? .leading : .center)
                .background(Self.shape.fill(.white.opacity(0.06)))
                .contentShape(Self.shape)
        }
        .buttonStyle(PressableStyle())
        .help(help)
        .accessibilityLabel(face.label)
        .accessibilityValue(face.toggle.isAction ? "" : (face.isOn ? "On" : "Off"))
    }

    @ViewBuilder private var content: some View {
        switch style {
        case .beside:
            HStack(spacing: HomeSwitchMetrics.gap) {
                HomeSwitchDisc(face: face)
                VStack(alignment: .leading, spacing: 1) {
                    Text(face.label).font(.system(size: HomeSwitchMetrics.labelSize, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                    Text(face.state).font(.system(size: HomeSwitchMetrics.stateSize)).foregroundStyle(.white.opacity(0.5))
                }
                .lineLimit(1)
            }
            .padding(.horizontal, HomeSwitchMetrics.inset)
        case .above:
            VStack(spacing: 3) {
                HomeSwitchDisc(face: face, size: HomeSwitchMetrics.smallDisc)
                Text(face.label).font(.system(size: HomeSwitchMetrics.aboveLabelSize)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            }
            .padding(.horizontal, 4)
        }
    }

    private var help: String {
        switch face.toggle {
        case .darkMode: face.isOn ? "Turn Dark Mode off" : "Turn Dark Mode on"
        case .keepAwake: face.isOn ? "Stop keeping your Mac awake. Right-click for durations." : "Keep your Mac awake. Right-click for durations."
        case .mute: face.isOn ? "Turn the sound back on" : "Mute the sound"
        case .screenshot: "Take a screenshot"
        case .sleepDisplay: "Turn the screen off"
        }
    }
}

/// A switches tile's switches, laid out for its size: Small is one switch card, Medium three segments, Large a 2 × 2
/// of switch cards, Wide five segments in a row. `item` draws each switch (the island adds its actions and menus).
struct HomeSwitchGrid<Item: View>: View {
    let faces: [HomeSwitchFace]
    let size: HomeTileSize
    @ViewBuilder let item: (HomeSwitchFace, HomeSwitchStyle) -> Item

    var body: some View {
        GeometryReader { geo in
            let style = HomeSwitchMetrics.style(size: size, faces: faces, width: geo.size.width)
            Group {
                switch size {
                case .small:
                    if let face = faces.first { item(face, style) }
                case .large:
                    VStack(spacing: HomeGrid.rowSpacing) {
                        ForEach(Array(stride(from: 0, to: faces.count, by: 2)), id: \.self) { start in
                            HStack(spacing: HomeGrid.columnSpacing) {
                                ForEach(faces[start..<min(start + 2, faces.count)]) { item($0, style) }
                            }
                        }
                    }
                case .medium, .wide, .tallWide:
                    HStack(spacing: HomeSwitchMetrics.segmentSpacing) { ForEach(faces) { item($0, style) } }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// A 28 pt fill slider (volume, brightness): the track fills from the left, the symbol sits inside it, and an optional
/// percentage on the right. Drag anywhere, or click to jump there.
struct FillSlider: View {
    let symbol: String
    let value: Double
    var showsPercent = false
    /// For VoiceOver ("Volume").
    let label: String
    let onChange: (Double) -> Void

    private static let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    /// The symbol's left edge, and how wide it draws.
    static let inset: CGFloat = 9
    static let glyphWidth: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fill = Self.fillWidth(value: value, width: width)
            ZStack(alignment: .leading) {
                Self.shape.fill(.white.opacity(0.08))
                Rectangle().fill(.white.opacity(0.85)).frame(width: fill)
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Self.covers(fill: fill, upTo: Self.inset + Self.glyphWidth) ? Color.black.opacity(0.7) : Color.white.opacity(0.7))
                    .frame(width: Self.glyphWidth)
                    .padding(.leading, Self.inset)
                if showsPercent {
                    Text("\(Self.percent(value))%")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(Self.covers(fill: fill, upTo: width - Self.inset) ? Color.black.opacity(0.6) : Color.white.opacity(0.6))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, Self.inset)
                }
            }
            .clipShape(Self.shape)
            .contentShape(Self.shape)
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in onChange(Self.level(atX: g.location.x, width: width)) })
        }
        .frame(height: HomeGrid.controlHeight)
        .animation(.easeOut(duration: 0.12), value: value)
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Self.percent(value)) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(1, value + 0.0625))
            case .decrement: onChange(max(0, value - 0.0625))
            @unknown default: break
            }
        }
    }

    /// The level for a pointer at `x` in a slider `width` wide: 0 at the left edge, 1 at the right, clamped.
    static func level(atX x: CGFloat, width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        return Double(min(max(x / width, 0), 1))
    }

    static func fillWidth(value: Double, width: CGFloat) -> CGFloat { CGFloat(min(max(value, 0), 1)) * max(0, width) }

    /// Whether the fill reaches past `x`, so text there is drawn dark on the white fill instead of light on the track.
    static func covers(fill: CGFloat, upTo x: CGFloat) -> Bool { fill >= x }

    static func percent(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 100).rounded()) }
}
