// 假上游：本地 HTTP 服务，实现最小的 POST /v1/messages（SSE 流）与 POST /v1/messages/count_tokens。
// 不碰真的 Anthropic API，也不需要任何真 key。每次调用的请求头与请求体都记下来，供测试断言。

import { createServer, type IncomingHttpHeaders, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';

export const FAKE_API_KEY = 'fake-test-key-NOT-A-REAL-KEY-0000';
/** 假的千问（阿里云百炼）key：与 FAKE_API_KEY 不同，测试靠它认出「请求到的是哪一个假上游」。 */
export const FAKE_QWEN_KEY = 'fake-qwen-key-NOT-A-REAL-KEY-1111';

export interface Recorded {
  path: string;
  headers: IncomingHttpHeaders;
  body: Record<string, any>;
  /** 请求体的原始文本（逐字节对拍用：解析后的 body 看不出键序与空白）。 */
  raw: string;
}

export type Script =
  | { kind: 'message'; message: Record<string, any> }
  | { kind: 'http_error'; status: number; body: unknown; headers?: Record<string, string> }
  | { kind: 'stream_error'; error: { type: string; message: string } }
  /** 第一个事件就是 error 事件（连 message_start 都没有）；`body` 是 error 事件 data 的原文，两种错误体形状都可以写。 */
  | { kind: 'first_event_error'; body: unknown }
  /** message_start 之后才来 error 事件；`body` 同上。 */
  | { kind: 'late_error'; body: unknown }
  /** 逐个照写的事件（自己造「千问形状」的流：没有签名的 thinking、缓存字段只在 message_delta 里、认不得的块…）。 */
  | { kind: 'events'; events: Record<string, any>[] }
  | { kind: 'hang' };

export interface FakeUpstream {
  url: string;
  calls: Recorded[];
  messageCalls: () => Recorded[];
  countCalls: () => Recorded[];
  enqueue: (...s: Script[]) => void;
  countTokens: (fn: (body: Record<string, any>) => number | Record<string, unknown>) => void;
  close: () => Promise<void>;
}

let seq = 0;
export function textMessage(text: string, extra: Partial<Record<string, any>> = {}): Record<string, any> {
  return {
    id: `msg_fake_${++seq}`,
    type: 'message',
    role: 'assistant',
    model: 'claude-haiku-5-5',
    content: [{ type: 'text', text }],
    stop_reason: 'end_turn',
    stop_sequence: null,
    stop_details: null,
    usage: { input_tokens: 120, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 30 },
    ...extra,
  };
}

/** 把一个完整 message 拆成上游会发的 SSE 事件序列。 */
export function toEvents(message: Record<string, any>): Record<string, any>[] {
  const events: Record<string, any>[] = [];
  events.push({
    type: 'message_start',
    message: {
      ...message,
      content: [],
      stop_reason: null,
      stop_sequence: null,
      stop_details: null,
      usage: { ...message.usage, output_tokens: 0 },
    },
  });
  message.content.forEach((block: any, index: number) => {
    switch (block.type) {
      case 'text': {
        events.push({ type: 'content_block_start', index, content_block: { type: 'text', text: '' } });
        const mid = Math.floor(block.text.length / 2);
        for (const part of [block.text.slice(0, mid), block.text.slice(mid)]) {
          if (part) events.push({ type: 'content_block_delta', index, delta: { type: 'text_delta', text: part } });
        }
        break;
      }
      case 'thinking':
        events.push({ type: 'content_block_start', index, content_block: { type: 'thinking', thinking: '', signature: '' } });
        if (block.thinking) events.push({ type: 'content_block_delta', index, delta: { type: 'thinking_delta', thinking: block.thinking } });
        events.push({ type: 'content_block_delta', index, delta: { type: 'signature_delta', signature: block.signature } });
        break;
      case 'compaction':
        events.push({ type: 'content_block_start', index, content_block: { type: 'compaction', content: null, encrypted_content: null } });
        events.push({
          type: 'content_block_delta',
          index,
          delta: { type: 'compaction_delta', content: block.content, encrypted_content: block.encrypted_content },
        });
        break;
      case 'tool_use': {
        events.push({ type: 'content_block_start', index, content_block: { type: 'tool_use', id: block.id, name: block.name, input: {} } });
        const json = JSON.stringify(block.input);
        const mid = Math.floor(json.length / 2);
        events.push({ type: 'content_block_delta', index, delta: { type: 'input_json_delta', partial_json: json.slice(0, mid) } });
        events.push({ type: 'content_block_delta', index, delta: { type: 'input_json_delta', partial_json: json.slice(mid) } });
        break;
      }
      default:
        throw new Error(`fake upstream 不会拆 ${block.type}`);
    }
    events.push({ type: 'content_block_stop', index });
  });
  events.push({
    type: 'message_delta',
    delta: { stop_reason: message.stop_reason, stop_sequence: message.stop_sequence ?? null, stop_details: message.stop_details ?? null },
    usage: { ...message.usage },
  });
  events.push({ type: 'message_stop' });
  return events;
}

export async function startFakeUpstream(opts: { apiKey?: string; authMode?: 'both' | 'bearer' | 'x-api-key' } = {}): Promise<FakeUpstream> {
  const apiKey = opts.apiKey ?? FAKE_API_KEY;
  /** 认哪种认证头：默认两种都认；`bearer` 只认 Authorization: Bearer；`x-api-key` 只认 x-api-key（探针测两种写法用）。 */
  const authMode = opts.authMode ?? 'both';
  const calls: Recorded[] = [];
  const queue: Script[] = [];
  let counter: (body: Record<string, any>) => number | Record<string, unknown> = (b) => Math.ceil(JSON.stringify(b).length / 4);

  const server: Server = createServer((req, res) => {
    const chunks: Buffer[] = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8');
      const body = raw ? JSON.parse(raw) : {};
      const path = (req.url ?? '').split('?')[0]!;
      calls.push({ path, headers: req.headers, body, raw });

      const auth = req.headers['authorization'] ?? '';
      const xkey = req.headers['x-api-key'] ?? '';
      const bearerOk = auth === `Bearer ${apiKey}`;
      const xKeyOk = xkey === apiKey;
      if (!(authMode === 'bearer' ? bearerOk : authMode === 'x-api-key' ? xKeyOk : bearerOk || xKeyOk)) {
        res.writeHead(401, { 'content-type': 'application/json' });
        res.end(JSON.stringify({ type: 'error', error: { type: 'authentication_error', message: 'bad key' } }));
        return;
      }

      if (path === '/v1/messages/count_tokens') {
        let n: number | Record<string, unknown>;
        try {
          n = counter(body);
        } catch {
          res.writeHead(500, { 'content-type': 'application/json' });
          res.end(JSON.stringify({ type: 'error', error: { type: 'api_error', message: 'count failed' } }));
          return;
        }
        res.writeHead(200, { 'content-type': 'application/json' });
        res.end(JSON.stringify(typeof n === 'number' ? { input_tokens: n } : n));
        return;
      }
      if (path !== '/v1/messages') {
        res.writeHead(404, { 'content-type': 'application/json' });
        res.end(JSON.stringify({ type: 'error', error: { type: 'not_found_error', message: 'nope' } }));
        return;
      }
      const script = queue.shift() ?? { kind: 'message', message: textMessage('默认回答') };
      if (script.kind === 'hang') return; // 永不回应，用来测超时
      if (script.kind === 'http_error') {
        res.writeHead(script.status, { 'content-type': 'application/json', ...(script.headers ?? {}) });
        res.end(JSON.stringify(script.body));
        return;
      }
      res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache' });
      const write = (ev: Record<string, any>) => res.write(`event: ${ev.type}\ndata: ${JSON.stringify(ev)}\n\n`);
      if (script.kind === 'first_event_error') {
        res.write(`event: error\ndata: ${JSON.stringify(script.body)}\n\n`);
        res.end();
        return;
      }
      if (script.kind === 'late_error') {
        write(toEvents(textMessage(''))[0]!);
        res.write(`event: error\ndata: ${JSON.stringify(script.body)}\n\n`);
        res.end();
        return;
      }
      if (script.kind === 'events') {
        for (const ev of script.events) write(ev);
        res.end();
        return;
      }
      if (script.kind === 'stream_error') {
        write(toEvents(textMessage(''))[0]!);
        res.write(`event: error\ndata: ${JSON.stringify({ type: 'error', error: script.error })}\n\n`);
        res.end();
        return;
      }
      const events = toEvents(script.message);
      write(events[0]!);
      res.write('event: ping\ndata: {"type": "ping"}\n\n');
      for (const ev of events.slice(1)) write(ev);
      res.end();
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address() as AddressInfo;
  return {
    url: `http://127.0.0.1:${port}`,
    calls,
    messageCalls: () => calls.filter((c) => c.path === '/v1/messages'),
    countCalls: () => calls.filter((c) => c.path === '/v1/messages/count_tokens'),
    enqueue: (...s) => queue.push(...s),
    countTokens: (fn) => {
      counter = fn;
    },
    close: () =>
      new Promise<void>((r) => {
        server.closeAllConnections();
        server.close(() => r());
      }),
  };
}
