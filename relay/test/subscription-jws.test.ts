// 第 2 层的前半（RULINGS F8-46）：App 带来的订阅凭据——验苹果的证书链与签名，核 bundle id、商品、环境、没过期、没撤销。
// 证书链是测试里现造的假货（helpers/appstore.ts），不是苹果的。
import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { beforeAll, describe, expect, it } from 'vitest';
import { JwsError, loadAppStoreRootCa, sha256Hex, verifyAppleJws } from '../src/appstore/jws.js';
import { readTransaction, SubscriptionReject, type SubscriptionExpectations } from '../src/appstore/subscription.js';
import { makeStoreKitPki, signJws, TEST_PRODUCT_ID, txPayload, type StoreKitPki } from './helpers/appstore.js';
import { toPem } from './helpers/der.js';
import { TEST_BUNDLE_ID, TEST_OTID } from './helpers/harness.js';

const NOW = Date.now();
let pki: StoreKitPki;
beforeAll(() => {
  pki = makeStoreKitPki(NOW);
});
const verify = (jws: string, root = pki.rootCert, now = NOW) => verifyAppleJws(jws, root, new Date(now));
const payload = (o: Record<string, unknown> = {}) => txPayload(TEST_BUNDLE_ID, TEST_OTID, NOW, o);

