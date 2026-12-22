import Foundation
import Testing
@testable import NotchIsland

@Suite("Home shortcut button")
struct HomeShortcutTests {
    @Test func defaultsToAskAI() {
        let d = UserDefaults(suiteName: "HomeShortcutTests-\(UUID())")!
        #expect(HomeShortcut.load(d) == .askAI)
        d.set("rm -rf", forKey: HomeShortcut.defaultsKey) // garbage falls back to the default
        #expect(HomeShortcut.load(d) == .askAI)
        d.set("newTodo", forKey: HomeShortcut.defaultsKey)
        #expect(HomeShortcut.load(d) == .newTodo)
    }

    @Test func showsOnlyWhenItsTabIsOn() {
        let all = Set(NotchTab.allCases)
        for s in HomeShortcut.allCases where s != .off { #expect(s.isAvailable(enabledTabs: all)) }
        #expect(!HomeShortcut.off.isAvailable(enabledTabs: all))
        #expect(!HomeShortcut.askAI.isAvailable(enabledTabs: [.home, .todo]))
        #expect(!HomeShortcut.talk.isAvailable(enabledTabs: [.home]))
        #expect(HomeShortcut.newTodo.isAvailable(enabledTabs: [.home, .todo]))
        #expect(HomeShortcut.focusTimer.isAvailable(enabledTabs: [.home, .timer]))
    }

    @Test func labelsAreShortAndColoredByTheirTab() {
        for s in HomeShortcut.allCases {
            #expect(s.title.count <= 12) // fits beside the toggles
            #expect(!s.menuTitle.isEmpty)
            if let tab = s.tab { #expect(s.tint == tab.tint) }
        }
        #expect(HomeShortcut.askAI.tint == .claude)
    }

    @Test func focusNeverReplacesARunningTimer() {
        #expect(HomeShortcut.startsNewFocus(timerActive: false))
        #expect(!HomeShortcut.startsNewFocus(timerActive: true))
    }

    @Test func aWaitingTalkPressExpires() {
        #expect(HomeShortcut.pendingTalkStillWanted(sameOpen: true, onAITab: true, waited: 1))
        #expect(!HomeShortcut.pendingTalkStillWanted(sameOpen: false, onAITab: true, waited: 1)) // closed and reopened
        #expect(!HomeShortcut.pendingTalkStillWanted(sameOpen: true, onAITab: false, waited: 1)) // moved to another tab
        #expect(!HomeShortcut.pendingTalkStillWanted(sameOpen: true, onAITab: true, waited: 8)) // too late
    }
}

@Suite("Voice finishing")
struct VoiceFinishTests {
    @Test @MainActor func finishingTwiceSendsOnce() async throws {
        // The Home button, the hotkey release and the time limit can all finish the same recording.
        let voice = VoiceService()
        var sent: [String] = []
        voice.onTranscript = { sent.append($0) }
        voice.applyDemo("What's on today")
        voice.finish()
        voice.finish()
        #expect(await waitUntil { !sent.isEmpty })
        await drainMainQueue(after: 0.5) // a second delivery would have been due by now
        #expect(sent == ["What's on today"])
        #expect(!voice.isListening)
    }
}
