import SwiftUI

// MARK: - Settings → Developer

/// Settings → Developer: locked behind the members password, then Versions (rollback, betas) and Leave.
/// Kept as small separate views: big @ViewBuilder functions can stall Swift's release optimizer.
struct DeveloperPage: View {
    @EnvironmentObject var vm: NotchViewModel
    @ObservedObject private var dev = DeveloperMode.shared

    var body: some View {
        if dev.isMember {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Developer",
                           subtitle: "You're part of the Notchy developer community. Thanks for helping us build it.")
                VersionsSection(updater: vm.updater)
                LeaveDeveloperSection(updater: vm.updater)
            }
        } else {
            JoinDeveloperSection()
        }
    }
}

private struct DeveloperCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

// MARK: Join

private struct JoinDeveloperSection: View {
    @ObservedObject private var dev = DeveloperMode.shared
    @State private var password = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Developer", subtitle: "For early testers who help us build Notchy.")
            DeveloperCard {
                Label("Try new versions before everyone else", systemImage: "sparkles")
                Label("Go back to an earlier version if something breaks", systemImage: "clock.arrow.circlepath")
                Label("Tell us about bugs and ideas", systemImage: "ladybug")
                Text("Ask the Notchy team for the password. You can leave any time from this page.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .font(.system(size: 12.5))
            HStack(spacing: 8) {
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                    .onSubmit(join)
                Button("Join", action: join)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.trimmingCharacters(in: .whitespaces).isEmpty || dev.checking)
                if dev.checking { ProgressView().controlSize(.small) }
            }
            if let message {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
    }

    private func join() {
        guard !dev.checking, !password.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        dev.join(password: password) { result in
            switch result {
            case .joined:
                message = nil
            case .wrongPassword:
                message = "That password isn't right. Check it and try again."
            case .tooManyTries(let seconds):
                message = "Too many tries. Wait \(seconds) seconds, then try again."
            }
            password = ""
        }
    }
}

// MARK: Versions

private struct VersionsSection: View {
    @ObservedObject var updater: UpdateService
    @State private var confirm: UpdateService.Release?
    @State private var showAll = false

    var body: some View {
        DeveloperCard {
            HStack {
                Text("Versions").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Refresh") { updater.loadReleases() }.disabled(updater.listState == .loading)
            }
            Text("You have Notchy \(updater.currentVersion). Install any version below: your settings and permissions stay. Older versions don't get the latest fixes.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let paused = updater.pausedAtVersion { PausedBanner(version: paused, updater: updater) }
            Toggle("Get beta versions", isOn: $updater.includeBetas).font(.system(size: 12))
            Text("Betas arrive as regular updates. They have the newest features and may have bugs.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Divider()
            list
            if case .downloading(let p) = updater.state { ProgressView(value: p).progressViewStyle(.linear) }
            if case .failed(let msg) = updater.state {
                Label(msg, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
        .onAppear { if updater.releases.isEmpty { updater.loadReleases() } }
        .alert(confirmTitle, isPresented: confirmShown, presenting: confirm) { release in
            Button(isOlder(release) ? "Go Back" : "Install") { updater.install(release) }
            Button("Cancel", role: .cancel) {}
        } message: { release in
            Text(confirmMessage(release))
        }
    }

    @ViewBuilder private var list: some View {
        switch updater.listState {
        case .loading where updater.releases.isEmpty, .idle:
            HStack { ProgressView().controlSize(.small); Text("Loading versions…").foregroundStyle(.secondary) }
                .font(.system(size: 12))
        case .failed(let msg) where updater.releases.isEmpty:
            HStack {
                Text(msg).font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("Try Again") { updater.loadReleases() }
            }
        default:
            let shown = showAll ? updater.releases : Array(updater.releases.prefix(8))
            ForEach(shown) { release in
                VersionRow(release: release, current: updater.currentVersion, busy: busy) { confirm = release }
            }
            if !showAll && updater.releases.count > shown.count {
                Button("Show All \(updater.releases.count) Versions") { showAll = true }.buttonStyle(.link)
            }
        }
    }

    private var busy: Bool {
        !UpdateService.canStartInstall(updater.state)
    }

    private var confirmShown: Binding<Bool> {
        Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })
    }

    private var confirmTitle: String {
        guard let r = confirm else { return "" }
        return isOlder(r) ? "Go back to Notchy \(r.version)?" : "Install Notchy \(r.version)?"
    }

    private func isOlder(_ r: UpdateService.Release) -> Bool { UpdateService.compare(r.version, updater.currentVersion) < 0 }

    private func confirmMessage(_ r: UpdateService.Release) -> String {
        if UpdateService.shouldPause(installing: r.version, newestStable: updater.releases.first(where: { !$0.prerelease })?.version,
                                   current: updater.currentVersion) {
            return "Notchy will reopen on \(r.version). Automatic updates pause so it stays on this version. To turn them back on, use Settings → About → Check for updates automatically."
        }
        return "Notchy will reopen on \(r.version). Your settings and permissions stay."
    }
}

private struct PausedBanner: View {
    let version: String
    @ObservedObject var updater: UpdateService
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
            Text("You went back to \(version). Automatic updates are paused.")
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Resume Updates") { updater.resumeUpdates() }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.1)))
    }
}

private struct VersionRow: View {
    let release: UpdateService.Release
    let current: String
    let busy: Bool
    let install: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(release.version).font(.system(size: 12.5, weight: .medium)).monospacedDigit()
            if release.prerelease { Tag(text: "Beta", color: .purple) }
            if isCurrent { Tag(text: "Installed", color: .green) }
            if !runsHere, let minimum = release.minimumOS { Tag(text: "Needs macOS \(minimum)", color: .orange) }
            if let d = release.published {
                Text(d.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Notes") { NSWorkspace.shared.open(release.pageURL) }.buttonStyle(.link).font(.system(size: 11.5))
            if !isCurrent {
                Button(UpdateService.compare(release.version, current) < 0 ? "Go Back" : "Install", action: install)
                    .controlSize(.small).disabled(busy || !runsHere)
            }
        }
        .frame(minHeight: 24)
    }

    private var isCurrent: Bool { UpdateService.compare(release.version, current) == 0 }
    private var runsHere: Bool { UpdateService.runs(release, on: UpdateService.runningOS) }
}

private struct Tag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(Capsule().fill(color.opacity(0.15)))
    }
}

// MARK: Leave

private struct LeaveDeveloperSection: View {
    @ObservedObject var updater: UpdateService
    @State private var confirming = false

    var body: some View {
        DeveloperCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Leave Developer mode").font(.system(size: 13, weight: .semibold))
                    Text("Turns off betas and turns automatic updates back on. You'll need the password to join again.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Leave…") { confirming = true }
                    .disabled(!UpdateService.canStartInstall(updater.state)) // not while a version installs
            }
        }
        .confirmationDialog("Leave Developer mode?", isPresented: $confirming) {
            Button("Leave", role: .destructive) { DeveloperMode.shared.leave(updater: updater) }
        } message: {
            Text("Betas turn off and automatic updates turn back on. If you're on a beta, you'll move to the next regular version when it comes out.")
        }
    }
}
