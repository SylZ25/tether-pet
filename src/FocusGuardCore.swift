import Foundation

// MARK: - Focus guard: pure decision logic (no AppKit, no I/O — testable on its own)
//
// The I/O layer (FocusGuard.swift) feeds observe() once per second with what is in front
// of the user, and carries out the actions it returns.

/// What is in front of the user right now.
enum FocusTarget: Equatable {
    case nothing
    case app(bundleID: String, name: String)
    case page(host: String, path: String, title: String, url: String)
}

enum GuardAction: Equatable {
    /// Pet should complain. `again` = repeated reminder for the same visit; `isApp` = an app rather than a website.
    case nag(label: String, again: Bool, offTask: Bool, isApp: Bool)
    /// Hide this app's windows.
    case hide(bundleID: String, label: String)
    /// Ask the model whether this page is related to the task. Answer with recordVerdict(key:relevant:).
    case judge(key: String, title: String, url: String)
}

struct FocusRules {
    var distractingApps: Set<String> = []
    /// Apps the I/O layer reports as "game:<id>" count as distracting too.
    var watchGames = true
    var hideApps = true
    var appGraceSec: Double = 5
    var appHideAfterSec: Double = 30
    var distractingSites: [String] = []
    var ambiguousSites: [String] = []
    var allowedSites: [String] = []
    var siteGraceSec: Double = 15
    var ambiguousJudgeAfterSec: Double = 20
    var ambiguousFallbackGraceSec: Double = 120
    var unknownJudgeAfterSec: Double = 60
    var nagRepeatSec: Double = 45
}

struct FocusSummary {
    var task: String
    var slips: Int
    var distractedSeconds: Double
    var secondsByLabel: [String: Double]
    var allowedLabels: [String]

    var topLabels: [String] {
        secondsByLabel.sorted { $0.value > $1.value }.map { $0.key }
    }
}

enum FocusSites {
    static let friendlyNames: [String: String] = [
        "xiaohongshu.com": "Xiaohongshu", "weibo.com": "Weibo", "weibo.cn": "Weibo",
        "douyin.com": "Douyin", "kuaishou.com": "Kuaishou", "bilibili.com": "Bilibili",
        "zhihu.com": "Zhihu", "youtube.com": "YouTube", "douban.com": "Douban",
        "tieba.baidu.com": "Tieba", "hupu.com": "Hupu", "v.qq.com": "Tencent Video",
        "iqiyi.com": "iQIYI", "youku.com": "Youku", "mgtv.com": "MangoTV",
        "x.com": "X", "twitter.com": "Twitter", "reddit.com": "Reddit",
        "instagram.com": "Instagram", "tiktok.com": "TikTok", "netflix.com": "Netflix",
        "facebook.com": "Facebook", "threads.net": "Threads", "bsky.app": "Bluesky",
        "twitch.tv": "Twitch", "huya.com": "Huya", "douyu.com": "Douyu",
        "nga.cn": "NGA", "ngabbs.com": "NGA",
        "steamcommunity.com": "Steam", "store.steampowered.com": "Steam",
    ]

    static func normalizeHost(_ host: String) -> String {
        var h = host.lowercased()
        if h.hasPrefix("www.") { h.removeFirst(4) }
        return h
    }

    /// Returns the list entry that `host` belongs to (exact match or subdomain).
    static func match(_ host: String, in list: [String]) -> String? {
        for raw in list {
            let entry = normalizeHost(raw.trimmingCharacters(in: .whitespaces))
            if entry.isEmpty { continue }
            if host == entry || host.hasSuffix("." + entry) { return entry }
        }
        return nil
    }

    static func label(for entry: String) -> String {
        friendlyNames[entry] ?? entry
    }
}

final class FocusGuardCore {
    let rules: FocusRules
    let task: String
    /// Set to false by the I/O layer when the model can't be reached; ambiguous pages then use the fallback grace.
    var judgeAvailable: Bool

    private(set) var slips = 0
    private(set) var distractedSeconds: Double = 0
    private(set) var secondsByLabel: [String: Double] = [:]
    private(set) var allowedLabels: [String] = []

    private var sessionAllowed: Set<String> = []
    private var verdicts: [String: Bool] = [:]
    private var failedJudges: Set<String> = []
    private var judgeRequested: Set<String> = []

