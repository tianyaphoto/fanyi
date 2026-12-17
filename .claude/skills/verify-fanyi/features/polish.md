# 一键改写

在任意输入框按改写快捷键：全选、复制、译成或润色成英文、粘贴替换；可选的对比浮窗能撤回、换语气。

## Sub-features

- `polish-field` 改写当前输入框并替换。
- `polish-clipboard` 改写剪贴板并粘贴。
- `polish-tone` 再按一次换语气、点「更简短」、撤回后回到原文。
- `polish-panel` 对比浮窗的样子（删掉的标红、加上的标绿）。

## How to get to it (user POV)

- 在输入框里按改写当前输入框的快捷键；或复制文字后按改写剪贴板的快捷键。
- 菜单栏菜单 →「撤回上次改写」。

## Driving it with tests/polish-e2e.sh

Preconditions:

- 改写要辅助功能权限，隔离副本没有。这条路驱动的是**已安装的** `/Applications/Fanyi.app`（先 `./build.sh install` 装上要验的代码；会重启用户正在用的 App，先确认可以）。
- 屏幕解锁；测试窗口会到最前面约半分钟，期间别碰鼠标键盘。会真调翻译服务。

- **输入框。** `tests/polish-e2e.sh field`。输出里「测试窗口最终内容」是英文、链接原样保留；诊断日志有全选、复制、粘贴各步。
- **剪贴板。** `tests/polish-e2e.sh clipboard`。最终内容是 `Hi team, ` 后面接英文译文。
- **语气和撤回。** `tests/polish-e2e.sh tone`。每步打印输入框内容，最后一步等于原文。
- **对比浮窗的样子。** 离屏：目录里放 `original.txt`、`result.txt`，`FANYI_DEMO_POLISH=1 FANYI_DEMO_DIR=<目录> build/Build/Products/Release/Fanyi.app/Contents/MacOS/Fanyi`，看 `polish.png` 和 `diff.txt`。这只证明排版，不证明替换。

## Gotchas

- 这是共享实例，不是隔离副本：用的是用户真实的设置和剪贴板，脚本会恢复剪贴板，但别同时跑两份。
- 用 `claude -p` 当服务时一次改写 10–25 秒，脚本里等 45 秒。
- 证据是脚本的终端输出（存成文本）和 `~/Library/Logs/Fanyi/fanyi.log` 里对应的几行，没有截图。
- 真实 App（Slack、Chrome 输入框）里的兼容性这里验不了，只验了测试记事本。
