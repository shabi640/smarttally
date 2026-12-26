// 第四轮 W6 · 审查清单 E1（Windows 评测会话 2026-11-13【实测】）：中途断开 / 超时的请求不记账。
// 对方的复现：发一个请求，0.9 秒后断开，日志是 499 client_closed，没有任何用量和花费。原因有两层：
//  · 上游的第一个事件（message_start）还没到就断开：原来什么都不记；
//  · message_start 到了、最终用量（message_delta）没到：原来输出按「已收到的字节」估，而思考文本默认不返回，「想」的那段一个字节都看不见 ⇒ 记 0。
// 第一版（3f6b79bb）改成按上限记；对方用真上游复查之后（docs/v7/ai/win/win-w6-review-20261113.zh-CN.md），总控定了三处收紧：
//  · 收到过 message_start、没拿到最终用量：输出 = min(max_tokens, max(已知的 output_tokens, ⌈收到 message_start 之后经过的秒数 × 400⌉))
//    （400 = MAX_OUTPUT_TOKENS_PER_SECOND；对方实测 3,054 次不少于 400 token 的生成，最快每秒 348）；
//  · 连 message_start 都没收到：客户端断开的不记（对方的旁证：发出 0.15 / 0.4 秒后断开，上游没处理完输入）；
//    我们自己的总时限到点（上游一直没有任何事件）照旧按估算记（输入量过就用量的数、否则请求体字节数，输出 max_tokens）；
//  · 估算出来的用量不写进「这段对话有多大」的记忆（对方实测：连续断开，输入估算一次比一次大，第三次多走一次计数）。
// 上游其实没被调到的（明确回了错 / 根本没连上 / 被本服务自己挡掉）一律不记。三本账（每笔订阅每天、每期、全局日预算）与设备日 token 是同一批增量。
// 上游全是测试里现造的假货，不连 Anthropic。时间用测试台注入的钟（h.clock.now），不靠真的等。

import { afterEach, describe, expect, it } from 'vitest';
import { serve } from '@hono/node-server';
import { createServer, type ServerResponse } from 'node:http';
import type { AddressInfo } from 'node:net';
import { createApp, DEV_BYPASS_DEVICE } from '../../src/app.js';
import { loadConfig } from '../../src/config.js';
import { createLogger } from '../../src/log.js';
import { Store } from '../../src/store.js';
import { createAnthropicClient } from '../../src/keeper/upstream.js';
import { utcDay } from '../../src/limits.js';
import { FAKE_API_KEY } from '../helpers/fakeUpstream.js';
import { BYPASS, TEST_APP_ID, TEST_OTID, TEST_SECRET, makeHarness, simpleBody, type Harness } from '../helpers/harness.js';
import { startStallUpstream, type StallUpstream } from '../review/review-helpers.js';

const EXTRACT_MAX = 8_000; // EXTRACT_MAX_TOKENS 的默认值
const TOOLS_MAX = 12_000; // TOOLS_MAX_TOKENS 的默认值
const PER_SECOND = 400; // MAX_OUTPUT_TOKENS_PER_SECOND 的默认值
/** 默认单价（美元 / 百万 token）：输入 0.10、输出 0.50 → 微美元（与 pricing.ts 同一个算法：先算美元，再乘一百万取整）。 */
const micro = (input: number, output: number) => Math.round(((input * 0.1 + output * 0.5) / 1_000_000) * 1_000_000);

const closers: Array<() => Promise<void> | void> = [];
afterEach(async () => {
  for (const c of closers.splice(0).reverse()) await c();
});

/** 这一天（UTC）的正午：测试里往前拨几十秒的钟也不会跨天（日额度按 UTC 天记）。 */
const noonOf = (ms: number) => {
  const d = new Date(ms);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), 12);
};
async function harness(env: Record<string, string> = {}): Promise<Harness> {
  // 这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts
  const h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global', ...env });
  closers.push(() => h.close());
  h.clock.now = noonOf(h.clock.now);
  return h;
}
async function stall(inputTokens: number): Promise<StallUpstream> {
  const up = await startStallUpstream({ inputTokens });
  closers.push(() => up.close());
  return up;
}

