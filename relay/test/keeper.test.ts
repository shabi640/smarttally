import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody, type Harness } from './helpers/harness.js';
import { textMessage, toEvents } from './helpers/fakeUpstream.js';

let h: Harness;
beforeEach(async () => {
  h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
});
afterEach(async () => {
  await h.close();
});

describe('字段钉死', () => {
  it('客户端改不了 model / effort / max_tokens / thinking / betas / 采样参数，且这些字段被剥掉', async () => {
    const res = await h.keeper(
      simpleBody('extract', {
        model: 'claude-opus-5-5',
        max_tokens: 999_999,
        thinking: { type: 'disabled' },
        betas: ['some-beta-2099-01-01'],
        context_management: { edits: [] },
        cache_control: { type: 'ephemeral', ttl: '1h' },
        temperature: 0,
        top_p: 0.5,
        top_k: 3,
        output_config: { effort: 'max', format: { type: 'json_schema', schema: { type: 'object' } } },
      }),
      BYPASS,
      { 'anthropic-beta': 'client-header-beta-2099', 'anthropic-version': '1999-01-01' },
    );
    expect(res.status).toBe(200);
    expect(res.headers.get('x-relay-stripped')?.split(',').sort()).toEqual(
      [
        'betas',
        'cache_control',
        'context_management',
        'max_tokens',
        'model',
        'output_config.effort',
        'temperature',
        'thinking',
        'top_k',
        'top_p',
      ].sort(),
    );
    const [call] = h.upstream.messageCalls();
    expect(call).toBeDefined();
    const b = call!.body;
    expect(b.model).toBe('claude-haiku-5-5');
    expect(b.max_tokens).toBe(8000);
    expect(b.thinking).toEqual({ type: 'adaptive' });
    // 运行地点由服务器钉死，默认 us（INFERENCE_GEO；细节见 test/r8b/inference-geo.test.ts）
    expect(b.inference_geo).toBe('us');
    // 抽取路线的 effort 由服务器钉死，默认 low（RULINGS H4-94；客户端带的 max 被剥掉）
    expect(b.output_config).toEqual({ effort: 'low', format: { type: 'json_schema', schema: { type: 'object' } } });
    // extract 路线默认不加顶层自动缓存（第四轮 W6，EXTRACT_PROMPT_CACHE 默认 false；原来这里断言带 {"type":"ephemeral"}）
    expect(b).not.toHaveProperty('cache_control');
    expect(b).not.toHaveProperty('temperature');
    expect(b).not.toHaveProperty('top_p');
    expect(b).not.toHaveProperty('top_k');
    expect(b).not.toHaveProperty('context_management');
    expect(b).not.toHaveProperty('betas');
    expect(b).not.toHaveProperty('fallbacks');
    expect(b.stream).toBe(true); // 上游一律流式
    // 客户端的 beta 头不会被转发；extract 路线不带任何 beta 头。
    expect(call!.headers['anthropic-beta']).toBeUndefined();
    expect(call!.headers['anthropic-version']).not.toBe('1999-01-01');
  });

  it('配置能改模型与各路线的 effort / max_tokens', async () => {
    await h.close();
    h = await makeHarness({
      DEV_BYPASS_TOKEN: BYPASS,
      MODEL: 'claude-haiku-5-5',
      EXTRACT_EFFORT: 'medium',
      EXTRACT_MAX_TOKENS: '4096',
      TOOLS_EFFORT: 'xhigh',
      TOOLS_MAX_TOKENS: '16000',
      PROMPT_CACHE: 'false',
    });
    await h.keeper(simpleBody('extract'));
    await h.keeper(simpleBody('tools'));
    const [a, b] = h.upstream.messageCalls();
    expect(a!.body.output_config).toEqual({ effort: 'medium' });
    expect(a!.body.max_tokens).toBe(4096);
    expect(a!.body).not.toHaveProperty('cache_control');
    expect(b!.body.output_config).toEqual({ effort: 'xhigh' });
    expect(b!.body.max_tokens).toBe(16000);
  });

  it('tools 路线带压缩 beta 头与 context_management（触发线 74,000，RULINGS H3-83），extract 路线不带', async () => {
    await h.keeper(simpleBody('tools', { tools: [{ name: 'get_spending', input_schema: { type: 'object' } }] }));
    await h.keeper(simpleBody('extract'));
    const [tools, extract] = h.upstream.messageCalls();
    expect(tools!.headers['anthropic-beta']).toBe('compact-2026-01-12');
    expect(tools!.body.context_management).toEqual({
      edits: [{ type: 'compact_20260112', trigger: { type: 'input_tokens', value: 74000 } }],
    });
    expect(tools!.body.max_tokens).toBe(12000);
    expect(extract!.headers['anthropic-beta']).toBeUndefined();
    expect(extract!.body).not.toHaveProperty('context_management');
  });

  it('不认识的字段报 field_not_allowed，服务端工具报 tool_not_allowed，都不转发', async () => {
    const r1 = await h.keeper(simpleBody('extract', { metadata: { user_id: 'x' }, fallbacks: 'default' }));
    expect(r1.status).toBe(400);
    const j1 = (await r1.json()) as any;
    expect(j1.error.code).toBe('field_not_allowed');
    expect(j1.error.fields.sort()).toEqual(['fallbacks', 'metadata']);

    const r2 = await h.keeper(simpleBody('tools', { tools: [{ type: 'web_search_20260209', name: 'web_search' }] }));
    expect(r2.status).toBe(400);
    expect(((await r2.json()) as any).error.code).toBe('tool_not_allowed');

    const r3 = await h.keeper(simpleBody('extract', { output_config: { task_budget: { type: 'tokens', total: 1 } } }));
    expect(((await r3.json()) as any).error.code).toBe('field_not_allowed');

    const r4 = await h.keeper({ route: 'chat', request: { messages: [{ role: 'user', content: 'x' }] } });
    expect(((await r4.json()) as any).error.code).toBe('invalid_request');

    const r5 = await h.keeper({ ...simpleBody(), model: 'x' });
    expect(((await r5.json()) as any).error.code).toBe('field_not_allowed');

    expect(h.upstream.messageCalls()).toHaveLength(0);
  });
});

