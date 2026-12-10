// POST /api/usage：App 每天一条匿名使用统计（2.2 起，见 Sources/UsageStats.swift）。
// 只有日期、版本、系统大版本、服务种类和几个次数；不存 IP、不做指纹，两条记录对不上是不是同一台。
import { receive, int, str, recentDay } from '../../lib/stats.js';

const SERVICES = /^[a-zA-Z]{1,24}$/;

export function validate(body, now = Date.now()) {
  if (!body || typeof body !== 'object' || body.v !== 1) return null;
  const day = recentDay(body.day, now);
  const [translated, translateFailed, polished, polishFailed] =
    ['translated', 'translateFailed', 'polished', 'polishFailed'].map((k) => int(body[k], 0, 10000));
  const counts = [translated, translateFailed, polished, polishFailed];
  const active7 = int(body.active7, 1, 7);
  if (!day || counts.includes(null) || active7 === null || counts.every((c) => c === 0)) return null;
  return {
    day,
    version: str(body.version, /^[\d.]{1,16}$/, 16),
    os: int(body.os, 10, 99),
    service: str(body.service, SERVICES, 24),
    translated, translate_failed: translateFailed, polished, polish_failed: polishFailed, active7,
  };
}

export const onRequest = (context) => receive(context, 'usage_days', 1024, validate);
