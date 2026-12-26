// 修复轮（复审 + 总控裁定）新增的行为：内容块白名单、消息键、缓存 TTL、会话记忆触发计数、计数与转发同形、
// 无状态挑战、登记闸与 receipt、旁路生产护栏与单独配额、启动检查、断开与超时分开记、定时清理不崩。
// （当时还有「IPv6 按 /64 归段」「按 IP 段限速 / 限每天的登记数」：第三轮 RS3 整道去掉了，RULINGS F10-70；反过来的断言在 no-client-ip.test.ts。）

import { afterEach, describe, expect, it } from 'vitest';
import { loadConfig, startupProblems } from '../src/config.js';
import { issueChallenge, checkChallenge } from '../src/attest/challenge.js';
import { createApp, DEV_BYPASS_DEVICE } from '../src/app.js';
import { createLogger } from '../src/log.js';
import { Store } from '../src/store.js';
import { createAnthropicClient } from '../src/keeper/upstream.js';
import { utcDay } from '../src/limits.js';
import { runAdmin } from '../src/admin.js';
import { BYPASS, makeHarness, simpleBody, TEST_APP_ID, TEST_SECRET, type Harness } from './helpers/harness.js';
import { FAKE_API_KEY, textMessage } from './helpers/fakeUpstream.js';
import { FakeDevice, makePki } from './helpers/device.js';

let h: Harness;
afterEach(async () => {
  const x = h;
  h = undefined as unknown as Harness; // 不建测试台的用例别把上一条的再关一次
  await x?.close();
});

const codeOf = async (r: Response) => ((await r.json()) as any).error?.code;

