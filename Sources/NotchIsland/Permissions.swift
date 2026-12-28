import AppKit
import AVFoundation
import CoreBluetooth
import EventKit
import Speech

/// Every permission Notchy can use, checked and requested in one place, so setup can ask for everything once
/// (Settings → Permissions → Allow all) instead of each feature asking the first time it's used.
enum Permissions {
    enum State: Equatable { case granted, missing, denied, notApplicable }

    // MARK: Status

    static var calendar: State { calendarState(EKEventStore.authorizationStatus(for: .event)) }

    /// Add-only access (`writeOnly`) can't read your meetings, but asking for full access offers the upgrade: it's
    /// "Allow", the same on the Permissions page and for Allow All (Allow All used to skip it as denied).
    static func calendarState(_ status: EKAuthorizationStatus) -> State {
        switch status {
        case .fullAccess: .granted
        case .denied, .restricted: .denied
        default: .missing
        }
    }

    static var microphone: State {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .denied, .restricted: .denied
        default: .missing
        }
    }

    static var speech: State {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: .granted
        case .denied, .restricted: .denied
        default: .missing
        }
    }

    static var bluetooth: State {
        switch CBManager.authorization {
        case .allowedAlways: .granted
        case .denied, .restricted: .denied
        default: .missing
        }
    }

    static var accessibility: State { AXIsProcessTrusted() ? .granted : .missing }

    /// Apps Notchy controls with Apple Events, if installed.
    static let automationTargets: [(name: String, bundleID: String)] = [
        ("System Events", "com.apple.systemevents"),
        ("Music", "com.apple.Music"),
        ("Spotify", "com.spotify.client"),
        ("Amphetamine", "com.if.Amphetamine"),
    ]

    static func isInstalled(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    /// Whether Notchy may send Apple Events to an app. Off the main thread when `ask` is true (it waits for the user).
    static func automation(_ bundleID: String, ask: Bool = false) -> State {
        guard isInstalled(bundleID) else { return .notApplicable }
        var target = AEAddressDesc()
        let data = Data(bundleID.utf8)
        let created = data.withUnsafeBytes { AECreateDesc(typeApplicationBundleID, $0.baseAddress, data.count, &target) }
        guard created == noErr else { return .missing }
        defer { AEDisposeDesc(&target) }
        return automationState(AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, ask),
                               startsOnDemand: bundleID == "com.apple.systemevents")
    }

    /// What macOS's answer means. An app that isn't open can't be asked (`procNotFound`), whatever you chose before, so
    /// it doesn't count: Music and Spotify are asked when they're open. (Counting it as "Allow" left the Automation row
    /// stuck on Allow for anyone who doesn't keep Music open, and Allow All couldn't fix it.) System Events is the
    /// exception: it starts on demand and quits when idle, so "not open" says nothing, and it stays Allow until asked
    /// (Allow All starts it and asks).
    static func automationState(_ status: OSStatus, startsOnDemand: Bool = false) -> State {
        switch status {
        case noErr: .granted
        case OSStatus(errAEEventNotPermitted): .denied
        case OSStatus(procNotFound): startsOnDemand ? .missing : .notApplicable
        default: .missing // not decided yet
        }
    }

    static var automationState: State { overallAutomation(automationTargets.map { automation($0.bundleID) }) }

    /// One state for the Automation row: denied if any app is, allowed when every app that could be asked is.
    static func overallAutomation(_ states: [State]) -> State {
        let asked = states.filter { $0 != .notApplicable }
        if asked.contains(.denied) { return .denied }
        return asked.allSatisfy { $0 == .granted } ? .granted : .missing
    }

    /// Location is needed when the weather service runs: for the Weather tab, or for a Weather tile on Home with the
    /// tab off (the same rule that starts it, `NotchViewModel.featureServices`).
    static func needsLocation(_ vm: NotchViewModel) -> Bool { vm.featureServices.weather != .off }

    /// Settings → Permissions' heading. It no longer says everything stays on the Mac: the weather sends a rough location.
    static let pageSubtitle = "Set everything up once and no feature will stop to ask later."

    /// Under Allow All. Full Disk Access and Accessibility can only be turned on in System Settings (each row's button
    /// opens its pane); it used to say Full Disk Access was the only one, so people waited for Accessibility to turn on.
    static let allowAllNote = "macOS shows its prompts one after another. Two you turn on in System Settings yourself: Full Disk Access (notification previews) and Accessibility (the volume and brightness pop-up, hold-to-talk)."

    /// What Location is for, and where it goes (the forecast comes from Open-Meteo, for the Weather tab or tile).
    static let locationPurpose = "Weather where you are: your rough location goes to Open-Meteo for the forecast. Or pick a city in Settings → Features → Weather"

    // MARK: Requesting

    /// Asks for everything the user's features need, one prompt after another. Full Disk Access and Accessibility can
    /// only be turned on in System Settings: Accessibility shows Apple's own prompt, Full Disk Access has its row's button.
    static func requestAll(vm: NotchViewModel, completion: @escaping () -> Void) {
        guard !isDemoMode else { return completion() } // the demo asks for nothing
        let needsVoice = VoiceService.needsPermissions(aiTabOn: vm.isTabEnabled(.claude), hotkey: vm.voice.hotkey,
                                                       hasMicrophone: vm.voice.hasMicrophone)
        let needsLocation = needsLocation(vm) && vm.weather.manualPlace == nil && vm.weather.locationStatus == .notDetermined
        let needsBluetooth = vm.needsBluetooth && bluetooth == .missing

        var steps: [(@escaping () -> Void) -> Void] = []
        if calendar == .missing { steps.append { done in EKEventStore().requestFullAccessToEvents { _, _ in DispatchQueue.main.async { vm.calendar.refresh(); done() } } } }
        if needsVoice && microphone == .missing { steps.append { done in AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async(execute: done) } } }
        if needsVoice && speech == .missing { steps.append { done in SFSpeechRecognizer.requestAuthorization { _ in DispatchQueue.main.async(execute: done) } } }
        if needsLocation { steps.append { done in vm.weather.start(polls: vm.featureServices.weather == .always); vm.weather.requestLocation(); DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: done) } }
        if needsBluetooth { steps.append { done in vm.bluetooth.requestAccess(then: done) } } // next prompt once answered
        // Apple Events: ask for each installed app (System Events is started if needed; others only if running).
        steps.append { done in
            DispatchQueue.global(qos: .userInitiated).async {
                for t in automationTargets where isInstalled(t.bundleID) && automation(t.bundleID) == .missing {
                    if t.bundleID == "com.apple.systemevents",
                       NSRunningApplication.runningApplications(withBundleIdentifier: t.bundleID).isEmpty,
                       let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: t.bundleID) {
                        let cfg = NSWorkspace.OpenConfiguration()
                        cfg.activates = false
                        let sem = DispatchSemaphore(value: 0)
                        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in sem.signal() }
                        _ = sem.wait(timeout: .now() + 3)
                    }
                    _ = automation(t.bundleID, ask: true)
                }
                DispatchQueue.main.async(execute: done)
            }
        }
        let needsAccessibility = (vm.usesHUDReplacement || needsVoice) && accessibility != .granted
        if needsAccessibility {
            steps.append { done in
                // Checked again: while earlier prompts were up, a switch to a Dynamic Island display may have turned off
                // the volume and brightness replacement, so Accessibility may no longer be needed.
                if (vm.usesHUDReplacement || needsVoice) && accessibility != .granted { MediaKeyTap.requestTrust() }
                done()
            }
        }

        func run(_ i: Int) {
            guard i < steps.count else { completion(); return }
            let step = steps[i]
            step { run(i + 1) }
        }
        run(0)
    }

    static func openPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
