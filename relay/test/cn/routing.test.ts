// 内地店面 + 通义千问 · U1：按店面分流（设计稿 B1；领班定的几条：票仍是 st2 / v:2、千问票只多一格 `up:"qwen"`、店面只读苹果回的那笔最新交易）。
// 走真的 HTTP 端点：假苹果（helpers/appstore.ts）回的交易带不带 `storefront`、手机带来的那份带不带，各种组合都在这里。
// 不连外网、没有任何真凭据；店面码（CHN / GBR 这类）是测试用的字面值。
// ⛔ 日志里不许出现店面的值（用户账户所在的国家）：下面每个场景之后都查。

import { createHmac } from 'node:crypto';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { ConfigError, loadConfig, startupProblems } from '../../src/config.js';
import { signSession, upstreamOf, verifySession } from '../../src/auth/token.js';
import { FakeDevice, makePki, type TestPki } from '../helpers/device.js';
import { BYPASS, makeHarness, simpleBody, TEST_APP_ID, TEST_OTID, TEST_SECRET, type Harness } from '../helpers/harness.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
const open: Harness[] = [];
let h: Harness;
afterEach(async () => {
  for (const x of open.splice(0)) await x.close();
});

/** 同一笔订阅、几台设备在一分钟里握十几次手：把换票的两道限速放宽（它们本身在 session-exchange-limits.test.ts 里测）。 */
const MANY = { SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE: '600', SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION: '600' };
const ON = { QWEN_ENABLED: 'true' };
/** 每台测试台第一次换票用 TEST_OTID，之后每次换一个新的订阅号（同一笔订阅一天最多 3 台设备，SUBSCRIPTION_MAX_DEVICES）。 */
let otidSeq = 0;
const start = async (env: Record<string, string> = {}, opts: Parameters<typeof makeHarness>[1] = {}) => {
  otidSeq = 0;
  h = await makeHarness({ ...MANY, ...env }, { pki, ...opts });
  open.push(h);
  return h;
};
const json = async (r: Response) => (await r.json()) as any;
const events = (name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);

/** 登记一台新设备、苹果回的交易带 `apple` 这个店面、手机带来的那份带 `phone`（`undefined` = 不带这一格），换票。 */
async function exchange(o: { apple?: unknown; phone?: unknown; otid?: string } = {}) {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  const otid = o.otid ?? String(BigInt(TEST_OTID) + BigInt(otidSeq++));
  h.appStore.active(otid, o.apple === undefined ? {} : { storefront: o.apple });
  const res = await h.openSession(dev, h.txJws(otid, o.phone === undefined ? {} : { storefront: o.phone }));
  const body = await json(res);
  return { dev, otid, res, body };
}
/** 票里的 payload（不透明字符串的中间一段，解成 JSON）。 */
const payloadOf = (token: string) => JSON.parse(Buffer.from(token.split('.')[1]!, 'base64url').toString('utf8')) as Record<string, unknown>;
const claimsOf = (token: string) => {
  const c = verifySession(TEST_SECRET, token, Math.floor(h.clock.now / 1000));
  if (!c.ok) throw new Error('票验不过');
  return c.claims;
};
/** 日志里除请求号（随机的 base64url，可能碰巧含这三个字母）以外的值，都找不到店面码。 */
const expectNoStorefrontInLogs = () => {
  for (const line of h.logs.map((l) => JSON.parse(l) as Record<string, unknown>)) {
    for (const [k, v] of Object.entries(line)) {
      if (k === 'req_id') continue;
      expect(JSON.stringify(v), `日志里的 ${k}`).not.toMatch(/CHN|GBR|HKG|chn|gbr/);
    }
  }
};

