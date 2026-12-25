# codex-quota-resume — 定时给 Claude / Codex 桌面客户端发「继续」的小工具

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11-blue)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue)
![Price](https://img.shields.io/badge/price-%E5%85%8D%E8%B4%B9%2C%20%E5%8F%AA%E8%A6%81%E4%B8%80%E4%B8%AA%20Star-orange)

**一句话说清它是什么**：几个 PowerShell 脚本 + Windows 自带计划任务。到点了，它把 Claude 或 Codex 桌面客户端的窗口切到最前，清空输入框，把你提前写好的一句话逐字敲进去，按回车发送。

不用装第三方软件，不用逆向客户端，不碰账号 token，全是本机真实的键鼠输入。

中文说明在下，English version is [below](#english-version)。

---

## 中文说明

### 它解决什么实际问题

AI 客户端的额度经常按时间窗口刷新（比如每 5 小时重置一次）。人熬到凌晨两点，额度断了，窗口停在报错那一步；你去睡觉，额度三点刷新好了，AI 却干等到天亮。

**会话没做完，额度过期了；额度刷新好了，人睡着了。** 这个工具就干一件事：你睡觉前替它上好闹钟，到点替你敲一句「继续」。

### 真实功能（这部分是实话）

- **支持两家桌面客户端**：Codex 桌面版（窗口标题 `ChatGPT`）和 Claude 桌面客户端（窗口标题 `Claude`）。
- **定时发送**：注册 Windows 计划任务（`schtasks` / `Register-ScheduledTask`），单次触发，支持睡眠唤醒（`WakeToRun`）。
- **单会话 / 双会话**：一个脚本发到当前打开的会话；另一个脚本（`send-two-sessions.ps1`）按侧边栏位置依次切换两条会话，各发一次，可同文案也可不同文案。
- **先清空再输入**：先点输入框，做两轮 `Ctrl+A` + `Delete` 清掉残留草稿，再逐字发送 Unicode 字符，避免文字拼接重复。
- **试打不发送模式（`-NoEnter`）**：只把字打进去不按回车，并自动截图留证，发正式任务前先确认没乱码、没切错会话。
- **附带图片**：支持 `-ImageFile` 把图片放进剪贴板再 `Ctrl+V` 粘进输入框。
- **自带测试**：`tests/preflight.test.ps1` 包含 15 项输入校验回归测试，只测参数校验前缀，不碰鼠标键盘、不建计划任务。

### 民间不正经宣传（下面是梗，不是功能承诺）

> 以下段落是调侃修辞。功能清单以「真实功能」一节为准，不会让你的模型变聪明，也不会真的给账号充值。

- **「晚上也不浪费额度刷新。」** —— 这句居然是真的，是本仓库唯一一句不用加狗头的宣传语。
- **「让你的额度增加 50%。」** —— 并不能。额度还是那么多，一分钱没多给你。但原来半夜那两小时额度在空转，现在你睡着了它还在替你干活——**会计角度额度 +0%，排班表角度人手 +1，体感角度额度凭空多出一大截**。
- **「一觉醒来，活干完了。」** —— 前半句通常成立，后半句取决于模型当天的心情和你的需求写没写清楚。本工具只负责把话送到，不替它签验收单。
- **「完全开源，允许商用。」** —— 这句是真的，MIT 协议。拿去用、拿去改、拿去卖都行，不用打招呼；出了锅也请自己背（详见 LICENSE 免责声明）。

### 快速开始

先写话术文件（**UTF-8 编码的 `.txt`**）。中文一定要放在文件里，不要直接写进 `.ps1`，因为 Windows PowerShell 5.1 默认按 GBK 读取无 BOM 的 `.ps1` 文件，会把中文读成乱码。

```text
# examples/continue.txt 示例内容
继续
```

#### 1. 先试打，不发送

脚本会切到前台、点击输入框、打字，**不按回车**，结束后去输出目录看 `-typed.png` 截图核对。

Codex 桌面版：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\send-to-codex.ps1 `
  -TextFile "C:\path\to\examples\continue.txt" -NoEnter
```

Claude 桌面客户端（推荐参数照抄）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\send-to-codex.ps1 `
  -TextFile "C:\path\to\examples\continue.txt" -NoEnter `
  -WindowTitle "Claude" `
  -ProcessPathLike "*WindowsApps\Claude_*" `
  -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
```

输出目录默认是 `%LOCALAPPDATA%\codex-quota-resume`，截图在里面的 `shots\` 子目录。

#### 2. 确认无误后，注册定时任务

参数与试打保持一致（`schedule.ps1` 会把脚本和话术文件复制到输出目录，防止源文件被删）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\schedule.ps1 `
  -At "2026-12-26 05:10" `
  -TextFile "C:\path\to\examples\continue.txt" `
  -WindowTitle "Claude" `
  -ProcessPathLike "*WindowsApps\Claude_*" `
  -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
```

输出 `task=CodexResume... next=...` 即注册成功。

- 不同客户端默认参数对照：

| 参数 | Codex 默认值 | Claude 取值 |
|---|---|---|
| `-WindowTitle` | `ChatGPT` | `Claude` |
| `-ProcessPathLike` | `*OpenAI.Codex*` | `*WindowsApps\Claude_*` |
| `-LaunchAppId` | 空（脚本自动搜 exe） | `Claude_pzs8sxrjxfjjc!Claude` |
| `-ClickXRatio` / `-ClickYFromBottomRatio` | `0.50` / `0.087` | 同左 |

> 注意：本机如果同时装了 Claude 命令行版，进程名可能也叫 `claude.exe`，所以一定要用 `-ProcessPathLike "*WindowsApps\Claude_*"` 限定微软商店版客户端的路径。

- 取消任务：

```powershell
schtasks /delete /tn <任务名> /f
```

#### 3. 一次给两条会话都发

适用于同一个 Claude 窗口里并排挂着两条任务（比如一条断了要重开子代理，另一条只要回「继续」）。

```powershell
# 试跑（不按回车）
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\send-two-sessions.ps1 `
  -TextFile "C:\path\to\msg1.txt" -TextFile2 "C:\path\to\msg2.txt" -NoEnter `
  -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" `
  -Point1 "100,289" -Point2 "110,323"
```

- `-Point1` / `-Point2` 是两条会话在侧边栏那一行中心、**相对于窗口左上角的像素坐标**（格式 `x,y`）。默认值只是作者机器的示例，用前一定要 `-NoEnter` 试跑一次，看 `typed-session1` / `typed-session2` 截图核对。
- 不传 `-TextFile2` 时，两条会话发同一句话。
- 正式定时可用 `Register-ScheduledTask` 把 `send-two-sessions.ps1` 包成单次任务（记得先删掉同一时间的旧任务，避免重复发送）。

### 给 AI Agent 用（SKILL.md）

本仓库根目录带标准 `SKILL.md`。把整个仓库内容放到 Claude Code 或 Codex 的技能目录下，以后直接对 AI 说「额度刷新后凌晨 X 点替我发继续」，它自己会写话术、试打校准、注册计划任务：

- Claude Code：`~/.claude/skills/codex-quota-resume/`（或项目内 `.claude/skills/codex-quota-resume/`）
- Codex：`~/.codex/skills/codex-quota-resume/`

### 跑测试

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\preflight.test.ps1
```

通过会输出 `PASS: 15 checks; no UI input or scheduled tasks executed`。测试不会动你的窗口，也不会真的建计划任务。

### 已知限制（丑话说在前面）

- **锁屏会失败**：`SendInput` 真实键鼠输入在锁屏界面或密码屏保下进不了窗口。睡前别锁屏，关闭需要密码的屏保；系统睡眠由 `WakeToRun` 处理。
- **会短暂抢鼠标键盘**：执行那十几秒工具要把窗口切到前台并点击输入框。你正坐在电脑前打字时它可能会打断你，建议安排在你离开电脑的时间。
- **输入框位置靠比例估算**：客户端大改版或窗口特别窄小时可能点偏，用 `-ClickXRatio` / `-ClickYFromBottomRatio` 微调，并用 `-NoEnter` 截图校准。
- **双会话模式依赖侧边栏位置**：如果你睡前在侧边栏新增了会话插到它们上面、折叠了分组或滚动了列表，脚本会点错行。正式发送前确保侧边栏顺序不变，并先用 `-NoEnter` 验证。
- **它只负责「发出去」**：定时发送不等于结果验收。无人值守跑任务时，任务本身的风险和权限请自己把控。
- 作者自用验证环境：Windows 11 + Claude 桌面客户端（MSIX 包）+ PowerShell 5.1。Codex 端参数同理，其他版本客户端若改版界面请自行校准坐标。

### 开源协议

**MIT License —— 完全开源，允许商用。**

你可以自由使用、复制、修改、合并、出版发行、散布、再授权及销售本软件的副本，唯一要求是保留版权声明与许可声明。软件按「原样」提供，不附带任何担保。详见 [LICENSE](LICENSE)。

### 求个 Star ⭐

如果你用它把半夜那一班岗接上了，醒来看到活已经往前跑了一截——

**点个 Star，就是给半夜替你按回车的小机器人颁个锦旗。** 不要钱，不占额度，点一下 0.1 秒，作者能看到。

- GitHub：<https://github.com/keekezi/codex-quota-resume>

---

## English Version

### What it actually does (honest part)

A tiny PowerShell + Windows Task Scheduler helper that, at a time you choose, brings your **Claude desktop** or **Codex desktop** window to the foreground, clears the input box, types a pre-written message character by character via real `SendInput` keystrokes, and presses Enter.

Use case: your AI plan quota resets on a rolling window (e.g., every 5 hours). The session stalls at 2 AM, the quota resets at 3 AM while you are asleep, and your work sits idle until morning. This tool clocks in for the night shift and sends the message for you.

**Real features:**
- **Claude desktop & Codex desktop support** (targets the Microsoft Store Claude app via `WindowsApps\Claude_*` path filtering so it doesn't confuse it with the CLI).
- **Scheduled one-shot sending** via Windows Task Scheduler with `WakeToRun` (wake from sleep) enabled.
- **Single-session and dual-session scripts**: send to the currently open conversation, or use `send-two-sessions.ps1` to switch between two sidebar items by pixel offsets and send the same or two different messages.
- **Clean input box before typing**: two rounds of `Ctrl+A` + `Delete` before typing Unicode characters, preventing duplicated drafts.
- **Dry-run typing mode (`-NoEnter`)**: types the text **without pressing Enter**, saves full-screen screenshots of each stage so you can verify text integrity and session focus before scheduling.
- **Optional image attachment** (`-ImageFile`, pasted via clipboard).
- **Self-contained regression tests** (`tests/preflight.test.ps1`, 15 checks on input validation only — no UI input, no scheduled tasks created).

### Totally unofficial marketing (jokes, not promises)

> Rhetoric only. Refer to the feature list above. It will not make your model smarter and it will not add quota to your billing account.

- **"Never let a quota refresh go to waste overnight."** — True. The only slogan on this page that needs zero asterisks.
- **"Increase your quota by 50%."** — Your quota does not increase by a single token. What changes is that the window you used to sleep through is now actually working for you: **mathematically +0% quota, staffing-wise +1 night-shift worker, emotionally +50% quota**.
- **"Wake up to finished work."** — "Wake up" is guaranteed. "Finished work" depends on your prompt and the model's mood. This tool delivers the message; it does not sign off on the deliverables.
- **"100% open source, free for commercial use."** — This one is 100% literal. MIT License.

### Quick start

Put your message in a **UTF-8 `.txt` file** first. Always read Chinese text from a file — Windows PowerShell 5.1 parses BOM-less `.ps1` files as ANSI/GBK and mangles inline non-ASCII strings.

1. **Dry run (type without Enter):**

```powershell
# Codex desktop (defaults)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\send-to-codex.ps1 `
  -TextFile "C:\path\to\message.txt" -NoEnter

# Claude desktop (MSIX)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\send-to-codex.ps1 `
  -TextFile "C:\path\to\message.txt" -NoEnter `
  -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" `
  -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
```

Check `-typed.png` in `%LOCALAPPDATA%\codex-quota-resume\shots\`.

2. **Schedule it** (same window parameters; omit `-WindowTitle`/`-ProcessPathLike`/`-LaunchAppId` for Codex):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\schedule.ps1 `
  -At "2026-12-26 05:10" -TextFile "C:\path\to\message.txt" `
  -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" `
  -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
```

Cancel anytime: `schtasks /delete /tn <task-name> /f`.

3. **Send to two sessions in the same window:**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\send-two-sessions.ps1 `
  -TextFile "C:\path\to\msg1.txt" -NoEnter `
  -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" `
  -Point1 "100,289" -Point2 "110,323"
```

`-Point1` / `-Point2` are `x,y` pixel offsets **from the window's top-left corner** to each session row in the sidebar. Defaults are only an example — run with `-NoEnter` first and verify both `typed-session1` / `typed-session2` screenshots. Omit `-TextFile2` to send the same message to both; supply `-TextFile2` for per-session messages. For scheduling, register a one-time `Register-ScheduledTask` action calling the script and remove any overlapping single-session tasks.

**As an AI agent skill**: this repo contains a standard `SKILL.md`. Drop the repo folder into `~/.claude/skills/codex-quota-resume/` (Claude Code) or `~/.codex/skills/codex-quota-resume/` (Codex), and your agent can handle the calibration and scheduling itself.

**Run tests**: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\preflight.test.ps1` (15 checks, never touches your mouse, keyboard, or Task Scheduler).

### Known limitations (read before sleeping)

- **Locked screen = failed input.** Real keystrokes cannot reach the window while the workstation is locked or behind a password screensaver. Keep the session signed in and unlocked; sleep itself is handled by `WakeToRun`.
- **Steals focus briefly.** For ~10–20 seconds per session it takes foreground focus and clicks around. Don't schedule it while you're actively typing.
- **Coordinate-based clicking.** Input box position is estimated by window ratios (`-ClickXRatio` / `-ClickYFromBottomRatio`) and sidebar rows by pixel offsets. If the app updates its layout, resizes oddly, or sidebar order changes, re-run `-NoEnter` and recalibrate.
- **It sends messages, not guarantees.** Sending "continue" unattended means the model keeps working unattended. Set sensible permissions and boundaries in the agent itself.

### License

**MIT License — fully open source and free for commercial use.** Use it, fork it, modify it, sell it; just keep the copyright and license notice. Provided "AS IS", without warranty of any kind. See [LICENSE](LICENSE).

### Star us ⭐

If this saved your night shift and woke you up to progress instead of a stalled session, **drop a ⭐ on GitHub**. It's the only currency a night-shift script accepts. <https://github.com/keekezi/codex-quota-resume>
