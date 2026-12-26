// 第二个上游：阿里云百炼的通义千问 `qwen3.8-flash`，走它的 **Anthropic 兼容接口**（设计稿 B2；接口事实在 DESIGN.md A 段，出处 URL 在那里，2026-11-24 读）。
// 同一个 `@anthropic-ai/sdk`，换 baseURL / key / model；用**非 beta** 的 `messages.stream`（beta 那一支会给请求带上 beta 限定，千问兼容接口认不认没查到）。
// 与 Anthropic 那一路（./upstream.ts）并列，**那一路一个参数都没动**：这里复用它导出的 `mapUpstreamError`（连不上 / 超时 / 中止）。
//
// 这个文件管千问专有的七件事：
//  ① 客户端；② 组参数（钉死项、不带的项）；③ 补记用的输出上界；④ 上游错误 → 本服务的错误码（含内容审查拦截的识别）；
//  ⑤ 合成「拒答」（内容审查拦截时回 200，不是错误）；⑥ 剥掉 thinking 块；⑦ 把收整的 message 合成一串标准 SSE。
// 千问路一律**先收整条**（`finalMessage()`）再回，所以上游错误都发生在回包之前，一律照常回 JSON 错误和状态码；`"stream": true` 的请求回的是合成的 SSE。
//
// 没查到的（DESIGN.md「没查到」一节，交给接口探针 U3 在真接口上核）：思考块的形状、`budget_tokens` 还收不收、错误体的形状、`DataInspectionFailed` 的 HTTP 状态、
// 限流回不回 Retry-After、顶层 `cache_control`。所以这里对错误体的形状两种都认（DashScope 式与 Anthropic 式），拿不准的一律落到最保守的码。

import { randomBytes } from 'node:crypto';
import Anthropic from '@anthropic-ai/sdk';
import type { Config, QwenConfig } from '../config.js';
import { RelayError } from '../errors.js';
import type { KeeperRequest, Route } from './sanitize.js';
import { mapUpstreamError } from './upstream.js';

/**
 * 千问路的日志 `geo` 一格写这个常量（不是回包报的）：运行地点由接入点决定——北京（华北2）。出处：DESIGN.md A2
 * （https://help.aliyun.com/zh/model-studio/regions/ ，「要求数据不出中国内地：选华北2（北京）」是搜索摘要，开工前要再核）。
 */
export const QWEN_GEO_LABEL = 'cn-beijing';

/** 最大思维链 262,144 token（qwen3.8-flash 官方页：https://help.aliyun.com/zh/model-studio/qwen3-8-flash ，2026-11-24 读）。 */
export const QWEN_MAX_THINKING_TOKENS = 262_144;

/**
 * ⚠️ SDK 对环境变量的几处行为（node_modules/@anthropic-ai/sdk 1.8.0 的 client.js 构造函数，2026-11-24 读）：
 *  · 给了**非 null 的 apiKey**（这里是 QWEN_API_KEY），SDK 就**不读** ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN、也不走默认凭据链；不给（undefined）会读环境里的 ANTHROPIC_API_KEY 与 ANTHROPIC_AUTH_TOKEN；
 *    给 `apiKey: null` 不读 ANTHROPIC_API_KEY，但照样读 ANTHROPIC_AUTH_TOKEN，两样都没有就走默认凭据链（config / profile）——服务器上的 Anthropic 凭据都可能被发给百炼。所以这里永远要传非 null 的 apiKey（探针里的第二个客户端同样）。
 *  · baseURL / logLevel 显式给了，就不读 ANTHROPIC_BASE_URL / ANTHROPIC_LOG。
 *  · **无条件读 ANTHROPIC_CUSTOM_HEADERS**，把里面的头并进 defaultHeaders，每个客户端都带——挡不住，所以 loadConfig 在 QWEN_ENABLED=true 时遇到它拒绝启动（config.ts）。
 */
export function createQwenClient(cfg: Config): Anthropic {
  return new Anthropic({
    apiKey: cfg.qwen.apiKey,
    baseURL: cfg.qwen.baseUrl,
    // 重试次数与总时限同 Anthropic 那一路的配置（UPSTREAM_MAX_RETRIES / UPSTREAM_TIMEOUT_MS）。
    maxRetries: cfg.upstreamMaxRetries,
    timeout: cfg.upstreamTimeoutMs,
    // SDK 自己的日志会在解析失败时把上游原文打出来——关掉，守住「不记录正文」。
    logLevel: 'off',
  });
}

export type QwenStreamParams = Omit<Anthropic.MessageCreateParamsStreaming, 'stream'>;

