// 复审 R3 · 两头对拍：把 App（Swift）**实际会发**的请求体，原样打进真的转发服务代码。
//
// fixtures/ 里的 *.body.json 是 App 的代码在单测里写出来的逐字节请求体（怎么生成见 fixtures/README.md）：
// `ClaudeExtractInput.request` / `KeeperConversation` → `AssistantToolLoop` → 真的工具注册表 → `RelayWire.body(for:).renderedData()`。
// 这里用开发旁路 + 假上游，逐份检查：
//   · 200，`X-Relay-Stripped` 为空（App 没带任何被钉死的字段）；
//   · 到达假上游的 system / tools / messages / output_config.format 与发出的逐值相同；
//   · 被钉死的字段是服务器的值；缓存断点 ≤ 3 个且只有 {"type":"ephemeral"}；`conversation_id` 合格；
//   · 同一段对话前后两次请求：system / tools 逐字节相同、messages 只追加（claude-api 资料「三步检查」的第 1 步）；
//   · 抽取的输出结构只用了资料列为支持的 JSON Schema 写法。
// 握手三步：字段名、编码、两处哈希的口径，拿 App 抓到的请求体与服务器 / device.ts（设备端参照）两头对一遍。
// 不碰真的 Anthropic，也没有任何真 key。

import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { sha256 } from '../../src/attest/appAttest.js';
import { HEADER_ASSERTION, HEADER_TIMESTAMP, parseTimestamp, requestClientData } from '../../src/attest/requestSignature.js';
import { sha256Hex } from '../../src/appstore/jws.js';
import { KEEPER_PATH } from '../../src/app.js';
import { CONVERSATION_ID_RE } from '../../src/keeper/sanitize.js';
import { FakeDevice, makePki, sessionClientData, type TestPki } from '../helpers/device.js';
import { BYPASS, makeHarness, TEST_APP_ID, TEST_OTID, type Harness } from '../helpers/harness.js';

const fixture = (name: string) => readFileSync(fileURLToPath(new URL(`./fixtures/${name}`, import.meta.url)), 'utf8');
const body = (name: string) => {
  const raw = fixture(name);
  return { raw, json: JSON.parse(raw) as { route: string; conversation_id?: string; request: Record<string, any> } };
};

/** 请求里所有的 cache_control（system / tools / 消息块）。 */
function cacheControls(request: Record<string, any>): unknown[] {
  const found: unknown[] = [];
  const walk = (v: unknown) => {
    if (Array.isArray(v)) v.forEach(walk);
    else if (v && typeof v === 'object') {
      for (const [k, x] of Object.entries(v)) {
        if (k === 'cache_control') found.push(x);
        else walk(x);
      }
    }
  };
  walk(request);
  return found;
}

const EXTRACT = ['extract-one.body.json', 'extract-capability.body.json'];
// 工具路线：第一轮；并行 tool_use 的结果（一条 user 消息里两个 tool_result，其一 is_error）+ thinking 块；
// 压缩之后（compaction 块，content 为 null）；第二句话带整段历史；ask_choice 之后（tool_result 打头再接文字）；pause_turn 之后原样再发。
const TOOLS = [
  'tools-round1.body.json',
  'tools-round2-parallel-results.body.json',
  'tools-round3-after-compaction.body.json',
  'tools-turn2-full-history.body.json',
  'tools-after-ask-choice.body.json',
  'tools-after-pause-turn.body.json',
];

let h: Harness;
beforeEach(async () => {
  h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
});
afterEach(async () => {
  await h.close();
});

