// 无状态挑战：挑战本身带过期时间，并用服务器密钥签名；发挑战时什么都不存，
// 只有「被用掉」时才在 SQLite 里记一笔（到过期为止），用来保证一次性。
// 这样没有「同时存活的挑战」这个全局名额可被占满（复审 · 中 5）。
//
// 格式：base64url( 版本 1 字节 ‖ 过期时间毫秒 8 字节大端 ‖ 随机 16 字节 ‖ HMAC-SHA256(前 25 字节) 32 字节 )，共 57 字节 → 76 个字符。

import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';

const VERSION = 1;
const BODY_LEN = 1 + 8 + 16;
const TOTAL_LEN = BODY_LEN + 32;

const keyFor = (secret: string) => `challenge:${secret}`;

export function issueChallenge(secret: string, nowMs: number, ttlMs: number): { challenge: string; expiresAtMs: number } {
  const expiresAtMs = nowMs + ttlMs;
  const body = Buffer.alloc(BODY_LEN);
  body[0] = VERSION;
  body.writeBigUInt64BE(BigInt(expiresAtMs), 1);
  randomBytes(16).copy(body, 9);
  const mac = createHmac('sha256', keyFor(secret)).update(body).digest();
  return { challenge: Buffer.concat([body, mac]).toString('base64url'), expiresAtMs };
}

/** 签名对、没过期才返回过期时间；否则 undefined。是否「用过」由调用方查。 */
export function checkChallenge(secret: string, challenge: string, nowMs: number): number | undefined {
  if (challenge.length > 128 || !/^[A-Za-z0-9_-]+$/.test(challenge)) return undefined;
  const raw = Buffer.from(challenge, 'base64url');
  if (raw.length !== TOTAL_LEN || raw[0] !== VERSION) return undefined;
  const body = raw.subarray(0, BODY_LEN);
  const want = createHmac('sha256', keyFor(secret)).update(body).digest();
  if (!timingSafeEqual(want, raw.subarray(BODY_LEN))) return undefined;
  const expiresAtMs = Number(body.readBigUInt64BE(1));
  if (nowMs >= expiresAtMs) return undefined;
  return expiresAtMs;
}
