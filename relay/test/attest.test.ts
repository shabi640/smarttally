import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { AttestError, loadRootCa, sha256, verifyAssertion, verifyAttestation } from '../src/attest/appAttest.js';
import { decodeCbor } from '../src/attest/cbor.js';
import { AAGUID_DEV, FakeDevice, makePki, sessionClientData, type TestPki } from './helpers/device.js';
import { toPem } from './helpers/der.js';
import { makeHarness, simpleBody, TEST_APP_ID, TEST_OTID, type Harness } from './helpers/harness.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});

const CHALLENGE = 'test-challenge-AbCdEf0123456789';
const verify = (dev: FakeDevice, attestation: Buffer, o: Partial<Parameters<typeof verifyAttestation>[0]> = {}) =>
  verifyAttestation({
    keyId: dev.keyId,
    attestationObject: attestation,
    clientDataHash: sha256(Buffer.from(CHALLENGE, 'utf8')),
    appId: TEST_APP_ID,
    allowedEnvs: ['production'],
    rootCa: pki.rootCert,
    now: new Date(),
    ...o,
  });

describe('attestation 校验（合成样本）', () => {
  it('合格样本通过，返回公钥与环境', () => {
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const r = verify(dev, dev.attest(CHALLENGE));
    expect(r.environment).toBe('production');
    expect(r.publicKeySpkiDer.equals(dev.keyPair.publicKey.export({ type: 'spki', format: 'der' }))).toBe(true);
  });

  const rejects: Array<[string, string, (d: FakeDevice) => { att: Buffer; o?: Partial<Parameters<typeof verifyAttestation>[0]> }]> = [
    ['证书链不通到信任的根（另一套根签的中间证书）', '中间证书不是由信任的根证书签发', (d) => ({ att: d.attest(CHALLENGE, { intermediateDer: makePki().intermediateDer }) })],
    ['服务端信任的是另一个根', '中间证书不是由信任的根证书签发', (d) => ({ att: d.attest(CHALLENGE), o: { rootCa: makePki().rootCert } })],
    ['nonce 不符（证书里写的不是 SHA256(authData‖clientDataHash)）', 'nonce 不符', (d) => ({ att: d.attest(CHALLENGE, { nonce: Buffer.alloc(32, 7) }) })],
    ['用别的挑战算的 clientDataHash', 'nonce 不符', (d) => ({ att: d.attest('another-challenge') })],
    ['公钥哈希 ≠ key id（证书里是另一把公钥）', '公钥哈希与 key id 不符', (d) => ({ att: d.attest(CHALLENGE, { leafKey: generateKeyPairSync('ec', { namedCurve: 'prime256v1' }).publicKey }) })],
    ['rpIdHash 与 App ID 不符', 'rpIdHash 与 App ID 不符', (d) => ({ att: d.attest(CHALLENGE, { appId: 'ZZZZZ99999.com.evil.app' }) })],
    ['计数器不为 0', '计数器不为 0', (d) => ({ att: d.attest(CHALLENGE, { counter: 1 }) })],
    ['aaguid 是开发环境但服务只收生产', '不接受 development', (d) => ({ att: d.attest(CHALLENGE, { aaguid: AAGUID_DEV }) })],
    ['aaguid 无法识别', 'aaguid 无法识别', (d) => ({ att: d.attest(CHALLENGE, { aaguid: Buffer.alloc(16, 1) }) })],
    ['credentialId ≠ key id', 'credentialId 与 key id 不符', (d) => ({ att: d.attest(CHALLENGE, { credentialId: Buffer.alloc(32, 9) }) })],
    ['fmt 不是 apple-appattest', 'fmt 不是 apple-appattest', (d) => ({ att: d.attest(CHALLENGE, { fmt: 'packed' }) })],
    ['凭证证书已过期（超出 5 分钟时钟偏差容忍）', '凭证证书 不在有效期内', (d) => ({ att: d.attest(CHALLENGE, { leafNotAfter: new Date(Date.now() - 10 * 60_000) }) })],
    ['不是 CBOR', '不是合法的 CBOR', () => ({ att: Buffer.from([0x1f, 0x00, 0x01]) /* 保留的长度编码 */ })],
  ];
  for (const [name, reason, make] of rejects) {
    it(`拒绝：${name}`, () => {
      const dev = new FakeDevice(pki, TEST_APP_ID);
      const { att, o } = make(dev);
      expect(() => verify(dev, att, o)).toThrow(AttestError);
      expect(() => verify(dev, att, o)).toThrow(reason);
    });
  }

  it('APP_ATTEST_ENV 含 development 时接受开发环境 aaguid', () => {
    const dev = new FakeDevice(pki, TEST_APP_ID, AAGUID_DEV);
    expect(verify(dev, dev.attest(CHALLENGE), { allowedEnvs: ['production', 'development'] }).environment).toBe('development');
  });

  it('根证书可由配置注入，并可钉指纹', () => {
    const dir = mkdtempSync(join(tmpdir(), 'relay-root-'));
    const path = join(dir, 'root.pem');
    writeFileSync(path, toPem(pki.rootDer));
    expect(loadRootCa(path).fingerprint256).toBe(pki.rootCert.fingerprint256);
    expect(loadRootCa(path, pki.rootCert.fingerprint256.toLowerCase()).subject).toContain('Test App Attestation Root CA');
    expect(() => loadRootCa(path, 'AA:BB')).toThrow(AttestError);
  });

  it('CBOR 解码器读得出合成 attestation 的结构', () => {
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const obj = decodeCbor(dev.attest(CHALLENGE)) as Map<unknown, unknown>;
    expect(obj.get('fmt')).toBe('apple-appattest');
    expect(obj.get('authData')).toBeInstanceOf(Uint8Array);
  });
});

