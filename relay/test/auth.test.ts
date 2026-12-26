import { afterEach, describe, expect, it } from 'vitest';
import { createHmac } from 'node:crypto';
import { signSession, verifySession } from '../src/auth/token.js';
import { BYPASS, makeHarness, simpleBody, TEST_OTID, TEST_SECRET, type Harness } from './helpers/harness.js';

const KEY = 'K'.repeat(43) + '=';
const BIND = { sub: KEY, env: 'production' as const, otid: TEST_OTID, gen: 0 };
const codeOf = async (r: Response) => ((await r.json()) as any).error?.code;

describe('会话票', () => {
  it('签出来的票能验过，绑着设备钥匙、订阅和它的代；过期后报 expired', () => {
    const { token, claims } = signSession(TEST_SECRET, BIND, 1_000, 4_600);
    expect(token).toMatch(/^st2\./);
    expect(claims).toEqual({ v: 2, sub: KEY, env: 'production', otid: TEST_OTID, gen: 0, iat: 1_000, exp: 4_600 });
    expect(verifySession(TEST_SECRET, token, 4_599)).toMatchObject({ ok: true });
    expect(verifySession(TEST_SECRET, token, 4_600)).toEqual({ ok: false, reason: 'expired' });
  });

  it('伪造：换 secret、改 payload、改签名、乱格式，一律 invalid', () => {
    const { token } = signSession(TEST_SECRET, BIND, 1_000, 4_600);
    const [p, payload, sig] = token.split('.');
    expect(verifySession('another-secret-another-secret-another-secret', token, 1_001)).toEqual({ ok: false, reason: 'invalid' });
    const evil = Buffer.from(JSON.stringify({ v: 2, sub: 'someone-else', env: 'production', otid: TEST_OTID, gen: 0, iat: 1000, exp: 9_999_999 })).toString('base64url');
    expect(verifySession(TEST_SECRET, `${p}.${evil}.${sig}`, 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, `${p}.${payload}.${sig}x`, 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, 'garbage', 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, `st3.${payload}.${sig}`, 1_001)).toEqual({ ok: false, reason: 'invalid' });
  });

  it('没绑订阅的旧票（st1 / v1，或缺 otid、gen）不认——哪怕 HMAC 是对的', () => {
    const forge = (prefix: string, claims: object) => {
      const payload = Buffer.from(JSON.stringify(claims), 'utf8').toString('base64url');
      const input = `${prefix}.${payload}`;
      return `${input}.${createHmac('sha256', TEST_SECRET).update(input).digest('base64url')}`;
    };
    const old = { v: 1, sub: KEY, env: 'production', iat: 1_000, exp: 4_600 };
    expect(verifySession(TEST_SECRET, forge('st1', old), 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, forge('st2', old), 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, forge('st2', { ...old, v: 2 }), 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, forge('st2', { ...old, v: 2, otid: TEST_OTID }), 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, forge('st2', { ...old, v: 2, otid: '', gen: 0 }), 1_001)).toEqual({ ok: false, reason: 'invalid' });
    expect(verifySession(TEST_SECRET, forge('st2', { ...old, v: 2, otid: TEST_OTID, gen: 0 }), 1_001)).toMatchObject({ ok: true });
  });
});