/** 发出 message_start（带 `inputTokens` 的输入、输出 `startOutput`）之后停住，等测试叫 `fail()` 才发一个 error 事件收尾。 */
async function startHeldUpstream(inputTokens: number, startOutput = 0) {
  const open: ServerResponse[] = [];
  let calls = 0;
  const server = createServer((req, res) => {
    req.on('data', () => {});
    req.on('end', () => {
      calls++;
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      const start = {
        type: 'message_start',
        message: {
          id: 'msg_w6_held',
          type: 'message',
          role: 'assistant',
          model: 'claude-haiku-5-5',
          content: [],
          stop_reason: null,
          stop_sequence: null,
          stop_details: null,
          usage: { input_tokens: inputTokens, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: startOutput },
        },
      };
      res.write(`event: message_start\ndata: ${JSON.stringify(start)}\n\n`);
      open.push(res);
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  const up = {
    url: `http://127.0.0.1:${(server.address() as AddressInfo).port}`,
    calls: () => calls,
    /** 让卡着的那条流以一个 error 事件收尾（上游中途报错）。 */
    fail: () => {
      for (const res of open.splice(0)) res.end(`event: error\ndata: ${JSON.stringify({ type: 'error', error: { type: 'overloaded_error', message: 'busy' } })}\n\n`);
    },
    close: () =>
      new Promise<void>((r) => {
        server.closeAllConnections();
        server.close(() => r());
      }),
  };
  closers.push(() => up.close());
  return up;
}

const until = async (cond: () => boolean, ms = 5_000) => {
  const end = Date.now() + ms;
  while (!cond() && Date.now() < end) await new Promise((r) => setTimeout(r, 10));
  expect(cond()).toBe(true);
};
/** 进程内发一个掌柜请求（不等它回来）；`abort()` 就是客户端断开。 */
function send(h: Harness, body: unknown) {
  const ac = new AbortController();
  const done = h
    .request('/v1/keeper/messages', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${BYPASS}` },
      body: JSON.stringify(body),
      signal: ac.signal,
    })
    .then((r) => r.status)
    .catch(() => 0);
  return {
    abort: () => ac.abort(),
    /** 等服务端处理完（记账、日志落下）再看结果。 */
    settled: async () => {
      const status = await done;
      await new Promise((r) => setTimeout(r, 30));
      return status;
    },
  };
}
const requestLogs = (h: Harness) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request' && l.path === '/v1/keeper/messages');
const day = (h: Harness) => utcDay(h.clock.now);
const tokens = (h: Harness) => h.store.getDeviceUsage(DEV_BYPASS_DEVICE, day(h)).tokens;

describe('E1 · 收到过 message_start、没拿到最终用量：输出按「经过的秒数 × 400」估，不超过 max_tokens', () => {
  it('收到 message_start 之后 3 秒客户端断开：输入照 message_start，输出 ⌈3 × 400⌉ = 1,200', async () => {
    const up = await stall(1_000);
    const h = await harness({ UPSTREAM_BASE_URL: up.url });
    const r = send(h, simpleBody('extract'));
    await until(() => tokens(h) >= 1_000); // message_start 那一笔已经记上
    h.clock.now += 3_000;
    r.abort();
    expect(await r.settled()).toBe(499);
    expect(tokens(h)).toBe(1_000 + 3 * PER_SECOND);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(micro(1_000, 3 * PER_SECOND));
    expect(requestLogs(h).at(-1)).toMatchObject({ code: 'client_closed', est: true, in_tok: 1_000, out_tok: 3 * PER_SECOND });
  });

  it('过了很久才断开：封顶 max_tokens（extract 8,000）', async () => {
    const up = await stall(1_000);
    const h = await harness({ UPSTREAM_BASE_URL: up.url });
    const r = send(h, simpleBody('extract'));
    await until(() => tokens(h) >= 1_000);
    h.clock.now += 60_000; // 60 × 400 = 24,000 > 8,000
    r.abort();
    await r.settled();
    expect(tokens(h)).toBe(1_000 + EXTRACT_MAX);
  });

  it('刚收到就断开：按已知的 output_tokens（message_start 里带的 1），不按 0', async () => {
    const up = await stall(1_000);
    const h = await harness({ UPSTREAM_BASE_URL: up.url });
    const r = send(h, simpleBody('extract'));
    await until(() => tokens(h) >= 1_000);
    r.abort();
    await r.settled();
    expect(tokens(h)).toBe(1_000 + 1);
  });

  it('MAX_OUTPUT_TOKENS_PER_SECOND 可配：设成 100 时 3 秒记 300', async () => {
    const up = await stall(1_000);
    const h = await harness({ UPSTREAM_BASE_URL: up.url, MAX_OUTPUT_TOKENS_PER_SECOND: '100' });
    const r = send(h, simpleBody('extract'));
    await until(() => tokens(h) >= 1_000);
    h.clock.now += 3_000;
    r.abort();
    await r.settled();
    expect(tokens(h)).toBe(1_000 + 300);
  });

  it('上游中途报错（message_start 之后 2.5 秒来了 error 事件）：输出 ⌈2.5 × 400⌉ = 1,000', async () => {
    const up = await startHeldUpstream(500);
    const h = await harness({ UPSTREAM_BASE_URL: up.url });
    const r = send(h, simpleBody('extract'));
    await until(() => tokens(h) >= 500);
    h.clock.now += 2_500;
    up.fail();
    expect(await r.settled()).toBe(503);
    expect(tokens(h)).toBe(500 + 1_000);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(micro(500, 1_000));
  });

  it('总时限到点（收到 message_start 之后 10 秒）：tools 路线记 4,000；订阅每天、每期、全局日预算三本账同一个数', async () => {
    const up = await stall(1_000);
    // 这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts
    const h = await makeHarness({ UPSTREAM_BASE_URL: up.url, UPSTREAM_TIMEOUT_MS: '1000', INFERENCE_GEO: 'global' });
    closers.push(() => h.close());
    h.clock.now = noonOf(h.clock.now);
    const s = h.enroll();
    const pending = h.signedKeeper(s, simpleBody('tools'));
    await until(() => h.store.getDeviceUsage(s.dev.keyIdB64, day(h)).tokens >= 1_000);
    h.clock.now += 10_000;
    const res = await pending;
    expect(res.status).toBe(504);
    const out = 10 * PER_SECOND;
    const cost = micro(1_000, out);
    expect(h.store.getSubscriptionUsage(TEST_OTID, day(h))).toMatchObject({ requests: 1, tokens: 1_000 + out, costMicroUsd: cost });
    expect(h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd).toBe(cost);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(cost);
    expect(h.store.getDeviceUsage(s.dev.keyIdB64, day(h)).tokens).toBe(1_000 + out);
  });

  it('流式（真 HTTP 服务，钟注入）：收到 message_start 后 5 秒客户端断开，输出记 2,000', async () => {
    const INPUT = 2_000;
    const up = await stall(INPUT);
    const cfg = loadConfig({
      ANTHROPIC_API_KEY: FAKE_API_KEY,
      APP_ID: TEST_APP_ID,
      SESSION_SECRET: TEST_SECRET,
      UPSTREAM_BASE_URL: up.url,
      UPSTREAM_MAX_RETRIES: '0',
      DEV_BYPASS_TOKEN: BYPASS,
      APP_ATTEST_ENV: 'development',
      DATABASE_PATH: ':memory:',
    });
    const store = new Store(':memory:');
    closers.push(() => store.close());
    const clock = { now: noonOf(Date.now()) };
    const { app } = createApp({ cfg, store, logger: createLogger(() => {}), anthropic: createAnthropicClient(cfg), rootCa: undefined, now: () => clock.now });
    const server = serve({ fetch: app.fetch, hostname: '127.0.0.1', port: 0 });
    await new Promise((r) => server.once('listening', r));
    closers.push(
      () =>
        new Promise<void>((r) => {
          (server as unknown as { closeAllConnections?: () => void }).closeAllConnections?.();
          server.close(() => r());
        }),
    );
    const ac = new AbortController();
    const res = await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}/v1/keeper/messages`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${BYPASS}` },
      body: JSON.stringify(simpleBody('tools', { stream: true })),
      signal: ac.signal,
    });
    expect(res.status).toBe(200);
    await res.body!.getReader().read();
    clock.now += 5_000;
    ac.abort();
    await until(() => up.closedByPeer === 1);
    await new Promise((r) => setTimeout(r, 100));
    expect(store.getDeviceUsage(DEV_BYPASS_DEVICE, utcDay(clock.now)).tokens).toBe(INPUT + 5 * PER_SECOND);
  });
});

describe('E1 · 连 message_start 都没收到：按「谁结束的」分', () => {
  it('客户端断开（对方实测的那种：上游收下请求、还没发第一个事件）：不记', async () => {
    const h = await harness();
    h.upstream.enqueue({ kind: 'hang' });
    const r = send(h, simpleBody('extract'));
    await until(() => h.upstream.messageCalls().length === 1);
    r.abort();
    expect(await r.settled()).toBe(499);
    expect(h.store.getDeviceUsage(DEV_BYPASS_DEVICE, day(h))).toEqual({ requests: 1, tokens: 0 });
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(0);
    const log = requestLogs(h).at(-1);
    expect(log).toMatchObject({ status: 499, code: 'client_closed' });
    expect(log.est).toBeUndefined();
  });

  it('我们自己的总时限到点（上游一直没有任何事件）：照旧按估算记——输入按请求体字节数、输出按 max_tokens', async () => {
    const h = await harness({ UPSTREAM_TIMEOUT_MS: '1000' });
    h.upstream.enqueue({ kind: 'hang' });
    const body = simpleBody('extract');
    const res = await h.keeper(body);
    expect(res.status).toBe(504);
    const bytes = Buffer.byteLength(JSON.stringify(body));
    expect(tokens(h)).toBe(bytes + EXTRACT_MAX);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(micro(bytes, EXTRACT_MAX));
    await new Promise((r) => setTimeout(r, 30));
    expect(requestLogs(h).at(-1)).toMatchObject({ status: 504, code: 'upstream_timeout', est: true, in_tok: bytes, out_tok: EXTRACT_MAX });
  });

  it('量过 token 的请求（硬闸计数过）到点：输入按量到的数', async () => {
    const h = await harness({ COUNT_TOKENS_ABOVE_BYTES: '0', UPSTREAM_TIMEOUT_MS: '1000' });
    h.upstream.countTokens(() => 5_000);
    h.upstream.enqueue({ kind: 'hang' });
    expect((await h.keeper(simpleBody('extract'))).status).toBe(504);
    expect(tokens(h)).toBe(5_000 + EXTRACT_MAX);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(micro(5_000, EXTRACT_MAX));
  });
});

describe('E1 · 估算出来的用量不写进「这段对话有多大」的记忆（对方复查的问题 1）', () => {
  it('同一段对话连续两次到点（都按估算记）：第二次的输入估算不比第一次大；之后正常发一次，不先数 token', async () => {
    const h = await harness({ UPSTREAM_TIMEOUT_MS: '1000' });
    const body = { route: 'tools', conversation_id: 'c_w6_memory', request: { messages: [{ role: 'user', content: '星巴克 32' }] } };
    h.upstream.enqueue({ kind: 'hang' }, { kind: 'hang' });
    expect((await h.keeper(body)).status).toBe(504);
    expect((await h.keeper(body)).status).toBe(504);
    expect((await h.keeper(body)).status).toBe(200);
    await new Promise((r) => setTimeout(r, 30));
    const [first, second, third] = requestLogs(h);
    expect(first).toMatchObject({ est: true, out_tok: TOOLS_MAX });
    expect(second).toMatchObject({ est: true, out_tok: TOOLS_MAX });
    expect(second.in_tok).toBeLessThanOrEqual(first.in_tok); // 修之前：第一次的输入 + 12,000
    expect(third.gate).toBeUndefined(); // 修之前：两次估算把会话规模记过 60,000，这一次先数 token
    expect(h.upstream.countCalls()).toHaveLength(0);
  });

  it('收到过 message_start 之后断开的那一笔同样不写：上游回的输入 59,000 + 估的输出，不会让下一句先数 token', async () => {
    const up = await stall(59_000);
    const h = await harness({ UPSTREAM_BASE_URL: up.url });
    const body = { route: 'tools', conversation_id: 'c_w6_memory2', request: { messages: [{ role: 'user', content: '星巴克 32' }] } };
    const r = send(h, body);
    await until(() => tokens(h) >= 59_000);
    h.clock.now += 10_000; // 估的输出 4,000：59,000 + 4,000 过了 60,000 的线
    r.abort();
    await r.settled();
    const second = send(h, body);
    await until(() => up.messageCalls === 2);
    second.abort();
    await second.settled();
    expect(requestLogs(h).at(-1)?.gate).toBeUndefined(); // 修之前：gate: context（先数了一次）
    expect(up.countCalls).toBe(0);
  });
});

describe('E1 · 上游其实没被调到的，不多记', () => {
  const cases: Array<[string, { status: number; body: unknown; headers?: Record<string, string> }]> = [
    ['529 忙', { status: 529, body: { type: 'error', error: { type: 'overloaded_error', message: 'Overloaded' } } }],
    ['429 被限流', { status: 429, body: { type: 'error', error: { type: 'rate_limit_error', message: 'slow' } }, headers: { 'retry-after': '3' } }],
    ['400 拒收', { status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: 'bad' } } }],
  ];
  for (const [name, err] of cases) {
    it(`上游一开头就回 ${name}：不记 token、不记花费（请求次数照旧记一次）`, async () => {
      const h = await harness();
      h.upstream.enqueue({ kind: 'http_error', ...err });
      const res = await h.keeper(simpleBody('extract'));
      expect(res.status).toBeGreaterThanOrEqual(400);
      expect(h.store.getDeviceUsage(DEV_BYPASS_DEVICE, day(h))).toEqual({ requests: 1, tokens: 0 });
      expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(0);
    });
  }

  it('HTTP 200 之后第一个事件就是 error（上游接了又说忙，没开始算）：不记', async () => {
    // 假上游的 stream_error 会先发 message_start；这里要的是「200 + 直接 error 事件」，单独起一个只回这一个事件的上游。
    const server = createServer((req, res) => {
      req.on('data', () => {});
      req.on('end', () => {
        res.writeHead(200, { 'content-type': 'text/event-stream' });
        res.end(`event: error\ndata: ${JSON.stringify({ type: 'error', error: { type: 'overloaded_error', message: 'busy' } })}\n\n`);
      });
    });
    await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
    closers.push(() => new Promise<void>((r) => server.close(() => r())));
    const h = await harness({ UPSTREAM_BASE_URL: `http://127.0.0.1:${(server.address() as AddressInfo).port}` });
    const res = await h.keeper(simpleBody('extract'));
    expect(res.status).toBe(503);
    expect(tokens(h)).toBe(0);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(0);
  });

  it('连不上上游：不记', async () => {
    const h = await harness({ UPSTREAM_BASE_URL: 'http://127.0.0.1:9' });
    const res = await h.keeper(simpleBody('extract'));
    expect(res.status).toBe(502);
    expect(tokens(h)).toBe(0);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(0);
  });

  it('被本服务自己挡掉的（硬闸 422）：没到上游，不记', async () => {
    const h = await harness({ COUNT_TOKENS_ABOVE_BYTES: '0' });
    h.upstream.countTokens(() => 95_001);
    const res = await h.keeper(simpleBody('tools'));
    expect(res.status).toBe(422);
    expect(h.upstream.messageCalls()).toHaveLength(0);
    expect(tokens(h)).toBe(0);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(0);
  });

  it('客户端在硬闸计数还没回来时就断开：请求没发给上游，不记', async () => {
    const up = await startStallUpstream({ hangCount: true });
    closers.push(() => up.close());
    const h = await harness({ UPSTREAM_BASE_URL: up.url, COUNT_TOKENS_ABOVE_BYTES: '0' });
    const r = send(h, simpleBody('tools'));
    await until(() => up.countCalls === 1);
    r.abort();
    expect(await r.settled()).toBe(499);
    expect(up.messageCalls).toBe(0);
    expect(tokens(h)).toBe(0);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(0);
  });

  it('正常结束的照最终 usage 记，不按上限', async () => {
    const h = await harness();
    const res = await h.keeper(simpleBody('extract'));
    expect(res.status).toBe(200);
    // 假上游默认回答的 usage：输入 120、输出 30
    expect(tokens(h)).toBe(150);
    expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(micro(120, 30));
    await new Promise((r) => setTimeout(r, 30));
    expect(requestLogs(h).at(-1)?.est).toBeUndefined();
  });
});
