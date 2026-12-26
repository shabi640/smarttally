// 第 1 层（RULINGS F8-46）：掌柜端点的每一个请求都要用设备钥匙签名。
// 正例一条，其余全是反例：缺签名、改了请求体、别的设备、别的票、重放、计数器倒退、隔久了、方法 / 路径不对。
import { generateKeyPairSync } from 'node:crypto';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { HEADER_ASSERTION, HEADER_TIMESTAMP, parseTimestamp, requestClientData } from '../src/attest/requestSignature.js';
import { FakeDevice } from './helpers/device.js';
import { textMessage } from './helpers/fakeUpstream.js';
import { makeHarness, simpleBody, TEST_APP_ID, type Harness, type TestSession } from './helpers/harness.js';

let h: Harness;
let s: TestSession;
beforeEach(async () => {
  h = await makeHarness();
  s = h.enroll();
});
afterEach(async () => {
  await h.close();
});

const RAW = JSON.stringify(simpleBody());
const send = (headers: Record<string, string>, body = RAW, token = s.token) =>
  h.postJson('/v1/keeper/messages', body, { authorization: `Bearer ${token}`, ...headers });
const rejected = async (r: Response) => {
  expect(r.status).toBe(401);
  expect(((await r.json()) as any).error.code).toBe('request_signature_invalid');
};
const rejections = () => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === 'request_signature_rejected');

