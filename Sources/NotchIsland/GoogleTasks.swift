import Foundation

// Google Tasks: the small slice of the REST API Notchy needs, and the merge that keeps the to-do list and a Google
// Tasks list the same. Everything Google sends back is untrusted text: it is only ever shown, never acted on.

struct GoogleTaskList: Equatable, Identifiable {
    var id: String
    var title: String
}

/// The parts of a to-do that sync both ways. Priority isn't here: it stays on this Mac.
struct TodoFields: Equatable, Codable {
    var title: String
    var done: Bool
    /// "yyyy-MM-dd"
    var due: String?
    var notes: String?

    /// The same thing with the differences Google normalizes away removed (spaces, empty notes, the time of day).
    var normalized: TodoFields {
        let n = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        return TodoFields(title: title.trimmingCharacters(in: .whitespacesAndNewlines), done: done,
                          due: due.map { String($0.prefix(10)) }, notes: (n?.isEmpty ?? true) ? nil : n)
    }
}

struct GoogleTask: Equatable {
    var id: String
    var title: String
    var notes: String?
    var done: Bool
    var due: String?
    var updated: Date
    var deleted = false

    var fields: TodoFields { TodoFields(title: title, done: done, due: due, notes: notes) }
}

extension TodoStore.Item {
    var fields: TodoFields { TodoFields(title: title, done: done, due: due, notes: notes) }
}

// MARK: - REST client

/// Talks to the Google Tasks API. The session is replaceable so tests can answer instead of Google.
final class GoogleTasksClient: @unchecked Sendable {
    static let base = "https://tasks.googleapis.com/tasks/v1"
    /// Google allows up to 20,000 tasks in a list: at 100 a page, 250 pages is more than enough.
    static let maxPages = 250
    static let maxTitle = 1024
    static let maxNotes = 8192

    private let auth: GoogleAuth
    private let session: URLSession

    init(auth: GoogleAuth, session: URLSession = .shared) {
        self.auth = auth
        self.session = session
    }

    func lists() async throws -> [GoogleTaskList] {
        var result: [GoogleTaskList] = []
        var tokens = Set<String>()
        var page: String?
        for _ in 0..<Self.maxPages {
            var q = [URLQueryItem(name: "maxResults", value: "100")]
            if let page { q.append(.init(name: "pageToken", value: page)) }
            let json = try await call("GET", ["users", "@me", "lists"], query: q)
            for item in json["items"] as? [[String: Any]] ?? [] {
                if let id = item["id"] as? String { result.append(GoogleTaskList(id: id, title: (item["title"] as? String) ?? "Untitled list")) }
            }
            guard let next = json["nextPageToken"] as? String, !next.isEmpty else { return result }
            guard tokens.insert(next).inserted else { throw GoogleError.badResponse }
            page = next
        }
        throw GoogleError.badResponse
    }

    /// Every task in a list, finished ones included.
    func tasks(in list: String) async throws -> [GoogleTask] {
        var result: [GoogleTask] = []
        var tokens = Set<String>()
        var page: String?
        for _ in 0..<Self.maxPages {
            var q = [URLQueryItem(name: "maxResults", value: "100"), .init(name: "showCompleted", value: "true"),
                     .init(name: "showHidden", value: "true")]
            if let page { q.append(.init(name: "pageToken", value: page)) }
            let json = try await call("GET", ["lists", list, "tasks"], query: q)
            result += (json["items"] as? [[String: Any]] ?? []).compactMap(Self.task)
            guard let next = json["nextPageToken"] as? String, !next.isEmpty else { return result }
            guard tokens.insert(next).inserted else { throw GoogleError.badResponse } // Google repeating itself
            page = next
        }
        // Never reconcile from half a list: that could delete things by mistake.
        throw GoogleError.badResponse
    }

    func insert(_ f: TodoFields, in list: String) async throws -> GoogleTask {
        guard let t = Self.task(try await call("POST", ["lists", list, "tasks"], body: Self.body(f, clearing: false))) else { throw GoogleError.badResponse }
        return t
    }

    func patch(_ id: String, _ f: TodoFields, in list: String) async throws -> GoogleTask {
        guard let t = Self.task(try await call("PATCH", ["lists", list, "tasks", id], body: Self.body(f, clearing: true))) else { throw GoogleError.badResponse }
        return t
    }

    /// Deleting something that's already gone counts as done.
    func delete(_ id: String, in list: String) async throws {
        do { _ = try await call("DELETE", ["lists", list, "tasks", id]) } catch GoogleError.taskGone {}
    }

