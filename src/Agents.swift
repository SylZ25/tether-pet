import Foundation

// MARK: - Coding-agent status
//
// Two ways an agent shows up on the pet:
//  1. Hook file: anything may write agents/<id>.json (see AgentStateFile). Tether ships its own writer:
//     `Tether hook <id> <event>` — point an agent's hooks at it (Claude Code: menu → Copy Hook Config).
//  2. Folder watch: for agents without hooks, Tether watches a folder they write to while working
//     (focus-guard.json → agentWatchDirs, Codex by default) and shows "working" / "done".

/// agents/<id>.json. Only `state` and `ts` are required.
struct AgentStateFile: Codable {
    var agent: String?
    /// Name to show; defaults to a known name for the id, or the id itself.
    var label: String?
    /// thinking | typing | waiting | backspace (error) | done | idle
    var state: String?
    var tool: String?
    /// Short code the pet turns into a line in the user's language (see agent.* in Strings.swift).
    var reason: String?
    /// Free text shown as is; wins over `reason`.
    var detail: String?
    /// Unix time in milliseconds.
    var ts: Double?
    /// "typing" that lasts this long is shown as "waiting for you" (agents without a permission hook).
    var waitAfterMs: Double?
}

struct AgentWatchDir: Codable, Equatable {
    var label: String
    var dir: String
    var depth: Int?
}

struct ActiveStatus {
    let agentID: String
    let agentLabel: String
    let state: String
    let detail: String
    let priority: Int
    let tsMs: Double
    let bubbleStyle: BubbleStyle
}

final class AgentMonitor {
    static let knownNames: [String: String] = [
        "claude": "Claude Code", "codex": "Codex", "antigravity": "Antigravity",
        "gemini": "Gemini CLI", "cursor": "Cursor", "copilot": "Copilot",
        "opencode": "OpenCode", "aider": "Aider", "dsh": "DSH",
    ]

    let agentsDir: String
    var watchDirs: [AgentWatchDir] = []
    /// Alerts (waiting / done / error) the user clicked away, by agent id → their timestamp.
    private var dismissed: [String: Double] = [:]

    private struct DirState { var seenMtime: TimeInterval = 0; var activeMs: Double = 0 }
    private var dirStates: [String: DirState] = [:]
    private var lastDirScan = Date.distantPast

    init(agentsDir: String) {
        self.agentsDir = agentsDir
    }

    static func id(for name: String) -> String {
        let lowered = name.lowercased().replacingOccurrences(of: " ", with: "-")
        let ok = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
        return String(String.UnicodeScalarView(ok))
    }

    static func displayName(id: String, label: String?) -> String {
        if let l = label?.trimmingCharacters(in: .whitespaces), !l.isEmpty { return l }
        return knownNames[id] ?? (id.prefix(1).uppercased() + id.dropFirst())
    }

    /// Everything active right now, most urgent first.
    func statuses(now: Date = Date()) -> [ActiveStatus] {
        let nowMs = now.timeIntervalSince1970 * 1000
        var result: [ActiveStatus] = []
        var hookIDs: Set<String> = []

        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: agentsDir)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
        for file in files {
            let id = String(file.dropLast(5))
            hookIDs.insert(id)
            guard let data = fm.contents(atPath: "\(agentsDir)/\(file)"),
                  let decoded = try? JSONDecoder().decode(AgentStateFile.self, from: data),
                  let st = hookStatus(id: id, file: decoded, nowMs: nowMs) else { continue }
            result.append(st)
        }

        if now.timeIntervalSince(lastDirScan) >= 1 {
            lastDirScan = now
            scanWatchDirs(now: now, skip: hookIDs)
        }
        for w in watchDirs {
            let id = Self.id(for: w.label)
            if hookIDs.contains(id) { continue }   // a hook file for the same agent wins
            if let st = dirStatus(id: id, label: w.label, nowMs: nowMs) { result.append(st) }
        }

