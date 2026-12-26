// 第四轮 W6 · 审查清单 E2（对方【未核】，按 Caddy 的默认行为推的）：Caddy 的默认日志会记下访客 IP 和请求头。
// 我们这边本机没有 Caddy、也没有 Docker（2026-11-13 查过；不许下载），没起过验证。依据是 Caddy 的源码（2026-11-13 读的 master）：
//  · 没配日志时，默认日志写 stderr、INFO 级、不是终端就用 JSON（logging.go 的 newDefaultProductionLog）——Docker 收着它；
//  · 处理请求出错、状态码 ≥ 500 时（例如 relay 重启 / 崩了，反向代理连不上 → 502），记一条 ERROR，logger 名 http.log.error，
//    带整个 request：remote_ip、remote_port、client_ip、proto、method、host、uri、headers（modules/caddyhttp/server.go、app.go、marshalers.go）；
//  · Go 标准库 HTTP 服务的日志（logger 名 http.stdlib）里，"http: panic serving <IP:端口>" 这一种是 ERROR 级（app.go 的 serverErrorLogger），
//    别的（如 TLS 握手出错）是 DEBUG、默认不输出；
//  · 日志的 exclude 按带点的前缀匹配：排除 http.log.error 也排除 http.log.error.*（logging.go 的 loggerAllowed）。
// 所以 Caddyfile 在全局选项里把这三类排除掉；访问日志照旧不开。这个测试只核 Caddyfile 的文字，Caddy 真的照办没有，要对方用 Docker 验（W6-NOTES 写了步骤）。

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const CADDYFILE = fileURLToPath(new URL('../../Caddyfile', import.meta.url));
/**
 * 去掉注释（# 到行尾）之后的有效内容。Caddyfile 里 # 起头才是注释；这份文件的字符串里没有 #。
 * 先按 `\r?\n` 拆行：Windows 上按 CRLF 检出时行尾带 `\r`，`.` 不吃 `\r`，原来的 `/#.*$/` 就匹配不上（对方复查时撞到的）。
 */
const strip = (text: string) =>
  text
    .split(/\r?\n/)
    .map((l) => l.replace(/#.*$/, '').trimEnd())
    .filter((l) => l.trim() !== '')
    .join('\n');
const raw = readFileSync(CADDYFILE, 'utf8');
const code = strip(raw);

describe('E2 · Caddy 的默认日志里不留访客的 IP', () => {
  it('不管按 LF 还是 CRLF 检出，读出来的有效内容都一样', () => {
    expect(strip(raw.replace(/\r?\n/g, '\r\n'))).toBe(code);
    expect(code).not.toContain('\r');
  });

  it('第一个块是全局选项，里面的 log 排除 http.log.error、http.handlers.reverse_proxy、http.stdlib', () => {
    expect(code.startsWith('{\n')).toBe(true);
    const global = code.slice(0, code.indexOf('\n}\n') + 2);
    expect(global).toMatch(/^\tlog \{$/m);
    const exclude = /^\t\texclude (.+)$/m.exec(global)?.[1]?.split(/\s+/) ?? [];
    expect(exclude.sort()).toEqual(['http.handlers.reverse_proxy', 'http.log.error', 'http.stdlib']);
  });

  it('站点块里没有 log 指令（访问日志照旧不开）', () => {
    const site = code.slice(code.indexOf('{$RELAY_DOMAIN} {'));
    expect(site.length).toBeGreaterThan(0);
    expect(site).not.toMatch(/^\s*log\b/m);
  });
});