describe('响应原样透传', () => {
  const rich = () =>
    textMessage('', {
      content: [
        { type: 'compaction', content: '之前聊了三笔咖啡。', encrypted_content: 'opaque+/=compaction-blob' },
        { type: 'thinking', thinking: '', signature: 'EqQBCkgIBhABGAIiQ+sig/with+odd=chars' },
        { type: 'text', text: '我查一下本月的咖啡。' },
        { type: 'tool_use', id: 'toolu_01AbC', name: 'get_spending', input: { shop: '咖啡', period: ['2026-11-01', '2026-11-30'], note: 'a"b\\c' } },
      ],
      stop_reason: 'tool_use',
      usage: {
        input_tokens: 812,
        cache_creation_input_tokens: 0,
        cache_read_input_tokens: 4096,
        output_tokens: 211,
        iterations: [
          { type: 'compaction', input_tokens: 80500, output_tokens: 900, cache_creation_input_tokens: 0, cache_read_input_tokens: 0 },
          { type: 'message', input_tokens: 812, output_tokens: 211, cache_creation_input_tokens: 0, cache_read_input_tokens: 4096 },
        ],
      },
    });

  it('thinking / compaction / tool_use 块与 usage、stop_reason 一字不改地回给 App', async () => {
    const msg = rich();
    h.upstream.enqueue({ kind: 'message', message: msg });
    const res = await h.keeper(simpleBody('tools', { tools: [{ name: 'get_spending', input_schema: { type: 'object' } }] }));
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toContain('application/json');
    const got = (await res.json()) as any;
    expect(got).toStrictEqual(JSON.parse(JSON.stringify(msg)));
    for (let i = 0; i < msg.content.length; i++) {
      expect(JSON.stringify(got.content[i])).toBe(JSON.stringify(msg.content[i]));
    }
  });

  it('stop_reason: "refusal" 当正常响应透传（200，stop_details 原样）', async () => {
    const msg = textMessage('', {
      content: [],
      stop_reason: 'refusal',
      stop_details: { type: 'refusal', category: 'general_harms', explanation: null },
    });
    h.upstream.enqueue({ kind: 'message', message: msg });
    const res = await h.keeper(simpleBody());
    expect(res.status).toBe(200);
    expect(await res.json()).toStrictEqual(JSON.parse(JSON.stringify(msg)));
  });

  it('客户端要 SSE 时逐个事件原样透传（含压缩与思考块），最后照样记账', async () => {
    const msg = rich();
    h.upstream.enqueue({ kind: 'message', message: msg });
    const res = await h.keeper(simpleBody('tools', { stream: true, tools: [{ name: 'get_spending', input_schema: { type: 'object' } }] }));
    expect(res.status).toBe(200);
    expect(res.headers.get('content-type')).toContain('text/event-stream');
    expect(res.headers.get('x-request-id')).toMatch(/^req_/);
    const text = await res.text();
    const frames = text
      .split('\n\n')
      .filter(Boolean)
      .map((f) => {
        const event = /^event: (.*)$/m.exec(f)?.[1];
        const data = /^data: (.*)$/m.exec(f)?.[1];
        return { event, data: data ? JSON.parse(data) : undefined };
      })
      .filter((f) => f.event !== 'ping');
    const expected = toEvents(msg);
    expect(frames.map((f) => f.event)).toEqual(expected.map((e) => e.type));
    expect(frames.map((f) => f.data)).toStrictEqual(JSON.parse(JSON.stringify(expected)));
    // 记账发生在流结束时
    const day = new Date(h.clock.now).toISOString().slice(0, 10);
    expect(h.store.getDeviceUsage('dev-bypass', day).tokens).toBeGreaterThan(0);
  });

  it('流式模式下上游中途报错：已开始的流里补一个 error 事件（带本服务的错误码）', async () => {
    h.upstream.enqueue({ kind: 'stream_error', error: { type: 'overloaded_error', message: 'Overloaded' } });
    const res = await h.keeper(simpleBody('extract', { stream: true }));
    expect(res.status).toBe(200);
    const text = await res.text();
    const errFrame = text.split('\n\n').find((f) => f.startsWith('event: error'));
    expect(errFrame).toBeDefined();
    const data = JSON.parse(/^data: (.*)$/m.exec(errFrame!)![1]!);
    expect(data.type).toBe('error');
    expect(data.error.code).toBe('upstream_busy');
  });
});

