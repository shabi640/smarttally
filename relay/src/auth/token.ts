// 会话票：st2.<payload base64url>.<HMAC-SHA256 base64url>
// payload = {"v":2,"sub":"<key id>","env":"production|development","otid":"<原始交易号>","gen":<代>,"iat":秒,"exp":秒[,"up":"qwen"]}
// 只有本服务能签、能验（SESSION_SECRET 不出服务器）；App 把它当不透明字符串。
// 票绑着两样东西（RULINGS F8-46 第 4 层）：
//  · sub = 哪把设备钥匙——拿票来的每个请求都得再用这把钥匙签名（逐请求签名），别的设备拿到票也用不了；
//  · otid + gen = 哪笔订阅、它的第几代票——退款 / 撤销 / 到期的通知一到，这笔订阅的代数加一，之前发的票当场全部作废。
// 以前的 st1 票（没绑订阅）一律不认。
// 第三样（内地店面 + 通义千问，2026-11-24 起）：票只在上游是千问时多一格 `up: "qwen"`；没有 `up` = Anthropic。
// 所以千问总开关关着时发出的票与以前逐字节相同、旧票照常能用（旧票全是 Anthropic 的），不用升票的版本号。
// 带了 `up` 但值不是 "qwen" ⇒ 无效（Anthropic 那一路的票不写这一格，写了就是伪造或坏的）。

import { createHmac, timingSafeEqual } from 'node:crypto';
import type { AttestEnv, Upstream } from '../config.js';

const PREFIX = 'st2';

export interface SessionClaims {
  v: 2;
  sub: string;
  env: AttestEnv;
  otid: string;
  gen: number;
  iat: number;
  exp: number;
  /** 只在上游是千问时有（值只能是 "qwen"）；没有 = Anthropic。 */
  up?: 'qwen';
}

/** 这张票说它走哪家上游。没有 `up` = Anthropic。 */
export function upstreamOf(claims: SessionClaims): Upstream {
  return claims.up === 'qwen' ? 'qwen' : 'anthropic';
}

export type TokenCheck = { ok: true; claims: SessionClaims } | { ok: false; reason: 'invalid' | 'expired' };

function mac(secret: string, signingInput: string): Buffer {
  return createHmac('sha256', secret).update(signingInput).digest();
}

export function signSession(
  secret: string,
  bind: { sub: string; env: AttestEnv; otid: string; gen: number; up?: 'qwen' },
  nowSec: number,
  expSec: number,
): { token: string; claims: SessionClaims } {
  const claims: SessionClaims = { v: 2, sub: bind.sub, env: bind.env, otid: bind.otid, gen: bind.gen, iat: nowSec, exp: expSec };
  // 没有 `up` 就一个字节都不加（Anthropic 的票与以前逐字节相同）。
  if (bind.up === 'qwen') claims.up = 'qwen';
  const payload = Buffer.from(JSON.stringify(claims), 'utf8').toString('base64url');
  const signingInput = `${PREFIX}.${payload}`;
  return { token: `${signingInput}.${mac(secret, signingInput).toString('base64url')}`, claims };
}

export function verifySession(secret: string, token: string, nowSec: number): TokenCheck {
  const parts = token.split('.');
  if (parts.length !== 3 || parts[0] !== PREFIX) return { ok: false, reason: 'invalid' };
  const signingInput = `${parts[0]}.${parts[1]}`;
  const given = Buffer.from(parts[2]!, 'base64url');
  const want = mac(secret, signingInput);
  if (given.length !== want.length || !timingSafeEqual(given, want)) return { ok: false, reason: 'invalid' };
  let claims: SessionClaims;
  try {
    claims = JSON.parse(Buffer.from(parts[1]!, 'base64url').toString('utf8')) as SessionClaims;
  } catch {
    return { ok: false, reason: 'invalid' };
  }
  if (
    claims.v !== 2 ||
    typeof claims.sub !== 'string' ||
    typeof claims.otid !== 'string' ||
    claims.otid.length === 0 ||
    !Number.isSafeInteger(claims.gen) ||
    typeof claims.exp !== 'number' ||
    (Object.hasOwn(claims, 'up') && claims.up !== 'qwen')
  ) {
    return { ok: false, reason: 'invalid' };
  }
  if (nowSec >= claims.exp) return { ok: false, reason: 'expired' };
  return { ok: true, claims };
}

/** 常数时间比较两个字符串（开发旁路令牌用）。 */
export function safeEqualString(a: string, b: string): boolean {
  const ab = Buffer.from(a, 'utf8');
  const bb = Buffer.from(b, 'utf8');
  if (ab.length !== bb.length) {
    timingSafeEqual(ab, ab);
    return false;
  }
  return timingSafeEqual(ab, bb);
}
