import AppKit
import EventKit

// Things the AI can do in Notchy (timers, to-dos, calendar events, toggles) and look up (agenda, to-dos, weather,
// the daily brief). One list of tools serves every engine: Apple's model gets them as Foundation Models tools, the
// Claude API as client tools, and Claude via T3 Code as `NOTCHY_ACTION:` lines in its reply.
//
// By default actions run straight away (with Undo); "Ask before acting" in Settings turns them into proposals the
// user confirms. Read-only tools never need confirming.

struct ActionParam {
    enum Kind { case integer, string, boolean }
    let name: String
    let kind: Kind
    let description: String
    var optional = false
    /// For text that must be one of a fixed set of words (an enum). Checked again in `ActionTools.validate`.
    var choices: [String]?
}

struct ActionSpec {
    let name: String
    let description: String
    let params: [ActionParam]
    /// Looks something up instead of changing anything.
    var readOnly = false

    func jsonSchema() -> [String: Any] {
        var props: [String: Any] = [:]
        for p in params {
            let type = switch p.kind { case .integer: "integer"; case .string: "string"; case .boolean: "boolean" }
            var prop: [String: Any] = ["type": type, "description": p.description]
            if let choices = p.choices { prop["enum"] = choices }
            props[p.name] = prop
        }
        return ["type": "object", "properties": props, "required": params.filter { !$0.optional }.map(\.name),
                "additionalProperties": false]
    }
}

/// A record of one action in the chat (shown as a small card with Confirm/Undo).
struct ActionRecord: Identifiable, Equatable {
    enum State: Equatable { case proposed, done, undone, cancelled, failed(String) }
    let id = UUID()
    var summary: String
    var state: State
    var canUndo = false
    /// Extra line under the card, e.g. why Undo didn't work.
    var note: String?
}

enum ActionTools {
    static let specs: [ActionSpec] = [
        ActionSpec(name: "start_timer", description: "Start a countdown timer in the notch.", params: [
            ActionParam(name: "minutes", kind: .integer, description: "Timer length in minutes (1-600)"),
        ]),
        ActionSpec(name: "start_pomodoro", description: "Start a Pomodoro focus session.", params: []),
        ActionSpec(name: "stop_timer", description: "Stop the running timer or Pomodoro.", params: []),
        ActionSpec(name: "add_todo", description: "Add an item to the user's to-do list.", params: [
            ActionParam(name: "text", kind: .string, description: "The to-do, e.g. Buy milk"),
            ActionParam(name: "priority", kind: .string, description: "How important it is. Leave out unless the user said so.",
                        optional: true, choices: TodoStore.Priority.aiChoices),
        ]),
        ActionSpec(name: "complete_todo", description: "Mark a to-do as done.", params: [
            ActionParam(name: "text", kind: .string, description: "Words from the to-do to complete"),
        ]),
        ActionSpec(name: "create_event", description: "Add an event to the user's calendar.", params: [
            ActionParam(name: "title", kind: .string, description: "Event title"),
            ActionParam(name: "start", kind: .string, description: "Local start time as YYYY-MM-DD HH:mm"),
            ActionParam(name: "minutes", kind: .integer, description: "Length in minutes (default 30)", optional: true),
        ]),
        ActionSpec(name: "set_dark_mode", description: "Turn Dark Mode on or off.", params: [
            ActionParam(name: "on", kind: .boolean, description: "true for dark, false for light"),
        ]),
        ActionSpec(name: "set_keep_awake", description: "Keep the Mac awake, or stop keeping it awake.", params: [
            ActionParam(name: "on", kind: .boolean, description: "true to keep awake"),
            ActionParam(name: "minutes", kind: .integer, description: "How long, in minutes (omit for indefinitely)", optional: true),
        ]),
        ActionSpec(name: "get_agenda", description: "List the user's calendar events for today or tomorrow.", params: [
            ActionParam(name: "day", kind: .string, description: "today or tomorrow"),
        ], readOnly: true),
        ActionSpec(name: "get_todos", description: "List the user's open to-dos.", params: [], readOnly: true),
        ActionSpec(name: "get_weather", description: "Current weather and today's forecast.", params: [], readOnly: true),
        ActionSpec(name: "get_daily_brief", description: "The user's daily brief: meetings, weather, to-dos, agents, missed notifications.",
                   params: [], readOnly: true),
    ]

    static func spec(_ name: String) -> ActionSpec? { specs.first { $0.name == name } }

