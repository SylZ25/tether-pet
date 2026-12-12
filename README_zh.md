# Tether

**为 ADHD 大脑与开发者打造的轻量级 macOS 原生专注桌宠——集高压番茄钟、摸鱼 App 与游戏自动收起、AI 网页判题、Beeminder 防作弊打卡、本地音乐播放器、AI 编程 Agent 看板与自由换皮于一身。**

[English README](README.md)

---

## 为什么做 Tether？

大多数效率工具对 ADHD 都有两个致命问题：
1. **离开视线就彻底忘掉**（Object Permanence）——窗口一最小化，大脑几秒就忘了自己在专注。
2. **一刀切拦截不好用**——把 YouTube、B站、知乎全封了没法查资料；不封又很容易顺手刷走两小时。

**Tether** 常驻在你的 macOS 桌面上，采用纯原生 Swift + Cocoa 编写，零第三方依赖、不打包 Electron、无需 `sudo`、不改 `/etc/hosts`。

---

## 完整功能一览

### 1. 专注防摸鱼（Focus Guard）
- **摸鱼 App 自动收起（5 秒提醒 → 30 秒强制收起）**：开始专注时立刻自动隐藏黑名单里的社交与娱乐客户端（默认内置 Discord、Telegram、WhatsApp、Slack、Messages、微信、QQ、Steam、B站客户端，可通过 Bundle ID 自由增删）。专注期间如果手滑切回去，停留 **5 秒**（`appGraceSec`）弹出气泡警告；如果赖着不走满 **30 秒**（`appHideAfterSec`），Tether 会直接强制把窗口再次收起隐藏（不会强杀进程丢草稿，但你就是刷不成）。
- **游戏自动识别**：自动识别 Steam 库（`/steamapps/`）及 App Store `games` 分类下的游戏，无需手动一个个加黑名单。
- **零插件浏览器标签页监控**：仅在专注期间通过 AppleScript 读取 **Chrome / Safari / Edge / Brave / Vivaldi / Arc / Chromium** 当前标签页的网址与标题，无需安装任何浏览器扩展。其他 Chromium 内核浏览器可以按 Bundle ID 加进 `extraChromiumBrowsers`。
- **三层网站分类 + AI 实时判题**：
  - **纯娱乐黑名单**（X/Twitter、Reddit、Instagram、TikTok、小红书、微博、抖音、Netflix、Twitch 等）：短宽限期后直接提醒。
  - **灰色网站**（YouTube、B站、知乎）：首页直接算摸鱼；具体视频/文章页停留超过 20 秒后，结合你开局填写的「本轮任务」调用大模型判断是否相关。
  - **未知网站**：停留超过 60 秒自动判题。
  - **多种大模型后端**：支持任意 OpenAI 兼容接口（**OpenAI / DeepSeek / OpenRouter**）、**本地 Ollama**（免费离线，免填 API Key）以及本地 **Claude CLI**。
- **20 秒内点击申诉**：查资料被误判？收到提醒后 20 秒内点一下桌宠，即可本轮放行该 App 或网站，并撤回溜号次数与时间。
- **专注复盘与本地日志**：每轮结束播报溜号次数、耗时和主要分心来源，并自动追加写入 `~/.tether/focus-log.jsonl`。

### 2. 高压防拖延番茄钟流
- **悬停展开毛玻璃卡片**：平时自动收起为极简倒计时条不挡视野，鼠标移上去丝滑展开完整计时控制与音乐播放器。
- **防跑路连播机制**：
  - 专注结束自动进入休息（`autoStartBreak`）；
  - 休息结束 10 秒倒计时自动开启下一轮专注（`autoStartFocus`，点击桌宠可取消）；
  - 限制单次暂停时长（`pauseMaxMin`，默认 5 分钟后自动恢复，防止一暂停人就没了）。
- **macOS 快捷指令联动**：专注开始、暂停、结束时自动触发 `Tether Focus On` / `Tether Focus Off` 快捷指令，轻松同步苹果全家桶的「专注模式」（静音通知、隐藏手机社交软件页）。
- **灵活计时预设**：内置经典 25/5、深度 50/10 等预设，支持自定义时长、长休间隔与提示音开关。

### 3. Beeminder 防作弊深度联动