describe('assertion 校验', () => {
  const setup = () => {
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const { publicKeySpkiDer } = verify(dev, dev.attest(CHALLENGE));
    return { dev, publicKeySpkiDer };
  };
  const cd = sessionClientData('c1');

  it('签名有效、计数器递增：通过并返回新计数器', () => {
    const { dev, publicKeySpkiDer } = setup();
    expect(verifyAssertion({ assertion: dev.assert(cd), clientData: cd, publicKeySpkiDer, previousCounter: 0, appId: TEST_APP_ID }).counter).toBe(1);
  });
  it('拒绝：计数器没有递增（重放）', () => {
    const { dev, publicKeySpkiDer } = setup();
    const a = dev.assert(cd, { counter: 5 });
    expect(() => verifyAssertion({ assertion: a, clientData: cd, publicKeySpkiDer, previousCounter: 5, appId: TEST_APP_ID })).toThrow('计数器没有递增');
  });
  it('拒绝：clientData 被换掉', () => {
    const { dev, publicKeySpkiDer } = setup();
    const a = dev.assert(cd);
    expect(() =>
      verifyAssertion({ assertion: a, clientData: sessionClientData('c2'), publicKeySpkiDer, previousCounter: 0, appId: TEST_APP_ID }),
    ).toThrow('签名无效');
  });
  it('拒绝：别的私钥签的', () => {
    const { dev, publicKeySpkiDer } = setup();
    const a = dev.assert(cd, { signWith: generateKeyPairSync('ec', { namedCurve: 'prime256v1' }).privateKey });
    expect(() => verifyAssertion({ assertion: a, clientData: cd, publicKeySpkiDer, previousCounter: 0, appId: TEST_APP_ID })).toThrow('签名无效');
  });
  it('拒绝：rpIdHash 不符', () => {
    const { dev, publicKeySpkiDer } = setup();
    const a = dev.assert(cd, { appId: 'ZZZZZ99999.com.evil.app' });
    expect(() => verifyAssertion({ assertion: a, clientData: cd, publicKeySpkiDer, previousCounter: 0, appId: TEST_APP_ID })).toThrow('rpIdHash');
  });
});

