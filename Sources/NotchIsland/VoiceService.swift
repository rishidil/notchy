import AppKit
import AVFoundation
import Speech

/// Talk to the notch: hold a hotkey (Right ⌘ by default) anywhere, speak, release to ask the AI. Speech is turned into
/// text on the Mac (Apple's on-device speech recognition when available). Nothing runs until you hold the key:
/// Notchy only watches modifier-key changes (no keystrokes), and the microphone is on only while you hold it.
final class VoiceService: ObservableObject {
    enum Hotkey: String, CaseIterable, Identifiable {
        case rightCommand, rightOption, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .rightCommand: "Hold right ⌘"
            case .rightOption: "Hold right ⌥"
            case .off: "Off (mic button only)"
            }
        }
        var keyName: String { self == .rightOption ? "Right ⌥" : "Right ⌘" }
        /// Virtual key code of the modifier key.
        var keyCode: UInt16? {
            switch self {
            case .rightCommand: 54
            case .rightOption: 61
            case .off: nil
            }
        }
        var flag: NSEvent.ModifierFlags { self == .rightOption ? .option : .command }
    }

    enum State: Equatable { case idle, listening, failed(String) }

    @Published private(set) var state: State = .idle
    @Published private(set) var transcript = ""
    @Published private(set) var permissionNote: String?
    /// Whether this Mac has a microphone right now. A Mac mini, Mac Studio or Mac Pro has none until one is plugged in
    /// (a USB mic, a headset, AirPods): the mic button hides and the talk key says so instead of listening.
    @Published private(set) var hasMicrophone = true
    /// Whether any audio input exists (tests answer instead of the Mac's hardware). Never asks for the microphone.
    var microphonePresent: () -> Bool = { AVCaptureDevice.default(for: .audio) != nil }
    /// Called when someone tries to talk on a Mac with no microphone, so they hear why instead of getting nothing.
    var onNoMicrophone: (() -> Void)?
    @Published var hotkey: Hotkey = Hotkey(rawValue: AppDefaults.store.string(forKey: "voiceHotkey") ?? "") ?? .rightCommand {
        didSet { AppDefaults.store.set(hotkey.rawValue, forKey: "voiceHotkey"); installMonitor() }
    }

    /// Called with the final transcript when the user lets go.
    var onTranscript: ((String) -> Void)?
    /// Asked before listening starts. When there's nowhere for what you say to go (the AI tab is off at this notch
    /// size), Notchy doesn't listen at all, rather than hear you and drop it.
    var canListen: (() -> Bool)?
    /// Called when the hotkey was held but `canListen` said no, so the person hears why instead of getting nothing.
    var onBlocked: (() -> Void)?
    var isListening: Bool { state == .listening }

    /// How long the key must be held alone before listening starts (so ⌘-shortcuts never trigger it).
    static let holdDelay: TimeInterval = 0.35
    /// The longest recording (a stuck key can't leave the mic on).
    static let maxDuration: TimeInterval = 60

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var holdWork: DispatchWorkItem?
    private var keyIsDown = false
    private var startedByHotkey = false
    /// Created on first use, so no audio machinery exists until you actually talk.
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var maxWork: DispatchWorkItem?
    private var tapInstalled = false
    /// Bumped on every start and on key release, so a start waiting on a permission prompt can tell it's stale.
    private(set) var attempt = 0
    /// The recording a `finish()` is already finalizing, so a second finish (button + hotkey release + time limit)
    /// doesn't send it twice or cut off the next recording.
    private var finishingAttempt: Int?
    private var deviceObservers: [NSObjectProtocol] = []

    init() {
        guard !isDemoMode else { return } // the demo shows the mic button (and never touches audio hardware)
        installMonitor()
        refreshMicrophone()
        // A microphone plugged in or out (USB, a headset, AirPods): events only, so nothing runs at idle.
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            deviceObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshMicrophone()
            })
        }
    }

    deinit {
        removeMonitor()
        deviceObservers.forEach(NotificationCenter.default.removeObserver)
    }

    /// Looks again for a microphone (on plug and unplug, when the AI tab opens, and before listening). Publishes only a change.
    func refreshMicrophone() {
        guard !isDemoMode else { return } // the demo shows the mic, whatever this Mac has (website clips stay the same)
        let present = microphonePresent()
        if present != hasMicrophone { hasMicrophone = present }
    }

    /// Whether Notchy needs the microphone and speech permissions: the AI tab is on, there's a talk key, and this Mac has
    /// a microphone to allow (a Mac with none is never asked).
    static func needsPermissions(aiTabOn: Bool, hotkey: Hotkey, hasMicrophone: Bool) -> Bool {
        aiTabOn && hotkey != .off && hasMicrophone
    }

    // MARK: Hotkey

    /// Watches modifier-key changes only (flagsChanged): rare events, so this costs nothing at idle. Global monitoring
    /// needs the Accessibility permission, which Notchy already asks for to replace the volume HUD.
    func installMonitor() {
        removeMonitor()
        guard hotkey != .off, !isDemoMode else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.flagsChanged(e) }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.flagsChanged(e); return e }
    }

    private func removeMonitor() {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
    }

    var hotkeyNeedsAccessibility: Bool { hotkey != .off && !AXIsProcessTrusted() }

    private func flagsChanged(_ e: NSEvent) {
        guard let code = hotkey.keyCode else { return }
        if e.keyCode == code {
            let down = e.modifierFlags.contains(hotkey.flag)
            if down && !keyIsDown { keyDown() } else if !down && keyIsDown { keyUp() }
        } else if keyIsDown && !isListening {
            // Another modifier joined in (e.g. ⌘⇧): it's a shortcut, not a voice request.
            holdWork?.cancel()
        }
    }

    private func keyDown() {
        keyIsDown = true
        holdWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let decision = Self.holdDecision(keyIsDown: self.keyIsDown, isListening: self.isListening,
                                             onlyHotkeyHeld: Self.onlyHotkeyHeld(self.hotkey), canListen: self.canListen?() ?? true)
            switch decision {
            case .ignore: break
            case .blocked: self.onBlocked?()
            case .start:
                self.startedByHotkey = true
                self.start()
            }
        }
        holdWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdDelay, execute: work)
    }

    private func keyUp() {
        keyIsDown = false
        holdWork?.cancel()
        if startedByHotkey && isListening { finish() }
        else if startedByHotkey { attempt &+= 1; startedByHotkey = false } // invalidate a start still waiting on permission
    }

    enum HoldDecision: Equatable { case ignore, blocked, start }

    /// What a finished hold means (it runs once per press). Already listening (the mic or Home button started it): the
    /// hold doesn't take that recording over. Another key held: a shortcut, not a voice request. Nowhere for the words
    /// to go (the AI tab is off at this size): `blocked`, so Notchy says so rather than doing nothing.
    static func holdDecision(keyIsDown: Bool, isListening: Bool, onlyHotkeyHeld: Bool, canListen: Bool) -> HoldDecision {
        guard keyIsDown, !isListening, onlyHotkeyHeld else { return .ignore }
        return canListen ? .start : .blocked
    }

    /// The one check every way of listening goes through (the hotkey, the mic button): not when already listening, and
    /// never when there's nowhere for the words to go. The microphone and speech permissions aren't touched before it passes.
    static func mayStart(isListening: Bool, canListen: Bool) -> Bool { !isListening && canListen }

    /// True when no other key is held with the hotkey (checked once, when the hold delay ends).
    static func onlyHotkeyHeld(_ hotkey: Hotkey) -> Bool {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let others: CGEventFlags = hotkey == .rightOption ? [.maskCommand, .maskControl, .maskShift] : [.maskAlternate, .maskControl, .maskShift]
        if !flags.intersection(others).isEmpty { return false }
        // Any ordinary key down means a shortcut like ⌘C is in progress.
        for code: CGKeyCode in 0...50 where CGEventSource.keyState(.combinedSessionState, key: code) { return false }
        return true
    }

    // MARK: Listening

    /// Starts listening (hotkey, or the mic button in the AI tab). `stillWanted` is checked again after any permission
    /// prompt, so a press whose moment has passed (the island closed, the tab changed) doesn't start the mic later.
    func start(stillWanted: (() -> Bool)? = nil) {
        guard !isDemoMode else { return } // the demo never turns on the microphone
        guard Self.mayStart(isListening: isListening, canListen: canListen?() ?? true) else { return }
        // No microphone: say so, before any permission prompt (there's nothing to allow) or audio hardware is touched.
        refreshMicrophone()
        guard hasMicrophone else {
            attempt &+= 1
            state = .failed(Self.noMicrophone)
            onNoMicrophone?()
            return
        }
        transcript = ""
        attempt &+= 1
        let thisAttempt = attempt
        authorize { [weak self] ok, note in
            guard let self else { return }
            // The key was released (or listening cancelled) while a permission prompt was open: don't start the mic.
            guard thisAttempt == self.attempt, stillWanted?() ?? true else { return }
            // The AI tab was turned off while the permission prompt was open: there's nowhere for the words to go.
            guard self.canListen?() ?? true else { return }
            guard ok else {
                self.permissionNote = note
                self.state = .failed(note ?? "Voice needs microphone and speech recognition access.")
                return
            }
            self.permissionNote = nil
            do { try self.beginRecognition() } catch {
                self.state = .failed(Self.startFailure(error))
                self.stopAudio()
            }
        }
    }

    /// Stops listening and sends what was heard (button tap or hotkey release).
    func finish() {
        guard isListening, finishingAttempt != attempt else { return }
        let thisAttempt = attempt
        finishingAttempt = thisAttempt
        request?.endAudio()
        // Give the recognizer a moment to finalize the last words.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, thisAttempt == self.attempt else { return } // cancelled or a new recording started
            let text = self.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            self.stopAudio()
            self.state = .idle
            if text.count >= 2 { self.onTranscript?(text) }
        }
    }

    func cancel() {
        attempt &+= 1
        stopAudio()
        state = .idle
        transcript = ""
    }

    static let noMicrophone = "No microphone found. Connect one, or a headset like AirPods, then try again."
    static let noSpeechRecognition = "Speech recognition isn't available for your language right now. Type your question instead, "
        + "or turn on Dictation in System Settings → Keyboard and try again."

    /// What a failed start says: Notchy's own reasons as they are (each says what to do), anything else with a next step.
    static func startFailure(_ error: Error) -> String {
        if let e = error as? EngineError { return e.message }
        return "Couldn't start listening. Check the microphone in System Settings → Sound → Input, then try again."
    }

    private func beginRecognition() throws {
        // A Mac without a microphone (a Mac mini, a Mac Studio) says so before the audio hardware is touched.
        guard AVCaptureDevice.default(for: .audio) != nil else { throw EngineError(Self.noMicrophone) }
        let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable else { throw EngineError(Self.noSpeechRecognition) }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.addsPunctuation = true
        request = req

        let audio = audioEngine ?? AVAudioEngine()
        audioEngine = audio
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw EngineError(Self.noMicrophone) }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak req] buffer, _ in req?.append(buffer) }
        tapInstalled = true
        audio.prepare()
        try audio.start()
        state = .listening
        recognition = recognizer.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result { self.transcript = result.bestTranscription.formattedString }
                if error != nil && self.isListening && self.transcript.isEmpty { self.cancel() }
            }
        }
        maxWork?.cancel()
        let limit = DispatchWorkItem { [weak self] in self?.finish() }
        maxWork = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.maxDuration, execute: limit)
    }

    private func stopAudio() {
        maxWork?.cancel()
        if let audio = audioEngine {
            if audio.isRunning { audio.stop() }
            // Only touch the input node if we used it (touching it can wake the audio hardware).
            if tapInstalled { audio.inputNode.removeTap(onBus: 0); tapInstalled = false }
        }
        // Release the engine so its audio threads go away until the next time.
        audioEngine = nil
        recognition?.cancel()
        recognition = nil
        request = nil
        startedByHotkey = false
    }

    // MARK: Permissions

    private func authorize(_ done: @escaping (Bool, String?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { done(false, "Allow Speech Recognition for Notchy in System Settings → Privacy & Security.") }
                return
            }
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    done(granted, granted ? nil : "Allow the Microphone for Notchy in System Settings → Privacy & Security.")
                }
            }
        }
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
    }

    // MARK: Demo

    func applyDemo(_ text: String) {
        transcript = text
        state = .listening
    }
}
