// R8b · 模型的运行地点固定在美国（INFERENCE_GEO，默认 us）。出处：https://platform.claude.com/docs/en/manage-claude/data-residency（2026-11-17 核）：
//  · `inference_geo` 是 POST /v1/messages 的顶层参数，取值 "global" / "us"；计数接口的参数表里没有这一项；
//  · 回包 usage.inference_geo 报这次实际在哪儿运行；
//  · "us" 时所有类别的 token（输入、输出、缓存写、缓存读）都按标准价的 1.1 倍计费。
// 这里钉：配置怎么读、请求怎么带（消息请求带、计数请求不带）、花费估算跟着 ×1.1（顶层用量 / 压缩步 / message_start 先记的输入侧 / 中止补记）、
// 三道上限的数不改但比的是 ×1.1 之后的估算、回包报的运行地点怎么进日志、报错了的怎么告警（不拦请求）。
// 上游全是测试里现造的假货，不连 Anthropic，也没有任何真 key。

import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterEach, describe, expect, it } from 'vitest';
import { ConfigError, loadConfig, US_INFERENCE_PRICE_MULTIPLIER } from '../../src/config.js';
import { KEEPER_PATH } from '../../src/app.js';
import { utcDay } from '../../src/limits.js';
import { textMessage } from '../helpers/fakeUpstream.js';
import { BYPASS, makeHarness, simpleBody, TEST_OTID, type Harness } from '../helpers/harness.js';

const base = {
  ANTHROPIC_API_KEY: 'fake-test-key-NOT-A-REAL-KEY-0000',
  APP_ID: 'ABCDE12345.com.example.relaytest',
  SESSION_SECRET: 's'.repeat(40),
};

const closers: Array<() => Promise<void> | void> = [];
afterEach(async () => {
  for (const c of closers.splice(0).reverse()) await c();
});
async function harness(env: Record<string, string> = {}): Promise<Harness> {
  const h = await makeHarness(env);
  closers.push(() => h.close());
  return h;
}

/** 上游下一次回答：输入侧 / 输出各 `u` 个 token（默认全 0），可带运行地点与压缩步。 */
const answer = (u: Record<string, unknown>) =>
  ({
    kind: 'message' as const,
    message: textMessage('好', { usage: { input_tokens: 0, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 0, ...u } }),
  });
const requestLogs = (h: Harness) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request' && l.path === KEEPER_PATH);
const events = (h: Harness, name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);
const day = (h: Harness) => utcDay(h.clock.now);
const until = async (cond: () => boolean, ms = 5_000) => {
  const end = Date.now() + ms;
  while (!cond() && Date.now() < end) await new Promise((r) => setTimeout(r, 10));
  expect(cond()).toBe(true);
};
/** 这一天（UTC）的正午：往前拨十几秒的钟也不会跨天。 */
const noonOf = (ms: number) => {
  const d = new Date(ms);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), 12);
};

