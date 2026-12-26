// 测试用的 DER 编码器与 X.509 证书生成器（只够造 App Attest 的合成证书链）。
// node:crypto 不能签发证书，所以在这里手工拼 TBSCertificate 再用 crypto.sign 签。

import { sign, type KeyObject } from 'node:crypto';
import { encodeOidContent } from '../../src/attest/der.js';

const lenBytes = (n: number): number[] => {
  if (n < 0x80) return [n];
  const out: number[] = [];
  while (n > 0) {
    out.unshift(n & 0xff);
    n = Math.floor(n / 256);
  }
  return [0x80 | out.length, ...out];
};

export const tlv = (tag: number, content: Uint8Array): Buffer =>
  Buffer.concat([Buffer.from([tag, ...lenBytes(content.length)]), content]);
export const seq = (...items: Uint8Array[]) => tlv(0x30, Buffer.concat(items));
export const set = (...items: Uint8Array[]) => tlv(0x31, Buffer.concat(items));
export const oid = (s: string) => tlv(0x06, encodeOidContent(s));
export const octet = (b: Uint8Array) => tlv(0x04, b);
export const bitString = (b: Uint8Array) => tlv(0x03, Buffer.concat([Buffer.from([0]), b]));
export const utf8 = (s: string) => tlv(0x0c, Buffer.from(s, 'utf8'));
export const bool = (v: boolean) => tlv(0x01, Buffer.from([v ? 0xff : 0x00]));
export const explicit = (n: number, content: Uint8Array) => tlv(0xa0 | n, content);
export const integer = (n: bigint | number) => {
  let v = BigInt(n);
  const bytes: number[] = [];
  do {
    bytes.unshift(Number(v & 0xffn));
    v >>= 8n;
  } while (v > 0n);
  if (bytes[0]! & 0x80) bytes.unshift(0);
  return tlv(0x02, Buffer.from(bytes));
};
const utcTime = (d: Date) => {
  const p = (n: number) => String(n).padStart(2, '0');
  const s = `${p(d.getUTCFullYear() % 100)}${p(d.getUTCMonth() + 1)}${p(d.getUTCDate())}${p(d.getUTCHours())}${p(d.getUTCMinutes())}${p(d.getUTCSeconds())}Z`;
  return tlv(0x17, Buffer.from(s, 'ascii'));
};
const name = (cn: string) => seq(set(seq(oid('2.5.4.3'), utf8(cn))));

export function extension(extOid: string, value: Uint8Array, critical = false): Buffer {
  return critical ? seq(oid(extOid), bool(true), octet(value)) : seq(oid(extOid), octet(value));
}

export interface CertSpec {
  serial: number;
  subjectCN: string;
  issuerCN: string;
  publicKey: KeyObject;
  signerKey: KeyObject; // 颁发者私钥
  hash: 'sha256' | 'sha384';
  isCA: boolean;
  notBefore: Date;
  notAfter: Date;
  extraExtensions?: Buffer[];
}

const SIG_OID = { sha256: '1.2.840.10045.4.3.2', sha384: '1.2.840.10045.4.3.3' } as const;

export function makeCert(spec: CertSpec): Buffer {
  const sigAlg = seq(oid(SIG_OID[spec.hash]));
  const spki = spec.publicKey.export({ type: 'spki', format: 'der' });
  const basicConstraints = extension('2.5.29.19', spec.isCA ? seq(bool(true)) : seq(), true);
  const exts = [basicConstraints, ...(spec.extraExtensions ?? [])];
  const tbs = seq(
    explicit(0, integer(2)),
    integer(spec.serial),
    sigAlg,
    name(spec.issuerCN),
    seq(utcTime(spec.notBefore), utcTime(spec.notAfter)),
    name(spec.subjectCN),
    spki,
    explicit(3, seq(...exts)),
  );
  const signature = sign(spec.hash, tbs, spec.signerKey);
  return seq(tbs, sigAlg, bitString(signature));
}

export const toPem = (der: Buffer) =>
  `-----BEGIN CERTIFICATE-----\n${der.toString('base64').replace(/(.{64})/g, '$1\n')}\n-----END CERTIFICATE-----\n`;