describe('内容块白名单（硬闸不可绕过）', () => {
  const reject: Array<[string, Record<string, unknown>, string]> = [
    ['user 里的 image(base64)', { messages: [{ role: 'user', content: [{ type: 'image', source: { type: 'base64', media_type: 'image/png', data: 'AAAA' } }] }] }, 'block_not_allowed'],
    ['user 里的 search_result', { messages: [{ role: 'user', content: [{ type: 'search_result', source: 'x', title: 't', content: [] }] }] }, 'block_not_allowed'],
    ['assistant 里的 server_tool_use', { messages: [{ role: 'user', content: 'x' }, { role: 'assistant', content: [{ type: 'server_tool_use', id: 's', name: 'web_search', input: {} }] }] }, 'block_not_allowed'],
    ['tool_result.content 里的 image', { messages: [{ role: 'user', content: [{ type: 'tool_result', tool_use_id: 't', content: [{ type: 'image', source: { type: 'url', url: 'https://x/1.png' } }] }] }] }, 'block_not_allowed'],
    ['system 数组里的非 text 块', { system: [{ type: 'document', source: { type: 'url', url: 'https://x/a.pdf' } }] }, 'block_not_allowed'],
    ['text 块上带 citations', { messages: [{ role: 'user', content: [{ type: 'text', text: 'x', citations: [] }] }] }, 'field_not_allowed'],
    ['消息上多出的键', { messages: [{ role: 'user', content: 'x', id: 'm1' }] }, 'field_not_allowed'],
    ['system 消息内容为空', { messages: [{ role: 'user', content: 'x' }, { role: 'system', content: [] }] }, 'invalid_request'],
    ['system 消息里放 tool_result', { messages: [{ role: 'user', content: 'x' }, { role: 'system', content: [{ type: 'tool_result', tool_use_id: 't', content: 'x' }] }] }, 'block_not_allowed'],
    ['user 消息里放 thinking', { messages: [{ role: 'user', content: [{ type: 'thinking', thinking: '', signature: 's' }] }] }, 'block_not_allowed'],
  ];
  for (const [name, request, code] of reject) {
    it(`拒绝：${name}`, async () => {
      h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
      const r = await h.keeper(simpleBody('tools', request));
      expect(r.status).toBe(400);
      expect(await codeOf(r)).toBe(code);
      expect(h.upstream.messageCalls()).toHaveLength(0);
    });
  }

  it('放行：text、tool_use、tool_result（字符串或 text 块、is_error）、中途 system 文本消息', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const r = await h.keeper(
      simpleBody('tools', {
        system: [{ type: 'text', text: '规则', cache_control: { type: 'ephemeral' } }],
        tools: [{ name: 'lookup', input_schema: { type: 'object' }, cache_control: { type: 'ephemeral' } }],
        messages: [
          { role: 'user', content: [{ type: 'text', text: '查一下' }] },
          { role: 'assistant', content: [{ type: 'thinking', thinking: '', signature: 'sig' }, { type: 'tool_use', id: 't1', name: 'lookup', input: {} }] },
          { role: 'user', content: [{ type: 'tool_result', tool_use_id: 't1', content: [{ type: 'text', text: '3 张' }], is_error: false }] },
          { role: 'system', content: '只回一句' },
        ],
      }),
    );
    expect(r.status).toBe(200);
  });

  it('缓存只允许 {"type":"ephemeral"}：带 ttl 的 cache_control 在 system / 消息块 / 工具上都拒绝', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const ttl = { type: 'ephemeral', ttl: '1h' };
    for (const request of [
      { system: [{ type: 'text', text: 'x', cache_control: ttl }] },
      { messages: [{ role: 'user', content: [{ type: 'text', text: 'x', cache_control: ttl }] }] },
      { tools: [{ name: 'a', input_schema: { type: 'object' }, cache_control: ttl }] },
    ]) {
      const r = await h.keeper(simpleBody('tools', request));
      expect(await codeOf(r)).toBe('field_not_allowed');
    }
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('一段对话只属于一条路线：extract 不收 thinking / compaction 历史', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const r = await h.keeper(
      simpleBody('extract', {
        messages: [
          { role: 'assistant', content: [{ type: 'compaction', content: '摘要', encrypted_content: 'x' }] },
          { role: 'user', content: '再来' },
        ],
      }),
    );
    expect(await codeOf(r)).toBe('block_not_allowed');
  });

  it('压缩之后整段原样追加着发：压缩块之前的轮次（含 thinking 块）照样放行、原样转发', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const think = { type: 'thinking', thinking: '', signature: 'sig' };
    const full = await h.keeper(
      simpleBody('tools', {
        messages: [
          { role: 'user', content: 'a' },
          { role: 'assistant', content: [think, { type: 'text', text: 'b' }] },
          { role: 'user', content: 'c' },
          { role: 'assistant', content: [{ type: 'compaction', content: '摘要', encrypted_content: 'x' }, { type: 'text', text: 'd' }] },
          { role: 'user', content: 'e' },
        ],
      }),
    );
    expect(full.status).toBe(200);
    const [call] = h.upstream.messageCalls();
    expect(call!.body.messages).toHaveLength(5);
    expect(call!.body.messages[1].content[0]).toEqual(think); // 压缩块之前那一轮的 thinking 块，一字不改
    expect(call!.body.messages[3].content[0].type).toBe('compaction');
  });

  it('conversation_id 只收 1–64 个 [A-Za-z0-9_-]', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    expect(await codeOf(await h.keeper({ ...simpleBody('tools'), conversation_id: 'a b' }))).toBe('invalid_request');
    expect(await codeOf(await h.keeper({ ...simpleBody('tools'), conversation_id: 'x'.repeat(65) }))).toBe('invalid_request');
    expect((await h.keeper({ ...simpleBody('tools'), conversation_id: 'conv_01-AB' })).status).toBe(200);
  });
});

