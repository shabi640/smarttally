// 复审 · 高：100,000 token 硬闸靠「请求体字节数 > COUNT_TOKENS_ABOVE_BYTES 才去数」触发，
// 而 messages 的内容块不做任何检查、原样转发。于是一个只有几 KB 的请求，只要内容块是「引用」而不是正文
// （image / document 的 source.type = "url"，一行 URL 就能代表一份几百页的 PDF 或一张图），
// 就能在完全不被计数的情况下把远超 100,000 token 的输入转发出去（并按长上下文档 5 倍计价）。
// 修法方向：内容块按类型白名单（掌柜只需要 text / tool_use / tool_result / thinking / redacted_thinking / compaction，
// tool_result.content 里也要递归检查）；或者凡含非文本块就一律先数 token。

import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { BYPASS, makeHarness, simpleBody, type Harness } from '../helpers/harness.js';

describe('复审 · 硬闸：小请求体里的 URL 引用块不该绕过计数', () => {
  let h: Harness;
  beforeEach(async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    // 假上游的计数接口：只要被问到，就说这份输入有 900,000 token（远超 100,000）。
    h.upstream.countTokens(() => 900_000);
  });
  afterEach(() => h.close());

  it('user 消息里放 document(url) 与 image(url)：要么拒绝，要么先计数再拒绝——总之不能转发', async () => {
    const content = [
      { type: 'document', source: { type: 'url', url: 'https://example.com/600-pages.pdf' } },
      ...Array.from({ length: 90 }, (_, i) => ({ type: 'image', source: { type: 'url', url: `https://example.com/${i}.png` } })),
      { type: 'text', text: '总结一下' },
    ];
    const body = simpleBody('extract', { messages: [{ role: 'user', content }] });
    expect(JSON.stringify(body).length).toBeLessThan(h.cfg.countTokensAboveBytes); // 约 7 KB，远低于 60,000 字节阈值
    const res = await h.keeper(body);
    expect(res.status).not.toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('藏在 tool_result.content 里的 document(url) 同理', async () => {
    const body = simpleBody('tools', {
      tools: [{ name: 'lookup', input_schema: { type: 'object' } }],
      messages: [
        { role: 'user', content: '查一下' },
        { role: 'assistant', content: [{ type: 'tool_use', id: 'toolu_1', name: 'lookup', input: {} }] },
        {
          role: 'user',
          content: [
            {
              type: 'tool_result',
              tool_use_id: 'toolu_1',
              content: [{ type: 'document', source: { type: 'url', url: 'https://example.com/600-pages.pdf' } }],
            },
          ],
        },
      ],
    });
    const res = await h.keeper(body);
    expect(res.status).not.toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });
});
