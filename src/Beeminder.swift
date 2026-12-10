import Foundation

// MARK: - Beeminder: report finished pomodoros to a Beeminder goal
//
// Each counted round becomes one datapoint (value 1). Datapoints wait in beeminder-queue.json
// until Beeminder accepts them; every one carries a requestid, so a retry never adds it twice.
// The token lives in ~/.tether/beeminder-token, readable only by you.

final class Beeminder {
    struct Pending: Codable {
        let requestid: String
        let value: Double
        let timestamp: Int
        let comment: String
    }

    enum PostResult: Equatable {
        case ok
        case later
        case failed(String)
    }

    struct GoalStatus: Equatable {
        let losedate: Int
        let safebuf: Int
        let limsum: String
        let pledge: Double
        let title: String
    }

    enum ReminderKind: String, Codable, Equatable {
        case t1_6h
        case t2_2h
        case t3_30m
        case saved
        case derailed
    }

    struct ReminderEvent: Equatable {
        let kind: ReminderKind
        let status: GoalStatus
        let chargedPledge: Double
    }

    private struct ReminderMemory: Codable {
        var goal: String
        var lastLosedate: Int
        var lastSafebuf: Int
        var lastPledge: Double
        var notifiedTiers: [String]
        var reportedSinceCheck: Bool
    }

    static var base = "https://www.beeminder.com/api/v1"   // var only so tests can point it at a stub

    private let tokenPath: String
    private let queuePath: String
    private let reminderPath: String
    var user = ""
    var goal = ""
    /// Called on the main queue when uploads stop for a reason only the user can fix.
    var onProblem: ((String) -> Void)?
    /// Called on the main queue when a deadline reminder, save, or derailment should be shown.
    var onReminder: ((ReminderEvent) -> Void)?
    /// Returns true while the user is actively focusing so deadline nudges wait until break/idle.
    var shouldSuppressNudge: (() -> Bool)?

    private var flushing = false
    private var checkingStatus = false
    private var saidProblem = false
    private var retryTimer: Timer?
    private var postFlushRefresh: DispatchWorkItem?

    init(dir: String) {
        tokenPath = "\(dir)/beeminder-token"
        queuePath = "\(dir)/beeminder-queue.json"
        reminderPath = "\(dir)/beeminder-reminder.json"
        let t = Timer(timeInterval: 600, repeats: true) { [weak self] _ in
            self?.flush()
            self?.refreshStatus()
        }
        RunLoop.main.add(t, forMode: .common)
        retryTimer = t
    }

    // MARK: Token

    var hasToken: Bool { token() != nil }
    var isConfigured: Bool { hasToken && !user.isEmpty && !goal.isEmpty }

    private func token() -> String? {
        guard let data = FileManager.default.contents(atPath: tokenPath),
              let t = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !t.isEmpty else { return nil }
        return t
    }

    /// Saves the token (empty = delete). The file is created readable by you only.
    func setToken(_ token: String) {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        try? fm.removeItem(atPath: tokenPath)
        guard !t.isEmpty else { return }
        fm.createFile(atPath: tokenPath, contents: Data(t.utf8), attributes: [.posixPermissions: 0o600])
    }

