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
            props[p.name] = ["type": type, "description": p.description]
        }
        return ["type": "object", "properties": props, "required": params.filter { !$0.optional }.map(\.name),
                "additionalProperties": false]
    }
}

/// A record of one action in the chat (shown as a small card with Confirm/Undo).
struct ActionRecord: Identifiable, Equatable {
    enum State: Equatable { case proposed, done, undone, cancelled, failed(String) }
    let id = UUID()
    let summary: String
    var state: State
    var canUndo = false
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
        let f = DateFormatter()
        f.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        return "You can act in Notchy with tools (timers, to-dos, calendar events, Dark Mode, Keep Awake) and look up the user's agenda, to-dos, weather and daily brief. Use a tool when the user asks you to do or check one of those; otherwise just answer. After acting, confirm in one short sentence. Now is \(f.string(from: now))."
    }

    /// Validates and normalizes tool arguments. Returns an error message for bad input (never trust model output).
    static func validate(_ name: String, _ args: [String: Any]) -> String? {
        guard let spec = spec(name) else { return "Unknown tool \(name)." }
        for p in spec.params where !p.optional && args[p.name] == nil { return "Missing \(p.name)." }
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
        if let i = v as? Int { return i }
        if let d = v as? Double, d.rounded() == d { return Int(d) }
        if let s = v as? String { return Int(s.trimmingCharacters(in: .whitespaces)) }
        return nil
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

    static var actionsEnabled: Bool { UserDefaults.standard.object(forKey: "aiActions") as? Bool ?? true }
    static var askFirst: Bool { UserDefaults.standard.bool(forKey: "aiAskBeforeActing") }

    var services: Services?
    /// Set while answering text that came from a link: every action needs confirming, whatever the settings say.
    var forceConfirm = false
    /// Called when an action is recorded or changes (the chat shows it).
    var onRecord: ((ActionRecord) -> Void)?
    private var pendingRun: [UUID: () -> (String, (() -> Void)?)] = [:]
    private var undos: [UUID: () -> Void] = [:]

    /// Handles one tool call and returns the text to give back to the model.
    func handle(_ name: String, _ args: [String: Any]) -> String {
        if let problem = ActionTools.validate(name, args) { return "Error: \(problem)" }
        guard let spec = ActionTools.spec(name), let s = services else { return "Error: Notchy isn't ready." }
        if spec.readOnly { return lookup(name, args, s) }
        guard Self.actionsEnabled else { return "The user has turned off AI actions in Notchy's Settings. Tell them how to do it themselves." }
        guard let plan = plan(name, args, s) else { return "Error: couldn't do that." }
        if Self.askFirst || forceConfirm {
            let record = ActionRecord(summary: plan.summary, state: .proposed)
            pendingRun[record.id] = plan.run
            onRecord?(record)
            return "Proposed to the user: \(plan.summary). It happens when they tap Confirm; tell them that."
        }
        let (result, undo) = plan.run()
        var record = ActionRecord(summary: result, state: .done)
        if let undo { undos[record.id] = undo; record.canUndo = true }
        onRecord?(record)
        return "Done: \(result)."
    }

    func confirm(_ record: ActionRecord) {
        guard let run = pendingRun.removeValue(forKey: record.id) else { return }
        let (result, undo) = run()
        var r = record
        r.state = .done
        if let undo { undos[r.id] = undo; r.canUndo = true }
        _ = result
        onRecord?(r)
    }

    func cancel(_ record: ActionRecord) {
        pendingRun.removeValue(forKey: record.id)
        var r = record
        r.state = .cancelled
        onRecord?(r)
    }

    func undo(_ record: ActionRecord) {
        guard let undo = undos.removeValue(forKey: record.id) else { return }
        undo()
        var r = record
        r.state = .undone
        r.canUndo = false
        onRecord?(r)
    }

    func reset() {
        pendingRun = [:]
        undos = [:]
    }

    // MARK: Plans

    private func plan(_ name: String, _ args: [String: Any], _ s: Services) -> (summary: String, run: () -> (String, (() -> Void)?))? {
        switch name {
        case "start_timer":
            let m = ActionTools.intArg(args["minutes"]) ?? 5
            return ("Start a \(m)-minute timer", { s.timer.start(seconds: Double(m) * 60); return ("Started a \(m)-minute timer", { s.timer.cancel() }) })
        case "start_pomodoro":
            return ("Start a Pomodoro", { s.timer.startPomodoro(); return ("Started a Pomodoro", { s.timer.cancel() }) })
        case "stop_timer":
            return ("Stop the timer", { s.timer.cancel(); return ("Stopped the timer", nil) })
        case "add_todo":
            let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return ("Add “\(text)” to your to-dos", {
                s.todos.add(text)
                let added = s.todos.items.first { $0.title == text }
                return ("Added “\(text)” to your to-dos", { if let added { s.todos.delete(added) } })
            })
        case "complete_todo":
            let words = (args["text"] as? String ?? "").lowercased()
            guard let item = s.todos.items.first(where: { !$0.done && $0.title.lowercased().contains(words) }) else { return nil }
            return ("Check off “\(item.title)”", { s.todos.toggle(item); return ("Checked off “\(item.title)”", {
                if let now = s.todos.items.first(where: { $0.id == item.id }), now.done { s.todos.toggle(now) }
            }) })
        case "create_event":
            guard let start = ActionTools.parseDate(args["start"] as? String), let calendar = s.calendar else { return nil }
            let title = (args["title"] as? String ?? "Event").trimmingCharacters(in: .whitespacesAndNewlines)
            let minutes = args["minutes"].flatMap(ActionTools.intArg) ?? 30
            let when = start.formatted(date: .abbreviated, time: .shortened)
            return ("Add “\(title)” to your calendar on \(when)", {
                guard let id = calendar.createEvent(title: title, start: start, minutes: minutes) else {
                    return ("Couldn't add the event (check calendar access in Settings)", nil)
                }
                return ("Added “\(title)” on \(when)", { calendar.deleteEvent(id: id) })
            })
        case "set_dark_mode":
            let on = args["on"] as? Bool ?? true
            guard let toggles = s.toggles else { return nil }
            return ("Turn Dark Mode \(on ? "on" : "off")", {
                let before = toggles.darkMode
                if before != on { toggles.toggleDarkMode() }
                return ("Turned Dark Mode \(on ? "on" : "off")", before != on ? { toggles.toggleDarkMode() } : nil)
            })
        case "set_keep_awake":
            let on = args["on"] as? Bool ?? true
            let minutes = args["minutes"].flatMap(ActionTools.intArg)
            guard let toggles = s.toggles else { return nil }
            return (on ? "Keep your Mac awake\(minutes.map { " for \($0) minutes" } ?? "")" : "Stop keeping your Mac awake", {
                if on { toggles.startKeepAwake(minutes: minutes) } else { toggles.stopKeepAwake() }
                return (on ? "Keeping your Mac awake\(minutes.map { " for \($0) minutes" } ?? "")" : "Stopped keeping your Mac awake",
                        on ? { toggles.stopKeepAwake() } : nil)
            })
        default:
            return nil
        }
    }

    // MARK: Lookups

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
            return events.map { e in
                (e.isAllDay ? "All day" : e.start.formatted(date: .omitted, time: .shortened)) + " " + e.title
                    + (e.meetingURL != nil ? " (video call)" : "")
            }.joined(separator: "\n")
        case "get_todos":
            let open = s.todos.items.filter { !$0.done }
            return open.isEmpty ? "No open to-dos." : open.prefix(20).map { "- \($0.title)" }.joined(separator: "\n")
        case "get_weather":
            guard let w = s.weather, let c = w.current else { return "Weather isn't available (is the Weather tab on?)." }
            var text = "\(Int(c.temperature.rounded()))°, \(WeatherService.describe(code: c.code))"
            if let d = w.days.first {
                text += "; today \(Int(d.low.rounded()))°–\(Int(d.high.rounded()))°, \(d.precipitation)% chance of rain"
            }
            return text
        case "get_daily_brief":
            return s.brief()
        default:
            return "Error: unknown lookup."
        }
    }
}

extension CalendarService {
    /// Adds an event to the default calendar. Returns its identifier, or nil without access.
    func createEvent(title: String, start: Date, minutes: Int) -> String? {
        guard authorized, let cal = eventStoreForWriting.defaultCalendarForNewEvents else { return nil }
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

    func deleteEvent(id: String) {
        guard let e = eventStoreForWriting.event(withIdentifier: id) else { return }
        try? eventStoreForWriting.remove(e, span: .thisEvent)
        refresh()
    }
}
