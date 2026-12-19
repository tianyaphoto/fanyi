# 翻译神器的其它入口

翻译神器 2.4 起，除了快捷键和划词，还能从这些地方调用。它们都用设置里的翻译服务、语言对、术语表和资料库（要配置一个大模型服务；系统翻译只能在浮窗里用）。

| 入口 | 怎么用 |
| --- | --- |
| 命令行 | 设置 → 通用 →「安装 fanyi 命令」。`fanyi 这个需求下周上线`、`pbpaste \| fanyi polish \| pbcopy`、`fanyi polish --action weekly …`、`fanyi doc 合同.pdf`。`fanyi help` 看全部用法 |
| 服务菜单 | 任何 App 里选中文字 → 右键 → 服务 →「用翻译神器翻译」「用翻译神器改写成英文」（结果放进剪贴板）；访达里选中文件 → 右键 → 服务 →「用翻译神器翻译整篇文档」 |
| 快捷指令 | 「快捷指令」App 里搜「翻译神器」：「用翻译神器翻译」「用翻译神器改写」，可以接在别的动作后面 |
| 链接 | `fanyi://translate?text=…&to=en`（浮窗显示译文）、`fanyi://polish?text=…&action=weekly`（结果放进剪贴板）、`fanyi://input`、`fanyi://document` |
| PopClip | 选中 [popclip/fanyi.popclip.yaml](popclip/fanyi.popclip.yaml) 的全部内容，PopClip 会提示安装 |
| Raycast | 把 [raycast](raycast) 里的两个脚本放进 Raycast 的 Script Commands 文件夹 |

服务菜单第一次可能不出现：把 App 放进「应用程序」文件夹、打开一次，必要时在 系统设置 → 键盘 → 键盘快捷键 → 服务 里勾上。