    // MARK: JSON

    static func task(_ json: [String: Any]) -> GoogleTask? {
        guard let id = json["id"] as? String else { return nil }
        let title = String(((json["title"] as? String) ?? "").prefix(maxTitle))
        let notes = (json["notes"] as? String).map { String($0.prefix(maxNotes)) }
        return GoogleTask(id: id, title: title, notes: notes, done: (json["status"] as? String) == "completed",
                          due: (json["due"] as? String).map { String($0.prefix(10)) }, updated: parseDate(json["updated"] as? String) ?? Date(),
                          deleted: (json["deleted"] as? Bool) ?? false)
    }

    /// The JSON Google wants. With `clearing`, an empty due day or notes is sent as null so it's cleared there too.
    static func body(_ f: TodoFields, clearing: Bool) -> [String: Any] {
        let n = f.normalized
        var b: [String: Any] = ["title": String(n.title.prefix(maxTitle)), "status": n.done ? "completed" : "needsAction"]
        if !n.done && clearing { b["completed"] = NSNull() }
        if let due = n.due { b["due"] = due + "T00:00:00.000Z" } else if clearing { b["due"] = NSNull() }
        if let notes = n.notes { b["notes"] = String(notes.prefix(maxNotes)) } else if clearing { b["notes"] = NSNull() }
        return b
    }

    static func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    // MARK: Requests

    private func call(_ method: String, _ path: [String], query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> [String: Any] {
        var c = URLComponents(string: Self.base)!
        // Each path piece is percent-encoded on its own (so an ID can't add slashes or dots to the path).
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~@")
        c.percentEncodedPath += "/" + path.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }.joined(separator: "/")
        if !query.isEmpty { c.queryItems = query }
        guard let url = c.url, !path.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { throw GoogleError.badResponse }

        var refreshed = false
        while true {
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.timeoutInterval = 20
            request.setValue("Bearer \(try await auth.accessToken())", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            }
            let data: Data, response: HTTPURLResponse
            do {
                let (d, r) = try await session.data(for: request)
                guard let http = r as? HTTPURLResponse else { throw GoogleError.badResponse }
                data = d
                response = http
            } catch let e as GoogleError {
                throw e
            } catch {
                throw GoogleError.offline
            }
            switch response.statusCode {
            case 200..<300:
                // A deletion has no body. Anything else must be readable, or "no tasks" could be mistaken for "all deleted".
                if method == "DELETE" { return [:] }
                guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw GoogleError.badResponse }
                return object
            case 401:
                // The access token was refused: get a new one and try once more.
                guard !refreshed else { throw GoogleError.needsReconnect }
                refreshed = true
                _ = try await auth.refresh()
            case 404, 410:
                throw path.count > 3 ? GoogleError.taskGone : GoogleError.listGone
            case 403:
                let reason = Self.errorReason(data)
                if reason.contains("ratelimit") || reason.contains("quota") { throw GoogleError.rateLimited(retryAfter: Self.retryAfter(response)) }
                throw GoogleError.notAllowed
            case 429:
                throw GoogleError.rateLimited(retryAfter: Self.retryAfter(response))
            case 500...599:
                throw GoogleError.server
            default:
                throw GoogleError.badResponse
            }
        }
    }

    /// `Retry-After` is either a number of seconds or a date.
    private static func retryAfter(_ r: HTTPURLResponse) -> TimeInterval? {
        guard let value = r.value(forHTTPHeaderField: "Retry-After") else { return nil }
        if let seconds = TimeInterval(value) { return max(0, seconds) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: value).map { max(0, $0.timeIntervalSinceNow) }
    }

    private static func errorReason(_ data: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let error = json?["error"] as? [String: Any]
        let reasons = (error?["errors"] as? [[String: Any]])?.compactMap { $0["reason"] as? String } ?? []
        return (reasons + [(error?["status"] as? String) ?? ""]).joined(separator: " ").lowercased()
    }
}

// MARK: - Merge