describe('苹果签名的 JWS：证书链与签名', () => {
  it('合格的通过，返回体', () => {
    const out = verify(signJws(pki, payload()));
    expect(out.originalTransactionId).toBe(TEST_OTID);
    expect(out.bundleId).toBe(TEST_BUNDLE_ID);
  });

  const rejects: Array<[string, string, () => { jws: string; root?: StoreKitPki; now?: number }]> = [
    ['另一个根签出来的整条链（伪造的「苹果」）', 'x5c 的根证书不是信任的苹果根证书', () => ({ jws: signJws(makeStoreKitPki(NOW), payload()) })],
    ['服务器信任的是另一个根', 'x5c 的根证书不是信任的苹果根证书', () => ({ jws: signJws(pki, payload()), root: makeStoreKitPki(NOW) })],
    [
      'x5c 末尾放着信任的根，但中间证书其实是别的根签的',
      '中间证书不是由信任的根证书签发',
      () => {
        const evil = makeStoreKitPki(NOW);
        return { jws: signJws(evil, payload(), { x5c: [evil.leafDer, evil.intermediateDer, pki.rootDer] }) };
      },
    ],
    [
      '叶证书不是那张中间证书签的',
      '叶证书不是由中间证书签发',
      () => {
        const evil = makeStoreKitPki(NOW);
        return { jws: signJws(evil, payload(), { x5c: [evil.leafDer, pki.intermediateDer, pki.rootDer] }) };
      },
    ],
    [
      '叶证书没有苹果的标记扩展（同一个根下别的用途的证书）',
      '叶证书缺苹果的标记扩展',
      () => {
        const p = makeStoreKitPki(NOW, { leafMarker: false });
        return { jws: signJws(p, payload()), root: p };
      },
    ],
    [
      '中间证书没有苹果的标记扩展',
      '中间证书缺苹果的标记扩展',
      () => {
        const p = makeStoreKitPki(NOW, { intermediateMarker: false });
        return { jws: signJws(p, payload()), root: p };
      },
    ],
    [
      '叶证书过期（超出 5 分钟时钟偏差容忍）',
      '叶证书不在有效期内',
      () => {
        const p = makeStoreKitPki(NOW, { leafNotAfter: new Date(NOW - 10 * 60_000) });
        return { jws: signJws(p, payload()), root: p };
      },
    ],
    ['服务器的钟拨到证书链都过期之后', '不在有效期内', () => ({ jws: signJws(pki, payload()), now: NOW + 4000 * 86_400_000 })],
    [
      '叶证书的公钥不是 P-256',
      '叶证书的公钥不是 P-256',
      () => {
        const p = makeStoreKitPki(NOW, { leafCurve: 'secp384r1' });
        return { jws: signJws(p, payload()), root: p };
      },
    ],
    ['别的私钥签的（证书链是真的，签名对不上）', 'JWS 签名无效', () => ({ jws: signJws(pki, payload(), { signWith: generateKeyPairSync('ec', { namedCurve: 'prime256v1' }).privateKey }) })],
    ['签完之后体被换掉（把到期日改到十年后）', 'JWS 签名无效', () => ({ jws: signJws(pki, payload(), { tamperPayload: payload({ expiresDate: NOW + 3650 * 86_400_000 }) }) })],
    ['alg 不是 ES256（none）', 'alg 不是 ES256', () => ({ jws: signJws(pki, payload(), { alg: 'none' }) })],
    ['alg 不是 ES256（HS256）', 'alg 不是 ES256', () => ({ jws: signJws(pki, payload(), { alg: 'HS256' }) })],
    ['x5c 只有两张证书', 'x5c 应正好有三张证书', () => ({ jws: signJws(pki, payload(), { x5c: [pki.leafDer, pki.intermediateDer] }) })],
    ['x5c 有四张证书', 'x5c 应正好有三张证书', () => ({ jws: signJws(pki, payload(), { x5c: [pki.leafDer, pki.intermediateDer, pki.intermediateDer, pki.rootDer] }) })],
    ['不是三段', '不是紧凑格式的三段', () => ({ jws: 'scripted.transaction' })],
    ['App 假实现给的假凭据（不是 JWS）', 'JWS 头不是 JSON', () => ({ jws: 'scripted.transaction.jws' })],
    ['空串', 'JWS 为空或太长', () => ({ jws: '' })],
    ['太长', 'JWS 为空或太长', () => ({ jws: 'a'.repeat(40_000) + '.b.c' })],
  ];
  for (const [name, reason, make] of rejects) {
    it(`拒绝：${name}`, () => {
      const { jws, root, now } = make();
      expect(() => verify(jws, (root ?? pki).rootCert, now)).toThrow(JwsError);
      expect(() => verify(jws, (root ?? pki).rootCert, now)).toThrow(reason);
    });
  }

  it('去掉签名那一段 / 签名长度不对 → 拒绝', () => {
    const [h, p, s] = signJws(pki, payload()).split('.');
    expect(() => verify(`${h}.${p}.`)).toThrow(JwsError);
    expect(() => verify(`${h}.${p}.${s!.slice(0, 40)}`)).toThrow('签名长度不对');
  });

  it('根证书由配置注入，并钉指纹：指纹不符就不载入', () => {
    const dir = mkdtempSync(join(tmpdir(), 'relay-appstore-root-'));
    const path = join(dir, 'test-only-fake-root.pem');
    writeFileSync(path, toPem(pki.rootDer));
    expect(loadAppStoreRootCa(path, pki.rootCert.fingerprint256).fingerprint256).toBe(pki.rootCert.fingerprint256);
    expect(loadAppStoreRootCa(path, pki.rootCert.fingerprint256.replaceAll(':', '').toLowerCase()).subject).toContain('TEST ONLY');
    expect(() => loadAppStoreRootCa(path, 'AA:BB')).toThrow(JwsError);
  });

  it('凭据摘要：小写十六进制的 SHA-256', () => {
    expect(sha256Hex('abc')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });
});

describe('交易里写的东西：bundle、商品、环境、撤销、到期', () => {
  const expect0: SubscriptionExpectations = { bundleId: TEST_BUNDLE_ID, productId: TEST_PRODUCT_ID, allowSandbox: false };
  const read = (o: Record<string, unknown>, e = expect0) => readTransaction(payload(o), e, NOW);
  const code = (fn: () => unknown) => {
    try {
      fn();
    } catch (e) {
      if (e instanceof SubscriptionReject) return e.code;
      throw e;
    }
    return 'accepted';
  };

  it('合格的交易：读出原始交易号、环境、到期时间、开始时间（purchaseDate）', () => {
    expect(read({})).toEqual({
      originalTransactionId: TEST_OTID,
      environment: 'Production',
      expiresMs: NOW + 25 * 86_400_000,
      purchaseMs: NOW - 5 * 86_400_000,
    });
  });
  it('开始时间读不出（没有 / 不是正数）只记成 undefined，不拒（只有苹果回的那笔才要用它，那边自己判）', () => {
    for (const purchaseDate of [undefined, null, 'yesterday', 0, -1, Number.NaN]) {
      expect(read({ purchaseDate }).purchaseMs).toBeUndefined();
    }
  });
  it('别的 App 的交易（bundle id 不符）→ subscription_invalid', () => {
    expect(code(() => read({ bundleId: 'com.someone.else' }))).toBe('subscription_invalid');
  });
  it('别的商品 → subscription_invalid', () => {
    expect(code(() => read({ productId: 'mingzhouli.paylog.personal.finance.yearly' }))).toBe('subscription_invalid');
    expect(code(() => read({ productId: undefined }))).toBe('subscription_invalid');
  });
  it('沙盒：开关关着（默认）→ subscription_sandbox_rejected；开了才收', () => {
    expect(code(() => read({ environment: 'Sandbox' }))).toBe('subscription_sandbox_rejected');
    expect(read({ environment: 'Sandbox' }, { ...expect0, allowSandbox: true }).environment).toBe('Sandbox');
  });
  it('本地 StoreKit 配置文件的环境（Xcode / LocalTesting）或没写环境：开不开沙盒都不收', () => {
    for (const environment of ['Xcode', 'LocalTesting', 'production', '', undefined, 1]) {
      expect(code(() => read({ environment }))).toBe('subscription_invalid');
      expect(code(() => read({ environment }, { ...expect0, allowSandbox: true }))).toBe('subscription_invalid');
    }
  });
  it('已撤销（退款 / 家人共享收回）→ subscription_revoked', () => {
    expect(code(() => read({ revocationDate: NOW - 1000, revocationReason: 0 }))).toBe('subscription_revoked');
  });
  it('已过到期时间 → subscription_expired；刚好到点也算过期', () => {
    expect(code(() => read({ expiresDate: NOW - 1 }))).toBe('subscription_expired');
    expect(code(() => read({ expiresDate: NOW }))).toBe('subscription_expired');
    expect(read({ expiresDate: NOW + 1 }).expiresMs).toBe(NOW + 1);
    // 不给「此刻」就只读不判（App 带来的凭据过没过期，要结合苹果的回答判：宽限期里它本来就是过期的）
    expect(readTransaction(payload({ expiresDate: NOW - 1 }), expect0).expiresMs).toBe(NOW - 1);
  });
  it('没有到期时间（不是订阅）/ 没有原始交易号 / 交易号不是数字串 → subscription_invalid', () => {
    expect(code(() => read({ expiresDate: undefined }))).toBe('subscription_invalid');
    expect(code(() => read({ expiresDate: 'tomorrow' }))).toBe('subscription_invalid');
    expect(code(() => read({ originalTransactionId: undefined }))).toBe('subscription_invalid');
    expect(code(() => read({ originalTransactionId: '12/../34' }))).toBe('subscription_invalid');
    expect(code(() => read({ originalTransactionId: 1234 }))).toBe('subscription_invalid');
  });
});
