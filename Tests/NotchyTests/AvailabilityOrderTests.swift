import Foundation
import Testing
@testable import NotchIsland

/// Opening the AI tab checks which AI is ready in the background, and those checks can finish in any order. Only the
/// newest may publish: an older check that read the key before it was removed must not bring it back.
@Suite("AI availability order", .serialized)
struct AvailabilityOrderTests {
    /// A keychain whose next read waits until the test releases it, and then returns what it read when it started.
    /// The checks never depend on timing: the test waits for each step to have happened.
    private final class SlowKeychain: @unchecked Sendable {
        private let lock = NSLock()
        private let gate = DispatchSemaphore(value: 0)
        private var key: String?
        private var holdNext = false
        private var heldThread: Thread?
        private var heldKey: String?
        private var holding = false

        var isHolding: Bool { lock.lock(); defer { lock.unlock() }; return holding }

        func set(_ key: String?, holdNext: Bool = false) {
            lock.lock(); self.key = key; self.holdNext = holdNext; lock.unlock()
        }

        func read() -> String? {
            lock.lock()
            if holdNext {
                holdNext = false
                heldThread = Thread.current
                heldKey = key
                holding = true
                let held = key
                lock.unlock()
                gate.wait()
                return held
            }
            // The held check reads the key once more (for "saved key") and still sees what it saw when it started. Only
            // that one read: a later check can run on the same (reused) thread and must see the key as it is now.
            var value = key
            if Thread.current == heldThread {
                value = heldKey
                heldThread = nil
            }
            lock.unlock()
            return value
        }

        func release() { gate.signal() }
    }

    /// Waits until `done` holds, off the main actor so the checks can publish. The limit is only a backstop against a
    /// hang: on a loaded runner a step can take seconds, and the test waits for it rather than guessing a time.
    @discardableResult
    private func wait(until done: @escaping @MainActor () -> Bool, limit: TimeInterval = 60) async -> Bool {
        let end = Date().addingTimeInterval(limit)
        while Date() < end {
            if await MainActor.run(body: done) { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return await MainActor.run(body: done)
    }

    @Test(.timeLimit(.minutes(3))) func removingTheKeyIsNotUndoneByAnOlderCheck() async {
        let suite = "test.availabilityOrder"
        let keychain = SlowKeychain()
        let (s, startup) = await MainActor.run {
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            defaults.set(false, forKey: "claudeCodeEnabled") // nothing else to look for
            let s = AssistantService(agents: AgentsService(), detectClaudeCode: { _ in .notInstalled }, defaults: defaults)
            s.resolver = ClaudeCredentialResolver(keychainKey: { keychain.read() }, environment: { [:] }, antToken: { nil })
            return (s, s.availabilityChecksFinished)
        }
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        // The service's own check at launch (made before the fake keychain went in) runs too: count it as started.
        let launchChecks = 1 - startup

        // Check A: the AI tab opens while a key is saved, and the check is slow: held inside its keychain read.
        keychain.set("sk-ant-old", holdNext: true)
        await MainActor.run { s.refreshAvailability() }
        #expect(await wait(until: { keychain.isHolding }), "the first check never reached the keychain")

        // The key is removed (Settings → Remove deletes it, then checks again): check B comes back while A is held.
        keychain.set(nil)
        await MainActor.run { s.refreshAvailability() }
        // A is held, so only the launch check and B can come back: once they have, B has published.
        #expect(await wait(until: { s.availabilityChecksFinished >= launchChecks + 1 }), "the second check never came back")
        #expect(await MainActor.run { s.statusNotes[.claudeAPI] } == "Not connected")

        // Check A comes back last, with what it read before the removal. Wait until every check has come back.
        keychain.release()
        #expect(await wait(until: { s.availabilityChecksFinished >= launchChecks + 2 }), "a check never came back")
        await MainActor.run {
            #expect(!s.hasSavedKey, "an older check brought the removed key back")
            #expect(s.credentialSource == nil)
            #expect(!s.available.contains(.claudeAPI))
            #expect(s.statusNotes[.claudeAPI] == "Not connected")
        }
    }

    /// Settings → Remove: a check that read the key just before must not publish it after Remove (CodeRabbit r4998027024).
    /// The Keychain is a stand-in; the deletion is held so the old check lands before the refresh that follows it.
    @Test(.timeLimit(.minutes(3))) func removingTheKeyIsNotUndoneByACheckThatReadItJustBefore() async {
        let suite = "test.availabilityOrder.remove"
        let keychain = SlowKeychain()
        let deletion = DispatchSemaphore(value: 0)
        let (s, startup) = await MainActor.run {
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            defaults.set(false, forKey: "claudeCodeEnabled")
            let s = AssistantService(agents: AgentsService(), detectClaudeCode: { _ in .notInstalled }, defaults: defaults)
            s.resolver = ClaudeCredentialResolver(keychainKey: { keychain.read() }, environment: { [:] }, antToken: { nil })
            s.keyStore = .init(write: { keychain.set($0) }, delete: { deletion.wait(); keychain.set(nil) })
            return (s, s.availabilityChecksFinished)
        }
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let launchChecks = 1 - startup

        // A check reads the saved key and is held there.
        keychain.set("sk-ant-old", holdNext: true)
        await MainActor.run { s.refreshAvailability() }
        #expect(await wait(until: { keychain.isHolding }), "the check never reached the keychain")

        // Remove is clicked; its deletion (on its own queue) hasn't finished yet when the old check comes back.
        await MainActor.run { s.removeKey() }
        keychain.release()
        #expect(await wait(until: { s.availabilityChecksFinished >= launchChecks + 1 }), "the check never came back")
        await MainActor.run {
            #expect(!s.hasSavedKey, "a check that read the key before Remove brought it back")
            #expect(s.credentialSource == nil)
        }

        // The deletion finishes and the refresh after it publishes: still no key.
        deletion.signal()
        #expect(await wait(until: { s.availabilityChecksFinished >= launchChecks + 2 }), "the refresh never came back")
        await MainActor.run {
            #expect(!s.hasSavedKey)
            #expect(s.statusNotes[.claudeAPI] == "Not connected")
        }
    }
}
