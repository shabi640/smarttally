// 日志：一行一个 JSON，写到标准输出。
// 隐私纪律：这里只收下面这张白名单里的字段，类型上就不允许把请求 / 响应正文、错误原文、IP、key 传进来。
// 设备号只记 hash（见 deviceHash），不记原值。

import { createHmac } from 'node:crypto';

export interface RequestLogFields {
  req_id: string;
  path: string;
  status: number;
  ms: number;
  dev?: string; // 设备号 hash
  sub?: string; // 订阅（原始交易号）的 hash
  auth?: 'session' | 'bypass';
  route?: 'extract' | 'tools';
  stream?: boolean;
  code?: string; // 本服务的错误码（不是上游原文）
  upstream_status?: number;
  upstream_type?: string; // 上游错误的 type 字段（如 overloaded_error），不是 message
  gate?: 'bytes' | 'context'; // 硬闸计数的触发原因
  counted_tokens?: number; // 硬闸量出来的输入 token 数（套用历史里已有的压缩块之后；计数接口不触发新的压缩）
  counted_original_tokens?: number; // 套用已有压缩块之前的数
  in_tok?: number;
  out_tok?: number;
  cache_r?: number;
  cache_w?: number;
  compactions?: number;
  stop?: string; // stop_reason
  cost_usd?: number;
  est?: boolean; // 没拿到最终用量就结束（中止 / 超时 / 流中途出错）：按上限补记的用量（keeper/meter.ts）
  geo?: string; // 上游回包 usage.inference_geo 报的运行地点，过 sanitizeGeo 之后的值（回包没报就没有这一格）
  upstream?: 'anthropic' | 'qwen'; // 这次请求走哪家上游（换票端点 = 新发的票绑的上游；掌柜端点 = 票上的 / 开发旁路配置的）
}

export interface EventLogFields {
  event: string;
  detail?: string; // 只放本服务自己写的固定文字，不放外部输入
  req_id?: string;
  dev?: string;
  sub?: string;
  code?: string;
  geo?: string; // 同 RequestLogFields.geo：过 sanitizeGeo 之后的值
  [k: `n_${string}`]: number | undefined; // 只允许数字型附加字段
}

/** 运行地点值（`us`、`global`…）能原样进日志的形状：小写字母打头、小写字母 / 数字 / 下划线 / 连字符、最长 16 个字符。 */
const GEO_LOG_SHAPE = /^[a-z][a-z0-9_-]{0,15}$/;

/**
 * 上游回包里的运行地点是外部输入：形状合格才原样写进日志，否则写 `other`（守住「日志不带外部原文」）。
 * 回包没报（null / undefined）⇒ undefined（调用方不写这一格）。
 */
export function sanitizeGeo(reported: unknown): string | undefined {
  if (reported === null || reported === undefined) return undefined;
  return typeof reported === 'string' && GEO_LOG_SHAPE.test(reported) ? reported : 'other';
}

export type LogSink = (line: string) => void;

export interface Logger {
  request(fields: RequestLogFields): void;
  info(fields: EventLogFields): void;
  warn(fields: EventLogFields): void;
  error(fields: EventLogFields): void;
}

export function createLogger(sink: LogSink = (l) => process.stdout.write(l + '\n')): Logger {
  const write = (level: string, kind: string, fields: object) => {
    sink(JSON.stringify({ t: new Date().toISOString(), level, kind, ...fields }));
  };
  return {
    request: (f) => write('info', 'request', f),
    info: (f) => write('info', 'event', f),
    warn: (f) => write('warn', 'event', f),
    error: (f) => write('error', 'event', f),
  };
}

/** 设备号的不可逆短 hash：HMAC-SHA256(secret, keyId) 取前 12 个十六进制字符。 */
export function deviceHash(secret: string, keyId: string): string {
  return createHmac('sha256', `log:${secret}`).update(keyId).digest('hex').slice(0, 12);
}

/** 订阅（原始交易号）的不可逆短 hash：同一个密钥、另一个前缀，和设备 hash 不会撞在一起。 */
export function subscriptionHash(secret: string, originalTransactionId: string): string {
  return createHmac('sha256', `log:${secret}`).update(`sub:${originalTransactionId}`).digest('hex').slice(0, 12);
}
