// 内地店面 + 通义千问 · U2：千问上游（设计稿 B2）。千问路的参数、回包、流式、内容审查拦截、错误码映射。
// 上游是测试里现造的假千问（独立的假 key；helpers/harness.ts 的 `qwenUpstream`），形状照 DESIGN.md A3 手写；不连外网、没有真 key。
// 用开发旁路（DEV_BYPASS_UPSTREAM=qwen）驱动：这里不关心订阅，记账 / 限额的测试在 qwen-accounting.test.ts。

import { afterEach, describe, expect, it } from 'vitest';
import { loadConfig } from '../../src/config.js';
import { sanitizeKeeperBody } from '../../src/keeper/sanitize.js';
import { buildQwenParams } from '../../src/keeper/upstream-qwen.js';
import { utcDay } from '../../src/limits.js';
import { FAKE_API_KEY, FAKE_QWEN_KEY } from '../helpers/fakeUpstream.js';
import { BYPASS, makeHarness, type Harness } from '../helpers/harness.js';
import { EXTRACT_FORMAT, SYSTEM_BLOCKS, TOOL_DEF, extractBody, keeperLines, parseSse, qwenEvents, reassemble, toolsBody } from './qwen-helpers.js';

let h: Harness;
const open: Harness[] = [];
afterEach(async () => {
  for (const x of open.splice(0)) await x.close();
});
const start = async (env: Record<string, string> = {}) => {
  h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen', QWEN_ENABLED: 'true', ...env });
  open.push(h);
  return h;
};
const qwen = () => h.qwenUpstream!;
const json = async (r: Response) => (await r.json()) as any;
const day = () => utcDay(h.clock.now);

const TOOL_USE_A = { type: 'tool_use', id: 'toolu_a', name: 'get_spending', input: { range: 'month' } };
const TOOL_USE_B = { type: 'tool_use', id: 'toolu_b', name: 'get_spending', input: { range: 'week' } };