describe('硬闸的第二个触发条件：会话规模', () => {
  const big = (n: number) =>
    textMessage('好', { usage: { input_tokens: 1000, cache_creation_input_tokens: 0, cache_read_input_tokens: n - 1000 - 50, output_tokens: 50 } });

  it('同一会话上次的上下文 ≥ 60,000 → 小请求也先数；越线就不转发', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.enqueue({ kind: 'message', message: big(70_000) });
    const body = { ...simpleBody('tools'), conversation_id: 'conv-A' };
    expect((await h.keeper(body)).status).toBe(200);
    expect(h.upstream.countCalls()).toHaveLength(0); // 第一次：没有记忆、字节也小

    h.upstream.countTokens(() => 96_000);
    const r = await h.keeper(body);
    expect(r.status).toBe(422);
    expect(h.upstream.countCalls()).toHaveLength(1);
    expect(h.upstream.messageCalls()).toHaveLength(1);
    expect(h.logs.some((l) => JSON.parse(l).gate === 'context')).toBe(true);

    // 别的会话、没带 conversation_id、extract 路线：都不受这条记忆影响
    expect((await h.keeper({ ...simpleBody('tools'), conversation_id: 'conv-B' })).status).toBe(200);
    expect((await h.keeper(simpleBody('tools'))).status).toBe(200);
    expect((await h.keeper({ ...simpleBody('extract'), conversation_id: 'conv-A' })).status).toBe(200);
    expect(h.upstream.countCalls()).toHaveLength(1);
  });

  it('上次的上下文 < 60,000 → 不数；记忆过了 TTL 就忘', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, CONVERSATION_MEMORY_TTL_SECONDS: '60' });
    h.upstream.enqueue({ kind: 'message', message: big(59_000) });
    const body = { ...simpleBody('tools'), conversation_id: 'conv-A' };
    await h.keeper(body);
    await h.keeper(body);
    expect(h.upstream.countCalls()).toHaveLength(0);
    h.upstream.enqueue({ kind: 'message', message: big(80_000) });
    await h.keeper(body);
    h.clock.now += 61_000;
    await h.keeper(body);
    expect(h.upstream.countCalls()).toHaveLength(0);
  });

  it('计数请求与转发同形：tools 路线带 context_management；比的是应用压缩之后的输入数', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, COUNT_TOKENS_ABOVE_BYTES: '0' });
    h.upstream.countTokens(() => ({ input_tokens: 40_000, context_management: { original_input_tokens: 150_000 } }));
    const r = await h.keeper(simpleBody('tools'));
    expect(r.status).toBe(200);
    const [count] = h.upstream.countCalls();
    expect(count!.body.context_management).toEqual({
      edits: [{ type: 'compact_20260112', trigger: { type: 'input_tokens', value: 74000 } }],
    });
    expect(String(count!.headers['anthropic-beta']).split(',')).toContain('compact-2026-01-12');
    const line = h.logs.map((l) => JSON.parse(l)).find((l) => l.kind === 'request' && l.path === '/v1/keeper/messages');
    expect(line.counted_tokens).toBe(40_000);
    expect(line.counted_original_tokens).toBe(150_000);
  });
});

describe('记账：一次请求只算一次请求数，输入侧与输出侧分两次记', () => {
  it('正常结束：设备 token = 输入 + 输出，全局请求数 1', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, INFERENCE_GEO: 'global' }); // 这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: 1000, cache_creation_input_tokens: 200, cache_read_input_tokens: 300, output_tokens: 40 } }),
    });
    await h.keeper(simpleBody());
    const day = utcDay(h.clock.now);
    expect(h.store.getDeviceUsage(DEV_BYPASS_DEVICE, day).tokens).toBe(1540);
    const g = h.store.db.prepare('SELECT requests, cost_microusd FROM global_usage WHERE day = ?').get(day) as any;
    expect(g.requests).toBe(1);
    // 1000×0.1 + 200×0.125 + 300×0.01 + 40×0.5 = 148 微美元
    expect(g.cost_microusd).toBe(148);
  });
});

describe('无状态挑战', () => {
  it('签名、过期、篡改', () => {
    const { challenge } = issueChallenge(TEST_SECRET, 1_000, 300_000);
    expect(checkChallenge(TEST_SECRET, challenge, 1_001)).toBe(301_000);
    expect(checkChallenge(TEST_SECRET, challenge, 301_000)).toBeUndefined();
    expect(checkChallenge('another-secret-another-secret-0000000000', challenge, 1_001)).toBeUndefined();
    const raw = Buffer.from(challenge, 'base64url');
    raw.writeBigUInt64BE(BigInt(9_999_999_999_999), 1); // 改过期时间
    expect(checkChallenge(TEST_SECRET, raw.toString('base64url'), 1_001)).toBeUndefined();
    expect(checkChallenge(TEST_SECRET, 'short', 1_001)).toBeUndefined();
  });
});

