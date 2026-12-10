// 计数服务的校验规则：node cloudflare/test.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { validate as usage } from './functions/api/usage.js';
import { validate as crash } from './functions/api/crash.js';
import { sourceOf, today, recentDay } from './lib/stats.js';

const now = Date.parse('2026-12-11T04:00:00Z');
const report = { v: 1, day: '2026-12-10', version: '2.2', os: 26, service: 'deepseek',
  translated: 3, translateFailed: 0, polished: 1, polishFailed: 1, active7: 1 };

test('使用统计：正常的收下，字段名换成表里的', () => {
  assert.deepEqual(usage(report, now), { day: '2026-12-10', version: '2.2', os: 26, service: 'deepseek',
    translated: 3, translate_failed: 0, polished: 1, polish_failed: 1, active7: 1 });
});

test('使用统计：坏的不收', () => {
  assert.equal(usage({ ...report, v: 2 }, now), null);
  assert.equal(usage({ ...report, day: '2026-11-01' }, now), null, '太久以前');
  assert.ok(usage({ ...report, day: '2026-11-28' }, now), '本机留的 14 天内都收');
  assert.equal(usage({ ...report, translated: -1 }, now), null);
  assert.equal(usage({ ...report, translated: 0, polished: 0, polishFailed: 0 }, now), null, '一次没用');
  assert.equal(usage({ ...report, active7: 9 }, now), null);
  assert.equal(usage(null, now), null);
});

test('使用统计：可选字段乱写只置空', () => {
  const row = usage({ ...report, version: '<script>', service: 'a b' }, now);
  assert.equal(row.version, null);
  assert.equal(row.service, null);
});

const crashBody = { v: 1, version: '2.1', build: '13',
  os: 'macOS 26.5.2 (25F84)', type: 'EXC_BAD_ACCESS', signal: 'SIGSEGV',
  uuid: '28bd42fc-6311-3c19-b2c0-c205c8617cec',
  frames: ['libobjc.A.dylib objc_msgSend + 32', 'Fanyi +0xdad00'] };

test('闪退报告：正常的收下', () => {
  const row = crash(crashBody);
  assert.equal(row.type, 'EXC_BAD_ACCESS');
  assert.deepEqual(JSON.parse(row.frames), crashBody.frames);
});

test('闪退报告：帧里有路径就不收', () => {
  assert.equal(crash({ ...crashBody, frames: ['/Users/x/Fanyi +0x1'] }), null);
  assert.equal(crash({ ...crashBody, frames: 'x' }), null);
});

test('来源和日期', () => {
  assert.equal(sourceOf('Homebrew/4.5 (Macintosh)'), 'brew');
  assert.equal(sourceOf('Fanyi/2.2 Sparkle/2.7'), 'app');
  assert.equal(sourceOf('curl/8.7.1'), 'other');
  assert.equal(sourceOf('Mozilla/5.0 (Macintosh) Safari/605'), 'web');
  assert.equal(today(Date.parse('2026-12-10T17:00:00Z')), '2026-12-11');
  assert.equal(recentDay('2026-12-12', now), '2026-12-12');
  assert.equal(recentDay('2026-12-13', now), null);
});
