// 上架前改动三：App Store Server API 的主机名换成苹果 2026-05-05 起推荐的那个（api.storekit.apple.com；沙盒 api.storekit-sandbox.apple.com，
// 两个主机名都对过《Get All Subscription Statuses》页的原文，2026-11-17 读的）。旧的那一对（api.storekit.itunes.apple.com / api.storekit-sandbox.itunes.apple.com）
// 苹果说继续支持：APPSTORE_API_LEGACY_HOSTS=true 就改回旧的（新主机名连不上时改 .env 重启即可，不用重建镜像）。
// 只有这两套、写死在代码里：配置里没有能塞任意地址的项——「服务器自己去问苹果」靠的就是 TLS 连到的确实是苹果。
import { readFileSync } from 'node:fs';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { APPSTORE_API_HOSTS, APPSTORE_API_HOSTS_LEGACY, AppStoreServerApi } from '../../src/appstore/serverApi.js';
import { ConfigError, loadConfig } from '../../src/config.js';
import { FakeAppStore, FAKE_APPLE_HOSTS, makeStoreKitPki } from '../helpers/appstore.js';
import { FakeDevice, makePki, type TestPki } from '../helpers/device.js';
import { FAKE_API_KEY } from '../helpers/fakeUpstream.js';
import { makeHarness, TEST_APP_ID, TEST_BUNDLE_ID, TEST_OTID, TEST_SECRET, type Harness } from '../helpers/harness.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
let h: Harness;
afterEach(async () => {
  await h?.close();
  h = undefined as unknown as Harness;
});
const start = async (env: Record<string, string> = {}) => {
  h = await makeHarness(env, { pki });
};
const OTID2 = '2000000000004004';
/** 登记一台设备、苹果说订着、换票；返回苹果这一问的地址。 */
const askedUrl = async (otid: string, environment: 'Production' | 'Sandbox') => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  h.appStore.active(otid);
  const before = h.appStore.calls.length;
  const r = await h.openSession(dev, h.txJws(otid, { environment }));
  expect(r.status).toBe(200);
  expect(h.appStore.calls).toHaveLength(before + 1);
  return h.appStore.calls[before]!.url;
};

describe('主机名', () => {
  it('默认：生产问 https://api.storekit.apple.com/inApps/v1/subscriptions/<交易号>，沙盒问 https://api.storekit-sandbox.apple.com/…', async () => {
    await start({ APPSTORE_ALLOW_SANDBOX: 'true' });
    expect(await askedUrl(TEST_OTID, 'Production')).toBe(`https://api.storekit.apple.com/inApps/v1/subscriptions/${TEST_OTID}`);
    expect(await askedUrl(OTID2, 'Sandbox')).toBe(`https://api.storekit-sandbox.apple.com/inApps/v1/subscriptions/${OTID2}`);
  });

  it('APPSTORE_API_LEGACY_HOSTS=true → 问旧的那两个；配置默认 false，写错（maybe）报 ConfigError', async () => {
    await start({ APPSTORE_ALLOW_SANDBOX: 'true', APPSTORE_API_LEGACY_HOSTS: 'true' });
    expect(h.cfg.appStoreApiLegacyHosts).toBe(true);
    expect(await askedUrl(TEST_OTID, 'Production')).toBe(`https://api.storekit.itunes.apple.com/inApps/v1/subscriptions/${TEST_OTID}`);
    expect(await askedUrl(OTID2, 'Sandbox')).toBe(`https://api.storekit-sandbox.itunes.apple.com/inApps/v1/subscriptions/${OTID2}`);

    const base = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };
    expect(loadConfig(base).appStoreApiLegacyHosts).toBe(false);
    expect(loadConfig({ ...base, APPSTORE_API_LEGACY_HOSTS: 'false' }).appStoreApiLegacyHosts).toBe(false);
    expect(loadConfig({ ...base, APPSTORE_API_LEGACY_HOSTS: '1' }).appStoreApiLegacyHosts).toBe(true);
    expect(() => loadConfig({ ...base, APPSTORE_API_LEGACY_HOSTS: 'maybe' })).toThrow(ConfigError);
    expect(() => loadConfig({ ...base, APPSTORE_API_LEGACY_HOSTS: 'maybe' })).toThrow('APPSTORE_API_LEGACY_HOSTS');
  });

  it('只有这两套写死的表：四个值都以 https://api.storekit 开头、以 apple.com 结尾；客户端只能在两张表里选；配置里没有能塞任意地址的项', async () => {
    expect(APPSTORE_API_HOSTS).toEqual(FAKE_APPLE_HOSTS.current);
    expect(APPSTORE_API_HOSTS_LEGACY).toEqual(FAKE_APPLE_HOSTS.legacy);
    for (const host of [...Object.values(APPSTORE_API_HOSTS), ...Object.values(APPSTORE_API_HOSTS_LEGACY)]) {
      expect(host.startsWith('https://api.storekit')).toBe(true);
      expect(host.endsWith('apple.com')).toBe(true);
    }

    // 客户端：只认 'current' / 'legacy'，别的值（例如一个 URL）进不来
    const apple = new FakeAppStore(makeStoreKitPki(), TEST_BUNDLE_ID, () => Date.now());
    const creds = { issuerId: apple.issuerId, keyId: apple.keyId, privateKey: apple.apiKey.privateKey, bundleId: TEST_BUNDLE_ID };
    for (const bogus of ['https://evil.example', 'CURRENT', '', 'api.storekit.apple.com']) {
      expect(() => new AppStoreServerApi(creds, apple.fetch, 1_000, Date.now, { hostSet: bogus as never }), `hostSet=${bogus}`).toThrow();
    }
    expect(apple.calls).toEqual([]);

    // 配置：没有任何一项（读出来的字段、模板里的键）能放别的地址；env 里硬塞也没用——问的还是写死的那个
    const evil = 'https://evil.example';
    await start({
      APPSTORE_API_URL: evil,
      APPSTORE_API_HOST: evil,
      APPSTORE_API_BASE_URL: evil,
      APPSTORE_API_HOSTS: evil,
      APPSTORE_SERVER_API_URL: evil,
    });
    for (const [key, value] of Object.entries(h.cfg)) {
      if (/appstore/i.test(key)) expect(typeof value === 'string' && /^https?:/i.test(value), `cfg.${key}`).toBe(false);
    }
    expect(await askedUrl(TEST_OTID, 'Production')).toBe(`https://api.storekit.apple.com/inApps/v1/subscriptions/${TEST_OTID}`);
    expect(h.appStore.calls.every((c) => !c.url.includes('evil'))).toBe(true);
    const template = readFileSync(new URL('../../.env.example', import.meta.url), 'utf8');
    const apiKeys = [...template.matchAll(/^#?\s*(APPSTORE_[A-Z_]*API[A-Z_]*)=/gm)].map((m) => m[1]);
    expect(apiKeys).toEqual(['APPSTORE_API_LEGACY_HOSTS']);
  });
});
