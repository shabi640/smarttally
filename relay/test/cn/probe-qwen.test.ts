// 内地店面 + 通义千问 · U3：接口探针 `src/probe-qwen.ts`，用假千问上游跑通全程（**不碰真接口**，没有任何真 key）。
// 钉的东西：实发调用次数对得上（约 16 次）；输出只有字段级结论——搜不到假 key、也搜不到塞进假回答文字 / 思考 / 工具参数 / 错误 message 里的标记串；每行形状对；
// 没 key ⇒ exit 2、0 次调用；两种认证都 401 ⇒ exit 1、只发了 P0 的两次；只认 x-api-key 的上游 ⇒ 后面全走 x-api-key（且不带 Authorization）；探针只读 QWEN_* 与 CNY_PER_USD。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { runProbe } from '../../src/probe-qwen.js';
import { FAKE_QWEN_KEY, startFakeUpstream, type FakeUpstream, type Script } from '../helpers/fakeUpstream.js';
import { qwenEvents } from './qwen-helpers.js';

const FIXTURES = fileURLToPath(new URL('../review2/fixtures/', import.meta.url));
const MARKERS = ['SECRET_VERB_MARKER', 'SECRET_THINK_MARKER', 'SECRET_ARG_MARKER', 'SECRET_ERR_MARKER', 'SECRET_ANTHROPIC_KEY_MARKER'];

const open: FakeUpstream[] = [];
afterEach(async () => {
  for (const u of open.splice(0)) await u.close();
});
const fake = async (o: Parameters<typeof startFakeUpstream>[0] = { apiKey: FAKE_QWEN_KEY }) => {
  const u = await startFakeUpstream(o);
  open.push(u);
  return u;
};

/** 跑探针，返回 exit、全部输出行。 */
async function probe(up: FakeUpstream, argv: string[] = [], env: Record<string, string | undefined> = {}) {
  const lines: string[] = [];
  const code = await runProbe(argv, { QWEN_API_KEY: FAKE_QWEN_KEY, QWEN_BASE_URL: up.url, ...env }, (s) => lines.push(s));
  return { code, lines };
}
/** `<id>: key=value …` → 按 id 取的键值表。 */
const parse = (lines: string[]) => {
  const out: Record<string, Record<string, string>> = {};
  for (const l of lines) {
    const m = /^([a-z0-9_]+): (.*)$/.exec(l);
    if (!m) continue;
    out[m[1]!] = Object.fromEntries([...m[2]!.matchAll(/(\S+?)=(\S*)/g)].map((x) => [x[1]!, x[2]!]));
  }
  return out;
};

/** 全程的假回答（按调用先后排）：自己造「千问形状」的流，里面塞标记串，探针一个都不许打印。 */
function fullRun(): Script[] {
  const ev = (content: Array<Record<string, any>>, o: Parameters<typeof qwenEvents>[1] = {}): Script => ({ kind: 'events', events: qwenEvents(content, o) });
  const err = (status: number, body: unknown, headers?: Record<string, string>): Script => ({ kind: 'http_error', status, body, ...(headers ? { headers } : {}) });
  return [
    ev([{ type: 'text', text: 'hi' }]), // P0 bearer
    ev([{ type: 'text', text: 'hi' }]), // P0 x-api-key
    ev([{ type: 'text', text: JSON.stringify({ verb: 'SECRET_VERB_MARKER' }) }]), // P1
    ev([{ type: 'thinking', thinking: 'SECRET_THINK_MARKER' }, { type: 'text', text: '{"verb":"log"}' }]), // P2：思考块没有签名
    err(400, { type: 'error', error: { type: 'invalid_request_error', message: 'SECRET_ERR_MARKER budget' } }), // P3 不收
    ev([{ type: 'text', text: '{"verb":"log"}' }]), // P4
    ev([{ type: 'tool_use', id: 'toolu_p5', name: 'get_spending', input: { range: 'SECRET_ARG_MARKER' } }], { stopReason: 'tool_use' }), // P5
    err(400, { code: 'InvalidParameter', message: 'SECRET_ERR_MARKER required' }), // P6 思考开：不收
    ev([{ type: 'tool_use', id: 'toolu_p6', name: 'show_receipts', input: { limit: 3 } }], { stopReason: 'tool_use' }), // P6 思考关：收
    ev([{ type: 'text', text: '{"verb":"log"}' }], { usage: { cache_creation_input_tokens: 1500, cache_read_input_tokens: 0 } }), // P7 第一次
    ev([{ type: 'text', text: '{"verb":"log"}' }], { usage: { cache_creation_input_tokens: 0, cache_read_input_tokens: 1500 } }), // P7 第二次
    ev([{ type: 'text', text: '{"verb":"log"}' }]), // P8
    ev([{ type: 'text', text: '{"verb":"lo' }], { stopReason: 'max_tokens' }), // P9：JSON 被截断
    err(404, { code: 'ModelNotFound', message: 'SECRET_ERR_MARKER model', request_id: 'abc' }, { 'x-request-id': 'req-abc' }), // P10
    ev([{ type: 'text', text: '{"verb":"log"}' }]), // P12（P11 是计数接口，不走这个队列）
  ];
}

