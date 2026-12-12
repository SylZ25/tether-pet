# Tether

**A lightweight, native macOS desktop companion built for ADHD brains and developers — combining a high-pressure Pomodoro timer, distracting app & game guard, LLM off-task page judge, anti-cheat Beeminder integration, local music player, AI coding agent monitor, and custom sprites in one tiny Swift app.**

[中文文档](README_zh.md)

---

## Why Tether?

Most productivity tools fail ADHD brains in two ways:
1. **Out of sight, out of mind** — minimize the app and you forget it exists.
2. **All-or-nothing blocking** — blocking YouTube or Bilibili completely breaks studying, while leaving them open invites a 2-hour rabbit hole.

**Tether** sits quietly on your desktop as a visual anchor: pure Swift + Cocoa, zero third-party dependencies, no Electron, no `sudo`, and never touches `/etc/hosts`.

---

## Full Feature List

### 1. Focus Guard (App, Game & Browser Monitoring)
- **Distracting App Auto-Hiding (5s Warn → 30s Auto-Hide)**: Automatically hides distracting apps the moment a focus round starts (preconfigured with Discord, Telegram, WhatsApp, Slack, Messages, WeChat, QQ, Steam, and Bilibili; fully customizable via Bundle IDs). If you sneak back into one during focus, Tether warns you after **5 seconds** (`appGraceSec`) — and if you still haven't left after **30 seconds** (`appHideAfterSec`), it forcibly hides the app again (without killing it or losing unsent messages).
- **Automatic Game Detection**: Detects games launched from Steam libraries (`/steamapps/`) or macOS App Store `games` category automatically — no need to list every game manually.
- **Zero-Extension Browser Tab Monitoring**: Reads the active tab URL & title in **Chrome, Safari, Edge, Brave, Vivaldi, Arc and Chromium** via AppleScript *only while a focus timer is running*. Other Chromium-based browsers can be added by Bundle ID (`extraChromiumBrowsers`).
- **3-Tier Website Classification + LLM Page Judge**:
  - **Hard-blocked sites** (X/Twitter, Reddit, Instagram, TikTok, Facebook, Threads, Netflix, Twitch, Xiaohongshu, Weibo, etc.): flagged immediately after a short grace period.
  - **Ambiguous sites** (YouTube, Bilibili, Zhihu): homepages count as distracting immediately; specific video/article pages are judged after 20s against your declared round task.
  - **Unknown sites**: judged after 60s of dwell time.
  - **Flexible LLM Backends**: Works with any OpenAI-compatible API (**OpenAI, DeepSeek, OpenRouter**), **local Ollama** (100% free & offline, no API key required), or local **Claude CLI**.
- **20-Second Forgiveness / Appeal**: Falsely flagged while researching? Click the pet within 20 seconds of a reminder to allow that app/site for the rest of the round and refund the slip and distracted time.
- **Session Summary & Local Log**: Reports slip count, distracted duration, and top offending apps/sites at the end of each round, appending structured JSON records to `~/.tether/focus-log.jsonl`.

### 2. High-Pressure Pomodoro Flow
- **Hover-to-Expand Glass Card**: Collapses to a sleek minimal countdown bar while you work; hover to expand full timer controls and the music player.
- **Anti-Procrastination Loop**:
  - Auto-starts breaks when focus ends (`autoStartBreak`).
  - Auto-starts the next focus round after a 10-second cancellable countdown (`autoStartFocus`).
  - Caps pause duration (`pauseMaxMin`, default 5 min) so a quick pause doesn't turn into a 3-hour disappearance.
- **macOS Shortcuts Sync**: Automatically runs `Tether Focus On` / `Tether Focus Off` Shortcuts when focus starts, pauses, or ends — great for toggling Apple Focus Mode across Mac & iOS.
- **Customizable Presets**: Built-in presets (25/5, 50/10, etc.), custom durations, long break intervals, and optional chime notifications.

### 3. Anti-Cheat Beeminder Integration