    /// Words that suggest a question is about something Notchy can do or look up. Used to decide whether the small
    /// on-device model gets the tools (Claude always gets them; it handles large tool lists well).
    static let toolWords = ["timer", "remind", "minute", "hour", "pomodoro", "focus", "to-do", "todo", "to do", "list",
                            "task", "calendar", "meeting", "event", "schedule", "agenda", "appointment", "tomorrow", "today",
                            "dark mode", "light mode", "dark", "awake", "sleep", "weather", "rain", "forecast", "brief",
                            "check off", "done with", "add ", "stop", "cancel"]

    static func mightNeedTools(_ question: String) -> Bool {
        let q = question.lowercased()
        return toolWords.contains { q.contains($0) }
    }

    /// Claude API client tool definitions (strict schemas, so inputs always match).
    static func claudeTools() -> [[String: Any]] {
        specs.map { ["name": $0.name, "description": $0.description, "input_schema": $0.jsonSchema(), "strict": true] }
    }

    /// Extra instructions so the model knows what "now" is and how to use the tools.
    static func instructions(now: Date = Date()) -> String {
        return "You can act in Notchy with tools (timers, to-dos, calendar events, Dark Mode, Keep Awake) and look up the user's agenda, to-dos, weather and daily brief. Use a tool when the user asks you to do or check one of those; otherwise just answer. After acting, confirm in one short sentence. Now is \(nowString(now))."
    }

    /// "Tuesday 2026-12-08 14:30", the local time models need to resolve "tomorrow at 3".
    static func nowString(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        return f.string(from: now)
    }

    /// Validates and normalizes tool arguments. Returns an error message for bad input (never trust model output).
    static func validate(_ name: String, _ args: [String: Any]) -> String? {
        guard let spec = spec(name) else { return "Unknown tool \(name)." }
        for p in spec.params {
            guard let value = args[p.name], !(value is NSNull) else {
                if p.optional { continue }
                return "Missing \(p.name)."
            }
            // Wrong types are rejected, never replaced with a default.
            switch p.kind {
            case .integer: if intArg(value) == nil { return "\(p.name) must be a whole number." }
            case .boolean: if boolArg(value) == nil { return "\(p.name) must be true or false." }
            case .string:
                guard let text = value as? String else { return "\(p.name) must be text." }
                if let choices = p.choices, !choices.contains(text.trimmingCharacters(in: .whitespaces).lowercased()) {
                    return "\(p.name) must be one of: \(choices.joined(separator: ", "))."
                }
            }
        }
        switch name {
        case "start_timer":
            guard let m = intArg(args["minutes"]), (1...600).contains(m) else { return "minutes must be between 1 and 600." }
        case "add_todo", "complete_todo":
            guard let t = args["text"] as? String, !t.trimmingCharacters(in: .whitespaces).isEmpty, t.count <= 300 else {
                return "text must be 1-300 characters."
            }
        case "create_event":
            guard let t = args["title"] as? String, !t.isEmpty, t.count <= 200 else { return "title must be 1-200 characters." }
            guard parseDate(args["start"] as? String) != nil else { return "start must be YYYY-MM-DD HH:mm." }
            if let m = args["minutes"].flatMap(intArg), !(5...1440).contains(m) { return "minutes must be 5-1440." }
        case "set_keep_awake":
            if let m = args["minutes"].flatMap(intArg), !(1...1440).contains(m) { return "minutes must be 1-1440." }
        case "get_agenda":
            if let d = args["day"] as? String, !["today", "tomorrow"].contains(d.lowercased()) { return "day must be today or tomorrow." }
        default: break
        }
        return nil
    }

