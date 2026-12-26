// 掌柜请求体的白名单校验与「钉死字段」剥离。
// 客户端只能决定：system、tools、messages、tool_choice、output_config.format、stream（外加顶层的 conversation_id）。
// 模型、effort、思考、max_tokens、beta 头、压缩参数、顶层缓存开关、采样参数一律由服务器决定——客户端在 request 顶层带了就剥掉
// （不报错），剥掉了哪些写在响应头 X-Relay-Stripped 里。其余任何字段都报 field_not_allowed。
//
// 内容块按类型白名单（复审 · 高 1）：只收纯文本类的块，图片、文档、搜索结果、服务端工具块一律 400 block_not_allowed。
// 这样「请求体字节数」才能当 token 数的上界用（纯文本下 1 token 至少 1 字节），硬闸的字节阈值才可证明安全。
// 例外是思考 / 压缩块里的不透明签名——它们只出现在 tools 路线的历史里，那条路线另有按会话规模触发的计数（见 app.ts）。

import type Anthropic from '@anthropic-ai/sdk';
import { RelayError } from '../errors.js';

export type Route = 'extract' | 'tools';

export interface KeeperRequest {
  route: Route;
  conversationId: string | undefined;
  stream: boolean;
  system?: string | Anthropic.Beta.BetaTextBlockParam[];
  tools?: Anthropic.Beta.BetaToolUnion[];
  messages: Anthropic.Beta.BetaMessageParam[];
  toolChoice?: Anthropic.Beta.BetaToolChoice;
  format?: Anthropic.Beta.BetaJSONOutputFormat;
  stripped: string[];
  hasHistoryBlocks: boolean; // 带了 thinking / redacted_thinking / compaction 块
}

const ALLOWED = new Set(['system', 'tools', 'messages', 'tool_choice', 'output_config', 'stream']);
// 由服务器钉死、客户端在 request 顶层带了会被静默剥掉的字段。
export const PINNED_FIELDS = [
  'model',
  'max_tokens',
  'thinking',
  'betas',
  'context_management',
  'cache_control',
  'temperature',
  'top_p',
  'top_k',
] as const;
const PINNED = new Set<string>(PINNED_FIELDS);

// 每种内容块允许的键（只用于 user 消息里的块；assistant 块不查键，见 checkBlock）。思考 / 压缩块的键取自 SDK 1.8.0 的 Beta*BlockParam 类型。
const BLOCK_KEYS: Record<string, ReadonlySet<string>> = {
  text: new Set(['type', 'text', 'cache_control']),
  tool_use: new Set(['type', 'id', 'name', 'input', 'cache_control']),
  tool_result: new Set(['type', 'tool_use_id', 'content', 'is_error', 'cache_control']),
  thinking: new Set(['type', 'thinking', 'signature']),
  redacted_thinking: new Set(['type', 'data']),
  compaction: new Set(['type', 'content', 'encrypted_content', 'signature', 'tool_changes', 'cache_control']),
};
const HISTORY_BLOCKS = new Set(['thinking', 'redacted_thinking', 'compaction']);
const TOOL_KEYS = new Set(['type', 'name', 'description', 'input_schema', 'strict', 'cache_control', 'eager_input_streaming']);
export const CONVERSATION_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;

const isObj = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

const bad = (msg: string) => new RelayError(400, 'invalid_request', msg);
const notAllowed = (fields: string[]) =>
  new RelayError(400, 'field_not_allowed', '请求里有不允许的字段', { extra: { fields } });
const blockNotAllowed = (path: string, type: unknown) =>
  new RelayError(400, 'block_not_allowed', `${path} 的块类型不允许`, { extra: { path, block_type: String(type) } });

/** cache_control 只允许 {"type":"ephemeral"}（计价表只认 5 分钟缓存，带 ttl 的一律拒绝）。 */
function checkCacheControl(v: unknown, path: string) {
  if (v === undefined || v === null) return;
  if (!isObj(v) || v.type !== 'ephemeral' || Object.keys(v).length !== 1) {
    throw new RelayError(400, 'field_not_allowed', `${path} 只允许 {"type":"ephemeral"}`, { extra: { fields: [path] } });
  }
}

function checkKeys(obj: Record<string, unknown>, allowed: ReadonlySet<string>, path: string) {
  const extra = Object.keys(obj).filter((k) => !allowed.has(k));
  if (extra.length) throw notAllowed(extra.map((k) => `${path}.${k}`));
}

function checkTextBlock(b: unknown, path: string) {
  if (!isObj(b) || b.type !== 'text') throw blockNotAllowed(path, isObj(b) ? b.type : typeof b);
  checkKeys(b, BLOCK_KEYS.text!, path);
  if (typeof b.text !== 'string') throw bad(`${path}.text 必须是字符串`);
  checkCacheControl(b.cache_control, `${path}.cache_control`);
}

