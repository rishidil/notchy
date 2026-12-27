import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

private final class SizeBox { var size = CGSize.zero }

/// Offers its one view `width` and any height, and notes the size the view asks for.
private struct Measure: Layout {
    let box: SizeBox
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
        box.size = size
        return CGSize(width: width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: width, height: nil))
    }
}

/// Every Home tile face at every size, with empty, huge, long, right-to-left and emoji data, fits its cell.
@Suite("Home faces with odd data", .serialized)
@MainActor
struct HomeFaceStressTests {
    static let texts: [(String, String)] = [
        ("empty", ""),
        ("long", String(repeating: "Quarterly planning offsite with the whole team ", count: 6)),
        ("rtl", String(repeating: "اجتماع مراجعة التصميم مع الفريق ", count: 6)),
        ("emoji", String(repeating: "🎉👨‍👩‍👧‍👦🔥🇯🇵 ", count: 20)),
        ("unbroken", String(repeating: "W", count: 300)),
    ]

    // Split out of `faces` so the compiler type-checks each in reasonable time (CI runners are slower).
    static func event(_ i: Int, title t: String, now: Date) -> CalendarService.EventInfo {
        let start: Date = now.addingTimeInterval(Double(i + 1) * 120)
        let end: Date = start.addingTimeInterval(600)
        return CalendarService.EventInfo(id: "e\(i)", title: t, start: start, end: end, isAllDay: i % 2 == 1,
                                         color: .systemBlue, location: t, meetingURL: URL(string: "https://zoom.us/j/1"))
    }

    static func hour(_ i: Int, huge: Bool, now: Date) -> WeatherGlance.Hour {
        let time: Date = now.addingTimeInterval(Double(i) * 3600)
        let rain: Int? = huge ? 100 : nil
        return WeatherGlance.Hour(time: time, label: huge ? "12 PM" : "3 PM", symbol: "cloud.fill",
                                  temperature: huge ? "-12°" : "8°", rain: rain)
    }

    /// Outside text (titles, names, places, conditions) gets `t`; Notchy's own short words (hour labels, temperatures,
    /// Pomodoro phases) get their longest real values when `huge`.
    static func faces(_ kind: HomeTileKind, _ size: HomeTileSize, text t: String, huge: Bool) -> AnyView? {
        let now = Date()
        let n = huge ? 400 : 0
        switch kind {
        case .nowPlaying:
            return AnyView(NowPlayingFace(model: NowPlayingModel(hasTrack: !t.isEmpty || huge, title: t, artist: t, artwork: nil, isPlaying: false,
                                                                 duration: huge ? 360_000 : 0, position: { _ in huge ? 359_000 : 0 },
                                                                 playerName: t), size: size))
        case .nextEvent:
            let events: [CalendarService.EventInfo] = (0..<max(n, t.isEmpty ? 0 : 3)).map { (i: Int) in event(i, title: t, now: now) }
            return AnyView(CalendarFace(model: CalendarModel(authorized: true, denied: false, today: events,
                                                             tomorrowFirst: events.first, now: now), size: size))
        case .weather:
            let hours: [WeatherGlance.Hour] = (0..<8).map { (i: Int) in hour(i, huge: huge, now: now) }
            return AnyView(WeatherFace(model: WeatherModel(
                now: .init(symbol: "cloud.fill", temperature: huge ? "-100°" : "8°", condition: t, highLow: huge ? "H 130° L -100°" : t,
                           place: t, rainSoon: huge ? "Rain at 12 PM" : nil),
                hours: hours, days: (0..<3).map { (label: "Wed\($0)", highLow: huge ? "130° / -100°" : "9° / 2°") }), size: size))
        case .timer:
            return AnyView(TimerFace(model: TimerModel(isActive: true, isRunning: false, phase: huge ? "Short Break" : "Timer", round: huge ? "Round 8 of 8" : nil,
                                                       remaining: { _ in huge ? 99 * 3600 + 3599 : 0 }, progress: { _ in 1 },
                                                       lastDuration: huge ? 600 * 60 : 60), size: size))
        case .todos:
            return AnyView(TodosFace(model: TodosModel(open: (0..<max(n, t.isEmpty ? 0 : 3)).map { _ in TodoStore.Item(title: t) }), size: size))
        case .agents:
            return AnyView(AgentsFace(model: AgentsModel(threads: (0..<max(n, t.isEmpty ? 0 : 3)).map { i in
                .init(id: "a\(i)", title: t, project: t, needsYou: i % 2 == 0, updated: now.addingTimeInterval(-86400 * 400))
            }), size: size))
        case .battery:
            return AnyView(BatteryFace(model: BatteryModel(devices: (0..<(huge ? 8 : 2)).map { i in
                .init(name: "\(t)\(i)", symbol: "headphones", level: huge ? 100 : 0, charging: i == 0, address: "a\(i)")
            }), size: size))
        case .sports:
            let side = { (s: String) in SportsGame.Side(teamID: "x", abbreviation: t, name: t, score: huge ? "999 (49.6/50 ov)" : s) }
            let games = (0..<(huge ? 6 : 2)).map { i in
                SportsGame(id: "g\(i)", leagueID: "hockey/nhl", state: i == 0 ? .live : .upcoming, start: now,
                           away: side("3"), home: side("2"), detail: t)
            }
            return AnyView(SportsFace(games: games, size: size))
        default:
            return nil // switches, sliders, apps and Ask AI show no outside text
        }
    }

    /// The size the face asks for when offered `width` (and any height): wider than `width` when something can't shrink.
    static func measure(_ face: AnyView, width: CGFloat) -> CGSize {
        let box = SizeBox()
        let layout = Measure(box: box, width: width)
        let host = NSHostingView(rootView: layout { face.environment(\.homeTileAction) { _ in } })
        host.frame = CGRect(x: 0, y: 0, width: width, height: 400)
        host.layoutSubtreeIfNeeded()
        _ = host.fittingSize
        return box.size
    }

    @Test func everyFaceFitsItsCellWithOddData() {
        var problems: [String] = []
        for width in [432.0, 592.0, 692.0] as [CGFloat] {
            for kind in HomeTileKind.allCases {
                for size in kind.sizes {
                    guard Self.faces(kind, size, text: "", huge: false) != nil else { continue }
                    let tile = HomeTile(kind, size, hidesWhenEmpty: false)
                    guard let cell = HomeGrid.arrange([tile], width: width).items.first?.frame.size else {
                        Issue.record("\(kind) \(size) has no cell"); continue
                    }
                    for (name, text) in Self.texts {
                        for huge in [false, true] {
                            guard let face = Self.faces(kind, size, text: text, huge: huge) else { continue }
                            let fit = Self.measure(face, width: cell.width)
                            if fit.width > cell.width + 0.5 || fit.height > cell.height + 0.5 {
                                problems.append("\(kind) \(size) at \(Int(width)) [\(name)\(huge ? ", huge" : "")]: needs \(Int(fit.width))×\(Int(fit.height)), has \(Int(cell.width))×\(Int(cell.height))")
                            }
                        }
                    }
                }
            }
        }
        #expect(problems.isEmpty, Comment(rawValue: "\(problems.count) faces overflow:\n" + problems.joined(separator: "\n")))
    }
}

