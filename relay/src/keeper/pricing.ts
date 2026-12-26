// 按 usage 与配置里的单价估算一次请求的美元花费（估算，不是账单）。
// 规则（RULINGS C 段 · 定价页原文）："A request's prompt length counts all of its input tokens, including cache reads
// and cache writes." 提示长度超过阈值的那一次按长上下文档计价；"Each request is priced on its own."
// 压缩那一步（usage.iterations 里 type=compaction 的条目）不计入顶层 usage，单独按它自己的提示长度计价。
// 运行地点为 us 时所有类别的 token 都是标准价的 1.1 倍（config.ts 的 US_INFERENCE_PRICE_MULTIPLIER）：乘在 priceOf 里，
// 顶层用量、压缩步、message_start 先记的输入侧、中止补记的估算都经过它（meter.ts 不自己算钱），所以一处覆盖。

import type Anthropic from '@anthropic-ai/sdk';
import type { Prices } from '../config.js';

export interface UsageSummary {
  inputTokens: number; // 不含缓存
  cacheWriteTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  compactions: number;
  totalTokens: number; // 计入设备日额度的数：全部输入（含缓存读写）+ 输出，含压缩步
  costUsd: number;
}

export interface Part {
  input_tokens?: number | null;
  cache_creation_input_tokens?: number | null;
  cache_read_input_tokens?: number | null;
  output_tokens?: number | null;
}

export function priceOf(p: Part, prices: Prices) {
  const input = p.input_tokens ?? 0;
  const cw = p.cache_creation_input_tokens ?? 0;
  const cr = p.cache_read_input_tokens ?? 0;
  const out = p.output_tokens ?? 0;
  const prompt = input + cw + cr;
  const card = prompt > prices.longContextThreshold ? prices.long : prices.normal;
  const usd = ((input * card.input + cw * card.cacheWrite + cr * card.cacheRead + out * card.output) / 1_000_000) * prices.inferenceGeoMultiplier;
  return { usd, tokens: prompt + out };
}

export function summarizeUsage(usage: Anthropic.Beta.BetaUsage | undefined, prices: Prices): UsageSummary {
  if (!usage) {
    return { inputTokens: 0, cacheWriteTokens: 0, cacheReadTokens: 0, outputTokens: 0, compactions: 0, totalTokens: 0, costUsd: 0 };
  }
  const top = priceOf(usage, prices);
  let costUsd = top.usd;
  let totalTokens = top.tokens;
  let compactions = 0;
  for (const it of usage.iterations ?? []) {
    if (it.type === 'compaction') {
      compactions++;
      const c = priceOf(it, prices);
      costUsd += c.usd;
      totalTokens += c.tokens;
    }
  }
  return {
    inputTokens: usage.input_tokens ?? 0,
    cacheWriteTokens: usage.cache_creation_input_tokens ?? 0,
    cacheReadTokens: usage.cache_read_input_tokens ?? 0,
    outputTokens: usage.output_tokens ?? 0,
    compactions,
    totalTokens,
    costUsd,
  };
}
