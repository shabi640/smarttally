import { afterEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody, type Harness } from './helpers/harness.js';
import { FAKE_API_KEY, textMessage } from './helpers/fakeUpstream.js';
import { FakeDevice, makePki } from './helpers/device.js';
import { TEST_APP_ID, TEST_OTID } from './helpers/harness.js';

let h: Harness;
afterEach(async () => {
  await h.close();
});

// 每条测试都在请求和上游响应里埋一个独特的标记串，最后检查所有日志行里都找不到它。
const MARK_REQ = 'MARK-REQ-商户名-咖啡-7f3a9c';
const MARK_SYS = 'MARK-SYSTEM-静态规则-1b2c';
const MARK_TOOL = 'MARK-TOOL-SCHEMA-9d8e';
const MARK_RESP = 'MARK-RESP-答句-本月咖啡-5e6f';
const MARK_UPERR = 'MARK-UPSTREAM-ERROR-MESSAGE-4a4a';

const assertNoContentInLogs = () => {
  const all = h.logs.join('\n');
  for (const m of [MARK_REQ, MARK_SYS, MARK_TOOL, MARK_RESP, MARK_UPERR, FAKE_API_KEY, BYPASS]) {
    expect(all).not.toContain(m);
  }
};

describe('日志里不出现正文', () => {
  it('成功、上游报错、JSON 坏掉、字段不合法、流式——日志只有元数据', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const body = simpleBody('tools', {
      system: MARK_SYS,
      tools: [{ name: 'lookup', description: MARK_TOOL, input_schema: { type: 'object', properties: { q: { type: 'string', description: MARK_TOOL } } } }],
      messages: [{ role: 'user', content: MARK_REQ }],
    });

    h.upstream.enqueue({ kind: 'message', message: textMessage(MARK_RESP) });
    const ok = await h.keeper(body);
    expect(await ok.text()).toContain(MARK_RESP); // App 拿得到正文

    h.upstream.enqueue({ kind: 'http_error', status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: MARK_UPERR } } });
    const upErr = await h.keeper(body);
    expect(((await upErr.json()) as any).error.message).toBe(MARK_UPERR); // 回给 App，但不写日志

    await h.postJson('/v1/keeper/messages', `{"route":"extract","request":{"messages":[{"role":"user","content":"${MARK_REQ}"`, {
      authorization: `Bearer ${BYPASS}`,
    });
    await h.keeper({ ...body, [MARK_REQ]: 1 });
    await h.keeper(simpleBody('extract', { [MARK_REQ]: true }));

    h.upstream.enqueue({ kind: 'message', message: textMessage(MARK_RESP) });
    const streamed = await h.keeper({ ...body, request: { ...body.request, stream: true } });
    const joined = (await streamed.text())
      .split('\n')
      .filter((l) => l.startsWith('data: '))
      .map((l) => JSON.parse(l.slice(6)))
      .filter((e) => e.delta?.type === 'text_delta')
      .map((e) => e.delta.text)
      .join('');
    expect(joined).toBe(MARK_RESP);

    // 工具参数 JSON 解析失败：SDK 的错误原文里会带那段 JSON
    h.upstream.enqueue({ kind: 'stream_error', error: { type: 'api_error', message: MARK_UPERR } });
    await h.keeper(body);

    expect(h.logs.length).toBeGreaterThanOrEqual(7);
    assertNoContentInLogs();
    // 日志行的字段都在白名单里
    const allowed = new Set([
      't', 'level', 'kind', 'req_id', 'path', 'status', 'ms', 'dev', 'sub', 'auth', 'route', 'stream', 'code', 'upstream_status',
      'upstream_type', 'gate', 'counted_tokens', 'counted_original_tokens', 'est', 'in_tok', 'out_tok', 'cache_r', 'cache_w', 'compactions', 'stop', 'cost_usd', 'geo',
    ]);
    for (const line of h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request')) {
      for (const k of Object.keys(line)) expect(allowed.has(k)).toBe(true);
    }
  });

  it('设备号在日志里只出现 hash，不出现 key id 本身', async () => {
    const pki = makePki();
    h = await makeHarness({}, { pki });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    await h.register(dev);
    h.appStore.active(TEST_OTID);
    const transaction = h.txJws();
    const s = (await (await h.openSession(dev, transaction)).json()) as any;
    expect((await h.signedKeeper({ dev, otid: TEST_OTID, token: s.token }, simpleBody())).status).toBe(200);
    const all = h.logs.join('\n');
    expect(all).not.toContain(dev.keyIdB64);
    expect(all).not.toContain(dev.keyId.toString('hex'));
    expect(all).not.toContain(s.token);
    // 订阅凭据与原始交易号也不进日志
    expect(all).not.toContain(transaction);
    expect(all).not.toContain(transaction.split('.')[1]!);
    expect(all).not.toContain(TEST_OTID);
    const devs = new Set(h.logs.map((l) => JSON.parse(l).dev).filter(Boolean));
    expect(devs.size).toBe(1);
    expect([...devs][0]).toMatch(/^[0-9a-f]{12}$/);
  });
});