    static func intArg(_ v: Any?) -> Int? {
        if let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return nil } // true/false isn't a number
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(exactly: d) } // rejects 12.5 and out-of-range values (no trap)
        if let s = v as? String { return Int(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    static func boolArg(_ v: Any?) -> Bool? {
        if let n = v as? NSNumber { return CFGetTypeID(n) == CFBooleanGetTypeID() ? n.boolValue : nil }
        return v as? Bool
    }

    static func parseDate(_ s: String?) -> Date? {
        guard let s = s?.trimmingCharacters(in: .whitespaces) else { return nil }
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    // MARK: T3 Code (no client tools): actions as reply lines

    static let t3Marker = "NOTCHY_ACTION:"

    static func t3Instructions() -> String {
        let list = specs.filter { !$0.readOnly }.map { s in
            "\(s.name)(\(s.params.map { $0.name + ($0.optional ? "?" : "") }.joined(separator: ", ")))"
        }.joined(separator: "; ")
        return "If the user asks Notchy to do something on their Mac that one of these covers, put one line per action at the end of your reply, exactly like \(t3Marker) {\"name\":\"start_timer\",\"minutes\":10}. Available: \(list). Dates are local YYYY-MM-DD HH:mm."
    }

    /// Splits `NOTCHY_ACTION:` lines out of a T3 Code reply. Returns the visible text and the actions found.
    static func extractT3Actions(_ text: String) -> (text: String, actions: [(String, [String: Any])]) {
        var kept: [Substring] = []
        var actions: [(String, [String: Any])] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            if trimmed.hasPrefix(t3Marker) {
                let json = trimmed.dropFirst(t3Marker.count).trimmingCharacters(in: .whitespaces)
                if let obj = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
                   let name = obj["name"] as? String, actions.count < 5 {
                    var args = obj
                    args.removeValue(forKey: "name")
                    actions.append((name, args))
                }
                continue
            }
            kept.append(line)
        }
        return (kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), actions)
    }
}

/// Runs actions against Notchy's services. Main thread only.
@MainActor
final class ActionCenter {
    struct Services {
        var timer: TimerService
        var todos: TodoStore
        var calendar: CalendarService?
        var toggles: SystemToggles?
        var weather: WeatherService?
        var brief: () -> String
    }

    /// What running an action produced. `undo` returns nil when it worked, or why it didn't.
    enum Outcome {
        case done(String, undo: (() -> String?)?)
        case failed(String)
    }

    struct Plan {
        let summary: String
        let run: () -> Outcome
    }

    /// Where the "AI actions" and "ask before acting" settings are read from (tests use their own).
    var defaults = AppDefaults.store
    var actionsEnabled: Bool { defaults.object(forKey: "aiActions") as? Bool ?? true }
    var askFirst: Bool { defaults.bool(forKey: "aiAskBeforeActing") }

    var services: Services?
    /// Set while answering text that came from a link, or while untrusted content is in the chat: every action
    /// needs confirming, whatever the settings say.
    var forceConfirm = false
    /// Called when text that came from outside (to-dos synced from Google Tasks) was just given to the model.
    var onUntrustedText: (() -> Void)?
    /// Called when an action is recorded or changes (the chat shows it).
    var onRecord: ((ActionRecord) -> Void)?
    private var pendingRun: [UUID: () -> Outcome] = [:]
    private var undos: [UUID: () -> String?] = [:]

    /// Handles one tool call and returns the text to give back to the model.
    func handle(_ name: String, _ args: [String: Any]) -> String {
        if let problem = ActionTools.validate(name, args) { return "Error: \(problem)" }
        guard let spec = ActionTools.spec(name), let s = services else { return "Error: Notchy isn't ready." }
        if spec.readOnly { return lookup(name, args, s) }
        guard actionsEnabled else { return "The user has turned off AI actions in Notchy's Settings. Tell them how to do it themselves." }
        guard let plan = plan(name, args, s) else { return "Error: couldn't do that." }
        if askFirst || forceConfirm {
            let record = ActionRecord(summary: plan.summary, state: .proposed)
            pendingRun[record.id] = plan.run
            onRecord?(record)
            return "Proposed to the user: \(plan.summary). It happens when they tap Confirm; tell them that."
        }
        var record = ActionRecord(summary: plan.summary, state: .proposed)
        let reply = apply(plan.run(), to: &record)
        onRecord?(record)
        return reply
    }

    func confirm(_ record: ActionRecord) {
        guard let run = pendingRun.removeValue(forKey: record.id) else { return }
        var r = record
        _ = apply(run(), to: &r)
        onRecord?(r)
    }

    func cancel(_ record: ActionRecord) {
        pendingRun.removeValue(forKey: record.id)
        var r = record
        r.state = .cancelled
        onRecord?(r)
    }

    /// Undoes an action. If that fails (e.g. the calendar refused), the card says why and Undo stays available.
    func undo(_ record: ActionRecord) {
        guard let undo = undos[record.id] else { return }
        var r = record
        if let problem = undo() {
            r.note = "Couldn't undo: \(problem)"
        } else {
            undos.removeValue(forKey: record.id)
            r.state = .undone
            r.canUndo = false
            r.note = nil
        }
        onRecord?(r)
    }

    func reset() {
        pendingRun = [:]
        undos = [:]
        forceConfirm = false
    }