describe('上游错误的映射', () => {
  const cases: Array<[string, any, number, string, string | null]> = [
    ['429', { kind: 'http_error', status: 429, body: { type: 'error', error: { type: 'rate_limit_error', message: 'slow down' } }, headers: { 'retry-after': '42' } }, 503, 'upstream_rate_limited', '42'],
    ['529', { kind: 'http_error', status: 529, body: { type: 'error', error: { type: 'overloaded_error', message: 'Overloaded' } } }, 503, 'upstream_busy', '15'],
    ['500', { kind: 'http_error', status: 500, body: { type: 'error', error: { type: 'api_error', message: 'boom' } } }, 502, 'upstream_unavailable', '10'],
    ['400', { kind: 'http_error', status: 400, body: { type: 'error', error: { type: 'invalid_request_error', message: 'messages.0: bad' } } }, 400, 'upstream_invalid_request', null],
    ['401', { kind: 'http_error', status: 401, body: { type: 'error', error: { type: 'authentication_error', message: 'invalid x-api-key' } } }, 502, 'relay_misconfigured', null],
  ];
  for (const [name, script, status, code, retryAfter] of cases) {
    it(`上游 ${name} → ${status} ${code}`, async () => {
      h.upstream.enqueue(script);
      const res = await h.keeper(simpleBody());
      expect(res.status).toBe(status);
      const j = (await res.json()) as any;
      expect(j.error.code).toBe(code);
      expect(res.headers.get('retry-after')).toBe(retryAfter);
    });
  }

  it('上游连不上 → 502 upstream_unreachable', async () => {
    await h.close();
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, UPSTREAM_BASE_URL: 'http://127.0.0.1:9' });
    const res = await h.keeper(simpleBody());
    expect(res.status).toBe(502);
    expect(((await res.json()) as any).error.code).toBe('upstream_unreachable');
    expect(res.headers.get('retry-after')).toBe('10');
  });

  it('上游一直不回 → 504 upstream_timeout', async () => {
    await h.close();
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, UPSTREAM_TIMEOUT_MS: '1000' });
    h.upstream.enqueue({ kind: 'hang' });
    const res = await h.keeper(simpleBody());
    expect(res.status).toBe(504);
    expect(((await res.json()) as any).error.code).toBe('upstream_timeout');
  });
});
