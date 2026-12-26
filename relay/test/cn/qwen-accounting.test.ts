// 内地店面 + 通义千问 · U2：千问路的记账、限额、硬闸、配置。
// 单价是官方人民币价 ÷ 汇率（DESIGN.md A5：北京，元 / 百万 token，输入 0.8、输出 2.7、缓存命中 0.1、显式缓存创建 1.25）；测试里汇率填 5 / 7 / 8，算给定数验算到微美元。
// 上游全是测试里现造的假千问 / 假 Anthropic，不连外网、没有真 key。

import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { ConfigError, loadConfig } from '../../src/config.js';
import { qwenMaxOutputTokens } from '../../src/keeper/upstream-qwen.js';
import { utcDay } from '../../src/limits.js';
import { FakeDevice, makePki, type TestPki } from '../helpers/device.js';
import { FAKE_API_KEY, FAKE_QWEN_KEY } from '../helpers/fakeUpstream.js';
import { BYPASS, makeHarness, TEST_APP_ID, TEST_OTID, type Harness } from '../helpers/harness.js';
import { extractBody, keeperLines, qwenEvents, toolsBody } from './qwen-helpers.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
const open: Harness[] = [];
let h: Harness;
afterEach(async () => {
  for (const x of open.splice(0)) await x.close();
});
const start = async (env: Record<string, string> = {}) => {
  // INFERENCE_GEO=global：Anthropic 那一路按标准价记（不乘 us 的 1.1），好验算。
  h = await makeHarness({ QWEN_ENABLED: 'true', INFERENCE_GEO: 'global', ...env }, { pki });
  open.push(h);
  return h;
};
const qwen = () => h.qwenUpstream!;
const json = async (r: Response) => (await r.json()) as any;
const day = () => utcDay(h.clock.now);
const text = (t = '好') => [{ type: 'text', text: t }];
const withUsage = (usage: Record<string, number>) => ({ kind: 'events' as const, events: qwenEvents(text(), { usage }) });

