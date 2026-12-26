// 复审用的假上游：/v1/messages 发出 message_start（带输入 usage）后就不再出声；
// 记录上游连接是否被对端关掉。/v1/messages/count_tokens 可选择挂住。不碰真的 Anthropic。

import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';

export interface StallUpstream {
  url: string;
  messageCalls: number;
  countCalls: number;
  closedByPeer: number;
  close: () => Promise<void>;
}

export async function startStallUpstream(opts: { inputTokens?: number; hangCount?: boolean } = {}): Promise<StallUpstream> {
  const state: StallUpstream = { url: '', messageCalls: 0, countCalls: 0, closedByPeer: 0, close: async () => {} };
  const server: Server = createServer((req, res) => {
    req.on('data', () => {});
    req.on('end', () => {
      const path = (req.url ?? '').split('?')[0]!;
      if (path === '/v1/messages/count_tokens') {
        state.countCalls++;
        if (opts.hangCount) return;
        res.writeHead(200, { 'content-type': 'application/json' });
        res.end(JSON.stringify({ input_tokens: 10 }));
        return;
      }
      state.messageCalls++;
      res.on('close', () => {
        if (!res.writableFinished) state.closedByPeer++;
      });
      res.writeHead(200, { 'content-type': 'text/event-stream' });
      const start = {
        type: 'message_start',
        message: {
          id: 'msg_review_1',
          type: 'message',
          role: 'assistant',
          model: 'claude-haiku-5-5',
          content: [],
          stop_reason: null,
          stop_sequence: null,
          stop_details: null,
          usage: {
            input_tokens: opts.inputTokens ?? 90_000,
            cache_creation_input_tokens: 0,
            cache_read_input_tokens: 0,
            output_tokens: 1,
          },
        },
      };
      res.write(`event: message_start\ndata: ${JSON.stringify(start)}\n\n`);
      // 之后不再发任何事件。
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  state.url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  state.close = () =>
    new Promise<void>((r) => {
      server.closeAllConnections();
      server.close(() => r());
    });
  return state;
}
