import Foundation
import Testing
@testable import NotchIsland

/// Opening the AI tab checks which AI is ready in the background, and those checks can finish in any order. Only the
/// newest may publish: an older check that read the key before it was removed must not bring it back.
@Suite("AI availability order", .serialized)
struct AvailabilityOrderTests {
    /// A keychain whose next read holds until released, returning what it read when it started.
    private final class SlowKeychain: @unchecked Sendable {
        private let lock = NSLock()
        private let gate = DispatchSemaphore(value: 0)
        private var key: String?
        private var holdNext = false
        private var heldThread: Thread?
        private var heldKey: String?
        private(set) var isHolding = false

        func set(_ key: String?, holdNext: Bool = false) {
            lock.lock(); self.key = key; self.holdNext = holdNext; lock.unlock()
        }

        func read() -> String? {
            lock.lock()
            if holdNext {
                holdNext = false
                heldThread = Thread.current
                heldKey = key
                isHolding = true
                let held = key
                lock.unlock()
                gate.wait()
                return held
            }
            // The held check reads the key again (for "saved key"): it still sees what it saw when it started.
            let value = Thread.current == heldThread ? heldKey : key
            lock.unlock()
            return value
        }

        func release() { gate.signal() }
    }

    /// Waits (off the main actor, so the checks can publish) until `done` holds or `seconds` pass.
    private func wait(_ seconds: Double, until done: @escaping @MainActor () -> Bool = { false }) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await MainActor.run(body: done) { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @Test func removingTheKeyIsNotUndoneByAnOlderCheck() async {
        let suite = "test.availabilityOrder"
        let keychain = SlowKeychain()
        let s = await MainActor.run {
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            defaults.set(false, forKey: "claudeCodeEnabled") // nothing else to look for
            let s = AssistantService(agents: AgentsService(), detectClaudeCode: { _ in .notInstalled }, defaults: defaults)
            s.resolver = ClaudeCredentialResolver(keychainKey: { keychain.read() }, environment: { [:] }, antToken: { nil })
            return s
        }
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        // Check A: the AI tab opens while a key is saved, and the check is slow.
        keychain.set("sk-ant-old", holdNext: true)
        await MainActor.run { s.refreshAvailability() }
        await wait(2) { keychain.isHolding }
        #expect(keychain.isHolding)

        // The key is removed (Settings → Remove deletes it, then checks again): check B finishes first.
        keychain.set(nil)
        await MainActor.run { s.refreshAvailability() }
        await wait(3) { s.statusNotes[.claudeAPI] == "Not connected" && !s.checking }
        #expect(await MainActor.run { s.statusNotes[.claudeAPI] } == "Not connected")

        // Check A finishes late, with what it read before the removal.
        keychain.release()
        await wait(0.6)
        await MainActor.run {
            #expect(!s.hasSavedKey, "an older check brought the removed key back")
            #expect(s.credentialSource == nil)
            #expect(!s.available.contains(.claudeAPI))
            #expect(s.statusNotes[.claudeAPI] == "Not connected")
        }
    }
}
