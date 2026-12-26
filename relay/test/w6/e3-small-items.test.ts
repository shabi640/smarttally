// 第四轮 W6 · 审查清单 E3 的四小项（Windows 评测会话 2026-11-13）：
//  ① EXTRACT_PROMPT_CACHE=true 时每句多写约 110 token 永远读不到的缓存（对方【实测】）⇒ 默认改成 false；
//  ② 流式路径上记账抛错时，并发名额不释放（对方【未核】，这里复现）；
//  ③ 内容块类型白名单用 `in` 判断：`{"type":"constructor"}` 在 user 消息里是 500 而不是 400（对方【未核】）——
//     这里另外核到：在 assistant 消息里它干脆过了白名单、被转发给上游；
//  ④ 压缩线 80,000、硬闸 95,000、单步最多新增约 20,000：可能从 79,000 直接跳到 96,000，不压缩就撞硬闸换段（对方读代码推的）。
//     Anthropic 的文档写明计数接口「applies existing compaction blocks … but does not trigger new compactions」，所以成立
//     （对方 2026-11-13 用真 API 也量过：96,845 token、没有压缩块的对话，计数接口回 96,845）。
//     用户裁定 RULINGS H3-83：压缩线降到 74,000（硬闸 95,000、单步 ≤ 20,000 不变）⇒ 默认配置下这个窗口没有了；
//     下面钉两件事：默认 74,000 时压缩线下面最高的那一轮加满一步也到不了硬闸、照常转发；部署的人自己配回 80,000 时窗口还在。

import { afterEach, describe, expect, it } from 'vitest';
import { DEV_BYPASS_DEVICE } from '../../src/app.js';
import { utcDay } from '../../src/limits.js';
import { Store } from '../../src/store.js';
import { BYPASS, makeHarness, simpleBody, type Harness } from '../helpers/harness.js';
import { textMessage } from '../helpers/fakeUpstream.js';

const closers: Array<() => Promise<void> | void> = [];
afterEach(async () => {
  for (const c of closers.splice(0).reverse()) await c();
});
async function harness(env: Record<string, string> = {}, opts: Parameters<typeof makeHarness>[1] = {}): Promise<Harness> {
  const h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS, ...env }, opts);
  closers.push(() => h.close());
  return h;
}
const json = async (r: Response) => (await r.json()) as any;

describe('E3 ① extract 路线默认不加顶层自动缓存', () => {
  it('默认：extract 不带顶层 cache_control（App 在 system 末尾放了显式断点，固定前缀照样缓存），tools 照旧带', async () => {
    const h = await harness();
    await h.keeper(simpleBody('extract'));
    await h.keeper(simpleBody('tools'));
    const [extract, tools] = h.upstream.messageCalls();
    expect(extract!.body).not.toHaveProperty('cache_control');
    expect(tools!.body.cache_control).toEqual({ type: 'ephemeral' });
  });
  it('EXTRACT_PROMPT_CACHE=true 还能打开（与第三轮之前的行为相同）', async () => {
    const h = await harness({ EXTRACT_PROMPT_CACHE: 'true' });
    await h.keeper(simpleBody('extract'));
    expect(h.upstream.messageCalls()[0]!.body.cache_control).toEqual({ type: 'ephemeral' });
  });
});

/** 第 `failAfter` 次之后的全局记账写不进去（模拟库出错：磁盘满、被锁）。 */
class FlakyStore extends Store {
  failAfter = Number.POSITIVE_INFINITY;
  private calls = 0;
  override addGlobalUsage(day: string, costMicroUsd: number, inputTokens: number, outputTokens: number, requests = 1) {
    this.calls++;
    if (this.calls > this.failAfter) throw new Error('模拟：库写不进去');
    super.addGlobalUsage(day, costMicroUsd, inputTokens, outputTokens, requests);
  }
}

