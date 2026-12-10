import Foundation

// MARK: - UI text (English / 中文)
//
// L10n.t("key", ["n": "3"]) looks the key up in the current language and fills {n}-style placeholders.
// A value may be a list: one entry is picked at random (poke reactions, reminders).
// A sprite pack can change the pet's voice with sprites/lines.json, either flat
//   { "poke": ["Hi!", "Back to it?"] }
// or per language
//   { "en": { "poke": [...] }, "zh": { "poke": [...] } }
// Keys missing there fall back to the built-in text below.

enum L10n {
    enum Lang: String { case en, zh }

    /// "auto" (follow macOS), "en" or "zh".
    static var preference = "auto"

    static var lang: Lang {
        switch preference {
        case "en": return .en
        case "zh": return .zh
        default:
            let first = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return first.hasPrefix("zh") ? .zh : .en
        }
    }

    private static var overrides: [String: Any] = [:]
    private static var overridesByLang: [String: [String: Any]] = [:]

    /// Loads sprites/lines.json if there is one (and forgets the previous pack's lines).
    static func loadOverrides(from path: String) {
        overrides = [:]
        overridesByLang = [:]
        guard let data = FileManager.default.contents(atPath: path),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        for (k, v) in json {
            if (k == "en" || k == "zh"), let sub = v as? [String: Any] {
                overridesByLang[k] = sub
            } else {
                overrides[k] = v
            }
        }
    }

    static func t(_ key: String, _ args: [String: String] = [:]) -> String {
        let raw = overridesByLang[lang.rawValue]?[key] ?? overrides[key]
            ?? (lang == .zh ? zh[key] : en[key]) ?? en[key] ?? key
        var s: String
        if let list = raw as? [String] {
            s = list.randomElement() ?? key
        } else {
            s = (raw as? String) ?? key
        }
        for (k, v) in args {
            // Chinese: "还在 Discord？" keeps the spaces around a Latin name, "还在微信？" drops them.
            if lang == .zh, let f = v.unicodeScalars.first, let l = v.unicodeScalars.last {
                if isCJK(f) { s = s.replacingOccurrences(of: " {\(k)}", with: "{\(k)}") }
                if isCJK(l) { s = s.replacingOccurrences(of: "{\(k)} ", with: "{\(k)}") }
            }
            s = s.replacingOccurrences(of: "{\(k)}", with: v)
        }
        return lang == .zh ? FocusGuard.tidy(s) : s
    }

    private static func isCJK(_ u: Unicode.Scalar) -> Bool {
        (0x3000...0x9FFF).contains(u.value) || (0xFF00...0xFFEF).contains(u.value)
    }

    /// Two-step lines are written "first\nsecond".
    static func pair(_ key: String, _ args: [String: String] = [:]) -> (String, String) {
        let parts = t(key, args).components(separatedBy: "\n")
        return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        t(n == 1 ? one : many, ["n": "\(n)"])
    }

    // MARK: English