describe('逐请求签名', () => {
  it('签了的请求通过；被签的字节 = 版本、方法、路径、请求体摘要、票的摘要、时间戳', async () => {
    const r = await send(s.dev.signRequest(RAW, s.token, h.clock.now));
    expect(r.status).toBe(200);
    expect(h.upstream.messageCalls()).toHaveLength(1);
    const cd = requestClientData('POST', '/v1/keeper/messages', Buffer.from('{}'), 'tok', '1700000000000').toString('utf8').split('\n');
    expect(cd).toHaveLength(6);
    expect(cd[0]).toBe('ST-RELAY-REQ-1');
    expect(cd[1]).toBe('POST');
    expect(cd[2]).toBe('/v1/keeper/messages');
    expect(cd[3]).toBe('44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a'); // SHA256("{}")
    expect(cd[4]).toMatch(/^[0-9a-f]{64}$/);
    expect(cd[5]).toBe('1700000000000');
  });

  it('每个请求都要签：有票没签名 → 401，不转发；只带一个头也不行', async () => {
    await rejected(await send({}));
    const good = s.dev.signRequest(RAW, s.token, h.clock.now);
    await rejected(await send({ [HEADER_ASSERTION]: good[HEADER_ASSERTION]! }));
    await rejected(await send({ [HEADER_TIMESTAMP]: good[HEADER_TIMESTAMP]! }));
    expect(h.upstream.messageCalls()).toHaveLength(0);
    expect(rejections().every((l) => l.detail === '缺签名头或时间戳头')).toBe(true);
  });

  it('流式请求一样要签', async () => {
    const raw = JSON.stringify(simpleBody('tools', { stream: true }));
    await rejected(await send({}, raw));
    const ok = await send(s.dev.signRequest(raw, s.token, h.clock.now), raw);
    expect(ok.status).toBe(200);
    await ok.text();
  });

  it('请求体被改过（签的是另一份）→ 拒绝', async () => {
    const other = JSON.stringify({ route: 'extract', request: { messages: [{ role: 'user', content: '改过的话' }] } });
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now), other));
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('别的设备拿到票也用不了：用自己的钥匙签 → 拒绝；连那台设备也登记过、有自己的票也不行', async () => {
    const thief = new FakeDevice(h.attestPki, TEST_APP_ID);
    await rejected(await send(thief.signRequest(RAW, s.token, h.clock.now)));
    // 小偷自己也是一台登记过的设备（另一笔订阅），拿别人的票 + 自己的签名
    const other = h.enroll({ dev: thief, otid: '2000000000002002' });
    await rejected(await send(other.dev.signRequest(RAW, s.token, h.clock.now)));
    // 随便一把没登记过的钥匙
    const stray = generateKeyPairSync('ec', { namedCurve: 'prime256v1' }).privateKey;
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now, { signWith: stray })));
    expect(h.upstream.messageCalls()).toHaveLength(0);
    expect(rejections().map((l) => l.detail)).toEqual(['assertion 签名无效', 'assertion 签名无效', 'assertion 签名无效']);
  });

  it('签名绑着票：拿给票 A 签的签名配票 B → 拒绝', async () => {
    h.clock.now += 1000; // 换一秒，两张票的 iat 不同
    const tokenB = h.sessionTokenFor(s.dev.keyIdB64);
    expect(tokenB).not.toBe(s.token);
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now), RAW, tokenB));
    expect((await send(s.dev.signRequest(RAW, tokenB, h.clock.now), RAW, tokenB)).status).toBe(200);
  });

  it('重放：一模一样的请求（同一份签名）第二次来 → 拒绝', async () => {
    const headers = s.dev.signRequest(RAW, s.token, h.clock.now);
    expect((await send(headers)).status).toBe(200);
    await rejected(await send(headers));
    expect(h.upstream.messageCalls()).toHaveLength(1);
    expect(rejections()[0].detail).toBe('计数器没有递增');
  });

  it('重放（并发）：同一份签名同时打进来两次，只有一次能过', async () => {
    h.upstream.enqueue({ kind: 'message', message: textMessage('好') }, { kind: 'message', message: textMessage('好') });
    const headers = s.dev.signRequest(RAW, s.token, h.clock.now);
    const [a, b] = await Promise.all([send(headers), send(headers)]);
    expect([a.status, b.status].sort()).toEqual([200, 401]);
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });

  it('计数器倒退 / 原地不动 → 拒绝；跳着变大可以', async () => {
    expect((await send(s.dev.signRequest(RAW, s.token, h.clock.now, { counter: 10 }))).status).toBe(200);
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now, { counter: 9 })));
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now, { counter: 10 })));
    expect((await send(s.dev.signRequest(RAW, s.token, h.clock.now, { counter: 25 }))).status).toBe(200);
    expect(h.store.getDevice(s.dev.keyIdB64)?.counter).toBe(25);
  });

  it('时间戳：与服务器差超过 300 秒（默认）→ 拒绝，过去和将来都算；拒绝的不消耗计数器', async () => {
    const before = h.store.getDevice(s.dev.keyIdB64)!.counter;
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now - 301_000)));
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now + 301_000)));
    expect(h.store.getDevice(s.dev.keyIdB64)!.counter).toBe(before);
    expect((await send(s.dev.signRequest(RAW, s.token, h.clock.now - 299_000))).status).toBe(200);
    expect((await send(s.dev.signRequest(RAW, s.token, h.clock.now + 299_000))).status).toBe(200);
    expect(h.cfg.requestSignatureMaxSkewSeconds).toBe(300);
  });

  it('截下来隔久了再发：签名本身没毛病，但时间戳过期了 → 拒绝', async () => {
    const headers = s.dev.signRequest(RAW, s.token, h.clock.now);
    h.clock.now += 301_000;
    await rejected(await send(headers));
    expect(rejections()[0].detail).toBe('时间戳超出允许的偏差');
  });

  it('头里的时间戳和签进去的不是同一个 → 拒绝（改时间戳骗不过去）', async () => {
    const headers = s.dev.signRequest(RAW, s.token, h.clock.now, { signedTimestamp: h.clock.now - 200_000 });
    await rejected(await send(headers));
  });

  it('签的是别的方法 / 别的路径 → 拒绝（给别处签的名拿不到这里用）', async () => {
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now, { method: 'GET' })));
    await rejected(await send(s.dev.signRequest(RAW, s.token, h.clock.now, { path: '/v1/session' })));
  });

  it('换会话票时签的那种 client_data 不能当请求签名用', async () => {
    const clientData = Buffer.from(JSON.stringify({ challenge: 'x', purpose: 'session' }));
    const assertion = s.dev.assert(clientData).toString('base64');
    await rejected(await send({ [HEADER_ASSERTION]: assertion, [HEADER_TIMESTAMP]: String(h.clock.now) }));
  });

  it('乱七八糟的签名头 / 时间戳头 → 拒绝', async () => {
    const good = s.dev.signRequest(RAW, s.token, h.clock.now);
    await rejected(await send({ ...good, [HEADER_ASSERTION]: '%%%not-base64%%%' }));
    await rejected(await send({ ...good, [HEADER_ASSERTION]: Buffer.from('not cbor at all').toString('base64') }));
    for (const ts of ['', 'abc', '-1', '1.5', '17000000000001700000000000', ' 1700000000000']) {
      expect(parseTimestamp(ts)).toBeUndefined();
    }
    await rejected(await send({ ...good, [HEADER_TIMESTAMP]: 'yesterday' }));
    expect(h.upstream.messageCalls()).toHaveLength(0);
  });

  it('为别的 App ID 签的 → 拒绝', async () => {
    const alien = new FakeDevice(h.attestPki, 'ZZZZZ99999.com.evil.app');
    const session = h.enroll({ dev: alien, otid: '2000000000003003' });
    const r = await h.signedKeeper(session, simpleBody());
    await rejected(r);
    expect(rejections()[0].detail).toContain('rpIdHash');
  });

  it('签名过了才解析请求体：没签名的坏 JSON 得到的是 401，不是 400', async () => {
    await rejected(await send({}, '{not json'));
    const r = await send(s.dev.signRequest('{not json', s.token, h.clock.now), '{not json');
    expect(r.status).toBe(400);
    expect(((await r.json()) as any).error.code).toBe('invalid_json');
  });
});
