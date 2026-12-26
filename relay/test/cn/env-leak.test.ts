// 内地店面 + 通义千问：环境里的东西不许跟着发给百炼（SDK 1.8.0 client.js 构造函数的行为，2026-11-24 读源码）：
//  · 给了非 null 的 apiKey，SDK 就不读环境里的 ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN、也不走默认凭据链（服务器环境里正好有 Anthropic 的真 key）；
//  · ANTHROPIC_BASE_URL 在 baseURL 显式给了时不读；
//  · ANTHROPIC_CUSTOM_HEADERS 是无条件读的、每个客户端都带——挡不住，所以开着千问时设了它就拒绝（loadConfig 配置错；探针 exit 2）。
// 用 vi.stubEnv 在 process.env 里放带标记串的假值；到达假千问上游的请求头与请求体里都不许出现这些标记串。不连外网、没有真 key。

import { afterEach, describe, expect, it, vi } from 'vitest';
import { ConfigError, loadConfig } from '../../src/config.js';
import { createQwenClient } from '../../src/keeper/upstream-qwen.js';
import { runProbe } from '../../src/probe-qwen.js';
import { FAKE_API_KEY, FAKE_QWEN_KEY, startFakeUpstream, type FakeUpstream } from '../helpers/fakeUpstream.js';
import { BYPASS, makeHarness, TEST_APP_ID, type Harness } from '../helpers/harness.js';
import { extractBody, toolsBody } from './qwen-helpers.js';

const KEY_MARK = 'SECRET_ENV_ANTHROPIC_KEY_MARKER';
const TOKEN_MARK = 'SECRET_ENV_ANTHROPIC_TOKEN_MARKER';
const HDR_MARK = 'SECRET_ENV_CUSTOM_HEADER_MARKER';

const harnesses: Harness[] = [];
const upstreams: FakeUpstream[] = [];
afterEach(async () => {
  vi.unstubAllEnvs();
  for (const h of harnesses.splice(0)) await h.close();
  for (const u of upstreams.splice(0)) await u.close();
});
const fake = async () => {
  const u = await startFakeUpstream({ apiKey: FAKE_QWEN_KEY });
  upstreams.push(u);
  return u;
};
const wire = (u: FakeUpstream) => JSON.stringify(u.calls.map((c) => [c.headers, c.raw]));

const env = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: 's'.repeat(40), QWEN_API_KEY: FAKE_QWEN_KEY, CNY_PER_USD: '7' };