    private static let en: [String: Any] = [
        // Pomodoro card
        "card.focus": "Focus", "card.short": "Short", "card.long": "Long",
        "card.rounds": "{n} rounds", "card.round": "{n} round",
        "card.start_focus": "Start Focus", "card.start_break": "Start Break",
        "card.pause": "Pause", "card.resume": "Resume",
        "card.import_hint": "Click to import local music…",
        "tip.settings": "Timer settings", "tip.reset": "Reset round", "tip.skip": "Skip phase",
        "tip.import": "Import local music or folder", "tip.prev": "Previous track", "tip.play": "Play / Pause",
        "tip.next": "Next track", "tip.mode": "Cycle play mode", "tip.track": "Pick a track", "tip.volume": "Volume",
        "mode.list": "Repeat all", "mode.single": "Repeat one", "mode.shuffle": "Shuffle",

        // Agent box & bubbles
        "agents.needs_you": "Needs you", "agents.error": "Error", "agents.active": "{n} active",
        "agents.row.waiting": "Your turn!", "agents.row.error": "Error", "agents.row.done": "Done",
        "agents.row.typing": "Working", "agents.row.thinking": "Thinking",
        "agent.thinking": "Thinking…", "agent.continue": "Still thinking…",
        "agent.question": "Over here — pick an option", "agent.permission": "Needs your OK",
        "agent.review": "Plan ready — take a look", "agent.ready": "Done — your turn",
        "agent.error": "Something went wrong", "agent.stuck": "Got stuck…",
        "agent.edit": "Writing code", "agent.command": "Running a command", "agent.read": "Reading",
        "agent.work": "Working", "agent.done": "Done — next step?",
        "agent.wait_timeout": "Waiting for your OK?", "agent.dir_active": "Working…",
        "agent.dir_done": "Done — take a look",

        // Status bar menu
        "menu.pause_timer": "Pause Timer", "menu.resume_timer": "Resume Timer",
        "menu.start_focus": "Start Focus", "menu.start_break": "Start Break",
        "menu.mode_agents": "Agent Monitor Mode", "menu.mode_pomodoro": "Pomodoro Mode (Focus Guard + Local Music)",
        "menu.import_music": "Import Music / Folder…",
        "menu.guard": "Focus Guard", "menu.guard_enabled": "Enabled", "menu.ask_task": "Ask Task Before Focus",
        "menu.judge": "LLM Page Judge", "menu.judge_off": "Off", "menu.api_key": "API Key…",
        "menu.beeminder": "Beeminder…", "menu.current_round": "Current Round", "menu.task": "Task: {task}",
        "menu.slips": "{n} slips", "menu.slip": "{n} slip",
        "menu.edit_rules": "Edit Settings (JSON)…", "menu.focus_log": "Focus Log…",
        "menu.agents": "Coding Agents", "menu.copy_hooks": "Copy Claude Code Hook Config",
        "menu.open_agents": "Open Agents Folder…",
        "menu.sprites": "Sprites (Custom Skin)", "menu.open_sprites": "Open Custom Sprites Folder…",
        "menu.reload_sprites": "Reload Sprites",
        "menu.preview": "Preview Pose", "menu.preview_idle": "Idle", "menu.preview_typing": "Typing",
        "menu.preview_alert": "Alert (×)", "menu.preview_exclaim": "Exclaim (!)", "menu.preview_question": "Question (?)",
        "menu.bubble": "Show Status Bubble", "menu.click_through": "Click-Through (Hold ⌥ to Drag)",
        "menu.size_small": "Size: Small (140px)", "menu.size_medium": "Size: Medium (180px)",
        "menu.size_large": "Size: Large (220px)",
        "menu.language": "Language", "menu.lang_auto": "Follow System",
        "menu.login": "Launch at Login", "menu.about": "About Tether",
        "login.on": "Tether will start when you log in",
        "login.on_move": "Login item added — move Tether.app to Applications first, or it stops working when build/ is cleaned",
        "login.off": "Tether won't start at login anymore",
        "login.approve": "Allow Tether in System Settings → General → Login Items",
        "login.failed": "Couldn't change the login item: {error}",
        "about.credits": "A desktop companion that keeps you on task.",
        "menu.quit": "Quit Tether",

        // Pomodoro settings & playlist menus
        "pomo.preset_classic": "25 / 5 min (classic)", "pomo.preset_deep": "50 / 10 min (deep focus)",
        "pomo.preset_45": "45 / 10 min", "pomo.custom": "Custom Durations…",
        "pomo.chime": "Chime When Done", "pomo.pause_music": "Pause Music During Breaks",
        "pomo.auto_break": "Start Break Automatically", "pomo.auto_focus": "Start Focus Automatically After Break",
        "pomo.reset_count": "Reset Completed Rounds",
        "playlist.import": "Import Songs or Folder…", "playlist.clear": "Clear Playlist",
        "custom.title": "Custom Pomodoro Durations", "custom.info": "Minutes for focus / short break / long break:",
        "btn.save": "Save", "btn.cancel": "Cancel", "btn.start": "Start",

        // Settings file
        "settings.syntax_line": "focus-guard.json has a mistake on line {line} — still using the last working settings",
        "settings.syntax": "focus-guard.json has a mistake — still using the last working settings",
        "settings.not_object": "focus-guard.json should be one { … } object — still using the last working settings",
        "settings.bad_value": "focus-guard.json: \"{key}\" has the wrong kind of value — still using the last working settings",
        "settings.empty": "focus-guard.json is empty — still using the last working settings",
        "settings.not_saved": "Not saved: {problem}",
        "settings.fixed": "Settings file fixed and reloaded",
        "settings.quotes_fixed": "Turned “smart quotes” in focus-guard.json back into plain quotes",

        // Pet lines
        "poke": ["Hey! Ready to lock in?", "Need a quick break or starting a round?",
                 "Stay tethered — you've got this!", "Did you drink water yet?", "Eyes on the task!"],
        "welcome.1": "Hi, I'm Tether! Hover the card below and hit Start Focus.",
        "welcome.2": "Everything else lives in the menu bar icon ↗ — click me any time.",
        "notice.autostart_cancelled": "Auto-start cancelled",
        "notice.allowed": "Won't nag about {label} this round",
        "notice.pause_limit": "Pauses last up to {n} min, then the timer carries on",
        "notice.pause_over_focus": "Pause is over — back to focus",
        "notice.pause_over_break": "Pause is over — back to the break",
        "notice.focus_done": "Time's up! Nice work — take a break.",
        "notice.break_done": "Break's over. Ready for the next round?",
        "notice.autostart": "Focus starts in {n}s — click me to cancel",
        "notice.sprites_reloaded": "Sprites reloaded",
        "notice.api_key_removed": "API key removed",
        "notice.bee_disconnected": "Beeminder disconnected",
        "notice.connecting": "Connecting…",
        "notice.testing_judge": "Testing LLM judge…",
        "notice.hooks_copied": "Hook config copied — paste it into ~/.claude/settings.json",
        "bubble.break": "Take a breather — maybe drink some water.",
        "bubble.paused_limit": "Paused — resumes in {n} min",
        "bubble.paused": "Paused — continue when you're ready",
        "bubble.focus_finished": "Time's up! Take a break.",
        "bubble.break_finished": "Break's over — next round?",
        "preview.typing": "Preview: typing", "preview.alert": "Preview: error (×)",
        "preview.exclaim": "Preview: waiting / done (!)", "preview.question": "Preview: thinking (?)",

        // Focus task prompt
        "task.title": "What's this focus round for?", "task.placeholder": "Optional",

        // Music
        "music.panel_title": "Choose songs or a music folder",
        "music.panel_message": "Pick audio files (mp3 / m4a / flac / wav…) or a whole folder",
        "music.panel_prompt": "Import",
        "music.none_found": "No supported audio files found (mp3 / m4a / flac / wav / ogg…)",
        "music.imported_folder": "Imported {n} songs from the folder",
        "music.added": "Added {n} songs to the playlist",
        "music.cannot_play": "Can't play this format: {title}",
        "music.no_ffmpeg": "Need ffmpeg to play .{ext} files (brew install ffmpeg)",
        "music.decode_failed": "Couldn't decode: {title}",

        // API key & Beeminder dialogs
        "apikey.title": "LLM API Key (OpenAI / DeepSeek / OpenRouter)",
        "apikey.info": "Not needed for local Ollama (http://127.0.0.1:11434/v1). Leave blank to delete.",
        "apikey.is_set": "Key is set",
        "bee.goal_placeholder": "Goal slug (e.g. pomodoro)",
        "bee.token_is_set": "Token is set", "bee.token_placeholder": "auth_token or auth_token.json",

        // Focus guard
        "guard.started": "Focus started", "guard.started_task": "Focus: {task}",
        "guard.report_clean": "Time's up! Zero slips this round.",
        "guard.report": "Time's up! {slips}, {time}{where}.",
        "guard.slip": "{n} slip", "guard.slips": "{n} slips",
        "guard.lt1min": "<1 min", "guard.min": "{n} min",
        "guard.logged": " Logged to Beeminder.", "guard.not_logged": " Not logged to Beeminder.",
        "guard.away_not_logged": " Mostly away — not logged to Beeminder.",
        "guard.no_automation": "No Automation permission for {name} — skipping tab checks.",
        "guard.hid": "Hid {label} for now.",
        "guard.nag_again": "Still on {label}?", "guard.nag_offtask": "Off-task for \"{task}\"?",
        "guard.nag_app": "Put {label} aside for now", "guard.nag_site": "Save {label} for the break",
        "guard.left": "{n}m left",
        "guard.judge_down": "{judge}: {problem} — skipping page judge.",
        "guard.judge_ok": "{judge} OK",
        "judge.name": "LLM judge",
        "judge.invalid_url": "invalid API URL", "judge.no_key": "API key not set",
        "judge.connection": "connection failed", "judge.bad_key": "invalid API key",
        "judge.balance": "insufficient balance", "judge.unrecognized": "unrecognized reply",
        "judge.no_claude": "claude CLI not found", "judge.login": "login expired", "judge.disabled": "disabled",

        // Beeminder
        "bee.no_token": "Beeminder token not set", "bee.no_goal": "Beeminder goal not set",
        "bee.connected": "Beeminder connected: {title}", "bee.bad_token": "Invalid Beeminder token",
        "bee.goal_not_found": "Beeminder goal not found: {goal}", "bee.unreachable": "Cannot reach Beeminder",
        "bee.error": "Beeminder error ({status})",
        "bee.no_user": "Could not look up username — paste the full auth_token.json",
        "bee.bad_goal_name": "Invalid Beeminder goal name",
        "bee.bad_token_queued": "Invalid Beeminder token — round queued locally",
        "bee.goal_missing_queued": "Beeminder goal not found — round queued locally",
        "bee.a_bit_more": "a bit more",
        "bee.6h": ["Heads up — Beeminder deadline in <6h.\nStart a quick round before the red line catches up!",
                   "Still haven't logged today's goal.\nKnock out one session while you still have buffer."],
        "bee.2h": ["Only {limsum} to stay safe!\nLess than 2 hours left — lock in now!",
                   "Your card is getting nervous…\nSave the red line while there's still time!"],
        "bee.30m": ["RED ALERT! Under 30 minutes left!\n{charge}",
                    "Move it — just {limsum} to go!\nDon't hand Beeminder free money!"],
        "bee.30m_charge": "Your pledge is about to be charged!",
        "bee.30m_charge_amount": "Your {pledge} pledge is about to be charged!",
        "bee.saved": ["Phew — safe for today!\nRed line defended. Take a breather.",
                      "Goal saved! Card stays safe.\nNice work locking in."],
        "bee.derailed": ["{charged}\nShake it off — defend the line tomorrow.",
                         "Oof, the red line won this round.\nReset and come back stronger."],
        "bee.derailed_plain": "Derailed! Beeminder got your pledge.",
        "bee.derailed_amount": "Derailed! Beeminder just charged {pledge}.",
    ]

