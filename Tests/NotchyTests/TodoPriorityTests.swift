import Foundation
import Testing
@testable import NotchIsland

@Suite("To-do priorities", .serialized)
struct TodoPriorityTests {
    @Test func oldSavedTodosLoadUnchanged() throws {
        // Saved by a version before priorities: no "priority" key at all.
        let d = throwawayDefaults()
        let id = UUID()
        let json = """
        [{"id":"\(id.uuidString)","title":"Water the plants","done":false,"created":0},
         {"id":"\(UUID().uuidString)","title":"Old and done","done":true,"created":0}]
        """
        d.set(Data(json.utf8), forKey: "todoItems")
        let store = TodoStore(defaults: d)
        #expect(store.items.map(\.title) == ["Water the plants", "Old and done"])
        #expect(store.items.allSatisfy { $0.priority == .none })
        #expect(store.items.first?.id == id)
        #expect(store.items.map(\.done) == [false, true])
    }

    @Test func priorityIsSavedAndLoaded() {
        let d = throwawayDefaults()
        let a = TodoStore(defaults: d)
        a.add("Plain")
        a.add("Urgent", priority: .high)
        let b = TodoStore(defaults: d)
        #expect(b.items.map(\.title) == ["Urgent", "Plain"])
        #expect(b.items.first?.priority == .high)
    }

    @Test func unknownPriorityBecomesNoneInsteadOfLosingTheList() {
        let d = throwawayDefaults()
        let json = """
        [{"id":"\(UUID().uuidString)","title":"From the future","done":false,"created":0,"priority":"urgent-ish"},
         {"id":"\(UUID().uuidString)","title":"Odd type","done":false,"created":0,"priority":7}]
        """
        d.set(Data(json.utf8), forKey: "todoItems")
        let store = TodoStore(defaults: d)
        #expect(store.items.count == 2)
        #expect(store.items.allSatisfy { $0.priority == .none })
    }

    @Test func sortsByPriorityThenExistingOrder() {
        let store = TodoStore(defaults: throwawayDefaults())
        store.add("plain 1")
        store.add("low", priority: .low)
        store.add("plain 2")
        store.add("high 1", priority: .high)
        store.add("medium", priority: .medium)
        store.add("high 2", priority: .high)
        // New items go to the top of their own group.
        #expect(store.items.map(\.title) == ["high 2", "high 1", "medium", "low", "plain 2", "plain 1"])
    }

    @Test func changingPriorityMovesTheItemAndKeepsTiesStable() throws {
        let store = TodoStore(defaults: throwawayDefaults())
        store.add("c")
        store.add("b")
        store.add("a")
        let c = try #require(store.items.last)
        store.setPriority(.medium, for: c)
        #expect(store.items.map(\.title) == ["c", "a", "b"])
        // Clearing it again doesn't shuffle anything: ties keep the order they already have.
        store.setPriority(.none, for: store.items[0])
        #expect(store.items.map(\.title) == ["c", "a", "b"])
    }