describe('换票：按苹果回的店面定上游（QWEN_ENABLED=true）', () => {
  it('苹果回 CHN ⇒ upstream_region 是 cn、票里多一格 up:"qwen"；照旧是 st2 / v:2', async () => {
    await start(ON);
    const { res, body, dev } = await exchange({ apple: 'CHN' });
    expect(res.status).toBe(200);
    expect(body.upstream_region).toBe('cn');
    expect(body.token).toMatch(/^st2\./);
    expect(payloadOf(body.token)).toMatchObject({ v: 2, sub: dev.keyIdB64, otid: TEST_OTID, up: 'qwen' });
    const claims = claimsOf(body.token);
    expect(claims.up).toBe('qwen');
    expect(upstreamOf(claims)).toBe('qwen');
    expectNoStorefrontInLogs();
  });

  it('苹果回 GBR ⇒ us、票里没有 up 这一格（Anthropic 的票不写它）', async () => {
    await start(ON);
    const { res, body } = await exchange({ apple: 'GBR' });
    expect(res.status).toBe(200);
    expect(body.upstream_region).toBe('us');
    expect(Object.keys(payloadOf(body.token))).not.toContain('up');
    expect(upstreamOf(claimsOf(body.token))).toBe('anthropic');
    expect(events('storefront_missing')).toHaveLength(0);
    expect(events('storefront_mismatch')).toHaveLength(0);
    expectNoStorefrontInLogs();
  });

  it('苹果回的交易缺店面 / 形状不对（小写、两个字母、四个字母、数字、null）⇒ us + 一条 storefront_missing；订阅照常收（店面不影响收不收）', async () => {
    await start(ON);
    const bad: unknown[] = [undefined, 'chn', 'CH', 'CHNN', 156, null, '', 'C1N'];
    for (const [i, apple] of bad.entries()) {
      const { res, body } = await exchange({ apple });
      expect(res.status, `第 ${i} 种`).toBe(200);
      expect(body.upstream_region, `第 ${i} 种`).toBe('us');
      expect(Object.keys(payloadOf(body.token))).not.toContain('up');
    }
    const missing = events('storefront_missing');
    expect(missing).toHaveLength(bad.length);
    for (const e of missing) {
      expect(Object.keys(e).sort()).toEqual(['detail', 'event', 'kind', 'level', 'req_id', 'sub', 't']); // 只带请求号、订阅 hash、固定文字
      expect(e.sub).toMatch(/^[0-9a-f]{12}$/);
    }
    expectNoStorefrontInLogs();
  });

  it('手机带来的是 CHN、苹果回 GBR ⇒ 以苹果为准（us）+ 一条 storefront_mismatch；反过来也是（手机 GBR、苹果 CHN ⇒ cn）', async () => {
    await start(ON);
    const a = await exchange({ phone: 'CHN', apple: 'GBR' });
    expect(a.body.upstream_region).toBe('us');
    expect(Object.keys(payloadOf(a.body.token))).not.toContain('up');
    expect(events('storefront_mismatch')).toHaveLength(1);
    const b = await exchange({ phone: 'GBR', apple: 'CHN' });
    expect(b.body.upstream_region).toBe('cn');
    expect(claimsOf(b.body.token).up).toBe('qwen');
    const mismatches = events('storefront_mismatch');
    expect(mismatches).toHaveLength(2);
    for (const e of mismatches) {
      expect(Object.keys(e).sort()).toEqual(['detail', 'event', 'kind', 'level', 'req_id', 'sub', 't']);
      expect(e.sub).toMatch(/^[0-9a-f]{12}$/);
    }
    expect(events('storefront_missing')).toHaveLength(0);
    expectNoStorefrontInLogs();
  });

  it('两份一致（都是 CHN）没有告警；手机那份没带店面、苹果回 CHN ⇒ cn、没有告警；手机带 CHN、苹果缺 ⇒ us + 只有 storefront_missing（对不了就不叫不一致）', async () => {
    await start(ON);
    const same = await exchange({ phone: 'CHN', apple: 'CHN' });
    expect(same.body.upstream_region).toBe('cn');
    const phoneNone = await exchange({ apple: 'CHN' });
    expect(phoneNone.body.upstream_region).toBe('cn');
    expect(events('storefront_mismatch')).toHaveLength(0);
    expect(events('storefront_missing')).toHaveLength(0);
    const appleNone = await exchange({ phone: 'CHN' });
    expect(appleNone.body.upstream_region).toBe('us');
    expect(events('storefront_missing')).toHaveLength(1);
    expect(events('storefront_mismatch')).toHaveLength(0);
    expectNoStorefrontInLogs();
  });

  it('手机带来的店面形状不对（小写）当没有：苹果回 CHN ⇒ cn、不算不一致', async () => {
    await start(ON);
    const r = await exchange({ phone: 'gbr', apple: 'CHN' });
    expect(r.body.upstream_region).toBe('cn');
    expect(events('storefront_mismatch')).toHaveLength(0);
  });

  it('CN_STOREFRONTS 自定义：逗号表、允许空格；表里的走千问，不在表里的（包括 CHN）走 Anthropic', async () => {
    await start({ ...ON, CN_STOREFRONTS: 'HKG, MAC' });
    expect(h.cfg.qwen.cnStorefronts).toEqual(['HKG', 'MAC']);
    expect((await exchange({ apple: 'HKG' })).body.upstream_region).toBe('cn');
    expect((await exchange({ apple: 'MAC' })).body.upstream_region).toBe('cn');
    expect((await exchange({ apple: 'CHN' })).body.upstream_region).toBe('us');
    expectNoStorefrontInLogs();
  });

  it('请求日志多一格 upstream：换票端点写新发的票绑的上游，掌柜端点写票上的；开着才写', async () => {
    await start(ON);
    const cn = await exchange({ apple: 'CHN' });
    const us = await exchange({ apple: 'GBR' });
    const sessionLines = h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request' && l.path === '/v1/session' && l.status === 200);
    expect(sessionLines.map((l) => l.upstream)).toEqual(['qwen', 'anthropic']);
    expect(us.body.upstream_region).toBe('us');
    expect(cn.body.upstream_region).toBe('cn');
    // 掌柜端点：票上是 anthropic 的，日志写 anthropic
    h.logs.length = 0;
    expect((await h.signedKeeper({ dev: us.dev, otid: us.otid, token: us.body.token }, simpleBody())).status).toBe(200);
    const keeperLine = h.logs.map((l) => JSON.parse(l)).find((l) => l.kind === 'request' && l.path === '/v1/keeper/messages');
    expect(keeperLine.upstream).toBe('anthropic');
  });
});

