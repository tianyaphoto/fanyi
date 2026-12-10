// 计数服务各函数共用的小工具。说明见 cloudflare/README.md。
// 原则：不存 IP；要去重的地方只存加盐指纹（每天或每月换盐，跨期对不上）；任何出错都不影响给用户的响应。

/** 北京时间日期 2026-12-10。 */
export function today(now = Date.now()) {
  return new Date(now + 8 * 3600 * 1000).toISOString().slice(0, 10);
}

/** IP 加盐后的指纹。没配 SALT 时不做（公开代码 + 无盐的哈希能反推出 IP）。 */
export async function fingerprint(ip, period, salt) {
  if (!salt || !ip) return 'unknown';
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${period}|${ip}|${salt}`));
  return [...new Uint8Array(bytes)].slice(0, 8).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** 请求是谁发的：浏览器、Homebrew、App 自己，其余（脚本、爬虫）算 other。 */
export function sourceOf(userAgent) {
  const ua = userAgent || '';
  if (/Homebrew/i.test(ua)) return 'brew';
  if (/Sparkle|Fanyi\//i.test(ua)) return 'app';
  if (/curl|wget|bot|spider|crawl|python|go-http|node-fetch|preview/i.test(ua)) return 'other';
  return 'web';
}

// 新表的定义只在这里：第一次写入时自动建，不用手动跑 SQL（checks 表见 schema.sql）。
export const TABLES = {
  downloads: `CREATE TABLE IF NOT EXISTS downloads (
    ts INTEGER NOT NULL, day TEXT NOT NULL, source TEXT NOT NULL, country TEXT, visitor TEXT)`,
  visits: `CREATE TABLE IF NOT EXISTS visits (
    ts INTEGER NOT NULL, day TEXT NOT NULL, page TEXT NOT NULL, referrer TEXT, country TEXT, visitor TEXT)`,
  usage_days: `CREATE TABLE IF NOT EXISTS usage_days (
    ts INTEGER NOT NULL, day TEXT NOT NULL, version TEXT, os INTEGER, service TEXT,
    translated INTEGER NOT NULL, translate_failed INTEGER NOT NULL,
    polished INTEGER NOT NULL, polish_failed INTEGER NOT NULL, active7 INTEGER NOT NULL, country TEXT)`,
  crashes: `CREATE TABLE IF NOT EXISTS crashes (
    ts INTEGER NOT NULL, day TEXT NOT NULL, time TEXT, version TEXT, build TEXT, os TEXT,
    type TEXT, signal TEXT, uuid TEXT, frames TEXT NOT NULL, country TEXT)`,
};

/** 往表里插一行（字段名 → 值），表不存在就先建再插。 */
export async function insert(db, table, row) {
  const keys = Object.keys(row);
  const stmt = db
    .prepare(`INSERT INTO ${table} (${keys.join(', ')}) VALUES (${keys.map(() => '?').join(', ')})`)
    .bind(...keys.map((k) => row[k] ?? null));
  try {
    await stmt.run();
  } catch (e) {
    if (!/no such table/i.test(String(e))) throw e;
    await db.prepare(TABLES[table]).run();
    await stmt.run();
  }
}

/** 读请求里的 JSON：超过大小或解析不了返回 null。 */
export async function readJson(request, maxBytes) {
  const text = await request.text();
  if (text.length > maxBytes) return null;
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

/** 网页来的请求（下载、主页访问）共有的几列：时间、北京日期、国家、IP 每天加盐的指纹。 */
export async function visitorRow(request, env) {
  const day = today();
  return {
    ts: Date.now(),
    day,
    country: request.cf?.country || null,
    visitor: await fingerprint(request.headers.get('cf-connecting-ip') || '', day, env.SALT),
  };
}

/** 收 App 发来的 JSON：只认 POST、限大小、能解析、校验通过才写。返回给 App 的响应。 */
export async function receive(context, table, maxBytes, validate) {
  const { request, env } = context;
  if (request.method !== 'POST') return new Response('Method not allowed', { status: 405 });
  if (!env.DB) return new Response(null, { status: 204 });
  const body = await readJson(request, maxBytes);
  const row = body && validate(body);
  if (!row) return new Response('Bad request', { status: 400 });
  try {
    // 接收时间只存到天：同一台 Mac 一次补发好几天时，几条记录不会因为时间挨着被认出来
    const ts = Math.floor(Date.now() / 86400e3) * 86400e3;
    await insert(env.DB, table, { ts, ...row, country: request.cf?.country || null });
  } catch (e) {
    console.error(`${table} insert failed`, e);
    return new Response('Error', { status: 500 });
  }
  return new Response(null, { status: 204 });
}

export function int(v, min, max) {
  return Number.isInteger(v) && v >= min && v <= max ? v : null;
}

export function str(v, pattern, max = 80) {
  return typeof v === 'string' && v.length <= max && pattern.test(v) ? v : null;
}

/** 本地日期，只收最近 15 天内的（App 本机最多留 14 个用过的日子，正常都在两周内）。 */
export function recentDay(v, now = Date.now()) {
  const day = str(v, /^\d{4}-\d{2}-\d{2}$/, 10);
  if (!day) return null;
  const age = (now - Date.parse(`${day}T00:00:00Z`)) / 86400e3;
  return age > -1 && age < 15 ? day : null;
}
