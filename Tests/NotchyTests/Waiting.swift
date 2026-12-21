import Foundation
import Testing
@testable import NotchIsland

// Waiting in tests. A test never sleeps for a fixed time or bets on how fast the machine is: it waits for the condition
// it needs. GitHub's macOS runners are slow and can freeze the whole test process for seconds, and hundreds of tests
// share the main actor, so the patience is generous on purpose. It only runs out when something is actually broken; a
// passing test returns as soon as its condition holds. Patience is counted in checks, not on the clock, so time the
// process spends frozen doesn't use it up; a hard limit of five times as long on the clock still ends a broken test.

/// How long any wait in the tests gives up after, in seconds of the test actually running.
let testPatience: TimeInterval = 60

/// Counts the checks a wait has left: one per `step` seconds of `timeout`, and none once five times `timeout` has passed.
struct Patience {
    private var checks: Int
    private let giveUp: Date
    init(_ timeout: TimeInterval, step: TimeInterval) {
        checks = Int(timeout / step)
        giveUp = Date().addingTimeInterval(timeout * 5)
    }
    mutating func spend() -> Bool {
        checks -= 1
        return checks >= 0 && Date() < giveUp
    }
}

/// About 10 ms between checks. Not `Task.sleep`: in a cancelled task that returns at once, and the checks would then
/// run out in a moment instead of waiting.
func pause(_ seconds: TimeInterval = 0.01) async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { cont.resume() }
    }
}

/// Waits until `condition` holds and returns whether it did.
@MainActor @discardableResult
func waitUntil(timeout: TimeInterval = testPatience, _ condition: @MainActor () -> Bool) async -> Bool {
    var patience = Patience(timeout, step: 0.01)
    while !condition() {
        guard patience.spend() else { return false }
        await pause()
    }
    return true
}

/// The same, for a condition that doesn't need the main actor. The main actor is shared by hundreds of tests and can be
/// busy for many seconds on a loaded runner, so a test racing a real time limit in the app (such as a fake `t3` that
/// must be released before the app gives up on it) shouldn't queue for it.
@discardableResult
func waitOffMain(timeout: TimeInterval = testPatience, until condition: () -> Bool) async -> Bool {
    var patience = Patience(timeout, step: 0.01)
    while !condition() {
        guard patience.spend() else { return false }
        await pause()
    }
    return true
}

/// Waits for the answer to finish, returning as soon as it has. Says so if it never does, so the expectations after it
/// don't fail with a confusing half-written answer.
@MainActor
func waitUntilIdle(_ s: AssistantService, timeout: TimeInterval = testPatience,
                   sourceLocation: SourceLocation = #_sourceLocation) async {
    let finished = await waitUntil(timeout: timeout) { !s.isStreaming }
    if !finished { Issue.record("The answer never finished", sourceLocation: sourceLocation) }
}

/// Returns once everything the main queue had due within `seconds` has run. The main queue runs `asyncAfter` blocks in
/// deadline order, so after a block scheduled for later has run, anything due earlier (a timer that must not fire, a
/// second delivery that must not happen) has had its chance: no guessing how long a busy runner takes.
func drainMainQueue(after seconds: TimeInterval) async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { cont.resume() }
    }
}

/// Blocks a background thread until `condition` holds (or the patience runs out) and returns whether it did. For fakes
/// that run off the main actor, such as a detection closure waiting for the test to let it finish.
func block(until condition: () -> Bool, timeout: TimeInterval = testPatience) -> Bool {
    var patience = Patience(timeout, step: 0.005)
    while !condition() {
        guard patience.spend() else { return false }
        usleep(5_000)
    }
    return true
}