/**
 * 按路线钉死 model、max_tokens、thinking；system / tools / tool_choice / messages 原样；`output_config` 只在有 `format` 时带 `{format}`。
 * **不带**：`inference_geo`、`betas`（也就不发 `anthropic-beta` 头）、`context_management`、顶层 `cache_control`（兼容页只提块级，隐式缓存本来自动开；
 * App 放在 `system` 末尾的块级断点原样转发 = 显式缓存）、`effort`（qwen3.8-flash 能取哪些值没查到）。
 * KeeperRequest 里是 Beta 的参数类型：JSON 形状一样，在这里做类型转换。
 */
export function buildQwenParams(q: QwenConfig, req: KeeperRequest): QwenStreamParams {
  const extract = req.route === 'extract';
  const thinkingType = extract ? q.extractThinking : q.toolsThinking;
  // 预算只给工具路线配（QWEN_TOOLS_THINKING_BUDGET）；设了才带 budget_tokens（兼容页写着它「即将废弃」）。
  const thinking =
    thinkingType === 'enabled' && !extract && q.toolsThinkingBudget !== undefined
      ? { type: 'enabled', budget_tokens: q.toolsThinkingBudget }
      : { type: thinkingType };
  const params = {
    model: q.model,
    max_tokens: extract ? q.extractMaxTokens : q.toolsMaxTokens,
    // 非 beta 的类型里 enabled 必带 budget_tokens；兼容接口不带也行（预算没设时就是不带）——在这里转换。
    thinking: thinking as unknown as Anthropic.ThinkingConfigParam,
    messages: req.messages as unknown as Anthropic.MessageParam[],
  } as QwenStreamParams;
  if (req.system !== undefined) params.system = req.system as unknown as Anthropic.MessageCreateParams['system'];
  if (req.tools !== undefined) params.tools = req.tools as unknown as Anthropic.ToolUnion[];
  if (req.toolChoice !== undefined) params.tool_choice = req.toolChoice as unknown as Anthropic.ToolChoice;
  if (req.format) params.output_config = { format: req.format as unknown as Anthropic.JSONOutputFormat };
  return params;
}

/**
 * 没拿到最终用量就结束时，输出按多少封顶（补记用，meter.ts 的 `maxOutputTokens`）：路线的 max_tokens ＋ 思考的那一份。
 * 千问对非 qwen4 模型「max_tokens 不限制思考长度」（DESIGN.md A3），所以思考开着时要把思考的上界算进来：
 * 这条路线思考关 ⇒ 0；开且设了预算 ⇒ 预算；开且没设 ⇒ 最大思维链 262,144。
 */
export function qwenMaxOutputTokens(q: QwenConfig, route: Route): number {
  const extract = route === 'extract';
  const maxTokens = extract ? q.extractMaxTokens : q.toolsMaxTokens;
  if ((extract ? q.extractThinking : q.toolsThinking) === 'disabled') return maxTokens;
  const budget = !extract && q.toolsThinkingBudget !== undefined ? q.toolsThinkingBudget : QWEN_MAX_THINKING_TOKENS;
  return maxTokens + budget;
}

// ---------------------------------------------------------------------------------------------------------------------
// 上游错误
// ---------------------------------------------------------------------------------------------------------------------

const isObj = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/**
 * 错误体里的码，都收出来（按优先级）：`error.error.type`、`error.error.code`、`error.code`、`error.type`——
 * 前两个是 Anthropic 式的 `{"type":"error","error":{"type":…}}`，后两个是 DashScope 式的 `{"code":"DataInspectionFailed","message":…}`。
 * 流里的 `error` 事件同样（SDK 把事件的 data 当错误体）。顶层的 `type` 是信封记号 "error" 时不算（没有信息量）。
 */
export function qwenErrorCodes(err: unknown): string[] {
  if (!(err instanceof Anthropic.APIError)) return [];
  const body = isObj(err.error) ? err.error : undefined;
  const inner = body && isObj(body.error) ? body.error : undefined;
  const found: string[] = [];
  for (const v of [inner?.type, inner?.code, body?.code, body?.type, err.type]) {
    if (typeof v === 'string' && v !== '' && v !== 'error' && !found.includes(v)) found.push(v);
  }
  return found;
}

/** 优先级最高的那个码（没有 = undefined）。 */
export function qwenErrorCode(err: unknown): string | undefined {
  return qwenErrorCodes(err)[0];
}

/** 进日志的 `upstream_type` 只收这个形状（外部输入，守住「日志不带外部原文」）：别的写 `other`。 */
const UPSTREAM_TYPE_SHAPE = /^[A-Za-z0-9._-]{1,64}$/;

const CONTENT_BLOCK_CODES = new Set(['datainspectionfailed', 'data_inspection_failed']);

