// 逐请求签名（RULINGS F8-46 第 1 层；PROTOCOL §8.0）：掌柜端点的**每一个**请求都带一份 App Attest assertion。
// 被签的那串字节（clientData）不由 App 上传，而是服务器照同一个写法、用自己眼前这次请求的东西重新拼出来——
// 方法、路径、请求体的摘要、会话票的摘要、时间戳。拼出来的和 App 签的不是同一串，签名就验不过。
// assertion 里自带的计数器由设备钥匙那一侧每签一次加一，服务器只收严格变大的（见 store.advanceCounter）：同一份签名用不了第二次。

import { createHash } from 'node:crypto';

export const REQUEST_SIGNATURE_VERSION = 'ST-RELAY-REQ-1';
export const HEADER_ASSERTION = 'x-st-assertion';
export const HEADER_TIMESTAMP = 'x-st-timestamp';

const hex = (data: Uint8Array | string) => createHash('sha256').update(data).digest('hex');

/**
 * clientData = UTF-8(「版本\n方法\n路径\nSHA256(请求体)\nSHA256(会话票)\n时间戳毫秒」)，摘要是小写十六进制。
 * App 把它的 SHA-256 作为 clientDataHash 交给 generateAssertion。
 */
export function requestClientData(method: string, path: string, body: Uint8Array, token: string, timestampMs: string): Buffer {
  return Buffer.from([REQUEST_SIGNATURE_VERSION, method.toUpperCase(), path, hex(body), hex(Buffer.from(token, 'utf8')), timestampMs].join('\n'), 'utf8');
}

/** 时间戳头：十进制毫秒，不带符号、不带小数。不合规返回 undefined。 */
export function parseTimestamp(raw: string | undefined): number | undefined {
  if (raw === undefined || !/^[0-9]{10,16}$/.test(raw)) return undefined;
  const n = Number(raw);
  return Number.isSafeInteger(n) ? n : undefined;
}
