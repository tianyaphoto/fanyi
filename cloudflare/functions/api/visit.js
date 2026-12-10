// POST /api/visit：主页（GitHub Pages）打开时用 sendBeacon 报一下是哪一页、从哪个网站来。
// 存：日期、页面（zh / en）、来源网站的域名、国家、IP 每天加盐的指纹（只用来数“今天几个人”，跨天对不上）。
import { insert, visitorRow, sourceOf, readJson } from '../../lib/stats.js';

const PAGES = new Set(['zh', 'en']);

export async function onRequestPost({ request, env, waitUntil }) {
  // 先读完请求体再回应：回应发出后线上不一定还能读
  const body = await readJson(request, 512);
  if (env.DB && sourceOf(request.headers.get('user-agent')) === 'web' && PAGES.has(body?.page)) {
    waitUntil(record(request, env, body).catch((e) => console.error('visit insert failed', e)));
  }
  return new Response(null, { status: 204, headers: { 'access-control-allow-origin': '*' } });
}

async function record(request, env, body) {
  const ref = typeof body.ref === 'string' && /^[a-z0-9.-]{1,100}$/i.test(body.ref) ? body.ref.toLowerCase() : null;
  await insert(env.DB, 'visits', { ...(await visitorRow(request, env)), page: body.page, referrer: ref });
}
