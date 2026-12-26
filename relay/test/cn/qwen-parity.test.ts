// 内地店面 + 通义千问 · U2：对拍守门——「其他地区行为一点不变」。
// 把 review2/fixtures/ 里全部 *.body.json（App 的真代码写出来的请求体）逐份打进去，Anthropic 假上游收到的**原始字节**（不是解析后的对象）与请求头，
// 在三种情形下必须逐字节相同：
//   A. QWEN_ENABLED=false（今天的样子）；
//   B. QWEN_ENABLED=true，开发旁路配成 anthropic；
//   C. QWEN_ENABLED=true，真的换票、订阅的店面是 GBR（走 Anthropic 的票），带逐请求签名。
// 另：硬闸计数那一发（count_tokens）的请求体同样逐字节相同；千问假上游在这三种情形里一次都没被调到。
// 不碰真的 Anthropic、没有任何真 key。

import { readdirSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { FakeDevice, makePki, type TestPki } from '../helpers/device.js';
import type { Recorded } from '../helpers/fakeUpstream.js';
import { BYPASS, makeHarness, TEST_APP_ID, TEST_OTID, type Harness } from '../helpers/harness.js';
import { toolsBody } from './qwen-helpers.js';

const FIXTURES = fileURLToPath(new URL('../review2/fixtures/', import.meta.url));
const names = readdirSync(FIXTURES).filter((f) => f.endsWith('.body.json')).sort();

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
const open: Harness[] = [];
afterEach(async () => {
  for (const x of open.splice(0)) await x.close();
});

/** 主机名不同（假上游的端口），别的请求头要逐个相同。 */
const headersOf = (c: Recorded) => Object.fromEntries(Object.entries(c.headers).filter(([k]) => k !== 'host'));

interface Sent {
  status: number;
  upstream: Recorded[];
  counts: Recorded[];
  qwenCalls: number;
}

type Variant = 'A' | 'B' | 'C';
async function run(variant: Variant, raws: string[]): Promise<Sent[]> {
  const env: Record<string, string> =
    variant === 'A' ? { DEV_BYPASS_TOKEN: BYPASS } : variant === 'B' ? { DEV_BYPASS_TOKEN: BYPASS, QWEN_ENABLED: 'true', DEV_BYPASS_UPSTREAM: 'anthropic' } : { QWEN_ENABLED: 'true' };
  const h = await makeHarness(env, { pki });
  open.push(h);
  let session: { dev: FakeDevice; otid: string; token: string } | undefined;
  if (variant === 'C') {
    const dev = new FakeDevice(pki, TEST_APP_ID);
    expect((await h.register(dev)).status).toBe(201);
    h.appStore.active(TEST_OTID, { storefront: 'GBR' });
    const res = await h.openSession(dev, h.txJws(TEST_OTID, { storefront: 'GBR' }));
    const body = (await res.json()) as { token: string; upstream_region: string };
    expect(body.upstream_region).toBe('us');
    session = { dev, otid: TEST_OTID, token: body.token };
  }
  const sent: Sent[] = [];
  for (const raw of raws) {
    const before = { m: h.upstream.messageCalls().length, c: h.upstream.countCalls().length };
    const res = session ? await h.signedKeeper(session, raw) : await h.keeper(raw);
    sent.push({
      status: res.status,
      upstream: h.upstream.messageCalls().slice(before.m),
      counts: h.upstream.countCalls().slice(before.c),
      qwenCalls: h.qwenUpstream?.calls.length ?? 0,
    });
  }
  return sent;
}

describe('其他地区行为一点不变：Anthropic 假上游收到的原始字节与 QWEN_ENABLED=false 时逐字节相同', () => {
  it('review2/fixtures 里确实有这些请求体样本（别读空了就「一样」）', () => {
    expect(names.length).toBeGreaterThanOrEqual(9); // 2026-11-24：extract 两份 + tools 七份
    expect(names).toContain('tools-round1.body.json');
    expect(names).toContain('extract-one.body.json');
  });

  it('全部样本 × 三种情形：状态码、请求体原始字节、请求头逐一相同；千问假上游 0 次调用', async () => {
    const raws = names.map((n) => readFileSync(`${FIXTURES}${n}`, 'utf8'));
    const a = await run('A', raws);
    const b = await run('B', raws);
    const c = await run('C', raws);
    for (const [i, name] of names.entries()) {
      for (const [label, other] of [['B 开着 + 旁路 anthropic', b], ['C 开着 + GBR 的票', c]] as const) {
        expect(other[i]!.status, `${name} · ${label} 的状态码`).toBe(a[i]!.status);
        expect(other[i]!.upstream.length, `${name} · ${label} 到上游的次数`).toBe(a[i]!.upstream.length);
        for (const [k, call] of a[i]!.upstream.entries()) {
          expect(other[i]!.upstream[k]!.raw, `${name} · ${label} 的请求体原始字节`).toBe(call.raw);
          expect(headersOf(other[i]!.upstream[k]!), `${name} · ${label} 的请求头`).toEqual(headersOf(call));
        }
        expect(other[i]!.qwenCalls, `${name} · ${label} 千问假上游被调到`).toBe(0);
      }
    }
    // 至少真的有请求到了上游（别全是 400 就「一样」）
    expect(a.filter((x) => x.upstream.length > 0).length).toBeGreaterThanOrEqual(8);
    expect(a.find((_x, i) => names[i] === 'tools-round1.body.json')!.upstream[0]!.headers['anthropic-beta']).toBe('compact-2026-01-12');
  });

  it('请求体 ≥ 90,000 字节触发的硬闸计数：count_tokens 的原始请求体也逐字节相同', async () => {
    const big = JSON.stringify(toolsBody({ messages: [{ role: 'user', content: '电费 120。'.repeat(7200) }] }));
    expect(Buffer.byteLength(big)).toBeGreaterThan(90_000);
    const [a] = await run('A', [big]);
    const [b] = await run('B', [big]);
    const [c] = await run('C', [big]);
    expect(a!.counts).toHaveLength(1);
    for (const x of [b, c]) {
      expect(x!.status).toBe(a!.status);
      expect(x!.counts).toHaveLength(1);
      expect(x!.counts[0]!.raw).toBe(a!.counts[0]!.raw);
      expect(x!.upstream[0]!.raw).toBe(a!.upstream[0]!.raw);
      expect(x!.qwenCalls).toBe(0);
    }
  });
});