describe('环境里的 Anthropic 凭据与地址不会跟着发给百炼', () => {
  it('process.env 里有 ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN（带标记串）、ANTHROPIC_BASE_URL（指向一个连不上的地址）：服务的千问请求照常到假千问上游，头与体里都没有这些', async () => {
    vi.stubEnv('ANTHROPIC_API_KEY', KEY_MARK);
    vi.stubEnv('ANTHROPIC_AUTH_TOKEN', TOKEN_MARK);
    vi.stubEnv('ANTHROPIC_BASE_URL', 'http://127.0.0.1:1');
    const h = await makeHarness({ QWEN_ENABLED: 'true', DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    harnesses.push(h);
    expect((await h.keeper(extractBody())).status).toBe(200);
    expect((await h.keeper(toolsBody())).status).toBe(200);
    // 走真的票（千问的票）也一样
    const s = h.enroll({ up: 'qwen' });
    expect((await h.signedKeeper(s, toolsBody())).status).toBe(200);
    const up = h.qwenUpstream!;
    expect(up.messageCalls()).toHaveLength(3);
    for (const c of up.calls) expect(c.headers['authorization']).toBe(`Bearer ${FAKE_QWEN_KEY}`);
    expect(wire(up)).not.toContain(KEY_MARK);
    expect(wire(up)).not.toContain(TOKEN_MARK);
    expect(h.upstream.calls).toHaveLength(0);
  });

  it('探针：同样的环境里跑一遍全程（16 次调用），到达假千问上游的头与体、探针的输出里都没有这些标记串', async () => {
    vi.stubEnv('ANTHROPIC_API_KEY', KEY_MARK);
    vi.stubEnv('ANTHROPIC_AUTH_TOKEN', TOKEN_MARK);
    vi.stubEnv('ANTHROPIC_BASE_URL', 'http://127.0.0.1:1');
    const up = await fake();
    const lines: string[] = [];
    const code = await runProbe([], { QWEN_API_KEY: FAKE_QWEN_KEY, QWEN_BASE_URL: up.url, ANTHROPIC_API_KEY: KEY_MARK, ANTHROPIC_AUTH_TOKEN: TOKEN_MARK }, (l) => lines.push(l));
    expect(code).toBe(0);
    expect(up.calls).toHaveLength(16);
    for (const text of [wire(up), lines.join('\n')]) {
      expect(text).not.toContain(KEY_MARK);
      expect(text).not.toContain(TOKEN_MARK);
    }
    // P0 第二个客户端（只带 x-api-key）也没有把环境里的 Bearer 带上
    expect(up.calls[1]!.headers['authorization']).toBeUndefined();
    expect(up.calls[1]!.headers['x-api-key']).toBe(FAKE_QWEN_KEY);
  });
});

describe('ANTHROPIC_CUSTOM_HEADERS：SDK 无条件读它，所以开着千问时拒绝', () => {
  it('前提（对照）：环境里设了它，千问的客户端真的会把里面的头发出去——这就是下面几条拒绝规则的理由', async () => {
    vi.stubEnv('ANTHROPIC_CUSTOM_HEADERS', `X-Probe-Custom: ${HDR_MARK}`);
    const up = await fake();
    const cfg = loadConfig({ ...env, QWEN_BASE_URL: up.url, UPSTREAM_MAX_RETRIES: '0' }); // 总开关关着：不拒绝
    const client = createQwenClient(cfg);
    await client.messages.stream({ model: 'x', max_tokens: 1, messages: [{ role: 'user', content: 'hi' }] }).finalMessage();
    expect(up.calls[0]!.headers['x-probe-custom']).toBe(HDR_MARK);
  });

  it('loadConfig：QWEN_ENABLED=true 且 process.env 里有 ANTHROPIC_CUSTOM_HEADERS ⇒ 配置错，说明为什么，且不回显头的内容', () => {
    vi.stubEnv('ANTHROPIC_CUSTOM_HEADERS', `X-Probe-Custom: ${HDR_MARK}`);
    let problems: string[] = [];
    try {
      loadConfig({ ...env, QWEN_ENABLED: 'true' });
    } catch (e) {
      expect(e).toBeInstanceOf(ConfigError);
      problems = (e as ConfigError).problems;
    }
    const mine = problems.filter((p) => p.includes('ANTHROPIC_CUSTOM_HEADERS'));
    expect(mine).toHaveLength(1);
    expect(mine[0]).toContain('百炼');
    expect(JSON.stringify(problems)).not.toContain(HDR_MARK);
    // 总开关关着：不管它（Anthropic 那一路照旧）
    expect(loadConfig({ ...env, QWEN_ENABLED: 'false' }).qwen.enabled).toBe(false);
    expect(loadConfig(env).qwen.enabled).toBe(false);
  });

  it('loadConfig：传进来的 env 里有它也一样；只有空白不算设了（SDK 也把它 trim 成没有）', () => {
    expect(() => loadConfig({ ...env, QWEN_ENABLED: 'true', ANTHROPIC_CUSTOM_HEADERS: `X-A: ${HDR_MARK}` })).toThrow(ConfigError);
    expect(loadConfig({ ...env, QWEN_ENABLED: 'true', ANTHROPIC_CUSTOM_HEADERS: '   ' }).qwen.enabled).toBe(true);
    vi.stubEnv('ANTHROPIC_CUSTOM_HEADERS', '  ');
    expect(loadConfig({ ...env, QWEN_ENABLED: 'true' }).qwen.enabled).toBe(true);
  });

  it('探针：环境里有 ANTHROPIC_CUSTOM_HEADERS（传进来的 env 或 process.env）⇒ 一句说明、exit 2、0 次调用，不回显头的内容', async () => {
    const up = await fake();
    for (const where of ['env', 'process'] as const) {
      const lines: string[] = [];
      if (where === 'process') vi.stubEnv('ANTHROPIC_CUSTOM_HEADERS', `X-Probe-Custom: ${HDR_MARK}`);
      const code = await runProbe([], { QWEN_API_KEY: FAKE_QWEN_KEY, QWEN_BASE_URL: up.url, ...(where === 'env' ? { ANTHROPIC_CUSTOM_HEADERS: `X-Probe-Custom: ${HDR_MARK}` } : {}) }, (l) => lines.push(l));
      expect(code, where).toBe(2);
      expect(lines, where).toHaveLength(1);
      expect(lines[0], where).toMatch(/^custom_headers: /);
      expect(lines.join('\n')).not.toContain(HDR_MARK);
      vi.unstubAllEnvs();
    }
    expect(up.calls).toHaveLength(0);
  });
});
