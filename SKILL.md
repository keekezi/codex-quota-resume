---
name: codex-quota-resume
description: Codex 或 Claude 桌面版额度用完、要等重置后让它接着干活时使用：注册 Windows 计划任务，到点把目标客户端窗口切到最前，清空输入框，输入指定话术并回车发送。请求「额度重置后让它继续」「几点几分给 Codex/Claude 客户端发继续」「定时给客户端发消息」「定时打开 Claude 客户端输入某句话」时使用。
---

# codex-quota-resume：额度重置后定时唤醒 Codex / Claude 客户端

Codex 桌面版（MSIX 包 `OpenAI.Codex`，窗口标题 `ChatGPT`）或 Claude 桌面客户端（MSIX 包 `Claude_*`，窗口标题 `Claude`）额度用完或需要定时发消息时，本技能用 Windows 计划任务在指定时间，用真实键鼠输入把一句话发进当前对话。默认参数面向 Codex；目标为 Claude 客户端时按下表传参。

| 参数 | Codex 默认值 | Claude 客户端取值（2026-11-28 实测） |
|---|---|---|
| `-WindowTitle` | `ChatGPT` | `Claude` |
| `-ProcessPathLike` | `*OpenAI.Codex*` | `*WindowsApps\Claude_*` |
| `-LaunchAppId` | （空，走 exe 搜索） | `Claude_pzs8sxrjxfjjc!Claude` |
| `-ClickXRatio` / `-ClickYFromBottomRatio` | `0.50` / `0.087` | 同左即可（宽 1859×高 1362 窗口实测命中输入框） |

注意：Claude 相关进程里有 `AppData\Local\Claude-3p\` 下的 CLI 进程，名字也叫 `claude.exe`，所以进程匹配必须限定 `WindowsApps\Claude_*` 路径，不能只按进程名。

需要**附带图片**时（两个脚本都支持）：`-ImageFile "<图片绝对路径>"`。机制是把图片放进剪贴板再按 Ctrl+V 粘进输入框（Electron 客户端的输入框支持图片粘贴成附件，2026-11-28 实测成功），schedule.ps1 会把图片复制进 OutDir 防止源文件（如微信临时目录）被清理。图片在打完字之后粘贴，`-typed.png` 截图里应能看到缩略图；找不到缩略图时先看日志里有没有 `paste keystrokes sent`。

## 步骤

1. **定触发时间**：从客户端底部额度重置提示或用户口述取时间；用户直接指定「X 分钟后」时换算成绝对时刻。
2. **写话术文件**（UTF-8）：例如 `继续任务。完成后拉起本地预览。`。中文必须放文件里，不要写进 `.ps1` 或命令行参数，原因见「已知坑」。
3. **先试输入不发送**（Claude 客户端加参数，Codex 用默认即可）：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tool\send-to-codex.ps1 -TextFile "<话术.txt绝对路径>" -NoEnter -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
   ```
   读 `%LOCALAPPDATA%\codex-quota-resume\shots\` 里最新的 `-typed.png`，确认输入框里文字完整、无乱码。试打文字会留在输入框里，正式发送时会先清空再输入，无需手动擦除。
4. **注册任务**（参数与试打一致）：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tool\schedule.ps1 -At "2026-10-24 07:55" -TextFile "<话术.txt绝对路径>" -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
   ```
   输出 `task=CodexResumeMMddHHmm next=...` 就表示注册成功。同一时间重复注册会覆盖旧任务。
5. **事后核对**：看 `%LOCALAPPDATA%\codex-quota-resume\resume.log` 里是否有 `Enter pressed` 和 `=== done ===`，再看对应的 `-sent.png` 截图里消息是否出现在对话中。

取消任务：`schtasks /delete /tn <任务名> /f`。

## 给同一窗口里的两条会话同时发（2026-12-26 实测）

`tool/send-two-sessions.ps1` 按**侧边栏会话项相对窗口左上角的像素偏移**依次点击两条会话，各打字一次。两条发同一句话时不传 `-TextFile2`，两条各发不同的话时传 `-TextFile2`。

1. 先量坐标：脚本里的默认偏移 `Point1="100,289"`、`Point2="110,323"` 只适配当前侧边栏顺序；会话换位置要重取点。取点办法：窗口左上角 `(L,T)` 加截图里该行中心的相对像素。
2. 先试跑不发送（两个会话都会留下草稿，不会回车）：
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tool\send-two-sessions.ps1 -TextFile "<话术.txt>" -NoEnter -WindowTitle "Claude" -ProcessPathLike "*WindowsApps\Claude_*" -LaunchAppId "Claude_pzs8sxrjxfjjc!Claude"
   ```
   看 `%LOCALAPPDATA%\codex-quota-resume\shots\` 里 `typed-session1` / `typed-session2` 截图，核对切对了会话、字没乱码。
3. 正式注册计划任务时删掉只发单会话的旧任务避免重复发送；执行脚本用复制到 `%LOCALAPPDATA%\codex-quota-resume\send-two-sessions.ps1` 的副本。
4. 睡前提醒用户：别动侧边栏顺序（别在这两条上面开新会话、别折叠分组、别滚动侧边栏），别锁屏。

## 脚本做了什么

`send-to-codex.ps1` 的执行顺序：
1. 按 Shift 唤醒屏幕。
2. 按进程路径含 `OpenAI.Codex`、标题为 `ChatGPT` 找最大的那个窗口；找不到就启动 Codex 等 30 秒。
3. 恢复窗口并切到前台：先轻按 Alt 解除前台锁，再 AttachThreadInput 加 SetForegroundWindow。
4. 用 SendInput 真实点击输入框，位置在窗口宽 50%、离底边 8.7% 处。
5. Ctrl+A 再 Delete 清空输入框，逐字发送 Unicode 字符后按回车。
6. 各阶段截图。

退出码：0 成功，2 找不到窗口，3 无法切前台（多半是锁屏），4 点击后焦点丢失。

## 已知坑

- **PowerShell 5 按 GBK 读 `.ps1`**：脚本里写死的中文会变成「缁х画」一类乱码，所以话术一律从 UTF-8 文件读取。
- **PostMessage 模拟按键对 Electron 不可靠**：前一版脚本用这个办法，结果输入框只出现一个 `v`。现在改用 SendInput，代价是必须先拿到前台焦点。
- **用户要求里的「并发送」是动作，不是要输入的文字**：别把「继续任务并发送」原样打进输入框。
- **锁屏、屏保密码会让输入全部失败**：注册前问用户或核对这项设置。电源睡眠由 `WakeToRun` 处理，但锁屏挡不住失败。
- **输入框坐标按当前布局估算**：客户端改版或窗口很小时需要重新取点。调 `-ClickXRatio` / `-ClickYFromBottomRatio` 参数，再用 `-NoEnter` 截图校准。
- **合成单击有时聚不进 Chromium 的 contenteditable**（2026-11-28 实测：单击后 Ctrl+A+Delete 整组失灵，旧草稿没被清掉导致文字重复），脚本已加固为「双击 + 两轮全选删除」；若仍发现重复，试打截图比对后在此继续加固。输入框为空时不受影响。
- 运行中会短暂抢走键鼠焦点，用户正在用电脑时会被打断。

## 边界

只操作 Codex 桌面版这一个窗口和本机计划任务，不读取或修改 Codex 的账号、配置和对话数据。需要买额度、换账号时交给用户处理。