describe('参数：到达千问假上游的请求', () => {
  it('抽取路线（有输出结构）：键集合精确；钉死的是千问的值；没有 inference_geo / betas / context_management / 顶层 cache_control / effort；块级缓存断点原样', async () => {
    await start();
    const res = await h.keeper(extractBody());
    expect(res.status).toBe(200);
    const [call] = qwen().messageCalls();
    expect(call).toBeDefined();
    expect(call!.path).toBe('/v1/messages');
    expect(Object.keys(call!.body).sort()).toEqual(['max_tokens', 'messages', 'model', 'output_config', 'stream', 'system', 'thinking']);
    expect(call!.body.model).toBe('qwen3.8-flash');
    expect(call!.body.max_tokens).toBe(8000);
    expect(call!.body.thinking).toEqual({ type: 'disabled' }); // 抽取默认关思考
    expect(call!.body.output_config).toEqual({ format: EXTRACT_FORMAT }); // 只有 format，没有 effort
    expect(call!.body.system).toEqual(SYSTEM_BLOCKS);
    expect(call!.body.messages).toEqual([{ role: 'user', content: '电费 120' }]);
    expect(call!.body.stream).toBe(true);
    // 请求头：千问的假 key（SDK 1.8.0 把 apiKey 放在 `Authorization: Bearer`，不是 x-api-key——Anthropic 那一路同样；假上游两种都认）、没有 anthropic-beta
    expect(call!.headers['authorization']).toBe(`Bearer ${FAKE_QWEN_KEY}`);
    expect(JSON.stringify(call!.headers)).not.toContain(FAKE_API_KEY);
    expect(call!.headers['anthropic-beta']).toBeUndefined();
    // Anthropic 假上游这期间一次都没被调到；千问假上游的计数接口也是 0 次
    expect(h.upstream.calls).toHaveLength(0);
    expect(qwen().countCalls()).toHaveLength(0);
  });

  it('抽取路线（没有输出结构）：没有 output_config 这一键', async () => {
    await start();
    expect((await h.keeper(extractBody({ format: false }))).status).toBe(200);
    const [call] = qwen().messageCalls();
    expect(Object.keys(call!.body).sort()).toEqual(['max_tokens', 'messages', 'model', 'stream', 'system', 'thinking']);
  });

  it('工具路线：thinking {type:enabled}（没设预算就不带 budget_tokens）、max_tokens 12000、tools / tool_choice / system 原样；也没有 compaction beta 头', async () => {
    await start();
    expect((await h.keeper(toolsBody())).status).toBe(200);
    const [call] = qwen().messageCalls();
    expect(Object.keys(call!.body).sort()).toEqual(['max_tokens', 'messages', 'model', 'stream', 'system', 'thinking', 'tool_choice', 'tools']);
    expect(call!.body.thinking).toEqual({ type: 'enabled' });
    expect(call!.body.max_tokens).toBe(12000);
    expect(call!.body.tools).toEqual([TOOL_DEF]);
    expect(call!.body.tool_choice).toEqual({ type: 'auto' });
    expect(call!.body.system).toBe('静态规则');
    expect(call!.headers['anthropic-beta']).toBeUndefined();
    expect(call!.body).not.toHaveProperty('context_management');
    expect(call!.body).not.toHaveProperty('cache_control');
    expect(h.upstream.calls).toHaveLength(0);
  });

  it('设了 QWEN_TOOLS_THINKING_BUDGET ⇒ 工具路线带 budget_tokens；抽取路线开着思考时不带（预算只给工具路线）；关着思考就是 disabled', async () => {
    await start({ QWEN_TOOLS_THINKING_BUDGET: '2048', QWEN_EXTRACT_THINKING: 'enabled' });
    await h.keeper(toolsBody());
    await h.keeper(extractBody());
    const [tools, extract] = qwen().messageCalls();
    expect(tools!.body.thinking).toEqual({ type: 'enabled', budget_tokens: 2048 });
    expect(extract!.body.thinking).toEqual({ type: 'enabled' });
    await start({ QWEN_TOOLS_THINKING: 'disabled', QWEN_TOOLS_MAX_TOKENS: '5000', QWEN_EXTRACT_MAX_TOKENS: '3000', QWEN_MODEL: 'qwen-test-model' });
    await h.keeper(toolsBody());
    await h.keeper(extractBody());
    const [t2, e2] = qwen().messageCalls();
    expect(t2!.body).toMatchObject({ thinking: { type: 'disabled' }, max_tokens: 5000, model: 'qwen-test-model' });
    expect(e2!.body).toMatchObject({ max_tokens: 3000, model: 'qwen-test-model' });
  });

  it('buildQwenParams 只吃千问那一节配置与请求：不用整套配置就能出参数', () => {
    const cfg = loadConfig({
      ANTHROPIC_API_KEY: FAKE_API_KEY,
      APP_ID: 'ABCDE12345.com.example.relaytest',
      SESSION_SECRET: 's'.repeat(40),
      QWEN_ENABLED: 'true',
      QWEN_API_KEY: FAKE_QWEN_KEY,
      CNY_PER_USD: '7',
    });
    const params = buildQwenParams(cfg.qwen, sanitizeKeeperBody(toolsBody()));
    expect(Object.keys(params).sort()).toEqual(['max_tokens', 'messages', 'model', 'system', 'thinking', 'tool_choice', 'tools']);
  });

  it('App 带的被钉死的字段照旧被剥掉（X-Relay-Stripped），不会转给千问', async () => {
    await start();
    const body = toolsBody();
    const res = await h.keeper({ ...body, request: { ...body.request, model: 'evil', max_tokens: 999999, thinking: { type: 'disabled' }, cache_control: { type: 'ephemeral' } } });
    expect(res.status).toBe(200);
    expect(res.headers.get('x-relay-stripped')).toBe('model,max_tokens,thinking,cache_control');
    const [call] = qwen().messageCalls();
    expect(call!.body).toMatchObject({ model: 'qwen3.8-flash', max_tokens: 12000, thinking: { type: 'enabled' } });
    expect(call!.body).not.toHaveProperty('cache_control');
  });
});