> **什么是 [Beeminder](https://www.beeminder.com)？**
> Beeminder 是一个带**真金白银赌注**的目标追踪工具。你为某个习惯（比如每天完成几个番茄钟）设定一条持续上升的进度“红线”，只要按时打卡保持在红线之上就完全免费；一旦偷懒掉出红线（derail），系统会自动从你绑定的信用卡扣款，而且每次脱轨罚金还会翻倍（$5 → $10 → $30 → …）。Tether 与 Beeminder 深度联动，让每轮专注都有真实的压迫感，同时替你堵住“挂机刷番茄”的作弊漏洞。

- **严格达标上报**：只有满足最短专注时长（`beeminderMinRoundMin`）且溜号时间低于上限（`beeminderMaxSlipMin`）的轮次才会自动上报 `+1`。
- **防挂机检测**：自动连播的轮次会通过 `CGEventSource` 检测键鼠空闲时长，如果人不在电脑前超过一半时间则不计入打卡。
- **离线队列与幂等重试**：断网时先存入本地队列（`beeminder-queue.json`）并附带唯一 `requestid`，恢复网络后自动补传，绝不漏记也不重复记。
- **阶梯式红线催命**：定时检查目标状态，距离脱轨 **6 小时 / 2 小时 / 30 分钟** 分别弹出气泡催命，守住红线会庆祝，真脱轨扣款也会播报。
- **零门槛配置**：直接粘贴 `auth_token` 或 Beeminder `auth_token.json` 页面全文即可自动解析用户名并校验连接。

### 4. 内置本地音乐播放器
- **文件夹导入 & 拖拽即播**：支持选择本地歌单文件夹，也支持把音频文件或文件夹直接拖到番茄钟卡片上播放。
- **丰富音频格式**：原生支持 `MP3`、`M4A`、`WAV`、`FLAC`、`AAC`、`AIFF`、`ALAC`、`CAF`、`MP4`，并支持缓存转码播放 `OGG`、`OPUS`、`WEBM`、`WMA`。
- **完整播控**：歌单选择弹窗、可拖动进度条、音量条、列表循环 / 单曲循环 / 随机播放，以及「休息时自动暂停音乐」开关。

### 5. AI 编程 Agent 实时监控看板
- **独立监控模式 + 番茄钟侧边看板**：可同时监控任意多个编程 Agent；在番茄钟模式下，有 Agent 活跃时侧边会自动浮现极简玻璃态 `AGENTS` 状态盒，全部空闲时自动隐藏。
- **内置 hook，不需要 Node**：`Tether hook <agent> <event>` 负责写入状态。Claude Code 在菜单里点一下就能拿到配置（见[编程 Agent](#编程-agent)）；其他工具写一个小 JSON 文件即可；没有 hook 的 Agent（默认 Codex）通过监视会话文件夹识别。
- **多状态直观反馈**：实时区分 *思考中*、*工作中/打字*、*等你确认*、*出错了*、*已搞定*，同步联动桌宠表情动作。

### 6. 原生桌宠交互 & 自由换皮
- **像素级 Alpha 通道点击穿透**：只有桌宠不透明区域响应点击，周围透明区域完全不影响操作底层窗口。
- **全局鼠标穿透模式**：开启后彻底不挡鼠标，需要挪位置时按住 `⌥ Option` 即可拖动。
- **丰富小细节**：状态小气泡开关、3 档尺寸（`140px` / `180px` / `220px`）、动作预览、戳桌宠随机互动。
- **Bring Your Own Character（外置皮肤热重载）**：把 6 张透明 PNG 丢进 `~/.tether/sprites/`，菜单点一下「重新加载皮肤」立即换皮，无需重新编译。再放一个 `lines.json` 就能连台词和性格一起换。
- **中文 / English**：默认跟随系统语言，菜单「语言 Language」里可随时切换。
- **开机自动启动**：菜单里点一下即可（用的是 macOS 自带的登录项，建议先安装到「应用程序」）。

---

## 快速开始

### 环境要求
- macOS 13.0+，Apple 芯片和 Intel 都支持（同一个 universal app 两种 Mac 都能运行）
- Xcode Command Line Tools（`xcode-select --install`）

### 编译并运行

```bash
git clone https://github.com/SylZ25/tether-pet.git
cd tether-pet
./build.sh
open build/Tether.app
```

安装到 `/Applications/Tether.app`：

```bash
./build.sh --install
open /Applications/Tether.app
```

`./build.sh` 默认编出 universal 版本（Apple 芯片 + Intel），耗时大约是单架构的两倍；开发时加 `--native` 只编本机架构，会快一些。

> **关于权限**：首次在打开浏览器时开始专注，macOS 会弹窗请求自动化（Automation）权限，仅用于在专注倒计时期间读取当前标签页网址与标题。

> **拿到的是别人编译好的 `Tether.app`？** 它是 ad-hoc 签名，第一次打开会被 Gatekeeper 拦下：右键 app →「打开」→「打开」，或者运行 `xattr -dr com.apple.quarantine /Applications/Tether.app`。自己编译不会遇到这个问题。

---

## 自定义角色皮肤

Tether 内置了一套极简几何默认桌宠。想换成你喜欢的任何角色：

1. 点击菜单栏图标 →「皮肤（自定义角色）→ 打开自定义皮肤文件夹…」（打开 `~/.tether/sprites/`）。
2. 放入以下命名的透明背景 PNG：
   - `idle.png`（待机）
   - `left.png` / `right.png`（活跃 / 打字动画帧）
   - `backspace.png`（警告 / 出错 / 收起摸鱼 App）
   - `exclaim.png`（提醒 / 催命 / 开始）
   - `question.png`（思考 / 询问）
   - `menubar.png`（可选，自定义菜单栏图标）
3. 点击「皮肤 → 重新加载皮肤」立即生效。

**给角色配台词（可选）**：在 PNG 旁边放一个 `lines.json`，可以替换桌宠的任意台词。值可以是一句话，也可以是列表（随机挑一句）；`{占位符}` 会被自动填上。可以写成扁平对象，也可以按语言分开：

```json
{
  "zh": {
    "poke": ["嗯？找我吗？", "继续加油吧！"],
    "bubble.break": "起来伸个懒腰～",
    "agent.done": "弄好啦，快来看！"
  },
  "en": {
    "poke": ["Hm? Need something?"]
  }
}
```

所有可用的 key 都在 [`src/Strings.swift`](src/Strings.swift) 里；没写的 key 沿用内置文案。

---

## 编程 Agent

`~/.tether/agents/<id>.json` 显示某个 Agent 在忙，或者被监视的文件夹有变动时，桌宠就会显示它。

**Claude Code**：菜单栏图标 →「编程 Agent → 复制 Claude Code hook 配置」，把复制到的 `"hooks"` 合并进 `~/.claude/settings.json`。它调用的是 app 自带的可执行文件，例如：

```bash
/Applications/Tether.app/Contents/MacOS/Tether hook claude typing
```

（app 挪了位置要重新复制一次，路径是写在配置里的。）

**其他带 hook 的 Agent**：在它们的 hook 里调用 `Tether hook <agent> <event>`。事件：`thinking`、`typing`（调用工具前）、`post_tool`、`error`、`waiting`（等你批准 / 选择）、`done`、`idle`。如果 stdin 有 hook 的 JSON 载荷会一并读取（工具名、通知类型等）。

**其他任何程序**：直接写文件：

```json
{ "label": "My Agent", "state": "typing", "detail": "重构中…", "ts": 1765300000000 }
```

`state` 取 `thinking` / `typing` / `waiting` / `backspace`（出错）/ `done` / `idle`；`ts` 是 Unix **毫秒**时间戳。可选：`reason`（如 `edit`、`command`、`permission`，桌宠会换成当前语言的台词）、`waitAfterMs`（`typing` 持续太久就当作在等你确认）。过期的状态会自动消失。

**没有 hook 的 Agent**：在 `focus-guard.json` 里列出它的工作文件夹，文件有变动时就显示为工作中：

```json
"agentWatchDirs": [
  { "label": "Codex", "dir": "~/.codex/sessions", "depth": 4 }
]
```

---

## 配置文件说明

所有本地配置、密钥和日志都保存在 `~/.tether/`（首次运行自动创建；设置环境变量 `TETHER_HOME` 可以换到别的文件夹）：

| 文件 | 用途 |
| --- | --- |
| `~/.tether/focus-guard.json` | 摸鱼 App（Bundle ID）、网站规则、宽限时间、大模型接口与模型名、Beeminder 阈值、快捷指令名、额外浏览器、监视的 Agent 文件夹。菜单「专注防摸鱼 → 编辑设置（JSON）…」可直接打开，保存后两秒内生效。写错也不会冲掉你的规则：Tether 会沿用上次能用的设置、告诉你第几行有错，中文弯引号会自动改回来。示例见 [`examples/focus-guard.example.json`](examples/focus-guard.example.json)。 |
| `~/.tether/api-key` | 可选，OpenAI / DeepSeek / OpenRouter 的 API Key（权限 `0600`）。连本地 Ollama 时无需设置。 |
| `~/.tether/beeminder-token` | 可选，Beeminder 认证 Token（权限 `0600`）。 |
| `~/.tether/pomodoro.json` | 番茄钟时长、本地音乐目录、音量与播放偏好，以及语言、桌宠尺寸、气泡 / 穿透开关和窗口位置。 |
| `~/.tether/focus-log.jsonl` | 每轮专注的 JSONL 记录日志。 |
| `~/.tether/agents/*.json` | 编程 Agent 的实时状态，每个 Agent 一个文件（见[编程 Agent](#编程-agent)）。 |
| `~/.tether/sprites/` | 可选，自定义皮肤：PNG 与 `lines.json`。 |

### 使用本地 Ollama（免费、完全离线）

修改 `~/.tether/focus-guard.json`：

```json
{
  "judge": "openai",
  "apiBaseURL": "http://127.0.0.1:11434/v1",
  "apiModel": "llama3.2"
}
```

指向 `127.0.0.1` 或 `localhost` 时无需填写 API Key。

### 用 Claude CLI 判题

菜单选「专注防摸鱼 → AI 网页判题 → Claude CLI」。Tether 会在常见安装位置和你 shell 的 `PATH` 里找 `claude`；装在别处的话，在 `focus-guard.json` 里设置 `"claudePath"`。模型用 `"claudeModel"`（默认 `haiku`）。

---

## License

MIT
