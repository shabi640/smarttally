// App Store Server Notifications V2（RULINGS F8-46 第 3 层：退款、取消马上生效）。
// 苹果把 {"signedPayload": "<JWS>"} POST 到我们在 App Store Connect 里填的地址。这个端点没有别的鉴权，
// 能信的只有 JWS 本身：证书链到钉住的苹果根、签名对、bundle id 是本 App、环境是本服务收的。
//
// 原则：**通知只能收紧，不能放行**。退款 / 撤销 / 到期类的通知当场作废这笔订阅名下所有会话票；
// 续订、重新订、退款被撤回这类「好消息」不改变任何放行状态——下一次建会话时服务器照旧自己去问苹果。
// 所以重放一条旧通知最多让用户多握一次手，换不来任何访问。
//
// ⚠️ 通知类型与字段名照苹果文档的记忆写的，没有拿真通知对过（见 README「首次联调」）。

import type { X509Certificate } from 'node:crypto';
import { JwsError, MAX_NOTIFICATION_JWS_CHARS, verifyAppleJws } from './jws.js';
import { SubscriptionReject, type SubscriptionExpectations } from './subscription.js';
import type { AppStoreEnvironment } from './serverApi.js';

/** 一条通知对这笔订阅做什么。 */
export type NotificationEffect =
  | 'revoke' // 退款 / 撤销：状态记成 revoked，会话票全部作废
  | 'expire' // 到期 / 宽限期过了：状态记成 expired，会话票全部作废
  | 'billing_retry' // 扣款没成、没有宽限期：状态记成 billing_retry，会话票全部作废
  | 'grace' // 扣款没成、在宽限期：只记状态（票本来就不会活过原到期日）
  | 'auto_renew_off' // 关了自动续：只记一笔
  | 'auto_renew_on'
  | 'none'; // 好消息或与放行无关的：只记收到过

export interface DecodedNotification {
  uuid: string;
  type: string;
  subtype: string | undefined;
  environment: AppStoreEnvironment;
  /** 这条通知说的是哪笔订阅（本 App 的掌柜联网订阅才有）；没有 = 只确认收到。 */
  originalTransactionId: string | undefined;
  effect: NotificationEffect;
}

export function effectOf(type: string, subtype: string | undefined): NotificationEffect {
  switch (type) {
    case 'REFUND':
    case 'REVOKE':
      return 'revoke';
    case 'EXPIRED':
    case 'GRACE_PERIOD_EXPIRED':
      return 'expire';
    case 'DID_FAIL_TO_RENEW':
      return subtype === 'GRACE_PERIOD' ? 'grace' : 'billing_retry';
    case 'DID_CHANGE_RENEWAL_STATUS':
      return subtype === 'AUTO_RENEW_DISABLED' ? 'auto_renew_off' : subtype === 'AUTO_RENEW_ENABLED' ? 'auto_renew_on' : 'none';
    default:
      return 'none';
  }
}

const NAME = /^[A-Z0-9_]{1,64}$/;
const UUID = /^[0-9a-fA-F-]{8,64}$/;

/** 验一条通知。验不过抛 JwsError（签名 / 结构）或 SubscriptionReject（bundle / 沙盒）。 */
export function decodeNotification(signedPayload: string, rootCa: X509Certificate, now: Date, expect: SubscriptionExpectations): DecodedNotification {
  const payload = verifyAppleJws(signedPayload, rootCa, now, MAX_NOTIFICATION_JWS_CHARS);
  const uuid = payload.notificationUUID;
  const type = payload.notificationType;
  const subtype = payload.subtype;
  if (typeof uuid !== 'string' || !UUID.test(uuid)) throw new JwsError('通知缺 notificationUUID');
  if (typeof type !== 'string' || !NAME.test(type)) throw new JwsError('通知缺 notificationType');
  if (subtype !== undefined && subtype !== null && (typeof subtype !== 'string' || !NAME.test(subtype))) throw new JwsError('通知的 subtype 不对');
  const data = payload.data;
  if (typeof data !== 'object' || data === null || Array.isArray(data)) {
    // 没有 data 的通知（例如只带 summary 的）：与某一笔订阅无关。但它没写 bundle id 与环境，无从核对——不收。
    throw new JwsError('通知没有 data');
  }
  const d = data as Record<string, unknown>;
  if (d.bundleId !== expect.bundleId) throw new SubscriptionReject('subscription_invalid', '通知的 bundle id 不是本 App');
  const env = d.environment;
  if (env === 'Sandbox') {
    if (!expect.allowSandbox) throw new SubscriptionReject('subscription_sandbox_rejected', '沙盒环境的通知，本服务没有打开沙盒开关');
  } else if (env !== 'Production') {
    throw new SubscriptionReject('subscription_invalid', '通知的环境不是 Production / Sandbox');
  }
  const base = { uuid, type, subtype: typeof subtype === 'string' ? subtype : undefined, environment: env } as const;

  if (typeof d.signedTransactionInfo !== 'string') return { ...base, originalTransactionId: undefined, effect: 'none' };
  // 通知里的交易也要验（同一条链、同一套检查），只取它的原始交易号与商品——状态以通知类型为准。
  const tx = verifyAppleJws(d.signedTransactionInfo, rootCa, now);
  if (tx.bundleId !== expect.bundleId) throw new SubscriptionReject('subscription_invalid', '通知里交易的 bundle id 不是本 App');
  if (tx.environment !== env) throw new JwsError('通知里交易的环境与通知不一致');
  const otid = tx.originalTransactionId;
  if (typeof otid !== 'string' || !/^[0-9]{1,40}$/.test(otid)) throw new JwsError('通知里的交易缺原始交易号');
  // 别的商品（以后若有）的通知：确认收到，不动任何状态。
  if (tx.productId !== expect.productId) return { ...base, originalTransactionId: undefined, effect: 'none' };
  return { ...base, originalTransactionId: otid, effect: effectOf(type, base.subtype) };
}
