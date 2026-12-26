// 上架前改动四：部署默认改走 Cloudflare 隧道（所有者 2026-11-16 定：「走隧道」）。
// 域名在 Cloudflare，家里那台电脑不开任何入站端口：cloudflared 从里往外连 Cloudflare，把公开主机名的请求转给转发服务。
// 原来「直接面对公网」那套（Caddy + Let's Encrypt + 80 / 443）留作备用接法，用 compose 的 profile 关着，默认不启用。
// 隧道令牌是密钥：仓库里只放占位符（空值 + 插值），真值由所有者填进他机器上的 .env，我们谁都不经手。
//
// 这个测试只读文字（docker-compose.yml、.env.example、.gitignore、.dockerignore、Dockerfile），没有起过 Docker / cloudflared（开发机没有，不许装）。
// node_modules 里没有 YAML 解析库：下面自带一个只认缩进的小解析（够读这份 compose 的子集：`键: 值`、`键:` + 子项、`- 列表项`）。
// 按 LF 和 CRLF 两种检出读出来结果要一样（所有者在 Windows 上部署；写法参考 test/w6/e2-caddy-logging.test.ts：先按 `\r?\n` 拆行）。
//
// 这些文件不在 Dockerfile 的构建上下文里（构建阶段只 COPY 了 src / test / certs 等）：镜像构建时在容器里跑 `npm test`，读不到它们——
// 缺文件时整组跳过（不是失败）。在仓库里跑（开发机、CI）时它们都在，下面的检查全部照常执行。

import { existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

const path = (name: string) => fileURLToPath(new URL(`../../${name}`, import.meta.url));
const COMPOSE = path('docker-compose.yml');
const ENV_EXAMPLE = path('.env.example');
const GITIGNORE = path('.gitignore');
const DOCKERIGNORE = path('.dockerignore');
const DOCKERFILE = path('Dockerfile');
const present = [COMPOSE, ENV_EXAMPLE, GITIGNORE, DOCKERIGNORE, DOCKERFILE].every((p) => existsSync(p));

/** 按 `\r?\n` 拆行（Windows 上 CRLF 检出时行尾带 `\r`）。 */
const lines = (text: string) => text.split(/\r?\n/);
/** 去掉整行注释与行尾注释（`#` 前要有空白，YAML 的规矩）；空行丢掉。 */
const meaningful = (text: string) =>
  lines(text)
    .map((l) => l.replace(/^\s*#.*$/, '').replace(/\s+#.*$/, '').trimEnd())
    .filter((l) => l.trim() !== '');
const unquote = (v: string) => v.trim().replace(/^(["'])(.*)\1$/, '$2');

interface YNode {
  key: string; // '-' 表示列表项
  value: string;
  indent: number;
  children: YNode[];
}
function parseTree(text: string): YNode {
  const root: YNode = { key: '', value: '', indent: -1, children: [] };
  const stack: YNode[] = [root];
  for (const line of meaningful(text)) {
    const indent = line.length - line.trimStart().length;
    const body = line.trim();
    while (stack[stack.length - 1]!.indent >= indent) stack.pop();
    let node: YNode;
    if (body.startsWith('- ')) {
      node = { key: '-', value: unquote(body.slice(2)), indent, children: [] };
    } else {
      const m = /^([^:]+):\s*(.*)$/.exec(body);
      if (!m) throw new Error(`读不懂的行：${body}`);
      node = { key: m[1]!.trim(), value: m[2]!, indent, children: [] };
    }
    stack[stack.length - 1]!.children.push(node);
    stack.push(node);
  }
  return root;
}
const child = (n: YNode | undefined, key: string) => n?.children.find((c) => c.key === key);
/** 一个节点下面所有层级里有没有这个键。 */
const hasKeyDeep = (n: YNode, key: string): boolean => n.children.some((c) => c.key === key || hasKeyDeep(c, key));
/** 列表的内容：子项 `- x`，或行内写法 `["a", "b"]` / `a b`。 */
const listOf = (n: YNode | undefined): string[] => {
  if (!n) return [];
  const items = n.children.filter((c) => c.key === '-').map((c) => c.value);
  const inline = n.value.trim();
  if (inline.startsWith('[')) return inline.slice(1, inline.lastIndexOf(']')).split(',').map(unquote).filter((s) => s !== '');
  return inline ? [...items, unquote(inline)] : items;
};
const services = (text: string) => child(parseTree(text), 'services')?.children ?? [];
const serviceNamed = (text: string, name: string) => services(text).find((s) => s.key === name);

/** `.env.example` 里「键=值」的活动行（不含注释行）。 */
const envLines = (text: string) =>
  lines(text)
    .map((l) => l.trim())
    .filter((l) => !l.startsWith('#'))
    .map((l) => /^([A-Z0-9_]+)=(.*)$/.exec(l))
    .filter((m): m is RegExpExecArray => m !== null)
    .map((m) => [m[1]!, m[2]!] as const);

describe.skipIf(!present)('部署默认走 Cloudflare 隧道', () => {
  const compose = present ? readFileSync(COMPOSE, 'utf8') : '';
  const envExample = present ? readFileSync(ENV_EXAMPLE, 'utf8') : '';
  const crlf = (t: string) => t.replace(/\r?\n/g, '\r\n');

  it('不管按 LF 还是 CRLF 检出，读出来的结构与活动行都一样', () => {
    expect(JSON.stringify(parseTree(crlf(compose)))).toBe(JSON.stringify(parseTree(compose)));
    expect(envLines(crlf(envExample))).toEqual(envLines(envExample));
    expect(meaningful(crlf(compose)).join('')).not.toContain('\r');
    expect(services(compose).length).toBeGreaterThan(0); // 确认真读到了服务（读空了，上面的「一样」就是空对空）
  });

  describe('cloudflared 服务', () => {
    it('镜像是 cloudflare/cloudflared:…，命令含 tunnel、--no-autoupdate、run', () => {
      const svc = serviceNamed(compose, 'cloudflared');
      expect(svc, '要有 cloudflared 服务').toBeDefined();
      expect(child(svc, 'image')?.value).toMatch(/^cloudflare\/cloudflared:\S+$/);
      const command = child(svc, 'command');
      const words = [...listOf(command), ...(command?.value && !command.value.startsWith('[') ? command.value.split(/\s+/) : [])].map(unquote);
      for (const w of ['tunnel', '--no-autoupdate', 'run']) expect(words, `command 里要有 ${w}`).toContain(w);
    });

    it('环境里只有 TUNNEL_TOKEN，值是 ${TUNNEL_TOKEN…} 的插值（不是字面量）；没有 env_file、没有端口映射', () => {
      const svc = serviceNamed(compose, 'cloudflared');
      expect(svc).toBeDefined();
      const env = child(svc, 'environment');
      expect(env?.children.map((c) => c.key)).toEqual(['TUNNEL_TOKEN']);
      expect(unquote(env?.children[0]?.value ?? '')).toMatch(/^\$\{TUNNEL_TOKEN/);
      // 不能把整个 .env（Anthropic key、SESSION_SECRET）交给第三方镜像的进程；也不开入站端口
      expect(child(svc, 'env_file')).toBeUndefined();
      expect(child(svc, 'ports')).toBeUndefined();
      expect(child(svc, 'expose')).toBeUndefined();
    });

    it('等 relay 健康再起（depends_on relay: service_healthy）；自动重启；no-new-privileges；日志与另两个一样（json-file、10m）', () => {
      const svc = serviceNamed(compose, 'cloudflared');
      expect(svc).toBeDefined();
      expect(child(child(child(svc, 'depends_on'), 'relay'), 'condition')?.value).toBe('service_healthy');
      expect(child(svc, 'restart')?.value).toBe('unless-stopped');
      expect(listOf(child(svc, 'security_opt'))).toContain('no-new-privileges:true');
      const logging = child(svc, 'logging');
      expect(child(logging, 'driver')?.value).toBe('json-file');
      expect(unquote(child(child(logging, 'options'), 'max-size')?.value ?? '')).toBe('10m');
      expect(child(svc, 'healthcheck')).toBeUndefined(); // 镜像里没有 shell / curl
    });

    it('没有 profiles：默认 docker compose up -d 就起', () => {
      const svc = serviceNamed(compose, 'cloudflared');
      expect(svc).toBeDefined();
      expect(child(svc, 'profiles')).toBeUndefined();
    });
  });

  describe('不开入站端口、Caddy 是备用接法', () => {
    it('relay 没有端口映射；整个文件里 ports 只出现在 caddy 块里', () => {
      const relay = serviceNamed(compose, 'relay');
      expect(relay).toBeDefined();
      expect(child(relay, 'ports')).toBeUndefined();
      expect(listOf(child(relay, 'expose'))).toEqual(['8080']);
      const owners = services(compose)
        .filter((s) => hasKeyDeep(s, 'ports'))
        .map((s) => s.key);
      expect(owners).toEqual(['caddy']);
      expect(meaningful(compose).filter((l) => /^\s*ports:/.test(l))).toHaveLength(1);
    });

    it('caddy 带 profiles 且含 direct（默认不起，要用开端口的备用接法时显式点名）', () => {
      const caddy = serviceNamed(compose, 'caddy');
      expect(caddy).toBeDefined();
      expect(listOf(child(caddy, 'profiles'))).toContain('direct');
    });
  });

  describe('隧道令牌是密钥：仓库里只放占位', () => {
    it('.env.example 有 TUNNEL_TOKEN= 且值为空', () => {
      const entries = envLines(envExample).filter(([k]) => k === 'TUNNEL_TOKEN');
      expect(entries).toEqual([['TUNNEL_TOKEN', '']]);
    });

    it('docker-compose.yml 与 .env.example 里都没有形如 eyJ… 的长串（令牌的样子）', () => {
      const tokenLike = /eyJ[A-Za-z0-9_-]{20,}/;
      expect(compose).not.toMatch(tokenLike);
      expect(envExample).not.toMatch(tokenLike);
    });

    it('.gitignore 排除 .env；.dockerignore 排除 .env 与 .env.*；Dockerfile 没有把整个目录拷进镜像的 COPY / ADD（只逐项拷，.env 进不了镜像）', () => {
      const entries = (file: string) => meaningful(readFileSync(file, 'utf8')).map((l) => l.trim());
      expect(entries(GITIGNORE)).toContain('.env');
      expect(entries(DOCKERIGNORE)).toEqual(expect.arrayContaining(['.env', '.env.*']));
      const copies = lines(readFileSync(DOCKERFILE, 'utf8'))
        .map((l) => l.trim())
        .filter((l) => /^(COPY|ADD)\s/i.test(l));
      expect(copies.length).toBeGreaterThan(0);
      // 拷「整个目录」的写法：来源是 `.` 或 `./`（`COPY . .`、`COPY --chown=… ./ /app/`）
      const wholeDir = copies.filter((l) => /^(COPY|ADD)\s+(--\S+\s+)*\.\/?(\s|$)/i.test(l));
      expect(wholeDir).toEqual([]);
      // 带 .env 的来源只允许模板 .env.example（把模板的名字抹掉之后，不能再剩下 .env）
      expect(copies.map((l) => l.replace(/\.env\.example\b/g, '')).filter((l) => /\.env\b/.test(l))).toEqual([]);
    });
  });

  // 镜像构建默认在构建阶段跑 `npm test`（RUN_TESTS=1）：test/w6/e2-caddy-logging.test.ts 读 Caddyfile，构建阶段的 /src/ 里没有它就读不到、构建挂掉。
  // 所以构建阶段要拷 Caddyfile；运行镜像只要 dist / node_modules / certs / package.json，不拷 Caddyfile、不拷测试。
  describe('Dockerfile：构建阶段拷 Caddyfile、运行阶段不拷', () => {
    /** 拼好续行（行尾 `\`）之后，按 FROM 切成阶段；每个阶段只留 COPY / ADD 的来源（去掉 `--flag` 与最后一个目标），带上有没有 `--from`。 */
    const stages = () => {
      const text = readFileSync(DOCKERFILE, 'utf8').replace(/\\\r?\n/g, ' ');
      const out: Array<{ from: string; copies: Array<{ fromStage: string | undefined; sources: string[] }> }> = [];
      for (const raw of lines(text)) {
        const l = raw.trim();
        if (/^FROM\s/i.test(l)) out.push({ from: l, copies: [] });
        else if (/^(COPY|ADD)\s/i.test(l) && out.length > 0) {
          const words = l.split(/\s+/).slice(1);
          const flags = words.filter((w) => w.startsWith('--'));
          const args = words.filter((w) => !w.startsWith('--'));
          const fromStage = /^--from=(\S+)$/.exec(flags.find((f) => f.startsWith('--from=')) ?? '')?.[1];
          out[out.length - 1]!.copies.push({ fromStage, sources: args.slice(0, -1) });
        }
      }
      return out;
    };
    const basename = (p: string) => p.replace(/\/+$/, '').split('/').pop() ?? '';

    it('构建阶段（第一个 FROM … AS build）的 COPY 来源里有 Caddyfile', () => {
      const all = stages();
      const build = all.find((s) => /\sAS\s+build\b/i.test(s.from));
      expect(build, '要有名叫 build 的构建阶段').toBeDefined();
      expect(all[0]).toBe(build); // 它是第一个阶段
      const local = build!.copies.filter((c) => c.fromStage === undefined).flatMap((c) => c.sources);
      expect(local).toContain('Caddyfile');
    });

    it('运行阶段（最后一个 FROM 之后）不拷 Caddyfile，也不从构建阶段拷 test / Caddyfile；来源只有 dist / node_modules / certs / package.json', () => {
      const all = stages();
      expect(all.length).toBeGreaterThanOrEqual(3);
      const runtime = all[all.length - 1]!;
      expect(runtime.from).not.toMatch(/\sAS\s/i); // 最后一段是没有名字的运行镜像
      const sources = runtime.copies.flatMap((c) => c.sources);
      expect(sources.length).toBeGreaterThan(0);
      for (const src of sources) {
        expect(basename(src), `来源 ${src}`).not.toBe('Caddyfile');
        expect(basename(src), `来源 ${src}`).not.toBe('test');
      }
      const fromBuild = runtime.copies.filter((c) => c.fromStage === 'build').flatMap((c) => c.sources);
      expect(fromBuild.length).toBeGreaterThan(0); // 运行阶段确实有从构建阶段拷东西（dist / certs），下面的排除才不是空对空
      expect(fromBuild.filter((src) => /^\/src\/(test|Caddyfile)\/?$/.test(src))).toEqual([]);
      const allowed = [/^\/src\/certs\/?$/, /^\/app\/node_modules\/?$/, /^\/src\/dist\/?$/, /^package\.json$/];
      expect(sources.filter((src) => !allowed.some((re) => re.test(src)))).toEqual([]);
    });
  });
});
