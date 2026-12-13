import SwiftUI

// MARK: - Settings → Notch size

/// Settings → Notch size: pick Large, Medium or Small, then choose what Medium and Small show.
struct NotchSizePage: View {
    @EnvironmentObject var vm: NotchViewModel
    /// Which size's checklist is showing (follows the notch's size once it's Medium or Small).
    @State private var editing: NotchSize = .medium

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Notch size",
                       subtitle: "Choose how much the notch shows. Medium and Small keep only what you pick below.")
            HStack(alignment: .top, spacing: 12) {
                ForEach(NotchSize.allCases) { SizeCard(size: $0) }
            }
            if vm.minimal.size == .large {
                largeNote
            }
            VStack(alignment: .leading, spacing: 14) {
                Picker("Choose what shows in", selection: $editing) {
                    Text("Medium").tag(NotchSize.medium)
                    Text("Small").tag(NotchSize.small)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
                ActivityChecklist(size: editing)
                TabChecklist(size: editing)
                HStack {
                    Spacer()
                    Button("Reset \(editing.title) to Defaults") { vm.resetMinimal(editing) }.controlSize(.small)
                }
            }
        }
        .onAppear { if vm.minimal.size.isMinimal { editing = vm.minimal.size } }
        // Picking Medium or Small with the cards moves the checklists with it (a manual pick in between is kept).
        .onChange(of: vm.minimal.size) { if $0.isMinimal { editing = $0 } }
    }

    private var largeNote: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
            Text("Large shows every tab you turn on in Tabs, and all pop-ups. The choices below are used when you pick Medium or Small.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

/// One size to pick: a small picture of the closed and open notch, its name and what it does.
private struct SizeCard: View {
    let size: NotchSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let selected = vm.minimal.size == size
        Button { vm.setSize(size) } label: {
            VStack(alignment: .leading, spacing: 8) {
                SizePreview(size: size)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.08)))
                HStack(spacing: 6) {
                    Text(size.title).font(.system(size: 13, weight: .semibold))
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor).font(.system(size: 12)) }
                }
                Text(size.blurb)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(selected ? 0.07 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(size.title) notch")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A picture of the size: the closed notch with one live activity, and the open panel beside it.
/// (Drawn with shapes: it shows how much there is, not what it says.)
private struct SizePreview: View {
    let size: NotchSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            closed
            open
        }
        .frame(height: 52, alignment: .top)
    }

    private var black: UnevenRoundedRectangle { UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous) }

    private var closedWidth: CGFloat { size == .large ? 74 : (size == .medium ? 62 : 52) }

    private var closed: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Circle().fill(Color.orange).frame(width: 6, height: 6).frame(width: size == .small ? 12 : 16)
                Spacer(minLength: 0)
                Capsule().fill(.white.opacity(0.85)).frame(width: size == .small ? 5 : 9, height: 3.5).frame(width: size == .small ? 12 : 16)
            }
            .frame(height: 14)
            if size == .large {
                Capsule().fill(.white.opacity(0.55)).frame(width: 46, height: 3.5).frame(height: 12)
            }
        }
        .frame(width: closedWidth)
        .background(black.fill(Color.black))
    }

    private var tabDots: Int { size == .large ? 6 : (size == .medium ? 4 : 3) }

    private var open: some View {
        let width: CGFloat = size == .large ? 78 : (size == .medium ? 62 : 46)
        let height: CGFloat = size == .large ? 46 : (size == .medium ? 38 : 34)
        return VStack(spacing: 4) {
            HStack(spacing: 3) {
                ForEach(0..<tabDots, id: \.self) { i in
                    Circle().fill(.white.opacity(i == 0 ? 0.9 : 0.35)).frame(width: 4, height: 4)
                }
            }
            .frame(height: 10)
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.white.opacity(0.14))
                if size != .small { RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.white.opacity(0.14)) }
            }
            .padding(.horizontal, 5)
            .frame(maxHeight: .infinity)
            .padding(.bottom, 5)
        }
        .frame(width: width, height: height)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11, style: .continuous).fill(Color.black))
    }
}

// MARK: Checklists

private struct ChecklistCard<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        }
    }
}

private struct ChecklistRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
                .opacity(isOn ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { isOn }, set: set)).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// "In the closed notch": the live activities that may show at a size.
private struct ActivityChecklist: View {
    let size: NotchSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let kinds = MinimalConfig.availableActivities(hasDynamicIsland: vm.hasDynamicIsland)
        ChecklistCard(title: "Show in \(size.title) · closed notch",
                      subtitle: "What may appear in the notch while you're doing something else.") {
            ForEach(kinds) { kind in
                // While Notchy replaces Apple's volume pop-up, its feedback always shows (hiding it would leave none).
                let locked = kind == .volume && vm.usesHUDReplacement
                ChecklistRow(symbol: kind.symbol, tint: kind.tint, title: kind.title,
                             detail: locked ? "Always on while Notchy replaces Apple's volume and brightness pop-up." : kind.detail(at: size),
                             isOn: locked || vm.showsActivity(kind, at: size)) { vm.setMinimalActivity(kind, on: $0, for: size) }
                    .disabled(locked)
                if kind != kinds.last { Divider().padding(.leading, 52) }
            }
            if let note = MinimalConfig.appleIslandNote(hasDynamicIsland: vm.hasDynamicIsland) {
                Divider().padding(.leading, 12)
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.secondary)
                    Text(note).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(12)
            }
        }
    }
}

/// "In the open panel": the tabs that appear at a size.
private struct TabChecklist: View {
    let size: NotchSize
    @EnvironmentObject var vm: NotchViewModel

    var body: some View {
        let on = Set(vm.minimalTabs(for: size))
        let available = MinimalConfig.ordered(MinimalConfig.availableTabs(for: size), by: vm.tabOrder)
        ChecklistCard(title: "Show in \(size.title) · open panel",
                      subtitle: size == .small ? "Small has one column, so these tabs are the ones that fit. They follow the order in Tabs."
                                               : "Tabs you turn off are hidden at this size only. They follow the order in Tabs.") {
            ForEach(available) { tab in
                ChecklistRow(symbol: tab.symbol, tint: tab.tint, title: tab.title,
                             detail: tab == .claude ? "Ask Claude or the on-device AI. Turning this off also turns off hold-to-talk at this size." : tab.blurb,
                             isOn: on.contains(tab)) { vm.setMinimalTab(tab, on: $0, for: size) }
                    .disabled(on.contains(tab) && on.count == 1)
                if tab != available.last { Divider().padding(.leading, 52) }
            }
        }
    }
}

extension NotchActivityKind {
    /// The tint of each activity in Settings (the same colors the notch uses for them).
    var tint: Color {
        switch self {
        case .timer: .orange
        case .agentsNeedYou: .orange
        case .agentsWorking: .purple
        case .ai: .claude
        case .meeting: .red
        case .music: .pink
        case .sports: .yellow
        case .notifications: .red
        case .battery: .green
        case .devices: .blue
        case .volume: .gray
        case .updates: .blue
        case .feedback: .green
        }
    }
}