describe('计价：人民币价 ÷ 汇率，换成美元记进同一份账', () => {
  it('已知 usage ⇒ 花费 = 人民币价 ÷ 汇率（汇率 5：6300 / 1e6 元 ÷ 5 = 0.00126 美元 = 1260 微美元）；设备 token、订阅每天 / 每期、全局日预算都记同一批增量', async () => {
    await start({ CNY_PER_USD: '5' });
    const s = h.enroll({ up: 'qwen' });
    // 输入 1000 × 0.8 + 缓存写 2000 × 1.25 + 缓存读 3000 × 0.1 + 输出 1000 × 2.7 = 800 + 2500 + 300 + 2700 = 6300（百万分之一元）
    qwen().enqueue(withUsage({ input_tokens: 1000, cache_creation_input_tokens: 2000, cache_read_input_tokens: 3000, output_tokens: 1000 }));
    const res = await h.signedKeeper(s, toolsBody());
    expect(res.status).toBe(200);
    expect(keeperLines(h)[0]).toMatchObject({ in_tok: 1000, cache_w: 2000, cache_r: 3000, out_tok: 1000, cost_usd: 0.00126, upstream: 'qwen' });
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(1260);
    expect(h.store.getSubscriptionUsage(s.otid, day())).toMatchObject({ requests: 1, tokens: 7000, costMicroUsd: 1260 });
    expect(h.store.getSubscription(s.otid)?.periodCostMicroUsd).toBe(1260);
    expect(h.store.getDeviceUsage(s.dev.keyIdB64, day()).tokens).toBe(7000);
  });

  it('汇率换了单价跟着换：汇率 8 时 输入 8000 × 0.8 + 输出 4000 × 2.7 = 17,200 / 1e6 元 ÷ 8 = 0.00215 美元 = 2150 微美元', async () => {
    await start({ CNY_PER_USD: '8' });
    expect(h.cfg.qwen.prices!.normal).toEqual({ input: 0.1, cacheWrite: 0.15625, cacheRead: 0.0125, output: 0.3375 });
    expect(h.cfg.qwen.prices!.inferenceGeoMultiplier).toBe(1);
    const s = h.enroll({ up: 'qwen' });
    qwen().enqueue(withUsage({ input_tokens: 8000, output_tokens: 4000 }));
    await h.signedKeeper(s, toolsBody());
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(2150);
  });

  it('单价可以在 .env 里改（官方价变了就改）；没有长上下文档：提示超过 10 万 token 也按同一档', async () => {
    await start({ CNY_PER_USD: '4', QWEN_PRICE_INPUT_PER_MTOK_CNY: '2', QWEN_PRICE_OUTPUT_PER_MTOK_CNY: '8' });
    const s = h.enroll({ up: 'qwen' });
    // 输入 200,000（> 10 万）× 2 + 输出 100,000 × 8 = 400,000 + 800,000 = 1,200,000 → 1.2 元 ÷ 4 = 0.3 美元
    qwen().enqueue(withUsage({ input_tokens: 200_000, output_tokens: 100_000 }));
    await h.signedKeeper(s, toolsBody());
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(300_000);
  });

  it('同一天先走 Anthropic 再走千问：全局日预算与这笔订阅的每天 / 每期花费是两笔之和', async () => {
    await start({ CNY_PER_USD: '5' });
    const a = h.enroll(); // Anthropic 的票
    const q = h.enroll({ up: 'qwen' }); // 同一笔订阅、另一台设备、千问的票
    expect(q.otid).toBe(a.otid);
    // Anthropic：假上游默认回答 input 120 / output 30，标准价 0.10 / 0.50 → (12 + 15) / 1e6 = 27 微美元
    expect((await h.signedKeeper(a, toolsBody())).status).toBe(200);
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(27);
    qwen().enqueue(withUsage({ input_tokens: 1000, cache_creation_input_tokens: 2000, cache_read_input_tokens: 3000, output_tokens: 1000 }));
    expect((await h.signedKeeper(q, toolsBody())).status).toBe(200);
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(27 + 1260);
    expect(h.store.getSubscriptionUsage(a.otid, day())).toMatchObject({ requests: 2, costMicroUsd: 27 + 1260 });
    expect(h.store.getSubscription(a.otid)?.periodCostMicroUsd).toBe(27 + 1260);
    // 各打各的上游
    expect(h.upstream.messageCalls()).toHaveLength(1);
    expect(qwen().messageCalls()).toHaveLength(1);
  });

  it('走真的换票：苹果回 CHN ⇒ 千问的票；拿它（带逐请求签名）调掌柜 ⇒ 到达千问假上游（千问的 key），Anthropic 假上游一次没被调', async () => {
    await start();
    const dev = new FakeDevice(pki, TEST_APP_ID);
    expect((await h.register(dev)).status).toBe(201);
    h.appStore.active(TEST_OTID, { storefront: 'CHN' });
    const ses = await h.openSession(dev, h.txJws(TEST_OTID, { storefront: 'CHN' }));
    const body = await json(ses);
    expect(body.upstream_region).toBe('cn');
    const res = await h.signedKeeper({ dev, otid: TEST_OTID, token: body.token }, extractBody());
    expect(res.status).toBe(200);
    expect(qwen().messageCalls()).toHaveLength(1);
    expect(qwen().messageCalls()[0]!.headers['authorization']).toBe(`Bearer ${FAKE_QWEN_KEY}`);
    expect(h.upstream.calls).toHaveLength(0);
    expect(keeperLines(h)[0]).toMatchObject({ upstream: 'qwen', geo: 'cn-beijing', auth: 'session' });
  });
});