describe('App Attest 三步（HTTP 端到端）', () => {
  let h: Harness;
  afterEach(async () => {
    await h.close();
  });

  const challenge = async () => ((await (await h.request('/v1/attest/challenge', { method: 'POST' })).json()) as any).challenge as string;
  const register = async (dev: FakeDevice, ch: string, attestation?: Buffer) =>
    h.postJson('/v1/attest/register', {
      key_id: dev.keyIdB64,
      attestation: (attestation ?? dev.attest(ch)).toString('base64'),
      challenge: ch,
    });
  // 换票要带订阅凭据（假苹果签的交易 JWS），client_data 里写着它的摘要；苹果那边默认这笔订着。订阅各层的反例在 subscription-session.test.ts。
  const session = async (dev: FakeDevice, ch: string, o: { clientData?: Buffer; counter?: number } = {}) => {
    h.appStore.active(TEST_OTID);
    const transaction = h.txJws();
    const clientData = o.clientData ?? sessionClientData(ch, transaction);
    return h.postJson('/v1/session', {
      key_id: dev.keyIdB64,
      assertion: dev.assert(clientData, o.counter !== undefined ? { counter: o.counter } : {}).toString('base64'),
      client_data: clientData.toString('base64'),
      subscription: { transaction },
    });
  };

  it('挑战 → 登记 → 换会话令牌 → 用令牌调掌柜', async () => {
    h = await makeHarness({}, { rootCa: pki.rootCert });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const ch1 = await challenge();
    expect(ch1).toMatch(/^[A-Za-z0-9_-]{76}$/); // 无状态挑战：版本‖过期时间‖随机数‖HMAC，57 字节
    const reg = await register(dev, ch1);
    expect(reg.status).toBe(201);
    expect(await reg.json()).toEqual({ registered: true, environment: 'production' });

    const ch2 = await challenge();
    const s = await session(dev, ch2);
    expect(s.status).toBe(200);
    const sj = (await s.json()) as any;
    expect(sj.token_type).toBe('Bearer');
    expect(sj.expires_in).toBe(3600);
    expect(sj.token).toMatch(/^st2\./);

    const k = await h.signedKeeper({ dev, otid: TEST_OTID, token: sj.token }, simpleBody());
    expect(k.status).toBe(200);
  });

  it('挑战只能用一次、5 分钟后过期', async () => {
    h = await makeHarness({}, { rootCa: pki.rootCert });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const ch = await challenge();
    expect((await register(dev, ch)).status).toBe(201);
    const again = await register(new FakeDevice(pki, TEST_APP_ID), ch);
    expect(((await again.json()) as any).error.code).toBe('challenge_invalid');

    const ch2 = await challenge();
    h.clock.now += 5 * 60 * 1000 + 1;
    const late = await session(dev, ch2);
    expect(late.status).toBe(400);
    expect(((await late.json()) as any).error.code).toBe('challenge_invalid');
  });

  it('坏的 attestation → 403 attestation_invalid，且挑战被烧掉；同一 key 不能登记两次', async () => {
    h = await makeHarness({}, { rootCa: pki.rootCert });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const ch = await challenge();
    const bad = await register(dev, ch, dev.attest(ch, { counter: 3 }));
    expect(bad.status).toBe(403);
    expect(((await bad.json()) as any).error.code).toBe('attestation_invalid');
    expect(h.logs.some((l) => JSON.parse(l).event === 'attestation_rejected')).toBe(true);

    const ch2 = await challenge();
    expect((await register(dev, ch2)).status).toBe(201);
    const ch3 = await challenge();
    const dup = await register(dev, ch3);
    expect(dup.status).toBe(409);
    expect(((await dup.json()) as any).error.code).toBe('device_already_registered');
  });

  it('assertion 重放 / 计数器回退 / 未登记设备 / 停用设备都换不到令牌', async () => {
    h = await makeHarness({}, { rootCa: pki.rootCert });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    expect((await register(dev, await challenge())).status).toBe(201);
    expect((await session(dev, await challenge(), { counter: 10 })).status).toBe(200);
    const replay = await session(dev, await challenge(), { counter: 10 });
    expect(replay.status).toBe(403);
    expect(((await replay.json()) as any).error.code).toBe('assertion_invalid');

    const stranger = new FakeDevice(pki, TEST_APP_ID);
    const unknown = await session(stranger, await challenge());
    expect(((await unknown.json()) as any).error.code).toBe('device_unknown');

    h.store.setRevoked(dev.keyIdB64, true);
    const revoked = await session(dev, await challenge());
    expect(((await revoked.json()) as any).error.code).toBe('device_revoked');
  });

  it('client_data 里的 purpose 不是 session、或挑战不是本服务发的：拒绝', async () => {
    h = await makeHarness({}, { rootCa: pki.rootCert });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    expect((await register(dev, await challenge())).status).toBe(201);
    const ch = await challenge();
    const wrongPurpose = await session(dev, ch, {
      clientData: Buffer.from(JSON.stringify({ challenge: ch, purpose: 'other', transaction_sha256: 'a'.repeat(64) })),
    });
    expect(((await wrongPurpose.json()) as any).error.code).toBe('invalid_request');
    const forged = await session(dev, 'made-up-challenge');
    expect(((await forged.json()) as any).error.code).toBe('challenge_invalid');
  });

  it('没配根证书时登记回 503 relay_misconfigured', async () => {
    h = await makeHarness();
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const r = await register(dev, await challenge());
    expect(r.status).toBe(503);
    expect(((await r.json()) as any).error.code).toBe('relay_misconfigured');
  });

  it('开发环境的设备在 APP_ATTEST_ENV=production,development 下能登记，令牌里记着环境', async () => {
    h = await makeHarness({ APP_ATTEST_ENV: 'production,development' }, { rootCa: pki.rootCert });
    const dev = new FakeDevice(pki, TEST_APP_ID, AAGUID_DEV);
    const r = await register(dev, await challenge());
    expect(await r.json()).toEqual({ registered: true, environment: 'development' });
    const s = (await (await session(dev, await challenge())).json()) as any;
    const payload = JSON.parse(Buffer.from(s.token.split('.')[1], 'base64url').toString());
    expect(payload.env).toBe('development');
  });
});
