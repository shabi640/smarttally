// 复审 · 中：当时挑战有全局上限（同时存活 10,000 个，5 分钟过期），而按 IP 的限速是按「完整地址」算的。
// 一个人手里有一个 IPv6 /64（家用宽带、任何云主机都是这样分的）就有 2^64 个地址：每个地址领一次挑战，
// 约 34 次 / 秒就能把 10,000 个名额一直占满——之后所有人领挑战都回 429，新设备登记不了、老设备换不了令牌，掌柜全线停摆。
// 修法（已落地）：把挑战做成无状态的（HMAC 签名 + 过期时间，发的时候什么都不存，只记用过的），去掉全局名额。
// 第三轮 RS3（RULINGS F10-70）把按 IP 的限速整道去掉了：这里不再指望「领多了被限速」，接着钉的是「领挑战不占服务器的状态」——
// 连领 10,000 次全是 200，库里一行都没多；洪水之前领的、之后领的挑战都照样能拿去登记。
// （内存这一侧：发挑战只取 16 个随机字节、算一次 HMAC，什么都不存；服务也不再读来源地址，没有按来源记账的地方——no-client-ip.test.ts 扫源码钉着。）

import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { FakeDevice, makePki } from '../helpers/device.js';
import { makeHarness, TEST_APP_ID, type Harness } from '../helpers/harness.js';

/** 库里每张表各有几行。 */
const rowCounts = (h: Harness): Record<string, number> => {
  const tables = h.store.db.prepare("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name").all() as Array<{ name: string }>;
  return Object.fromEntries(tables.map(({ name }) => [name, (h.store.db.prepare(`SELECT COUNT(*) AS n FROM ${name}`).get() as { n: number }).n]));
};

describe('复审 · 领挑战不占服务器的状态：洪水之后什么都没多', () => {
  const pki = makePki();
  let h: Harness;
  beforeEach(async () => {
    h = await makeHarness({}, { pki });
  });
  afterEach(() => h.close());

  const registerWith = (challenge: string) => {
    const dev = new FakeDevice(pki, TEST_APP_ID);
    return h.postJson('/v1/attest/register', { key_id: dev.keyIdB64, attestation: dev.attest(challenge).toString('base64'), challenge });
  };

  it('同一个 /64 里换着地址连领 10,000 次挑战：全是 200（不限速），库里一行都没多；洪水前后领的挑战都还能拿去登记', async () => {
    const before = await h.challenge();
    const empty = rowCounts(h);
    expect(Object.keys(empty).length).toBeGreaterThan(0);
    expect(Object.values(empty).every((n) => n === 0)).toBe(true);
    let notOk = 0;
    for (let i = 0; i < 10_000; i++) {
      // 生产里这个头由 Caddy 写成它看到的对端地址；这里直接写，等价。服务已经不看它了。
      const ip = `2001:db8:0:1:${(i >> 16).toString(16)}:${(i & 0xffff).toString(16)}::1`;
      const res = await h.request('/v1/attest/challenge', { method: 'POST', headers: { 'x-forwarded-for': ip } });
      if (res.status !== 200) notOk++;
    }
    expect(notOk).toBe(0);
    expect(rowCounts(h)).toEqual(empty);
    const after = await h.challenge();
    expect((await registerWith(before)).status).toBe(201);
    expect((await registerWith(after)).status).toBe(201);
  }, 60_000);
});
