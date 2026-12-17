---
name: verify-fanyi
description: 验证翻译神器（Fanyi，macOS 菜单栏翻译 App）的界面行为：起一份和正在用的 App 隔离的副本，用真实的鼠标键盘操作翻译浮窗、追问、输入翻译、设置等窗口，留真实屏幕截图、可见文字和内部状态当证据。改了浮窗、设置、追问这类界面功能要验收时用；独立验收测试员按 tests/acceptance/ 的用例跑时也用。一键改写、划词取词要辅助功能权限，副本没有，见 features/polish.md。
---

# verify-fanyi

翻译神器是只有菜单栏图标的 macOS App（Swift + SwiftUI + AppKit）。用户碰到的界面：翻译浮窗（划词、截图、输入翻译共用）、改写对比浮窗、设置等几个普通窗口、菜单栏菜单。

本技能驱动的是**隔离副本**：把当前代码编出来的 App 拷一份、bundle id 换成 `com.local.fanyi.verify`（自己的设置域），用 `FANYI_VERIFY=<界面>` 启动。它打开指定界面后一直开着，不注册快捷键、不放菜单栏图标、划不了词，生词本、历史、资料库写到临时目录（密钥文件和正在用的 App 共用）。正在用的 `/Applications/Fanyi.app` 不受影响，也**不要去驱动它**。

所有命令走同目录的 `fanyi-verify`（下面写成 `$V`）：

```bash
V=.claude/skills/verify-fanyi/fanyi-verify   # 在仓库根目录
```

运行目录 `/tmp/fanyi-verify`（`FANYI_VERIFY_RUN` 可改；同一时间只跑一份，鼠标键盘只有一套）。

## Launch

```bash
$V build                                   # 编译当前代码 → 副本 + 驱动工具；副本设置从默认值起步，只拷翻译服务那几项
$V set chatEnabled -bool true              # 需要时改副本的设置（defaults write 的参数）
$V launch popup --source RTO --context 'The RTO for the payments service is 15 minutes.'
```

- `launch <界面>`：`popup`（翻译浮窗）、`input`（输入翻译）、`settings`（`--tab general|service|polish|translate|learning|shortcuts`）、`vocabulary`、`history`、`library`、`review`、`diagnostics`。
- `popup` 的选项：`--source 原文`、`--context 原句`、`--result 假译文`。给了 `--result` 就不调翻译服务（不花额度，适合只看界面）；不给就用副本设置里的服务真翻译（密钥文件和正在用的 App 共用，会花一点额度）。
- `--env 名=值` 加环境变量，例如 `--env FANYI_PROVIDER=apple` 临时换成系统翻译。
- 就绪标志：命令打印「已启动 … pid …」（App 日志里出现 `verify ready`）。真翻译还要等译文出来：`$V wait '.loading == false and .result != ""' 60`。
- 再 `launch` 一次会先收掉上一个实例。实例 600 秒后自己退出（`--env FANYI_VERIFY_SECONDS=1800` 可加长）。
- 改了代码要重新 `$V build`，否则 `doctor` 会报副本比源码旧。`build` 会把副本的设置重置回起点，之前 `set` 的要重新设。

## Doctor

```bash
$V doctor
```

只读。五项都 ✓ 才值得驱动：屏幕没锁；副本的 bundle id 对；副本比 `Sources/`、`Resources/`、`project.yml` 里所有文件都新；在跑的进程是我们起的那个；驱动工具读得到它的窗口（终端所在的 App 有「辅助功能」权限）。最后两行打印浮窗状态、副本当前的翻译服务和追问开关。

## Drive

真实的鼠标、键盘事件（CGEvent），按辅助功能树里的文字找元素，不靠坐标。

| 命令 | 做什么 |
|---|---|
| `$V tree` | 打印窗口里所有元素：角色、位置、文字。不知道元素叫什么时先看它 |
| `$V click "<文字>"` | 真点一下包含这段文字的元素（按钮的提示、输入框的占位符、标题、标识都算）。可以写 `AXButton:固定` 限定角色。设置里的开关按标识点：`$V click "AXCheckBox:chatEnabled"`（标识就是 `SettingsView.swift` 里绑定的变量名，`$V tree` 能看到） |
| `$V type "<文字>"` | 往当前焦点打字（Unicode 事件，不经过输入法，中文可以） |
| `$V key return` | 按键：`return` `escape` `tab` `delete` `cmd+v` `cmd+a` `cmd+w` `opt+return` … |
| `$V click-at <x> <y>` | 点屏幕上的一个坐标（左上角为原点）。只用来“点别处”，见 Gotchas |
| `$V wait '<jq 条件>' [秒]` | 等浮窗状态满足条件，代替 sleep |
| `$V state` | 浮窗的内部状态 JSON（一变就写，延迟约 0.1 秒）：`visible source result loading error pinned favorited chatInput chatLoading chat[]` |
| `$V get <键>` / `$V set <键> …` | 读 / 写副本的设置 |

浮窗上稳定的名字：`朗读原文` `复制原文` `复制译文` `收藏到生词本` `固定浮窗` `关闭（Esc）`，提问框占位符 `围绕这段内容继续问`，`发送（↩）` `停止回答`。各功能的完整步骤在 `features/`。

## Evidence

```bash
$V shot <名字>      # → /tmp/fanyi-verify/evidence/<名字>.png + .text.txt + .state.json
```

一次 `shot` 存三样：真实屏幕上这个窗口的截图、窗口里看得见的文字、当时的内部状态。证明一件事要：

- 走用户的路：用 `click` / `type` / `key`，不要直接改状态文件或只靠 `--result` 假数据证明“能翻译”“能回答”。
- 动作前后各截一张（例如打完字一张、回车出结果一张），不只截最后的画面。
- 截图和第二个来源对得上：浮窗看 `state`，设置看 `$V get <键>`，生词本看 `/tmp/fanyi-verify/data/vocabulary.json`。
- **亲眼看截图**再下结论；`.text.txt` 用来 grep 断言。
- 屏幕锁着时 `launch` 直接拒绝：这时只能用 `Sources/Debug.swift` 的离屏截图（`FANYI_DEMO_DIR`），那不算真实操作的证据，汇报里要写明。

## Cleanup

```bash
$V cleanup
```

只杀自己起的那个进程（按记下的 pid，不按进程名），删副本、临时数据、驱动工具、副本的设置域。`/tmp/fanyi-verify/evidence/` 留着；要长期保留的证据自己拷走（`/tmp` 重启会清）。失败的尝试之后也要跑。

## Helpers

- `fanyi-verify`：上面所有命令（bash）。
- `axdrive.swift`：读辅助功能树、发鼠标键盘事件的小工具，`build` 时编译成 `/tmp/fanyi-verify/axdrive`，由 `fanyi-verify` 调用，一般不用直接跑。

## 功能地图

`features/README.md` 是索引。验一个功能前先读对应的那一份；加了功能、按钮改了名，更新地图（`/pstack:maintain-verification-skill`）。
