import Anthropic from '@anthropic-ai/sdk';
import { describe, expect, it } from 'vitest';
import { ConfigError, loadConfig } from '../src/config.js';
import { mapUpstreamError } from '../src/keeper/upstream.js';
import { summarizeUsage } from '../src/keeper/pricing.js';
import { decodeCbor, CborError } from '../src/attest/cbor.js';
import { encodeCbor } from './helpers/cbor.js';

const base = {
  ANTHROPIC_API_KEY: 'fake-test-key-NOT-A-REAL-KEY-0000',
  APP_ID: 'ABCDE12345.com.example.relaytest',
  SESSION_SECRET: 's'.repeat(40),
};

describe('配置', () => {
  it('默认值：Haiku 5.5、抽取 effort low / 工具 effort high、硬闸 95,000（留余量）、压缩线 74,000、上游 90 秒重试 1 次、旁路关闭、只收生产环境', () => {
    const c = loadConfig(base);
    expect(c.model).toBe('claude-haiku-5-5');
    // RULINGS H4-94：抽取那一跳 high → low（用户 2026-11-13 定）；工具循环照旧 high
    expect(c.routes.extract).toEqual({ effort: 'low', maxTokens: 8000 });
    expect(c.routes.tools).toEqual({ effort: 'high', maxTokens: 12000 });
    expect(c.maxPromptTokens).toBe(95_000);
    expect(c.countTokensAboveBytes).toBe(90_000);
    expect(c.extractPromptCache).toBe(false); // 第四轮 W6 起默认关（审查清单 E3 第一项）；原来是 true
    expect(c.maxOutputTokensPerSecond).toBe(400); // 第四轮 W6 复查之后加的（Windows 评测会话 2026-11-13 实测最快每秒 348）
    expect(c.deviceRequestsPerMinute).toBe(60);
    expect(c.deviceDailyRequests).toBe(1000);
    expect(c.deviceDailyTokens).toBe(10_000_000);
    expect(c.countTokensAboveContextTokens).toBe(60_000);
    // RULINGS H3-83：压缩线 80,000 → 74,000（= 硬闸 95,000 − 单步 20,000 − 1,000 余量，一步跳不过硬闸）
    expect(c.compactTriggerTokens).toBe(74_000);
    expect(c.compactTriggerTokens + 20_000).toBeLessThan(c.maxPromptTokens);
    // RULINGS H3-82：上游 180 秒 / 重试 2 次 → 90 秒 / 重试 1 次（App 那头 100 秒，PROTOCOL §1）
    expect(c.upstreamTimeoutMs).toBe(90_000);
    expect(c.upstreamMaxRetries).toBe(1);
    expect(c.devBypassToken).toBeUndefined();
    expect(c.attestEnvs).toEqual(['production']);
    expect(c.production).toBe(true);
    expect(c.sessionTtlSeconds).toBe(3600);
    expect(c.requestSignatureMaxSkewSeconds).toBe(300);
    // 订阅（RULINGS F8-46 / F8-47 与 F8 末尾的默认值）：沙盒默认拒收、3 台设备、每笔订阅每天的量 = 每台设备每天的量
    expect(c.appStoreAllowSandbox).toBe(false);
    expect(c.appStoreProductId).toBe('mingzhouli.paylog.personal.finance.monthly');
    expect(c.subscriptionMaxDevices).toBe(3);
    expect(c.subscriptionDailyRequests).toBe(c.deviceDailyRequests);
    expect(c.subscriptionDailyTokens).toBe(c.deviceDailyTokens);
    expect(c.appStoreIssuerId).toBeUndefined();
    expect(c.appStoreKeyId).toBeUndefined();
    expect(c.appStorePrivateKeyPath).toBeUndefined();
    expect(c.promptCache).toBe(true);
    expect(c.maxBodyBytes).toBe(4 * 1024 * 1024); // 整段原样发：压缩之后请求体还会继续变大
    expect(c.prices.normal).toEqual({ input: 0.1, cacheWrite: 0.125, cacheRead: 0.01, output: 0.5 });
    expect(c.prices.long).toEqual({ input: 0.5, cacheWrite: 0.625, cacheRead: 0.05, output: 2.5 });
  });

  it('缺必填项、secret 太短、压缩线低于 50,000 或不低于硬闸、effort 写错：一次列出全部问题', () => {
    try {
      loadConfig({
        SESSION_SECRET: 'short',
        COMPACT_TRIGGER_TOKENS: '40000',
        TOOLS_EFFORT: 'extreme',
        DEV_BYPASS_TOKEN: 'abc',
        APP_ATTEST_ENV: 'staging',
      });
      expect.unreachable();
    } catch (e) {
      expect(e).toBeInstanceOf(ConfigError);
      const p = (e as ConfigError).problems.join('\n');
      for (const s of ['ANTHROPIC_API_KEY', 'APP_ID', 'SESSION_SECRET 至少', 'COMPACT_TRIGGER_TOKENS 不能小于', 'TOOLS_EFFORT', 'DEV_BYPASS_TOKEN', 'APP_ATTEST_ENV']) {
        expect(p).toContain(s);
      }
    }
    expect(() => loadConfig({ ...base, COMPACT_TRIGGER_TOKENS: '95000' })).toThrow('必须小于 MAX_PROMPT_TOKENS');
    expect(() => loadConfig({ ...base, COUNT_TOKENS_ABOVE_BYTES: '95001' })).toThrow('COUNT_TOKENS_ABOVE_BYTES 不能大于 MAX_PROMPT_TOKENS');
    expect(() => loadConfig({ ...base, APP_ID: 'com.example.app' })).toThrow('APP_ID 的格式');
  });
});