/** 发出 message_start（带 `usage`）之后就停住的假上游：用来测中止补记。 */
async function startHeldUpstream(usage: Record<string, unknown>) {
  const server = createServer((req, res) => {
    req.on('data', () => {});
    req.on('end', () => {
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      const start = {
        type: 'message_start',
        message: {
          id: 'msg_r8b_held',
          type: 'message',
          role: 'assistant',
          model: 'claude-haiku-5-5',
          content: [],
          stop_reason: null,
          stop_sequence: null,
          stop_details: null,
          usage: { cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 0, ...usage },
        },
      };
      res.write(`event: message_start\ndata: ${JSON.stringify(start)}\n\n`);
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  closers.push(
    () =>
      new Promise<void>((r) => {
        server.closeAllConnections();
        server.close(() => r());
      }),
  );
  return `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
}

describe('配置 INFERENCE_GEO', () => {
  it('默认 us：没设、空串、带首尾空白都读成 us；global 也认；乘数跟着走（us ⇒ 1.1，global ⇒ 1），四个标准单价不变', () => {
    expect(loadConfig(base).inferenceGeo).toBe('us');
    expect(loadConfig({ ...base, INFERENCE_GEO: '' }).inferenceGeo).toBe('us');
    expect(loadConfig({ ...base, INFERENCE_GEO: '   ' }).inferenceGeo).toBe('us');
    expect(loadConfig({ ...base, INFERENCE_GEO: ' us ' }).inferenceGeo).toBe('us');
    expect(loadConfig({ ...base, INFERENCE_GEO: 'us' }).inferenceGeo).toBe('us');
    expect(loadConfig({ ...base, INFERENCE_GEO: 'global' }).inferenceGeo).toBe('global');
    expect(loadConfig({ ...base, INFERENCE_GEO: ' global ' }).inferenceGeo).toBe('global');
    expect(US_INFERENCE_PRICE_MULTIPLIER).toBe(1.1);
    expect(loadConfig(base).prices.inferenceGeoMultiplier).toBe(1.1);
    expect(loadConfig({ ...base, INFERENCE_GEO: 'global' }).prices.inferenceGeoMultiplier).toBe(1);
    // PRICE_* 仍是官方标准价：us 时不改这四个数，乘数另算
    expect(loadConfig(base).prices.normal).toEqual({ input: 0.1, cacheWrite: 0.125, cacheRead: 0.01, output: 0.5 });
    expect(loadConfig(base).prices.long).toEqual({ input: 0.5, cacheWrite: 0.625, cacheRead: 0.05, output: 2.5 });
  });

  for (const bad of ['US', 'Us', 'eu', 'asia', 'true', 'us,global', 'global,us', 'u s', 'none', '1']) {
    it(`非法值 "${bad}" 让配置读不过（服务拒绝启动），信息里有 INFERENCE_GEO`, () => {
      expect(() => loadConfig({ ...base, INFERENCE_GEO: bad })).toThrow(ConfigError);
      expect(() => loadConfig({ ...base, INFERENCE_GEO: bad })).toThrow('INFERENCE_GEO');
    });
  }

  it('和别的问题一起列出来', () => {
    try {
      loadConfig({ SESSION_SECRET: 'short', INFERENCE_GEO: 'eu' });
      expect.unreachable();
    } catch (e) {
      expect(e).toBeInstanceOf(ConfigError);
      const p = (e as ConfigError).problems.join('\n');
      expect(p).toContain('INFERENCE_GEO');
      expect(p).toContain('ANTHROPIC_API_KEY');
    }
  });
});

describe('发给上游的请求', () => {
  it('默认配置：extract、tools 两条路线的消息请求都带顶层 inference_geo: "us"（流式一律）', async () => {
    const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
    expect(h.cfg.inferenceGeo).toBe('us');
    expect((await h.keeper(simpleBody('extract'))).status).toBe(200);
    expect((await h.keeper(simpleBody('tools'))).status).toBe(200);
    const calls = h.upstream.messageCalls();
    expect(calls).toHaveLength(2);
    for (const c of calls) {
      expect(c.body.inference_geo).toBe('us');
      expect(c.body.stream).toBe(true);
    }
  });

  it('INFERENCE_GEO=global：两条路线都显式带 "global"（不靠工作区的默认）', async () => {
    const h = await harness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global' });
    expect((await h.keeper(simpleBody('extract'))).status).toBe(200);
    expect((await h.keeper(simpleBody('tools'))).status).toBe(200);
    const calls = h.upstream.messageCalls();
    expect(calls).toHaveLength(2);
    for (const c of calls) expect(c.body.inference_geo).toBe('global');
  });

  it('客户端带的 inference_geo 进不来（请求体里不认这个字段）；上游拿到的仍是服务器配的值', async () => {
    const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
    const res = await h.keeper(simpleBody('extract', { inference_geo: 'global' }));
    expect(res.status).toBe(400); // 白名单之外的字段整份拒绝（sanitize.ts）：钉死字段名单这次没改
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('硬闸计数请求不带 inference_geo（计数接口的参数表里没有这一项），紧接着那个消息请求带', async () => {
    const h = await harness({ DEV_BYPASS_TOKEN: BYPASS, COUNT_TOKENS_ABOVE_BYTES: '0' });
    h.upstream.countTokens(() => 1_234);
    expect((await h.keeper(simpleBody('extract'))).status).toBe(200);
    expect((await h.keeper(simpleBody('tools'))).status).toBe(200);
    const counts = h.upstream.countCalls();
    const messages = h.upstream.messageCalls();
    expect(counts).toHaveLength(2);
    expect(messages).toHaveLength(2);
    for (const c of counts) expect(c.body).not.toHaveProperty('inference_geo');
    for (const m of messages) expect(m.body.inference_geo).toBe('us');
    // 先数后发：每对里计数在前
    const order = h.upstream.calls.map((c) => c.path);
    expect(order).toEqual(['/v1/messages/count_tokens', '/v1/messages', '/v1/messages/count_tokens', '/v1/messages']);
  });
});

describe('花费估算：us 时是标准价的 1.1 倍', () => {
  /** 同一份上游用量，在 `geo` 配置下发一次（真设备 + 订阅），读三处账与日志里的花费。 */
  async function spendOnce(geo: 'us' | 'global', usage: Record<string, unknown>, route: 'extract' | 'tools' = 'extract') {
    const h = await harness({ INFERENCE_GEO: geo });
    h.upstream.enqueue(answer(usage));
    const res = await h.signedKeeper(h.enroll(), simpleBody(route));
    expect(res.status).toBe(200);
    await new Promise((r) => setTimeout(r, 20));
    const log = requestLogs(h).at(-1);
    return {
      subscription: h.store.getSubscriptionUsage(TEST_OTID, day(h)).costMicroUsd,
      period: h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd,
      global: h.store.getGlobalCostMicroUsd(day(h)),
      logCostUsd: log?.cost_usd as number,
    };
  }

  it('顶层用量：输出 2,000,000 token（$0.50 / 百万）——global 记 1,000,000 微美元，us 记 1,100,000；订阅每天 / 每期、全局、日志 cost_usd 同一个数', async () => {
    const g = await spendOnce('global', { output_tokens: 2_000_000 });
    expect(g).toEqual({ subscription: 1_000_000, period: 1_000_000, global: 1_000_000, logCostUsd: 1 });
    const u = await spendOnce('us', { output_tokens: 2_000_000 });
    expect(u).toEqual({ subscription: 1_100_000, period: 1_100_000, global: 1_100_000, logCostUsd: 1.1 });
  });

  it('四类 token（输入、缓存写、缓存读、输出）都乘 1.1', async () => {
    const usage = { input_tokens: 40_000, cache_creation_input_tokens: 20_000, cache_read_input_tokens: 30_000, output_tokens: 2_000_000 };
    // 40,000×0.10 + 20,000×0.125 + 30,000×0.01 + 2,000,000×0.50 = 4,000 + 2,500 + 300 + 1,000,000 = 1,006,800 微美元（标准价）
    const g = await spendOnce('global', usage);
    expect(g.global).toBe(1_006_800);
    const u = await spendOnce('us', usage);
    expect(u.global).toBe(1_107_480); // 1,006,800 × 1.1
    expect(u.subscription).toBe(1_107_480);
    expect(u.logCostUsd).toBe(1.10748);
    // 一类一类单独看：每一类各自都是 1.1 倍（提示都不过 100,000，按普通档）
    const each: Array<[string, number, number]> = [
      ['input_tokens', 90_000, 9_000], // 90,000 × 0.10 = 9,000 微美元
      ['cache_creation_input_tokens', 80_000, 10_000], // 80,000 × 0.125
      ['cache_read_input_tokens', 90_000, 900], // 90,000 × 0.01
      ['output_tokens', 20_000, 10_000], // 20,000 × 0.50
    ];
    for (const [field, tokens, standardMicro] of each) {
      const gg = await spendOnce('global', { [field]: tokens });
      const uu = await spendOnce('us', { [field]: tokens });
      expect(gg.global, `${field} 标准价`).toBe(standardMicro);
      expect(uu.global, `${field} × 1.1`).toBe(Math.round(standardMicro * 1.1));
    }
  });

  it('长上下文档（提示 > 100,000）同样 ×1.1：先按档取单价，再乘', async () => {
    // 100,001 × $0.50/M + 1,000 × $2.50/M = 50,000.5 + 2,500 = 52,500.5 → 标准价 52,501 微美元（既有测试同一数）；us = 57,750.55 → 57,751
    const g = await spendOnce('global', { input_tokens: 100_001, output_tokens: 1_000 });
    expect(g.global).toBe(52_501);
    const u = await spendOnce('us', { input_tokens: 100_001, output_tokens: 1_000 });
    expect(u.global).toBe(57_751);
  });

  it('压缩那一步（usage.iterations 里 type=compaction）同样 ×1.1', async () => {
    // 顶层用量全 0，只有压缩步：输出 2,000,000 → $1
    const usage = {
      iterations: [{ type: 'compaction', input_tokens: 0, output_tokens: 2_000_000, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 }],
    };
    const g = await spendOnce('global', usage, 'tools');
    expect(g).toMatchObject({ subscription: 1_000_000, global: 1_000_000, logCostUsd: 1 });
    const u = await spendOnce('us', usage, 'tools');
    expect(u).toMatchObject({ subscription: 1_100_000, global: 1_100_000, logCostUsd: 1.1 });
  });

  it('中止补记：message_start 的输入侧先记（×1.1），客户端 / 总时限中止时补的输出估算同样 ×1.1；三本账一个数', async () => {
    async function aborted(geo: 'us' | 'global') {
      const url = await startHeldUpstream({ input_tokens: 1_000 });
      const h = await harness({ UPSTREAM_BASE_URL: url, UPSTREAM_TIMEOUT_MS: '1000', INFERENCE_GEO: geo });
      h.clock.now = noonOf(h.clock.now);
      const s = h.enroll();
      const pending = h.signedKeeper(s, simpleBody('tools'));
      await until(() => h.store.getDeviceUsage(s.dev.keyIdB64, day(h)).tokens >= 1_000);
      // 收到 message_start 之后、还没中止：输入侧 1,000 × $0.10/M = 100 微美元（标准价）
      const inputSide = h.store.getGlobalCostMicroUsd(day(h));
      h.clock.now += 10_000; // 10 秒 × 每秒 400 = 4,000 token 输出
      const res = await pending;
      expect(res.status).toBe(504);
      await new Promise((r) => setTimeout(r, 30));
      return {
        inputSide,
        subscription: h.store.getSubscriptionUsage(TEST_OTID, day(h)).costMicroUsd,
        period: h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd,
        global: h.store.getGlobalCostMicroUsd(day(h)),
        logCostUsd: requestLogs(h).at(-1)?.cost_usd as number,
      };
    }
    // 标准价：1,000 × 0.10 + 4,000 × 0.50 = 100 + 2,000 = 2,100 微美元
    expect(await aborted('global')).toEqual({ inputSide: 100, subscription: 2_100, period: 2_100, global: 2_100, logCostUsd: 0.0021 });
    // us：100 × 1.1 = 110；2,100 × 1.1 = 2,310
    expect(await aborted('us')).toEqual({ inputSide: 110, subscription: 2_310, period: 2_310, global: 2_310, logCostUsd: 0.00231 });
  });
});

describe('三道上限的数不改，比的是 ×1.1 之后的估算', () => {
  async function secondRequest(geo: 'us' | 'global') {
    const h = await harness({ INFERENCE_GEO: geo });
    expect(h.cfg.subscriptionDailyBudgetUsd).toBe(1); // 上限的数没改：每天 $1
    expect(h.cfg.subscriptionPeriodBudgetUsd).toBe(3);
    expect(h.cfg.globalDailyBudgetUsd).toBe(5);
    const s = h.enroll();
    // 标准价 $0.95：输出 1,900,000 × $0.50 / 百万
    h.upstream.enqueue(answer({ output_tokens: 1_900_000 }));
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
    const spent = h.store.getSubscriptionUsage(TEST_OTID, day(h)).costMicroUsd;
    const next = await h.signedKeeper(s, simpleBody());
    return { spent, status: next.status, code: ((await next.json()) as any).error?.code as string | undefined, upstreamCalls: h.upstream.messageCalls().length };
  }

  it('us：$0.95 的标准用量记成 $1.045，到了每天 $1 的线，下一个请求回 429 subscription_quota_exceeded（不到上游）', async () => {
    const r = await secondRequest('us');
    expect(r.spent).toBe(1_045_000);
    expect(r.status).toBe(429);
    expect(r.code).toBe('subscription_quota_exceeded');
    expect(r.upstreamCalls).toBe(1);
  });

  it('global：同样的用量记 $0.95，没到线，下一个请求照常 200', async () => {
    const r = await secondRequest('global');
    expect(r.spent).toBe(950_000);
    expect(r.status).toBe(200);
    expect(r.upstreamCalls).toBe(2);
  });

  it('全局日预算也比 ×1.1 之后的数：$5 预算下，标准价 $4.60 的用量在 us 下记 $5.06 → 下一个请求回 503 budget_exhausted；global 下 $4.60 还没到', async () => {
    for (const geo of ['us', 'global'] as const) {
      // 旁路自己的每天 token 小配额（默认 500,000）放宽，免得先被它挡住
      const h = await harness({ INFERENCE_GEO: geo, DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_DAILY_TOKENS: '100000000' });
      h.upstream.enqueue(answer({ output_tokens: 9_200_000 })); // 9,200,000 × $0.50 / 百万 = $4.60
      expect((await h.keeper(simpleBody())).status).toBe(200);
      expect(h.store.getGlobalCostMicroUsd(day(h))).toBe(geo === 'us' ? 5_060_000 : 4_600_000);
      const next = await h.keeper(simpleBody());
      expect(next.status).toBe(geo === 'us' ? 503 : 200);
      if (geo === 'us') expect(((await next.json()) as any).error.code).toBe('budget_exhausted');
    }
  });
});

describe('回包报的运行地点进日志', () => {
  for (const stream of [false, true]) {
    const how = stream ? '流式' : '非流式';
    const send = async (h: Harness) => {
      const res = await h.keeper(simpleBody('extract', stream ? { stream: true } : {}));
      expect(res.status).toBe(200);
      await res.text(); // 流式要读完，日志才在流结束时落下
      await new Promise((r) => setTimeout(r, 20));
    };

    it(`${how}：配置 us、回包报 us ⇒ 请求日志 geo: "us"，没有告警`, async () => {
      const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
      h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, inference_geo: 'us' }));
      await send(h);
      expect(requestLogs(h).at(-1)?.geo).toBe('us');
      expect(events(h, 'inference_geo_mismatch')).toHaveLength(0);
    });

    for (const reported of ['global', 'eu']) {
      it(`${how}：配置 us、回包报 "${reported}" ⇒ 恰好一条 inference_geo_mismatch（带 geo 与 req_id、固定文字），请求照常 200`, async () => {
        const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
        h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, inference_geo: reported }));
        await send(h);
        const log = requestLogs(h).at(-1);
        expect(log).toMatchObject({ status: 200, geo: reported });
        const warns = events(h, 'inference_geo_mismatch');
        expect(warns).toHaveLength(1);
        expect(warns[0]).toMatchObject({ level: 'warn', geo: reported, req_id: log?.req_id });
        expect(typeof warns[0].detail).toBe('string');
        expect(warns[0].detail).toBe('上游回包报的运行地点不是 us（INFERENCE_GEO=us）');
        // 花费照常记（钱已经花了），答案照常回给 App
        expect(h.store.getGlobalCostMicroUsd(day(h))).toBeGreaterThan(0);
      });
    }

    it(`${how}：配置 global、回包报 global ⇒ 请求日志 geo: "global"，没有告警`, async () => {
      const h = await harness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global' });
      h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, inference_geo: 'global' }));
      await send(h);
      expect(requestLogs(h).at(-1)?.geo).toBe('global');
      expect(events(h, 'inference_geo_mismatch')).toHaveLength(0);
    });

    it(`${how}：配置 global、回包报 us ⇒ 也不告警（只在配置要求 us 时才告警）`, async () => {
      const h = await harness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global' });
      h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, inference_geo: 'us' }));
      await send(h);
      expect(requestLogs(h).at(-1)?.geo).toBe('us');
      expect(events(h, 'inference_geo_mismatch')).toHaveLength(0);
    });

    for (const missing of [null, undefined]) {
      it(`${how}：回包没报（${missing === null ? 'null' : '没有这一格'}）⇒ 请求日志没有 geo 这一格，没有告警`, async () => {
        const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
        h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, ...(missing === null ? { inference_geo: null } : {}) }));
        await send(h);
        const log = requestLogs(h).at(-1);
        expect(log).toBeDefined();
        expect(log).not.toHaveProperty('geo');
        expect(events(h, 'inference_geo_mismatch')).toHaveLength(0);
      });
    }

    it(`${how}：回包报一个怪值 ⇒ 日志写 "other"（外部原文不进日志），配置 us 时照样告警一条`, async () => {
      const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
      h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, inference_geo: 'EU<x>' }));
      await send(h);
      expect(requestLogs(h).at(-1)?.geo).toBe('other');
      const warns = events(h, 'inference_geo_mismatch');
      expect(warns).toHaveLength(1);
      expect(warns[0].geo).toBe('other');
      expect(h.logs.join('\n')).not.toContain('EU<x>');
    });
  }

  it('值的形状过滤：小写字母打头、小写字母 / 数字 / 下划线 / 连字符、最长 16 个字符才原样写，否则 other', async () => {
    const cases: Array<[string, string]> = [
      ['us', 'us'],
      ['global', 'global'],
      ['eu-west_1', 'eu-west_1'],
      ['a'.repeat(16), 'a'.repeat(16)],
      ['a'.repeat(17), 'other'],
      ['US', 'other'],
      ['1us', 'other'],
      ['-us', 'other'],
      ['us global', 'other'],
      ['', 'other'],
      ['中国', 'other'],
    ];
    for (const [reported, logged] of cases) {
      const h = await harness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global' });
      h.upstream.enqueue(answer({ input_tokens: 10, output_tokens: 1, inference_geo: reported }));
      expect((await h.keeper(simpleBody())).status).toBe(200);
      await new Promise((r) => setTimeout(r, 20));
      expect(requestLogs(h).at(-1)?.geo, `回包报 ${JSON.stringify(reported)}`).toBe(logged);
      await h.close();
      closers.pop();
    }
  });

  it('中止的请求也记：收到 message_start（报了 global）之后总时限到点 ⇒ 504，请求日志 geo: "global"、恰好一条告警', async () => {
    const url = await startHeldUpstream({ input_tokens: 500, inference_geo: 'global' });
    const h = await harness({ DEV_BYPASS_TOKEN: BYPASS, UPSTREAM_BASE_URL: url, UPSTREAM_TIMEOUT_MS: '1000' });
    const res = await h.keeper(simpleBody('extract'));
    expect(res.status).toBe(504);
    await new Promise((r) => setTimeout(r, 30));
    expect(requestLogs(h).at(-1)).toMatchObject({ status: 504, code: 'upstream_timeout', est: true, geo: 'global' });
    expect(events(h, 'inference_geo_mismatch')).toHaveLength(1);
  });

  it('日志白名单：geo 只出现在请求日志与那一条告警里，没有别的含内容的字段', async () => {
    const h = await harness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.enqueue(answer({ input_tokens: 100, output_tokens: 10, inference_geo: 'eu' }));
    await h.keeper(simpleBody());
    const warn = events(h, 'inference_geo_mismatch')[0];
    expect(warn).toBeDefined();
    expect(Object.keys(warn ?? {}).sort()).toEqual(['detail', 'event', 'geo', 'kind', 'level', 'req_id', 't']);
  });
});
