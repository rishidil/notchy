import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

@Suite("Agents tab: buttons keep their whole label")
@MainActor
struct AgentButtonsFitTests {
    private let options = AgentsService.PendingRequest.defaultApprovalOptions

    private func height(_ width: CGFloat) -> CGFloat {
        NSHostingView(rootView: ApprovalButtons(options: options, pick: { _ in }).frame(width: width)).fittingSize.height
    }

    /// "Approve for this session" showed as "Approve fo…" (and "Review in T3 Code" as "Review in T3 Co…") when the
    /// pane was narrow: the row squeezed its labels to stay on one line. At every pane width the row is now exactly as
    /// tall as the whole pills, packed into lines, need: no label is cut short or broken inside its pill.
    @Test func approvalAnswersWrapInsteadOfCuttingTheirLabels() {
        let pills = options.map { o in NSHostingView(rootView: PillButton(title: o.label) {}).fittingSize }
        let line = pills.map(\.height).max() ?? 0
        #expect(abs(height(2000) - line) < 1, "one line at full width")
        for width in stride(from: CGFloat(200), through: 640, by: 10) {
            var lines = 1, x: CGFloat = 0
            for pill in pills {
                if x > 0 && x + 6 + pill.width > width { lines += 1; x = pill.width } else { x += (x > 0 ? 6 : 0) + pill.width }
            }
            let expected = CGFloat(lines) * line + CGFloat(lines - 1) * 6
            #expect(abs(height(width) - expected) < 1, "at \(width) pt: \(height(width)) tall, whole labels need \(expected)")
        }
    }
}
