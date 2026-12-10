// 把 GitHub Pages 上的更新信息原样转给 App，顺便记一笔“今天有一台机器检查了更新”。
// 只记：日期、版本号、IP 加盐后的指纹（用来去重，每月换盐）。不存 IP，不含任何翻译内容。
// 这里出任何问题 App 都会改去 GitHub Pages 直接取（见 Sources/Updater.swift），不影响更新。
import { today, fingerprint } from '../lib/stats.js';

const UPSTREAM = 'https://tianyaphoto.github.io/fanyi/appcast.xml';

export async function onRequestGet({ request, env, waitUntil }) {
  const upstream = await fetch(UPSTREAM, { cf: { cacheTtl: 300, cacheEverything: true } });
  if (!upstream.ok) return new Response('upstream error', { status: 502 });
  waitUntil(record(request, env).catch(() => {}));
  return new Response(upstream.body, {
    headers: { 'content-type': 'application/xml; charset=utf-8', 'cache-control': 'no-store' },
  });
}

async function record(request, env) {
  // 只数 App 自己发的请求（带版本号），爬虫和浏览器不算。
  const version = new URL(request.url).searchParams.get('v') || '';
  if (!/^\d+(\.\d+){0,3}$/.test(version) || !env.DB) return;
  const day = today();
  const machine = await fingerprint(request.headers.get('cf-connecting-ip') || '', day.slice(0, 7), env.SALT);
  await env.DB.prepare(
    `INSERT INTO checks (day, machine, version) VALUES (?, ?, ?)
     ON CONFLICT (day, machine, version) DO UPDATE SET hits = hits + 1`
  ).bind(day, machine, version).run();
}