        return result.sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.tsMs > $1.tsMs
        }
    }

    func dismissAlerts() {
        for st in statuses() where ["waiting", "done", "backspace"].contains(st.state) {
            dismissed[st.agentID] = st.tsMs
        }
    }

    private func line(_ file: AgentStateFile, fallbackReason: String) -> String {
        if let d = file.detail?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty { return d }
        let reason = file.reason.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackReason
        let text = L10n.t("agent.\(reason)")
        return text == "agent.\(reason)" ? L10n.t("agent.\(fallbackReason)") : text
    }

    private func hookStatus(id: String, file: AgentStateFile, nowMs: Double) -> ActiveStatus? {
        let label = Self.displayName(id: id, label: file.label)
        let state = file.state ?? "idle"
        let tsMs = file.ts ?? 0
        let age = nowMs - tsMs
        let wasDismissed = tsMs <= (dismissed[id] ?? 0)
        func make(_ state: String, _ text: String, _ priority: Int, _ style: BubbleStyle) -> ActiveStatus {
            ActiveStatus(agentID: id, agentLabel: label, state: state, detail: "\(label) · \(text)",
                         priority: priority, tsMs: tsMs, bubbleStyle: style)
        }

        switch state {
        case "waiting":
            guard !wasDismissed, age <= 600_000 else { return nil }
            return make("waiting", line(file, fallbackReason: "permission"), 5, .attention)
        case "backspace", "error":
            guard !wasDismissed, age <= 60_000 else { return nil }
            return make("backspace", line(file, fallbackReason: "error"), 4, .error)
        case "done":
            guard !wasDismissed, age <= 60_000 else { return nil }
            return make("done", line(file, fallbackReason: "done"), 1, .done)
        case "typing":
            guard age <= 300_000 else { return nil }
            if let wait = file.waitAfterMs, wait > 0, age >= wait {
                guard !wasDismissed else { return nil }
                return make("waiting", L10n.t("agent.wait_timeout"), 4, .attention)
            }
            return make("typing", line(file, fallbackReason: "work"), 3, .normal)
        case "thinking":
            guard age <= 300_000 else { return nil }
            return make("thinking", line(file, fallbackReason: "thinking"), 2, .normal)
        default:
            return nil
        }
    }

    // MARK: Folder watch

    private func scanWatchDirs(now: Date, skip: Set<String>) {
        let nowSec = now.timeIntervalSince1970
        for w in watchDirs {
            let id = Self.id(for: w.label)
            if skip.contains(id) { continue }
            var s = dirStates[id] ?? DirState()
            let mtime = Self.newestMtime(in: TetherPaths.expand(w.dir), depth: w.depth ?? 4)
            if s.seenMtime == 0 {
                s.seenMtime = mtime   // first look: don't count old activity
            } else if mtime > s.seenMtime {
                s.seenMtime = mtime
                if nowSec - mtime < 8 { s.activeMs = nowSec * 1000 }
            }
            dirStates[id] = s
        }
    }

    private func dirStatus(id: String, label: String, nowMs: Double) -> ActiveStatus? {
        guard let s = dirStates[id], s.activeMs > 0 else { return nil }
        let age = nowMs - s.activeMs
        if age < 5_500 {
            return ActiveStatus(agentID: id, agentLabel: label, state: "typing",
                                detail: "\(label) · \(L10n.t("agent.dir_active"))", priority: 3,
                                tsMs: s.activeMs, bubbleStyle: .normal)
        }
        let dismissedAt = dismissed[id] ?? 0
        if age < 35_500 && s.activeMs > dismissedAt {
            return ActiveStatus(agentID: id, agentLabel: label, state: "done",
                                detail: "\(label) · \(L10n.t("agent.dir_done"))", priority: 1,
                                tsMs: s.activeMs, bubbleStyle: .done)
        }
        return nil
    }

    /// Newest modification time under `dir`. Only the two most recently changed subfolders are
    /// followed at each level, so big session archives (year/month/day/…) stay cheap to watch.
    static func newestMtime(in dir: String, depth: Int) -> TimeInterval {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: dir), includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return 0 }
        var newest: TimeInterval = 0
        var subdirs: [(URL, TimeInterval)] = []
        for item in items {
            guard let v = try? item.resourceValues(forKeys: Set(keys)) else { continue }
            let t = v.contentModificationDate?.timeIntervalSince1970 ?? 0
            newest = max(newest, t)
            if v.isDirectory == true { subdirs.append((item, t)) }
        }
        if depth > 0 {
            for (url, _) in subdirs.sorted(by: { $0.1 > $1.1 }).prefix(2) {
                newest = max(newest, newestMtime(in: url.path, depth: depth - 1))
            }
        }
        return newest
    }
}

// MARK: - `Tether hook <agent> <event>`: writes agents/<agent>.json from an agent's hook
//
// Events: thinking, typing (before a tool), post_tool, error, waiting, done, idle.
// The hook's JSON payload on stdin (Claude Code, Antigravity and similar) refines the state.

enum AgentHook {
    static let events = ["thinking", "typing", "post_tool", "error", "waiting", "done", "idle"]

    static func run(_ args: [String]) -> Int32 {
        guard let agentArg = args.first, !agentArg.isEmpty else {
            FileHandle.standardError.write(Data("usage: Tether hook <agent> <event>\n  events: \(events.joined(separator: ", "))\n".utf8))
            return 2
        }
        let agent = AgentMonitor.id(for: agentArg)
        let event = args.count > 1 ? args[1] : "idle"
        let payload = readPayload()
        var out = state(agent: agent, event: event, payload: payload)
        out.agent = agent
        out.ts = (Date().timeIntervalSince1970 * 1000).rounded()

        TetherPaths.ensureDataDirs()
        let path = "\(TetherPaths.agentsDir)/\(agent).json"
        guard let data = try? JSONEncoder().encode(out) else { return 1 }
        do {
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            FileHandle.standardError.write(Data("tether hook: \(error)\n".utf8))
            return 1
        }
        return 0
    }