/**
 * 校验一个内容块；返回块类型。
 * - 块的**类型**无论在哪条消息里都只收白名单那几种。
 * - user 消息里的块再按键白名单严查（硬闸可证明安全的前提，不能松）。
 * - assistant 消息里的块是上游自己写的、协议要求 App 原样带回：不查多余的键、原样转发（复审 R3-02）。
 *   上游响应块可能带白名单之外的键（SDK 1.8.0 的类型里就有 text 块的 citations、tool_use 块的 caller），
 *   按键拒收会让工具路线第二轮必 400。
 * - cache_control 在哪里都只收 {"type":"ephemeral"}。
 * - 类型只认 BLOCK_KEYS 自己的键（`Object.hasOwn`）：用 `in` 会连原型链一起认，`{"type":"constructor"}` / `"toString"` / `"__proto__"`
 *   在 user 消息里走到 checkKeys 抛 TypeError（500），在 assistant 消息里干脆过了白名单、被转发给上游（第四轮 W6，审查清单 E3 第三项）。
 */
function checkBlock(b: unknown, path: string, role: 'user' | 'assistant'): string {
  if (!isObj(b) || typeof b.type !== 'string' || !Object.hasOwn(BLOCK_KEYS, b.type)) {
    throw blockNotAllowed(path, isObj(b) ? b.type : typeof b);
  }
  const type = b.type;
  if (role === 'user') checkKeys(b, BLOCK_KEYS[type]!, path);
  checkCacheControl(b.cache_control, `${path}.cache_control`);
  switch (type) {
    case 'text':
      if (typeof b.text !== 'string') throw bad(`${path}.text 必须是字符串`);
      break;
    case 'tool_use':
      if (typeof b.id !== 'string' || typeof b.name !== 'string' || !isObj(b.input)) throw bad(`${path} 需要 id、name、input`);
      break;
    case 'tool_result': {
      if (typeof b.tool_use_id !== 'string') throw bad(`${path}.tool_use_id 必须是字符串`);
      if (b.is_error !== undefined && typeof b.is_error !== 'boolean') throw bad(`${path}.is_error 必须是布尔值`);
      const c = b.content;
      if (c !== undefined && typeof c !== 'string') {
        if (!Array.isArray(c)) throw bad(`${path}.content 必须是字符串或 text 块数组`);
        c.forEach((x, i) => checkTextBlock(x, `${path}.content[${i}]`));
      }
      break;
    }
    case 'thinking':
      if (typeof b.thinking !== 'string' || typeof b.signature !== 'string') throw bad(`${path} 需要 thinking 与 signature`);
      break;
    case 'redacted_thinking':
      if (typeof b.data !== 'string') throw bad(`${path}.data 必须是字符串`);
      break;
    case 'compaction':
      if (b.content !== undefined && b.content !== null && typeof b.content !== 'string') throw bad(`${path}.content 必须是字符串或 null`);
      break;
  }
  return type;
}

