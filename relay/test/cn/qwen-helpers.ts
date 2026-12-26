// 千问测试共用的小件：千问形状的假上游事件、SSE 解析、请求体样本。
// 形状依据 DESIGN.md A3：message_start 的 usage 只有输入 / 输出（缓存字段在 message_delta 里）；qwen3.8-flash 的 thinking 块没有签名；事件名与 Anthropic 同。
// 全是测试里手写的假货，没有任何真 key、真上游；数据用品类名（电费），不用真公司名。

import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import Anthropic from '@anthropic-ai/sdk';
import type { Harness } from '../helpers/harness.js';

export interface QwenUsage {
  input_tokens: number;
  cache_creation_input_tokens: number;
  cache_read_input_tokens: number;
  output_tokens: number;
}

let seq = 0;

/** 一串千问形状的流事件：content 里每块给整块（thinking / redacted_thinking / text / tool_use / 认不得的），这里拆成事件。 */
export function qwenEvents(
  content: Array<Record<string, any>>,
  o: { stopReason?: string; usage?: Partial<QwenUsage>; model?: string; id?: string } = {},
): Record<string, any>[] {
  const usage: QwenUsage = { input_tokens: 100, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 40, ...o.usage };
  const events: Record<string, any>[] = [
    {
      type: 'message_start',
      message: {
        id: o.id ?? `msg_qwen_fake_${++seq}`,
        type: 'message',
        role: 'assistant',
        model: o.model ?? 'qwen3.8-flash',
        content: [],
        stop_reason: null,
        stop_sequence: null,
        usage: { input_tokens: usage.input_tokens, output_tokens: 0 }, // 缓存字段不在这里
      },
    },
  ];
  content.forEach((b, index) => {
    if (b.type === 'thinking') {
      events.push({ type: 'content_block_start', index, content_block: { type: 'thinking', thinking: '' } }); // 没有 signature
      events.push({ type: 'content_block_delta', index, delta: { type: 'thinking_delta', thinking: b.thinking } });
    } else if (b.type === 'text') {
      events.push({ type: 'content_block_start', index, content_block: { type: 'text', text: '' } });
      const mid = Math.floor(b.text.length / 2);
      for (const part of [b.text.slice(0, mid), b.text.slice(mid)]) {
        if (part) events.push({ type: 'content_block_delta', index, delta: { type: 'text_delta', text: part } });
      }
    } else if (b.type === 'tool_use') {
      events.push({ type: 'content_block_start', index, content_block: { type: 'tool_use', id: b.id, name: b.name, input: {} } });
      const json = JSON.stringify(b.input);
      const mid = Math.floor(json.length / 2);
      events.push({ type: 'content_block_delta', index, delta: { type: 'input_json_delta', partial_json: json.slice(0, mid) } });
      events.push({ type: 'content_block_delta', index, delta: { type: 'input_json_delta', partial_json: json.slice(mid) } });
    } else {
      events.push({ type: 'content_block_start', index, content_block: b });
    }
    events.push({ type: 'content_block_stop', index });
  });
  events.push({ type: 'message_delta', delta: { stop_reason: o.stopReason ?? 'end_turn', stop_sequence: null }, usage });
  events.push({ type: 'message_stop' });
  return events;
}

/** 解析一段 SSE 文本：[{event, data}]。 */
export function parseSse(text: string): Array<{ event: string; data: any }> {
  return text
    .split('\n\n')
    .map((chunk) => chunk.trim())
    .filter(Boolean)
    .map((chunk) => {
      const lines = chunk.split('\n');
      const event = lines.find((l) => l.startsWith('event: '))?.slice(7) ?? '';
      const data = lines.find((l) => l.startsWith('data: '))?.slice(6) ?? 'null';
      return { event, data: JSON.parse(data) };
    });
}

/** 把一段 SSE 文本交给 Anthropic 的 SDK 重新拼成一条 message（证明合成的事件序列是标准的）。 */
export async function reassemble(sseText: string): Promise<Record<string, any>> {
  const server = createServer((_req, res) => {
    res.writeHead(200, { 'content-type': 'text/event-stream' });
    res.end(sseText);
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  try {
    const { port } = server.address() as AddressInfo;
    const client = new Anthropic({ apiKey: 'fake-reassemble-key', baseURL: `http://127.0.0.1:${port}`, maxRetries: 0, logLevel: 'off' });
    const message = await client.messages.stream({ model: 'x', max_tokens: 1, messages: [{ role: 'user', content: 'x' }] }).finalMessage();
    const { parsed_output: _drop, ...rest } = message as any;
    return JSON.parse(JSON.stringify(rest));
  } finally {
    server.closeAllConnections();
    await new Promise<void>((r) => server.close(() => r()));
  }
}

export const EXTRACT_FORMAT = {
  type: 'json_schema',
  schema: { type: 'object', properties: { verb: { type: 'string' } }, required: ['verb'], additionalProperties: false },
};
export const SYSTEM_BLOCKS = [{ type: 'text', text: '你是记账助手。', cache_control: { type: 'ephemeral' } }];
export const TOOL_DEF = { name: 'get_spending', description: '查一段时间的花费', input_schema: { type: 'object', properties: { range: { type: 'string' } } } };

/** 抽取路线的请求（带 system 块缓存断点与输出结构）。 */
export const extractBody = (o: { format?: boolean; text?: string } = {}) => ({
  route: 'extract',
  request: {
    system: SYSTEM_BLOCKS,
    messages: [{ role: 'user', content: o.text ?? '电费 120' }],
    ...(o.format === false ? {} : { output_config: { format: EXTRACT_FORMAT } }),
  },
});
/** 工具路线的请求（带工具、tool_choice、会话号）。 */
export const toolsBody = (o: { conversationId?: string; messages?: unknown[]; stream?: boolean } = {}) => ({
  route: 'tools',
  conversation_id: o.conversationId ?? 'c_cn_test1',
  request: {
    system: '静态规则',
    tools: [TOOL_DEF],
    tool_choice: { type: 'auto' },
    messages: o.messages ?? [{ role: 'user', content: '这个月花了多少' }],
    ...(o.stream ? { stream: true } : {}),
  },
});

/** 当天（测试台的钟）的 UTC 天。 */
export const dayOf = (h: Harness) => new Date(h.clock.now).toISOString().slice(0, 10);

/** 掌柜端点的请求日志行（按先后）。 */
export const keeperLines = (h: Harness) =>
  h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request' && l.path === '/v1/keeper/messages');
