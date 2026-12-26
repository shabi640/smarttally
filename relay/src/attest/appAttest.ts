// Apple App Attest 的服务端校验。步骤照苹果文档
// 「Validating apps that connect to your server」逐项做，编号对应文档里的步骤。
// 证书链终点（根证书）由调用方传入：生产是 Apple App Attestation Root CA，测试用自造的根。

import { X509Certificate, createHash, createPublicKey, verify as cryptoVerify, type KeyObject } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { asBytes, decodeCbor, mapGet } from './cbor.js';
import { findExtension, parseAppAttestNonceExtension } from './der.js';
import type { AttestEnv } from '../config.js';

export const APP_ATTEST_NONCE_OID = '1.2.840.113635.100.8.2';

// authData 里的 aaguid：开发环境是 "appattestdevelop"，生产环境是 "appattest" 后跟 7 个 0x00。
const AAGUID_DEVELOPMENT = Buffer.from('appattestdevelop', 'ascii');
const AAGUID_PRODUCTION = Buffer.concat([Buffer.from('appattest', 'ascii'), Buffer.alloc(7)]);

export class AttestError extends Error {}

export const sha256 = (...parts: Uint8Array[]): Buffer => {
  const h = createHash('sha256');
  for (const p of parts) h.update(p);
  return h.digest();
};

export interface AttestationResult {
  publicKeySpkiDer: Buffer; // 设备公钥（SPKI DER），之后验 assertion 用
  environment: AttestEnv;
  receipt: Buffer | undefined;
}

export interface VerifyAttestationInput {
  keyId: Buffer; // 32 字节：App 端 generateKey 返回的 base64 解码后的值
  attestationObject: Uint8Array;
  clientDataHash: Buffer; // = SHA256(挑战字符串的 UTF-8 字节)
  appId: string; // <TeamID>.<bundle id>
  allowedEnvs: readonly AttestEnv[];
  rootCa: X509Certificate;
  now: Date;
}

export function loadRootCa(path: string, expectedSha256?: string): X509Certificate {
  const cert = new X509Certificate(readFileSync(path));
  if (expectedSha256) {
    const want = expectedSha256.replaceAll(':', '').toLowerCase();
    const got = cert.fingerprint256.replaceAll(':', '').toLowerCase();
    if (want !== got) {
      throw new AttestError(`根证书指纹不符：期望 ${want}，实际 ${got}`);
    }
  }
  return cert;
}

// 证书有效期比较时容忍的时钟偏差（服务器与苹果签发时钟不完全一致）。
export const CLOCK_SKEW_MS = 5 * 60 * 1000;

function checkValidity(cert: X509Certificate, now: Date, what: string) {
  const from = new Date(cert.validFrom).getTime() - CLOCK_SKEW_MS;
  const to = new Date(cert.validTo).getTime() + CLOCK_SKEW_MS;
  const t = now.getTime();
  if (!(t >= from && t <= to)) throw new AttestError(`${what} 不在有效期内`);
}

/** 把证书公钥（EC P-256）导出成 65 字节的未压缩点 0x04‖X‖Y。 */
function uncompressedPoint(key: KeyObject): Buffer {
  const jwk = key.export({ format: 'jwk' });
  if (jwk.kty !== 'EC' || jwk.crv !== 'P-256' || !jwk.x || !jwk.y) throw new AttestError('凭证证书的公钥不是 P-256');
  const x = Buffer.from(jwk.x, 'base64url');
  const y = Buffer.from(jwk.y, 'base64url');
  if (x.length !== 32 || y.length !== 32) throw new AttestError('公钥坐标长度不对');
  return Buffer.concat([Buffer.from([0x04]), x, y]);
}

