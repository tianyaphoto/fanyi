#!/bin/bash
# 看翻译神器的使用数字：每天真在用的（匿名使用统计）、检查更新的机器数（近似日活）、各版本分布、
# 主页访问和下载、最近的闪退、GitHub 下载次数。
# 用法：tools/stats.sh [天数，默认 14]
# 口径：机器数按“IP 加盐指纹”去重，同一个路由器后面的几台算一台，换网络的笔记本会算成多台；
#       1.8 及更早的版本不经过计数服务，数不到。
set -euo pipefail
cd "$(dirname "$0")/../cloudflare"
DAYS="${1:-14}"
# 表还没建出来（还没人上报过）时 wrangler 报错，只提示“还没有数据”，接着看下一段
q() {
  local out
  out=$(wrangler d1 execute fanyi-stats --remote --json --command "$1" 2>/dev/null) || { echo "  （还没有数据）"; return 0; }
  echo "$out" | jq -r '.[0].results | if length == 0 then "  （还没有数据）" else (.[0] | keys_unsorted | @tsv), (.[] | [.[]] | @tsv) end'
}

echo "▸ 最近 ${DAYS} 天：每天真在用的（2.2 起的匿名使用统计，一行 = 一台 Mac 的一天）"
q "SELECT day AS 日期, COUNT(*) AS 在用, SUM(translated) AS 翻译, SUM(translate_failed) AS 翻译失败, SUM(polished) AS 改写, SUM(polish_failed) AS 改写失败, SUM(active7 >= 3) AS 近7天用了3天以上 FROM usage_days WHERE day >= date('now', '+8 hours', '-${DAYS} days') GROUP BY day ORDER BY day DESC"
echo "▸ 最近 ${DAYS} 天：主页访问和下载按钮（人数按 IP 每天去重）"
q "SELECT d.day AS 日期, COALESCE(v.人, 0) AS 访问人数, COALESCE(v.次, 0) AS 访问次数, COALESCE(x.人, 0) AS 下载人数 FROM (SELECT day FROM visits UNION SELECT day FROM downloads) d LEFT JOIN (SELECT day, COUNT(DISTINCT visitor) AS 人, COUNT(*) AS 次 FROM visits GROUP BY day) v ON v.day = d.day LEFT JOIN (SELECT day, COUNT(DISTINCT visitor) AS 人 FROM downloads WHERE source = 'web' GROUP BY day) x ON x.day = d.day WHERE d.day >= date('now', '+8 hours', '-${DAYS} days') ORDER BY d.day DESC"
echo "▸ 最近 ${DAYS} 天：主页从哪儿来"
q "SELECT COALESCE(referrer, '（直接打开）') AS 来源, COUNT(*) AS 次数 FROM visits WHERE day >= date('now', '+8 hours', '-${DAYS} days') GROUP BY referrer ORDER BY 次数 DESC LIMIT 10"
echo "▸ 最近 30 天：闪退（按版本和出错位置归类；还原 Fanyi 的帧见 cloudflare/README.md）"
q "SELECT version AS 版本, type AS 类型, COUNT(*) AS 次数, MAX(day) AS 最近, substr(frames, 1, 160) AS 调用栈开头 FROM crashes WHERE day >= date('now', '+8 hours', '-30 days') GROUP BY version, type, frames ORDER BY 次数 DESC LIMIT 10"
echo "▸ 最近 ${DAYS} 天：每天检查更新的机器数"
q "SELECT day AS 日期, COUNT(DISTINCT machine) AS 机器数, SUM(hits) AS 请求数 FROM checks WHERE day >= date('now', '+8 hours', '-${DAYS} days') GROUP BY day ORDER BY day DESC"
echo "▸ 最近 7 天：各版本的机器数"
q "SELECT version AS 版本, COUNT(DISTINCT machine) AS 机器数 FROM checks WHERE day >= date('now', '+8 hours', '-7 days') GROUP BY version ORDER BY 机器数 DESC"
echo "▸ 按月：出现过的机器数"
q "SELECT substr(day, 1, 7) AS 月份, COUNT(DISTINCT machine) AS 机器数 FROM checks GROUP BY 月份 ORDER BY 月份 DESC LIMIT 6"
echo "▸ GitHub 下载次数（含自动更新）"
gh api repos/tianyaphoto/fanyi/releases --paginate \
  -q '.[] | [.tag_name, .published_at[0:10], (.assets[0].download_count|tostring)] | @tsv'
