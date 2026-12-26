// 苹果签名的 JWS（StoreKit 2 的交易 / 续订信息、App Store Server API 的回包、服务器通知的 signedPayload）的校验。
// 只用 Node 自带的 crypto，没有第三方依赖。任何一步不过都抛 JwsError——调用方一律当「验不过」拒绝。
//
// 校验的东西（与苹果自己的 app-store-server-library 同一套步骤；那套步骤是凭对它的了解写的，
// 没有拿真实的苹果 JWS 对过——见 README「首次联调」）：
//  1. 紧凑格式三段；头里 alg 必须是 ES256，x5c 必须正好三张证书（叶 ← 中间 ← 根）；
//  2. x5c 里的根证书必须与服务器配置的那张（Apple Root CA - G3，指纹钉在配置里）逐字节相同；
//  3. 叶证书由中间证书签发、中间证书由根签发，中间证书是 CA，三张都在有效期内（按服务器此刻的时间）；
//  4. 叶证书带苹果的标记扩展 1.2.840.113635.100.6.11.1，中间证书带 1.2.840.113635.100.6.2.1
//     （没有这两条，任何一张能链到同一个苹果根的别的用途的证书都能冒充）；
//  5. 用叶证书的公钥（P-256）按 ES256 验「头.体」的签名（签名是 R‖S 共 64 字节）。
// 没做：OCSP / 吊销查询（要连苹果的 OCSP 服务）。苹果的中间证书或叶证书被吊销这件事，本服务发现不了。

import { X509Certificate, createHash, verify as cryptoVerify } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { findExtension } from '../attest/der.js';
import { CLOCK_SKEW_MS } from '../attest/appAttest.js';

export class JwsError extends Error {}

/** 叶证书上的苹果标记扩展。 */
export const OID_APPLE_JWS_LEAF = '1.2.840.113635.100.6.11.1';
/** 中间证书（Apple Worldwide Developer Relations）上的苹果标记扩展。 */
export const OID_APPLE_WWDR_INTERMEDIATE = '1.2.840.113635.100.6.2.1';

/** 一份 JWS 最多多大（字符数）。服务器通知的 signedPayload 里还套着两份 JWS，所以给得比单张交易宽。 */
export const MAX_TRANSACTION_JWS_CHARS = 32 * 1024;
export const MAX_NOTIFICATION_JWS_CHARS = 192 * 1024;

const B64URL = /^[A-Za-z0-9_-]+$/;
const B64STD = /^[A-Za-z0-9+/]+={0,2}$/;

export function loadAppStoreRootCa(path: string, expectedSha256?: string): X509Certificate {
  const cert = new X509Certificate(readFileSync(path));
  if (expectedSha256) {
    const want = expectedSha256.replaceAll(':', '').toLowerCase();
    const got = cert.fingerprint256.replaceAll(':', '').toLowerCase();
    if (want !== got) throw new JwsError(`根证书指纹不符：期望 ${want}，实际 ${got}`);
  }
  return cert;
}

function inValidity(cert: X509Certificate, now: Date): boolean {
  const from = new Date(cert.validFrom).getTime() - CLOCK_SKEW_MS;
  const to = new Date(cert.validTo).getTime() + CLOCK_SKEW_MS;
  const t = now.getTime();
  return t >= from && t <= to;
}

function hasExtension(cert: X509Certificate, oid: string): boolean {
  try {
    return findExtension(new Uint8Array(cert.raw), oid) !== undefined;
  } catch {
    return false;
  }
}

/**
 * 验一份苹果签名的 JWS，返回体（已确认是 JSON 对象）。验不过抛 JwsError。
 * 错误信息只写本服务自己的固定文字，不带 JWS 里的任何内容（它会进日志）。
 */