describe('回包：剥掉 thinking、其余原样', () => {
  const answer = [
    { type: 'thinking', thinking: '先查一下这个月的花费。' },
    { type: 'text', text: '好的，我来查。' },
    TOOL_USE_A,
  ];

  it('带 thinking（无签名）+ text + tool_use 的回答 ⇒ App 收到的没有 thinking 块；usage / stop_reason 原样；没有 parsed_output；缓存字段（在 message_delta 里）也在', async () => {
    await start();
    qwen().enqueue({ kind: 'events', events: qwenEvents(answer, { stopReason: 'tool_use', usage: { input_tokens: 800, cache_read_input_tokens: 300, output_tokens: 90 } }) });
    const res = await h.keeper(toolsBody());
    expect(res.status).toBe(200);
    const got = await json(res);
    expect(got.content).toEqual([{ type: 'text', text: '好的，我来查。' }, TOOL_USE_A]);
    expect(got.stop_reason).toBe('tool_use');
    expect(got.stop_sequence).toBeNull();
    expect(got.stop_details).toBeNull();
    expect(got.model).toBe('qwen3.8-flash');
    expect(got.usage).toMatchObject({ input_tokens: 800, cache_creation_input_tokens: 0, cache_read_input_tokens: 300, output_tokens: 90 });
    expect(got).not.toHaveProperty('parsed_output');
    expect(JSON.stringify(got)).not.toContain('thinking');
  });

  it('带输出结构的抽取回答也不带 parsed_output；redacted_thinking 同样剥掉', async () => {
    await start();
    qwen().enqueue({
      kind: 'events',
      events: qwenEvents([{ type: 'redacted_thinking', data: 'xx' }, { type: 'text', text: JSON.stringify({ verb: 'log' }) }]),
    });
    const got = await json(await h.keeper(extractBody()));
    expect(got.content).toEqual([{ type: 'text', text: '{"verb":"log"}' }]);
    expect(got).not.toHaveProperty('parsed_output');
  });

  it('把剥过的回答原样接进历史再发一轮 ⇒ 200 并到达千问（不会撞 sanitize 的「thinking 要 signature」）', async () => {
    await start();
    qwen().enqueue({ kind: 'events', events: qwenEvents(answer, { stopReason: 'tool_use' }) });
    const first = await json(await h.keeper(toolsBody()));
    const history = [
      { role: 'user', content: '这个月花了多少' },
      { role: 'assistant', content: first.content },
      { role: 'user', content: [{ type: 'tool_result', tool_use_id: 'toolu_a', content: '{"total":"120"}' }] },
    ];
    qwen().enqueue({ kind: 'events', events: qwenEvents([{ type: 'text', text: '一共 120。' }]) });
    const second = await h.keeper(toolsBody({ messages: history }));
    expect(second.status).toBe(200);
    expect((await json(second)).content).toEqual([{ type: 'text', text: '一共 120。' }]);
    expect(qwen().messageCalls()).toHaveLength(2);
    expect(qwen().messageCalls()[1]!.body.messages).toEqual(history);
    expect(h.upstream.calls).toHaveLength(0);
    // 对照：要是原样把带无签名 thinking 的 content 接进去，sanitize 会 400——这就是要剥的原因
    const raw = [{ role: 'user', content: '问' }, { role: 'assistant', content: [{ type: 'thinking', thinking: 'x' }, { type: 'text', text: 'y' }] }, { role: 'user', content: '再问' }];
    expect((await h.keeper(toolsBody({ messages: raw }))).status).toBe(400);
  });

  it('并行两个 tool_use 原样回（顺序、id、input 不变）；stop_reason 原样；max_tokens 这类停因也原样', async () => {
    await start();
    qwen().enqueue({ kind: 'events', events: qwenEvents([TOOL_USE_A, TOOL_USE_B], { stopReason: 'tool_use' }) });
    const got = await json(await h.keeper(toolsBody()));
    expect(got.content).toEqual([TOOL_USE_A, TOOL_USE_B]);
    expect(got.stop_reason).toBe('tool_use');
    qwen().enqueue({ kind: 'events', events: qwenEvents([{ type: 'text', text: '半句话' }], { stopReason: 'max_tokens' }) });
    expect((await json(await h.keeper(toolsBody()))).stop_reason).toBe('max_tokens');
    qwen().enqueue({ kind: 'events', events: qwenEvents([{ type: 'text', text: 'x' }], { stopReason: 'some_future_reason' }) });
    expect((await json(await h.keeper(toolsBody()))).stop_reason).toBe('some_future_reason'); // 认不得的停因原样回，App 落 .other = 截断
  });

  it('日志：upstream=qwen、geo=cn-beijing（常量）、没有 inference_geo_mismatch；用量与花费照记', async () => {
    await start();
    qwen().enqueue({ kind: 'events', events: qwenEvents([{ type: 'text', text: '好' }], { usage: { input_tokens: 1000, output_tokens: 100 } }) });
    await h.keeper(toolsBody());
    const [line] = keeperLines(h);
    expect(line).toMatchObject({ status: 200, route: 'tools', upstream: 'qwen', geo: 'cn-beijing', in_tok: 1000, out_tok: 100, stop: 'end_turn' });
    expect(h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === 'inference_geo_mismatch')).toHaveLength(0);
  });
});