describe('新登记：全服务每天一道闸与 receipt', () => {
  const pki = makePki();
  const challenge = async () => ((await (await h.request('/v1/attest/challenge', { method: 'POST' })).json()) as any).challenge as string;
  const register = async (headers: Record<string, string> = {}) => {
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const ch = await challenge();
    return h.postJson('/v1/attest/register', { key_id: dev.keyIdB64, attestation: dev.attest(ch).toString('base64'), challenge: ch }, headers);
  };

  it('同一个 IP 段登记几把都行（第三轮 RS3 起不按 IP 段限每天的登记数，X-Forwarded-For 也不看）；存下 receipt', async () => {
    // 旧配置项还写着 2（原来第 3 把 429 registration_limited）：已经不看了。
    h = await makeHarness({ REGISTRATIONS_PER_IP_PER_DAY: '2' }, { rootCa: pki.rootCert });
    expect((await register({ 'x-forwarded-for': '2001:db8:5:5::1' })).status).toBe(201);
    expect((await register({ 'x-forwarded-for': '2001:db8:5:5::2' })).status).toBe(201);
    expect((await register({ 'x-forwarded-for': '2001:db8:5:5::3' })).status).toBe(201);
    expect((await register()).status).toBe(201);
    const keyIds = (h.store.db.prepare('SELECT key_id FROM devices').all() as Array<{ key_id: string }>).map((x) => x.key_id);
    expect(keyIds).toHaveLength(4);
    expect(h.store.getDeviceReceipt(keyIds[0]!)?.toString()).toBe('fake-receipt');
  });

  it('全局每天的新登记数有上限：到顶回 429 registration_limited，Retry-After 到 UTC 零点；第二天恢复', async () => {
    h = await makeHarness({ REGISTRATIONS_PER_DAY: '1' }, { rootCa: pki.rootCert });
    const d = new Date(h.clock.now);
    h.clock.now = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1) - 3_600_000; // 离 UTC 零点还有一小时
    expect((await register()).status).toBe(201);
    const r = await register();
    expect(r.status).toBe(429);
    expect(r.headers.get('retry-after')).toBe('3600');
    const j = (await r.json()) as any;
    expect(j.error.code).toBe('registration_limited');
    expect(j.error.retry_after).toBe(3600);
    h.clock.now += 86_400_000;
    expect((await register()).status).toBe(201);
  });
});

describe('开发旁路的生产护栏与单独配额', () => {
  const base = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };

  it('生产配置下开发旁路不存在：NODE_ENV=production 或接受正式包设备，占一条就不生效，也没有第二道开关能打开', () => {
    const dev = { ...base, APP_ATTEST_ENV: 'development' };
    // 开发配置：生效
    expect(loadConfig({ ...dev, DEV_BYPASS_TOKEN: BYPASS }).devBypassToken).toBe(BYPASS);
    // 生产配置的三种写法：都不生效，并且起服务时会被拒
    for (const env of [
      { ...dev, NODE_ENV: 'production', DEV_BYPASS_TOKEN: BYPASS }, // Docker 镜像默认
      { ...base, DEV_BYPASS_TOKEN: BYPASS }, // APP_ATTEST_ENV 默认就是 production
      { ...base, APP_ATTEST_ENV: 'production,development', DEV_BYPASS_TOKEN: BYPASS },
      { ...dev, NODE_ENV: 'production', DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_ALLOW_IN_PRODUCTION: 'true' }, // 旧的第二道开关：已取消
    ]) {
      const c = loadConfig(env);
      expect(c.production).toBe(true);
      expect(c.devBypassToken).toBeUndefined();
      expect(c.devBypassRejectedInProduction).toBe(true);
      expect(startupProblems(c).join()).toContain('不允许设置 DEV_BYPASS_TOKEN');
    }
    // 旧开关还留在 .env 里：点名让人删掉
    expect(startupProblems(loadConfig({ ...dev, DEV_BYPASS_ALLOW_IN_PRODUCTION: 'true' })).join()).toContain('DEV_BYPASS_ALLOW_IN_PRODUCTION 已经取消');
  });

  it('生产配置下拿旁路令牌来调掌柜：当伪造的票处理，不转发', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, APP_ATTEST_ENV: 'production' });
    expect(h.cfg.devBypassToken).toBeUndefined();
    const r = await h.keeper(simpleBody(), BYPASS);
    expect(r.status).toBe(401);
    expect(await codeOf(r)).toBe('token_invalid');
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('旁路走单独的小配额（默认每天 50 次），与设备配额无关', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_DAILY_REQUESTS: '1', DEVICE_DAILY_REQUESTS: '1000' });
    expect((await h.keeper(simpleBody())).status).toBe(200);
    expect(await codeOf(await h.keeper(simpleBody()))).toBe('quota_requests_exceeded');
    expect(loadConfig(base).devBypassDailyRequests).toBe(50);
  });
});

