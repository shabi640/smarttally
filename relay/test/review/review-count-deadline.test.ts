// 复审 · 中：硬闸的计数请求不受 UPSTREAM_TIMEOUT_MS 那个总时限管（没有传 signal，也不听客户端断开），
// 还会被 SDK 按 UPSTREAM_MAX_RETRIES 重试。默认配置下计数接口不回应时，一次请求要等 3 × 180 秒才回 504，
// 期间占着这台设备的并发名额；而 PROTOCOL §1 告诉 App「服务器对一次上游调用最多等 180 秒，客户端超时设 ≥ 200 秒」。
// 修法方向：计数与转发共用同一个 AbortController / 同一个总时限；计数请求不重试（或重试也算在总时限内）。

import { afterEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody } from '../helpers/harness.js';
import { startStallUpstream } from './review-helpers.js';

const closers: Array<() => Promise<void> | void> = [];
afterEach(async () => {
  for (const c of closers.splice(0).reverse()) await c();
});

describe('复审 · 硬闸计数也要守 UPSTREAM_TIMEOUT_MS', () => {
  it('计数接口不回应：总耗时不该超过 UPSTREAM_TIMEOUT_MS 太多（现状是它的 3 倍以上）', async () => {
    const up = await startStallUpstream({ hangCount: true });
    closers.push(() => up.close());
    const h = await makeHarness({
      DEV_BYPASS_TOKEN: BYPASS,
      UPSTREAM_BASE_URL: up.url,
      UPSTREAM_TIMEOUT_MS: '1000',
      UPSTREAM_MAX_RETRIES: '2', // 比生产默认值（RULINGS H3-82 起是 1）还多一次：重试再多也守总时限（测试台默认把它压成 0）
      COUNT_TOKENS_ABOVE_BYTES: '0',
    });
    closers.push(() => h.close());
    const t0 = performance.now();
    const res = await h.keeper(simpleBody('tools'));
    const elapsed = performance.now() - t0;
    expect(res.status).toBe(504);
    expect(up.messageCalls).toBe(0); // 数不成就不转发：这点是对的
    expect(elapsed).toBeLessThan(2_000);
  }, 30_000);
});