describe('上游错误翻译', () => {
  it('SDK 解析失败的错误（原文带模型输出）→ upstream_bad_output，message 不带原文', () => {
    const e = mapUpstreamError(new Anthropic.AnthropicError('Unable to parse tool parameter JSON from model. JSON: {"secret": "MARK-x'));
    expect(e.code).toBe('upstream_bad_output');
    expect(e.message).not.toContain('MARK');
  });
  it('流中途的 error 事件（没有 HTTP 状态，只有 type）按 type 分', () => {
    const busy = mapUpstreamError(new Anthropic.APIError(undefined, { error: { type: 'overloaded_error' } }, undefined, new Headers(), 'overloaded_error'));
    expect(busy.code).toBe('upstream_busy');
    const limited = mapUpstreamError(new Anthropic.APIError(undefined, { error: { type: 'rate_limit_error' } }, undefined, new Headers(), 'rate_limit_error'));
    expect(limited.code).toBe('upstream_rate_limited');
  });
  it('不认识的异常 → internal_error', () => {
    expect(mapUpstreamError(new Error('x')).code).toBe('internal_error');
  });
});

describe('计价', () => {
  // 这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts
  const prices = loadConfig({ ...base, INFERENCE_GEO: 'global' }).prices;
  it('普通档：输入、缓存写、缓存读、输出各按单价', () => {
    const s = summarizeUsage(
      { input_tokens: 50_000, cache_creation_input_tokens: 20_000, cache_read_input_tokens: 30_000, output_tokens: 1_000_000 } as any,
      prices,
    );
    // 提示 = 100,000（不超过阈值）→ 普通档；输出不算进提示长度
    expect(s.costUsd).toBeCloseTo((50_000 * 0.1 + 20_000 * 0.125 + 30_000 * 0.01 + 1_000_000 * 0.5) / 1e6, 12);
  });
  it('提示长度含缓存读写：缓存读把提示推过 100,000 时整次按长上下文档', () => {
    const s = summarizeUsage({ input_tokens: 10, cache_creation_input_tokens: 0, cache_read_input_tokens: 100_000, output_tokens: 0 } as any, prices);
    expect(s.costUsd).toBeCloseTo((10 * 0.5 + 100_000 * 0.05) / 1e6, 12);
  });
  it('压缩步单独计价、计入 token 总数', () => {
    const s = summarizeUsage(
      {
        input_tokens: 100,
        cache_creation_input_tokens: 0,
        cache_read_input_tokens: 0,
        output_tokens: 10,
        iterations: [{ type: 'compaction', input_tokens: 80_000, output_tokens: 1000, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 }],
      } as any,
      prices,
    );
    expect(s.compactions).toBe(1);
    expect(s.totalTokens).toBe(100 + 10 + 80_000 + 1000);
    expect(s.costUsd).toBeCloseTo((100 * 0.1 + 10 * 0.5 + 80_000 * 0.1 + 1000 * 0.5) / 1e6, 12);
  });
});