    /// Records an outcome on a card and returns the text for the model (errors are marked so the model knows).
    private func apply(_ outcome: Outcome, to record: inout ActionRecord) -> String {
        switch outcome {
        case .done(let result, let undo):
            record.summary = result
            record.state = .done
            record.canUndo = undo != nil
            if let undo { undos[record.id] = undo }
            return "Done: \(result)."
        case .failed(let why):
            record.state = .failed(why)
            return "Error: \(why)"
        }
    }

    // MARK: Plans

    private func plan(_ name: String, _ args: [String: Any], _ s: Services) -> Plan? {
        switch name {
        case "start_timer":
            guard let m = ActionTools.intArg(args["minutes"]) else { return nil }
            return Plan(summary: "Start a \(m)-minute timer") {
                s.timer.start(seconds: Double(m) * 60)
                let session = s.timer.sessionID
                return .done("Started a \(m)-minute timer", undo: {
                    // Only cancel the timer this action started, not one started since.
                    guard s.timer.sessionID == session, s.timer.isActive else { return "a different timer is running now" }
                    s.timer.cancel()
                    return nil
                })
            }
        case "start_pomodoro":
            return Plan(summary: "Start a Pomodoro") {
                s.timer.startPomodoro()
                let session = s.timer.sessionID
                return .done("Started a Pomodoro", undo: {
                    guard s.timer.sessionID == session, s.timer.isActive else { return "a different timer is running now" }
                    s.timer.cancel()
                    return nil
                })
            }
        case "stop_timer":
            return Plan(summary: "Stop the timer") {
                guard s.timer.isActive else { return .failed("No timer is running.") }
                s.timer.cancel()
                return .done("Stopped the timer", undo: nil)
            }
        case "add_todo":
            let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let priority = TodoStore.Priority(ai: args["priority"]) ?? .none
            let suffix = priority == .none ? "" : " (\(priority.title.lowercased()) priority)"
            return Plan(summary: "Add “\(text)” to your to-dos\(suffix)") {
                guard let added = s.todos.add(text, priority: priority) else { return .failed("Couldn't add the to-do. Try again, or add it in the To-do tab.") }
                return .done("Added “\(text)” to your to-dos\(suffix)", undo: {
                    guard let current = s.todos.items.first(where: { $0.id == added.id }) else { return "it was already removed" }
                    s.todos.delete(current)
                    return nil
                })
            }
        case "complete_todo":
            let words = (args["text"] as? String ?? "").lowercased()
            guard let item = s.todos.items.first(where: { !$0.done && $0.title.lowercased().contains(words) }) else { return nil }
            return Plan(summary: "Check off “\(item.title)”") {
                guard let current = s.todos.items.first(where: { $0.id == item.id }), !current.done else {
                    return .failed("That to-do is already checked off.")
                }
                s.todos.toggle(current)
                return .done("Checked off “\(item.title)”", undo: {
                    guard let now = s.todos.items.first(where: { $0.id == item.id }) else { return "the to-do was removed" }
                    if now.done { s.todos.toggle(now) }
                    return nil
                })
            }
        case "create_event":
            guard let start = ActionTools.parseDate(args["start"] as? String), let calendar = s.calendar else { return nil }
            let title = (args["title"] as? String ?? "Event").trimmingCharacters(in: .whitespacesAndNewlines)
            let minutes = args["minutes"].flatMap(ActionTools.intArg) ?? 30
            let when = start.formatted(date: .abbreviated, time: .shortened)
            return Plan(summary: "Add “\(title)” to your calendar on \(when)") {
                guard let id = calendar.createEvent(title: title, start: start, minutes: minutes) else {
                    return .failed("Couldn't add the event. Check that Notchy has calendar access in Settings → Permissions.")
                }
                return .done("Added “\(title)” on \(when)", undo: {
                    calendar.deleteEvent(id: id) ? nil : "the calendar didn't allow removing it"
                })
            }
        case "set_dark_mode":
            guard let on = ActionTools.boolArg(args["on"]), let toggles = s.toggles else { return nil }
            return Plan(summary: "Turn Dark Mode \(on ? "on" : "off")") {
                let before = toggles.darkMode
                if before != on { toggles.toggleDarkMode() }
                return .done("Turned Dark Mode \(on ? "on" : "off")", undo: before != on ? {
                    if toggles.darkMode == on { toggles.toggleDarkMode() }
                    return nil
                } : nil)
            }
        case "set_keep_awake":
            guard let on = ActionTools.boolArg(args["on"]), let toggles = s.toggles else { return nil }
            // Only an absent `minutes` means indefinitely; a bad value was already rejected by validate.
            let minutes = args["minutes"].flatMap(ActionTools.intArg)
            let length = minutes.map { " for \($0) minutes" } ?? ""
            return Plan(summary: on ? "Keep your Mac awake\(length)" : "Stop keeping your Mac awake") {
                // No minutes means indefinitely (0), as the tool description promises, not Amphetamine's default length.
                if on { toggles.startKeepAwake(minutes: minutes ?? 0) } else { toggles.stopKeepAwake() }
                return .done(on ? "Keeping your Mac awake\(length)" : "Stopped keeping your Mac awake",
                             undo: on ? { toggles.stopKeepAwake(); return nil } : nil)
            }
        default:
            return nil
        }
    }