describe('启动检查', () => {
  const base = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };
  // 假的占位值（不是任何真凭据）：只为让「都配齐了」这一格成立。
  const appStore = { APPSTORE_ROOT_CA_SHA256: 'CC:DD', APPSTORE_ISSUER_ID: 'TEST-ONLY-ISSUER', APPSTORE_KEY_ID: 'TESTONLY00', APPSTORE_PRIVATE_KEY_PATH: '/nonexistent/test-only.p8' };
  it('接受 production 设备却没钉根证书指纹：拒绝启动；只收 development 时不要求', () => {
    expect(startupProblems(loadConfig(base)).join()).toContain('APP_ATTEST_ROOT_CA_SHA256');
    expect(startupProblems(loadConfig({ ...base, ...appStore, APP_ATTEST_ROOT_CA_SHA256: 'AA:BB' }))).toEqual([]);
    expect(startupProblems(loadConfig({ ...base, APP_ATTEST_ENV: 'development' }))).toEqual([]);
  });

  it('生产配置下验订阅要的东西缺一样就拒绝启动：苹果根证书指纹、issuer id、key id、私钥路径', () => {
    const full = { ...base, ...appStore, APP_ATTEST_ROOT_CA_SHA256: 'AA:BB' };
    expect(startupProblems(loadConfig(full))).toEqual([]);
    for (const key of Object.keys(appStore)) {
      const problems = startupProblems(loadConfig({ ...full, [key]: '' })).join();
      expect(problems).toContain(key);
    }
    // NODE_ENV=production 而只收开发设备（Docker 里的自测服务）：同样算生产配置
    expect(startupProblems(loadConfig({ ...base, APP_ATTEST_ENV: 'development', NODE_ENV: 'production' })).join()).toContain('APPSTORE_ISSUER_ID');
  });

  it('会话票最长一小时：SESSION_TTL_SECONDS 配不出更长的', () => {
    expect(() => loadConfig({ ...base, SESSION_TTL_SECONDS: '3601' })).toThrow('SESSION_TTL_SECONDS');
    expect(loadConfig({ ...base, SESSION_TTL_SECONDS: '300' }).sessionTtlSeconds).toBe(300);
  });
});

describe('低危修补', () => {
  it('客户端断开与上游超时在日志里分开记（client_closed / upstream_timeout）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, UPSTREAM_TIMEOUT_MS: '1000' });
    h.upstream.enqueue({ kind: 'hang' }, { kind: 'hang' });
    const ac = new AbortController();
    const p = h.request('/v1/keeper/messages', {
      method: 'POST',
      headers: { 'content-type': 'application/json', authorization: `Bearer ${BYPASS}` },
      body: JSON.stringify(simpleBody()),
      signal: ac.signal,
    });
    setTimeout(() => ac.abort(), 100);
    await p.catch(() => undefined);
    await h.keeper(simpleBody());
    await new Promise((r) => setTimeout(r, 50));
    const codes = h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request').map((l) => l.code);
    expect(codes).toContain('client_closed');
    expect(codes).toContain('upstream_timeout');
  });

  it('定时清理出错不抛（记一条 sweep_failed）', () => {
    const cfg = loadConfig({ ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET });
    const store = new Store(':memory:');
    const logs: string[] = [];
    const { sweep } = createApp({ cfg, store, logger: createLogger((l) => logs.push(l)), anthropic: createAnthropicClient(cfg), rootCa: undefined });
    store.close();
    expect(() => sweep()).not.toThrow();
    expect(logs.some((l) => JSON.parse(l).event === 'sweep_failed')).toBe(true);
  });

  it('admin.js：SESSION_SECRET 缺失时报错退出；带空格的值会被 trim', () => {
    const out: string[] = [];
    expect(runAdmin(['devices'], { DATABASE_PATH: ':memory:' }, (l) => out.push(l))).toBe(2);
    expect(out.join()).toContain('SESSION_SECRET');
    expect(runAdmin(['today'], { DATABASE_PATH: ':memory:', SESSION_SECRET: `  ${TEST_SECRET}  ` }, () => {})).toBe(0);
  });
});
