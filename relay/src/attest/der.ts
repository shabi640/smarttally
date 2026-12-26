// 最小 DER 读取器：只用来从 X.509 证书里找出一个扩展（App Attest 的 nonce 扩展）。
// 证书本身的签名、有效期、颁发关系都交给 node:crypto 的 X509Certificate 校验，这里不重复。

export class DerError extends Error {}

export interface DerNode {
  tag: number; // 首字节（含 class / constructed 位）
  start: number; // 内容起点（在原 buffer 里的偏移）
  end: number; // 内容终点（不含）
}

export function readNode(buf: Uint8Array, offset: number, limit = buf.length): DerNode & { next: number } {
  if (offset + 2 > limit) throw new DerError('DER 截断');
  const tag = buf[offset]!;
  if ((tag & 0x1f) === 0x1f) throw new DerError('不支持多字节 tag');
  let pos = offset + 1;
  let len = buf[pos++]!;
  if (len & 0x80) {
    const n = len & 0x7f;
    if (n === 0 || n > 4) throw new DerError('不支持的 DER 长度');
    if (pos + n > limit) throw new DerError('DER 截断');
    len = 0;
    for (let i = 0; i < n; i++) len = len * 256 + buf[pos++]!;
  }
  const end = pos + len;
  if (end > limit) throw new DerError('DER 长度越界');
  return { tag, start: pos, end, next: end };
}

export function children(buf: Uint8Array, node: DerNode): DerNode[] {
  const out: DerNode[] = [];
  let pos = node.start;
  while (pos < node.end) {
    const c = readNode(buf, pos, node.end);
    out.push(c);
    pos = c.next;
  }
  return out;
}

/** 把点分 OID 编成 DER 内容字节（不含 tag 与长度）。 */
export function encodeOidContent(oid: string): Uint8Array {
  const parts = oid.split('.').map((p) => Number(p));
  if (parts.length < 2) throw new DerError('OID 至少两段');
  const bytes: number[] = [parts[0]! * 40 + parts[1]!];
  for (const p of parts.slice(2)) {
    const stack: number[] = [p & 0x7f];
    let v = Math.floor(p / 128);
    while (v > 0) {
      stack.unshift((v & 0x7f) | 0x80);
      v = Math.floor(v / 128);
    }
    bytes.push(...stack);
  }
  return Uint8Array.from(bytes);
}

function equalBytes(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false;
  return true;
}

/**
 * 在证书 DER 里找指定 OID 的扩展，返回 extnValue（OCTET STRING）的内容字节；找不到返回 undefined。
 * Certificate ::= SEQUENCE { tbsCertificate, signatureAlgorithm, signatureValue }
 * TBSCertificate 的 extensions 在 [3] EXPLICIT 里。
 */
export function findExtension(certDer: Uint8Array, oid: string): Uint8Array | undefined {
  const want = encodeOidContent(oid);
  const cert = readNode(certDer, 0);
  if (cert.tag !== 0x30 || cert.next !== certDer.length) throw new DerError('证书不是一个完整的 SEQUENCE');
  const [tbs] = children(certDer, cert);
  if (!tbs || tbs.tag !== 0x30) throw new DerError('缺 TBSCertificate');
  const extWrapper = children(certDer, tbs).find((n) => n.tag === 0xa3);
  if (!extWrapper) return undefined;
  const [extSeq] = children(certDer, extWrapper);
  if (!extSeq || extSeq.tag !== 0x30) throw new DerError('extensions 结构不对');
  for (const ext of children(certDer, extSeq)) {
    const parts = children(certDer, ext);
    const oidNode = parts[0];
    if (!oidNode || oidNode.tag !== 0x06) continue;
    if (!equalBytes(certDer.subarray(oidNode.start, oidNode.end), want)) continue;
    const value = parts[parts.length - 1];
    if (!value || value.tag !== 0x04) throw new DerError('扩展值不是 OCTET STRING');
    return certDer.slice(value.start, value.end);
  }
  return undefined;
}

/**
 * App Attest 的 nonce 扩展（OID 1.2.840.113635.100.8.2）的值：
 * SEQUENCE { [1] EXPLICIT OCTET STRING nonce }，取出那个 32 字节。
 */
export function parseAppAttestNonceExtension(value: Uint8Array): Uint8Array {
  const seq = readNode(value, 0);
  if (seq.tag !== 0x30 || seq.next !== value.length) throw new DerError('nonce 扩展不是 SEQUENCE');
  const tagged = children(value, seq).find((n) => n.tag === 0xa1);
  if (!tagged) throw new DerError('nonce 扩展缺 [1]');
  const [octet] = children(value, tagged);
  if (!octet || octet.tag !== 0x04) throw new DerError('nonce 不是 OCTET STRING');
  return value.slice(octet.start, octet.end);
}