    // MARK: Lookups

    /// To-dos that came from Google Tasks and calendar events (anyone can send an invite) can hold text someone else wrote.
    /// Once the model has seen it, every action in this chat needs confirming, like text from a link.
    private func noteUntrustedText() {
        forceConfirm = true
        onUntrustedText?()
    }

    private func lookup(_ name: String, _ args: [String: Any], _ s: Services) -> String {
        switch name {
        case "get_agenda":
            let tomorrow = (args["day"] as? String)?.lowercased() == "tomorrow"
            let cal = Calendar.current
            let day = tomorrow ? cal.date(byAdding: .day, value: 1, to: Date())! : Date()
            guard let calendar = s.calendar else { return "Notchy doesn't have calendar access." }
            let events = calendar.agenda.filter { cal.isDate($0.start, inSameDayAs: day) || ($0.isAllDay && cal.isDate($0.start, inSameDayAs: day)) }
            guard !events.isEmpty else {
                return calendar.authorized ? "No events \(tomorrow ? "tomorrow" : "for the rest of today")." : "Notchy doesn't have calendar access."
            }
            // Anyone can put an event in your calendar by sending an invite, so its title is text someone else wrote.
            noteUntrustedText()
            return events.map { e in
                (e.isAllDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened)) + " " + e.title
                    + (e.meetingURL != nil ? " (video call)" : "")
            }.joined(separator: "\n")
        case "get_todos":
            let open = s.todos.items.filter { !$0.done }
            if open.prefix(20).contains(where: \.fromGoogle) { noteUntrustedText() }
            return open.isEmpty ? "No open to-dos." : open.prefix(20).map { "- \($0.title)" + ($0.priority == .none ? "" : " (\($0.priority.rawValue) priority)") }.joined(separator: "\n")
        case "get_weather":
            guard let w = s.weather, let c = w.current else { return "Weather isn't available (is the Weather tab on?)." }
            var text = "\(WeatherService.degrees(c.temperature)), \(WeatherService.describe(code: c.code))"
            if let d = w.days.first {
                text += "; today \(WeatherService.degrees(d.low))–\(WeatherService.degrees(d.high)), \(d.precipitation)% chance of rain"
            }
            return text
        case "get_daily_brief":
            // The brief quotes meeting titles (an invite can carry any text) and synced to-dos: others wrote them.
            noteUntrustedText()
            return s.brief()
        default:
            return "Error: unknown lookup."
        }
    }
}

extension CalendarService {
    /// Adds an event to the default calendar. Returns its identifier, or nil without access.
    func createEvent(title: String, start: Date, minutes: Int) -> String? {
        guard !isDemoMode, authorized, let cal = eventStoreForWriting.defaultCalendarForNewEvents else { return nil }
        let e = EKEvent(eventStore: eventStoreForWriting)
        e.title = title
        e.startDate = start
        e.endDate = start.addingTimeInterval(Double(minutes) * 60)
        e.calendar = cal
        do {
            try eventStoreForWriting.save(e, span: .thisEvent)
            refresh()
            return e.eventIdentifier
        } catch {
            return nil
        }
    }

    /// Removes an event Notchy added. Returns false if the calendar refused (the event is still there).
    @discardableResult
    func deleteEvent(id: String) -> Bool {
        guard !isDemoMode else { return true } // the demo never touches the real calendar
        guard let e = eventStoreForWriting.event(withIdentifier: id) else { return true } // already gone
        do {
            try eventStoreForWriting.remove(e, span: .thisEvent)
            refresh()
            return true
        } catch {
            return false
        }
    }
}
