// 第二轮修复（复审 R3）：assistant 块不按键拒收（R3-02）、限速默认值撑得住一句话的形状（R3-06）、
// extract 路线的顶层自动缓存可配（R3-10）。
import { afterEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody, type Harness } from './helpers/harness.js';

let h: Harness;
afterEach(async () => {
  const x = h;
  h = undefined as unknown as Harness;
  await x?.close();
});
const codeOf = async (r: Response) => ((await r.json()) as any).error?.code;

describe('R3-02 · assistant 块：类型照查，键不查，原样转发', () => {
  const tools = [{ name: 'lookup', input_schema: { type: 'object' } }];
  const assistantBlocks = [
    { type: 'thinking', thinking: '', signature: 'sig', future_field: { x: 1 } },
    { type: 'text', text: '我查一下。', citations: null },
    { type: 'tool_use', id: 'toolu_1', name: 'lookup', input: { q: 1.23456789 }, caller: { type: 'direct' }, some_future_key: ['a', 2] },
  ];
  const conv = (assistant: unknown[], user: unknown[] = [{ type: 'tool_result', tool_use_id: 'toolu_1', content: '3 张' }]) =>
    simpleBody('tools', {
      tools,
      messages: [
        { role: 'user', content: '查一下' },
        { role: 'assistant', content: assistant },
        { role: 'user', content: user },
      ],
    });

  it('带 citations:null、caller、未来才有的未知键：照收，到达上游的与发出的逐值相同', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    const body = conv(assistantBlocks);
    const r = await h.keeper(body);
    expect(r.status).toBe(200);
    const [call] = h.upstream.messageCalls();
    expect(call!.body.messages).toEqual(body.request.messages);
    expect(JSON.stringify(call!.body.messages[1].content)).toBe(JSON.stringify(assistantBlocks));
  });

  it('同样的键出现在 user 块里仍然拒收（硬闸的前提不松）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    for (const user of [
      [{ type: 'text', text: 'x', citations: null }],
      [{ type: 'tool_result', tool_use_id: 'toolu_1', content: 'x', caller: { type: 'direct' } }],
      [{ type: 'text', text: 'x', some_future_key: 1 }],
    ]) {
      expect(await codeOf(await h.keeper(conv([assistantBlocks[2]], user)))).toBe('field_not_allowed');
    }
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('assistant 块的类型仍按白名单、cache_control 仍只收 ephemeral', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    expect(await codeOf(await h.keeper(conv([{ type: 'server_tool_use', id: 's', name: 'web_search', input: {} }])))).toBe('block_not_allowed');
    expect(await codeOf(await h.keeper(conv([{ type: 'image', source: { type: 'url', url: 'https://x/1.png' } }])))).toBe('block_not_allowed');
    expect(
      await codeOf(await h.keeper(conv([{ type: 'text', text: 'x', cache_control: { type: 'ephemeral', ttl: '1h' } }]))),
    ).toBe('field_not_allowed');
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });
});

describe('R3-06 · 默认限速撑得住一分钟连说 6 句、每句走满', () => {
  it('6 句 × 8 次（1 抽取 + 6 轮工具 + 1 次重发）= 48 次都放行；第 61 次才限速', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_DAILY_REQUESTS: '1000' });
    const statuses: number[] = [];
    for (let s = 0; s < 6; s++) {
      for (let i = 0; i < 8; i++) {
        statuses.push((await h.keeper(simpleBody(i === 0 ? 'extract' : 'tools'))).status);
        h.clock.now += 1_000; // 48 次落在 48 秒里
      }
    }
    expect(statuses).toEqual(Array(48).fill(200));
    for (let i = 48; i < 60; i++) expect((await h.keeper(simpleBody())).status).toBe(200);
    const r = await h.keeper(simpleBody());
    expect(r.status).toBe(429);
    expect(await codeOf(r)).toBe('rate_limited');
  });
});

describe('R3-10 · extract 路线的顶层自动缓存可配，tools 路线照旧', () => {
  it('EXTRACT_PROMPT_CACHE=false：extract 不带顶层 cache_control，tools 仍带', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, EXTRACT_PROMPT_CACHE: 'false' });
    await h.keeper(simpleBody('extract'));
    await h.keeper(simpleBody('tools'));
    const [extract, tools] = h.upstream.messageCalls();
    expect(extract!.body).not.toHaveProperty('cache_control');
    expect(tools!.body.cache_control).toEqual({ type: 'ephemeral' });
  });
  // 第四轮 W6（审查清单 E3 第一项，对方实测每句多写约 110 token 读不到的缓存）把默认改成 false；原来这一条是「默认两条路线都带」。
  it('默认 extract 不带（第四轮 W6 起）；EXTRACT_PROMPT_CACHE=true 时带', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    await h.keeper(simpleBody('extract'));
    expect(h.upstream.messageCalls()[0]!.body).not.toHaveProperty('cache_control');
    await h.close();
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, EXTRACT_PROMPT_CACHE: 'true' });
    await h.keeper(simpleBody('extract'));
    expect(h.upstream.messageCalls()[0]!.body.cache_control).toEqual({ type: 'ephemeral' });
  });
});