export function verifyAppleJws(jws: string, rootCa: X509Certificate, now: Date, maxChars = MAX_TRANSACTION_JWS_CHARS): Record<string, unknown> {
  if (typeof jws !== 'string' || jws.length === 0 || jws.length > maxChars) throw new JwsError('JWS 为空或太长');
  const parts = jws.split('.');
  if (parts.length !== 3 || !parts.every((p) => p.length > 0 && B64URL.test(p))) throw new JwsError('JWS 不是紧凑格式的三段');
  const [h, p, s] = parts as [string, string, string];

  let header: unknown;
  try {
    header = JSON.parse(Buffer.from(h, 'base64url').toString('utf8'));
  } catch {
    throw new JwsError('JWS 头不是 JSON');
  }
  if (typeof header !== 'object' || header === null || Array.isArray(header)) throw new JwsError('JWS 头不是对象');
  const { alg, x5c } = header as { alg?: unknown; x5c?: unknown };
  if (alg !== 'ES256') throw new JwsError('JWS 的 alg 不是 ES256');
  if (!Array.isArray(x5c) || x5c.length !== 3 || !x5c.every((c) => typeof c === 'string' && c.length <= 8192 && B64STD.test(c))) {
    throw new JwsError('x5c 应正好有三张证书');
  }

  let leaf: X509Certificate, intermediate: X509Certificate, presentedRoot: X509Certificate;
  try {
    [leaf, intermediate, presentedRoot] = (x5c as string[]).map((c) => new X509Certificate(Buffer.from(c, 'base64'))) as [
      X509Certificate,
      X509Certificate,
      X509Certificate,
    ];
  } catch {
    throw new JwsError('x5c 里的证书解析失败');
  }
  // 根：必须就是配置里钉住的那一张。之后的链只对着配置的根验，不信 JWS 自带的那张。
  if (!Buffer.from(presentedRoot.raw).equals(Buffer.from(rootCa.raw))) throw new JwsError('x5c 的根证书不是信任的苹果根证书');
  if (!intermediate.ca) throw new JwsError('中间证书不是 CA');
  if (!intermediate.checkIssued(rootCa) || !intermediate.verify(rootCa.publicKey)) {
    throw new JwsError('中间证书不是由信任的根证书签发');
  }
  if (!leaf.checkIssued(intermediate) || !leaf.verify(intermediate.publicKey)) {
    throw new JwsError('叶证书不是由中间证书签发');
  }
  if (!inValidity(rootCa, now)) throw new JwsError('根证书不在有效期内');
  if (!inValidity(intermediate, now)) throw new JwsError('中间证书不在有效期内');
  if (!inValidity(leaf, now)) throw new JwsError('叶证书不在有效期内');
  if (!hasExtension(intermediate, OID_APPLE_WWDR_INTERMEDIATE)) throw new JwsError('中间证书缺苹果的标记扩展');
  if (!hasExtension(leaf, OID_APPLE_JWS_LEAF)) throw new JwsError('叶证书缺苹果的标记扩展');

  const jwk = leaf.publicKey.export({ format: 'jwk' });
  if (jwk.kty !== 'EC' || jwk.crv !== 'P-256') throw new JwsError('叶证书的公钥不是 P-256');
  const signature = Buffer.from(s, 'base64url');
  if (signature.length !== 64) throw new JwsError('签名长度不对');
  let ok = false;
  try {
    ok = cryptoVerify('sha256', Buffer.from(`${h}.${p}`, 'ascii'), { key: leaf.publicKey, dsaEncoding: 'ieee-p1363' }, signature);
  } catch {
    ok = false;
  }
  if (!ok) throw new JwsError('JWS 签名无效');

  let payload: unknown;
  try {
    payload = JSON.parse(Buffer.from(p, 'base64url').toString('utf8'));
  } catch {
    throw new JwsError('JWS 的体不是 JSON');
  }
  if (typeof payload !== 'object' || payload === null || Array.isArray(payload)) throw new JwsError('JWS 的体不是对象');
  return payload as Record<string, unknown>;
}

/** 十六进制的 SHA-256（建会话时把订阅凭据绑进设备签名用，PROTOCOL §5）。 */
export function sha256Hex(data: string | Uint8Array): string {
  return createHash('sha256').update(data).digest('hex');
}