describe('R3 对拍 · 抽取路线', () => {
  for (const name of EXTRACT) {
    it(`${name}：转发服务照收，上游拿到的与发出的逐值相同`, async () => {
      const { raw, json } = body(name);
      const res = await h.keeper(raw);
      expect(res.status).toBe(200);
      expect(res.headers.get('x-relay-stripped')).toBeNull();
      const [call] = h.upstream.messageCalls();
      expect(call).toBeDefined();
      const up = call!.body;
      expect(json.route).toBe('extract');
      expect(Object.keys(json).sort()).toEqual(['request', 'route']); // extract 不带 conversation_id
      expect(Object.keys(json.request).sort()).toEqual(['messages', 'output_config', 'system']);
      expect(up.system).toEqual(json.request.system);
      expect(up.messages).toEqual(json.request.messages);
      expect(up.output_config).toEqual({ effort: 'low', format: json.request.output_config.format }); // 抽取 low（RULINGS H4-94）
      expect(up).not.toHaveProperty('tools');
      // 钉死的字段是服务器的值
      expect(up.model).toBe('claude-haiku-5-5');
      expect(up.max_tokens).toBe(8000);
      expect(up.thinking).toEqual({ type: 'adaptive' });
      expect(up.inference_geo).toBe('us'); // 运行地点由服务器钉死（INFERENCE_GEO 默认 us）
      // extract 路线默认不加顶层自动缓存（第四轮 W6，EXTRACT_PROMPT_CACHE 默认 false）；固定前缀靠 App 在 system 末尾的显式断点
      expect(up).not.toHaveProperty('cache_control');
      expect(up).not.toHaveProperty('context_management');
      expect(call!.headers['anthropic-beta']).toBeUndefined();
      // 缓存断点：App 自己放的 ≤ 3 个，只有 5 分钟档
      const marks = cacheControls(json.request);
      expect(marks.length).toBeLessThanOrEqual(3);
      for (const m of marks) expect(m).toEqual({ type: 'ephemeral' });
    });
  }

  it('带输出结构时回给 App 的 content 里没有 SDK 自己加的东西（text 块只有 type / text）', async () => {
    const answer = JSON.stringify({ verb: 'log', topics: ['coffee'] });
    const message = {
      id: 'msg_r3_extract',
      type: 'message',
      role: 'assistant',
      model: 'claude-haiku-5-5',
      content: [
        { type: 'thinking', thinking: '', signature: 'UjMtZmFrZQ==' },
        { type: 'text', text: answer },
      ],
      stop_reason: 'end_turn',
      stop_sequence: null,
      stop_details: null,
      usage: { input_tokens: 1500, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 40 },
    };
    h.upstream.enqueue({ kind: 'message', message });
    const res = await h.keeper(body(EXTRACT[0]!).raw);
    expect(res.status).toBe(200);
    const got = (await res.json()) as Record<string, any>;
    expect(got.content).toEqual(message.content);
    expect(got).not.toHaveProperty('parsed_output');
  });

  it('两份抽取请求的固定前缀（system + 输出结构）逐字节相同：日期、店名、候选都只在 user 消息里', () => {
    const a = body(EXTRACT[0]!).json.request;
    const b = body(EXTRACT[1]!).json.request;
    expect(JSON.stringify(a.system)).toBe(JSON.stringify(b.system));
    expect(JSON.stringify(a.output_config)).toBe(JSON.stringify(b.output_config));
    const systemText = JSON.stringify(a.system);
    expect(systemText).not.toMatch(/20\d\d-\d\d-\d\d/); // 没有日期
  });

  it('输出结构只用了资料列为支持的 JSON Schema 写法，每个对象都 additionalProperties:false 且全部 required', () => {
    const format = body(EXTRACT[0]!).json.request.output_config.format;
    expect(format.type).toBe('json_schema');
    const allowed = new Set(['type', 'properties', 'required', 'additionalProperties', 'enum', 'items']);
    const walk = (schema: Record<string, any>, path: string) => {
      for (const key of Object.keys(schema)) expect(allowed.has(key), `${path}.${key}`).toBe(true);
      expect(['object', 'string', 'array']).toContain(schema.type);
      if (schema.type === 'object') {
        expect(schema.additionalProperties, path).toBe(false);
        expect([...schema.required].sort(), path).toEqual(Object.keys(schema.properties).sort());
        for (const [k, v] of Object.entries(schema.properties)) walk(v as Record<string, any>, `${path}.${k}`);
      }
      if (schema.type === 'array') walk(schema.items, `${path}[]`);
    };
    walk(format.schema, 'schema');
  });
});