    // MARK: 中文

    private static let zh: [String: Any] = [
        "card.focus": "专注", "card.short": "短休", "card.long": "长休",
        "card.rounds": "{n} 轮", "card.round": "{n} 轮",
        "card.start_focus": "开始专注", "card.start_break": "开始休息",
        "card.pause": "暂停", "card.resume": "继续",
        "card.import_hint": "点击导入本地音乐…",
        "tip.settings": "计时设置", "tip.reset": "重置本轮", "tip.skip": "跳过当前阶段",
        "tip.import": "导入本地音乐或文件夹", "tip.prev": "上一首", "tip.play": "播放 / 暂停",
        "tip.next": "下一首", "tip.mode": "切换播放模式", "tip.track": "切换歌单曲目", "tip.volume": "音量",
        "mode.list": "顺序循环", "mode.single": "单曲循环", "mode.shuffle": "随机播放",

        "agents.needs_you": "等你确认", "agents.error": "有报错", "agents.active": "{n} 个活跃",
        "agents.row.waiting": "等确认", "agents.row.error": "出错了", "agents.row.done": "搞定",
        "agents.row.typing": "工作中", "agents.row.thinking": "思考中",
        "agent.thinking": "思考中…", "agent.continue": "继续思考中…",
        "agent.question": "看这边，选一下", "agent.permission": "需要你点允许",
        "agent.review": "方案写好了，确认一下", "agent.ready": "弄好了，等你看",
        "agent.error": "出错了", "agent.stuck": "卡住了…",
        "agent.edit": "写代码中", "agent.command": "跑命令中", "agent.read": "翻资料中",
        "agent.work": "干活中", "agent.done": "弄好了，下一步？",
        "agent.wait_timeout": "是不是在等你确认？", "agent.dir_active": "干活中…",
        "agent.dir_done": "搞定，等你看看",

        "menu.pause_timer": "暂停计时", "menu.resume_timer": "继续计时",
        "menu.start_focus": "开始专注", "menu.start_break": "开始休息",
        "menu.mode_agents": "Agent 监控模式", "menu.mode_pomodoro": "番茄钟模式（专注防摸鱼 + 本地音乐）",
        "menu.import_music": "导入音乐 / 文件夹…",
        "menu.guard": "专注防摸鱼", "menu.guard_enabled": "启用", "menu.ask_task": "开始前询问本轮任务",
        "menu.judge": "AI 网页判题", "menu.judge_off": "关闭", "menu.api_key": "API Key…",
        "menu.beeminder": "Beeminder…", "menu.current_round": "本轮", "menu.task": "任务：{task}",
        "menu.slips": "溜号 {n} 次", "menu.slip": "溜号 {n} 次",
        "menu.edit_rules": "编辑设置（JSON）…", "menu.focus_log": "专注日志…",
        "menu.agents": "编程 Agent", "menu.copy_hooks": "复制 Claude Code hook 配置",
        "menu.open_agents": "打开 agents 文件夹…",
        "menu.sprites": "皮肤（自定义角色）", "menu.open_sprites": "打开自定义皮肤文件夹…",
        "menu.reload_sprites": "重新加载皮肤",
        "menu.preview": "预览动作", "menu.preview_idle": "待机", "menu.preview_typing": "打字",
        "menu.preview_alert": "出错 (×)", "menu.preview_exclaim": "提醒 (!)", "menu.preview_question": "思考 (?)",
        "menu.bubble": "显示状态气泡", "menu.click_through": "鼠标穿透（按住 ⌥ 拖动）",
        "menu.size_small": "尺寸：小（140px）", "menu.size_medium": "尺寸：中（180px）",
        "menu.size_large": "尺寸：大（220px）",
        "menu.language": "语言 Language", "menu.lang_auto": "跟随系统",
        "menu.login": "开机自动启动", "menu.about": "关于 Tether",
        "login.on": "以后登录时会自动打开 Tether",
        "login.on_move": "已加入登录项。建议先把 Tether.app 挪进「应用程序」，否则清理 build/ 后会失效",
        "login.off": "已取消开机自动启动",
        "login.approve": "请在 系统设置 → 通用 → 登录项 里允许 Tether",
        "login.failed": "设置登录项失败：{error}",
        "about.credits": "帮你专注的桌面小伙伴。",
        "menu.quit": "退出 Tether",

        "pomo.preset_classic": "25 / 5 分钟（经典）", "pomo.preset_deep": "50 / 10 分钟（深度专注）",
        "pomo.preset_45": "45 / 10 分钟", "pomo.custom": "自定义时长…",
        "pomo.chime": "结束提示音", "pomo.pause_music": "休息时自动暂停音乐",
        "pomo.auto_break": "专注后自动开始休息", "pomo.auto_focus": "休息后自动开始专注",
        "pomo.reset_count": "重置已完成轮数",
        "playlist.import": "导入本地歌曲或文件夹…", "playlist.clear": "清空歌单",
        "custom.title": "自定义番茄钟时长", "custom.info": "按「专注 / 短休 / 长休」顺序填写分钟数：",
        "btn.save": "保存", "btn.cancel": "取消", "btn.start": "开始",

        "settings.syntax_line": "focus-guard.json 第 {line} 行有错，先沿用上次能用的设置",
        "settings.syntax": "focus-guard.json 格式有错，先沿用上次能用的设置",
        "settings.not_object": "focus-guard.json 应该是一个 { … } 对象，先沿用上次能用的设置",
        "settings.bad_value": "focus-guard.json 里「{key}」的值类型不对，先沿用上次能用的设置",
        "settings.empty": "focus-guard.json 是空的，先沿用上次能用的设置",
        "settings.not_saved": "没有保存：{problem}",
        "settings.fixed": "设置文件已修好并重新加载",
        "settings.quotes_fixed": "已把 focus-guard.json 里的中文弯引号改回英文直引号",

        "poke": ["准备开工了吗？", "要休息一下，还是开始一轮？", "稳住，你可以的！", "今天喝水了吗？", "盯住手上的任务！"],
        "welcome.1": "你好，我是 Tether！把鼠标移到下面的卡片上，点「开始专注」。",
        "welcome.2": "其他设置都在右上角菜单栏图标里 ↗，随时可以戳我。",
        "notice.autostart_cancelled": "已取消自动开始",
        "notice.allowed": "本轮不再提醒 {label}",
        "notice.pause_limit": "暂停最多 {n} 分钟，到点自动继续",
        "notice.pause_over_focus": "暂停时间到，继续专注",
        "notice.pause_over_break": "暂停时间到，继续休息",
        "notice.focus_done": "时间到！辛苦了，去休息一下吧",
        "notice.break_done": "休息结束，准备下一轮专注吗？",
        "notice.autostart": "{n} 秒后开始专注，点我取消",
        "notice.sprites_reloaded": "皮肤已重新加载",
        "notice.api_key_removed": "API Key 已删除",
        "notice.bee_disconnected": "已断开 Beeminder",
        "notice.connecting": "连接中…",
        "notice.testing_judge": "正在测试 AI 判题…",
        "notice.hooks_copied": "hook 配置已复制，粘贴进 ~/.claude/settings.json 即可",
        "bubble.break": "休息一会儿，喝口水吧",
        "bubble.paused_limit": "暂停中，{n} 分钟后自动继续",
        "bubble.paused": "暂停中，准备好再继续",
        "bubble.focus_finished": "时间到！休息一下吧",
        "bubble.break_finished": "休息结束，开下一轮吗？",
        "preview.typing": "预览：打字中", "preview.alert": "预览：出错提醒 (×)",
        "preview.exclaim": "预览：等待 / 完成提醒 (!)", "preview.question": "预览：思考 (?)",

        "task.title": "这轮专注做什么？", "task.placeholder": "可不填",

        "music.panel_title": "选择本地歌曲或音乐文件夹",
        "music.panel_message": "可多选音频文件（mp3 / m4a / flac / wav…），或直接选整个文件夹",
        "music.panel_prompt": "导入",
        "music.none_found": "没找到支持的音频文件（支持 mp3 / m4a / flac / wav / ogg…）",
        "music.imported_folder": "已导入文件夹里的 {n} 首歌",
        "music.added": "已添加 {n} 首歌到歌单",
        "music.cannot_play": "这首歌的格式播不了：{title}",
        "music.no_ffmpeg": "播放 .{ext} 需要 ffmpeg（brew install ffmpeg）",
        "music.decode_failed": "解码失败：{title}",

        "apikey.title": "大模型 API Key（OpenAI / DeepSeek / OpenRouter）",
        "apikey.info": "用本地 Ollama（http://127.0.0.1:11434/v1）时不需要。留空即删除。",
        "apikey.is_set": "已设置",
        "bee.goal_placeholder": "目标 slug（如 pomodoro）",
        "bee.token_is_set": "已设置 Token", "bee.token_placeholder": "auth_token 或 auth_token.json 全文",

        "guard.started": "专注开始", "guard.started_task": "专注：{task}",
        "guard.report_clean": "时间到！这轮一次都没溜号。",
        "guard.report": "时间到！{slips}，共 {time}{where}。",
        "guard.slip": "溜号 {n} 次", "guard.slips": "溜号 {n} 次",
        "guard.lt1min": "不到 1 分钟", "guard.min": "{n} 分钟",
        "guard.logged": "已记到 Beeminder。", "guard.not_logged": "没有记到 Beeminder。",
        "guard.away_not_logged": "大部分时间不在电脑前，没有记到 Beeminder。",
        "guard.no_automation": "没有 {name} 的自动化权限，跳过网页检查。",
        "guard.hid": "先帮你把 {label} 收起来了。",
        "guard.nag_again": "还在 {label}？", "guard.nag_offtask": "这和「{task}」有关吗？",
        "guard.nag_app": "先把 {label} 放一放", "guard.nag_site": "{label} 留到休息再看",
        "guard.left": "还剩 {n} 分钟",
        "guard.judge_down": "{judge}：{problem}，暂停网页判题。",
        "guard.judge_ok": "{judge} 正常",
        "judge.name": "AI 判题",
        "judge.invalid_url": "API 地址无效", "judge.no_key": "没有设置 API Key",
        "judge.connection": "连接失败", "judge.bad_key": "API Key 无效",
        "judge.balance": "余额不足", "judge.unrecognized": "回复无法识别",
        "judge.no_claude": "找不到 claude 命令", "judge.login": "登录已过期", "judge.disabled": "已关闭",

        "bee.no_token": "没有设置 Beeminder Token", "bee.no_goal": "没有设置 Beeminder 目标",
        "bee.connected": "Beeminder 已连接：{title}", "bee.bad_token": "Beeminder Token 无效",
        "bee.goal_not_found": "找不到 Beeminder 目标：{goal}", "bee.unreachable": "连不上 Beeminder",
        "bee.error": "Beeminder 出错（{status}）",
        "bee.no_user": "查不到用户名，请粘贴完整的 auth_token.json",
        "bee.bad_goal_name": "Beeminder 目标名无效",
        "bee.bad_token_queued": "Beeminder Token 无效，本轮先存在本地",
        "bee.goal_missing_queued": "找不到 Beeminder 目标，本轮先存在本地",
        "bee.a_bit_more": "一点点",
        "bee.6h": ["Beeminder 离截止不到 6 小时了。\n趁红线还没追上，先来一轮！",
                   "今天的目标还没打卡。\n趁还有余量，先完成一轮吧。"],
        "bee.2h": ["还差 {limsum} 才安全！\n不到 2 小时了，现在就开始！",
                   "你的信用卡开始紧张了…\n趁还来得及，守住红线！"],
        "bee.30m": ["红色警报！只剩不到 30 分钟！\n{charge}",
                    "快动起来，只差 {limsum}！\n别白白把钱送给 Beeminder！"],
        "bee.30m_charge": "马上就要扣款了！",
        "bee.30m_charge_amount": "{pledge} 马上就要扣了！",
        "bee.saved": ["呼，今天安全了！\n红线守住了，歇口气吧。",
                      "目标保住了！卡里的钱也保住了。\n干得漂亮。"],
        "bee.derailed": ["{charged}\n别灰心，明天再守住红线。",
                         "这次红线赢了。\n调整一下，下次再来。"],
        "bee.derailed_plain": "脱轨了！Beeminder 扣了罚金。",
        "bee.derailed_amount": "脱轨了！Beeminder 刚扣了 {pledge}。",
    ]
}
