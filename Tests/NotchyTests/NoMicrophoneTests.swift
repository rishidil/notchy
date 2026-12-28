import AVFoundation
import Foundation
import Testing
@testable import NotchIsland

/// A Mac with no microphone (a Mac mini, Mac Studio or Mac Pro with nothing plugged in).
@Suite struct NoMicrophoneTests {
    /// On a Mac with no microphone, holding the talk key or clicking the mic button asked for the microphone and speech
    /// permissions and then failed with nothing on screen (a failed voice start isn't drawn anywhere). It now says
    /// "No microphone" at once, before any permission prompt, and never listens.
    @Test @MainActor func talkingOnAMacWithNoMicrophoneSaysSoAtOnce() {
        let voice = VoiceService()
        voice.microphonePresent = { false }
        var told = 0
        voice.onNoMicrophone = { told += 1 }
        for _ in 0..<3 { voice.start() }
        #expect(told == 3, "pressing to talk said nothing")
        #expect(voice.state == .failed(VoiceService.noMicrophone) && !voice.isListening && !voice.hasMicrophone)
        #expect(voice.permissionNote == nil, "a Mac with no microphone was taken through the permission prompts")
        // With the AI tab off, the AI-off notice still comes first (nothing listens either way).
        let other = VoiceService()
        other.microphonePresent = { false }
        other.canListen = { false }
        var otherTold = 0
        other.onNoMicrophone = { otherTold += 1 }
        other.start()
        #expect(otherTold == 0 && other.state == .idle)
    }

    /// The mic button and the "Hold Right ⌘ to talk" hint showed on a Mac with nothing to listen with. Every
    /// combination: no microphone, no mic button (unless already listening, so it can be stopped) and a hint saying what
    /// to plug in; with a microphone, everything as before.
    @Test func theMicButtonAndTalkHintFollowTheMicrophone() {
        for hotkey in VoiceService.Hotkey.allCases {
            for aiTabOn in [false, true] {
                for listening in [false, true] {
                    #expect(AssistantTab.showsMicButton(aiTabOn: aiTabOn, hasMicrophone: true, isListening: listening) == aiTabOn)
                    #expect(AssistantTab.showsMicButton(aiTabOn: aiTabOn, hasMicrophone: false, isListening: listening) == (aiTabOn && listening))
                }
                #expect(!VoiceService.needsPermissions(aiTabOn: aiTabOn, hotkey: hotkey, hasMicrophone: false),
                        "a Mac with no microphone is asked for microphone access")
                #expect(VoiceService.needsPermissions(aiTabOn: aiTabOn, hotkey: hotkey, hasMicrophone: true) == (aiTabOn && hotkey != .off))
            }
            let none = AssistantTab.talkHint(hotkey: hotkey, hasMicrophone: false)
            let some = AssistantTab.talkHint(hotkey: hotkey, hasMicrophone: true)
            if hotkey == .off { #expect(none == nil && some == nil) } else {
                #expect(none == "Connect a microphone to talk")
                #expect(some == "Hold \(hotkey.keyName) to talk")
            }
        }
        #expect(NotchViewModel.noMicrophoneToast.count <= 45 && !NotchViewModel.noMicrophoneToast.contains("!"))
    }

    /// Plugging in a microphone (or a headset, or AirPods) brings voice back without restarting Notchy, and unplugging
    /// it hides the mic again. Only a real change is published.
    @Test @MainActor func pluggingInAMicrophoneBringsVoiceBack() async {
        let voice = VoiceService()
        var present = false
        voice.microphonePresent = { present }
        voice.refreshMicrophone()
        #expect(!voice.hasMicrophone)
        var changes = 0
        let watch = voice.objectWillChange.sink { changes += 1 }
        defer { watch.cancel() }
        voice.refreshMicrophone()
        #expect(changes == 0, "nothing changed but the voice service redrew")
        present = true
        NotificationCenter.default.post(name: AVCaptureDevice.wasConnectedNotification, object: nil)
        #expect(await waitUntil { voice.hasMicrophone }, "a plugged-in microphone wasn't noticed")
        present = false
        NotificationCenter.default.post(name: AVCaptureDevice.wasDisconnectedNotification, object: nil)
        #expect(await waitUntil { !voice.hasMicrophone }, "an unplugged microphone wasn't noticed")
    }

    /// The Home "Talk to AI" button and the talk key pressed while the island was open said "No microphone" in a
    /// pop-up the open panel never draws, so nothing showed at all. With no microphone the Home button isn't offered,
    /// and the notice waits until the notch closes, then shows.
    @Test @MainActor func noMicrophoneIsNeverSaidOutOfSight() async {
        for shortcut in HomeShortcut.allCases {
            let all = Set(NotchTab.allCases)
            #expect(shortcut.isAvailable(enabledTabs: all, hasMicrophone: false) == (shortcut != .off && shortcut != .talk),
                    "[\(shortcut)] with no microphone")
            #expect(shortcut.isAvailable(enabledTabs: all, hasMicrophone: true) == (shortcut != .off))
        }
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        vm.voice.microphonePresent = { false }
        vm.voice.refreshMicrophone()
        vm.expand()
        defer { vm.collapse() }
        vm.voice.start()
        #expect(vm.noMicrophoneNoticeHeld && vm.transient == nil, "the notice went to a pop-up the open panel can't show")
        vm.collapse()
        let shown = await waitUntil {
            if case .toast(_, let text, _) = vm.transient { return text == NotchViewModel.noMicrophoneToast }
            return false
        }
        #expect(shown, "the held notice didn't show once the notch closed")
        #expect(!vm.noMicrophoneNoticeHeld)
        // On a closed notch it shows at once.
        #expect(!NotchViewModel.noMicrophoneNoticeWaits(isExpanded: false) && NotchViewModel.noMicrophoneNoticeWaits(isExpanded: true))
    }

    /// On a closed notch "No microphone" replaced a pop-up you could click (an agent that needs you, an update) before
    /// you had a chance to. It now waits for that pop-up to go, then shows.
    @Test @MainActor func noMicrophoneNeverReplacesAPopUpYouCanClick() async {
        let vm = NotchViewModel(hasDynamicIsland: false, isolatedForTests: true)
        vm.voice.microphonePresent = { false }
        vm.voice.refreshMicrophone()
        let clickable = Transient.toast(symbol: "arrow.down.circle.fill", text: "Update ready", tint: .blue)
        #expect(vm.show(clickable, for: 60, action: {}))
        vm.voice.start()
        #expect(vm.transient == clickable, "the clickable pop-up was replaced")
        #expect(vm.noMicrophoneNoticeHeld)
        vm.dismissTransient()
        let shown = await waitUntil {
            if case .toast(_, let text, _) = vm.transient { return text == NotchViewModel.noMicrophoneToast }
            return false
        }
        #expect(shown, "the held notice didn't show once the pop-up went")
        #expect(NotchViewModel.noMicrophoneNoticeWaits(isExpanded: false, clickablePopUpShowing: true))
    }
}