    @Test func doneItemsSinkBelowOpenOnesWhateverTheirPriority() throws {
        let store = TodoStore(defaults: throwawayDefaults())
        store.add("low", priority: .low)
        store.add("high", priority: .high)
        store.toggle(try #require(store.items.first))
        #expect(store.items.map(\.title) == ["low", "high"])
        #expect(store.items.map(\.done) == [false, true])
        store.toggle(try #require(store.items.last))
        #expect(store.items.map(\.title) == ["high", "low"])
    }

    @Test func staleCopiesStillToggleAndChangePriority() throws {
        let store = TodoStore(defaults: throwawayDefaults())
        store.add("a")
        let stale = try #require(store.items.first)
        store.setPriority(.high, for: stale)
        store.toggle(stale) // `stale` no longer equals the stored item; the id still matches
        #expect(store.items.first?.done == true)
        #expect(store.items.first?.priority == .high)
    }

    @Test func clickingTheFlagCyclesThroughEveryLevel() {
        var p = TodoStore.Priority.none
        var seen: [TodoStore.Priority] = []
        for _ in 0..<4 { p = p.next; seen.append(p) }
        #expect(seen == [.low, .medium, .high, .none])
    }

    @Test func emptyTitleAddsNothing() {
        let store = TodoStore(defaults: throwawayDefaults())
        #expect(store.add("   ", priority: .high) == nil)
        #expect(store.items.isEmpty)
    }
}

@Suite("To-do priority AI tool", .serialized)
@MainActor
struct TodoPriorityActionTests {
    @Test(arguments: [
        (["text": "Pay rent", "priority": "high"] as [String: Any], nil as String?),
        (["text": "Pay rent", "priority": "Medium"], nil),
        (["text": "Pay rent", "priority": " low "], nil),
        (["text": "Pay rent"], nil),
        (["text": "Pay rent", "priority": "urgent"], "one of: high, medium, low"),
        (["text": "Pay rent", "priority": "none"], "one of"),
        (["text": "Pay rent", "priority": ""], "one of"),
        (["text": "Pay rent", "priority": 3], "must be text"),
        (["text": "Pay rent", "priority": "high; drop table"], "one of"),
    ])
    func validation(args: [String: Any], problem: String?) {
        let result = ActionTools.validate("add_todo", args)
        if let problem { #expect(result?.contains(problem) == true, "\(result ?? "nil")") } else { #expect(result == nil) }
    }

    @Test func everyEngineSchemaOffersOnlyTheThreePriorities() throws {
        let spec = try #require(ActionTools.spec("add_todo"))
        let param = try #require(spec.params.first { $0.name == "priority" })
        #expect(param.optional)
        #expect(param.choices == ["high", "medium", "low"])
        // Claude API (strict JSON schema) and the T3 Code instructions.
        let schema = try #require(spec.jsonSchema()["properties"] as? [String: Any])
        let prop = try #require(schema["priority"] as? [String: Any])
        #expect(prop["enum"] as? [String] == ["high", "medium", "low"])
        #expect(spec.jsonSchema()["required"] as? [String] == ["text"])
        #expect(ActionTools.t3Instructions().contains("add_todo(text, priority?)"))
        // Apple's on-device model builds its schema from the same spec (checked live in the on-device tests).
        // What is actually sent to the Claude API: the exported tool carries the same enum.
        let exported = try #require(ActionTools.claudeTools().first { $0["name"] as? String == "add_todo" })
        let exportedProps = try #require((exported["input_schema"] as? [String: Any])?["properties"] as? [String: Any])
        #expect((exportedProps["priority"] as? [String: Any])?["enum"] as? [String] == ["high", "medium", "low"])
    }

    @Test func addsWithPriorityAndUndoRemovesIt() {
        let todos = TodoStore(defaults: throwawayDefaults())
        let center = ActionCenter()
        center.services = ActionCenter.Services(timer: TimerService(), todos: todos, calendar: nil, toggles: nil,
                                                weather: nil, brief: { "" })
        var record: ActionRecord?
        center.onRecord = { record = $0 }
        let d = UserDefaults.standard
        let oldA = d.object(forKey: "aiActions"), oldB = d.object(forKey: "aiAskBeforeActing")
        d.set(true, forKey: "aiActions"); d.set(false, forKey: "aiAskBeforeActing")
        defer { d.set(oldA, forKey: "aiActions"); d.set(oldB, forKey: "aiAskBeforeActing") }
        todos.add("Older")
        let reply = center.handle("add_todo", ["text": "Pay rent", "priority": "high"])
        #expect(reply.hasPrefix("Done"))
        #expect(todos.items.first?.title == "Pay rent")
        #expect(todos.items.first?.priority == .high)
        #expect(center.handle("get_todos", [:]).contains("Pay rent (high priority)"))
        if let record { center.undo(record) }
        #expect(todos.items.map(\.title) == ["Older"])
        // A bad priority is refused and nothing is added.
        #expect(center.handle("add_todo", ["text": "Nope", "priority": "urgent"]).hasPrefix("Error"))
        #expect(todos.items.count == 1)
    }

    /// Touchscreen report: "no priority?". The flag only appeared on hover, and a finger can't hover.
    @Test func aToDosPriorityCanBeSetWithoutHovering() {
        for p in TodoStore.Priority.allCases {
            // Every open to-do shows its flag, whatever its priority, with no hover at all.
            #expect(TodoRow.showsFlag(priority: p, done: false), "open to-do with \(p) has no flag")
            // Done to-dos keep a flag only to show a priority they had.
            #expect(TodoRow.showsFlag(priority: p, done: true) == (p != .none))
        }
        // Brighter = more important, and every level looks different, including "none" (faint but visible).
        let levels: [TodoStore.Priority] = [.none, .low, .medium, .high]
        let opacities = levels.map(TodoRow.flagOpacity)
        #expect(opacities == opacities.sorted() && Set(opacities).count == levels.count)
        // "None" is at least hint level (0.35), so the flag is easy to spot; it used to be 0.3 and hover-only.
        #expect(opacities[0] >= 0.35)
    }

    @Test func aNewToDoCanBeAddedWithAPriorityThatResetsAfterwards() {
        let store = TodoStore(defaults: throwawayDefaults())
        var draft = "Pay rent"
        var priority = TodoStore.Priority.none
        for _ in 0..<3 { priority = priority.next } // three taps on the field's flag
        #expect(priority == .high)
        TodoTab.submit(&draft, priority: &priority, to: store)
        #expect(store.items.first?.title == "Pay rent")
        #expect(store.items.first?.priority == .high)
        #expect(draft.isEmpty && priority == .none)

        // A blank field adds nothing and is cleared, but keeps the chosen priority for the to-do still to be typed.
        var empty = "   "
        priority = .medium
        TodoTab.submit(&empty, priority: &priority, to: store)
        #expect(store.items.count == 1 && priority == .medium)
        #expect(empty.isEmpty)
    }
}
