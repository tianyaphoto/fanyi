# 翻译浮窗

划词、截图、输入翻译共用的浮窗：顶部是原文和一排按钮，中间是场景和目标语言，下面是系统词典、译文和「帮你记住」。

## Sub-features

- `popup-show` 显示原文、原句（生词高亮）和译文。
- `popup-live` 用配置的服务真翻译，流式出现。
- `popup-pin` 固定后点别处不关。
- `popup-copy` 复制译文、复制原文。
- `popup-star` 收藏到生词本、再点取消。
- `popup-close` × 和 Esc 关闭；没固定时点别处关闭。

## How to get to it (user POV)

- 选中文字后点鼠标旁的小图标，或按划词翻译快捷键。
- 按截图翻译快捷键框选屏幕。
- 按输入翻译快捷键，打字后回车。

## Driving it with fanyi-verify

Preconditions:

- `$V doctor` 全 ✓。副本没有辅助功能权限，三个真实入口都走不了；这里用 `launch popup` 直接把一段文字交给浮窗，验的是浮窗本身。

- **显示。** `$V launch popup --source regression --context 'We caught a silent regression before release.' --result 'n. 回归；退步'`。`$V shot popup-1-shown`；`$V text` 里有 `regression`、原句和 `n. 回归；退步`。
- **真翻译。** `$V launch popup --source regression --context 'We caught a silent regression before release.'`，`$V wait '.loading == false and .result != ""' 60`，`$V shot popup-2-live`；`state.result` 非空、`error` 为 null。
- **固定。** `$V click "固定浮窗"`，`$V wait '.pinned == true' 3`；`$V click-at <桌面空白处>`，`.visible` 仍为 true。再 `$V click "取消固定"`。
- **复制译文。** 先记下剪贴板，`$V click "复制译文"`，`pbpaste` 等于 `state.result`；放回剪贴板。
- **收藏。** `$V click "收藏到生词本"`，`$V wait '.favorited == true' 3`，`/tmp/fanyi-verify/data/vocabulary.json` 里有这个词；`$V click "从生词本移除"` 后没有。
- **点别处关。** 没固定、没在追问时 `$V click-at <桌面空白处>`，`$V wait '.visible == false' 3`。
- **× 关。** 重新 launch，`$V click "关闭（Esc）"`，`.visible` 为 false。

## Gotchas

- 按钮的名字会跟着状态变：`固定浮窗` ↔ `取消固定`，`收藏到生词本` ↔ `从生词本移除`，`复制译文` 点完变 `已复制` 约一秒。
- 浮窗不抢焦点（不激活 App）：不先点一下浮窗里的输入框，`$V key escape` 按不到它身上。
- 追问开关开着、又有对话时，点别处不会关，见 followup-chat。
- 生词本写在 `/tmp/fanyi-verify/data/`，不是用户的生词本；`cleanup` 会删。
- 划词取词、截图 OCR、快捷键这三个入口本身不在这里覆盖：划词用 `FANYI_DRAG_SELFTEST`、按钮误关用 `tests/popup-click.sh`，都要在已安装版上跑。
