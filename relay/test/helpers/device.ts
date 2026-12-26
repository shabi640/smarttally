// 合成的 App Attest：自造一套「根 → 中间 → 凭证证书」，模拟 iPhone 上 DCAppAttestService 的
// attestKey / generateAssertion 产物。根证书通过 rootCa 参数注入服务（生产用的是苹果的根）。

import { X509Certificate, createHash, generateKeyPairSync, sign, type KeyObject } from 'node:crypto';
import { APP_ATTEST_NONCE_OID } from '../../src/attest/appAttest.js';
import { HEADER_ASSERTION, HEADER_TIMESTAMP, requestClientData } from '../../src/attest/requestSignature.js';
import { explicit, extension, makeCert, octet, seq } from './der.js';
import { cborMap, encodeCbor } from './cbor.js';

const sha256 = (...parts: Uint8Array[]) => {
  const h = createHash('sha256');
  for (const p of parts) h.update(p);
  return h.digest();
};

export const AAGUID_PROD = Buffer.concat([Buffer.from('appattest'), Buffer.alloc(7)]);
export const AAGUID_DEV = Buffer.from('appattestdevelop');

const DAY = 86_400_000;

export interface TestPki {
  rootCert: X509Certificate;
  rootDer: Buffer;
  intermediateDer: Buffer;
  intermediateKey: KeyObject;
}

export function makePki(now = Date.now()): TestPki {
  const root = generateKeyPairSync('ec', { namedCurve: 'secp384r1' });
  const inter = generateKeyPairSync('ec', { namedCurve: 'secp384r1' });
  const rootDer = makeCert({
    serial: 1,
    subjectCN: 'Test App Attestation Root CA',
    issuerCN: 'Test App Attestation Root CA',
    publicKey: root.publicKey,
    signerKey: root.privateKey,
    hash: 'sha384',
    isCA: true,
    notBefore: new Date(now - 365 * DAY),
    notAfter: new Date(now + 3650 * DAY),
  });
  const intermediateDer = makeCert({
    serial: 2,
    subjectCN: 'Test App Attestation CA 1',
    issuerCN: 'Test App Attestation Root CA',
    publicKey: inter.publicKey,
    signerKey: root.privateKey,
    hash: 'sha384',
    isCA: true,
    notBefore: new Date(now - 30 * DAY),
    notAfter: new Date(now + 365 * DAY),
  });
  return { rootCert: new X509Certificate(rootDer), rootDer, intermediateDer, intermediateKey: inter.privateKey };
}

export interface AttestOverrides {
  appId?: string;
  counter?: number;
  aaguid?: Buffer;
  credentialId?: Buffer;
  nonce?: Buffer; // 直接写一个错的 nonce 进证书
  leafKey?: KeyObject; // 证书里放另一把公钥
  fmt?: string;
  intermediateDer?: Buffer; // 换一张中间证书（如另一个根签的）
  leafNotAfter?: Date;
}

export class FakeDevice {
  readonly keyPair = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  readonly keyId: Buffer;
  counter = 0;

  constructor(
    readonly pki: TestPki,
    readonly appId: string,
    readonly aaguid: Buffer = AAGUID_PROD,
  ) {
    const jwk = this.keyPair.publicKey.export({ format: 'jwk' });
    const point = Buffer.concat([Buffer.from([4]), Buffer.from(jwk.x!, 'base64url'), Buffer.from(jwk.y!, 'base64url')]);
    this.keyId = sha256(point);
  }

  get keyIdB64() {
    return this.keyId.toString('base64');
  }