/**
 * 内容审查拦截吗：错误码是 `DataInspectionFailed` / `data_inspection_failed`（任一层、大小写不计），
 * 或者错误文字里有 `inappropriate content`（官方错误码页：输入「Input data may contain inappropriate content.」/ 输出「Output data may contain inappropriate content.」）。
 * 错误体的形状与 HTTP 状态页上没写，两种形状都认；流里的 `error` 事件（SDK 抛的 APIError，没有状态码）同样认。
 * 连不上 / 超时 / 中止不算（它们没有上游的错误体）。
 */
export function isQwenContentBlocked(err: unknown): boolean {
  if (!(err instanceof Anthropic.APIError)) return false;
  if (err instanceof Anthropic.APIUserAbortError || err instanceof Anthropic.APIConnectionError) return false;
  if (qwenErrorCodes(err).some((c) => CONTENT_BLOCK_CODES.has(c.toLowerCase()))) return true;
  return /inappropriate content/i.test(err.message);
}

/** 403 欠费 / 免费额度用完：部署者要处理，调用方另记一条告警（固定文字）。 */
export function isQwenBillingProblem(err: unknown): boolean {
  if (!(err instanceof Anthropic.APIError) || err.status !== 403) return false;
  return qwenErrorCodes(err).some((c) => c === 'Arrearage' || c === 'AllocationQuota.FreeTierOnly');
}

function retryAfterFrom(err: { headers?: Headers | undefined }, fallback: number): number {
  const raw = err.headers?.get?.('retry-after');
  const n = raw ? Number(raw) : NaN;
  if (Number.isFinite(n) && n >= 0) return Math.max(1, Math.ceil(n));
  return fallback;
}

const BUSY_CODES = new Set(['Throttling.ServiceOverloaded', 'ServiceUnavailable', 'ModelUnavailable', 'overloaded_error']);
const RATE_LIMIT_CODES = new Set(['limit_requests', 'insufficient_quota', 'rate_limit_error']);
const MISCONFIG_CODES = new Set(['InvalidApiKey', 'Arrearage', 'AllocationQuota.FreeTierOnly', 'ModelNotFound', 'authentication_error', 'permission_error', 'not_found_error']);

/**
 * 千问的上游错误 → 本服务的错误（设计稿 B2「其余错误」那一格）。内容审查拦截不走这里（调用方先认它，回 200 合成拒答）。
 *  · 503 / `Throttling.ServiceOverloaded`（含 `ServiceUnavailable` / `ModelUnavailable`、Anthropic 式的 529 / overloaded_error）→ upstream_busy
 *  · 429 / `Throttling*` / `limit_requests` / `insufficient_quota` → upstream_rate_limited（没有 Retry-After 用 30）
 *  · 401 / 402 / 403 / 404（`InvalidApiKey`、`Arrearage`、`AllocationQuota.FreeTierOnly`、`ModelNotFound`）→ relay_misconfigured
 *  · 400 / `invalid_request_error` → upstream_invalid_request（带上游的 message）；413 → payload_too_large
 *  · 500（含 `RequestTimeOut`）/ 其余 5xx / 认不得的 → upstream_unavailable
 *  · 连不上 / 超时 / 中止 / SDK 自己的错：与 Anthropic 路共用 mapUpstreamError。
 * 进日志的 `upstream_type` 只收 /^[A-Za-z0-9._-]{1,64}$/，否则写 `other`。
 */
export function mapQwenError(err: unknown): RelayError {
  if (err instanceof RelayError) return err;
  if (!(err instanceof Anthropic.APIError) || err instanceof Anthropic.APIUserAbortError || err instanceof Anthropic.APIConnectionError) {
    return mapUpstreamError(err);
  }
  const status = typeof err.status === 'number' ? err.status : undefined;
  const codes = qwenErrorCodes(err);
  const code = codes[0];
  const hasCode = (set: Set<string>) => codes.some((c) => set.has(c));
  const throttling = codes.some((c) => c.startsWith('Throttling'));
  const meta = { upstreamStatus: status, upstreamType: code === undefined ? undefined : UPSTREAM_TYPE_SHAPE.test(code) ? code : 'other' };

  if (status === 503 || status === 529 || hasCode(BUSY_CODES)) {
    return new RelayError(503, 'upstream_busy', '上游忙', { ...meta, retryAfterSeconds: retryAfterFrom(err, 15) });
  }
  if (status === 429 || throttling || hasCode(RATE_LIMIT_CODES)) {
    return new RelayError(503, 'upstream_rate_limited', '上游限流', { ...meta, retryAfterSeconds: retryAfterFrom(err, 30) });
  }
  if (status === 401 || status === 402 || status === 403 || status === 404 || hasCode(MISCONFIG_CODES)) {
    return new RelayError(502, 'relay_misconfigured', '转发服务配置有误', meta);
  }
  if (status === 400 || codes.includes('invalid_request_error')) {
    const body = isObj(err.error) ? err.error : undefined;
    const message = err.apiMessage ?? (typeof body?.message === 'string' ? body.message : null);
    return new RelayError(400, 'upstream_invalid_request', message ?? '上游拒绝了这个请求', meta);
  }
  if (status === 413) return new RelayError(413, 'payload_too_large', '请求太大', meta);
  return new RelayError(502, 'upstream_unavailable', '上游出错', { ...meta, retryAfterSeconds: retryAfterFrom(err, 10) });
}