describe('流式：合成的 SSE', () => {
  it('stream:true ⇒ 先收整条、剥掉 thinking，再合成标准事件序列：start / delta / stop 逐个对；并能被 SDK 重新拼回同一条 message', async () => {
    await start();
    const events = qwenEvents(
      [{ type: 'thinking', thinking: '想一想' }, { type: 'text', text: '好的，我来查。' }, TOOL_USE_A],
      { stopReason: 'tool_use', usage: { input_tokens: 800, cache_read_input_tokens: 300, output_tokens: 90 } },
    );
    qwen().enqueue({ kind: 'events', events }, { kind: 'events', events });
    const res = await h.keeper(toolsBody({ stream: true }));
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toContain('text/event-stream');
    const text = await res.text();
    const sse = parseSse(text);
    expect(sse.map((e) => e.event)).toEqual([
      'message_start',
      'content_block_start', 'content_block_delta', 'content_block_stop', // text
      'content_block_start', 'content_block_delta', 'content_block_stop', // tool_use
      'message_delta',
      'message_stop',
    ]);
    for (const e of sse) expect(e.data.type).toBe(e.event);
    const [start0, textStart, textDelta, textStop, toolStart, toolDelta, toolStop, msgDelta] = sse.map((e) => e.data);
    expect(start0.message).toMatchObject({ role: 'assistant', content: [], stop_reason: null, model: 'qwen3.8-flash' });
    expect(start0.message.usage.output_tokens).toBe(0);
    expect(textStart).toEqual({ type: 'content_block_start', index: 0, content_block: { type: 'text', text: '' } });
    expect(textDelta).toEqual({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: '好的，我来查。' } }); // 全文一个 delta
    expect(textStop).toEqual({ type: 'content_block_stop', index: 0 });
    expect(toolStart).toEqual({ type: 'content_block_start', index: 1, content_block: { type: 'tool_use', id: 'toolu_a', name: 'get_spending', input: {} } });
    expect(toolDelta.delta.type).toBe('input_json_delta');
    expect(JSON.parse(toolDelta.delta.partial_json)).toEqual({ range: 'month' });
    expect(toolStop).toEqual({ type: 'content_block_stop', index: 1 });
    expect(msgDelta.delta).toMatchObject({ stop_reason: 'tool_use', stop_sequence: null });
    expect(msgDelta.usage).toMatchObject({ input_tokens: 800, cache_read_input_tokens: 300, output_tokens: 90 });
    expect(text).not.toContain('thinking');
    // 重新拼回来：与非流式回的同一条 message 逐值相同
    const nonStream = await json(await h.keeper(toolsBody()));
    expect(await reassemble(text)).toEqual({ ...nonStream, id: expect.any(String) });
    expect((await reassemble(text)).id).toBe(nonStream.id);
  });

  it('认不得的块类型：只发 start（带整块）+ stop；空 text 块没有 delta', async () => {
    await start();
    const weird = { type: 'mystery_block', payload: { a: 1 } };
    qwen().enqueue({ kind: 'events', events: qwenEvents([weird, { type: 'text', text: '' }]) });
    const sse = parseSse(await (await h.keeper(toolsBody({ stream: true }))).text());
    expect(sse.map((e) => e.event)).toEqual(['message_start', 'content_block_start', 'content_block_stop', 'content_block_start', 'content_block_stop', 'message_delta', 'message_stop']);
    expect(sse[1]!.data.content_block).toEqual(weird);
  });

  it('流式请求遇到上游错误（回包之前）⇒ 照常回 JSON 错误和状态码，不是 SSE；日志里记了这次请求', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 429, body: { code: 'Throttling.RateQuota', message: 'x' } });
    const res = await h.keeper(toolsBody({ stream: true }));
    expect(res.status).toBe(503);
    expect(res.headers.get('content-type')).toContain('application/json');
    expect((await json(res)).error.code).toBe('upstream_rate_limited');
    expect(keeperLines(h)[0]).toMatchObject({ status: 503, code: 'upstream_rate_limited', upstream: 'qwen' });
  });
});

