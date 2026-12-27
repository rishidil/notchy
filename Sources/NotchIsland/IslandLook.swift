import AppKit
import SwiftUI

/// What the island is made of (Settings → Features → Notch → Look). Black is the default and matches the camera
/// notch. Liquid Glass uses Apple's glass (macOS 26 and later) for the open island, pop-ups and anything that reaches
/// past the menu bar, while the strip around the camera stays black so the notch still looks like one piece.
enum IslandLook: String, CaseIterable, Identifiable {
    case black, glass

    static let defaultsKey = "islandLook"
    static let fallback: IslandLook = .black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .black: "Black"
        case .glass: "Liquid Glass"
        }
    }

    /// The saved choice; unknown or missing values mean Black. `--demo` saves nothing and uses `--glass` instead.
    static func load(_ defaults: UserDefaults = AppDefaults.store, arguments: [String] = CommandLine.arguments) -> IslandLook {
        if arguments.contains("--demo") { return arguments.contains("--glass") ? .glass : .black }
        return defaults.string(forKey: defaultsKey).flatMap(IslandLook.init(rawValue:)) ?? fallback
    }

    /// Whether this Mac can draw Liquid Glass (macOS 26 Tahoe or later).
    static var glassAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    /// The look actually drawn: glass only when it's chosen, the Mac supports it and Reduce transparency is off.
    func effective(glassAvailable: Bool, reduceTransparency: Bool) -> IslandLook {
        self == .glass && glassAvailable && !reduceTransparency ? .glass : .black
    }

    /// Why the setting can't take effect right now, in plain words (nil when it can).
    static func unavailableNote(glassAvailable: Bool, reduceTransparency: Bool) -> String? {
        if !glassAvailable { return "Liquid Glass needs macOS 26 Tahoe or later. The notch stays black." }
        if reduceTransparency {
            return "Reduce transparency is on in System Settings → Accessibility → Display, so the notch stays black."
        }
        return nil
    }

    /// The glass tint: dark, clear glass whose white text stays readable over a white wallpaper. (Apple's `.clear`
    /// glass lets text behind the island show through sharply, so the island uses `.regular` glass, tinted.)
    static let glassTint = 0.5
    /// How far below the camera strip the black fades into glass, in points: long enough that the strip melts into the
    /// glass instead of ending in a hard line.
    static let bandFade: CGFloat = 22

    /// Where the black strip starts fading and where it is gone, as fractions of the black overlay's height
    /// (the camera strip plus the fade). With no camera strip there's no black at all.
    /// Whether the island draws glass right now. Only while it's open or shows something taller than the camera strip:
    /// a closed island (the notch, an idle logo, a Dynamic Island pill) stays plain black on every Mac, so idle costs
    /// exactly what the Black look costs.
    static func drawsGlass(look: IslandLook, raised: Bool) -> Bool { look == .glass && raised }

    /// Whether the island's panel should draw as an active window. The panel is usually not key (it takes the keyboard
    /// only for tabs with a text field), and AppKit draws glass in a window that isn't key subdued: flat gray frost with
    /// no rim or lensing. So while glass is actually drawn the panel keeps an active appearance. That's separate from
    /// keyboard focus, which it doesn't change. Black, and glass that falls back to black, keep AppKit's own answer.
    static func keepsWindowActive(look: IslandLook, glassAvailable: Bool, reduceTransparency: Bool) -> Bool {
        look.effective(glassAvailable: glassAvailable, reduceTransparency: reduceTransparency) == .glass
    }

    /// Height of the black strip Liquid Glass keeps at the top: the island's top band (with Apple's Dynamic Island,
    /// tall enough to cover Apple's pill and the header beside it). None on screens without a notch or Dynamic Island,
    /// or when the island floats below the top of the screen.
    static func cameraBand(hasNotch: Bool, hasDynamicIsland: Bool, floating: Bool, bandHeight: CGFloat) -> CGFloat {
        (hasNotch || hasDynamicIsland) && !floating ? bandHeight : 0
    }

    static func bandStops(band: CGFloat, fade: CGFloat = bandFade) -> (solid: CGFloat, clear: CGFloat)? {
        guard band > 0 else { return nil }
        let total = band + fade
        return (band / total, 1)
    }
}

/// The island's background: plain black, or Liquid Glass with the camera strip kept black. (The island clips it to its
/// shape.) Glass is drawn only while the island is raised (`drawsGlass`); otherwise it's the same black fill as the
/// Black look. Only the crossfade between the two is animated: the shape itself follows the island's own animation.
/// (The Black look doesn't use this view at all; `NotchRootView` fills the shape black directly, as before.)
struct IslandSurface<S: Shape>: View {
    let shape: S
    let look: IslandLook
    /// Height of the strip around the camera (0 on screens without a notch).
    let band: CGFloat
    /// The island is open or shows something taller than the camera strip.
    let raised: Bool

    var body: some View {
        ZStack(alignment: .top) {
            if IslandLook.drawsGlass(look: look, raised: raised), #available(macOS 26, *) {
                glass.transition(Self.crossfade)
            } else {
                shape.fill(Color.black).transition(Self.crossfade)
            }
        }
    }

    private static var crossfade: AnyTransition { .opacity.animation(.easeInOut(duration: 0.2)) }

    @available(macOS 26, *)
    private var glass: some View {
        ZStack(alignment: .top) {
            Color.clear.glassEffect(.regular.tint(Color.black.opacity(IslandLook.glassTint)), in: shape)
            if let stops = IslandLook.bandStops(band: band) {
                // The physical notch is black: the strip beside it stays black and fades into the glass below,
                // so the camera cutout never shows as a black hole in a glass bar.
                // Eased (a soft shoulder, then a long tail) so there's no visible line where the black ends.
                let fade = stops.clear - stops.solid
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: stops.solid),
                                       .init(color: .black.opacity(0.55), location: stops.solid + fade * 0.35),
                                       .init(color: .black.opacity(0), location: stops.clear)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: band + IslandLook.bandFade)
                    .allowsHitTesting(false)
            }
        }
    }
}