/// Decides what a sync does. Pure: the same to-dos and tasks always give the same plan.
///
/// - A to-do and a task are the same thing if they're linked (`googleID`), or, on the very first sync, if their titles match.
/// - Each to-do remembers what it looked like at the last sync (`synced`), so a side that hasn't changed since then
///   simply follows the other. If both changed, the later edit wins (the to-do's `updated` against Google's `updated`).
/// - A deletion wins over an edit, except that an edit here is never thrown away because the task was deleted in
///   Google: it's added there again.
struct TodoSyncPlan: Equatable {
    var links: [UUID: String] = [:]
    var inserts: [UUID] = []
    var pushes: [UUID: String] = [:]
    var pulls: [UUID: GoogleTask] = [:]
    /// Already the same on both sides: just remember it as the last synced state.
    var inSync: [UUID: TodoFields] = [:]
    var removals: [UUID] = []
    var imports: [GoogleTask] = []
    /// Tasks to delete in Google (deleted here).
    var deletes: [String] = []
    /// Deletions that need nothing more done (the task is already gone in Google).
    var settledDeletes: Set<String> = []

    static func make(local: [TodoStore.Item], remote allRemote: [GoogleTask], pendingDeletes: [String]) -> TodoSyncPlan {
        var plan = TodoSyncPlan()
        let pending = Set(pendingDeletes)
        let remote = allRemote.filter { !$0.deleted }
        let byID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        plan.deletes = remote.map(\.id).filter { pending.contains($0) }
        plan.settledDeletes = pending.subtracting(plan.deletes)

        var claimed = Set<String>()
        // Each pair with the state both sides last agreed on (nil: never synced, so the newer edit wins).
        var pairs: [(item: TodoStore.Item, task: GoogleTask, base: TodoFields?)] = []
        var unlinked: [TodoStore.Item] = []
        for item in local {
            if let gid = item.googleID {
                if let task = byID[gid], !claimed.contains(gid) {
                    claimed.insert(gid)
                    pairs.append((item, task, item.synced))
                } else if !pending.contains(gid) {
                    // Gone from Google. Delete it here too, unless it was edited here since the last sync.
                    if let base = item.synced?.normalized, item.fields.normalized != base { plan.inserts.append(item.id) } else { plan.removals.append(item.id) }
                }
            } else {
                unlinked.append(item)
            }
        }

        // Tasks nobody here points at (and that we aren't deleting): either the same to-do from before syncing was set
        // up, or new.
        var free = remote.filter { !claimed.contains($0.id) && !pending.contains($0.id) }
        // Matching is only for the first sync, when nothing is linked yet. After that, two tasks that happen to share a
        // name (one made here, one in Google) are two tasks.
        let firstSync = local.allSatisfy { $0.googleID == nil }
        // A to-do linked before Disconnect or a list switch finds its own task again by ID: no guessing, and edits made
        // on either side meanwhile merge against the state they last shared.
        var unmatched: [TodoStore.Item] = []
        for item in unlinked {
            if let former = item.formerGoogleID, let i = free.firstIndex(where: { $0.id == former }) {
                let task = free.remove(at: i)
                plan.links[item.id] = task.id
                pairs.append((item, task, item.synced))
            } else {
                unmatched.append(item)
            }
        }
        for item in unmatched {
            let key = Self.sameTaskKey(item.fields)
            if firstSync, let i = free.firstIndex(where: { Self.sameTaskKey($0.fields) == key }) {
                let task = free.remove(at: i)
                plan.links[item.id] = task.id
                pairs.append((item, task, nil))
            } else {
                plan.inserts.append(item.id)
            }
        }
        // A task with no title is Google's empty placeholder row: leave it alone. Finished tasks nobody here links to stay
        // in Google only: a list can hold years of them, and bringing them in would let one Clear Done delete them all.
        plan.imports = free.filter { !$0.done && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        for (item, task, synced) in pairs {
            let here = item.fields.normalized, there = task.fields.normalized
            if here == there {
                plan.inSync[item.id] = task.fields
                continue
            }
            let base = synced?.normalized
            let changedHere = base == nil || here != base, changedThere = base == nil || there != base
            if changedHere && !changedThere || changedHere && changedThere && item.updated > task.updated {
                plan.pushes[item.id] = task.id
            } else {
                plan.pulls[item.id] = task
            }
        }
        return plan
    }

    /// What must match for a to-do here and a task in Google to count as the same one on the first sync: everything
    /// Google keeps, with the title's case and spaces ignored. A shared name alone isn't enough: linking two unrelated
    /// tasks ("Call mom", one finished last year) would overwrite one with the other, while two tasks can be tidied up.
    static func sameTaskKey(_ fields: TodoFields) -> TodoFields {
        var key = fields.normalized
        key.title = key.title.lowercased()
        return key
    }
}