// ---------------------------------------------------------------------------------------------------------------------
// 回给 App 的 message
// ---------------------------------------------------------------------------------------------------------------------

export type QwenWireMessage = Anthropic.Message;

/**
 * 内容审查拦截时回给 App 的合成拒答（200，不是错误）：App 现成的拒答落点（工具循环 `.refusal`、抽取路 = 这一跳弃权）接得住；
 * 不能落到 `upstream_invalid_request`（App 会当成「历史太长」新开一段、原样重发、再被拦一次）。usage 全 0（App 看到的；服务器那边记不记账另说，见 app.ts）。
 */
export function syntheticRefusal(model: string): QwenWireMessage {
  return {
    id: `msg_relay_${randomBytes(12).toString('base64url')}`,
    type: 'message',
    role: 'assistant',
    model,
    content: [],
    stop_reason: 'refusal',
    stop_sequence: null,
    stop_details: { type: 'refusal', category: 'content_inspection', explanation: null },
    usage: { input_tokens: 0, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 0 },
  } as unknown as QwenWireMessage;
}

/**
 * SDK 收整的 message → 回给 App 的那一份：去掉 SDK 自己加的 `parsed_output`；**剥掉 `thinking` / `redacted_thinking` 块**
 * （qwen3.8-flash 的思考块没有签名——只有 qwen4-max 有，DESIGN.md A3——原样回去，下一轮 App 把它接进历史会撞 sanitize.ts 的「thinking 要 signature」400；千问也不需要回传思考）；
 * `stop_sequence` / `stop_details` 没给的补 null（与 Anthropic 的回包同形）。别的块、`usage`、`stop_reason` 原样。
 */
export function toQwenWireMessage(message: Anthropic.Message): QwenWireMessage {
  const { parsed_output: _sdkOnly, ...rest } = message as Anthropic.Message & { parsed_output?: unknown };
  return {
    ...rest,
    content: rest.content.filter((b) => b.type !== 'thinking' && b.type !== 'redacted_thinking'),
    stop_sequence: rest.stop_sequence ?? null,
    stop_details: rest.stop_details ?? null,
  };
}

export interface SseEvent {
  event: string;
  data: Record<string, unknown>;
}

/**
 * 把收整的 message 合成一串标准 SSE 事件（先收整条再回，所以事件序号不会被剥掉的思考块弄乱）：
 * `message_start`（content 空、usage.output_tokens 0）→ 每块 `content_block_start` / `content_block_delta` / `content_block_stop` → `message_delta`（stop_reason、stop_sequence、stop_details、usage）→ `message_stop`。
 * text 块一个 `text_delta`（全文，空串不发）；tool_use 块一个 `input_json_delta`，`partial_json` = JSON.stringify(input)；
 * 认不得的块类型只发 start（带整块）+ stop。content 空（例如合成拒答）就只有 start / delta / stop 三件。
 */
export function toQwenSseEvents(m: QwenWireMessage): SseEvent[] {
  const events: SseEvent[] = [];
  const push = (data: Record<string, unknown>) => events.push({ event: String(data.type), data });
  push({
    type: 'message_start',
    message: { ...m, content: [], stop_reason: null, stop_sequence: null, stop_details: null, usage: { ...m.usage, output_tokens: 0 } },
  });
  m.content.forEach((block, index) => {
    const b = block as unknown as Record<string, unknown>;
    if (b.type === 'text') {
      push({ type: 'content_block_start', index, content_block: { ...b, text: '' } });
      if (typeof b.text === 'string' && b.text !== '') push({ type: 'content_block_delta', index, delta: { type: 'text_delta', text: b.text } });
    } else if (b.type === 'tool_use') {
      push({ type: 'content_block_start', index, content_block: { ...b, input: {} } });
      push({ type: 'content_block_delta', index, delta: { type: 'input_json_delta', partial_json: JSON.stringify(b.input ?? {}) } });
    } else {
      push({ type: 'content_block_start', index, content_block: b });
    }
    push({ type: 'content_block_stop', index });
  });
  push({
    type: 'message_delta',
    delta: { stop_reason: m.stop_reason, stop_sequence: m.stop_sequence ?? null, stop_details: m.stop_details ?? null },
    usage: { ...m.usage },
  });
  push({ type: 'message_stop' });
  return events;
}
