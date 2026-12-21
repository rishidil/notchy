import Foundation
import Testing
@testable import NotchIsland

extension ClaudeCredentialResolver {
    /// No saved key, no environment key, no `ant` sign-in, and never the real Keychain.
    static let noKeys = ClaudeCredentialResolver(keychainKey: { nil }, environment: { [:] }, antToken: { nil })
}

/// A slow Keychain (locked, securityd busy, iCloud Keychain syncing) must never freeze the notch: every read of it runs
/// off the main thread, and the result is published afterwards. The Keychain here is a stand-in that holds its next read
/// until the test lets go, so nothing depends on timing.
@Suite("Keychain off the main thread", .serialized)
struct KeychainOffMainTests {
    /// Holds its next read until `release()`, and records whether any read ran on the main thread.
    final class GatedKeychain: @unchecked Sendable {
        private let lock = NSLock()
        private let gate = DispatchSemaphore(value: 0)
        private var value: String?
        private var holdNext = true
        private var holding = false
        private var mainThreadReads = 0
        private var reads = 0

        init(_ value: String?) { self.value = value }

        var isHolding: Bool { lock.withLock { holding } }
        var readsOnMainThread: Int { lock.withLock { mainThreadReads } }
        var readCount: Int { lock.withLock { reads } }
        func set(_ v: String?) { lock.withLock { value = v } }
        func release() { gate.signal() }

        func read() -> String? {
            lock.lock()
            reads += 1
            if Thread.isMainThread { mainThreadReads += 1 }
            let current = value
            guard holdNext else { lock.unlock(); return current }
            holdNext = false
            holding = true
            lock.unlock()
            // Bounded, so a read that wrongly ran on the main thread fails the test instead of hanging it.
            _ = gate.wait(timeout: .now() + testPatience)
            lock.withLock { holding = false }
            return current
        }
    }

    private func defaults(_ suite: String) -> UserDefaults {
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        d.set(false, forKey: "claudeCodeEnabled") // nothing else to look for
        return d
    }

    @Test(.timeLimit(.minutes(10))) func aSlowKeychainNeverBlocksTheMainThread() async {
        let suite = "test.keychainOffMain.assistant"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let keychain = GatedKeychain("sk-ant-saved")
        // Creating the service starts its first check, which reaches the Keychain and is held there.
        let s = await MainActor.run {
            AssistantService(agents: AgentsService(), detectClaudeCode: { _ in .notInstalled }, defaults: defaults(suite),
                             resolver: ClaudeCredentialResolver(keychainKey: { keychain.read() }, environment: { [:] }, antToken: { nil }))
        }
        #expect(await waitOffMain { keychain.isHolding }, "the check never reached the keychain")

        // While the Keychain is stuck, the main thread still runs other work and nothing has been published yet.
        let responsive = await MainActor.run { () -> Bool in
            #expect(!s.hasSavedKey)
            #expect(s.credentialSource == nil)
            return true
        }
        #expect(responsive)
        #expect(keychain.isHolding, "the main actor only answered once the keychain let go")

        // The Keychain answers: the result arrives afterwards, on the main thread.
        keychain.release()
        #expect(await waitUntil { s.hasSavedKey && s.credentialSource == .keychain }, "the saved key never showed up")
        #expect(await MainActor.run { s.available.contains(.claudeAPI) })
        #expect(keychain.readsOnMainThread == 0, "the Keychain was read on the main thread")
        #expect(keychain.readCount == 1, "one check should read the Keychain once")
    }

    // A check that read the Keychain before the key changed is dropped: see `AvailabilityOrderTests`.

    @Test(.timeLimit(.minutes(10))) func aSlowKeychainNeverBlocksTheMainThreadWhileCheckingTheT3Connection() async {
        let keychain = GatedKeychain("session")
        let agents = await MainActor.run { () -> AgentsService in
            let a = AgentsService()
            #expect(!a.remoteConnected, "starts unknown instead of reading the Keychain while the app launches")
            a.remoteSessionSaved = { keychain.read() != nil }
            a.refreshRemoteConnected()
            return a
        }
        #expect(await waitOffMain { keychain.isHolding }, "the connection check never reached the keychain")
        #expect(await MainActor.run { !agents.remoteConnected })
        #expect(keychain.isHolding, "the main actor only answered once the keychain let go")

        keychain.release()
        #expect(await waitUntil { agents.remoteConnected }, "the saved T3 Code token never showed up")
        #expect(keychain.readsOnMainThread == 0, "the Keychain was read on the main thread")
    }
}