describe('内地这一路的花费上限（数待所有者定）', () => {
  /** 千问回答的 usage：输出 N token ⇒ 花费 N × 2.7 ÷ 汇率 ÷ 1e6 美元。汇率 7 时 800,000 token ≈ 308,571 微美元；2,850,000 ≈ 1,099,286 微美元。 */
  const spend = (outputTokens: number) => withUsage({ input_tokens: 0, output_tokens: outputTokens });

  it('只配人民币每天上限（1.4 元 ÷ 7 = 0.2 美元）⇒ 千问票按它到顶（subscription_quota_exceeded）；同一笔订阅的 Anthropic 票照旧按美元上限（$1），还能用', async () => {
    await start({ CNY_PER_USD: '7', CN_SUBSCRIPTION_DAILY_BUDGET_CNY: '1.4' });
    const q = h.enroll({ up: 'qwen' });
    const a = h.enroll(); // 同一笔订阅
    qwen().enqueue(spend(800_000)); // 308,571 微美元 > 200,000
    expect((await h.signedKeeper(q, toolsBody())).status).toBe(200);
    const blocked = await h.signedKeeper(q, toolsBody());
    expect(blocked.status).toBe(429);
    const body = await json(blocked);
    expect(body.error.code).toBe('subscription_quota_exceeded');
    expect(body.error.retry_after).toBeGreaterThan(0);
    expect(blocked.headers.get('retry-after')).toBe(String(body.error.retry_after));
    expect(qwen().messageCalls()).toHaveLength(1); // 第二次没到上游
    // Anthropic 的票：这笔订阅今天已经花了 308,571 微美元，没到美元上限 $1 ⇒ 照常
    expect((await h.signedKeeper(a, toolsBody())).status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });

  it('只配人民币每期上限（7 元 ÷ 7 = $1）⇒ 千问票到顶回 subscription_period_quota_exceeded，带 resets_at 与 Retry-After（规则同 Anthropic 路）；Anthropic 票还按 $3 的期限', async () => {
    await start({ CNY_PER_USD: '7', CN_SUBSCRIPTION_PERIOD_BUDGET_CNY: '7', SUBSCRIPTION_DAILY_BUDGET_USD: '5' });
    const q = h.enroll({ up: 'qwen' });
    const a = h.enroll();
    qwen().enqueue(spend(2_850_000)); // ≈ 1,099,286 微美元 ≥ 1,000,000
    expect((await h.signedKeeper(q, toolsBody())).status).toBe(200);
    const blocked = await h.signedKeeper(q, toolsBody());
    expect(blocked.status).toBe(429);
    const body = await json(blocked);
    expect(body.error.code).toBe('subscription_period_quota_exceeded');
    const end = h.store.getSubscription(q.otid)!.periodEndMs!;
    expect(body.error.resets_at).toBe(new Date(end).toISOString());
    expect(blocked.headers.get('retry-after')).toBe(String(Math.ceil((end - h.clock.now) / 1000)));
    expect((await h.signedKeeper(a, toolsBody())).status).toBe(200);
  });

  it('不配 ⇒ 两边同一个上限（SUBSCRIPTION_*_BUDGET_USD）：千问票与 Anthropic 票一起到顶', async () => {
    await start({ CNY_PER_USD: '7', SUBSCRIPTION_DAILY_BUDGET_USD: '0.2' });
    const q = h.enroll({ up: 'qwen' });
    const a = h.enroll();
    qwen().enqueue(spend(800_000)); // 308,571 微美元 > 200,000
    expect((await h.signedKeeper(q, toolsBody())).status).toBe(200);
    expect((await json(await h.signedKeeper(q, toolsBody()))).error.code).toBe('subscription_quota_exceeded');
    expect((await json(await h.signedKeeper(a, toolsBody()))).error.code).toBe('subscription_quota_exceeded');
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('设备日额度、订阅的日次数 / 日 token、全局日预算不分上游、合计：两个上游的用量加在一起到顶', async () => {
    await start({ DEVICE_DAILY_REQUESTS: '2' });
    const d = new FakeDevice(pki, TEST_APP_ID);
    const a = h.enroll({ dev: d });
    const q = h.enroll({ dev: d, up: 'qwen' }); // 同一台设备拿着两张票（一张 Anthropic、一张千问）
    expect((await h.signedKeeper(a, toolsBody())).status).toBe(200);
    expect((await h.signedKeeper(q, toolsBody())).status).toBe(200);
    expect((await json(await h.signedKeeper(q, toolsBody()))).error.code).toBe('quota_requests_exceeded');
    expect((await json(await h.signedKeeper(a, toolsBody()))).error.code).toBe('quota_requests_exceeded');
  });

  it('全局日预算合计：千问花过的钱，Anthropic 路也看得见', async () => {
    await start({ CNY_PER_USD: '7', GLOBAL_DAILY_BUDGET_USD: '0.2' });
    const q = h.enroll({ up: 'qwen' });
    const a = h.enroll();
    qwen().enqueue(spend(800_000)); // 308,571 微美元 > 全局 200,000
    expect((await h.signedKeeper(q, toolsBody())).status).toBe(200);
    const res = await h.signedKeeper(a, toolsBody());
    expect(res.status).toBe(503);
    expect((await json(res)).error.code).toBe('budget_exhausted');
  });

  it('开发旁路不记在任何订阅名下，不受这两道影响', async () => {
    await start({ CNY_PER_USD: '7', CN_SUBSCRIPTION_DAILY_BUDGET_CNY: '0', CN_SUBSCRIPTION_PERIOD_BUDGET_CNY: '0', DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    expect((await h.keeper(toolsBody())).status).toBe(200);
    expect(qwen().messageCalls()).toHaveLength(1);
  });
});

describe('千问硬闸（不调计数接口）', () => {
  const sizeOf = (o: unknown) => Buffer.byteLength(JSON.stringify(o));
  const longBody = () => toolsBody({ messages: [{ role: 'user', content: '电费 120。'.repeat(300) }] });

  it('请求体字节 ≥ QWEN_MAX_PROMPT_BYTES ⇒ 422 context_too_large（prompt_bytes / limit_bytes），不转发、不数 token、不设 X-Relay-Prompt-Tokens、不记账；差一个字节就放行', async () => {
    const body = longBody();
    const n = sizeOf(body);
    await start({ QWEN_MAX_PROMPT_BYTES: String(n), DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    const res = await h.keeper(body);
    expect(res.status).toBe(422);
    const got = await json(res);
    expect(got.error).toMatchObject({ code: 'context_too_large', prompt_bytes: n, limit_bytes: n });
    expect(got.error).not.toHaveProperty('prompt_tokens');
    expect(res.headers.get('x-relay-prompt-tokens')).toBeNull();
    expect(qwen().calls).toHaveLength(0);
    expect(h.upstream.calls).toHaveLength(0);
    expect(keeperLines(h)[0]).toMatchObject({ status: 422, code: 'context_too_large', gate: 'bytes', upstream: 'qwen' });
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(0);

    await start({ QWEN_MAX_PROMPT_BYTES: String(n + 1), DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    expect((await h.keeper(body)).status).toBe(200);
    expect(qwen().countCalls()).toHaveLength(0);
    expect(keeperLines(h)[0]).not.toHaveProperty('gate');
  });

  it('同会话上一轮的真实规模 ≥ QWEN_MAX_PROMPT_TOKENS ⇒ 下一轮 422（prompt_tokens / limit）；别的会话、抽取路线不受影响；hard_gate_miss 比千问自己的上限', async () => {
    await start({ QWEN_MAX_PROMPT_TOKENS: '1000', DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    qwen().enqueue(withUsage({ input_tokens: 1200, cache_read_input_tokens: 300, output_tokens: 100 }));
    expect((await h.keeper(toolsBody({ conversationId: 'c_big' }))).status).toBe(200);
    const miss = h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === 'hard_gate_miss');
    expect(miss).toHaveLength(1); // 输入 1,500 > 千问的 1,000
    expect(miss[0]).toMatchObject({ n_prompt_tokens: 1500, detail: '一次转发的输入超过了 QWEN_MAX_PROMPT_TOKENS' });

    const res = await h.keeper(toolsBody({ conversationId: 'c_big' }));
    expect(res.status).toBe(422);
    expect((await json(res)).error).toMatchObject({ code: 'context_too_large', prompt_tokens: 1600, limit: 1000 }); // 上一轮：1200 + 300 + 100
    expect(res.headers.get('x-relay-prompt-tokens')).toBeNull();
    expect(keeperLines(h).at(-1)).toMatchObject({ status: 422, gate: 'context' });
    expect(qwen().messageCalls()).toHaveLength(1); // 第二轮没转发
    expect(qwen().countCalls()).toHaveLength(0);
    // 另一段对话、抽取路线不受影响
    expect((await h.keeper(toolsBody({ conversationId: 'c_other' }))).status).toBe(200);
    expect((await h.keeper(extractBody())).status).toBe(200);
  });

  it('默认配置下 2,000 token 的提示不会触发 hard_gate_miss（默认上限 95,000）', async () => {
    await start({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    qwen().enqueue(withUsage({ input_tokens: 2000, output_tokens: 10 }));
    await h.keeper(toolsBody());
    expect(h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === 'hard_gate_miss')).toHaveLength(0);
  });

  it('关着总开关时，千问那一节配置（哪怕写得很紧）不影响 Anthropic 那一路：硬闸仍是它自己的（字节 90,000 才数 token）、参数不变', async () => {
    h = await makeHarness({
      DEV_BYPASS_TOKEN: BYPASS,
      QWEN_MAX_PROMPT_BYTES: '1000',
      QWEN_MAX_PROMPT_TOKENS: '1000',
      QWEN_TOOLS_MAX_TOKENS: '1',
      QWEN_EXTRACT_THINKING: 'enabled',
      CN_SUBSCRIPTION_DAILY_BUDGET_CNY: '0.0001',
      CNY_PER_USD: '7',
    });
    open.push(h);
    expect(h.qwenUpstream).toBeUndefined();
    expect(h.cfg.qwen.enabled).toBe(false);
    const res = await h.keeper(longBody());
    expect(res.status).toBe(200);
    expect(h.upstream.countCalls()).toHaveLength(0); // 6 KB 的请求体没到 90,000，不数
    const [call] = h.upstream.messageCalls();
    expect(call!.body).toMatchObject({ model: 'claude-haiku-5-5', max_tokens: 12000, thinking: { type: 'adaptive' }, inference_geo: 'us' });
    expect(call!.headers['anthropic-beta']).toBe('compact-2026-01-12');
  });
});

describe('补记的输出上界：路线 max_tokens ＋ 思考的那一份', () => {
  const cfgOf = (env: Record<string, string> = {}) =>
    loadConfig({ ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: 's'.repeat(40), QWEN_API_KEY: FAKE_QWEN_KEY, CNY_PER_USD: '7', ...env }).qwen;

  it('思考关 ⇒ max_tokens；开且设了预算 ⇒ + 预算；开且没设 ⇒ + 262,144（最大思维链）；预算只管工具路线', () => {
    expect(qwenMaxOutputTokens(cfgOf(), 'extract')).toBe(8000); // 抽取默认关思考
    expect(qwenMaxOutputTokens(cfgOf(), 'tools')).toBe(12000 + 262_144); // 工具默认开、没设预算
    expect(qwenMaxOutputTokens(cfgOf({ QWEN_TOOLS_THINKING_BUDGET: '2048' }), 'tools')).toBe(12000 + 2048);
    expect(qwenMaxOutputTokens(cfgOf({ QWEN_TOOLS_THINKING: 'disabled' }), 'tools')).toBe(12000);
    expect(qwenMaxOutputTokens(cfgOf({ QWEN_EXTRACT_THINKING: 'enabled', QWEN_TOOLS_THINKING_BUDGET: '2048' }), 'extract')).toBe(8000 + 262_144);
    expect(qwenMaxOutputTokens(cfgOf({ QWEN_TOOLS_MAX_TOKENS: '5000', QWEN_TOOLS_THINKING_BUDGET: '100' }), 'tools')).toBe(5100);
  });

  it('总时限到点、上游一直没有任何事件 ⇒ 按估算记：输入 = min(QWEN_MAX_PROMPT_BYTES, max(请求体字节, 会话记忆))，输出 = max_tokens + 262,144', async () => {
    await start({ UPSTREAM_TIMEOUT_MS: '1000', DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    qwen().enqueue({ kind: 'hang' });
    const body = toolsBody();
    const res = await h.keeper(body);
    expect(res.status).toBe(504);
    expect((await json(res)).error.code).toBe('upstream_timeout');
    const line = keeperLines(h)[0]!;
    expect(line).toMatchObject({ est: true, in_tok: Buffer.byteLength(JSON.stringify(body)), out_tok: 12000 + 262_144, upstream: 'qwen' });
    // 花费：输入 × 0.8 + 输出 × 2.7（元 / 百万）÷ 7
    const cny = (line.in_tok * 0.8 + line.out_tok * 2.7) / 1_000_000;
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(Math.round((cny / 7) * 1_000_000));
  });
});

describe('配置', () => {
  const env = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: 's'.repeat(40) };
  const on = { ...env, QWEN_ENABLED: 'true', QWEN_API_KEY: FAKE_QWEN_KEY, CNY_PER_USD: '7' };
  const problems = (e: Record<string, string>) => {
    try {
      loadConfig(e);
      return [];
    } catch (err) {
      if (err instanceof ConfigError) return err.problems;
      throw err;
    }
  };

  it('默认值（总开关关着也读得出来）：北京旧域名、qwen3.8-flash、抽取不思考 / 工具思考、8000 / 12000、95,000 token / 285,000 字节、官方人民币价', () => {
    const q = loadConfig(env).qwen;
    expect(q).toMatchObject({
      enabled: false,
      apiKey: '',
      baseUrl: 'https://dashscope.aliyuncs.com/apps/anthropic',
      model: 'qwen3.8-flash',
      extractThinking: 'disabled',
      toolsThinking: 'enabled',
      toolsThinkingBudget: undefined,
      extractMaxTokens: 8000,
      toolsMaxTokens: 12000,
      maxPromptTokens: 95_000,
      maxPromptBytes: 285_000,
      cnyPerUsd: undefined,
      prices: undefined, // 没有汇率就没有美元价目：用到它的地方一律拒绝，不会按 0 价记账
      cnSubscriptionDailyBudgetCny: undefined,
      cnSubscriptionPeriodBudgetCny: undefined,
    });
  });

  it('总开关开着：QWEN_API_KEY 与 CNY_PER_USD（> 0）必须都设，缺了配置错（不只生产）；关着不要求', () => {
    expect(problems({ ...env, QWEN_ENABLED: 'true', CNY_PER_USD: '7' }).some((p) => p.includes('QWEN_API_KEY'))).toBe(true);
    expect(problems({ ...env, QWEN_ENABLED: 'true', QWEN_API_KEY: 'k' }).some((p) => p.includes('CNY_PER_USD'))).toBe(true);
    for (const bad of ['0', '-7', 'abc', 'NaN']) {
      expect(problems({ ...on, CNY_PER_USD: bad }).some((p) => p.includes('CNY_PER_USD')), bad).toBe(true);
    }
    expect(problems({ ...on, NODE_ENV: 'development', APP_ATTEST_ENV: 'development' })).toEqual([]); // 开发配置也一样要求（这里是齐的）
    expect(problems({ ...env, NODE_ENV: 'development', APP_ATTEST_ENV: 'development', QWEN_ENABLED: 'true' })).not.toEqual([]);
    expect(problems(env)).toEqual([]);
    expect(problems({ ...env, QWEN_ENABLED: 'false' })).toEqual([]);
  });

  it('人民币上限填了就必须有 CNY_PER_USD（总开关关着也一样）；不填 = undefined；填了换成微美元只在用的时候算', () => {
    expect(problems({ ...env, CN_SUBSCRIPTION_DAILY_BUDGET_CNY: '1' }).some((p) => p.includes('CNY_PER_USD'))).toBe(true);
    expect(problems({ ...env, CN_SUBSCRIPTION_PERIOD_BUDGET_CNY: '1' }).some((p) => p.includes('CNY_PER_USD'))).toBe(true);
    const q = loadConfig({ ...env, CNY_PER_USD: '7', CN_SUBSCRIPTION_DAILY_BUDGET_CNY: '1.4', CN_SUBSCRIPTION_PERIOD_BUDGET_CNY: '7' }).qwen;
    expect(q).toMatchObject({ cnyPerUsd: 7, cnSubscriptionDailyBudgetCny: 1.4, cnSubscriptionPeriodBudgetCny: 7 });
    for (const bad of ['-1', 'abc']) expect(problems({ ...env, CNY_PER_USD: '7', CN_SUBSCRIPTION_DAILY_BUDGET_CNY: bad }).length, bad).toBeGreaterThan(0);
  });

  it('QWEN_BASE_URL 必须是 http / https 的合法地址；思考开关只认 enabled / disabled；预算 1–262,144 的整数；max_tokens 1–131,072', () => {
    expect(loadConfig({ ...on, QWEN_BASE_URL: 'https://abc123.cn-beijing.maas.aliyuncs.com/apps/anthropic' }).qwen.baseUrl).toBe('https://abc123.cn-beijing.maas.aliyuncs.com/apps/anthropic');
    expect(loadConfig({ ...on, QWEN_BASE_URL: 'http://127.0.0.1:9' }).qwen.baseUrl).toBe('http://127.0.0.1:9');
    for (const bad of ['ftp://example.com', 'not a url', 'dashscope.aliyuncs.com/apps/anthropic']) {
      expect(problems({ ...on, QWEN_BASE_URL: bad }).some((p) => p.includes('QWEN_BASE_URL')), bad).toBe(true);
    }
    for (const k of ['QWEN_EXTRACT_THINKING', 'QWEN_TOOLS_THINKING']) {
      expect(problems({ ...on, [k]: 'adaptive' }).some((p) => p.includes(k))).toBe(true);
      expect(problems({ ...on, [k]: 'true' }).some((p) => p.includes(k))).toBe(true);
    }
    expect(loadConfig({ ...on, QWEN_TOOLS_THINKING_BUDGET: '262144' }).qwen.toolsThinkingBudget).toBe(262_144);
    expect(loadConfig({ ...on, QWEN_TOOLS_THINKING_BUDGET: '' }).qwen.toolsThinkingBudget).toBeUndefined();
    for (const bad of ['0', '262145', '1.5', 'x']) expect(problems({ ...on, QWEN_TOOLS_THINKING_BUDGET: bad }).some((p) => p.includes('QWEN_TOOLS_THINKING_BUDGET')), bad).toBe(true);
    for (const k of ['QWEN_EXTRACT_MAX_TOKENS', 'QWEN_TOOLS_MAX_TOKENS']) {
      expect(loadConfig({ ...on, [k]: '131072' }).qwen).toBeDefined();
      for (const bad of ['0', '131073']) expect(problems({ ...on, [k]: bad }).some((p) => p.includes(k)), `${k}=${bad}`).toBe(true);
    }
  });

  it('千问价目：官方人民币价 ÷ 汇率；四个价都能改；没有长上下文档、地点倍数 1（与 INFERENCE_GEO 无关）', () => {
    const q = loadConfig({ ...on, CNY_PER_USD: '8', INFERENCE_GEO: 'us' }).qwen;
    expect(q.prices).toEqual({
      normal: { input: 0.8 / 8, cacheWrite: 1.25 / 8, cacheRead: 0.1 / 8, output: 2.7 / 8 },
      long: { input: 0.8 / 8, cacheWrite: 1.25 / 8, cacheRead: 0.1 / 8, output: 2.7 / 8 },
      longContextThreshold: Number.MAX_SAFE_INTEGER,
      inferenceGeoMultiplier: 1,
    });
    const custom = loadConfig({
      ...on,
      CNY_PER_USD: '2',
      QWEN_PRICE_INPUT_PER_MTOK_CNY: '1',
      QWEN_PRICE_CACHE_WRITE_PER_MTOK_CNY: '2',
      QWEN_PRICE_CACHE_READ_PER_MTOK_CNY: '0.5',
      QWEN_PRICE_OUTPUT_PER_MTOK_CNY: '4',
    }).qwen;
    expect(custom.prices!.normal).toEqual({ input: 0.5, cacheWrite: 1, cacheRead: 0.25, output: 2 });
    // Anthropic 那一份价目不受影响
    expect(loadConfig({ ...on, CNY_PER_USD: '2' }).prices.normal.input).toBe(0.1);
  });
});