describe('内容审查拦截：回 200 合成拒答', () => {
  const REFUSAL = {
    type: 'message',
    role: 'assistant',
    model: 'qwen3.8-flash',
    content: [],
    stop_reason: 'refusal',
    stop_sequence: null,
    stop_details: { type: 'refusal', category: 'content_inspection', explanation: null },
    usage: { input_tokens: 0, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 0 },
  };
  const dashscope = { code: 'DataInspectionFailed', message: 'Input data may contain inappropriate content.' };
  const anthropicStyle = { type: 'error', error: { type: 'data_inspection_failed', message: 'Input data may contain inappropriate content.' } };

  const expectRefusal = async (res: Response) => {
    expect(res.status).toBe(200);
    const got = await json(res);
    expect(got).toEqual({ ...REFUSAL, id: expect.stringMatching(/^msg_relay_[A-Za-z0-9_-]+$/) });
    const line = keeperLines(h).at(-1)!;
    expect(line).toMatchObject({ status: 200, code: 'upstream_content_blocked', stop: 'refusal', upstream: 'qwen' });
    return got;
  };
  /** 这一天这台旁路设备的记账：次数记了一次（「记一次请求」在转发之前），token 与花费是 0 = 没记账。 */
  const expectNotCharged = () => {
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(0);
    expect(h.store.getDeviceUsage('dev-bypass', day()).tokens).toBe(0);
  };

  it('HTTP 400 · DashScope 式错误体 ⇒ 200 合成拒答（不是 upstream_invalid_request）；不记账', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 400, body: dashscope });
    await expectRefusal(await h.keeper(toolsBody()));
    expect(keeperLines(h).at(-1)).toMatchObject({ upstream_status: 400, upstream_type: 'DataInspectionFailed' });
    expectNotCharged();
  });

  it('HTTP 400 · Anthropic 式错误体 ⇒ 同上', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 400, body: anthropicStyle });
    await expectRefusal(await h.keeper(extractBody()));
    expect(keeperLines(h).at(-1)).toMatchObject({ upstream_type: 'data_inspection_failed' });
    expectNotCharged();
  });

  it('错误码不在常见位置，但错误文字里有 inappropriate content ⇒ 也认（任何状态码）', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 422, body: { error: { message: 'Output data may contain inappropriate content.' } } });
    await expectRefusal(await h.keeper(toolsBody()));
    expectNotCharged();
  });

  it('流里第一个事件就是 error（两种形状）⇒ 200 合成拒答；不记账（没收到 message_start）', async () => {
    await start();
    qwen().enqueue({ kind: 'first_event_error', body: dashscope }, { kind: 'first_event_error', body: anthropicStyle });
    await expectRefusal(await h.keeper(toolsBody()));
    await expectRefusal(await h.keeper(toolsBody()));
    expectNotCharged();
  });

  it('message_start 之后才来 error 事件 ⇒ 200 合成拒答；上游已经干了活，按现有中止补记那一档记（est:true）', async () => {
    await start();
    qwen().enqueue({ kind: 'late_error', body: dashscope });
    await expectRefusal(await h.keeper(toolsBody()));
    const line = keeperLines(h).at(-1)!;
    expect(line.est).toBe(true);
    expect(line.in_tok).toBe(120); // fakeUpstream 的 message_start 里的输入
    expect(h.store.getGlobalCostMicroUsd(day())).toBeGreaterThan(0);
    expect(h.store.getDeviceUsage('dev-bypass', day()).tokens).toBeGreaterThanOrEqual(120);
  });

  it('stream:true 时拒答也是合成的 SSE：message_start → message_delta（refusal）→ message_stop；能被 SDK 拼回同一条拒答', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 400, body: dashscope });
    const res = await h.keeper(toolsBody({ stream: true }));
    expect(res.status).toBe(200);
    const text = await res.text();
    const sse = parseSse(text);
    expect(sse.map((e) => e.event)).toEqual(['message_start', 'message_delta', 'message_stop']);
    expect(sse[1]!.data.delta).toEqual({ stop_reason: 'refusal', stop_sequence: null, stop_details: REFUSAL.stop_details });
    const back = await reassemble(text);
    expect(back).toMatchObject({ role: 'assistant', content: [], stop_reason: 'refusal', stop_details: REFUSAL.stop_details, usage: REFUSAL.usage });
    expect(keeperLines(h).at(-1)).toMatchObject({ code: 'upstream_content_blocked', stop: 'refusal' });
  });

  it('日志里没有上游错误原文（审查拦截的 message 不进日志）', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 400, body: { ...dashscope, message: '含有 SECRET-MARKER 的原文 inappropriate content' } });
    await h.keeper(toolsBody());
    expect(h.logs.join('\n')).not.toContain('SECRET-MARKER');
  });
});