    /// stdin JSON, if any. Gives up after 2 s so a hook runner that never closes stdin can't hang us.
    private static func readPayload() -> [String: Any] {
        guard isatty(0) == 0 else { return [:] }
        var data = Data()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            data = FileHandle.standardInput.readDataToEndOfFile()
            done.signal()
        }
        guard done.wait(timeout: .now() + 2) == .success else { return [:] }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    static func state(agent: String, event: String, payload: [String: Any]) -> AgentStateFile {
        let toolCall = payload["toolCall"] as? [String: Any] ?? [:]
        let tool = (toolCall["name"] as? String) ?? (payload["tool_name"] as? String) ?? (payload["toolName"] as? String) ?? ""
        let toolArgs = (toolCall["args"] as? [String: Any]) ?? (payload["tool_input"] as? [String: Any])
            ?? (payload["toolInput"] as? [String: Any]) ?? [:]
        let hasError = [payload["error"], payload["is_error"], payload["isError"]].contains { v in
            if let b = v as? Bool { return b }
            if let s = v as? String { return !s.isEmpty }
            return v != nil && !(v is NSNull)
        }
        let termination = payload["terminationReason"] as? String ?? ""
        let notification = payload["notification_type"] as? String ?? ""
        let t = tool.lowercased()

        let isQuestion = ["ask_question", "askuserquestion", "ask_custom_permission", "exitplanmode"].contains(t)
            || t.contains("request_user_input")
        let isPlanReview = t == "write_file" && ((toolArgs["ArtifactMetadata"] as? [String: Any])?["RequestFeedback"] as? Bool ?? false)
        let isSandboxBypass = t == "run_command" && (toolArgs["BypassSandbox"] as? Bool ?? false)

        func s(_ state: String, _ reason: String, wait: Double? = nil) -> AgentStateFile {
            AgentStateFile(state: state, tool: tool.isEmpty ? nil : tool, reason: reason, waitAfterMs: wait)
        }

        switch event {
        case "thinking":
            return s("thinking", "thinking")
        case "waiting":
            if notification == "idle_prompt" { return s("waiting", "ready") }
            if t.contains("ask") || notification == "elicitation_dialog" { return s("waiting", "question") }
            return s("waiting", "permission")
        case "error":
            return s("backspace", "error")
        case "typing":
            if isQuestion { return s("waiting", "question") }
            if isPlanReview { return s("waiting", "review") }
            if isSandboxBypass { return s("waiting", "permission") }
            // Antigravity has no permission hook: a command that runs long is probably waiting for approval.
            let wait: Double? = (agent == "antigravity" && t == "run_command") ? 15_000 : nil
            if t.contains("edit") || t.contains("write") { return s("typing", "edit", wait: wait) }
            if t.contains("bash") || t.contains("command") || t.contains("shell") { return s("typing", "command", wait: wait) }
            if t.contains("read") || t.contains("grep") || t.contains("search") { return s("typing", "read", wait: wait) }
            return s("typing", "work", wait: wait)
        case "post_tool":
            return hasError ? s("backspace", "error") : s("thinking", "continue")
        case "done":
            let errorEnds: Set<String> = ["ERROR", "MAX_INVOCATIONS", "MAX_FORCED_INVOCATIONS", "MAX_TOKEN_BUDGET_EXCEEDED"]
            if hasError || errorEnds.contains(termination) { return s("backspace", "stuck") }
            if termination == "USER_CANCELED" { return s("idle", "idle") }
            return s("done", "done")
        default:
            return s("idle", "idle")
        }
    }

    /// Claude Code `hooks` block that points at this binary, ready to paste into ~/.claude/settings.json.
    static func claudeCodeConfig(binary: String) -> String {
        func cmd(_ event: String) -> [[String: Any]] {
            [["type": "command", "command": "\"\(binary)\" hook claude \(event)"]]
        }
        let hooks: [String: Any] = [
            "UserPromptSubmit": [["hooks": cmd("thinking")]],
            "PreToolUse": [["matcher": "*", "hooks": cmd("typing")]],
            "PostToolUse": [["matcher": "*", "hooks": cmd("post_tool")]],
            "PostToolUseFailure": [["matcher": "*", "hooks": cmd("error")]],
            "PermissionRequest": [["matcher": "*", "hooks": cmd("waiting")]],
            "Notification": [["matcher": "permission_prompt|elicitation_dialog|idle_prompt", "hooks": cmd("waiting")]],
            "Stop": [["hooks": cmd("done")]],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: ["hooks": hooks],
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
