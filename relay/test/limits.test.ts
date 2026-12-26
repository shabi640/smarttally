import { afterEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody, type Harness } from './helpers/harness.js';
import { textMessage } from './helpers/fakeUpstream.js';

let h: Harness;
afterEach(async () => {
  await h?.close();
});

const bigBody = (route: 'extract' | 'tools' = 'tools') =>
  simpleBody(route, { messages: [{ role: 'user', content: '账'.repeat(30_000) }] }); // 约 90 KB，超过默认的 60,000 字节阈值

describe('硬闸（默认 95,000，给计数误差留余量）', () => {
  it('计数越线就不转发，回 422 context_too_large（带量到的数和上限）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.countTokens(() => 95_001);
    const res = await h.keeper(bigBody());
    expect(res.status).toBe(422);
    const j = (await res.json()) as any;
    expect(j.error.code).toBe('context_too_large');
    expect(j.error.prompt_tokens).toBe(95_001);
    expect(j.error.limit).toBe(95_000);
    expect(h.upstream.countCalls()).toHaveLength(1);
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('正好 95,000 放行；计数请求与真请求用同一套钉死字段，tools 路线带压缩 beta 头', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.countTokens(() => 95_000);
    const res = await h.keeper(bigBody('tools'));
    expect(res.status).toBe(200);
    expect(res.headers.get('x-relay-prompt-tokens')).toBe('95000');
    const [count] = h.upstream.countCalls();
    expect(count!.body.model).toBe('claude-haiku-5-5');
    expect(count!.body.thinking).toEqual({ type: 'adaptive' });
    expect(count!.body).not.toHaveProperty('max_tokens');
    // SDK 的计数方法自己会再加一个 token-counting 的 beta 名；我们只关心压缩 beta 在里面。
    expect(String(count!.headers['anthropic-beta']).split(',')).toContain('compact-2026-01-12');
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });

  it('请求体没到字节阈值时不计数，直接转发', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.countTokens(() => 999_999);
    const res = await h.keeper(simpleBody());
    expect(res.status).toBe(200);
    expect(h.upstream.countCalls()).toHaveLength(0);
  });

  it('上限与字节阈值可配；计数接口出错时不转发（失败即关闭）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, MAX_PROMPT_TOKENS: '90000', COMPACT_TRIGGER_TOKENS: '60000', COUNT_TOKENS_ABOVE_BYTES: '0' });
    h.upstream.countTokens(() => 90_001);
    const r1 = await h.keeper(simpleBody());
    expect(r1.status).toBe(422);
    expect(((await r1.json()) as any).error.limit).toBe(90_000);
    // 计数接口坏掉 → 不转发
    h.upstream.countTokens(() => {
      throw new Error('boom');
    });
    const r2 = await h.keeper(simpleBody());
    expect(r2.status).toBeGreaterThanOrEqual(500);
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('漏网（usage 显示输入超过上限）时记一条 hard_gate_miss 警告', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: 1000, cache_creation_input_tokens: 0, cache_read_input_tokens: 100_000, output_tokens: 5 } }),
    });
    await h.keeper(simpleBody());
    expect(h.logs.some((l) => JSON.parse(l).event === 'hard_gate_miss')).toBe(true);
  });
});