    /// A continuous spell on one distracting app or site. Only the time spent on distracting
    /// targets accumulates; a page of the same site that is still waiting for a verdict pauses it,
    /// anything else (work, a relevant page) ends it.
    private struct Stretch {
        let key: String
        let label: String
        var seconds: Double = 0
        var segmentStart: Date?
        var pausedAt: Date?
        var counted = false
        var hidden = false
        var lastNag: Date?

        var isApp: Bool { key.hasPrefix("app:") }
        func total(at now: Date) -> Double {
            seconds + (segmentStart.map { max(0, now.timeIntervalSince($0)) } ?? 0)
        }
    }
    private var stretch: Stretch?

    // Current page: used for judge timing.
    private var pageKey: String?
    private var pageSince = Date()

    // Last nag, so a click on the pet right after it can allow that target.
    private(set) var lastNagAt: Date?
    private var lastNagAllowKey: String?
    private var lastNagLabel = ""
    private var lastNagWasCounted = false
    private var lastClosed: (key: String, label: String, seconds: Double)?

    init(rules: FocusRules, task: String, judgeAvailable: Bool) {
        self.rules = rules
        self.task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        self.judgeAvailable = judgeAvailable && !self.task.isEmpty
    }

    private enum Category {
        case ok
        case distracting(grace: Double, hideBundle: String?)
        case needsJudge(after: Double, key: String, fallbackGrace: Double?)
    }

    private struct Identity {
        /// One app, or one site across its pages.
        let groupKey: String
        let label: String
        let pageKey: String
    }

    private func identity(of target: FocusTarget) -> Identity {
        switch target {
        case .nothing:
            return Identity(groupKey: "none", label: "", pageKey: "none")
        case let .app(bundleID, name):
            return Identity(groupKey: "app:\(bundleID)", label: name, pageKey: "app:\(bundleID)")
        case let .page(host, _, title, _):
            let entry = FocusSites.match(host, in: rules.distractingSites)
                ?? FocusSites.match(host, in: rules.ambiguousSites)
                ?? host
            return Identity(groupKey: "site:\(entry)", label: FocusSites.label(for: entry), pageKey: "page:\(host)|\(title)")
        }
    }

    private func classify(_ target: FocusTarget, _ id: Identity) -> Category {
        if sessionAllowed.contains(id.groupKey) { return .ok }
        switch target {
        case .nothing:
            return .ok
        case let .app(bundleID, _):
            let watched = rules.distractingApps.contains(bundleID) || (rules.watchGames && bundleID.hasPrefix("game:"))
            return watched ? .distracting(grace: rules.appGraceSec, hideBundle: bundleID) : .ok
        case let .page(host, path, _, _):
            if host.isEmpty { return .ok }
            if FocusSites.match(host, in: rules.allowedSites) != nil { return .ok }
            if FocusSites.match(host, in: rules.distractingSites) != nil {
                return .distracting(grace: rules.siteGraceSec, hideBundle: nil)
            }
            if FocusSites.match(host, in: rules.ambiguousSites) != nil {
                if path.isEmpty || path == "/" {
                    return .distracting(grace: rules.siteGraceSec, hideBundle: nil)
                }
                return .needsJudge(after: rules.ambiguousJudgeAfterSec, key: id.pageKey, fallbackGrace: rules.ambiguousFallbackGraceSec)
            }
            return .needsJudge(after: rules.unknownJudgeAfterSec, key: id.pageKey, fallbackGrace: nil)
        }
    }

    func observe(_ target: FocusTarget, now: Date) -> [GuardAction] {
        let id = identity(of: target)
        if id.pageKey != pageKey {
            pageKey = id.pageKey
            pageSince = now
        }
        let pageDwell = now.timeIntervalSince(pageSince)

        switch classify(target, id) {
        case .ok:
            endStretch(now: now)
            return []
        case let .distracting(grace, hideBundle):
            return distracting(id, grace: grace, hideBundle: hideBundle, offTask: false, since: now, now: now)
        case let .needsJudge(after, key, fallbackGrace):
            if let relevant = verdicts[key] {
                if relevant {
                    endStretch(now: now)
                    return []
                }
                // Off-task page: the time already spent on it counts too.
                return distracting(id, grace: 0, hideBundle: nil, offTask: true, since: pageSince, now: now)
            }
            if !judgeAvailable || failedJudges.contains(key) {
                if let fb = fallbackGrace {
                    return distracting(id, grace: fb, hideBundle: nil, offTask: false, since: pageSince, now: now)
                }
                endStretch(now: now)
                return []
            }
            // Waiting for a verdict: hold a stretch on the same site, end any other.
            if stretch?.key == id.groupKey { pauseStretch(now: now) } else { endStretch(now: now) }
            if pageDwell >= after && !judgeRequested.contains(key) {
                judgeRequested.insert(key)
                if case let .page(host, path, title, _) = target {
                    return [.judge(key: key, title: title, url: "https://\(host)\(path)")]
                }
            }
            return []
        }
    }

