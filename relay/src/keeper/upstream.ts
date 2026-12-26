// 组装发给 Anthropic 的请求，以及把上游错误翻译成本服务的错误码。
// SDK 的用法按 claude-api 技能的 TypeScript 文档：beta.messages.stream() + finalMessage()、beta.messages.countTokens()、
// 压缩用 betas: ["compact-2026-01-12"] + context_management.edits[compact_20260112]。

import Anthropic from '@anthropic-ai/sdk';
import type { Config } from '../config.js';
import { RelayError } from '../errors.js';
import type { KeeperRequest } from './sanitize.js';

export const COMPACTION_BETA = 'compact-2026-01-12';

export function createAnthropicClient(cfg: Config): Anthropic {
  return new Anthropic({
    apiKey: cfg.anthropicApiKey,
    ...(cfg.upstreamBaseUrl ? { baseURL: cfg.upstreamBaseUrl } : {}),
    maxRetries: cfg.upstreamMaxRetries,
    timeout: cfg.upstreamTimeoutMs,
    // SDK 自己的日志会在解析失败时把上游原文打出来——关掉，守住「不记录正文」。
    logLevel: 'off',
  });
}

export type StreamParams = Anthropic.Beta.MessageCreateParamsStreaming;

/** 按路线钉死模型、effort、思考、max_tokens、beta 头与压缩参数。 */
export function buildUpstreamParams(cfg: Config, req: KeeperRequest): Omit<StreamParams, 'stream'> {
  const route = cfg.routes[req.route];
  const output_config: Anthropic.Beta.BetaOutputConfig = { effort: route.effort };
  if (req.format) output_config.format = req.format;
  const params: Omit<StreamParams, 'stream'> = {
    model: cfg.model,
    max_tokens: route.maxTokens,
    thinking: { type: 'adaptive' },
    output_config,
    // 运行地点：顶层参数，us / global 都显式写上，不靠工作区的默认（https://platform.claude.com/docs/en/manage-claude/data-residency，2026-11-17 核）。
    // 回包的 usage.inference_geo 报这次实际在哪儿运行，app.ts 记进日志。
    inference_geo: cfg.inferenceGeo,
    messages: req.messages,
  };
  if (req.system !== undefined) params.system = req.system;
  if (req.tools !== undefined) params.tools = req.tools;
  if (req.toolChoice !== undefined) params.tool_choice = req.toolChoice;
  // 顶层自动缓存：tools 路线由 PROMPT_CACHE 管；extract 路线还要 EXTRACT_PROMPT_CACHE 也开（复审 R3-10）。
  if (cfg.promptCache && (req.route === 'tools' || cfg.extractPromptCache)) params.cache_control = { type: 'ephemeral' };
  if (req.route === 'tools') {
    params.betas = [COMPACTION_BETA];
    params.context_management = compactionConfig(cfg);
  }
  return params;
}

function compactionConfig(cfg: Config): Anthropic.Beta.BetaContextManagementConfig {
  return { edits: [{ type: 'compact_20260112', trigger: { type: 'input_tokens', value: cfg.compactTriggerTokens } }] };
}

/**
 * 硬闸用的计数请求：与真请求同样的输入（不含 max_tokens / 压缩设置）。
 * 也不带 `inference_geo`：计数接口（MessageCountTokensParams）的参数表里没有这一项，SDK 类型与官方文档都是（2026-11-17 核）。
 */
export function buildCountParams(cfg: Config, req: KeeperRequest): Anthropic.Beta.MessageCountTokensParams {
  const route = cfg.routes[req.route];
  const output_config: Anthropic.Beta.BetaOutputConfig = { effort: route.effort };
  if (req.format) output_config.format = req.format;
  const params: Anthropic.Beta.MessageCountTokensParams = {
    model: cfg.model,
    thinking: { type: 'adaptive' },
    output_config,
    messages: req.messages,
  };
  if (req.system !== undefined) params.system = req.system;
  if (req.tools !== undefined) params.tools = req.tools as Anthropic.Beta.MessageCountTokensParams['tools'];
  if (req.toolChoice !== undefined) params.tool_choice = req.toolChoice;
  // 与真请求同形（复审 · 中 7）：同样的 beta 头与 context_management。计数接口回的 input_tokens 是
  // 「应用了上下文管理之后」的数（原始数在 context_management.original_input_tokens），硬闸比的是前者。
  // 但它只套用历史里已有的压缩块、不触发新的压缩（Anthropic 的 compaction 文档原话 "does not trigger new compactions"；
  // 第四轮 W6 核的，审查清单 E3 第四项）：这一轮本该先压缩的请求，量到的是压缩前的数。
  if (req.route === 'tools') {
    params.betas = [COMPACTION_BETA];
    params.context_management = compactionConfig(cfg);
  }
  return params;
}

