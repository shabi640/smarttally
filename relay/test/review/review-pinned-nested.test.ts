// 复审 · 中：钉死字段只在 request 顶层与 output_config 里查，messages[i] 上的键不查、原样转发。
// Haiku 5.5 支持「按消息改 effort」：messages 里一条 role:"system"、content:[]、带 output_config.effort 的消息
// （beta mid-conversation-output-config-2026-07-01）。relay 现在把这条消息连同 effort 一起发给上游，
// 「effort 由服务器钉死」只能指望上游因为缺 beta 头而拒绝——这层防线不在 relay 自己手里。
// 修法方向：messages[i] 只留 role / content 两个键（其余剥掉并记入 X-Relay-Stripped，或回 field_not_allowed）。

import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody, type Harness } from '../helpers/harness.js';

describe('复审 · 钉死字段：消息级的 output_config 不该到达上游', () => {
  let h: Harness;
  beforeEach(async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
  });
  afterEach(() => h.close());

  it('messages 里夹一条带 output_config.effort 的 system 消息：剥掉或拒绝，不能原样转发', async () => {
    const res = await h.keeper(
      simpleBody('extract', {
        messages: [
          { role: 'user', content: '星巴克 32' },
          { role: 'system', content: [], output_config: { effort: 'max' } },
        ],
      }),
    );
    const forwarded = h.upstream.messageCalls();
    if (res.status === 200) {
      expect(forwarded).toHaveLength(1);
      for (const m of forwarded[0]!.body.messages as Array<Record<string, unknown>>) {
        expect(Object.keys(m).sort()).toEqual(['content', 'role']);
      }
    } else {
      expect(res.status).toBe(400);
      expect(forwarded).toHaveLength(0);
    }
  });
});
