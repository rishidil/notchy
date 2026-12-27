import SwiftUI

/// Mail for the daily brief: fetches recent mail from the connected sources and has Apple's on-device model write one
/// line about the messages worth knowing about.
///
/// It has no timer. It fetches only when something already happening asks (Home opens, the daily brief is made), at
/// most once every 10 minutes, never while no source is connected and never while the display sleeps. Fetching and
/// summarizing run off the main thread; only real changes are published. The summary is on-device only (see
/// `MailSummarizer`); without Apple's model the brief lists sender and subject instead.
final class MailDigestService: ObservableObject {
    /// What asked for a fetch. Both are things that happen anyway; mail never wakes Notchy up by itself.
    enum Trigger: Equatable { case homeOpened, briefShown }
    /// Why a trigger didn't fetch.
    enum Skip: Equatable { case noSource, asleep, tooSoon, inFlight, demo }

    static let minimumInterval: TimeInterval = 10 * 60
    /// How far back the brief looks.
    static let lookBack: TimeInterval = 24 * 3600

    @Published private(set) var digest: MailDigest?

    let sources: [MailSource]
    private let summarizer: MailSummarizer
    private let now: () -> Date
    private let isAwake: () -> Bool
    private let demo: Bool

    private(set) var lastFetch: Date?
    private var inFlight = false
    /// Fetches started and finished (tests wait on these instead of on time).
    private(set) var fetchesStarted = 0
    private(set) var fetchesFinished = 0

    init(sources: [MailSource], summarizer: MailSummarizer = .onDevice, now: @escaping () -> Date = Date.init,
         isAwake: @escaping () -> Bool = { Efficiency.shared.isAwake }, demo: Bool = isDemoMode) {
        self.sources = sources
        self.summarizer = summarizer
        self.now = now
        self.isAwake = isAwake
        self.demo = demo
    }

    /// A mail source is connected. Until one is, nothing about mail shows anywhere.
    var isConnected: Bool { sources.contains { $0.isConnected } }

    /// What the brief shows, or nil (no source connected, or nothing fetched yet).
    var shownDigest: MailDigest? { isConnected ? digest : nil }

    /// Fetches if it's due. Returns why it didn't, or nil when a fetch started.
    @discardableResult
    func refreshIfDue(_ trigger: Trigger) -> Skip? {
        let connected = sources.filter(\.isConnected)
        guard !connected.isEmpty else {
            if digest != nil { digest = nil } // a source was disconnected: forget its mail
            return .noSource
        }
        if demo { return .demo } // the demo shows fixed sample mail (`applyDemo`)
        guard isAwake() else { return .asleep }
        guard !inFlight else { return .inFlight }
        let at = now()
        if let last = lastFetch, at.timeIntervalSince(last) < Self.minimumInterval, at >= last { return .tooSoon }
        lastFetch = at // a failed fetch counts too, so an unreachable service isn't asked again on every open
        inFlight = true
        fetchesStarted += 1
        let summarizer = summarizer, previous = digest
        let since = at.addingTimeInterval(-Self.lookBack)
        Task.detached(priority: .utility) { [weak self] in
            var items: [MailItem] = []
            var anyWorked = false
            for source in connected {
                if let got = try? await source.recentMail(since: since, limit: MailImport.maxItems) {
                    items += got
                    anyWorked = true
                }
            }
            var next: MailDigest?
            if anyWorked {
                var d = MailDigest(items: MailImport.cap(items, now: at))
                // The same messages keep their summary: the model runs only when what's worth knowing changed.
                if let previous, previous.worthKnowing.map(\.id) == d.worthKnowing.map(\.id) {
                    d.summary = previous.summary
                } else {
                    d.summary = await summarizer.summarize(d.worthKnowing)
                }
                next = d
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlight = false
                self.fetchesFinished += 1
                if let next, next != self.digest { self.digest = next }
            }
        }
        return nil
    }

    // MARK: Demo

    static let demoSummary = "Priya needs the contract signed by Friday, your Lisbon flight moved to 9:40, and Jonah shared the offsite plan."

    /// Sample mail for screenshots (fictional people and companies), with a fixed summary. Shows only in demo mode.
    func applyDemo(summary: String? = demoSummary, now: Date = Date()) {
        digest = MailDigest(items: DemoMailSource.sample(now: now), summary: summary)
    }

    func clearDemo() { if digest != nil { digest = nil } }
}

// MARK: - Brief

/// The mail line in the daily brief: how many emails are worth knowing about and Apple's one-line summary (or a plain
/// sender and subject list without it), with where the summary was made. Mail text is untrusted: it's drawn verbatim,
/// so a link in it is never clickable, and nothing here acts on it.
struct BriefMailSection: View {
    @ObservedObject var mail: MailDigestService

    var body: some View {
        if let d = mail.shownDigest {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "envelope.fill").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.6))
                    Text(verbatim: d.headline).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    if d.summary != nil {
                        Spacer(minLength: 4)
                        Text(verbatim: MailDigest.privacyNote).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }
                if let summary = d.summary {
                    Text(verbatim: summary).font(.system(size: 11)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                        .help(summary)
                } else {
                    ForEach(Array(d.plainLines.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
                if d.readByCloudModel {
                    Text(verbatim: MailDigest.cloudNote).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
