// 第三轮 RS3（RULINGS F10-70，用户原话「ip验证不要了」）：服务不读访客的 IP，也没有任何按来源的限速。
// 原来按 IP 的三道限（RS2 交付时 src/config.ts 里的默认值）：未鉴权端点（领挑战 / 登记 / 换票）每个 IP 每分钟 20 次、
// 每个 IP 每天 10 把新登记、苹果通知端点每个 IP 每分钟 120 条；另有 TRUST_PROXY 决定信不信 X-Forwarded-For。这里钉三件事：
//  1. src/ 里没有任何取来源地址的写法；
//  2. 真起一个只听 127.0.0.1 的 HTTP 服务（所有请求都来自同一个地址），旧 .env 里那四个键还留着、写成最紧的值，
//     同一个来源连着打，至少到原来默认上限的三倍：三个未鉴权端点与苹果通知端点都不回 rate_limited，
//     带不带 X-Forwarded-For 结果逐条相同；日志和库里都找不到来源地址；
//  3. 四个旧配置项读配置时不看（旧 .env 里留着也照常启动、读出来与没写一样），配置模板里也没有了。
// 不看来源、照旧在的：全服务每天的新登记数（hardening.test.ts「全局每天的新登记数有上限…」）；
// 换票按钥匙 / 按订阅的两道限速（总控定的，session-exchange-limits.test.ts）——所以这里的换票每把钥匙各用自己的订阅、次数在两道之内。
// 不连外网：HTTP 只走本机回环；上游、苹果都是测试里现造的假货（helpers/）。

import { existsSync, readdirSync, readFileSync } from 'node:fs';
import type { AddressInfo } from 'node:net';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { serve } from '@hono/node-server';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { loadConfig, startupProblems } from '../src/config.js';
import { utcDay } from '../src/limits.js';
import { FakeDevice, makePki, sessionClientData, type TestPki } from './helpers/device.js';
import { FAKE_API_KEY } from './helpers/fakeUpstream.js';
import { makeHarness, TEST_APP_ID, TEST_SECRET, type Harness } from './helpers/harness.js';

/** 原来的默认上限（RS2 交付时 src/config.ts 里的默认值）。下面每个端点都至少打到它的三倍。 */
const OLD_DEFAULT = { unauthPerMinute: 20, registrationsPerDay: 10, notificationsPerMinute: 120 };
/** 去掉的四个配置项。 */
const OLD_KEYS = ['TRUST_PROXY', 'UNAUTH_REQUESTS_PER_MINUTE_PER_IP', 'REGISTRATIONS_PER_IP_PER_DAY', 'NOTIFICATIONS_PER_MINUTE_PER_IP'];
/** 旧 .env 里还留着它们，而且写成最紧的值：已经不看了。 */
const OLD_ENV = { TRUST_PROXY: 'true', UNAUTH_REQUESTS_PER_MINUTE_PER_IP: '1', REGISTRATIONS_PER_IP_PER_DAY: '1', NOTIFICATIONS_PER_MINUTE_PER_IP: '1' };
const XFF = '203.0.113.9';
const VARIANTS: Array<[string, Record<string, string>]> = [
  ['不带 X-Forwarded-For', {}],
  ['每个请求都带同一个 X-Forwarded-For', { 'x-forwarded-for': XFF }],
];