const expectClean = (lines: string[]) => {
  const all = lines.join('\n');
  expect(all).not.toContain(FAKE_QWEN_KEY);
  for (const m of MARKERS) expect(all, m).not.toContain(m);
  for (const l of lines) expect(l, l).toMatch(/^[a-z0-9_]+: /);
};

describe('探针：假千问上游上跑全程', () => {
  it('不带 fixture：16 次调用（15 次消息 + 1 次计数）、每项一行、exit 0；输出里没有 key、没有回答 / 思考 / 工具参数 / 错误 message 的原文', async () => {
    const up = await fake();
    up.enqueue(...fullRun());
    const { code, lines } = await probe(up, [], { ANTHROPIC_API_KEY: 'SECRET_ANTHROPIC_KEY_MARKER', QWEN_EXTRACT_MAX_TOKENS: '8000' });
    expect(code).toBe(0);
    expectClean(lines);
    expect(lines.map((l) => l.split(':')[0])).toEqual([
      'auth', 'extract_basic', 'thinking_enabled_no_budget', 'thinking_budget', 'effort', 'tools_with_thinking', 'tool_choice_any',
      'cache_block', 'cache_top_level', 'json_truncation', 'error_shape', 'count_tokens', 'history_thinking_block', 'summary',
    ]);
    // 实发次数：上游那头量的
    expect(up.calls).toHaveLength(16);
    expect(up.messageCalls()).toHaveLength(15);
    expect(up.countCalls()).toHaveLength(1);
    const r = parse(lines);
    expect(r.summary).toMatchObject({ calls: '16' });
    expect(Number(r.summary!.ms)).toBeGreaterThanOrEqual(0);
    // 逐项的字段级结论
    expect(r.auth).toEqual({ bearer: '200', x_api_key: '200', ok: 'true', use: 'bearer' });
    expect(r.extract_basic).toMatchObject({
      status: '200', stop_reason: 'end_turn', json_parse: 'true', start_usage_keys: 'input_tokens,output_tokens', fixture: 'none',
    });
    expect(r.extract_basic!.final_usage_keys).toContain('cache_read_input_tokens');
    expect(r.extract_basic!.events).toContain('message_start');
    expect(r.extract_basic!.deltas).toBe('text_delta');
    expect(r.thinking_enabled_no_budget).toMatchObject({ accepted: 'true', thinking_blocks: '1', signature: 'absent', thinking_chars: String('SECRET_THINK_MARKER'.length) });
    expect(r.thinking_enabled_no_budget!.deltas).toContain('thinking_delta');
    expect(r.thinking_budget).toMatchObject({ status: '400', accepted: 'false', code: 'invalid_request_error' });
    expect(r.effort).toMatchObject({ status: '200', accepted: 'true' });
    expect(r.tools_with_thinking).toMatchObject({ status: '200', stop_reason: 'tool_use', tool_use_count: '1', tool_names_known: 'true', input_is_object: 'true', fixture: 'none' });
    expect(r.tool_choice_any).toMatchObject({ thinking_on_status: '400', thinking_on_accepted: 'false', thinking_on_code: 'InvalidParameter', thinking_off_status: '200', thinking_off_accepted: 'true' });
    expect(r.cache_block).toMatchObject({ first_cache_creation: '1500', first_cache_read: '0', second_cache_creation: '0', second_cache_read: '1500' });
    expect(r.cache_top_level).toMatchObject({ accepted: 'true' });
    expect(r.json_truncation).toMatchObject({ stop_reason: 'max_tokens', json_parse: 'false' });
    expect(r.error_shape).toMatchObject({ status: '404', body_keys: 'code,message,request_id', error_keys: 'n/a', code: 'ModelNotFound', retry_after_header: 'false', request_id_header: 'true' });
    expect(r.count_tokens).toMatchObject({ status: '200', ok: 'true' });
    expect(r.history_thinking_block).toMatchObject({ accepted: 'true' });

    // 发出去的参数：都从 buildQwenParams 出，再改一两个键
    const m: any[] = up.messageCalls().map((c) => c.body);
    expect(m[0]).toMatchObject({ model: 'qwen3.8-flash', max_tokens: 16, thinking: { type: 'disabled' } }); // P0
    expect(m[2]).toMatchObject({ model: 'qwen3.8-flash', max_tokens: 8000, thinking: { type: 'disabled' } }); // P1
    expect(m[2].output_config.format.type).toBe('json_schema');
    expect(m[3].thinking).toEqual({ type: 'enabled' }); // P2
    expect(m[4].thinking).toEqual({ type: 'enabled', budget_tokens: 1024 }); // P3
    expect(m[5].output_config).toMatchObject({ effort: 'low' }); // P4
    expect(m[6]).toMatchObject({ thinking: { type: 'enabled' }, max_tokens: 12000 }); // P5
    expect(m[6].tools.map((t: any) => t.name)).toEqual(['get_spending', 'show_receipts']);
    expect(m[7]).toMatchObject({ tool_choice: { type: 'any' }, thinking: { type: 'enabled' } }); // P6
    expect(m[8]).toMatchObject({ tool_choice: { type: 'any' }, thinking: { type: 'disabled' } });
    expect(m[9].system.at(-1).cache_control).toEqual({ type: 'ephemeral' }); // P7：块级断点
    expect(m[9]).toEqual(m[10]); // 同一个请求连发两次
    expect(m[11]).toMatchObject({ cache_control: { type: 'ephemeral' } }); // P8：顶层
    expect(m[12].max_tokens).toBe(32); // P9
    expect(m[13].model).toBe('qwen-probe-no-such-model'); // P10
    expect(up.countCalls()[0]!.path).toBe('/v1/messages/count_tokens'); // P11
    expect(m[14].messages[1].content[0]).toEqual({ type: 'thinking', thinking: '先想一想。' }); // P12：没有 signature
    // 认证：P0 两种写法；之后走 Bearer
    expect(up.calls[0]!.headers['authorization']).toBe(`Bearer ${FAKE_QWEN_KEY}`);
    expect(up.calls[0]!.headers['x-api-key']).toBeUndefined();
    expect(up.calls[1]!.headers['x-api-key']).toBe(FAKE_QWEN_KEY);
    expect(up.calls[1]!.headers['authorization']).toBeUndefined();
    for (const c of up.calls.slice(2)) expect(c.headers['authorization']).toBe(`Bearer ${FAKE_QWEN_KEY}`);
    // 只读 QWEN_* 与 CNY_PER_USD：环境里别的 key 一个字没发出去
    expect(JSON.stringify(up.calls.map((c) => [c.headers, c.raw]))).not.toContain('SECRET_ANTHROPIC_KEY_MARKER');
    // 不带任何 beta 头
    for (const c of up.calls) expect(c.headers['anthropic-beta']).toBeUndefined();
  });

  it('--fixture（tools-round1 样本）：P5 用样本的 system + 40 个工具 + messages，P1 用同目录 extract-one 的 system / 输出结构 / messages；输出写 fixture=tools_round1 / extract_one', async () => {
    const up = await fake();
    const tools = JSON.parse(readFileSync(`${FIXTURES}tools-round1.body.json`, 'utf8')).request;
    const extract = JSON.parse(readFileSync(`${FIXTURES}extract-one.body.json`, 'utf8')).request;
    const { code, lines } = await probe(up, ['--fixture', `${FIXTURES}tools-round1.body.json`]);
    expect(code).toBe(0);
    expectClean(lines);
    expect(up.calls).toHaveLength(16);
    const m: any[] = up.messageCalls().map((c) => c.body);
    expect(m[2].system).toEqual(extract.system);
    expect(m[2].messages).toEqual(extract.messages);
    expect(m[2].output_config).toEqual({ format: extract.output_config.format });
    expect(m[6].system).toEqual(tools.system);
    expect(m[6].tools).toEqual(tools.tools);
    expect(m[6].tools.length).toBeGreaterThanOrEqual(40);
    expect(m[6].messages).toEqual(tools.messages);
    expect(m[6].thinking).toEqual({ type: 'enabled' });
    expect(m[9].system).toEqual(extract.system); // P7：fixture 的 system 本来就带块级断点
    const r = parse(lines);
    expect(r.extract_basic).toMatchObject({ fixture: 'extract_one' });
    expect(r.tools_with_thinking).toMatchObject({ fixture: 'tools_round1', tool_use_count: '0', tool_names_known: 'n/a' });
    expect(r.cache_block).toMatchObject({ fixture: 'extract_one' });
  });

  it('上游只认 x-api-key：P0 报 bearer=401 x_api_key=200，后面全走 x-api-key（且不带 Authorization 头）；总次数仍是 16', async () => {
    const up = await fake({ apiKey: FAKE_QWEN_KEY, authMode: 'x-api-key' });
    const { code, lines } = await probe(up);
    expect(code).toBe(0);
    expectClean(lines);
    expect(parse(lines).auth).toEqual({ bearer: '401', x_api_key: '200', ok: 'true', use: 'x_api_key' });
    expect(up.calls).toHaveLength(16);
    expect(up.calls[0]!.headers['authorization']).toBe(`Bearer ${FAKE_QWEN_KEY}`);
    for (const c of up.calls.slice(1)) {
      expect(c.headers['x-api-key']).toBe(FAKE_QWEN_KEY);
      expect(c.headers['authorization']).toBeUndefined();
    }
    expect(parse(lines).count_tokens).toMatchObject({ status: '200' });
  });

  it('上游只认 Bearer：P0 报 bearer=200 x_api_key=401，后面走 Bearer', async () => {
    const up = await fake({ apiKey: FAKE_QWEN_KEY, authMode: 'bearer' });
    const { code, lines } = await probe(up);
    expect(code).toBe(0);
    expect(parse(lines).auth).toEqual({ bearer: '200', x_api_key: '401', ok: 'true', use: 'bearer' });
    expect(up.calls).toHaveLength(16);
  });
});