describe('总开关关着（默认）：一切同今天', () => {
  it('关着 + 苹果回 CHN ⇒ us；票与不带 up 的 signSession 逐字节相同；不读店面、不比店面、没有那两条告警；日志没有 upstream 这一格', async () => {
    await start();
    expect(h.cfg.qwen.enabled).toBe(false);
    const { res, body, dev } = await exchange({ apple: 'CHN', phone: 'GBR' }); // 就算两份对不上，关着也不比
    expect(res.status).toBe(200);
    expect(body.upstream_region).toBe('us');
    const nowSec = Math.floor(h.clock.now / 1000);
    const want = signSession(TEST_SECRET, { sub: dev.keyIdB64, env: 'production', otid: TEST_OTID, gen: 0 }, nowSec, nowSec + body.expires_in);
    expect(body.token).toBe(want.token);
    expect(payloadOf(body.token)).toEqual({ v: 2, sub: dev.keyIdB64, env: 'production', otid: TEST_OTID, gen: 0, iat: nowSec, exp: nowSec + body.expires_in });
    expect(events('storefront_missing')).toHaveLength(0);
    expect(events('storefront_mismatch')).toHaveLength(0);
    for (const line of h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request')) expect(line).not.toHaveProperty('upstream');
    // 苹果回的交易缺店面也一样：关着不记 storefront_missing
    await exchange({});
    expect(events('storefront_missing')).toHaveLength(0);
    expectNoStorefrontInLogs();
  });

  it('关着时换票回包只多 upstream_region:"us"（其余字段与以前一样）；那张票照常能调掌柜、走 Anthropic', async () => {
    await start();
    const { body, dev } = await exchange({ apple: 'GBR' });
    expect(Object.keys(body).sort()).toEqual(['expires_at', 'expires_in', 'server_time', 'token', 'token_type', 'upstream_region']);
    expect(body.upstream_region).toBe('us');
    expect((await h.signedKeeper({ dev, otid: TEST_OTID, token: body.token }, simpleBody())).status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });
});

describe('千问的票 · 总开关后来关了', () => {
  it('开着时拿到千问票；同一个库、换成关着的配置重启 ⇒ 掌柜端点 401 token_invalid、Anthropic 一次都没被调；重握手拿到 us 的票，照常能用', async () => {
    await start(ON);
    const cn = await exchange({ apple: 'CHN' });
    expect(cn.body.upstream_region).toBe('cn');
    // 重启：库还在、配置换了（总开关关）
    const off = await makeHarness(MANY, { pki, store: h.store });
    open.push(off);
    const session = { dev: cn.dev, otid: cn.otid, token: cn.body.token };
    const res = await off.signedKeeper(session, simpleBody());
    expect(res.status).toBe(401);
    expect((await json(res)).error.code).toBe('token_invalid');
    expect(off.upstream.messageCalls()).toHaveLength(0);
    // App 照常重握手：苹果这时回 CHN，但开关关着 ⇒ us
    off.appStore.active(cn.otid, { storefront: 'CHN' });
    const again = await off.openSession(cn.dev, off.txJws(cn.otid, { storefront: 'CHN' }));
    expect(again.status).toBe(200);
    const body = await json(again);
    expect(body.upstream_region).toBe('us');
    expect(Object.keys(payloadOf(body.token))).not.toContain('up');
    expect((await off.signedKeeper({ ...session, token: body.token }, simpleBody())).status).toBe(200);
    expect(off.upstream.messageCalls()).toHaveLength(1);
  });

  it('千问票走掌柜端点时绝不会转给 Anthropic（开着的服务上也是）', async () => {
    await start(ON);
    const cn = await exchange({ apple: 'CHN' });
    await h.signedKeeper({ dev: cn.dev, otid: cn.otid, token: cn.body.token }, simpleBody());
    expect(h.upstream.messageCalls()).toHaveLength(0);
    expect(h.upstream.countCalls()).toHaveLength(0);
  });
});

describe('票：up 这一格', () => {
  const forge = (claims: Record<string, unknown>) => {
    const payload = Buffer.from(JSON.stringify(claims), 'utf8').toString('base64url');
    const input = `st2.${payload}`;
    return `${input}.${createHmac('sha256', TEST_SECRET).update(input).digest('base64url')}`;
  };
  const base = { v: 2, sub: 'k', env: 'production', otid: TEST_OTID, gen: 0, iat: 1, exp: 4_000_000_000 };

  it('伪造的 up（"anthropic" / 别的字符串 / null / 数字 / 空串 / 数组）一律 invalid；"qwen" 与不带才算有效', () => {
    for (const up of ['anthropic', 'Qwen', 'qwen ', 'foo', '', null, 1, true, ['qwen'], {}]) {
      expect(verifySession(TEST_SECRET, forge({ ...base, up }), 100), JSON.stringify(up)).toEqual({ ok: false, reason: 'invalid' });
    }
    const q = verifySession(TEST_SECRET, forge({ ...base, up: 'qwen' }), 100);
    expect(q.ok && upstreamOf(q.claims)).toBe('qwen');
    const a = verifySession(TEST_SECRET, forge(base), 100);
    expect(a.ok && upstreamOf(a.claims)).toBe('anthropic');
  });

  it('走 HTTP：带 up:"anthropic" 的伪造票（签名是对的）⇒ 401 token_invalid', async () => {
    await start(ON);
    const { dev, otid } = h.enroll();
    const token = forge({ v: 2, sub: dev.keyIdB64, env: 'production', otid, gen: 0, iat: Math.floor(h.clock.now / 1000), exp: Math.floor(h.clock.now / 1000) + 3600, up: 'anthropic' });
    const res = await h.signedKeeper({ dev, otid, token }, simpleBody());
    expect(res.status).toBe(401);
    expect((await json(res)).error.code).toBe('token_invalid');
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('旧形状（没有 up）的票照常走 Anthropic（开着的服务上也是）', async () => {
    await start(ON);
    const session = h.enroll(); // 登记 + 记订阅 + 发一张不带 up 的票
    expect(Object.keys(payloadOf(session.token))).not.toContain('up');
    expect((await h.signedKeeper(session, simpleBody())).status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });
});

describe('配置', () => {
  // 千问那两样（key 与汇率）开着总开关时必填（U2 起）；这里一并带上，没开总开关时它们不起作用。
  const env = {
    ANTHROPIC_API_KEY: 'fake-test-key-NOT-A-REAL-KEY-0000',
    APP_ID: TEST_APP_ID,
    SESSION_SECRET: 's'.repeat(40),
    QWEN_API_KEY: 'fake-qwen-key-NOT-A-REAL-KEY-0000',
    CNY_PER_USD: '7',
  };
  const dev = { ...env, APP_ATTEST_ENV: 'development' };

  it('默认：总开关关、CN_STOREFRONTS = [CHN]、没有旁路上游', () => {
    const c = loadConfig(env);
    expect(c.qwen).toMatchObject({ enabled: false, cnStorefronts: ['CHN'] });
    expect(c.devBypassUpstream).toBeUndefined();
  });

  it('CN_STOREFRONTS：去重、每项必须是三个大写字母（小写、位数不对、空项都是配置错）', () => {
    expect(loadConfig({ ...env, CN_STOREFRONTS: 'CHN,CHN, HKG ,CHN' }).qwen.cnStorefronts).toEqual(['CHN', 'HKG']);
    for (const bad of ['chn', 'CH', 'CHNN', 'CHN,,HKG', 'CHN,', 'C1N', 'CHN HKG']) {
      expect(() => loadConfig({ ...env, CN_STOREFRONTS: bad }), bad).toThrow(ConfigError);
    }
  });

  it('DEV_BYPASS_UPSTREAM ① 只认 anthropic / qwen', () => {
    expect(loadConfig({ ...dev, DEV_BYPASS_TOKEN: 'x'.repeat(30), DEV_BYPASS_UPSTREAM: 'anthropic' }).devBypassUpstream).toBe('anthropic');
    for (const bad of ['Anthropic', 'us', 'cn', 'claude']) {
      expect(() => loadConfig({ ...dev, DEV_BYPASS_UPSTREAM: bad }), bad).toThrow(ConfigError);
    }
  });

  it('DEV_BYPASS_UPSTREAM ② =qwen 而 QWEN_ENABLED=false ⇒ 配置错（开着才行）', () => {
    expect(() => loadConfig({ ...dev, DEV_BYPASS_UPSTREAM: 'qwen' })).toThrow(ConfigError);
    expect(() => loadConfig({ ...dev, DEV_BYPASS_UPSTREAM: 'qwen', QWEN_ENABLED: 'false' })).toThrow(ConfigError);
    expect(loadConfig({ ...dev, DEV_BYPASS_UPSTREAM: 'qwen', QWEN_ENABLED: 'true' }).devBypassUpstream).toBe('qwen');
  });

  it('DEV_BYPASS_UPSTREAM ③ 生产配置下设了（任何非空值）⇒ startupProblems 拒绝启动，而且不生效；开发配置没问题', () => {
    for (const v of ['anthropic', 'qwen']) {
      const prod = loadConfig({ ...env, DEV_BYPASS_UPSTREAM: v, QWEN_ENABLED: 'true' }); // APP_ATTEST_ENV 默认 production = 生产配置
      expect(prod.production).toBe(true);
      expect(prod.devBypassUpstream).toBeUndefined();
      expect(startupProblems(prod).some((p) => p.includes('DEV_BYPASS_UPSTREAM'))).toBe(true);
    }
    expect(startupProblems(loadConfig({ ...env, NODE_ENV: 'production', APP_ATTEST_ENV: 'development', DEV_BYPASS_UPSTREAM: 'anthropic' })).some((p) => p.includes('DEV_BYPASS_UPSTREAM'))).toBe(true);
    const ok = loadConfig({ ...dev, DEV_BYPASS_UPSTREAM: 'anthropic' });
    expect(ok.production).toBe(false);
    expect(startupProblems(ok).some((p) => p.includes('DEV_BYPASS_UPSTREAM'))).toBe(false);
    // 没设就没有这条
    expect(startupProblems(loadConfig(env)).some((p) => p.includes('DEV_BYPASS_UPSTREAM'))).toBe(false);
  });
});

describe('开发旁路 · 按 DEV_BYPASS_UPSTREAM 选上游', () => {
  it('没设 / anthropic ⇒ 走 Anthropic（请求到了假上游）；设成 qwen ⇒ 不走 Anthropic（Anthropic 的假上游一次都没被调）', async () => {
    await start({ DEV_BYPASS_TOKEN: BYPASS });
    expect((await h.keeper(simpleBody())).status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(1);
    await start({ DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'anthropic' });
    expect((await h.keeper(simpleBody())).status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(1);
    await start({ ...ON, DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_UPSTREAM: 'qwen' });
    await h.keeper(simpleBody());
    expect(h.upstream.messageCalls()).toHaveLength(0);
    expect(h.upstream.countCalls()).toHaveLength(0);
  });
});