/**
 * 上游没干活就结束了吗（第四轮 W6，审查清单 E1 的「没调到的不多记」）。只在连 message_start 都没收到时用来定记不记账：
 * - 是：上游明确回了错 —— HTTP 错误码（RateLimitError、OverloadedError…），或者 200 之后第一个事件就是 error 事件
 *   （SDK 抛的是不带状态码的 APIError）；或者根本没连上（APIConnectionError，不含超时）。
 * - 不是：我们自己中止的（客户端断开 / 总时限到点 ⇒ APIUserAbortError）、SDK 自己的超时、解析错、别的 ——
 *   请求已经发出去了，上游可能已经在算，按上限记（见 keeper/meter.ts）。
 */
export function upstreamDeclined(err: unknown): boolean {
  if (err instanceof Anthropic.APIUserAbortError) return false;
  if (err instanceof Anthropic.APIConnectionTimeoutError) return false;
  if (err instanceof Anthropic.APIConnectionError) return true;
  return err instanceof Anthropic.APIError;
}

function retryAfterFrom(err: { headers?: Headers | undefined }, fallback: number): number {
  const raw = err.headers?.get?.('retry-after');
  const n = raw ? Number(raw) : NaN;
  if (Number.isFinite(n) && n >= 0) return Math.max(1, Math.ceil(n));
  return fallback;
}

/**
 * 上游错误 → 本服务错误。规则：
 * 429 → upstream_rate_limited（被限流）；529 / overloaded_error → upstream_busy（忙）；
 * 其他 5xx → upstream_unavailable；连不上 → upstream_unreachable；超时 → upstream_timeout（三者都算「连不上」）；
 * 400 → upstream_invalid_request（App 的历史 / 工具定义有问题，带上游的 message 回给 App，不写日志）；
 * 401/402/403/404 → relay_misconfigured（key、计费或模型名的问题，部署者要处理）。
 */
export function mapUpstreamError(err: unknown): RelayError {
  if (err instanceof RelayError) return err;
  if (err instanceof Anthropic.APIConnectionTimeoutError) {
    return new RelayError(504, 'upstream_timeout', '上游超时', { retryAfterSeconds: 10 });
  }
  if (err instanceof Anthropic.APIUserAbortError) {
    return new RelayError(504, 'upstream_timeout', '请求被中止', { retryAfterSeconds: 10 });
  }
  if (err instanceof Anthropic.APIConnectionError) {
    return new RelayError(502, 'upstream_unreachable', '连不上上游', { retryAfterSeconds: 10 });
  }
  if (err instanceof Anthropic.APIError) {
    const status = typeof err.status === 'number' ? err.status : undefined;
    const type = err.type ?? undefined;
    const meta = { upstreamStatus: status, upstreamType: type ?? undefined };
    if (status === 429 || type === 'rate_limit_error') {
      return new RelayError(503, 'upstream_rate_limited', '上游限流', { ...meta, retryAfterSeconds: retryAfterFrom(err, 30) });
    }
    if (status === 529 || type === 'overloaded_error') {
      return new RelayError(503, 'upstream_busy', '上游忙', { ...meta, retryAfterSeconds: retryAfterFrom(err, 15) });
    }
    if (status === 400 || type === 'invalid_request_error') {
      return new RelayError(400, 'upstream_invalid_request', err.apiMessage ?? '上游拒绝了这个请求', meta);
    }
    if (status === 413) {
      return new RelayError(413, 'payload_too_large', '请求太大', meta);
    }
    if (status === 401 || status === 402 || status === 403 || status === 404) {
      return new RelayError(502, 'relay_misconfigured', '转发服务配置有误', meta);
    }
    if (status === undefined && type === undefined) {
      return new RelayError(502, 'upstream_unavailable', '上游出错', { ...meta, retryAfterSeconds: 10 });
    }
    return new RelayError(502, 'upstream_unavailable', '上游出错', { ...meta, retryAfterSeconds: retryAfterFrom(err, 10) });
  }
  if (err instanceof Anthropic.AnthropicError) {
    // 例如模型吐出的工具参数 JSON 解析不了。错误原文里带着那段 JSON——不往外传、不记日志。
    return new RelayError(502, 'upstream_bad_output', '上游输出无法解析', { retryAfterSeconds: 1 });
  }
  return new RelayError(500, 'internal_error', '内部错误');
}