describe('探针：不该发请求的情形', () => {
  it('没设 QWEN_API_KEY（或只有空白）⇒ 打印一句用法、exit 2、0 次调用', async () => {
    const up = await fake();
    for (const key of [undefined, '', '   ']) {
      const lines: string[] = [];
      const code = await runProbe([], { QWEN_BASE_URL: up.url, ...(key === undefined ? {} : { QWEN_API_KEY: key }) }, (s) => lines.push(s));
      expect(code).toBe(2);
      expect(lines).toHaveLength(1);
      expect(lines[0]).toMatch(/^usage: /);
      expectClean(lines);
    }
    expect(up.calls).toHaveLength(0);
  });

  it('两种认证都 401（key 不对）⇒ exit 1、只发了 P0 的两次、后面一项都没跑；输出里没有 key', async () => {
    const up = await fake();
    const { code, lines } = await probe(up, [], { QWEN_API_KEY: 'a-wrong-fake-key-NOT-REAL-9999' });
    expect(code).toBe(1);
    expect(up.calls).toHaveLength(2);
    expect(parse(lines).auth).toEqual({ bearer: '401', x_api_key: '401', ok: 'false', use: 'none' });
    expect(lines.map((l) => l.split(':')[0])).toEqual(['auth', 'summary']);
    expect(parse(lines).summary).toMatchObject({ calls: '2' });
    expect(lines.join('\n')).not.toContain('a-wrong-fake-key');
  });

  it('配置不合格（QWEN_BASE_URL 不是 http / https）⇒ exit 2、0 次调用，只报有几处问题，不回显值', async () => {
    const up = await fake();
    const { code, lines } = await probe(up, [], { QWEN_BASE_URL: 'ftp://example.invalid' });
    expect(code).toBe(2);
    expect(up.calls).toHaveLength(0);
    expect(lines).toHaveLength(1);
    expect(lines[0]).toMatch(/^config_error: problems=1 /);
    expect(lines.join('\n')).not.toContain('example.invalid');
  });

  it('--fixture 指到读不了的文件 ⇒ exit 2、0 次调用', async () => {
    const up = await fake();
    const { code, lines } = await probe(up, ['--fixture', '/nonexistent/probe-fixture.json']);
    expect(code).toBe(2);
    expect(up.calls).toHaveLength(0);
    expect(lines[0]).toMatch(/^fixture: ok=false /);
  });
});