describe('R3 对拍 · 工具路线', () => {
  for (const name of TOOLS) {
    it(`${name}：转发服务照收，上游拿到的与发出的逐值相同`, async () => {
      const { raw, json } = body(name);
      const res = await h.keeper(raw);
      expect(res.status).toBe(200);
      expect(res.headers.get('x-relay-stripped')).toBeNull();
      const [call] = h.upstream.messageCalls();
      expect(call).toBeDefined();
      const up = call!.body;
      expect(json.route).toBe('tools');
      expect(Object.keys(json).sort()).toEqual(['conversation_id', 'request', 'route']);
      expect(json.conversation_id).toMatch(CONVERSATION_ID_RE);
      expect(Object.keys(json.request).sort()).toEqual(['messages', 'system', 'tools']);
      expect(up.system).toEqual(json.request.system);
      expect(up.tools).toEqual(json.request.tools);
      expect(up.messages).toEqual(json.request.messages);
      expect(up.model).toBe('claude-haiku-5-5');
      expect(up.max_tokens).toBe(12000);
      expect(up.thinking).toEqual({ type: 'adaptive' });
      expect(up.inference_geo).toBe('us'); // 运行地点由服务器钉死（INFERENCE_GEO 默认 us）
      expect(up.output_config).toEqual({ effort: 'high' });
      expect(up.cache_control).toEqual({ type: 'ephemeral' });
      expect(up.context_management).toEqual({ edits: [{ type: 'compact_20260112', trigger: { type: 'input_tokens', value: 74000 } }] });
      expect(call!.headers['anthropic-beta']).toBe('compact-2026-01-12');
      const marks = cacheControls(json.request);
      expect(marks.length).toBeLessThanOrEqual(3);
      for (const m of marks) expect(m).toEqual({ type: 'ephemeral' });
      // 每条消息只有 role / content；user 消息里的 tool_result 排在文字前面
      for (const m of json.request.messages as Array<Record<string, any>>) {
        expect(Object.keys(m).sort()).toEqual(['content', 'role']);
        if (m.role !== 'user') continue;
        const types = (m.content as Array<{ type: string }>).map((b) => b.type);
        const lastResult = types.lastIndexOf('tool_result');
        const firstText = types.indexOf('text');
        if (lastResult >= 0 && firstText >= 0) expect(lastResult).toBeLessThan(firstText);
      }
    });
  }

  it('同一段对话前后几次请求：system / tools 逐字节相同，messages 只追加', () => {
    const sequence = TOOLS.slice(0, 4).map((n) => body(n).json);
    for (let i = 1; i < sequence.length; i++) {
      const prev = sequence[i - 1]!;
      const next = sequence[i]!;
      expect(next.conversation_id).toBe(prev.conversation_id);
      expect(JSON.stringify(next.request.system)).toBe(JSON.stringify(prev.request.system));
      expect(JSON.stringify(next.request.tools)).toBe(JSON.stringify(prev.request.tools));
      const before = prev.request.messages as unknown[];
      const after = next.request.messages as unknown[];
      expect(after.length).toBeGreaterThan(before.length);
      expect(JSON.stringify(after.slice(0, before.length))).toBe(JSON.stringify(before));
    }
  });

  it('并行 tool_use 的结果在紧跟的那一条 user 消息里回全，顺序与 id 对得上；出错的带 is_error', () => {
    const { json } = body('tools-round2-parallel-results.body.json');
    const messages = json.request.messages as Array<{ role: string; content: Array<Record<string, any>> }>;
    const assistant = messages[messages.length - 2]!;
    const results = messages[messages.length - 1]!;
    expect(assistant.role).toBe('assistant');
    expect(results.role).toBe('user');
    const uses = assistant.content.filter((b) => b.type === 'tool_use').map((b) => b.id);
    expect(uses).toHaveLength(2);
    expect(results.content.map((b) => b.type)).toEqual(['tool_result', 'tool_result']);
    expect(results.content.map((b) => b.tool_use_id)).toEqual(uses);
    expect(results.content[1]!.is_error).toBe(true);
    expect(results.content[0]!.is_error).toBeUndefined();
    for (const b of results.content) expect(typeof b.content).toBe('string');
  });

  it('上游的回复经转发服务回来，content 与 App 解码时吃的那一份逐值相同（thinking / compaction / tool_use 原样）', async () => {
    for (const name of ['upstream-parallel.json', 'upstream-compacted.json', 'upstream-answer.json']) {
      const message = JSON.parse(fixture(name));
      h.upstream.enqueue({ kind: 'message', message });
      const res = await h.keeper(body('tools-round1.body.json').raw);
      expect(res.status).toBe(200);
      const got = (await res.json()) as Record<string, any>;
      expect(got.content).toEqual(message.content);
      expect(got.stop_reason).toBe(message.stop_reason);
      expect(got.usage).toMatchObject(message.usage);
    }
  });

  it('App 发的静态前缀里没有日期、时区、店名（它们只在 user 消息的上下文头里）', () => {
    const { json } = body('tools-round1.body.json');
    const prefix = JSON.stringify(json.request.tools) + JSON.stringify(json.request.system);
    expect(prefix).not.toMatch(/20\d\d-\d\d-\d\dT\d\d:\d\d/);
    expect(prefix).not.toContain('Europe/');
    const opening = (json.request.messages[0].content as Array<{ type: string; text: string }>)[0]!;
    const header = JSON.parse(opening.text);
    expect(Object.keys(header)).toEqual(expect.arrayContaining(['now', 'tz', 'weekday', 'lang', 'home_cur', 'billing_day', 'period', 'shops', 'screen']));
    // 2026-11-12 重录（第三轮 RS1）：样本跟上了第二轮的两条裁定 —— 上下文头带时区名（RULINGS F2-10，R3-09 的「不带」作废）、
    // 没有 business_day（RULINGS F1-6：一天就是日历日）。时区名只在 user 消息的上下文头里，静态前缀里仍然没有（上面两条断言）。
    expect(header.tz).toBe('Europe/London');
    expect(header).not.toHaveProperty('business_day');
  });
});