describe('CBOR 解码器', () => {
  it('往返：整数、负数、字节串、文本、数组、map、布尔、null', () => {
    const v = new Map<any, any>([
      ['a', 1],
      ['b', -500],
      ['c', Buffer.from([1, 2, 3])],
      ['d', ['x', 70000, true, false, null]],
    ]);
    const out = decodeCbor(encodeCbor(v)) as Map<unknown, unknown>;
    expect(out.get('a')).toBe(1);
    expect(out.get('b')).toBe(-500);
    expect(Buffer.from(out.get('c') as Uint8Array)).toEqual(Buffer.from([1, 2, 3]));
    expect(out.get('d')).toEqual(['x', 70000, true, false, null]);
  });
  it('截断、末尾多余字节、不定长、过深嵌套都报错', () => {
    expect(() => decodeCbor(Buffer.from([0x45, 1, 2]))).toThrow(CborError);
    expect(() => decodeCbor(Buffer.from([0x01, 0x02]))).toThrow(CborError);
    expect(() => decodeCbor(Buffer.from([0x5f, 0xff]))).toThrow(CborError);
    expect(() => decodeCbor(Buffer.from(Array(40).fill(0x81).concat([0x00])))).toThrow(CborError);
  });
});

describe('.env.example', () => {
  it('填上三个必填项后能原样通过配置校验，且读出的值就是代码默认值', async () => {
    const { readFileSync } = await import('node:fs');
    const env: Record<string, string> = {};
    for (const line of readFileSync(new URL('../.env.example', import.meta.url), 'utf8').split('\n')) {
      const m = /^([A-Z0-9_]+)=(.*)$/.exec(line.trim());
      if (m) env[m[1]!] = m[2]!;
    }
    const c = loadConfig({ ...env, ANTHROPIC_API_KEY: 'fake-test-key-NOT-A-REAL-KEY-0000', SESSION_SECRET: 'e'.repeat(48) });
    const d = loadConfig(base);
    const blank = { anthropicApiKey: '', sessionSecret: '', appId: '', bundleId: '' };
    expect({ ...c, ...blank }).toEqual({ ...d, ...blank });
    expect(c.appId).toBe('26NBW4S2AF.mingzhouli.paylog.personal.finance');
    expect(c.bundleId).toBe('mingzhouli.paylog.personal.finance');
    expect(env.DEV_BYPASS_TOKEN).toBeUndefined();
    // 模板里不许有任何凭据：这几项必须留空（由部署的人自己填）
    for (const k of ['ANTHROPIC_API_KEY', 'SESSION_SECRET', 'APPSTORE_ISSUER_ID', 'APPSTORE_KEY_ID', 'APPSTORE_ROOT_CA_SHA256', 'APP_ATTEST_ROOT_CA_SHA256', 'TUNNEL_TOKEN']) {
      expect(env[k]).toBe('');
    }
    expect(env.APPSTORE_ALLOW_SANDBOX).toBe('false');
    expect(env.APPSTORE_PRODUCT_ID).toBe('mingzhouli.paylog.personal.finance.monthly');
  });
});
