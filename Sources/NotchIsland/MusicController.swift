import AppKit
import SwiftUI

enum PlayerApp: String, CaseIterable, Identifiable {
    case spotify = "com.spotify.client"
    case music = "com.apple.Music"

    var id: String { rawValue }
    var name: String { self == .spotify ? "Spotify" : "Music" }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }
}

/// Tracks Spotify / Apple Music via their distributed notifications, and controls them via AppleScript.
final class MusicController: ObservableObject {
    @Published private(set) var player: PlayerApp?
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    /// A live stream (radio, a live set): a full read of the player found no length. A notification without one isn't
    /// enough, because a new song's notification can come before its length is known.
    @Published private(set) var isLiveStream = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = .white
    @Published private(set) var positionAnchor: Double = 0
    private var anchorDate = Date()
    private var artworkKey = ""
    /// Whether the current track's artwork was asked for (it may still be on its way).
    private var artworkRequested = false
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?

    var hasTrack: Bool { player != nil && !title.isEmpty }
    var installedPlayers: [PlayerApp] { PlayerApp.allCases.filter { $0.appURL != nil } }

    struct Snapshot {
        var state: String
        var title = "", artist = "", album = ""
        var duration: Double = 0
        var position: Double?
        var artURL: String?
        /// From a full AppleScript read of the player, not a notification: a missing length here means a live stream.
        var fullRead = false
        var isPlaying: Bool { state == "playing" }
        var isStopped: Bool { state == "stopped" || title.isEmpty }
    }

    /// Whether it follows Spotify and Music (their notifications, a resync timer, AppleScript reads). Off for test
    /// fixtures: tests must never read or control the person's music, and AppleScript from a test process can crash it.
    let listensToPlayers: Bool

