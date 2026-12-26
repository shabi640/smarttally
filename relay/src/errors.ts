// 本服务对 App 说的错误。App 只按 code 分支，message 只给人看、措辞可能变。
// 完整清单与含义见 PROTOCOL.md §9。

export type ErrorCode =
  // 请求本身
  | 'invalid_json'
  | 'invalid_request'
  | 'field_not_allowed'
  | 'tool_not_allowed'
  | 'block_not_allowed'
  | 'unsupported_media_type'
  | 'payload_too_large'
  | 'not_found'
  | 'method_not_allowed'
  // 身份
  | 'unauthorized'
  | 'token_invalid'
  | 'token_expired'
  | 'device_unknown'
  | 'device_revoked'
  | 'device_already_registered'
  | 'challenge_invalid'
  | 'attestation_invalid'
  | 'assertion_invalid'
  | 'request_signature_invalid'
  // 订阅
  | 'subscription_invalid'
  | 'subscription_expired'
  | 'subscription_revoked'
  | 'subscription_sandbox_rejected'
  | 'subscription_check_unavailable'
  | 'subscription_device_limit'
  | 'subscription_quota_exceeded'
  | 'subscription_period_quota_exceeded'
  | 'notification_invalid'
  // 限额
  | 'rate_limited'
  | 'too_many_concurrent'
  | 'quota_requests_exceeded'
  | 'quota_tokens_exceeded'
  | 'budget_exhausted'
  | 'registration_limited'
  | 'context_too_large'
  // 上游
  | 'upstream_invalid_request'
  | 'upstream_rate_limited'
  | 'upstream_busy'
  | 'upstream_unavailable'
  | 'upstream_unreachable'
  | 'upstream_timeout'
  | 'upstream_bad_output'
  | 'relay_misconfigured'
  | 'client_closed' // 只进日志：客户端自己断开了，没有人收这个响应
  | 'upstream_content_blocked' // 只进日志：千问的内容审查拦下了这一句；App 收到的是 200 + stop_reason "refusal" 的合成 message，不是错误
  | 'internal_error';

export class RelayError extends Error {
  constructor(
    readonly status: number,
    readonly code: ErrorCode,
    message: string,
    readonly opts: {
      retryAfterSeconds?: number;
      extra?: Record<string, unknown>;
      upstreamStatus?: number;
      upstreamType?: string;
    } = {},
  ) {
    super(message);
  }
}

export function errorBody(err: RelayError, requestId: string): Record<string, unknown> {
  const error: Record<string, unknown> = { code: err.code, message: err.message };
  if (err.opts.retryAfterSeconds !== undefined) error.retry_after = err.opts.retryAfterSeconds;
  if (err.opts.extra) Object.assign(error, err.opts.extra);
  return { error, request_id: requestId };
}
