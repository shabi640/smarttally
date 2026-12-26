// 最小 CBOR 解码器（RFC 8949），只够读 App Attest 的 attestation 对象与 assertion。
// 支持：无符号 / 负整数、字节串、文本串、数组、map、tag（透明跳过）、false/true/null/undefined、半 / 单 / 双精度浮点。
// 不支持不定长编码（App Attest 不用）；嵌套深度与长度都有上限，防恶意输入。

export type CborValue =
  | number
  | bigint
  | string
  | Uint8Array
  | boolean
  | null
  | undefined
  | CborValue[]
  | Map<CborValue, CborValue>;

export class CborError extends Error {}

const MAX_DEPTH = 16;

export function decodeCbor(input: Uint8Array): CborValue {
  const view = new DataView(input.buffer, input.byteOffset, input.byteLength);
  let pos = 0;

  const need = (n: number) => {
    if (pos + n > input.length) throw new CborError('CBOR 数据被截断');
  };

  const readArg = (info: number): number | bigint => {
    if (info < 24) return info;
    if (info === 24) {
      need(1);
      return input[pos++]!;
    }
    if (info === 25) {
      need(2);
      const v = view.getUint16(pos);
      pos += 2;
      return v;
    }
    if (info === 26) {
      need(4);
      const v = view.getUint32(pos);
      pos += 4;
      return v;
    }
    if (info === 27) {
      need(8);
      const v = view.getBigUint64(pos);
      pos += 8;
      return v <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(v) : v;
    }
    throw new CborError('不支持的 CBOR 长度编码（不定长或保留值）');
  };

  const readLen = (info: number): number => {
    const n = readArg(info);
    if (typeof n === 'bigint' || n > input.length) throw new CborError('CBOR 长度超出数据范围');
    return n;
  };

  const readItem = (depth: number): CborValue => {
    if (depth > MAX_DEPTH) throw new CborError('CBOR 嵌套过深');
    need(1);
    const initial = input[pos++]!;
    const major = initial >> 5;
    const info = initial & 0x1f;
    switch (major) {
      case 0:
        return readArg(info);
      case 1: {
        const n = readArg(info);
        return typeof n === 'bigint' ? -1n - n : -1 - n;
      }
      case 2: {
        const len = readLen(info);
        need(len);
        const out = input.slice(pos, pos + len);
        pos += len;
        return out;
      }
      case 3: {
        const len = readLen(info);
        need(len);
        const out = new TextDecoder('utf-8', { fatal: true }).decode(input.subarray(pos, pos + len));
        pos += len;
        return out;
      }
      case 4: {
        const len = readLen(info);
        const arr: CborValue[] = [];
        for (let i = 0; i < len; i++) arr.push(readItem(depth + 1));
        return arr;
      }
      case 5: {
        const len = readLen(info);
        const map = new Map<CborValue, CborValue>();
        for (let i = 0; i < len; i++) {
          const k = readItem(depth + 1);
          map.set(k, readItem(depth + 1));
        }
        return map;
      }
      case 6:
        readArg(info); // tag 号，忽略
        return readItem(depth + 1);
      default: {
        // major 7
        if (info === 20) return false;
        if (info === 21) return true;
        if (info === 22) return null;
        if (info === 23) return undefined;
        if (info === 25) {
          need(2);
          const v = halfToFloat(view.getUint16(pos));
          pos += 2;
          return v;
        }
        if (info === 26) {
          need(4);
          const v = view.getFloat32(pos);
          pos += 4;
          return v;
        }
        if (info === 27) {
          need(8);
          const v = view.getFloat64(pos);
          pos += 8;
          return v;
        }
        throw new CborError('不支持的 CBOR 简单值');
      }
    }
  };

  const value = readItem(0);
  if (pos !== input.length) throw new CborError('CBOR 数据末尾有多余字节');
  return value;
}

function halfToFloat(h: number): number {
  const s = h & 0x8000 ? -1 : 1;
  const e = (h >> 10) & 0x1f;
  const f = h & 0x3ff;
  if (e === 0) return s * 2 ** -14 * (f / 1024);
  if (e === 31) return f ? NaN : s * Infinity;
  return s * 2 ** (e - 15) * (1 + f / 1024);
}

/** 从 CBOR map 里按文本键取值。 */
export function mapGet(m: CborValue, key: string): CborValue {
  if (!(m instanceof Map)) throw new CborError('期望 CBOR map');
  return m.get(key);
}

export function asBytes(v: CborValue, what: string): Uint8Array {
  if (!(v instanceof Uint8Array)) throw new CborError(`${what} 应是字节串`);
  return v;
}