    init(listensToPlayers: Bool = true) {
        self.listensToPlayers = listensToPlayers
        // Test fixtures fetch nothing until a test gives them a fake loader.
        artworkLoader = listensToPlayers ? Self.fetchArtwork : { _, _, _ in }
        guard listensToPlayers else { return }
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] n in
            self?.handle(n, from: .spotify)
        })
        observers.append(dnc.addObserver(forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] n in
            self?.handle(n, from: .music)
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] n in
            guard let self,
                  let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == self.player?.rawValue else { return }
            self.clear()
            self.refreshAll()
        })
        // Light periodic resync to correct position drift while playing (state changes arrive via notifications).
        timer = Timer.every(20) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.refresh()
        }
        refreshAll()
    }

    // MARK: Position

    func position(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        let p = isPlaying ? positionAnchor + date.timeIntervalSince(anchorDate) : positionAnchor
        return min(max(p, 0), duration)
    }

    // MARK: Controls

    func playPause() { command("playpause", optimisticToggle: true) }
    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(to seconds: Double) {
        guard listensToPlayers, let p = player else { return }
        positionAnchor = seconds
        anchorDate = Date()
        AppleScript.run("tell application id \"\(p.rawValue)\" to set player position to \(seconds)")
    }

    func openPlayer() {
        guard listensToPlayers, let url = (player ?? installedPlayers.first)?.appURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func launch(_ app: PlayerApp) {
        guard listensToPlayers, let url = app.appURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func command(_ cmd: String, optimisticToggle: Bool = false) {
        // The demo's sample track (no real player): play and pause change only the sample.
        if !listensToPlayers, optimisticToggle, player != nil, hasTrack {
            positionAnchor = position(at: Date())
            anchorDate = Date()
            isPlaying.toggle()
            return
        }
        guard listensToPlayers, let p = player ?? PlayerApp.allCases.first(where: \.isRunning) else { return }
        if optimisticToggle, player == p {
            positionAnchor = position(at: Date())
            anchorDate = Date()
            isPlaying.toggle()
        }
        AppleScript.run("tell application id \"\(p.rawValue)\" to \(cmd)") { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.fetch(p) }
        }
    }

    // MARK: State

    func applyDemo(title: String, artist: String, album: String, duration: Double, position: Double, artwork: NSImage?, playing: Bool = true) {
        player = .spotify
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        isLiveStream = !PlaybackTime.hasLength(duration)
        isPlaying = playing
        positionAnchor = position
        anchorDate = Date()
        if let artwork { setArtwork(artwork) }
    }

    func refresh() {
        guard !isDemoMode, listensToPlayers else { return }
        if let p = player { fetch(p) } else { refreshAll() }
    }

    private func refreshAll() {
        guard !isDemoMode else { return }
        for p in PlayerApp.allCases where p.isRunning { fetch(p) }
    }

    private func handle(_ n: Notification, from app: PlayerApp) {
        guard !isDemoMode else { return }
        let info = n.userInfo ?? [:]
        var s = Snapshot(state: ((info["Player State"] as? String) ?? "stopped").lowercased())
        s.title = (info["Name"] as? String) ?? ""
        s.artist = (info["Artist"] as? String) ?? ""
        s.album = (info["Album"] as? String) ?? ""
        let ms = ((info["Duration"] as? NSNumber) ?? (info["Total Time"] as? NSNumber))?.doubleValue ?? 0
        s.duration = ms / 1000
        s.position = (info["Playback Position"] as? NSNumber)?.doubleValue
        apply(s, from: app)
        // Follow up with a full fetch for exact position + artwork.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.fetch(app) }
    }

    private func fetch(_ app: PlayerApp) {
        guard app.isRunning else { return } // never launch the app by accident
        let dur = app == .spotify ? "(duration of t) / 1000" : "duration of t"
        let art = app == .spotify ? ", artwork url of t" : ""
        let script = """
        tell application id "\(app.rawValue)"
            set s to player state as string
            if s is "stopped" then return {s}
            try
                set t to current track
                return {s, name of t, artist of t, album of t, \(dur), player position\(art)}
            on error
                return {s}
            end try
        end tell
        """
        AppleScript.run(script) { [weak self] d in
            guard let self, let d else { return }
            func item(_ i: Int) -> NSAppleEventDescriptor? { i <= d.numberOfItems ? d.atIndex(i) : nil }
            var s = Snapshot(state: item(1)?.stringValue?.lowercased() ?? "stopped")
            s.title = item(2)?.stringValue ?? ""
            s.artist = item(3)?.stringValue ?? ""
            s.album = item(4)?.stringValue ?? ""
            s.duration = item(5)?.doubleValue ?? 0
            s.position = item(6)?.doubleValue
            s.artURL = item(7)?.stringValue
            s.fullRead = true
            self.apply(s, from: app)
        }
    }

    /// Whether what's playing is a live stream: no length, as a full read of the player confirms. A new song's
    /// notification without a length isn't one yet (its length arrives with the read that follows), so "Live" never
    /// flashes on a song.
    static func isLiveStream(duration: Double, fullRead: Bool, trackChanged: Bool, wasLive: Bool) -> Bool {
        if PlaybackTime.hasLength(duration) { return false }
        if fullRead { return true }
        return trackChanged ? false : wasLive
    }

    /// How far the player's reported position may drift from the one Notchy predicts before it's corrected. Smaller
    /// differences are just the time the AppleScript round trip took, and re-anchoring for them would redraw the island.
    static let positionTolerance: Double = 1

    /// Applies what a player reported. Writes only values that changed: each `@Published` write redraws the whole
    /// island, and this runs on every player event and every 20-second resync while music plays.
    func apply(_ s: Snapshot, from app: PlayerApp) {
        let isCurrent = player == app
        if s.isStopped {
            if isCurrent { clear() }
            return
        }
        // A paused player shouldn't steal the island from one that's playing.
        guard isCurrent || s.isPlaying || !isPlaying else { return }

        let now = Date()
        let trackChanged = !isCurrent || s.title != title || s.album != album
        let playingChanged = s.isPlaying != isPlaying
        let currentPos = position(at: now)
        // Where the player should be by now, unclamped (a player that reports no duration still keeps its position).
        let predicted = isPlaying ? positionAnchor + now.timeIntervalSince(anchorDate) : positionAnchor

        if player != app { player = app }
        if title != s.title { title = s.title }
        if artist != s.artist { artist = s.artist }
        if album != s.album { album = s.album }
        let newDuration = s.duration > 0 ? s.duration : (trackChanged ? 0 : duration)
        if duration != newDuration { duration = newDuration }
        let live = Self.isLiveStream(duration: newDuration, fullRead: s.fullRead, trackChanged: trackChanged, wasLive: isLiveStream)
        if isLiveStream != live { isLiveStream = live }
        if playingChanged { isPlaying = s.isPlaying }
        let newAnchor = s.position ?? (trackChanged ? 0 : currentPos)
        // Re-anchor only when the track or play state changed, or the position really drifted.
        if trackChanged || playingChanged || abs(newAnchor - predicted) > Self.positionTolerance {
            if positionAnchor != newAnchor { positionAnchor = newAnchor }
            anchorDate = now
        }
        updateArtwork(s, app)
    }

    private func clear() {
        if player != nil { player = nil }
        if !title.isEmpty { title = "" }
        if !artist.isEmpty { artist = "" }
        if !album.isEmpty { album = "" }
        if isPlaying { isPlaying = false }
        if duration != 0 { duration = 0 }
        if isLiveStream { isLiveStream = false }
        if positionAnchor != 0 { positionAnchor = 0 }
        artworkKey = ""
        artworkRequested = false
        setArtwork(nil)
    }

    /// What an artwork fetch found: the cover (nil when the track has none), or that the player had already moved to
    /// another track by the time it was asked (Music reads the *current* track's artwork, which a fast skip changes).
    enum ArtworkFetch {
        case cover(NSImage?)
        case otherTrack
    }

    /// Fetches a track's artwork and calls back on the main queue. Tests swap in a fake that holds each download until
    /// the test releases it, so they can finish downloads out of order.
    var artworkLoader: (PlayerApp, Snapshot, @escaping (ArtworkFetch) -> Void) -> Void

    private func updateArtwork(_ s: Snapshot, _ app: PlayerApp) {
        let key = "\(app.rawValue)|\(s.artist)|\(s.title)|\(s.album)"
        if key != artworkKey {
            // A new track. Claim its key before anything else, so a download still running for the previous track
            // is dropped instead of putting the old cover on this one, and take the old cover down now.
            artworkKey = key
            artworkRequested = false
            setArtwork(nil)
        }
        // Spotify's own notifications carry no artwork link: only the follow-up read does. A report without one
        // leaves this track's cover (loaded or on its way) alone, and the first report with one fetches it.
        let hasArtLink = app == .music || s.artURL.flatMap(URL.init(string:)) != nil
        guard hasArtLink, !artworkRequested else { return }
        artworkRequested = true
        artworkLoader(app, s) { [weak self] result in
            guard let self, self.artworkKey == key else { return }
            switch result {
            case .otherTrack:
                // The player was already on another track: that cover isn't this one's. Ask again on the next report
                // (the follow-up read after every player event, or the resync while playing).
                self.artworkRequested = false
            case .cover(let img):
                // A Spotify download that failed is tried again on the next report with a link. (For Music, nothing
                // means the track has no artwork: asking again would only repeat the AppleScript read.)
                if img == nil, app == .spotify { self.artworkRequested = false }
                self.setArtwork(img)
            }
        }
    }

    /// Music's artwork read. It names the track it read along with the cover, so a cover read after a fast skip can be
    /// told apart from the cover of the track that asked for it.
    static let musicArtworkScript = """
    tell application id "com.apple.Music"
        try
            set t to current track
        on error
            return {}
        end try
        set info to {name of t, artist of t, album of t}
        try
            return info & {raw data of artwork 1 of t}
        end try
        return info
    end tell
    """

    /// Reads the reply to `musicArtworkScript` for the track `s`: its cover, no cover, or another track's.
    static func musicArtwork(from d: NSAppleEventDescriptor?, for s: Snapshot) -> ArtworkFetch {
        guard let d, d.numberOfItems >= 3 else { return .cover(nil) }
        let name = d.atIndex(1)?.stringValue ?? ""
        let artist = d.atIndex(2)?.stringValue ?? ""
        let album = d.atIndex(3)?.stringValue ?? ""
        guard name == s.title, artist == s.artist, album == s.album else { return .otherTrack }
        guard d.numberOfItems >= 4, let data = d.atIndex(4)?.data else { return .cover(nil) }
        return .cover(NSImage(data: data))
    }

    /// The real artwork: Spotify's cover link, or Music's current track over AppleScript.
    static func fetchArtwork(_ app: PlayerApp, _ s: Snapshot, done: @escaping (ArtworkFetch) -> Void) {
        switch app {
        case .spotify:
            guard let url = s.artURL.flatMap(URL.init(string:)) else { done(.cover(nil)); return }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                let img = data.flatMap { NSImage(data: $0) }
                DispatchQueue.main.async { done(.cover(img)) }
            }.resume()
        case .music:
            AppleScript.run(musicArtworkScript) { d in done(musicArtwork(from: d, for: s)) }
        }
    }

    private func setArtwork(_ img: NSImage?) {
        guard img !== artwork else { return } // e.g. no artwork again: nothing to redraw
        artwork = img
        let newAccent = img?.vibrantAverageColor.map { Color(nsColor: $0) } ?? .white
        if accent != newAccent { accent = newAccent }
    }
}