describe('源码里不取来源地址', () => {
  const SRC = fileURLToPath(new URL('../src/', import.meta.url));
  /** 取来源地址的各种写法（不分大小写）。注释里也不许出现：要提就写「来源头」「来源地址」这样的中文。 */
  const FORBIDDEN: Array<[RegExp, string]> = [
    [/x-forwarded|forwarded-for|x-real-ip|cf-connecting-ip|true-client-ip|['"`]forwarded['"`]/i, '读代理转发来的来源头'],
    [/conninfo/i, 'Hono 取连接信息（getConnInfo）'],
    [/remote\.?address/i, '取对端地址'],
    [/\.socket\b|\.incoming\b/, '直接摸 Node 的连接对象'],
    [/trust_?proxy/i, '「信不信代理来源头」的开关'],
    [/per_?ip/i, '按 IP 的配置项'],
    [/ip_?bucket/i, '把 IP 归段'],
    [/\bisip(v4|v6)?\(/i, '解析 IP 地址'],
  ];

  it('src/ 下所有 .ts 都没有取来源地址的写法（x-forwarded-for / getConnInfo / remote.address …）；ipbucket.ts 已删', () => {
    const files = (readdirSync(SRC, { recursive: true }) as string[]).filter((f) => f.endsWith('.ts'));
    expect(files).toContain('app.ts'); // 确认真扫到了东西（路径写错时别空跑过去）
    expect(files).toContain('config.ts');
    const hits: string[] = [];
    for (const f of files) {
      const text = readFileSync(join(SRC, f), 'utf8');
      for (const [re, what] of FORBIDDEN) if (re.test(text)) hits.push(`${f}：${what}（${re}）`);
    }
    expect(hits).toEqual([]);
    expect(existsSync(join(SRC, 'ipbucket.ts'))).toBe(false);
  });
});

/** 一个响应的结果：状态码，出错时再带上错误码。 */
const outcome = async (r: Response): Promise<string> => {
  const j = (await r.json()) as { error?: { code: string } };
  return j.error ? `${r.status} ${j.error.code}` : String(r.status);
};

/** 日志与库里（每张表的每一行）都找不到这串字。 */
const expectNoTrace = (h: Harness, needle: string) => {
  expect(h.logs.join('\n')).not.toContain(needle);
  const tables = h.store.db.prepare("SELECT name FROM sqlite_master WHERE type = 'table'").all() as Array<{ name: string }>;
  for (const { name } of tables) {
    const rows = JSON.stringify(h.store.db.prepare(`SELECT * FROM ${name}`).all(), (_k, v: unknown) =>
      v instanceof Uint8Array ? Buffer.from(v).toString('latin1') : v,
    );
    expect(rows).not.toContain(needle);
  }
};

describe('同一个来源连着打，至少到原来默认上限的三倍：不限（真起 HTTP 服务，所有请求都来自 127.0.0.1）', () => {
  let pki: TestPki;
  beforeAll(() => {
    pki = makePki();
  });
  const closers: Array<() => Promise<void>> = [];
  afterEach(async () => {
    for (const c of closers.splice(0).reverse()) await c();
  });

  /** 一台测试台 + 一个只听 127.0.0.1 的真 HTTP 服务；`headers` 是每个请求都带的额外请求头。 */
  async function loopback(headers: Record<string, string>) {
    const h = await makeHarness(OLD_ENV, { pki });
    closers.push(() => h.close());
    const server = serve({ fetch: h.fetch, hostname: '127.0.0.1', port: 0 });
    await new Promise((r) => server.once('listening', r));
    closers.push(
      () =>
        new Promise<void>((r) => {
          (server as unknown as { closeAllConnections?: () => void }).closeAllConnections?.();
          server.close(() => r());
        }),
    );
    const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
    const post = (path: string, body?: unknown) =>
      fetch(base + path, {
        method: 'POST',
        headers: body === undefined ? headers : { 'content-type': 'application/json', ...headers },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
      });
    const challenge = async () => {
      const r = await post('/v1/attest/challenge');
      expect(r.status).toBe(200);
      return ((await r.json()) as { challenge: string }).challenge;
    };
    const register = async (dev: FakeDevice) => {
      const ch = await challenge();
      return post('/v1/attest/register', { key_id: dev.keyIdB64, attestation: dev.attest(ch).toString('base64'), challenge: ch });
    };
    return { h, post, challenge, register };
  }
  type Loopback = Awaited<ReturnType<typeof loopback>>;

  /** 两种请求头各跑一遍 `script`（各用一台新的测试台），返回每一遍的结果序列；每一遍之后核：日志和库里没有来源地址。 */
  async function eachVariant(script: (s: Loopback) => Promise<string[]>): Promise<string[][]> {
    const runs: string[][] = [];
    for (const [, headers] of VARIANTS) {
      const s = await loopback(headers);
      runs.push(await script(s));
      expectNoTrace(s.h, XFF);
      expectNoTrace(s.h, '127.0.0.1');
    }
    return runs;
  }

  it(`领挑战：连领 ${OLD_DEFAULT.unauthPerMinute * 3} 次全是 200（原来默认每个 IP 每分钟 ${OLD_DEFAULT.unauthPerMinute} 次）；带不带 X-Forwarded-For 逐条相同`, async () => {
    const n = OLD_DEFAULT.unauthPerMinute * 3;
    const runs = await eachVariant(async ({ post }) => {
      const out: string[] = [];
      for (let i = 0; i < n; i++) out.push(await outcome(await post('/v1/attest/challenge')));
      return out;
    });
    expect(runs[0]).toEqual(Array(n).fill('200'));
    expect(runs[1]).toEqual(runs[0]);
  });

  it(`登记：同一个来源登记 ${OLD_DEFAULT.registrationsPerDay * 3} 把新 key 全是 201（原来默认每个 IP 每天 ${OLD_DEFAULT.registrationsPerDay} 把；每把还先领一次挑战）；带不带 X-Forwarded-For 逐条相同`, async () => {
    const n = OLD_DEFAULT.registrationsPerDay * 3;
    const runs = await eachVariant(async ({ h, register }) => {
      const out: string[] = [];
      for (let i = 0; i < n; i++) out.push(await outcome(await register(new FakeDevice(pki, TEST_APP_ID))));
      expect(h.store.getRegistrations(utcDay(h.clock.now))).toBe(n);
      return out;
    });
    expect(runs[0]).toEqual(Array(n).fill('201'));
    expect(runs[1]).toEqual(runs[0]);
  });

  // 换票另有两道按钥匙 / 按订阅的限速（不看 IP，session-exchange-limits.test.ts 测）：这里每把钥匙各用自己的订阅、各换 3 次，
  // 两道都碰不到——测的只是「同一个来源」不再被限。
  const KEYS = 10;
  const EXCHANGES_PER_KEY = 3;
  it(`换票：同一个来源用 ${KEYS} 把钥匙（各用自己的订阅）各换 ${EXCHANGES_PER_KEY} 次票，${KEYS * EXCHANGES_PER_KEY} 次全是 200（连登记一共 ${KEYS * 2 + KEYS * EXCHANGES_PER_KEY * 2} 个未鉴权请求，原来默认每个 IP 每分钟 ${OLD_DEFAULT.unauthPerMinute} 次）；带不带 X-Forwarded-For 逐条相同`, async () => {
    const runs = await eachVariant(async ({ h, post, challenge, register }) => {
      const out: string[] = [];
      for (let k = 0; k < KEYS; k++) {
        const dev = new FakeDevice(pki, TEST_APP_ID);
        expect(await outcome(await register(dev))).toBe('201');
        const otid = `20000000009${String(k).padStart(5, '0')}`; // 每把钥匙一笔假订阅
        h.appStore.active(otid);
        for (let i = 0; i < EXCHANGES_PER_KEY; i++) {
          const tx = h.txJws(otid);
          const cd = sessionClientData(await challenge(), tx);
          out.push(
            await outcome(
              await post('/v1/session', { key_id: dev.keyIdB64, assertion: dev.assert(cd).toString('base64'), client_data: cd.toString('base64'), subscription: { transaction: tx } }),
            ),
          );
        }
      }
      return out;
    });
    expect(runs[0]).toEqual(Array(KEYS * EXCHANGES_PER_KEY).fill('200'));
    expect(runs[1]).toEqual(runs[0]);
  });

  it(`苹果通知：同一个来源连着投 ${OLD_DEFAULT.notificationsPerMinute * 3} 条，条条照常处理（原来默认每个 IP 每分钟 ${OLD_DEFAULT.notificationsPerMinute} 条）；带不带 X-Forwarded-For 逐条相同`, async () => {
    const n = OLD_DEFAULT.notificationsPerMinute * 3;
    const runs = await eachVariant(async ({ h, post }) => {
      const out: string[] = [];
      for (let i = 0; i < n; i++) out.push(await outcome(await post('/v1/appstore/notifications', { signedPayload: h.appStore.notification('TEST', undefined) })));
      expect(h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === 'appstore_notification')).toHaveLength(n);
      return out;
    });
    expect(runs[0]).toEqual(Array(n).fill('200'));
    expect(runs[1]).toEqual(runs[0]);
  });
});

describe('四个旧配置项', () => {
  const base = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };

  it('读配置时不看：旧 .env 里留着（写什么都行）也照常启动，读出来与没写一模一样；配置模板里也没有了', () => {
    const plain = loadConfig(base);
    for (const v of ['true', 'false', '0', '1', '99999', 'not-a-number']) {
      const withOld = loadConfig({ ...base, ...Object.fromEntries(OLD_KEYS.map((k) => [k, v])) });
      expect(withOld).toEqual(plain);
      expect(startupProblems(withOld)).toEqual(startupProblems(plain));
    }
    for (const k of ['trustProxy', 'unauthRequestsPerMinutePerIp', 'registrationsPerIpPerDay', 'notificationsPerMinutePerIp']) {
      expect(plain).not.toHaveProperty(k);
    }
    const template = readFileSync(new URL('../.env.example', import.meta.url), 'utf8');
    for (const k of OLD_KEYS) expect(template).not.toContain(k);
  });
});