    /// Accepts either the bare token or the whole auth_token.json page ({"username":…,"auth_token":…}).
    static func parsePasted(_ text: String) -> (user: String?, token: String) {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("{"), let data = s.data(using: .utf8),
           let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let token = (json["auth_token"] as? String) ?? ""
            let user = (json["username"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return (user, token)
        }
        return (nil, s)
    }

    // MARK: Checking the setup

    /// Looks up the username (if not known yet) and the goal. Completion runs on the main queue
    /// with the line to show, whether it worked, and the username found.
    func check(completion: @escaping (String, Bool, String?) -> Void) {
        guard let token = token() else {
            completion(L10n.t("bee.no_token"), false, nil)
            return
        }
        guard !goal.isEmpty else {
            completion(L10n.t("bee.no_goal"), false, nil)
            return
        }
        let goalSlug = goal
        let lookUpGoal: (String) -> Void = { user in
            Self.get("users/\(Self.pathPart(user))/goals/\(Self.pathPart(goalSlug)).json", token: token) { status, json in
                switch status {
                case 200:
                    let title = (json?["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? goalSlug
                    completion(L10n.t("bee.connected", ["title": title]), true, user)
                case 401: completion(L10n.t("bee.bad_token"), false, nil)
                case 404: completion(L10n.t("bee.goal_not_found", ["goal": goalSlug]), false, nil)
                case 0: completion(L10n.t("bee.unreachable"), false, nil)
                default: completion(L10n.t("bee.error", ["status": "\(status)"]), false, nil)
                }
            }
        }
        if !user.isEmpty {
            lookUpGoal(user)
            return
        }
        Self.get("users/me.json", token: token) { status, json in
            if status == 200, let name = json?["username"] as? String, !name.isEmpty {
                lookUpGoal(name)
            } else if status == 401 {
                completion(L10n.t("bee.bad_token"), false, nil)
            } else if status == 0 {
                completion(L10n.t("bee.unreachable"), false, nil)
            } else {
                completion(L10n.t("bee.no_user"), false, nil)
            }
        }
    }

    // MARK: Queue

    var pendingCount: Int { loadQueue().count }

    func enqueue(value: Double, at date: Date, comment: String) {
        var q = loadQueue()
        q.append(Pending(requestid: UUID().uuidString.lowercased(), value: value,
                         timestamp: Int(date.timeIntervalSince1970), comment: comment))
        saveQueue(q)
        flush()
    }

    /// Uploads waiting datapoints one by one; stops at the first one that can't go now.
    func flush() {
        guard !flushing, let token = token(), !user.isEmpty, !goal.isEmpty,
              let item = loadQueue().first else { return }
        flushing = true
        post(item, token: token) { [weak self] result in
            guard let self = self else { return }
            self.flushing = false
            switch result {
            case .ok:
                self.saidProblem = false
                self.markReported()
                let remaining = self.loadQueue().filter { $0.requestid != item.requestid }
                self.saveQueue(remaining)
                if remaining.isEmpty {
                    self.schedulePostFlushRefresh()
                } else {
                    self.flush()
                }
            case .later:
                break
            case let .failed(message):
                if !self.saidProblem {
                    self.saidProblem = true
                    self.onProblem?(message)
                }
            }
        }
    }

    private func post(_ item: Pending, token: String, completion: @escaping (PostResult) -> Void) {
        guard let url = URL(string: "\(Self.base)/users/\(Self.pathPart(user))/goals/\(Self.pathPart(goal))/datapoints.json") else {
            completion(.failed(L10n.t("bee.bad_goal_name")))
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(Self.formBody([
            ("auth_token", token),
            ("value", String(item.value)),
            ("timestamp", String(item.timestamp)),
            ("comment", item.comment),
            ("requestid", item.requestid),
        ]).utf8)
        URLSession.shared.dataTask(with: req) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let result = Self.classify(status: status, body: body, networkError: error != nil)
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    static func classify(status: Int, body: String, networkError: Bool) -> PostResult {
        if networkError || status == 0 { return .later }
        if body.lowercased().contains("duplicate") { return .ok }
        switch status {
        case 200..<300: return .ok
        case 401: return .failed(L10n.t("bee.bad_token_queued"))
        case 404: return .failed(L10n.t("bee.goal_missing_queued"))
        default: return .later
        }
    }

    // MARK: Goal Status & Reminders

    /// Fetches the current goal status and fires `onReminder` if a deadline tier, save, or derailment occurred.
    func refreshStatus() {
        guard !checkingStatus, let token = token(), !user.isEmpty, !goal.isEmpty else { return }
        checkingStatus = true
        let goalSlug = goal
        Self.get("users/\(Self.pathPart(user))/goals/\(Self.pathPart(goalSlug)).json", token: token) { [weak self] status, json in
            guard let self = self else { return }
            self.checkingStatus = false
            guard status == 200, let json = json, let parsed = Self.parseGoalStatus(json, fallbackTitle: goalSlug) else { return }
            self.evaluateStatus(parsed, goalSlug: goalSlug, token: token)
        }
    }

    private func schedulePostFlushRefresh() {
        postFlushRefresh?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.refreshStatus()
        }
        postFlushRefresh = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.5, execute: item)
    }

    private func markReported() {
        guard var mem = loadReminderMemory(), mem.goal == goal else { return }
        mem.reportedSinceCheck = true
        saveReminderMemory(mem)
    }

    private static func parseGoalStatus(_ json: [String: Any], fallbackTitle: String) -> GoalStatus? {
        guard let losedateNum = json["losedate"] as? NSNumber else { return nil }
        let safebuf = (json["safebuf"] as? NSNumber)?.intValue ?? 0
        let limsum = (json["limsum"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pledge = (json["pledge"] as? NSNumber)?.doubleValue ?? 0
        let title = (json["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackTitle
        return GoalStatus(
            losedate: losedateNum.intValue,
            safebuf: safebuf,
            limsum: limsum,
            pledge: pledge,
            title: title
        )
    }

    private func evaluateStatus(_ status: GoalStatus, goalSlug: String, token: String, now: Date = Date()) {
        let nowSec = Int(now.timeIntervalSince1970)
        let mem = loadReminderMemory()

        // First run or switched to a different goal: seed memory, then check if already in a deadline window.
        if mem == nil || mem?.goal != goalSlug {
            var initial = ReminderMemory(
                goal: goalSlug,
                lastLosedate: status.losedate,
                lastSafebuf: status.safebuf,
                lastPledge: status.pledge,
                notifiedTiers: [],
                reportedSinceCheck: false
            )
            if let event = deadlineEvent(for: status, mem: &initial, nowSec: nowSec) {
                saveReminderMemory(initial)
                onReminder?(event)
            } else {
                saveReminderMemory(initial)
            }
            return
        }

        var current = mem!
        if status.losedate > current.lastLosedate {
            let prevLosedate = current.lastLosedate
            let prevSafebuf = current.lastSafebuf
            let prevPledge = current.lastPledge
            let hadReported = current.reportedSinceCheck

            current.lastLosedate = status.losedate
            current.lastSafebuf = status.safebuf
            current.lastPledge = status.pledge
            current.notifiedTiers = []
            current.reportedSinceCheck = false
            saveReminderMemory(current)

            if nowSec < prevLosedate {
                if prevSafebuf == 0 && status.safebuf >= 1 {
                    onReminder?(ReminderEvent(kind: .saved, status: status, chargedPledge: 0))
                }
                return
            }

            if status.pledge > prevPledge {
                let charged = prevPledge > 0 ? prevPledge : status.pledge
                onReminder?(ReminderEvent(kind: .derailed, status: status, chargedPledge: charged))
                return
            }

            if prevSafebuf == 0 && !hadReported {
                verifyDerailment(goalSlug: goalSlug, token: token, since: prevLosedate - 300) { [weak self] derailed in
                    guard let self = self, derailed else { return }
                    let charged = prevPledge > 0 ? prevPledge : status.pledge
                    self.onReminder?(ReminderEvent(kind: .derailed, status: status, chargedPledge: charged))
                }
            }
            return
        }

        // Same (or earlier) losedate: update metadata and check deadline tiers.
        current.lastLosedate = status.losedate
        current.lastSafebuf = status.safebuf
        current.lastPledge = status.pledge
        if let event = deadlineEvent(for: status, mem: &current, nowSec: nowSec) {
            saveReminderMemory(current)
            onReminder?(event)
        } else {
            saveReminderMemory(current)
        }
    }

    private func deadlineEvent(for status: GoalStatus, mem: inout ReminderMemory, nowSec: Int) -> ReminderEvent? {
        guard status.safebuf == 0 else { return nil }
        let remaining = status.losedate - nowSec
        guard remaining > 0 else { return nil }

        let kind: ReminderKind
        if remaining <= 30 * 60 {
            kind = .t3_30m
        } else if remaining <= 2 * 3600 {
            kind = .t2_2h
        } else if remaining <= 6 * 3600 {
            kind = .t1_6h
        } else {
            return nil
        }

        guard !mem.notifiedTiers.contains(kind.rawValue) else { return nil }
        if shouldSuppressNudge?() == true { return nil }

        mem.notifiedTiers.append(kind.rawValue)
        return ReminderEvent(kind: kind, status: status, chargedPledge: status.pledge)
    }

    private func verifyDerailment(goalSlug: String, token: String, since: Int, completion: @escaping (Bool) -> Void) {
        Self.getArray(
            "users/\(Self.pathPart(user))/goals/\(Self.pathPart(goalSlug))/datapoints.json",
            token: token,
            query: [("count", "3"), ("sort", "timestamp")]
        ) { status, list in
            guard status == 200, let list = list else {
                completion(false)
                return
            }
            let found = list.contains { item in
                let ts = (item["timestamp"] as? NSNumber)?.intValue ?? 0
                let comment = ((item["comment"] as? String) ?? "").lowercased()
                return ts >= since && (comment.contains("derail") || comment.contains("recommitted"))
            }
            completion(found)
        }
    }

    private func loadReminderMemory() -> ReminderMemory? {
        guard let data = FileManager.default.contents(atPath: reminderPath),
              let mem = try? JSONDecoder().decode(ReminderMemory.self, from: data) else { return nil }
        return mem
    }

    private func saveReminderMemory(_ mem: ReminderMemory) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(mem) {
            try? data.write(to: URL(fileURLWithPath: reminderPath), options: .atomic)
        }
    }

    // MARK: Helpers

    private func loadQueue() -> [Pending] {
        guard let data = FileManager.default.contents(atPath: queuePath),
              let q = try? JSONDecoder().decode([Pending].self, from: data) else { return [] }
        return q
    }

    private func saveQueue(_ q: [Pending]) {
        if q.isEmpty {
            try? FileManager.default.removeItem(atPath: queuePath)
            return
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(q) {
            try? data.write(to: URL(fileURLWithPath: queuePath), options: .atomic)
        }
    }

    static func pathPart(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) ?? s
    }

    static func formEscape(_ s: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func formBody(_ pairs: [(String, String)]) -> String {
        pairs.map { k, v in "\(k)=\(formEscape(v))" }.joined(separator: "&")
    }

    private static func get(_ path: String, token: String, query: [(String, String)] = [], completion: @escaping (Int, [String: Any]?) -> Void) {
        var comps = URLComponents(string: "\(base)/\(path)")
        var items = [URLQueryItem(name: "auth_token", value: formEscape(token))]
        for (k, v) in query {
            items.append(URLQueryItem(name: k, value: formEscape(v)))
        }
        comps?.percentEncodedQueryItems = items
        guard let url = comps?.url else {
            completion(-1, nil)
            return
        }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 20)) { data, response, error in
            let status = error == nil ? ((response as? HTTPURLResponse)?.statusCode ?? 0) : 0
            let json = data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
            DispatchQueue.main.async { completion(status, json) }
        }.resume()
    }

    private static func getArray(_ path: String, token: String, query: [(String, String)] = [], completion: @escaping (Int, [[String: Any]]?) -> Void) {
        var comps = URLComponents(string: "\(base)/\(path)")
        var items = [URLQueryItem(name: "auth_token", value: formEscape(token))]
        for (k, v) in query {
            items.append(URLQueryItem(name: k, value: formEscape(v)))
        }
        comps?.percentEncodedQueryItems = items
        guard let url = comps?.url else {
            completion(-1, nil)
            return
        }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 20)) { data, response, error in
            let status = error == nil ? ((response as? HTTPURLResponse)?.statusCode ?? 0) : 0
            let list = data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [[String: Any]] }
            DispatchQueue.main.async { completion(status, list) }
        }.resume()
    }
}
