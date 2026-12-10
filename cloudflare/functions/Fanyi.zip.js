// GET /Fanyi.zip：主页的下载按钮走这里，记一笔再跳到 GitHub 上最新版的安装包。
// 存：日期、来源（浏览器 / brew / 其他）、国家、IP 每天加盐的指纹。记数出错也照样跳转。
import { insert, visitorRow, sourceOf } from '../lib/stats.js';

const LATEST = 'https://github.com/tianyaphoto/fanyi/releases/latest/download/Fanyi.zip';

export async function onRequest({ request, env, waitUntil }) {
  if (env.DB && request.method === 'GET') {
    const record = async () => insert(env.DB, 'downloads', {
      ...(await visitorRow(request, env)),
      source: sourceOf(request.headers.get('user-agent')),
    });
    waitUntil(record().catch((e) => console.error('download insert failed', e)));
  }
  return Response.redirect(LATEST, 302);
}