  /** 相当于 DCAppAttestService.attestKey(keyId, clientDataHash: SHA256(challenge))。 */
  attest(challenge: string, o: AttestOverrides = {}, now = Date.now()): Buffer {
    const credId = o.credentialId ?? this.keyId;
    const counter = Buffer.alloc(4);
    counter.writeUInt32BE(o.counter ?? 0);
    const credLen = Buffer.alloc(2);
    credLen.writeUInt16BE(credId.length);
    const coseKey = encodeCbor(new Map([[1, 2], [3, -7]]));
    const authData = Buffer.concat([
      sha256(Buffer.from(o.appId ?? this.appId, 'utf8')),
      Buffer.from([0x40]),
      counter,
      o.aaguid ?? this.aaguid,
      credLen,
      credId,
      coseKey,
    ]);
    const clientDataHash = sha256(Buffer.from(challenge, 'utf8'));
    const nonce = o.nonce ?? sha256(authData, clientDataHash);
    const leafDer = makeCert({
      serial: 3,
      subjectCN: 'test-device-credential',
      issuerCN: 'Test App Attestation CA 1',
      publicKey: o.leafKey ?? this.keyPair.publicKey,
      signerKey: this.pki.intermediateKey,
      hash: 'sha256',
      isCA: false,
      notBefore: new Date(now - DAY),
      notAfter: o.leafNotAfter ?? new Date(now + 30 * DAY),
      extraExtensions: [extension(APP_ATTEST_NONCE_OID, seq(explicit(1, octet(nonce))))],
    });
    return encodeCbor(
      cborMap({
        fmt: o.fmt ?? 'apple-appattest',
        attStmt: cborMap({ x5c: [leafDer, o.intermediateDer ?? this.pki.intermediateDer], receipt: Buffer.from('fake-receipt') }),
        authData,
      }),
    );
  }

  /** 相当于 DCAppAttestService.generateAssertion(keyId, clientDataHash: SHA256(clientData))。 */
  assert(clientData: Buffer, o: { counter?: number; appId?: string; signWith?: KeyObject } = {}): Buffer {
    this.counter = o.counter ?? this.counter + 1;
    const counter = Buffer.alloc(4);
    counter.writeUInt32BE(this.counter);
    const authenticatorData = Buffer.concat([sha256(Buffer.from(o.appId ?? this.appId, 'utf8')), Buffer.from([0x00]), counter]);
    const nonce = sha256(authenticatorData, sha256(clientData));
    const signature = sign('sha256', nonce, o.signWith ?? this.keyPair.privateKey);
    return encodeCbor(cborMap({ signature, authenticatorData }));
  }

  get publicKeySpkiDer(): Buffer {
    return this.keyPair.publicKey.export({ type: 'spki', format: 'der' });
  }

  /**
   * 逐请求签名（PROTOCOL §8.0）：相当于 App 对 clientData =「版本\n方法\n路径\nSHA256(请求体)\nSHA256(会话票)\n时间戳」
   * 调 generateAssertion，再把 assertion 与时间戳放进两个请求头。
   */
  signRequest(
    body: string | Uint8Array,
    token: string,
    timestampMs: number,
    o: { counter?: number; signWith?: KeyObject; method?: string; path?: string; signedBody?: string | Uint8Array; signedToken?: string; signedTimestamp?: number } = {},
  ): Record<string, string> {
    const bytes = (v: string | Uint8Array) => (typeof v === 'string' ? Buffer.from(v, 'utf8') : v);
    const clientData = requestClientData(
      o.method ?? 'POST',
      o.path ?? '/v1/keeper/messages',
      bytes(o.signedBody ?? body),
      o.signedToken ?? token,
      String(o.signedTimestamp ?? timestampMs),
    );
    const assertion = this.assert(clientData, { ...(o.counter !== undefined ? { counter: o.counter } : {}), ...(o.signWith ? { signWith: o.signWith } : {}) });
    return { [HEADER_ASSERTION]: assertion.toString('base64'), [HEADER_TIMESTAMP]: String(timestampMs) };
  }
}

const sha256hex = (s: string) => createHash('sha256').update(s, 'utf8').digest('hex');

/** 换会话票时签的 client_data。带了订阅凭据（交易 JWS）就把它的摘要写进去（PROTOCOL §5）；键序与 App 一样按字母序。 */
export const sessionClientData = (challenge: string, transactionJws?: string) =>
  Buffer.from(
    JSON.stringify(
      transactionJws === undefined
        ? { challenge, purpose: 'session' }
        : { challenge, purpose: 'session', transaction_sha256: sha256hex(transactionJws) },
    ),
    'utf8',
  );