describe('E3 ② 流式路径上记账抛错：并发名额、计时器、这一行日志照样收', () => {
  it('流开始后上游报错、补记那一笔写库失败：这台设备的下一个请求不该是 too_many_concurrent', async () => {
    const store = new FlakyStore(':memory:');
    closers.push(() => store.close());
    const h = await harness({ DEVICE_MAX_CONCURRENT: '1' }, { store });
    store.failAfter = 1; // message_start 那一笔（第 1 次）写得进去；流断之后补记的那一笔（第 2 次）写不进去
    h.upstream.enqueue({ kind: 'stream_error', error: { type: 'overloaded_error', message: 'busy' } });
    const streamed = await h.keeper(simpleBody('extract', { stream: true }));
    expect(streamed.status).toBe(200);
    expect(await streamed.text()).toContain('event: error');
    await new Promise((r) => setTimeout(r, 30));
    store.failAfter = Number.POSITIVE_INFINITY;
    const next = await h.keeper(simpleBody('extract'));
    expect(next.status).toBe(200); // 修之前：429 too_many_concurrent（名额永远占着，直到重启）
    const logs = h.logs.map((l) => JSON.parse(l));
    expect(logs.some((l) => l.kind === 'request' && l.stream === true && l.code === 'upstream_busy')).toBe(true); // 这一行日志没丢
    expect(logs.some((l) => l.event === 'meter_failed')).toBe(true);
    expect(h.logs.join('\n')).not.toContain('模拟：库写不进去'); // 不带错误原文
  });
});

describe('E3 ③ 内容块类型白名单只认自己的键，不认原型链上的', () => {
  const PROTO_NAMES = ['constructor', 'toString', '__proto__', 'hasOwnProperty', 'valueOf', 'isPrototypeOf'];
  for (const type of PROTO_NAMES) {
    it(`user 消息里的 {"type":"${type}"}：400 block_not_allowed（修之前是 500），不转发`, async () => {
      const h = await harness();
      const res = await h.keeper({ route: 'extract', request: { messages: [{ role: 'user', content: [{ type }] }] } });
      expect(res.status).toBe(400);
      expect((await json(res)).error.code).toBe('block_not_allowed');
      expect(h.upstream.messageCalls()).toHaveLength(0);
    });
    it(`assistant 消息里的 {"type":"${type}"}：400 block_not_allowed（修之前过了白名单、被转发），不转发`, async () => {
      const h = await harness();
      const res = await h.keeper({
        route: 'tools',
        request: {
          messages: [
            { role: 'user', content: '星巴克 32' },
            { role: 'assistant', content: [{ type }] },
            { role: 'user', content: '好' },
          ],
        },
      });
      expect(res.status).toBe(400);
      expect((await json(res)).error.code).toBe('block_not_allowed');
      expect(h.upstream.messageCalls()).toHaveLength(0);
    });
  }
});

describe('E3 ④ 一步从压缩线下面跳过硬闸（RULINGS H3-83 之后）', () => {
  /** 同一段对话：第一轮上游回的用量让会话规模记成 `context`；第二轮计数接口量出 `counted`（不触发新的压缩，量到的是压缩前的数）。 */
  async function twoRounds(h: Harness, context: number, counted: number) {
    const body = (text: string) => ({ route: 'tools', conversation_id: 'c_w6_e34', request: { messages: [{ role: 'user', content: text }] } });
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: context - 9_000, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 9_000 } }),
    });
    expect((await h.keeper(body('第一句'))).status).toBe(200);
    h.upstream.countTokens(() => counted);
    return h.keeper(body('第二句'));
  }

  it('默认压缩线 74,000：压缩线下面最高的一轮（73,999）加满一步 20,000 也只有 93,999，到不了硬闸 95,000 —— 照常转发，上游带着 74,000 的压缩线自己先压缩', async () => {
    const h = await harness();
    expect(h.cfg.compactTriggerTokens).toBe(74_000);
    const res = await twoRounds(h, 73_999, 73_999 + 20_000);
    expect(res.status).toBe(200);
    const second = h.upstream.messageCalls()[1];
    expect(second?.body.context_management).toEqual({ edits: [{ type: 'compact_20260112', trigger: { type: 'input_tokens', value: 74_000 } }] });
  });

  it('部署的人自己配回 80,000：窗口还在 —— 上一轮 79,000、这一轮量出 96,000，回 422 context_too_large，不转发（不会先压缩）', async () => {
    const h = await harness({ COMPACT_TRIGGER_TOKENS: '80000' });
    const res = await twoRounds(h, 79_000, 96_000);
    expect(res.status).toBe(422);
    expect((await json(res)).error).toMatchObject({ code: 'context_too_large', prompt_tokens: 96_000, limit: 95_000 });
    expect(h.upstream.messageCalls()).toHaveLength(1); // 第二轮没到上游：上游那头的 80,000 压缩线也就没机会起作用
    expect(h.store.getDeviceUsage(DEV_BYPASS_DEVICE, utcDay(h.clock.now)).requests).toBe(2);
  });
});