export function sanitizeKeeperBody(body: unknown): KeeperRequest {
  if (!isObj(body)) throw bad('请求体必须是 JSON 对象');
  const extraTop = Object.keys(body).filter((k) => k !== 'route' && k !== 'request' && k !== 'conversation_id');
  if (extraTop.length) {
    throw new RelayError(400, 'field_not_allowed', '顶层只允许 route、conversation_id 与 request', { extra: { fields: extraTop } });
  }
  const route = body.route;
  if (route !== 'extract' && route !== 'tools') throw bad('route 只能是 "extract" 或 "tools"');
  let conversationId: string | undefined;
  if (body.conversation_id !== undefined && body.conversation_id !== null) {
    if (typeof body.conversation_id !== 'string' || !CONVERSATION_ID_RE.test(body.conversation_id)) {
      throw bad('conversation_id 必须是 1–64 个字符的 [A-Za-z0-9_-]');
    }
    conversationId = body.conversation_id;
  }
  const req = body.request;
  if (!isObj(req)) throw bad('request 必须是对象');

  const stripped: string[] = [];
  const notAllowedFields: string[] = [];
  for (const key of Object.keys(req)) {
    if (PINNED.has(key)) stripped.push(key);
    else if (!ALLOWED.has(key)) notAllowedFields.push(key);
  }

  // output_config：只收 format；effort 剥掉；别的键报错。
  let format: Anthropic.Beta.BetaJSONOutputFormat | undefined;
  if (req.output_config !== undefined) {
    if (!isObj(req.output_config)) throw bad('output_config 必须是对象');
    for (const key of Object.keys(req.output_config)) {
      if (key === 'effort') stripped.push('output_config.effort');
      else if (key !== 'format') notAllowedFields.push(`output_config.${key}`);
    }
    const f = req.output_config.format;
    if (f !== undefined && f !== null) {
      if (!isObj(f) || f.type !== 'json_schema' || !isObj(f.schema)) {
        throw bad('output_config.format 必须是 {"type":"json_schema","schema":{…}}');
      }
      format = f as unknown as Anthropic.Beta.BetaJSONOutputFormat;
    }
  }
  if (notAllowedFields.length) throw notAllowed(notAllowedFields);

  // messages：每条只能有 role 与 content；内容块按白名单。
  const messages = req.messages;
  if (!Array.isArray(messages) || messages.length === 0) throw bad('messages 必须是非空数组');
  let hasHistoryBlocks = false;
  messages.forEach((m, i) => {
    const path = `messages[${i}]`;
    if (!isObj(m)) throw bad(`${path} 必须是对象`);
    checkKeys(m, new Set(['role', 'content']), path);
    if (m.role !== 'user' && m.role !== 'assistant' && m.role !== 'system') {
      throw bad(`${path}.role 只能是 user / assistant / system`);
    }
    const content = m.content;
    if (typeof content === 'string') {
      if (m.role === 'system' && content.length === 0) throw bad(`${path} 是 system 消息，content 不能为空`);
      return;
    }
    if (!Array.isArray(content)) throw bad(`${path}.content 必须是字符串或数组`);
    if (m.role === 'system') {
      if (content.length === 0) throw bad(`${path} 是 system 消息，content 不能为空`);
      content.forEach((b, j) => checkTextBlock(b, `${path}.content[${j}]`));
      return;
    }
    content.forEach((b, j) => {
      const type = checkBlock(b, `${path}.content[${j}]`, m.role as 'user' | 'assistant');
      if (HISTORY_BLOCKS.has(type)) {
        hasHistoryBlocks = true;
        if (m.role !== 'assistant') throw blockNotAllowed(`${path}.content[${j}]`, type);
      }
    });
  });

  // 一段对话只属于一条路线：extract 是单次、无状态的，不带思考 / 压缩历史。
  if (route === 'extract' && hasHistoryBlocks) {
    throw new RelayError(400, 'block_not_allowed', 'extract 路线是单次请求，不能带 thinking / compaction 历史', {
      extra: { path: 'messages', block_type: 'history' },
    });
  }
  // tools 路线是只追加的整段历史：压缩之后 App 也不裁剪，压缩块之前的内容（含那些轮里的 thinking 块）
  // 原样照发，由上游自己丢弃（文档保证的标准用法）。这里不对「压缩块之前有什么」做任何限制。

  // system：字符串或 text 块数组
  const system = req.system;
  if (system !== undefined) {
    if (Array.isArray(system)) system.forEach((b, j) => checkTextBlock(b, `system[${j}]`));
    else if (typeof system !== 'string') throw bad('system 必须是字符串或 text 块数组');
  }

  // tools：只允许 App 自己定义的工具（custom），不允许服务端工具（联网搜索、代码执行等会额外花钱、也绕过计数）。
  const tools = req.tools;
  if (tools !== undefined) {
    if (!Array.isArray(tools)) throw bad('tools 必须是数组');
    tools.forEach((t, i) => {
      if (!isObj(t)) throw bad(`tools[${i}] 必须是对象`);
      if (t.type !== undefined && t.type !== 'custom') {
        throw new RelayError(400, 'tool_not_allowed', `tools[${i}] 只允许自定义工具`, { extra: { index: i } });
      }
      checkKeys(t, TOOL_KEYS, `tools[${i}]`);
      if (typeof t.name !== 'string' || !isObj(t.input_schema)) throw bad(`tools[${i}] 需要 name 与 input_schema`);
      checkCacheControl(t.cache_control, `tools[${i}].cache_control`);
    });
  }

  const tc = req.tool_choice;
  if (tc !== undefined) {
    if (!isObj(tc) || !['auto', 'any', 'tool', 'none'].includes(String(tc.type))) {
      throw bad('tool_choice.type 只能是 auto / any / tool / none');
    }
  }

  const stream = req.stream;
  if (stream !== undefined && typeof stream !== 'boolean') throw bad('stream 必须是布尔值');

  const out: KeeperRequest = {
    route,
    conversationId,
    stream: stream === true,
    messages: messages as Anthropic.Beta.BetaMessageParam[],
    stripped,
    hasHistoryBlocks,
  };
  if (system !== undefined) out.system = system as KeeperRequest['system'];
  if (tools !== undefined) out.tools = tools as Anthropic.Beta.BetaToolUnion[];
  if (tc !== undefined) out.toolChoice = tc as unknown as Anthropic.Beta.BetaToolChoice;
  if (format) out.format = format;
  return out;
}