describe('掌柜端点的鉴权', () => {
  let h: Harness;
  afterEach(async () => {
    await h.close();
  });

  it('没带票 → 401 unauthorized；过期 → 401 token_expired；伪造 → 401 token_invalid；都不转发', async () => {
    h = await makeHarness();
    const s = h.enroll();
    const none = await h.postJson('/v1/keeper/messages', simpleBody());
    expect(none.status).toBe(401);
    expect(await codeOf(none)).toBe('unauthorized');

    const old = h.sessionTokenFor(s.dev.keyIdB64, { nowSec: Math.floor(h.clock.now / 1000) - 7200, ttl: 3600 });
    const expired = await h.signedKeeper({ ...s, token: old }, simpleBody());
    expect(expired.status).toBe(401);
    expect(await codeOf(expired)).toBe('token_expired');

    const forged = signSession('not-the-server-secret-not-the-server-secret', { ...BIND, sub: s.dev.keyIdB64 }, Math.floor(h.clock.now / 1000), Math.floor(h.clock.now / 1000) + 3600).token;
    const bad = await h.signedKeeper({ ...s, token: forged }, simpleBody());
    expect(bad.status).toBe(401);
    expect(await codeOf(bad)).toBe('token_invalid');
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('票有效但设备被停用 / 不存在 → 403', async () => {
    h = await makeHarness();
    const s = h.enroll();
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
    h.store.setRevoked(s.dev.keyIdB64, true);
    expect(await codeOf(await h.signedKeeper(s, simpleBody()))).toBe('device_revoked');
    const ghost = h.sessionTokenFor('G'.repeat(43) + '=');
    expect(await codeOf(await h.signedKeeper({ ...s, token: ghost }, simpleBody()))).toBe('device_unknown');
  });

  it('票一小时后过期（默认 SESSION_TTL_SECONDS=3600）', async () => {
    h = await makeHarness();
    const s = h.enroll();
    h.clock.now += 3599_000;
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
    h.clock.now += 2_000;
    expect(await codeOf(await h.signedKeeper(s, simpleBody()))).toBe('token_expired');
  });

  it('票绑着订阅的代：服务器不认识这笔订阅、或代数对不上，票就是废的（401 token_invalid，不转发）', async () => {
    h = await makeHarness();
    const s = h.enroll();
    // 票上写的是一笔服务器没见过的订阅
    const stranger = h.sessionTokenFor(s.dev.keyIdB64, { otid: '2000000000009999', gen: 0 });
    expect(await codeOf(await h.signedKeeper({ ...s, token: stranger }, simpleBody()))).toBe('token_invalid');
    // 代数是旧的 / 是编的
    const wrongGen = h.sessionTokenFor(s.dev.keyIdB64, { gen: 5 });
    expect(await codeOf(await h.signedKeeper({ ...s, token: wrongGen }, simpleBody()))).toBe('token_invalid');
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });
});

describe('开发旁路', () => {
  let h: Harness;
  afterEach(async () => {
    await h.close();
  });

  it('默认关闭：不设 DEV_BYPASS_TOKEN 时，任何「旁路令牌」都当伪造令牌处理', async () => {
    h = await makeHarness();
    expect(h.cfg.devBypassToken).toBeUndefined();
    const r = await h.keeper(simpleBody(), BYPASS);
    expect(r.status).toBe(401);
    expect(await codeOf(r)).toBe('token_invalid');
    const r2 = await h.keeper(simpleBody(), 'dev-bypass');
    expect(r2.status).toBe(401);
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('开发配置下设了才生效；差一个字符也不行；日志标 auth=bypass', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    expect(h.cfg.production).toBe(false);
    expect((await h.keeper(simpleBody(), BYPASS)).status).toBe(200);
    expect((await h.keeper(simpleBody(), BYPASS + 'x')).status).toBe(401);
    expect((await h.keeper(simpleBody(), BYPASS.slice(0, -1))).status).toBe(401);
    const lines = h.logs.map((l) => JSON.parse(l)).filter((l) => l.kind === 'request' && l.status === 200);
    expect(lines[0].auth).toBe('bypass');
  });

  it('旁路不带订阅：不占任何订阅的用量，也换不出会话票（建会话照样要设备签名 + 订阅凭据）', async () => {
    h = await makeHarness({ DEV_BYPASS_TOKEN: BYPASS });
    expect((await h.keeper(simpleBody(), BYPASS)).status).toBe(200);
    const rows = h.store.db.prepare('SELECT COUNT(*) AS n FROM subscription_usage').get() as { n: number };
    expect(rows.n).toBe(0);
    const r = await h.postJson('/v1/session', { key_id: 'A'.repeat(43) + '=', assertion: 'AAAA', client_data: 'AAAA' }, { authorization: `Bearer ${BYPASS}` });
    expect(r.status).toBe(400);
  });
});
