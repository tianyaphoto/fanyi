// POST /api/crash：App 闪退后下次启动发来的报告（2.2 起，见 Sources/UsageStats.swift）。
// 只有版本、系统版本、异常类型、出错线程的调用栈（自己的代码是地址偏移，用 dSYM 还原）。不存 IP。
import { receive, today, str } from '../../lib/stats.js';

// 帧：“Fanyi +0x1a2b” 或 “AppKit -[NSPasteboard xxx] + 36”，不许出现路径。
const FRAME = /^[^/\n]{1,300}$/;

export function validate(body) {
  if (!body || typeof body !== 'object' || body.v !== 1) return null;
  const frames = Array.isArray(body.frames) ? body.frames.slice(0, 40) : null;
  if (!frames || !frames.every((f) => typeof f === 'string' && FRAME.test(f))) return null;
  const type = str(body.type, /^[\w ]{0,80}$/);
  if (type === null) return null;
  return {
    day: today(),
    version: str(body.version, /^[\d.]{1,16}$/, 16),
    build: str(body.build, /^\d{1,8}$/, 8),
    os: str(body.os, /^[\w .()]{0,80}$/),
    type,
    signal: str(body.signal, /^\w{0,20}$/, 20),
    uuid: str(body.uuid, /^[0-9a-fA-F-]{36}$/, 36),
    frames: JSON.stringify(frames),
  };
}

export const onRequest = (context) => receive(context, 'crashes', 16384, validate);
