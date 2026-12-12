import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NotchyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NotchyActivityAttributes.self) { context in
            StatusRow(status: context.state)
                .padding()
                .widgetURL(context.state.url)
        } dynamicIsland: { context in
            let status = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Notchy", systemImage: status.symbol)
                        .font(.headline)
                        .foregroundStyle(status.tint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StatusValue(status: status)
                        .font(.headline)
                        .foregroundStyle(status.tint)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(status.title)
                        Spacer()
                        if let url = status.url {
                            Link(destination: url) {
                                Label("Open", systemImage: "arrow.up.forward")
                                    .foregroundStyle(status.tint)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 38)
                                    .background(status.tint.opacity(0.15), in: Capsule())
                            }
                            .accessibilityLabel("Open Notchy")
                        }
                    }
                    .font(.subheadline)
                    .padding(.top, 4)
                }
            } compactLeading: {
                status.icon
            } compactTrailing: {
                StatusValue(status: status)
                    .font(.caption.bold())
                    .foregroundStyle(status.tint)
            } minimal: {
                status.icon
            }
            .widgetURL(status.url)
            .keylineTint(status.tint)
        }
    }
}

private struct StatusRow: View {
    let status: IslandStatus

    var body: some View {
        HStack {
            status.icon
            Text(status.title)
            Spacer()
            StatusValue(status: status).foregroundStyle(status.tint)
        }
        .font(.headline)
    }
}

private struct StatusValue: View {
    let status: IslandStatus

    var body: some View {
        Group {
            switch status {
            case .timer(_, let end):
                let now = Date()
                if now < end {
                    // The system counts down between updates. The host only sends a new deadline on changes.
                    Text(timerInterval: now...end, countsDown: true)
                        .frame(width: end.timeIntervalSince(now) >= 3600 ? 67 : 49)
                } else {
                    Text("0:00")
                }
            case .paused(_, let seconds):
                Text(verbatim: String(format: "%d:%02d", seconds / 60, seconds % 60))
            case .agents(let running, let waiting):
                Text(verbatim: String(waiting > 0 ? waiting : running))
            case .ai:
                Text("AI")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private extension IslandStatus {
    var title: String {
        switch self {
        case .timer(let phase, _): phase.title
        case .paused(let phase, _): phase.title + " paused"
        case .agents(let running, let waiting):
            if waiting > 0 {
                waiting == 1 ? "Agent needs you" : "Agents need you"
            } else {
                running == 1 ? "Agent working" : "Agents working"
            }
        case .ai(.thinking): "Thinking"
        case .ai(.searching): "Searching"
        case .ai(.working): "Working"
        case .ai(.writing): "Writing"
        }
    }

    var symbol: String {
        switch self {
        case .timer(.focus, _): "brain.head.profile"
        case .timer(.shortBreak, _), .timer(.longBreak, _): "cup.and.saucer.fill"
        case .timer: "timer"
        case .paused: "pause.fill"
        case .agents(_, let waiting): waiting > 0 ? "hand.raised.fill" : "sparkles"
        case .ai: "sparkle"
        }
    }

    var tint: Color {
        switch self {
        case .timer(.shortBreak, _), .timer(.longBreak, _): .mint
        case .timer, .paused: .orange
        case .agents(_, let waiting): waiting > 0 ? .orange : .mint
        case .ai: .cyan
        }
    }

    var icon: some View {
        Image(systemName: symbol).foregroundStyle(tint).accessibilityLabel(Text(title))
    }
}

private extension IslandStatus.Phase {
    var title: String {
        switch self {
        case .timer: "Timer"
        case .focus: "Focus"
        case .shortBreak: "Short break"
        case .longBreak: "Long break"
        }
    }
}
