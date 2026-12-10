import Cocoa

// MARK: - Focus guard: settings + I/O (front app, browser tab, hiding apps, LLM page judge)
//
// Runs only while a focus round is running. Rules live in ~/.tether/focus-guard.json
// (missing keys fall back to the defaults below), each round is appended to focus-log.jsonl.

struct FocusGuardSettings: Codable {
    var enabled = true
    var askTaskOnStart = true
    var lastTask = ""

    var distractingApps = [
        "com.hnc.Discord",
        "ru.keepcoder.Telegram",
        "net.whatsapp.WhatsApp",
        "com.tinyspeck.slackmacgap",
        "com.apple.MobileSMS",
        "com.tencent.xinWeChat",
        "com.tencent.qq",
        "com.valvesoftware.steam",
        "com.bilibili.bilibiliPC",
    ]
    var hideAppsOnStart = true
    var hideApps = true
    var appGraceSec: Double = 5
    var appHideAfterSec: Double = 30

    var distractingSites = [
        "x.com", "twitter.com", "reddit.com", "instagram.com", "tiktok.com",
        "facebook.com", "threads.net", "bsky.app", "netflix.com", "twitch.tv",
        "xiaohongshu.com", "weibo.com", "weibo.cn", "douyin.com", "kuaishou.com",
        "douban.com", "tieba.baidu.com", "hupu.com", "iqiyi.com", "youku.com",
        "v.qq.com", "mgtv.com", "huya.com", "douyu.com", "nga.cn", "ngabbs.com",
        "steamcommunity.com", "store.steampowered.com",
    ]
    var ambiguousSites = ["youtube.com", "bilibili.com", "zhihu.com"]
    var allowedSites: [String] = []
    var siteGraceSec: Double = 15
    var ambiguousJudgeAfterSec: Double = 20
    var ambiguousFallbackGraceSec: Double = 120
    var unknownJudgeAfterSec: Double = 60
    var nagRepeatSec: Double = 45

    /// Who to ask about unclear pages: "openai" (OpenAI / DeepSeek / Ollama compatible), "claude", or "off".
    var judge = "openai"
    var apiBaseURL = "https://api.openai.com/v1"
    var apiModel = "gpt-4o-mini"
    var claudeModel = "haiku"
    /// Leave empty to look in the usual places and the login shell's PATH.
    var claudePath = ""
    /// Bundle IDs of other Chromium-based browsers to read tabs from (Chrome, Edge, Brave, Vivaldi, Arc and Safari are built in).
    var extraChromiumBrowsers: [String] = []
    var proxy = ""
    var maxJudgeCallsPerRound = 20

    var focusOnShortcut = "Tether Focus On"
    var focusOffShortcut = "Tether Focus Off"

    /// Beeminder: each finished focus round counts 1, unless it was shorter than
    /// beeminderMinRoundMin or had beeminderMaxSlipMin minutes of slipping or more.
    var beeminderUser = ""
    var beeminderGoal = ""
    var beeminderMinRoundMin: Double = 20
    var beeminderMaxSlipMin: Double = 5
    /// A round that started by itself doesn't count if you were away (no keyboard/mouse for
    /// beeminderAwayIdleSec or longer) for more than beeminderAwayMaxShare of it.
    var beeminderAwayIdleSec: Double = 300
    var beeminderAwayMaxShare: Double = 0.5

    /// Pomodoro flow: start the break right after focus; start focus after the break,
    /// following a short countdown that a click on the pet cancels.
    var autoStartBreak = true
    var autoStartFocus = true
    var autoStartCountdownSec: Double = 10
    /// A pause ends by itself after this many minutes (0 = no limit).
    var pauseMaxMin: Double = 5
    /// Games (App Store "games" category, or run from a Steam library) count as distracting apps.
    var watchGames = true

    /// Coding agents without hooks: shown as working while something in `dir` changes.
    /// Agents with hooks write ~/.tether/agents/<id>.json instead (see `Tether hook`).
    var agentWatchDirs = [AgentWatchDir(label: "Codex", dir: "~/.codex/sessions", depth: 4)]

    var rules: FocusRules {
        FocusRules(
            distractingApps: Set(distractingApps), watchGames: watchGames, hideApps: hideApps,
            appGraceSec: appGraceSec, appHideAfterSec: appHideAfterSec,
            distractingSites: distractingSites, ambiguousSites: ambiguousSites, allowedSites: allowedSites,
            siteGraceSec: siteGraceSec, ambiguousJudgeAfterSec: ambiguousJudgeAfterSec,
            ambiguousFallbackGraceSec: ambiguousFallbackGraceSec, unknownJudgeAfterSec: unknownJudgeAfterSec,
            nagRepeatSec: nagRepeatSec
        )
    }

