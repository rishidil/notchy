import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

@Suite("Agents tab: a question's answers are never cut off")
@MainActor
struct AgentQuestionPillsTests {
    /// Proposes exactly `width` × `height` to its child and records the size the child takes.
    private struct Probe: Layout {
        let width: CGFloat, height: CGFloat
        let took: (CGSize) -> Void
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: height)) ?? .zero
            took(size)
            return CGSize(width: width, height: height)
        }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: width, height: height))
        }
    }

    private static let labels = AgentsService.demoLongOptions.map(\.label) + ["free", "pro", "Done"]

    private func pills(_ labels: [String]) -> some View {
        ForEach(labels, id: \.self) { PillButton(title: $0) {} }
    }

    private func taken(_ labels: [String], width: CGFloat, height: CGFloat) -> CGSize {
        var size = CGSize.zero
        let host = NSHostingView(rootView: Probe(width: width, height: height, took: { size = $0 }) {
            QuestionAnswers { pills(labels) }
        })
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        _ = host.fittingSize
        return size
    }

    /// A question with several long answers showed half a pill, or only a sliver, in a box that cut the answers off
    /// (a 52 pt scroll box squeezed shorter still when the pane was short, at every notch size). In every pane, the
    /// answers now take either all their wrapped lines or exactly one whole row that scrolls sideways: never part of a
    /// row, so every pill is whole and can be clicked.
    @Test func everyAnswerPillIsWholeInAnyPane() {
        let row = NSHostingView(rootView: PillButton(title: "Free plan for everyone") {}).fittingSize.height
        for count in [1, 3, 5, Self.labels.count] {
            let labels = Array(Self.labels.prefix(count))
            for width in stride(from: CGFloat(180), through: 640, by: 46) {
                let wrapped = NSHostingView(rootView: WrapStack(spacing: 5, lineSpacing: 5) { pills(labels) }.frame(width: width))
                    .fittingSize.height
                for height in stride(from: row, through: 160, by: 7) {
                    let got = taken(labels, width: width, height: height).height
                    let whole = abs(got - row) < 1 || abs(got - wrapped) < 1
                    #expect(whole, "\(count) answers, \(width) × \(height) pt: took \(got) pt; a row is \(row), all lines \(wrapped)")
                    #expect(got <= max(height, row) + 1, "\(count) answers, \(width) × \(height) pt: \(got) pt overflows")
                    if wrapped <= height { #expect(abs(got - wrapped) < 1, "they fit wrapped but didn't wrap (\(width) × \(height))") }
                }
            }
        }
    }
}