describe('HTTP 卫生', () => {
  it('/healthz', async () => {
    h = await makeHarness();
    const r = await h.request('/healthz');
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ status: 'ok', protocol: 1 });
  });

  it('不开 CORS：OPTIONS 预检与普通响应都不带 Access-Control-* 头', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const pre = await h.request('/v1/keeper/messages', {
      method: 'OPTIONS',
      headers: { origin: 'https://evil.example', 'access-control-request-method': 'POST' },
    });
    expect([...pre.headers.keys()].some((k) => k.startsWith('access-control-'))).toBe(false);
    const r = await h.keeper(simpleBody(), BYPASS, { origin: 'https://evil.example' });
    expect([...r.headers.keys()].some((k) => k.startsWith('access-control-'))).toBe(false);
  });

  it('JSON 以外的 Content-Type 一律 415', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    for (const ct of ['text/plain', 'application/x-www-form-urlencoded', 'multipart/form-data; boundary=x']) {
      const r = await h.request('/v1/keeper/messages', {
        method: 'POST',
        headers: { 'content-type': ct, authorization: `Bearer ${BYPASS}` },
        body: JSON.stringify(simpleBody()),
      });
      expect(r.status).toBe(415);
      expect(((await r.json()) as any).error.code).toBe('unsupported_media_type');
    }
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('请求体超过 MAX_BODY_BYTES → 413；坏 JSON → 400 invalid_json（不回显原文）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, MAX_BODY_BYTES: '2048' });
    const big = await h.keeper(simpleBody('extract', { messages: [{ role: 'user', content: 'x'.repeat(5000) }] }));
    expect(big.status).toBe(413);
    expect(((await big.json()) as any).error.code).toBe('payload_too_large');
    const broken = await h.postJson('/v1/keeper/messages', '{"route": "extract", SECRET-TEXT', { authorization: `Bearer ${BYPASS}` });
    expect(broken.status).toBe(400);
    const txt = await broken.text();
    expect(JSON.parse(txt).error.code).toBe('invalid_json');
    expect(txt).not.toContain('SECRET-TEXT');
  });

  it('未知路径 404 not_found；响应带 X-Request-Id 与 no-store', async () => {
    h = await makeHarness();
    const r = await h.request('/v1/whatever');
    expect(r.status).toBe(404);
    expect(((await r.json()) as any).error.code).toBe('not_found');
    expect(r.headers.get('x-request-id')).toMatch(/^req_/);
    expect(r.headers.get('cache-control')).toBe('no-store');
  });

  it('响应里不出现 API key', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.enqueue({ kind: 'http_error', status: 401, body: { type: 'error', error: { type: 'authentication_error', message: 'invalid' } } });
    const r = await h.keeper(simpleBody());
    const txt = await r.text();
    expect(txt).not.toContain(FAKE_API_KEY);
    expect([...r.headers.values()].join(' ')).not.toContain(FAKE_API_KEY);
  });
});