    enum LoadResult {
        case missing
        /// `repairedQuotes`: the file only parsed after turning “smart quotes” back into plain ones.
        case ok(FocusGuardSettings, repairedQuotes: Bool)
        /// The file can't be used; the message says where (shown to the user).
        case broken(String)
    }

    /// Defaults overlaid with whatever keys the file has, so older/partial files keep working.
    /// A file with a mistake is reported, never silently replaced by the defaults.
    static func load(from path: String) -> LoadResult {
        guard let data = FileManager.default.contents(atPath: path) else { return .missing }
        if data.isEmpty { return .broken(L10n.t("settings.empty")) }
        switch parse(data) {
        case let .success(s):
            return .ok(s, repairedQuotes: false)
        case let .failure(problem):
            // TextEdit and friends like to turn " into “ ”: try once with them put back.
            if let text = String(data: data, encoding: .utf8), text.contains("“") || text.contains("”"),
               case let .success(s) = parse(Data(text.replacingOccurrences(of: "“", with: "\"")
                                                    .replacingOccurrences(of: "”", with: "\"").utf8)) {
                return .ok(s, repairedQuotes: true)
            }
            return .broken(problem.message)
        }
    }

    private struct ParseProblem: Error { let message: String }

    private static func parse(_ data: Data) -> Swift.Result<FocusGuardSettings, ParseProblem> {
        let user: [String: Any]
        do {
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return .failure(ParseProblem(message: L10n.t("settings.not_object")))
            }
            user = obj
        } catch {
            // NSDebugDescription reads like "Badly formed object around line 5, column 3."
            let debug = (error as NSError).userInfo["NSDebugDescription"] as? String ?? ""
            if let r = debug.range(of: #"line (\d+)"#, options: .regularExpression) {
                let line = debug[r].replacingOccurrences(of: "line ", with: "")
                return .failure(ParseProblem(message: L10n.t("settings.syntax_line", ["line": line])))
            }
            return .failure(ParseProblem(message: L10n.t("settings.syntax")))
        }
        guard let defData = try? JSONEncoder().encode(FocusGuardSettings()),
              var merged = (try? JSONSerialization.jsonObject(with: defData)) as? [String: Any] else {
            return .failure(ParseProblem(message: L10n.t("settings.syntax")))
        }
        for (k, v) in user { merged[k] = v }
        do {
            let mergedData = try JSONSerialization.data(withJSONObject: merged)
            return .success(try JSONDecoder().decode(FocusGuardSettings.self, from: mergedData))
        } catch let DecodingError.typeMismatch(_, ctx), let DecodingError.valueNotFound(_, ctx),
                let DecodingError.keyNotFound(_, ctx), let DecodingError.dataCorrupted(ctx) {
            let key = ctx.codingPath.first?.stringValue ?? "?"
            return .failure(ParseProblem(message: L10n.t("settings.bad_value", ["key": key])))
        } catch {
            return .failure(ParseProblem(message: L10n.t("settings.syntax")))
        }
    }

    func save(to path: String) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? enc.encode(self) {
            try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }
}

final class FocusGuard {
    private let dir: String
    private let settingsPath: String
    private let logPath: String
    private let apiKeyPath: String
    private let debugLogPath: String
    private(set) var settings: FocusGuardSettings
    let beeminder: Beeminder
    /// Whether the last finished round was counted on Beeminder (nil = Beeminder not set up).
    private(set) var lastRoundCounted: Bool?
    /// The last finished round started by itself and you were mostly away.
    private(set) var lastRoundAway = false
    private(set) var roundAutoStarted = false
    private var awaySeconds: Double = 0
    private var lastPollAt: Date?

    private var core: FocusGuardCore?
    private var sessionID = UUID()
    private var sessionStart = Date()
    private var pollTimer: Timer?
    private(set) var isSuspended = false
    private(set) var task = ""