describe('R3 对拍 · 握手三步', () => {
  let pki: TestPki;
  beforeAll(() => {
    pki = makePki();
  });
  const shake = () => JSON.parse(fixture('handshake.json')) as Record<string, any>;

  it('字段名、编码、三处哈希的口径与服务器 / 设备端参照一致（含订阅凭据怎么带、逐请求签名签的是哪串字节）', () => {
    const s = shake();
    // 第一步：没有请求体，也就不带 Content-Type
    expect(s.challenge_request_has_body).toBe(false);
    // 第二步：{key_id, attestation, challenge}；attestKey 的 clientDataHash = SHA256(UTF-8(挑战字符串))
    const register = JSON.parse(s.register_body);
    expect(Object.keys(register).sort()).toEqual(['attestation', 'challenge', 'key_id']);
    expect(register.challenge).toBe(s.register_challenge);
    expect(Buffer.from(register.key_id, 'base64')).toHaveLength(32);
    expect(register.key_id).toMatch(/^[A-Za-z0-9+/]+={0,2}$/);
    expect(register.attestation).toMatch(/^[A-Za-z0-9+/]+={0,2}$/);
    expect(s.attest_client_data_hash_hex).toBe(sha256(Buffer.from(s.register_challenge, 'utf8')).toString('hex'));
    // 第三步：{key_id, assertion, client_data, subscription: {transaction}}；client_data 的字节与设备端参照（device.ts）逐字节相同
    // （里面写着订阅凭据的摘要），签的是它的 SHA256
    const session = JSON.parse(s.session_body);
    expect(Object.keys(session).sort()).toEqual(['assertion', 'client_data', 'key_id', 'subscription']);
    expect(session.subscription).toEqual({ transaction: s.session_transaction_jws });
    const clientData = Buffer.from(session.client_data, 'base64');
    expect(clientData.toString('utf8')).toBe(s.session_client_data_utf8);
    expect(clientData.equals(sessionClientData(s.session_challenge, s.session_transaction_jws))).toBe(true);
    expect(JSON.parse(s.session_client_data_utf8).transaction_sha256).toBe(sha256Hex(s.session_transaction_jws));
    expect(s.assert_client_data_hash_hex).toBe(createHash('sha256').update(clientData).digest('hex'));
    // 日常调用：Bearer + application/json + 逐请求签名的两个头
    expect(s.keeper_authorization).toMatch(/^Bearer \S+$/);
    expect(s.keeper_content_type).toBe('application/json');
    expect(String(s.keeper_assertion_header_name).toLowerCase()).toBe(HEADER_ASSERTION);
    expect(String(s.keeper_timestamp_header_name).toLowerCase()).toBe(HEADER_TIMESTAMP);
    expect(s.keeper_assertion_header).toMatch(/^[A-Za-z0-9+/]+={0,2}$/);
    expect(parseTimestamp(s.keeper_timestamp_header)).toBeTypeOf('number');
    // App 签的那串字节 = 服务器拿同一次请求（方法、路径、请求体、票、时间戳头）重拼出来的那串，逐字节相同
    const token = (s.keeper_authorization as string).replace(/^Bearer /, '');
    const rebuilt = requestClientData('POST', KEEPER_PATH, Buffer.from(s.keeper_body, 'utf8'), token, s.keeper_timestamp_header);
    expect(rebuilt.toString('utf8')).toBe(s.keeper_client_data_utf8);
    expect(s.keeper_client_data_hash_hex).toBe(createHash('sha256').update(rebuilt).digest('hex'));
  });

  it('App 抓到的登记 / 换票请求体原样打进服务器：形状过关（只因为挑战和设备是假的才被拒）', async () => {
    await h.close();
    h = await makeHarness({}, { pki });
    const s = shake();
    const reg = await h.postJson('/v1/attest/register', s.register_body);
    expect(reg.status).toBe(400);
    expect(((await reg.json()) as any).error.code).toBe('challenge_invalid'); // 不是 invalid_request / invalid_json
    const ses = await h.postJson('/v1/session', s.session_body);
    expect(ses.status).toBe(403);
    expect(((await ses.json()) as any).error.code).toBe('device_unknown');
  });

  it('照 App 的字段名与两种 client_data 的写法走完真的三步，再带逐请求签名发 App 的抽取请求体', async () => {
    await h.close();
    h = await makeHarness({}, { pki });
    const s = shake();
    const dev = new FakeDevice(pki, TEST_APP_ID);
    expect((await h.register(dev)).status).toBe(201);

    // App 的 client_data 写法：把样本里的假挑战与假凭据的摘要换成真的，其余字节不动
    h.appStore.active(TEST_OTID);
    const transaction = h.txJws();
    const clientData = Buffer.from(
      (s.session_client_data_utf8 as string).replace(s.session_challenge, await h.challenge()).replace(sha256Hex(s.session_transaction_jws), sha256Hex(transaction)),
      'utf8',
    );
    const sessionBody = JSON.parse(s.session_body);
    const ses = await h.postJson('/v1/session', {
      ...sessionBody,
      key_id: dev.keyIdB64,
      assertion: dev.assert(clientData).toString('base64'),
      client_data: clientData.toString('base64'),
      subscription: { ...sessionBody.subscription, transaction },
    });
    expect(ses.status).toBe(200);
    const token = ((await ses.json()) as any).token as string;

    // 逐请求签名：照样本里 App 的那串 client_data 的写法，只换请求体摘要、票的摘要、时间戳三行
    const raw = body('extract-one.body.json').raw;
    const lines = (s.keeper_client_data_utf8 as string).split('\n');
    lines[3] = sha256Hex(raw);
    lines[4] = sha256Hex(token);
    lines[5] = String(h.clock.now);
    const assertion = dev.assert(Buffer.from(lines.join('\n'), 'utf8')).toString('base64');
    const res = await h.keeper(raw, token, { [s.keeper_assertion_header_name]: assertion, [s.keeper_timestamp_header_name]: String(h.clock.now) });
    expect(res.status).toBe(200);
  });
});
