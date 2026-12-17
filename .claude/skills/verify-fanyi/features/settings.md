# 设置窗口

菜单栏菜单 →「设置…」打开，顶部六个图标分页：通用、翻译服务、改写、翻译、单词、快捷键。

## Sub-features

- `settings-open` 每个分页都能打开、内容不被截掉。
- `settings-toggle` 点开关后真的写进设置。
- `settings-tab` 点顶部图标切页。
- `settings-edit` 文字框能打字、⌘V 粘贴。

## How to get to it (user POV)

- 菜单栏图标 →「设置…」。
- 翻译浮窗里「设置默认语言…」、出错时的「打开设置」。

## Driving it with fanyi-verify

Preconditions:

- `$V doctor` 全 ✓。副本没有菜单栏图标，用 `launch settings` 直接打开窗口。

- **打开一页。** `$V launch settings --tab translate`，`$V shot settings-translate`：最下面一节「场景与资料库」完整可见；`$V text` 里有「翻译后可以继续问 AI」。
- **点开关。** `$V get chatEnabled`（没设过会报不存在，等于关）；`$V click "AXCheckBox:chatEnabled"`，`$V get chatEnabled` 输出 `1`，`$V shot settings-toggle-on`；再点一次回到 `0`。
- **切页。** `$V click "AXButton:单词"`，窗口标题变成「单词」（`$V tree | head -1`），`$V shot settings-learning`。
- **文字框。** `$V launch settings --tab service`，`$V tree` 找到模型或地址输入框的占位符，`$V click "<占位符>"`，`$V key cmd+a`，`$V type "verify-model"`，`$V text` 里有 `verify-model`。

## Gotchas

- 开关按标识找（`AXCheckBox:<变量名>`），不按旁边的文字。「自动检查更新」「自动下载并安装」两个开关没有标识。
- 副本的设置域是 `com.local.fanyi.verify`，`build` 时重置；和正在用的那份互不影响，`cleanup` 删掉。
- 翻译服务页的 API Key 存在和正在用的 App 共用的密钥文件里：**不要在副本里改、清 API Key**。
- 「登录时自动启动」「检查更新」会动到系统或网络，不在副本里点。
- 窗口高度按屏幕封顶；小屏上最高的「翻译」页会变成可滚动，要滚到底再截。