> **What is [Beeminder](https://www.beeminder.com)?**
> Beeminder is a goal-tracking tool with real financial stakes ("commitment contracts"). You set a daily/weekly target rate plotted as a "bright red line" — if you fall off track (*derail*), Beeminder automatically charges your card, and the pledge escalates each time ($5 → $10 → $30 → …). Tether pairs directly with Beeminder so your focus sessions carry real consequences — and makes sure you can't cheat yourself.

- **Qualified Rounds Only**: Automatically posts `+1` datapoints to your Beeminder goal only when a round meets the minimum duration (`beeminderMinRoundMin`) and stays under the slip budget (`beeminderMaxSlipMin`).
- **AFK / Idle Protection**: For auto-started rounds, checks keyboard/mouse idle time via `CGEventSource` — if you were away for more than half the round, it won't count.
- **Offline Queue & Idempotent Retries**: Queues datapoints locally (`beeminder-queue.json`) with unique `requestid`s so network hiccups never lose or duplicate a datapoint.
- **Tiered Deadline Nudges**: Polls your goal status and nudges you at **6 hours, 2 hours, and 30 minutes** before derailment, celebrates when you save the red line, and calls out derailments.
- **Easy Setup**: Paste either your bare `auth_token` or the entire `auth_token.json` page from Beeminder.

### 4. Built-in Local Music Player
- **Drag & Drop or Folder Import**: Import a local music folder or drag audio files/folders straight onto the Pomodoro card.
- **Wide Format Support**: Plays `MP3`, `M4A`, `WAV`, `FLAC`, `AAC`, `AIFF`, `ALAC`, `CAF`, `MP4` natively (plus cached transcoding support for `OGG`, `OPUS`, `WEBM`, `WMA`).
- **Full Playback Controls**: Track selector popup, scrubbable progress bar, volume slider, list/single/shuffle modes, and optional "pause music on break".

### 5. AI Coding Agent Monitor
- **Dedicated Mode + Side Panel**: Watch any number of coding agents in real time. In Pomodoro mode, a compact glass `AGENTS` status card appears automatically whenever an agent is active and hides when idle.
- **Live States**: Visually distinguishes *thinking*, *working/typing*, *waiting for approval*, *error*, and *done* via both the status card and pet poses.
- **Built-in hook, no Node needed**: `Tether hook <agent> <event>` writes an agent's status. Claude Code is one menu click away (see [Coding Agents](#coding-agents)); anything else can write a small JSON file; agents without hooks (Codex by default) are picked up by watching their session folder.

### 6. Native Desktop Pet Experience & Custom Skins
- **Alpha-Masked Hit Testing**: Clicks pass straight through transparent areas around the pet; only opaque pixels catch clicks.
- **Click-Through Mode**: Enable click-through so the pet never blocks your work — hold `⌥ Option` anytime to drag it elsewhere.
- **Polished Customization**: Toggle status bubbles, switch between 3 sizes (`140px` / `180px` / `220px`), preview poses, or poke the pet for quick reactions.
- **Bring Your Own Character**: Drop 6 transparent PNGs into `~/.tether/sprites/` and hit **Reload Sprites** — no rebuild needed. Add a `lines.json` to give the character its own voice.
- **English & 中文**: Follows the macOS language by default; switch any time from the menu (**Language**).
- **Launch at Login**: one click in the menu bar menu (uses macOS's own login items; install into `/Applications` first).

---

## Quick Start

### Requirements
- macOS 13.0+ on Apple silicon or Intel (one universal app runs on both)
- Xcode Command Line Tools (`xcode-select --install`)

### Build & Run

```bash
git clone https://github.com/SylZ25/tether-pet.git
cd tether-pet
./build.sh
open build/Tether.app
```

To install into `/Applications/Tether.app`:

```bash
./build.sh --install
open /Applications/Tether.app
```

`./build.sh` builds a universal app (Apple silicon + Intel), which takes about twice as long; add `--native` to build only for your own Mac while developing.

> **Permissions**: On your first focus round with a browser open, macOS will prompt for Automation permission so Tether can read the active tab URL & title. Tether never reads browser tabs outside of active focus rounds.

> **Got a prebuilt `Tether.app` from someone else?** It is ad-hoc signed, so Gatekeeper blocks the first launch. Right-click the app → **Open** → **Open**, or run `xattr -dr com.apple.quarantine /Applications/Tether.app`. Building it yourself avoids this.

---

## Bring Your Own Character (Custom Sprites)

Tether ships with a minimal geometric companion by default. To swap in any character, mascot, or pixel pet:

1. Click the Tether menu bar icon → **Sprites (Custom Skin) → Open Custom Sprites Folder…** (`~/.tether/sprites/`).
2. Drop transparent PNG files using these filenames:
   - `idle.png` — default resting pose
   - `left.png` / `right.png` — active / typing animation frames
   - `backspace.png` — alert / error / app hidden
   - `exclaim.png` — reminder / deadline / start
   - `question.png` — thinking / asking
   - `menubar.png` *(optional)* — custom menu bar icon
3. Click **Sprites → Reload Sprites**.

**Giving the character a voice (optional).** Put a `lines.json` next to the PNGs to replace any of the pet's lines. Values can be a single string or a list (one is picked at random); `{placeholders}` are filled in. Use a flat object, or split by language:

```json
{
  "en": {
    "poke": ["Hm? Need something?", "Back to work, partner."],
    "bubble.break": "Stretch a little!",
    "agent.done": "All done — come look!"
  },
  "zh": {
    "poke": ["嗯？找我吗？", "继续加油吧！"]
  }
}
```

Every key is listed in [`src/Strings.swift`](src/Strings.swift); anything you leave out keeps the built-in text.

---

## Coding Agents

Tether shows an agent while `~/.tether/agents/<id>.json` says it is busy, or while a watched folder changes.

**Claude Code** — menu bar icon → **Coding Agents → Copy Claude Code Hook Config**, then merge the copied `"hooks"` block into `~/.claude/settings.json`. It calls the app's own binary, e.g.

```bash
/Applications/Tether.app/Contents/MacOS/Tether hook claude typing
```

(Copy the config again if you move the app: the path is baked in.)

**Other agents with hooks** — call `Tether hook <agent> <event>` from their hooks. Events: `thinking`, `typing` (before a tool runs), `post_tool`, `error`, `waiting` (needs approval / a choice), `done`, `idle`. The hook's JSON payload on stdin is read when present (tool name, notification type…).

**Anything else** — write the file yourself:

```json
{ "label": "My Agent", "state": "typing", "detail": "Refactoring…", "ts": 1765300000000 }
```

`state` is one of `thinking`, `typing`, `waiting`, `backspace` (error), `done`, `idle`; `ts` is Unix time in **milliseconds**. Optional: `reason` (a key like `edit`, `command`, `permission` that the pet turns into a localized line), `waitAfterMs` (treat a long `typing` as "waiting for you"). Stale states expire on their own.

**Agents without hooks** — list their working folders in `focus-guard.json`; Tether shows them as working while files there change:

```json
"agentWatchDirs": [
  { "label": "Codex", "dir": "~/.codex/sessions", "depth": 4 }
]
```

---

## Configuration

All local data and settings live in `~/.tether/` (created on first launch; set `TETHER_HOME` to use another folder):

| File | Purpose |
| --- | --- |
| `~/.tether/focus-guard.json` | Distracting apps (Bundle IDs), site lists, grace periods, LLM endpoint/model, Beeminder thresholds, Shortcuts names, extra browsers, watched agent folders. Open it from **Focus Guard → Edit Settings (JSON)…**; saved edits apply within a couple of seconds. A typo never wipes your rules: Tether keeps the last working settings, tells you which line is wrong, and fixes “smart quotes” on its own. See [`examples/focus-guard.example.json`](examples/focus-guard.example.json). |
| `~/.tether/api-key` | Optional API key (`chmod 600`) for OpenAI / DeepSeek / OpenRouter. Not needed for local Ollama. |
| `~/.tether/beeminder-token` | Optional Beeminder auth token (`chmod 600`). |
| `~/.tether/pomodoro.json` | Timer durations, music directory, volume, playback preferences, plus language, pet size, bubble / click-through and window position. |
| `~/.tether/focus-log.jsonl` | Append-only JSONL log of every completed or cancelled focus round. |
| `~/.tether/agents/*.json` | Live coding-agent status, one file per agent (see [Coding Agents](#coding-agents)). |
| `~/.tether/sprites/` | Optional custom skin: PNGs and `lines.json`. |

### Using Local Ollama (Free & 100% Offline)

Edit `~/.tether/focus-guard.json`:

```json
{
  "judge": "openai",
  "apiBaseURL": "http://127.0.0.1:11434/v1",
  "apiModel": "llama3.2"
}
```

No API key is required when pointing at `127.0.0.1` or `localhost`.

### Using the Claude CLI as the judge

Choose **Focus Guard → LLM Page Judge → Claude CLI**. Tether looks for `claude` in the usual install folders and in your shell's `PATH`; if it lives somewhere else, set `"claudePath"` in `focus-guard.json`. Model: `"claudeModel"` (default `haiku`).

---

## License

MIT
