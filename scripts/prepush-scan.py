#!/usr/bin/env python3
"""推送前扫一遍 <base>..HEAD 这段历史里加进来的行：像密钥的、私钥头、邮箱、外网 IP。
命中只印「哪个提交 / 哪个文件 / 哪一类 / 打了码的片段」，不把疑似密钥原样印出来。
用法：python3 -I prepush-scan.py <repo> <base> <email>
"""
import re
import subprocess
import sys
from collections import Counter, defaultdict

repo, base, email = sys.argv[1], sys.argv[2], sys.argv[3]

PATTERNS = {
    "anthropic-key": re.compile(r"sk-ant-[A-Za-z0-9_\-]{20,}"),
    "generic-sk": re.compile(r"\bsk-[A-Za-z0-9]{32,}"),
    "private-key-header": re.compile(r"-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----"),
    "github-token": re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})"),
    "aws-key": re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    "jwt-like": re.compile(r"\beyJ[A-Za-z0-9_\-]{20,}\.[A-Za-z0-9_\-]{20,}\.[A-Za-z0-9_\-]{10,}"),
    "user-email": re.compile(re.escape(email), re.I),
    "authkey-p8": re.compile(r"AuthKey_[A-Z0-9]{8,}\.p8"),
}
IPV4 = re.compile(r"(?<![\d.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?![\d.])")


def private_ip(a, b, c, d):
    if a in (0, 10, 127) or a >= 224:
        return True
    if a == 192 and b == 168:
        return True
    if a == 172 and 16 <= b <= 31:
        return True
    if (a, b, c) in ((192, 0, 2), (198, 51, 100), (203, 0, 113)):
        return True
    if a == 169 and b == 254:
        return True
    if a == 100 and 64 <= b <= 127:
        return True
    return False


def redact(s):
    return s[:14] + "…(" + str(len(s)) + " 字符)"


proc = subprocess.Popen(
    ["git", "-C", repo, "log", "-p", "--no-color", "--format=@@@COMMIT %h", f"{base}..HEAD"],
    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

commit = "?"
path = "?"
hits = defaultdict(Counter)          # kind -> Counter[(path)]
samples = defaultdict(dict)          # kind -> {path: (commit, excerpt)}
ips = defaultdict(set)               # ip -> {path}
added = 0
commits = 0
for raw in proc.stdout:
    line = raw.decode("utf-8", "replace").rstrip("\n")
    if line.startswith("@@@COMMIT "):
        commit = line.split(" ", 1)[1]
        commits += 1
        continue
    if line.startswith("+++ "):
        path = line[6:] if line.startswith("+++ b/") else line[4:]
        continue
    if not line.startswith("+") or line.startswith("+++"):
        continue
    added += 1
    body = line[1:]
    for kind, rx in PATTERNS.items():
        m = rx.search(body)
        if m:
            hits[kind][path] += 1
            samples[kind].setdefault(path, (commit, redact(m.group(0)) if kind != "user-email" else "<邮箱>"))
    for m in IPV4.finditer(body):
        a, b, c, d = (int(x) for x in m.groups())
        if max(a, b, c, d) > 255 or private_ip(a, b, c, d):
            continue
        ips[m.group(0)].add(path)
proc.wait()

print(f"扫了 {commits} 个提交、{added} 行新增")
for kind in PATTERNS:
    c = hits.get(kind)
    if not c:
        print(f"  {kind}: 0")
        continue
    print(f"  {kind}: {sum(c.values())} 行，{len(c)} 个文件")
    for p, n in c.most_common(25):
        cm, ex = samples[kind][p]
        print(f"      {n:>4}  {p}   首见 {cm}  {ex}")
print(f"  外网样子的 IPv4：{len(ips)} 个不同的值")
for ip, ps in sorted(ips.items(), key=lambda kv: (-len(kv[1]), kv[0]))[:40]:
    some = sorted(ps)[:3]
    print(f"      {ip:<18} {len(ps)} 个文件  例：{' | '.join(some)}")