    private var pageInfo: (bundle: String, url: String, title: String, at: Date)?
    private var pageQueryInFlight = false
    private var lastPageQuery = Date.distantPast
    private var browserDenied: Set<String> = []
    private var gameCache: [String: Bool] = [:]
    private var judgeCalls = 0
    private var saidJudgeDown = false
    private let browserQueue = DispatchQueue(label: "tether.focusguard.browser")
    private let judgeQueue = DispatchQueue(label: "tether.focusguard.judge")
    private let shortcutQueue = DispatchQueue(label: "tether.focusguard.shortcuts")

    /// Seconds left in the focus round, for the pet's lines.
    var remainingProvider: (() -> TimeInterval)?
    /// Make the pet say something: text, pose, duration, bubble style.
    var onSay: ((String, PetPose, TimeInterval, BubbleStyle) -> Void)?
    var onStatsChanged: (() -> Void)?

    var isActive: Bool { core != nil }
    var slips: Int { core?.slips ?? 0 }
    var settingsFilePath: String { settingsPath }
    var logFilePath: String { logPath }

    /// Chromium-family browsers share one AppleScript dictionary (active tab / URL / title).
    static let builtInChromium = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi", "org.chromium.Chromium",
        "com.thebrowser.Browser",   // Arc
    ]
    static let builtInSafari = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]

    private var browserScripts: [String: String] {
        var map: [String: String] = [:]
        for id in Self.builtInChromium + settings.extraChromiumBrowsers { map[id] = Self.chromiumScript(id) }
        for id in Self.builtInSafari { map[id] = Self.safariScript(id) }
        return map
    }

    private static func chromiumScript(_ bundleID: String) -> String {
        """
        tell application id "\(bundleID)"
            if (count of windows) is 0 then return ""
            set t to active tab of front window
            return (URL of t) & linefeed & (title of t)
        end tell
        """
    }

    private static func safariScript(_ bundleID: String) -> String {
        """
        tell application id "\(bundleID)"
            if (count of windows) is 0 then return ""
            set t to current tab of front window
            return (URL of t) & linefeed & (name of t)
        end tell
        """
    }

    init(dir: String) {
        self.dir = dir
        settingsPath = "\(dir)/focus-guard.json"
        logPath = "\(dir)/focus-log.jsonl"
        apiKeyPath = "\(dir)/api-key"
        debugLogPath = "\(dir)/focus-guard-debug.log"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        settings = FocusGuardSettings()
        beeminder = Beeminder(dir: dir)
        reloadSettings(writeNewKeys: true)
        beeminder.onProblem = { [weak self] line in self?.onSay?(line, .question, 6, .error) }
        syncBeeminder()
        beeminder.flush()
    }

    private func syncBeeminder() {
        beeminder.user = settings.beeminderUser.trimmingCharacters(in: .whitespaces)
        beeminder.goal = settings.beeminderGoal.trimmingCharacters(in: .whitespaces)
    }

    /// Why focus-guard.json can't be used right now (nil = fine). The last good settings stay in use meanwhile.
    private(set) var settingsError: String?
    /// Called when the file breaks or gets fixed: the line to show, and whether it is an error.
    var onSettingsProblem: ((String, Bool) -> Void)?

    func reloadSettings(writeNewKeys: Bool = false) {
        let wasBroken = settingsError != nil
        switch FocusGuardSettings.load(from: settingsPath) {
        case .missing:
            settingsError = nil
            settings.save(to: settingsPath)
        case let .ok(s, repairedQuotes):
            settings = s
            settingsError = nil
            // Fill in keys added by newer versions, or undo smart quotes, so the file stays editable.
            if writeNewKeys || repairedQuotes { settings.save(to: settingsPath) }
            if repairedQuotes { onSettingsProblem?(L10n.t("settings.quotes_fixed"), false) }
            else if wasBroken { onSettingsProblem?(L10n.t("settings.fixed"), false) }
        case let .broken(problem):
            if settingsError != problem { onSettingsProblem?(problem, true) }
            settingsError = problem
        }
        settingsMtime = Self.mtime(settingsPath)
        syncBeeminder()
    }

    private var settingsMtime: TimeInterval = 0
    private var lastMtimeCheck = Date.distantPast

    /// Picks up hand edits of focus-guard.json (checked at most every 2 s). Returns true if reloaded.
    @discardableResult
    func reloadIfChanged() -> Bool {
        guard Date().timeIntervalSince(lastMtimeCheck) >= 2 else { return false }
        lastMtimeCheck = Date()
        guard Self.mtime(settingsPath) != settingsMtime else { return false }
        reloadSettings()
        return true
    }

    private static func mtime(_ path: String) -> TimeInterval {
        ((try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    }

    /// Changes a setting from the menu. While the file has a mistake the change only lives in memory:
    /// saving would throw away the user's half-finished edit.
    func updateSettings(_ change: (inout FocusGuardSettings) -> Void) {
        reloadSettings()
        change(&settings)
        if let problem = settingsError {
            onSettingsProblem?(L10n.t("settings.not_saved", ["problem": problem]), true)
        } else {
            settings.save(to: settingsPath)
            settingsMtime = Self.mtime(settingsPath)
        }
        syncBeeminder()
    }

    // MARK: Session lifecycle

    func start(task: String, resumed: Bool, autoStarted: Bool = false) {
        reloadSettings()
        roundAutoStarted = autoStarted
        awaySeconds = 0
        lastPollAt = nil
        self.task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        core = FocusGuardCore(rules: settings.rules, task: self.task, judgeAvailable: settings.judge != "off")
        sessionID = UUID()
        sessionStart = Date()
        isSuspended = false
        judgeCalls = 0
        saidJudgeDown = false
        pageInfo = nil
        runShortcut(settings.focusOnShortcut)
        startPolling()

        guard !resumed else { return }
        if settings.hideAppsOnStart {
            _ = hideApps(settings.distractingApps)
        }
        onSay?(self.task.isEmpty ? L10n.t("guard.started") : L10n.t("guard.started_task", ["task": short(self.task, 18)]), .exclaim, 3, .done)
        onStatsChanged?()
    }

    func suspend() {
        guard let core = core, !isSuspended else { return }
        core.suspend(now: Date())
        isSuspended = true
        lastPollAt = nil
        stopPolling()
        runShortcut(settings.focusOffShortcut)
    }

    func resume() {
        guard core != nil, isSuspended else { return }
        isSuspended = false
        lastPollAt = nil
        runShortcut(settings.focusOnShortcut)
        startPolling()
    }

    /// Ends the round. Returns the summary (also appended to the log).
    /// A completed round of `roundMinutes` is reported to Beeminder when it counts.
    @discardableResult
    func finish(completed: Bool, roundMinutes: Double = 0) -> FocusSummary? {
        guard let core = core else { return nil }
        let summary = core.finish(now: Date())
        self.core = nil
        stopPolling()
        if !isSuspended { runShortcut(settings.focusOffShortcut) }
        isSuspended = false
        lastRoundCounted = nil
        lastRoundAway = roundAutoStarted && awaySeconds > roundMinutes * 60 * settings.beeminderAwayMaxShare
        if completed, beeminder.isConfigured {
            let counted = !lastRoundAway
                && Self.roundCounts(minutes: roundMinutes, distractedSeconds: summary.distractedSeconds, settings: settings)
            lastRoundCounted = counted
            if counted {
                let mins = Int(roundMinutes.rounded())
                let comment = summary.task.isEmpty ? "Focus \(mins)m" : "Focus \(mins)m: \(summary.task)"
                beeminder.enqueue(value: 1, at: Date(), comment: comment)
            }
        }
        appendLog(summary, completed: completed, counted: lastRoundCounted,
                  autoStarted: roundAutoStarted, awaySeconds: awaySeconds)
        roundAutoStarted = false
        onStatsChanged?()
        return summary
    }

    static func roundCounts(minutes: Double, distractedSeconds: Double, settings: FocusGuardSettings) -> Bool {
        minutes >= settings.beeminderMinRoundMin && distractedSeconds < settings.beeminderMaxSlipMin * 60
    }

    /// Click on the pet right after a reminder = "this one is for work".
    func allowIfJustNagged() -> String? {
        guard let core = core, let label = core.allowLastNagged(now: Date(), window: 20) else { return nil }
        onStatsChanged?()
        return label
    }

    func reportLine(_ s: FocusSummary) -> String {
        var line: String
        if s.slips == 0 {
            line = L10n.t("guard.report_clean")
        } else {
            let mins = Int((s.distractedSeconds / 60).rounded())
            let timeText = mins < 1 ? L10n.t("guard.lt1min") : L10n.t("guard.min", ["n": "\(mins)"])
            let where_ = s.topLabels.prefix(3).joined(separator: L10n.lang == .zh ? "、" : ", ")
            let whereText = where_.isEmpty ? "" : (L10n.lang == .zh ? "（\(where_)）" : " (\(where_))")
            line = L10n.t("guard.report", ["slips": L10n.plural(s.slips, "guard.slip", "guard.slips"),
                                           "time": timeText, "where": whereText])
        }
        switch lastRoundCounted {
        case true?: line += L10n.t("guard.logged")
        case false?: line += L10n.t(lastRoundAway ? "guard.away_not_logged" : "guard.not_logged")
        case nil: break
        }
        return line
    }

    // MARK: Polling

    private func startPolling() {
        stopPolling()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func poll() {
        guard let core = core, !isSuspended else { return }
        let now = Date()
        if let last = lastPollAt, Self.idleSeconds() >= settings.beeminderAwayIdleSec {
            awaySeconds += min(5, max(0, now.timeIntervalSince(last)))
        }
        lastPollAt = now
        let actions = core.observe(currentTarget(), now: Date())
        if !actions.isEmpty { perform(actions) }
    }

    private func currentTarget() -> FocusTarget {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return .nothing
        }
        if settings.watchGames, let key = gameKey(app) {
            return .app(bundleID: key, name: app.localizedName ?? "Game")
        }
        guard let bid = app.bundleIdentifier, bid != Bundle.main.bundleIdentifier else {
            return .nothing
        }
        let name = app.localizedName ?? bid
        guard browserScripts[bid] != nil, !browserDenied.contains(bid) else {
            return .app(bundleID: bid, name: name)
        }
        if Date().timeIntervalSince(lastPageQuery) >= 2 { queryBrowser(bid) }
        guard let p = pageInfo, p.bundle == bid, Date().timeIntervalSince(p.at) < 6 else {
            return .app(bundleID: bid, name: name)
        }
        guard let comps = URLComponents(string: p.url),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.host, !host.isEmpty else {
            return .app(bundleID: bid, name: name)
        }
        return .page(host: FocusSites.normalizeHost(host), path: comps.path, title: p.title, url: p.url)
    }

    private func queryBrowser(_ bid: String) {
        guard !pageQueryInFlight, let script = browserScripts[bid] else { return }
        pageQueryInFlight = true
        lastPageQuery = Date()
        browserQueue.async { [weak self] in
            // Long timeout: the very first call may sit behind the macOS permission prompt.
            let r = Self.run("/usr/bin/osascript", ["-e", script], env: nil, cwd: nil, timeout: 60)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pageQueryInFlight = false
                if r.status == 0 {
                    let parts = r.out.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
                    let url = parts.first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let title = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
                    self.pageInfo = (bid, url, title, Date())
                } else if r.err.contains("-1743") || r.err.lowercased().contains("not authorized") {
                    self.browserDenied.insert(bid)
                    let name = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first?.localizedName ?? "Browser"
                    self.onSay?(L10n.t("guard.no_automation", ["name": name]), .question, 5, .normal)
                }
            }
        }
    }

    // MARK: Actions

    private func perform(_ actions: [GuardAction]) {
        var statsChanged = false
        for action in actions {
            switch action {
            case let .nag(label, again, offTask, isApp):
                statsChanged = true
                onSay?(nagLine(label: label, again: again, offTask: offTask, isApp: isApp), again ? .backspace : .exclaim, again ? 4.5 : 6, .attention)
            case let .hide(bundleID, label):
                _ = hideApps([bundleID])
                onSay?(L10n.t("guard.hid", ["label": label]), .backspace, 3.5, .error)
            case let .judge(key, title, url):
                judge(key: key, title: title, url: url)
            }
        }
        if statsChanged { onStatsChanged?() }
    }

    private func nagLine(label: String, again: Bool, offTask: Bool, isApp: Bool) -> String {
        let head: String
        if again {
            head = L10n.t("guard.nag_again", ["label": label])
        } else if offTask, !task.isEmpty {
            head = L10n.t("guard.nag_offtask", ["task": short(task, 14)])
        } else if isApp {
            head = L10n.t("guard.nag_app", ["label": label])
        } else {
            head = L10n.t("guard.nag_site", ["label": label])
        }
        let left = remainingText()
        if left.isEmpty { return head }
        if L10n.lang == .zh { return head.hasSuffix("？") ? "\(head)\(left)" : "\(head)，\(left)" }
        return head.hasSuffix("?") ? "\(head) \(left)" : "\(head) — \(left)"
    }

    private func remainingText() -> String {
        guard let rem = remainingProvider?(), rem > 0 else { return "" }
        return L10n.t("guard.left", ["n": "\(Int(ceil(rem / 60)))"])
    }

    static func tidy(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        for p in ["，", "？", "、", "：", "）", "…"] { t = t.replacingOccurrences(of: " \(p)", with: p) }
        return t
    }

    private func short(_ s: String, _ n: Int) -> String {
        s.count <= n ? s : String(s.prefix(n)) + "…"
    }

    /// "game:<bundle id or path>" when the app looks like a game, else nil. Cached per app.
    private func gameKey(_ app: NSRunningApplication) -> String? {
        guard let url = app.bundleURL ?? app.executableURL else { return nil }
        let id = app.bundleIdentifier ?? url.path
        if let known = gameCache[id] { return known ? "game:\(id)" : nil }
        let isGame = Self.looksLikeGame(bundleURL: app.bundleURL, path: url.path)
        gameCache[id] = isGame
        return isGame ? "game:\(id)" : nil
    }

    static func looksLikeGame(bundleURL: URL?, path: String) -> Bool {
        if path.lowercased().contains("/steamapps/") { return true }
        guard let url = bundleURL, let info = Bundle(url: url)?.infoDictionary,
              let category = info["LSApplicationCategoryType"] as? String else { return false }
        return category.lowercased().hasSuffix("games")
    }

    /// Running apps for a bundle id, or for a "game:<bundle id or path>" key.
    private static func runningApps(for id: String) -> [NSRunningApplication] {
        guard id.hasPrefix("game:") else { return NSRunningApplication.runningApplications(withBundleIdentifier: id) }
        let key = String(id.dropFirst("game:".count))
        return NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == key || ($0.bundleURL ?? $0.executableURL)?.path == key
        }
    }

    /// Hides running apps from the list; returns the names of those that were visible.
    private func hideApps(_ bundleIDs: [String]) -> [String] {
        var names: [String] = []
        for bid in bundleIDs {
            for app in Self.runningApps(for: bid) where !app.isHidden {
                if app.hide() {
                    names.append(app.localizedName ?? bid)
                }
            }
        }
        return names
    }

    // MARK: Judging unclear pages (OpenAI-compatible API / Ollama or Claude CLI)

    private struct JudgeOutcome {
        var verdict: Bool?        // true = relevant, false = off-task, nil = failed
        var problem: String = ""  // short reason when failed
        var permanent = false     // true = no point retrying this round (no key, bad key, no balance…)
    }

    static func parseVerdict(_ text: String) -> Bool? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = t.uppercased()
        let negatives = ["OFF-TASK", "OFF TASK", "IRRELEVANT", "NOT RELEVANT", "NOT ON-TASK", "NOT ON TASK"]
        if negatives.contains(where: { u.contains($0) }) || t.contains("无关") || t.contains("不相关") {
            return false
        }
        if u.contains("RELEVANT") || u.contains("ON-TASK") || u.contains("ON TASK") || t.contains("相关") {
            return true
        }
        return nil
    }

    private static func judgePrompt(task: String, title: String, url: String) -> String {
        """
        Decide whether a person is staying on task during a focus session.
        Current task: \(task)
        Page title: \(title.isEmpty ? "(untitled)" : title)
        URL: \(url)
        If this page is plausibly useful for the task (docs, tutorials, research, tools), reply ONLY "RELEVANT".
        If it is clearly entertainment, social browsing, or unrelated to the task, reply ONLY "OFF-TASK".
        """
    }

    private func judge(key: String, title: String, url: String) {
        guard let core = core else { return }
        guard judgeCalls < settings.maxJudgeCallsPerRound else {
            core.recordVerdict(key: key, relevant: nil)
            return
        }
        judgeCalls += 1
        let sid = sessionID
        let started = Date()
        let provider = settings.judge
        askModel(Self.judgePrompt(task: task, title: title, url: url)) { [weak self] outcome in
            guard let self = self else { return }
            let v = outcome.verdict.map { $0 ? "relevant" : "off-task" } ?? "failed(\(outcome.problem))"
            self.debugLog("judge \(provider) \(v) \(Int(Date().timeIntervalSince(started) * 1000))ms \(url) \"\(title)\"")
            guard let core = self.core, self.sessionID == sid else { return }
            if outcome.verdict == nil {
                if outcome.permanent { core.judgeAvailable = false }
                if !self.saidJudgeDown {
                    self.saidJudgeDown = true
                    self.onSay?(L10n.t("guard.judge_down", ["judge": self.judgeName, "problem": outcome.problem]), .question, 4, .normal)
                }
            }
            core.recordVerdict(key: key, relevant: outcome.verdict)
        }
    }

    /// Asks the configured model. Completion runs on the main thread.
    private func askModel(_ prompt: String, completion: @escaping (JudgeOutcome) -> Void) {
        switch settings.judge {
        case "openai", "deepseek": askOpenAICompatible(prompt, completion: completion)
        case "claude": askClaude(prompt, completion: completion)
        default: completion(JudgeOutcome(verdict: nil, problem: L10n.t("judge.disabled"), permanent: true))
        }
    }

    private var judgeName: String { settings.judge == "claude" ? "Claude" : L10n.t("judge.name") }

    /// One sample question after saving a key; reports back in a few words.
    func testJudge(completion: @escaping (String, Bool) -> Void) {
        reloadSettings()
        let name = judgeName
        let prompt = Self.judgePrompt(task: "Write quarterly report", title: "Funny Cat Compilation 2026 - YouTube", url: "https://www.youtube.com/watch?v=test")
        let started = Date()
        askModel(prompt) { [weak self] outcome in
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            self?.debugLog("test \(self?.settings.judge ?? "") \(outcome.verdict.map { $0 ? "relevant" : "off-task" } ?? "failed(\(outcome.problem))") \(ms)ms")
            let ok = outcome.verdict != nil
            completion(ok ? L10n.t("guard.judge_ok", ["judge": name]) : "\(name): \(outcome.problem)", ok)
        }
    }

    // OpenAI-compatible chat API (OpenAI, DeepSeek, OpenRouter, local Ollama).
    // The key lives in ~/.tether/api-key, readable only by you. Localhost endpoints do not require a key.

    var hasAPIKey: Bool { apiKey() != nil }

    private func apiKey() -> String? {
        if let data = FileManager.default.contents(atPath: apiKeyPath),
           let k = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty {
            return k
        }
        for envName in ["TETHER_API_KEY", "OPENAI_API_KEY", "DEEPSEEK_API_KEY"] {
            if let k = ProcessInfo.processInfo.environment[envName], !k.isEmpty { return k }
        }
        return nil
    }

    /// Saves the key (empty = delete). The file is created readable by you only.
    func setAPIKey(_ key: String) {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        try? fm.removeItem(atPath: apiKeyPath)
        guard !k.isEmpty else { return }
        fm.createFile(atPath: apiKeyPath, contents: Data(k.utf8), attributes: [.posixPermissions: 0o600])
    }

    private func askOpenAICompatible(_ prompt: String, completion: @escaping (JudgeOutcome) -> Void) {
        let base = settings.apiBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(base)/chat/completions") else {
            completion(JudgeOutcome(verdict: nil, problem: L10n.t("judge.invalid_url"), permanent: true))
            return
        }
        let isLocal = (url.host == "127.0.0.1" || url.host == "localhost")
        let key = apiKey()
        if !isLocal && key == nil {
            completion(JudgeOutcome(verdict: nil, problem: L10n.t("judge.no_key"), permanent: true))
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = key {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let body: [String: Any] = [
            "model": settings.apiModel,
            "messages": [
                ["role": "system", "content": "Reply ONLY with \"RELEVANT\" or \"OFF-TASK\". No explanation."],
                ["role": "user", "content": prompt],
            ],
            "max_tokens": 8,
            "temperature": 0,
            "stream": false,
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, response, error in
            var outcome = JudgeOutcome(verdict: nil)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if error != nil {
                outcome.problem = L10n.t("judge.connection")
            } else if status == 401 {
                outcome.problem = L10n.t("judge.bad_key")
                outcome.permanent = true
            } else if status == 402 {
                outcome.problem = L10n.t("judge.balance")
                outcome.permanent = true
            } else if status != 200 {
                outcome.problem = "HTTP \(status)"
                outcome.permanent = status == 400 || status == 404 || status == 422
            } else if let data = data,
                      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let choices = json["choices"] as? [[String: Any]],
                      let message = choices.first?["message"] as? [String: Any],
                      let content = message["content"] as? String {
                outcome.verdict = Self.parseVerdict(content)
                if outcome.verdict == nil { outcome.problem = L10n.t("judge.unrecognized") }
            } else {
                outcome.problem = L10n.t("judge.unrecognized")
            }
            DispatchQueue.main.async { completion(outcome) }
        }.resume()
    }

    // Claude, through the local `claude` command (needs it to be logged in).

    private func resolveClaude() -> String? {
        ToolLocator.find("claude", preferred: settings.claudePath, extraCandidates: ["~/.claude/local/claude"])
    }

    private func askClaude(_ prompt: String, completion: @escaping (JudgeOutcome) -> Void) {
        guard let claude = resolveClaude() else {
            completion(JudgeOutcome(verdict: nil, problem: L10n.t("judge.no_claude"), permanent: true))
            return
        }
        var env = ProcessInfo.processInfo.environment
        // The claude launcher is often a node script: give it the login shell's PATH so it finds node.
        let claudeDir = (claude as NSString).deletingLastPathComponent
        env["PATH"] = "\(claudeDir):\(ToolLocator.loginPath)"
        if !settings.proxy.isEmpty {
            env["HTTPS_PROXY"] = settings.proxy
            env["HTTP_PROXY"] = settings.proxy
            env["NO_PROXY"] = "localhost,127.0.0.1,::1,.local"
        }
        // Hooks off, so these calls don't show up on the pet's own Claude Code status.
        let args = ["-p", "--model", settings.claudeModel, "--no-session-persistence", "--strict-mcp-config",
                    "--tools", "", "--settings", "{\"disableAllHooks\":true}", prompt]
        let cwd = dir
        judgeQueue.async {
            let r = Self.run(claude, args, env: env, cwd: cwd, timeout: 60)
            var outcome = JudgeOutcome(verdict: r.status == 0 ? Self.parseVerdict(r.out) : nil)
            if outcome.verdict == nil {
                let all = (r.out + r.err).lowercased()
                if all.contains("auth") || all.contains("login") {
                    outcome.problem = L10n.t("judge.login")
                    outcome.permanent = true
                } else {
                    outcome.problem = L10n.t("judge.connection")
                }
            }
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    private func debugLog(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        let fm = FileManager.default
        if let attrs = try? fm.attributesOfItem(atPath: debugLogPath),
           let size = attrs[.size] as? Int, size > 512_000 {
            try? fm.removeItem(atPath: debugLogPath)
        }
        if let h = FileHandle(forWritingAtPath: debugLogPath) {
            h.seekToEndOfFile()
            h.write(data)
            h.closeFile()
        } else {
            fm.createFile(atPath: debugLogPath, contents: data)
        }
    }

    // MARK: Helpers

    private func runShortcut(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        shortcutQueue.async {
            // Missing shortcut just fails quietly; create it in the Shortcuts app to mute notifications.
            _ = Self.run("/usr/bin/shortcuts", ["run", n], env: nil, cwd: nil, timeout: 20)
        }
    }

    /// Seconds since the last keyboard or mouse input (no permission needed).
    static func idleSeconds() -> Double {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    private func appendLog(_ s: FocusSummary, completed: Bool, counted: Bool?, autoStarted: Bool, awaySeconds: Double) {
        let iso = ISO8601DateFormatter()
        var entry: [String: Any] = [
            "start": iso.string(from: sessionStart),
            "end": iso.string(from: Date()),
            "task": s.task,
            "completed": completed,
            "slips": s.slips,
            "distractedSec": Int(s.distractedSeconds.rounded()),
            "byLabel": s.secondsByLabel.mapValues { Int($0.rounded()) },
            "allowed": s.allowedLabels,
        ]
        if let c = counted { entry["beeminder"] = c }
        if autoStarted {
            entry["autoStarted"] = true
            entry["awaySec"] = Int(awaySeconds.rounded())
        }
        guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        var line = data
        line.append(0x0A)
        if let h = FileHandle(forWritingAtPath: logPath) {
            h.seekToEndOfFile()
            h.write(line)
            h.closeFile()
        } else {
            FileManager.default.createFile(atPath: logPath, contents: line)
        }
    }

    struct RunResult {
        let status: Int32
        let out: String
        let err: String
    }

    static func run(_ path: String, _ args: [String], env: [String: String]?, cwd: String?, timeout: TimeInterval) -> RunResult {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let env = env { p.environment = env }
        if let cwd = cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        let outPipe = Pipe()
        let errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        p.standardInput = FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            return RunResult(status: -1, out: "", err: "\(error)")
        }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        killer.cancel()
        return RunResult(status: p.terminationStatus,
                         out: String(data: outData, encoding: .utf8) ?? "",
                         err: String(data: errData, encoding: .utf8) ?? "")
    }
}