describe('错误码映射', () => {
  type Case = { name: string; status: number; body: unknown; headers?: Record<string, string>; code: string; httpStatus: number; retryAfter?: number; upstreamType?: string };
  const cases: Case[] = [
    { name: '401 InvalidApiKey', status: 401, body: { code: 'InvalidApiKey', message: 'Invalid API-key provided.' }, code: 'relay_misconfigured', httpStatus: 502, upstreamType: 'InvalidApiKey' },
    { name: '403 Arrearage（欠费）', status: 403, body: { code: 'Arrearage', message: 'Access denied, please make sure your account is in good standing.' }, code: 'relay_misconfigured', httpStatus: 502, upstreamType: 'Arrearage' },
    { name: '403 AllocationQuota.FreeTierOnly', status: 403, body: { code: 'AllocationQuota.FreeTierOnly', message: 'x' }, code: 'relay_misconfigured', httpStatus: 502 },
    { name: '403 别的', status: 403, body: { code: 'AccessDenied', message: 'x' }, code: 'relay_misconfigured', httpStatus: 502 },
    { name: '404 ModelNotFound', status: 404, body: { code: 'ModelNotFound', message: 'x' }, code: 'relay_misconfigured', httpStatus: 502 },
    { name: '429 有 Retry-After', status: 429, body: { code: 'Throttling.RateQuota', message: 'x' }, headers: { 'retry-after': '7' }, code: 'upstream_rate_limited', httpStatus: 503, retryAfter: 7 },
    { name: '429 没有 Retry-After ⇒ 30', status: 429, body: { code: 'Throttling.RateQuota', message: 'x' }, code: 'upstream_rate_limited', httpStatus: 503, retryAfter: 30 },
    { name: '429 limit_requests（Anthropic 式错误体）', status: 429, body: { type: 'error', error: { type: 'limit_requests', message: 'x' } }, code: 'upstream_rate_limited', httpStatus: 503, retryAfter: 30, upstreamType: 'limit_requests' },
    { name: '429 Throttling.ServiceOverloaded ⇒ 忙', status: 429, body: { code: 'Throttling.ServiceOverloaded', message: 'x' }, code: 'upstream_busy', httpStatus: 503, retryAfter: 15 },
    { name: '503 ServiceUnavailable ⇒ 忙（有 Retry-After 用它）', status: 503, body: { code: 'ServiceUnavailable', message: 'x' }, headers: { 'retry-after': '4' }, code: 'upstream_busy', httpStatus: 503, retryAfter: 4 },
    { name: '503 没有错误体', status: 503, body: {}, code: 'upstream_busy', httpStatus: 503, retryAfter: 15 },
    { name: '500 RequestTimeOut', status: 500, body: { code: 'RequestTimeOut', message: 'x' }, code: 'upstream_unavailable', httpStatus: 502, retryAfter: 10, upstreamType: 'RequestTimeOut' },
    { name: '502', status: 502, body: { message: 'bad gateway' }, code: 'upstream_unavailable', httpStatus: 502, retryAfter: 10 },
    { name: '400 其他（DashScope 式，带上游的话）', status: 400, body: { code: 'InvalidParameter', message: 'Range of input length should be [1, 98304]' }, code: 'upstream_invalid_request', httpStatus: 400, upstreamType: 'InvalidParameter' },
    { name: '400 其他（Anthropic 式）', status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: 'messages: bad' } }, code: 'upstream_invalid_request', httpStatus: 400, upstreamType: 'invalid_request_error' },
  ];
  for (const c of cases) {
    it(`${c.name} ⇒ ${c.httpStatus} ${c.code}`, async () => {
      await start();
      qwen().enqueue({ kind: 'http_error', status: c.status, body: c.body, ...(c.headers ? { headers: c.headers } : {}) });
      const res = await h.keeper(toolsBody());
      expect(res.status).toBe(c.httpStatus);
      const body = await json(res);
      expect(body.error.code).toBe(c.code);
      if (c.retryAfter !== undefined) {
        expect(body.error.retry_after).toBe(c.retryAfter);
        expect(res.headers.get('retry-after')).toBe(String(c.retryAfter));
      }
      const line = keeperLines(h)[0]!;
      expect(line).toMatchObject({ status: c.httpStatus, code: c.code, upstream: 'qwen', upstream_status: c.status });
      if (c.upstreamType) expect(line.upstream_type).toBe(c.upstreamType);
      if (c.code === 'upstream_invalid_request') expect(body.error.message).toBe((c.body as any).message ?? (c.body as any).error.message);
      // 上游明确回了错、没有 message_start：不记账
      expect(h.store.getGlobalCostMicroUsd(day())).toBe(0);
    });
  }

  it('只有 403 欠费 / 免费额度用完那两种另记一条告警（固定文字，不带上游原文）', async () => {
    await start();
    const warns = () => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === 'qwen_billing_problem');
    qwen().enqueue({ kind: 'http_error', status: 403, body: { code: 'Arrearage', message: 'SECRET-MARKER' } });
    await h.keeper(toolsBody());
    qwen().enqueue({ kind: 'http_error', status: 403, body: { code: 'AllocationQuota.FreeTierOnly', message: 'SECRET-MARKER' } });
    await h.keeper(toolsBody());
    qwen().enqueue({ kind: 'http_error', status: 403, body: { code: 'AccessDenied', message: 'x' } });
    await h.keeper(toolsBody());
    qwen().enqueue({ kind: 'http_error', status: 401, body: { code: 'InvalidApiKey', message: 'x' } });
    await h.keeper(toolsBody());
    expect(warns()).toHaveLength(2);
    expect(Object.keys(warns()[0]!).sort()).toEqual(['detail', 'event', 'kind', 'level', 'req_id', 't']);
    expect(h.logs.join('\n')).not.toContain('SECRET-MARKER');
  });

  it('进日志的 upstream_type 只收 [A-Za-z0-9._-]{1,64}，别的写 other（上游的话不原样进日志）', async () => {
    await start();
    qwen().enqueue({ kind: 'http_error', status: 400, body: { code: 'bad code with spaces / 中文', message: 'x' } });
    await h.keeper(toolsBody());
    qwen().enqueue({ kind: 'http_error', status: 400, body: { code: 'x'.repeat(65), message: 'x' } });
    await h.keeper(toolsBody());
    const lines = keeperLines(h);
    expect(lines.map((l) => l.upstream_type)).toEqual(['other', 'other']);
  });

  it('流里 message_start 之后来的非审查错误 ⇒ 照常回 JSON 错误（先收整条，回包前就出错）；按中止补记那一档记', async () => {
    await start();
    qwen().enqueue({ kind: 'late_error', body: { code: 'Throttling.RateQuota', message: 'x' } });
    const res = await h.keeper(toolsBody({ stream: true }));
    expect(res.status).toBe(503);
    expect((await json(res)).error.code).toBe('upstream_rate_limited');
    expect(keeperLines(h)[0]).toMatchObject({ est: true, in_tok: 120 });
    expect(h.store.getGlobalCostMicroUsd(day())).toBeGreaterThan(0);
  });

  it('千问没连上 ⇒ 与 Anthropic 路共用的 upstream_unreachable（502），不记账', async () => {
    await start();
    await qwen().close(); // 关掉假上游：连不上
    const res = await h.keeper(toolsBody());
    expect(res.status).toBe(502);
    expect((await json(res)).error.code).toBe('upstream_unreachable');
    expect(h.store.getGlobalCostMicroUsd(day())).toBe(0);
    h.qwenUpstream!.calls.length = 0;
  });
});