    private func distracting(_ id: Identity, grace: Double, hideBundle: String?, offTask: Bool, since: Date, now: Date) -> [GuardAction] {
        if stretch?.key != id.groupKey {
            endStretch(now: now)
            stretch = Stretch(key: id.groupKey, label: id.label)
        }
        guard var s = stretch else { return [] }
        if s.segmentStart == nil {
            s.segmentStart = s.pausedAt.map { max($0, since) } ?? since
            s.pausedAt = nil
        }
        let dwell = s.total(at: now)
        var actions: [GuardAction] = []
        if dwell >= grace {
            if !s.counted {
                s.counted = true
                slips += 1
                s.lastNag = now
                noteNag(s, now: now)
                actions.append(.nag(label: s.label, again: false, offTask: offTask, isApp: s.isApp))
            } else if let last = s.lastNag, now.timeIntervalSince(last) >= rules.nagRepeatSec {
                s.lastNag = now
                noteNag(s, now: now)
                actions.append(.nag(label: s.label, again: true, offTask: offTask, isApp: s.isApp))
            }
            if let bundle = hideBundle, rules.hideApps, !s.hidden, dwell >= rules.appHideAfterSec {
                s.hidden = true
                actions.append(.hide(bundleID: bundle, label: s.label))
            }
        }
        stretch = s
        return actions
    }

    private func noteNag(_ s: Stretch, now: Date) {
        lastNagAt = now
        lastNagAllowKey = s.key
        lastNagLabel = s.label
        lastNagWasCounted = true
    }

    private func pauseStretch(now: Date) {
        guard var s = stretch, let start = s.segmentStart else { return }
        s.seconds += max(0, now.timeIntervalSince(start))
        s.segmentStart = nil
        s.pausedAt = now
        stretch = s
    }

    private func endStretch(now: Date) {
        guard let s = stretch else { return }
        stretch = nil
        guard s.counted else { return }
        let d = s.total(at: now)
        distractedSeconds += d
        secondsByLabel[s.label, default: 0] += d
        lastClosed = (s.key, s.label, d)
    }

    func recordVerdict(key: String, relevant: Bool?) {
        if let r = relevant {
            verdicts[key] = r
        } else {
            failedJudges.insert(key)
        }
    }

    /// If the pet nagged within `window` seconds, allow that app/site for the rest of the round
    /// and take back the slip it caused. Returns the label that was allowed.
    func allowLastNagged(now: Date, window: Double) -> String? {
        guard let at = lastNagAt, now.timeIntervalSince(at) <= window, let key = lastNagAllowKey else { return nil }
        sessionAllowed.insert(key)
        if lastNagWasCounted {
            slips = max(0, slips - 1)
            lastNagWasCounted = false
        }
        if key == stretch?.key {
            stretch?.counted = false   // time on it no longer counts
        } else if let lc = lastClosed, lc.key == key {
            // Usually the click on the pet already ended the stretch and counted its time: take it back.
            distractedSeconds = max(0, distractedSeconds - lc.seconds)
            let left = (secondsByLabel[lc.label] ?? 0) - lc.seconds
            secondsByLabel[lc.label] = left > 0.5 ? left : nil
            lastClosed = nil
        }
        allowedLabels.append(lastNagLabel)
        lastNagAt = nil
        lastNagAllowKey = nil
        return lastNagLabel
    }

    /// Pause: end the current stretch so paused time isn't counted.
    func suspend(now: Date) {
        endStretch(now: now)
        pageKey = nil
    }

    func finish(now: Date) -> FocusSummary {
        endStretch(now: now)
        return FocusSummary(task: task, slips: slips, distractedSeconds: distractedSeconds,
                            secondsByLabel: secondsByLabel, allowedLabels: allowedLabels)
    }
}