export function verifyAttestation(input: VerifyAttestationInput): AttestationResult {
  let obj;
  try {
    obj = decodeCbor(input.attestationObject);
  } catch {
    throw new AttestError('attestation 不是合法的 CBOR');
  }
  let fmt, attStmt, authData: Uint8Array, x5c;
  try {
    fmt = mapGet(obj, 'fmt');
    attStmt = mapGet(obj, 'attStmt');
    authData = asBytes(mapGet(obj, 'authData'), 'authData');
    x5c = mapGet(attStmt, 'x5c');
  } catch {
    throw new AttestError('attestation 缺字段');
  }
  if (fmt !== 'apple-appattest') throw new AttestError('fmt 不是 apple-appattest');
  if (!Array.isArray(x5c) || x5c.length !== 2) throw new AttestError('x5c 应正好有两张证书');
  const receiptRaw = mapGet(attStmt, 'receipt');
  const receipt = receiptRaw instanceof Uint8Array ? Buffer.from(receiptRaw) : undefined;

  // 1. 证书链：x5c[0] 凭证证书 ← x5c[1] 中间证书 ← 根证书。
  let leaf: X509Certificate, intermediate: X509Certificate;
  try {
    leaf = new X509Certificate(asBytes(x5c[0]!, 'x5c[0]'));
    intermediate = new X509Certificate(asBytes(x5c[1]!, 'x5c[1]'));
  } catch {
    throw new AttestError('x5c 里的证书解析失败');
  }
  const root = input.rootCa;
  if (!intermediate.ca) throw new AttestError('中间证书不是 CA');
  if (!intermediate.checkIssued(root) || !intermediate.verify(root.publicKey)) {
    throw new AttestError('中间证书不是由信任的根证书签发');
  }
  if (!leaf.checkIssued(intermediate) || !leaf.verify(intermediate.publicKey)) {
    throw new AttestError('凭证证书不是由中间证书签发');
  }
  checkValidity(root, input.now, '根证书');
  checkValidity(intermediate, input.now, '中间证书');
  checkValidity(leaf, input.now, '凭证证书');

  // 2–4. nonce = SHA256(authData ‖ clientDataHash)，必须等于凭证证书里 OID 1.2.840.113635.100.8.2 扩展的值。
  const nonce = sha256(authData, input.clientDataHash);
  let extValue: Uint8Array | undefined;
  let certNonce: Uint8Array;
  try {
    extValue = findExtension(new Uint8Array(leaf.raw), APP_ATTEST_NONCE_OID);
    if (!extValue) throw new AttestError('凭证证书缺 nonce 扩展');
    certNonce = parseAppAttestNonceExtension(extValue);
  } catch (e) {
    if (e instanceof AttestError) throw e;
    throw new AttestError('nonce 扩展解析失败');
  }
  if (!nonce.equals(certNonce)) throw new AttestError('nonce 不符');

  // 5. 凭证证书公钥的 SHA256 必须等于 key id。
  const pubKeyHash = sha256(uncompressedPoint(leaf.publicKey));
  if (!pubKeyHash.equals(input.keyId)) throw new AttestError('公钥哈希与 key id 不符');

  // authData = rpIdHash(32) ‖ flags(1) ‖ signCount(4) ‖ aaguid(16) ‖ credIdLen(2) ‖ credentialId ‖ COSE 公钥
  if (authData.length < 55) throw new AttestError('authData 太短');
  const ad = Buffer.from(authData);
  // 6. rpIdHash = SHA256(App ID)。
  if (!ad.subarray(0, 32).equals(sha256(Buffer.from(input.appId, 'utf8')))) throw new AttestError('rpIdHash 与 App ID 不符');
  // 7. 计数器必须为 0。
  if (ad.readUInt32BE(33) !== 0) throw new AttestError('计数器不为 0');
  // 8. aaguid 区分开发 / 生产环境。
  const aaguid = ad.subarray(37, 53);
  let environment: AttestEnv;
  if (aaguid.equals(AAGUID_PRODUCTION)) environment = 'production';
  else if (aaguid.equals(AAGUID_DEVELOPMENT)) environment = 'development';
  else throw new AttestError('aaguid 无法识别');
  if (!input.allowedEnvs.includes(environment)) throw new AttestError(`本服务不接受 ${environment} 环境的设备`);
  // 9. credentialId 必须等于 key id。
  const credIdLen = ad.readUInt16BE(53);
  if (ad.length < 55 + credIdLen) throw new AttestError('authData 里的 credentialId 被截断');
  if (!ad.subarray(55, 55 + credIdLen).equals(input.keyId)) throw new AttestError('credentialId 与 key id 不符');

  return {
    publicKeySpkiDer: leaf.publicKey.export({ type: 'spki', format: 'der' }),
    environment,
    receipt,
  };
}

export interface VerifyAssertionInput {
  assertion: Uint8Array;
  clientData: Uint8Array; // App 签名时用的原始 clientData 字节
  publicKeySpkiDer: Buffer;
  previousCounter: number;
  appId: string;
}

export function verifyAssertion(input: VerifyAssertionInput): { counter: number } {
  let signature: Uint8Array, authenticatorData: Uint8Array;
  try {
    const obj = decodeCbor(input.assertion);
    signature = asBytes(mapGet(obj, 'signature'), 'signature');
    authenticatorData = asBytes(mapGet(obj, 'authenticatorData'), 'authenticatorData');
  } catch {
    throw new AttestError('assertion 不是合法的 CBOR 或缺字段');
  }
  // 1–3. nonce = SHA256(authenticatorData ‖ SHA256(clientData))；用登记时存的公钥验签（ECDSA P-256 / SHA-256）。
  const clientDataHash = sha256(input.clientData);
  const nonce = sha256(authenticatorData, clientDataHash);
  let ok = false;
  try {
    const key = createPublicKey({ key: input.publicKeySpkiDer, format: 'der', type: 'spki' });
    ok = cryptoVerify('sha256', nonce, { key, dsaEncoding: 'der' }, signature);
  } catch {
    ok = false;
  }
  if (!ok) throw new AttestError('assertion 签名无效');
  if (authenticatorData.length < 37) throw new AttestError('authenticatorData 太短');
  const ad = Buffer.from(authenticatorData);
  // 4. rpIdHash = SHA256(App ID)。
  if (!ad.subarray(0, 32).equals(sha256(Buffer.from(input.appId, 'utf8')))) throw new AttestError('rpIdHash 与 App ID 不符');
  // 5. 计数器必须严格大于上次存的值。
  const counter = ad.readUInt32BE(33);
  if (counter <= input.previousCounter) throw new AttestError('计数器没有递增');
  return { counter };
}