describe('配额与限速', () => {
  it('每分钟限速：超了回 429 rate_limited + Retry-After，一分钟后恢复', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEVICE_REQUESTS_PER_MINUTE: '2' });
    expect((await h.keeper(simpleBody())).status).toBe(200);
    expect((await h.keeper(simpleBody())).status).toBe(200);
    const r = await h.keeper(simpleBody());
    expect(r.status).toBe(429);
    expect(((await r.json()) as any).error.code).toBe('rate_limited');
    expect(Number(r.headers.get('retry-after'))).toBeGreaterThanOrEqual(1);
    h.clock.now += 61_000;
    expect((await h.keeper(simpleBody())).status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(3);
  });

  it('每天请求数：用完回 429 quota_requests_exceeded，Retry-After 到 UTC 零点；第二天恢复', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_DAILY_REQUESTS: '2' }); // 旁路走单独的小配额
    h.clock.now = Date.UTC(2026, 10, 11, 23, 0, 0);
    await h.keeper(simpleBody());
    await h.keeper(simpleBody());
    const r = await h.keeper(simpleBody());
    expect(r.status).toBe(429);
    expect(((await r.json()) as any).error.code).toBe('quota_requests_exceeded');
    expect(r.headers.get('retry-after')).toBe('3600');
    h.clock.now = Date.UTC(2026, 10, 12, 0, 0, 1);
    expect((await h.keeper(simpleBody())).status).toBe(200);
  });

  it('每天 token 数：按 usage 累计（含缓存读写与压缩步），越线后回 quota_tokens_exceeded', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_DAILY_TOKENS: '10000' });
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', {
        usage: {
          input_tokens: 1000,
          cache_creation_input_tokens: 2000,
          cache_read_input_tokens: 3000,
          output_tokens: 500,
          iterations: [{ type: 'compaction', input_tokens: 4000, output_tokens: 100, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 }],
        },
      }),
    });
    expect((await h.keeper(simpleBody())).status).toBe(200);
    const day = new Date(h.clock.now).toISOString().slice(0, 10);
    expect(h.store.getDeviceUsage('dev-bypass', day).tokens).toBe(1000 + 2000 + 3000 + 500 + 4000 + 100);
    const r = await h.keeper(simpleBody());
    expect(r.status).toBe(429);
    expect(((await r.json()) as any).error.code).toBe('quota_tokens_exceeded');
  });

  it('全局日预算：按单价估算的花费到线后回 503 budget_exhausted，别的设备也一样', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, GLOBAL_DAILY_BUDGET_USD: '0.001', INFERENCE_GEO: 'global' }); // 这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts
    // 输入 5,000 × $0.10/M + 输出 1,000 × $0.50/M = $0.0005 + $0.0005 = $0.001
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: 5000, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 1000 } }),
    });
    expect((await h.keeper(simpleBody())).status).toBe(200);
    const day = new Date(h.clock.now).toISOString().slice(0, 10);
    expect(h.store.getGlobalCostMicroUsd(day)).toBe(1000);
    const r = await h.keeper(simpleBody());
    expect(r.status).toBe(503);
    expect(((await r.json()) as any).error.code).toBe('budget_exhausted');
    expect(Number(r.headers.get('retry-after'))).toBeGreaterThan(0);
    // 真设备（票 + 逐请求签名都过了）同样被全局预算挡住：五层走完之后这道闸照旧管用。
    const r2 = await h.signedKeeper(h.enroll(), simpleBody());
    expect(((await r2.json()) as any).error.code).toBe('budget_exhausted');
  });

  it('超过 100,000 的提示按长上下文价计（定价页的第二档）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global' }); // 这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: 100_001, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 1000 } }),
    });
    await h.keeper(simpleBody());
    const day = new Date(h.clock.now).toISOString().slice(0, 10);
    // 100,001 × $0.50/M + 1,000 × $2.50/M = $0.0500005 + $0.0025 ≈ 52,501 微美元（四舍五入）
    expect(h.store.getGlobalCostMicroUsd(day)).toBe(52_501);
  });

  it('同一设备同时进行的请求数有上限：超了回 429 too_many_concurrent', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEVICE_MAX_CONCURRENT: '1', UPSTREAM_TIMEOUT_MS: '1500' });
    h.upstream.enqueue({ kind: 'hang' });
    const slow = h.keeper(simpleBody());
    await new Promise((r) => setTimeout(r, 200));
    const r = await h.keeper(simpleBody());
    expect(r.status).toBe(429);
    expect(((await r.json()) as any).error.code).toBe('too_many_concurrent');
    expect((await slow).status).toBe(504);
    // 慢的那个结束后名额释放
    expect((await h.keeper(simpleBody())).status).toBe(200);
  });
  // 未鉴权端点「每个 IP 每分钟」那一道第三轮 RS3 去掉了（RULINGS F10-70）：反过来的断言在 no-client-ip.test.ts。
});
