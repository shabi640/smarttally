// 复审 R3 · 两头对不上的地方：**现在会失败、修好后会通过**。详见 docs/v7/ai/R3-FINDINGS.md 同号的条目。
//
// R3-02  协议 §8.4 第 1 条要 App「把 assistant 的 content 整个原样带上」，§8.1 又按块类型只收固定的几个键。
//        只要上游的响应块里多一个键，两条就打架：App 原样回传 ⇒ 400 field_not_allowed ⇒ 用户看到「现在连不上」，
//        这一段历史还留着，再试必败。SDK 1.8.0 的**响应**类型里就有这样的键：text 块的 `citations`（必有，可为 null）、
//        tool_use 块的 `caller` / `toolset_name`；对应的**请求**类型（BetaTextBlockParam / BetaToolUseBlockParam）也都收它们。
//        样本 tools-echo-sdk-fields.body.json 是 App 拿到这样一条回复之后真的会发的下一次请求。
//        真上游到底带不带这些键，要真 key 联调才知道（列在联调清单第 1 条）；这里钉的是「带了就翻车」。
// R3-06  每分钟限速的默认值（DEVICE_REQUESTS_PER_MINUTE = 10）与 App 一句话要发的请求数对不上：
//        一句话 = 1 次抽取 + 工具循环最多 6 次（AssistantLimits.maxRoundsPerTurn）。规格的目标是每句 2–3 轮，
//        照这个数，一分钟里连着问三句就是 12 次 ⇒ 第 11 次起 429 rate_limited，那一句办到一半落成「现在连不上」。
// 不碰真的 Anthropic，也没有任何真 key。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, type Harness } from '../helpers/harness.js';

const fixture = (name: string) => readFileSync(fileURLToPath(new URL(`./fixtures/${name}`, import.meta.url)), 'utf8');

let h: Harness;
beforeEach(async () => {
  h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
});
afterEach(async () => {
  await h.close();
});

describe('R3-02 · 上游响应块里 SDK 类型合法的键，App 原样回传时不该被拒', () => {
  it('样本确实是「原样回传」：assistant 消息里的块与上游给的逐值相同', () => {
    const upstream = JSON.parse(fixture('upstream-sdk-fields.json'));
    const sent = JSON.parse(fixture('tools-echo-sdk-fields.body.json'));
    const assistant = (sent.request.messages as Array<{ role: string; content: unknown }>).find((m) => m.role === 'assistant');
    expect(assistant?.content).toEqual(upstream.content);
  });

  it('text 块带 citations:null、tool_use 块带 caller：照收并原样转发', async () => {
    const raw = fixture('tools-echo-sdk-fields.body.json');
    const res = await h.keeper(raw);
    const failure = res.status === 200 ? undefined : ((await res.json()) as any).error;
    expect(failure).toBeUndefined(); // 现在是 400 field_not_allowed，fields 里是 …citations / …caller
    expect(res.status).toBe(200);
    const [call] = h.upstream.messageCalls();
    expect(call?.body.messages).toEqual(JSON.parse(raw).request.messages);
  });
});

describe('R3-06 · 每分钟限速的默认值容得下 App 正常的用法', () => {
  it('一分钟里连着三句、每句 1 次抽取 + 3 轮工具（共 12 次请求）都该放行', async () => {
    const extract = fixture('extract-one.body.json');
    const tools = fixture('tools-round1.body.json');
    const statuses: number[] = [];
    for (let sentence = 0; sentence < 3; sentence++) {
      statuses.push((await h.keeper(extract)).status);
      for (let round = 0; round < 3; round++) {
        statuses.push((await h.keeper(tools)).status);
        h.clock.now += 3_000; // 每轮隔 3 秒，三句话全在同一分钟里
      }
    }
    expect(statuses).toEqual(Array(12).fill(200));
  });
});
