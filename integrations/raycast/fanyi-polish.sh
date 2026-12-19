#!/bin/bash

# Raycast Script Command：把这个文件放进 Raycast 的 Script Commands 文件夹。
# 用的是 fanyi 命令（翻译神器 设置 → 通用 → 安装 fanyi 命令）；没装时直接调 App 里的程序。
#
# @raycast.schemaVersion 1
# @raycast.title 翻译神器：改写成英文
# @raycast.mode fullOutput
# @raycast.packageName 翻译神器
# @raycast.icon ✍️
# @raycast.argument1 { "type": "text", "placeholder": "中文或中英夹杂的草稿" }

if command -v fanyi >/dev/null 2>&1; then
  exec fanyi polish "$1"
fi
for app in "/Applications/Fanyi.app" "$HOME/Applications/Fanyi.app"; do
  if [ -x "$app/Contents/MacOS/Fanyi" ]; then
    exec "$app/Contents/MacOS/Fanyi" --cli polish "$1"
  fi
done
echo "没找到翻译神器，请先安装 App。" >&2
exit 1
