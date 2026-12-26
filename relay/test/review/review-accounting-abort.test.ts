// 复审 · 高：记账只发生在 finalMessage() 成功之后。上游一旦发出 message_start（输入已经处理、已经计费），
// 之后无论是客户端断开、服务器自己的 UPSTREAM_TIMEOUT_MS 到点、还是流中途出错，这次请求的 token 与花费都记 0。
// 后果：持有会话令牌的人每次发满 10 万 token 的输入、收到第一个事件就断开，设备日 token 额度与全局日预算永远不动
// （只剩每天请求次数这一道）；正常使用里用户中途关掉掌柜、超时的请求也都不进账，估算花费系统性偏低。
// 修法方向：收到 message_start 就把输入侧（input + cache 读写）先记上；结束 / 中止 / 出错时再补输出侧
// （用 stream.currentMessage 或最后一个 message_delta 的 usage）。

import { afterEach, describe, expect, it } from 'vitest';
import { serve } from '@hono/node-server';
import type { AddressInfo } from 'node:net';
import { createApp } from '../../src/app.js';
import { loadConfig } from '../../src/config.js';
import { createLogger } from '../../src/log.js';
import { Store } from '../../src/store.js';
import { createAnthropicClient } from '../../src/keeper/upstream.js';
import { utcDay } from '../../src/limits.js';
import { DEV_BYPASS_DEVICE } from '../../src/app.js';
import { FAKE_API_KEY } from '../helpers/fakeUpstream.js';
import { BYPASS, TEST_APP_ID, TEST_SECRET, makeHarness, simpleBody } from '../helpers/harness.js';
import { startStallUpstream, type StallUpstream } from './review-helpers.js';

const INPUT = 90_000;
const closers: Array<() => Promise<void> | void> = [];
afterEach(async () => {
  for (const c of closers.splice(0).reverse()) await c();
});

async function stall(): Promise<StallUpstream> {
  const up = await startStallUpstream({ inputTokens: INPUT });
  closers.push(() => up.close());
  return up;
}

describe('复审 · 记账：上游已开始计费的请求，中止 / 超时后也要进账', () => {
  for (const stream of [true, false]) {
    it(`上游发出 message_start（输入 ${INPUT}）后卡住，UPSTREAM_TIMEOUT_MS 到点中止（stream=${stream}）`, async () => {
      const up = await stall();
      const h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, UPSTREAM_BASE_URL: up.url, UPSTREAM_TIMEOUT_MS: '1000' });
      closers.push(() => h.close());
      const res = await h.keeper(simpleBody('tools', { stream }));
      await res.text(); // 等响应（或 SSE 流）结束
      expect(up.messageCalls).toBe(1);
      const day = utcDay(h.clock.now);
      expect(h.store.getDeviceUsage(DEV_BYPASS_DEVICE, day).tokens).toBeGreaterThanOrEqual(INPUT);
      expect(h.store.getGlobalCostMicroUsd(day)).toBeGreaterThan(0);
    });
  }

  it('真 HTTP 服务：客户端收到第一个事件就断开——上游被取消（这点是对的），但这次的输入也要进账', async () => {
    const up = await stall();
    const cfg = loadConfig({
      ANTHROPIC_API_KEY: FAKE_API_KEY,
      APP_ID: TEST_APP_ID,
      SESSION_SECRET: TEST_SECRET,
      UPSTREAM_BASE_URL: up.url,
      UPSTREAM_MAX_RETRIES: '0',
      DEV_BYPASS_TOKEN: BYPASS,
      APP_ATTEST_ENV: 'development', // 开发旁路只在非生产配置下存在
      DATABASE_PATH: ':memory:',
    });
    const store = new Store(':memory:');
    closers.push(() => store.close());
    const { app } = createApp({ cfg, store, logger: createLogger(() => {}), anthropic: createAnthropicClient(cfg), rootCa: undefined });
    const server = serve({ fetch: app.fetch, hostname: '127.0.0.1', port: 0 });
    await new Promise((r) => server.once('listening', r));
    closers.push(
      () =>
        new Promise<void>((r) => {
          (server as unknown as { closeAllConnections?: () => void }).closeAllConnections?.();
          server.close(() => r());
        }),
    );
    const port = (server.address() as AddressInfo).port;

    const ac = new AbortController();
    const res = await fetch(`http://127.0.0.1:${port}/v1/keeper/messages`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${BYPASS}` },
      body: JSON.stringify(simpleBody('tools', { stream: true })),
      signal: ac.signal,
    });
    expect(res.status).toBe(200);
    const first = await res.body!.getReader().read();
    expect(Buffer.from(first.value!).toString('utf8')).toContain('message_start');
    ac.abort();

    // 等 relay 把上游连接取消掉（最多 5 秒）。
    const until = Date.now() + 5_000;
    while (up.closedByPeer === 0 && Date.now() < until) await new Promise((r) => setTimeout(r, 20));
    expect(up.closedByPeer).toBe(1); // 客户端断开 → 上游取消：现状就是对的
    await new Promise((r) => setTimeout(r, 100));

    const day = utcDay(Date.now());
    expect(store.getDeviceUsage(DEV_BYPASS_DEVICE, day).tokens).toBeGreaterThanOrEqual(INPUT);
    expect(store.getGlobalCostMicroUsd(day)).toBeGreaterThan(0);
  });
});
