# 翻译后追问

翻译完成后，浮窗底部有一个提问框，可以围绕这次翻译的内容连着问 AI。设置 → 翻译 →「翻译后可以继续问 AI」控制，默认关。

## Sub-features

- `chat-off` 开关关着时浮窗底部没有提问框。
- `chat-ask` 点提问框、打字、回车，回答流式出现在译文下面，浮窗自动加高。
- `chat-multi` 第二问带着第一问的上下文。
- `chat-paste` 提问框里 ⌘V 能粘贴。
- `chat-stop` 回答出来之前点停止，这一问撤回到提问框。
- `chat-stay` 有对话或提问框有字时点别处浮窗不关；Esc 关。
- `chat-system` 用系统翻译时没有提问框。
- `chat-error` 服务出错时这一问下面显示原因和「重试」。

## How to get to it (user POV)

- 设置 → 翻译 → 打开「翻译后可以继续问 AI」，然后做任意一次翻译（划词、截图、输入翻译），译文出完后浮窗底部出现提问框。

## Driving it with fanyi-verify

Preconditions:

- `$V doctor` 全 ✓。
- 副本的翻译服务是一个配好的大模型服务（`doctor` 最后一行）。`chat-ask` / `chat-multi` 会真调它。

- **关着。** `$V set chatEnabled -bool false`，`$V launch popup --source RTO --result '恢复时间目标'`。`$V text` 里没有「围绕这段内容继续问」；`$V shot chat-off`。
- **打开并翻译。** `$V set chatEnabled -bool true`，`$V launch popup --source RTO --context 'The RTO for the payments service is 15 minutes, while the RPO is 5 minutes.'`，`$V wait '.loading == false and .result != ""' 60`。`$V shot chat-1-translated`：底部有提问框。
- **提问。** `$V click "围绕这段内容继续问"`，`$V type "RTO 一般怎么定？"`，`$V wait '.chatInput == "RTO 一般怎么定？"' 5`，`$V shot chat-2-typed`（字在提问框里、有光标）。`$V key return`，`$V wait '.chatLoading == false and (.chat | length == 1)' 90`，`$V shot chat-3-answered`：右侧气泡是问题，下面是回答，浮窗比之前高；`$V state` 里 `chat[0].answer` 非空、`error` 为 null。
- **再问。** 焦点还在提问框：`$V type "那 RPO 呢，和它什么区别？"`，`$V key return`，`$V wait '.chatLoading == false and (.chat | length == 2)' 90`，`$V shot chat-4-second`。`chat[1].answer` 要同时讲到 RTO 和 RPO（证明带了上文）。
- **点别处不关。** `$V click-at <桌面空白处的坐标>`，`$V state | jq .visible` 仍是 `true`。
- **Esc 关。** `$V click "围绕这段内容继续问"`，`$V key escape`，`.visible` 变 `false`。
- **粘贴。** `$V launch popup --source RTO --result '恢复时间目标'`，先 `pbpaste` 记下剪贴板，`printf '粘贴的问题' | pbcopy`，`$V click "围绕这段内容继续问"`，`$V key cmd+v`，`$V wait '.chatInput == "粘贴的问题"' 5`，然后把剪贴板放回去。
- **停止。** 接上一步 `$V key return`，马上 `$V click "停止回答"`。`$V state`：`chat` 为空、`chatInput` 又是那个问题、`chatLoading` 为 false。
- **系统翻译。** `$V launch popup --source recovery --env FANYI_PROVIDER=apple`，等 `.loading == false`，`$V text` 里没有提问框。
- **出错。** `$V launch popup --source RTO --result '恢复时间目标' --env FANYI_PROVIDER=openai`（副本没配 OpenAI 的 Key 时），提问并回车，`$V wait '.chat[0].error != null' 20`，`$V shot chat-error`：有出错原因和「重试」，译文还在。

## Gotchas

- `--result` 假译文下也能提问，但那是拿假译文去问真模型；证明“回答结合了译文和原句”要用真翻译。
- `click-at` 是往用户真实屏幕上点：先截全屏看清那个位置是桌面空白，别点到别的窗口的按钮上。
- 回答流式输出时浮窗会一直跟到底部，这时截图看到的是回答末尾，问题可能已经滚出去；用 `state` 核对整轮内容。
- 「停止」要在第一个字出来前点才会撤回问题；已经出了字再停，这一轮保留已有的回答。DeepSeek 首字很快，偶尔会点晚。
- `chat-error` 依赖“副本里 OpenAI 没配 Key”；用户哪天配了，就换一个没配的服务。
- 副本用的是正式版同一套“点别处就关”的监听，但划不了词：由新一次划词引起的换内容、清对话要在已安装版上看。
