#!/usr/bin/env python3
"""转发服务地址机检 —— 打好的 App 包里，Info.plist 的 `STRelayBaseURL` 是不是一个能用的、写对了形状的地址。

为什么需要这个脚本（SHIP-A1）：
  App 联网（掌柜走云端 Claude）全靠这一个值：构建设置 `ST_RELAY_BASE_URL` → Info.plist 的 `STRelayBaseURL`
  （`finance/Info.plist` 里写的是 `$(ST_RELAY_BASE_URL)`）→ `RelayConfig`。值是空串 / 没展开 / 不是 https，
  App 一律当「没配好」（`notConfigured`），联网那条路整条不通；值带了 `/v1`、查询串或多余的斜杠，
  App 拼出来的每个请求地址都是错的（App 自己拼 `/v1/attest/challenge`、`/v1/session`、`/v1/keeper/messages`）。
  这两类毛病在模拟器、单测、界面测试里**都看不出来**（它们跑的是 Debug 构建，Debug 的值是空串、联网本来就关着），
  只有发版（Release）构建的产物上才会暴露，而且暴露在用户手里。所以把它做成一道读产物的机检，门的第 2 步在 Release 构建之后跑。

怎么跑：
  python3 -I scripts/v7/check-relay-url.py <某个 .app 目录 或 Info.plist 文件>
  python3 -I scripts/v7/check-relay-url.py --self-test      # 写真 plist（XML / 二进制 / 假 .app 目录）逐个样例过一遍
  exit：0 全过；1 有不过的（每条原因一行，中文）；2 用法错 / 文件读不了 / plist 坏了 / 值不是字符串（原因也是一行中文）。
  **最后一行**永远是一句话的总结（门脚本用 `tail -1` 取它）；全过时总结里写着读到的地址。输出全部走 stdout。

核什么（对读到的字符串逐条核，不过的每条打一行原因）：
  ① 键在、值是非空字符串、前后没有空白；里面带 `$(` / `${`（没展开的构建设置）算没填。
  ② 以小写 `https://` 开头（App 的解析器认大写，但这里要求发版值写成小写，免得两边口径不一）。
  ③ 主机名：有；不是 `localhost` / `*.localhost`；不是字面 IP（本机 / 内网 / 回环 / 链路本地 / 100.64/10 / 未指定 / 保留地址报「本机 / 内网地址」，
     全局地址也不许，报「要写域名：服务器的证书按域名申请」）；不是看起来像数字地址的写法（`127.1`、`2130706433`、`0x7f.1`）；
     不是单段主机名（没有点）；不以 `.local` `.lan` `.internal` `.intranet` `.home` `.corp` `.home.arpa` `.localdomain` 结尾；
     不是保留 / 占位域名（`.test` `.invalid` `.example` 结尾，或 `example.com` / `example.net` / `example.org` 及其子域）；
     每一段只含小写字母 / 数字 / 连字符、不空、不以连字符起止。
  ④ 形状：没有用户名 / 密码、没有查询串、没有片段、没有反斜杠或空白；路径只能为空或 `/`
     （写成 `…/v1` 会拼成 `/v1/v1/…`，写成 `//` 会拼成 `//v1/…`）；端口不写或 443。

不核什么：
  · ⛔ 不连、不解析 DNS、不开 socket（`ipaddress` 只用来判字面 IP；整份脚本没有网络动作）。域名通不通、服务器起没起来，这里一概不知。
  · 不核「是不是某个特定域名」：哪个域名是所有者的事，这里只核「长得像一个能用的公网 https 域名」。
  · 不核 Debug 产物该是空串（那是 `financeTests/V7/Assistant/ShipA1/ShipA1RelayAddressTests.swift` 的事）。

兼容 /usr/bin/python3 3.9（不用 match、不用 `X | Y` 类型）。
"""

import contextlib
import io
import ipaddress
import plistlib
import re
import sys
import tempfile
from pathlib import Path
from typing import List, Optional, Tuple
from urllib.parse import urlsplit

KEY = "STRelayBaseURL"

# 100.64.0.0/10（运营商级 NAT 的共享地址段）：旧版 ipaddress 里它不算 private 也不算「非 global」，自己补一道。
CGNAT = ipaddress.ip_network("100.64.0.0/10")

INTERNAL_SUFFIXES = (".local", ".lan", ".internal", ".intranet", ".home", ".corp", ".home.arpa", ".localdomain")
RESERVED_SUFFIXES = (".test", ".invalid", ".example")
RESERVED_DOMAINS = ("example.com", "example.net", "example.org")

LABEL_RE = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$")
NUMERIC_LAST_LABEL_RE = re.compile(r"^(?:[0-9]+|0x[0-9a-f]+)$")


# ---------------------------------------------------------------------------
# 对一个字符串的判定（纯函数）
# ---------------------------------------------------------------------------

def _is_local_ip(ip) -> bool:
    if ip.version == 6 and ip.ipv4_mapped is not None:
        ip = ip.ipv4_mapped
    if ip.version == 4 and ip in CGNAT:
        return True
    return (not ip.is_global) or ip.is_loopback or ip.is_private or ip.is_link_local \
        or ip.is_unspecified or ip.is_multicast or ip.is_reserved


def _host_problem(host: str) -> Optional[str]:
    """主机名（已小写、已去掉方括号）有什么毛病；没有 ⇒ None。一次只报最要紧的一条。"""
    bare = host.rstrip(".")
    try:
        ip = ipaddress.ip_address(bare)
    except ValueError:
        ip = None
    if ip is not None:
        if _is_local_ip(ip):
            return "主机名是本机 / 内网地址（%s）：发版包里要写公网域名" % host
        return "主机名是 IP 地址（%s）：要写域名：服务器的证书按域名申请" % host
    if bare == "localhost" or bare.endswith(".localhost"):
        return "主机名是 localhost（%s）：本机地址，别的设备连不上" % host
    labels = bare.split(".")
    if NUMERIC_LAST_LABEL_RE.match(labels[-1]):
        return "主机名的最后一段全是数字（%s）：像 IP 地址的写法，要写域名：服务器的证书按域名申请" % host
    if len(labels) < 2:
        return "主机名只有一段（%s）：单段主机名只在内网里解析得到，要写带点的完整域名" % host
    for suffix in INTERNAL_SUFFIXES:
        if bare.endswith(suffix):
            return "主机名以 %s 结尾（%s）：内网域名，公网解析不到" % (suffix, host)
    for suffix in RESERVED_SUFFIXES:
        if bare.endswith(suffix):
            return "主机名以 %s 结尾（%s）：保留 / 占位域名，永远解析不到真服务器" % (suffix, host)
    for domain in RESERVED_DOMAINS:
        if bare == domain or bare.endswith("." + domain):
            return "主机名是 %s 或它的子域（%s）：文档里的占位域名" % (domain, host)
    for label in labels:
        if not LABEL_RE.match(label):
            return "主机名里有空段或不合法的字符（%s）：每一段只许小写字母、数字、连字符" % host
    return None


def check_value(value: str) -> List[str]:
    """一个 `STRelayBaseURL` 的值 → 不过的原因（中文，一条一项）；空表 = 全过。"""
    core = value.strip()
    if core == "":
        return ["值是空串或只有空白：App 会当作「没配好」，联网那条路整条不通"]
    problems: List[str] = []
    if value != core:
        problems.append("值前后有空白（%r）：要原样去掉" % value)
    if "$(" in core or "${" in core:
        problems.append("值里有没展开的构建设置（%s）：构建设置 ST_RELAY_BASE_URL 没生效" % core)
        return problems
    if not core.startswith("https://"):
        if core.lower().startswith("https://"):
            problems.append("scheme 要写小写的 https://（现在是 %s）" % core.split("://", 1)[0])
        elif "://" in core:
            problems.append("不是 https：App 只认 https（现在是 %s://）" % core.split("://", 1)[0])
        else:
            problems.append("没有以 https:// 开头：App 只认带 https:// 的完整地址")
        return problems
    if any(c.isspace() or ord(c) < 32 or ord(c) == 127 for c in core):
        problems.append("值里有空白或控制字符")
    if "\\" in core:
        problems.append("值里有反斜杠")
    try:
        parts = urlsplit(core)
        host = parts.hostname
        port = parts.port
    except ValueError as error:
        problems.append("地址解析不了：%s" % error)
        return problems
    # ③ 主机名
    if not host:
        problems.append("没有主机名")
    else:
        found = _host_problem(host)
        if found is not None:
            problems.append(found)
    # ④ 形状
    if "@" in parts.netloc:
        problems.append("带了用户名 / 密码（@）：地址里不许放凭据")
    if parts.query or "?" in core:
        problems.append("带了查询串（?…）：App 拼每个请求地址时会把它带进去")
    if parts.fragment or "#" in core:
        problems.append("带了片段（#…）")
    if parts.path not in ("", "/"):
        problems.append("路径是 %r：只能为空或 /（App 自己拼 /v1/…；写成 …/v1 会拼成 /v1/v1/…，写成 // 会拼成 //v1/…）" % parts.path)
    if parts.netloc.endswith(":"):
        problems.append("端口写了冒号却没有数字")
    elif port not in (None, 443):
        problems.append("端口是 %d：只许不写或 443" % port)
    return problems


# ---------------------------------------------------------------------------
# 读 plist + 出结果（命令行与 --self-test 共用这一个入口）
# ---------------------------------------------------------------------------

def run(target: str) -> Tuple[int, List[str]]:
    """读 `target`（.app 目录或 Info.plist 文件）→ (exit code, 要打印的行)。最后一行是一句话的总结。"""
    path = Path(target)
    plist_path = path / "Info.plist" if path.is_dir() else path
    if not plist_path.is_file():
        return 2, ["转发服务地址没法检查：找不到 Info.plist（%s）" % plist_path]
    try:
        with open(plist_path, "rb") as handle:
            info = plistlib.load(handle)
    except Exception as error:  # plistlib / expat 的异常类型不统一，统一当「plist 读不了」
        return 2, ["转发服务地址没法检查：Info.plist 读不了（%s：%s）" % (type(error).__name__, error)]
    if not isinstance(info, dict):
        return 2, ["转发服务地址没法检查：Info.plist 最外层不是字典（%s）" % plist_path]
    if KEY not in info:
        return 1, ["Info.plist 里没有 %s 这个键" % KEY,
                   "转发服务地址不合格：Info.plist 里没有 %s（%s）" % (KEY, plist_path)]
    value = info[KEY]
    if not isinstance(value, str):
        return 2, ["转发服务地址没法检查：%s 的值不是字符串（是 %s）" % (KEY, type(value).__name__)]
    problems = check_value(value)
    if problems:
        return 1, problems + ["转发服务地址不合格：%d 项不过（%s = %r）" % (len(problems), KEY, value)]
    return 0, ["转发服务地址 OK：%s（%s，读自 %s）" % (value, KEY, plist_path)]


def main(argv: List[str]) -> int:
    if argv == ["--self-test"]:
        return self_test()
    if len(argv) != 1 or argv[0].startswith("-"):
        print("转发服务地址没法检查：用法错。用法：check-relay-url.py <.app 目录 或 Info.plist> | --self-test")
        sys.stdout.flush()
        return 2
    code, lines = run(argv[0])
    for line in lines:
        print(line)
    sys.stdout.flush()
    return code


# ---------------------------------------------------------------------------
# 自检：值 → 该过 / 该红；真的写 plist（XML 与二进制各一份 + 假 .app 目录里一份），走和命令行同一个入口 `main`
# ---------------------------------------------------------------------------

OK_VALUES = [
    "https://api.smarttally.bid",
    "https://api.smarttally.bid/",
    "https://api.smarttally.bid:443",
]

RED_VALUES = [
    # ① 空 / 空白 / 没展开
    "",
    "   ",
    "  https://api.smarttally.bid",
    "https://api.smarttally.bid ",
    "$(ST_RELAY_BASE_URL)",
    "https://$(ST_RELAY_BASE_URL)",
    # ② scheme
    "http://api.smarttally.bid",
    "HTTPS://api.smarttally.bid",
    # ③ 主机名
    "https://",
    "https://localhost",
    "https://localhost:8443",
    "https://dev.localhost",
    "https://127.0.0.1",
    "https://0.0.0.0",
    "https://10.0.0.5",
    "https://172.16.3.4",
    "https://192.168.1.20",
    "https://169.254.1.1",
    "https://100.64.0.1",
    "https://[::1]",
    "https://[fd00::1]",
    "https://[fe80::1]",
    "https://[::ffff:127.0.0.1]",
    "https://8.8.8.8",
    "https://127.1",
    "https://2130706433",
    "https://mypc",
    "https://relay.local",
    "https://relay.home.arpa",
    "https://relay.corp",
    "https://relay.example.com",
    "https://example.com",
    "https://relay.example.test",
    "https://relay.invalid",
    # ④ 形状
    "https://api.smarttally.bid/v1",
    "https://api.smarttally.bid//",
    "https://api.smarttally.bid?x=1",
    "https://api.smarttally.bid#a",
    "https://u:p@api.smarttally.bid",
    "https://api.smarttally.bid:8443",
    "https://api.smarttally.bid:",
    "https://api.smarttally.bid:abc",
    "https://api.smarttally.bid\\v1",
]


def _call_main(argv: List[str]) -> Tuple[int, str]:
    """走命令行那个入口，截下它打印的东西；返回 (exit code, 最后一行)。"""
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        code = main(argv)
    lines = [line for line in buffer.getvalue().splitlines() if line.strip()]
    return code, (lines[-1] if lines else "")


def self_test() -> int:
    mismatches: List[str] = []
    checks = 0
    with tempfile.TemporaryDirectory(prefix="check-relay-url-selftest-") as tmp:
        root = Path(tmp)
        app = root / "fake smart tally.app"
        app.mkdir()

        def form_targets(index: int, payload) -> List[Tuple[str, str]]:
            """同一份内容写成三种形态：XML 文件、二进制文件、假 .app 目录里的 Info.plist（XML）。"""
            xml_path = root / ("case%d-xml.plist" % index)
            bin_path = root / ("case%d-bin.plist" % index)
            xml_path.write_bytes(plistlib.dumps(payload, fmt=plistlib.FMT_XML))
            bin_path.write_bytes(plistlib.dumps(payload, fmt=plistlib.FMT_BINARY))
            (app / "Info.plist").write_bytes(plistlib.dumps(payload, fmt=plistlib.FMT_XML))
            return [("XML 文件", str(xml_path)), ("二进制文件", str(bin_path)), (".app 目录", str(app))]

        def expect(label: str, argv: List[str], want_code: int, want_in_last: Optional[str] = None) -> None:
            nonlocal checks
            checks += 1
            code, last = _call_main(argv)
            if code != want_code:
                mismatches.append("%s：期望 exit %d，实际 %d（最后一行：%s）" % (label, want_code, code, last))
            elif not last:
                mismatches.append("%s：没有打印总结行" % label)
            elif want_in_last is not None and want_in_last not in last:
                mismatches.append("%s：总结里该有「%s」，实际：%s" % (label, want_in_last, last))

        index = 0
        for value in OK_VALUES:
            index += 1
            for form, target in form_targets(index, {"CFBundleName": "x", KEY: value}):
                expect("该过 %r（%s）" % (value, form), [target], 0, value)
        for value in RED_VALUES:
            index += 1
            for form, target in form_targets(index, {"CFBundleName": "x", KEY: value}):
                expect("该红 %r（%s）" % (value, form), [target], 1)
        table_rows = len(OK_VALUES) + len(RED_VALUES)
        table_reads = checks

        extras = 0

        def extra(label: str, argv: List[str], want_code: int) -> None:
            nonlocal extras
            extras += 1
            expect(label, argv, want_code)

        # 键不在 ⇒ 1；值不是字符串 ⇒ 2
        index += 1
        for form, target in form_targets(index, {"CFBundleName": "x"}):
            extra("键不在（%s）" % form, [target], 1)
        index += 1
        for form, target in form_targets(index, {KEY: 5}):
            extra("值是整数（%s）" % form, [target], 2)
        # 文件不存在 / plist 坏了 / 最外层不是字典 / .app 目录里没有 Info.plist ⇒ 2
        extra("文件不存在", [str(root / "no-such-file.plist")], 2)
        broken = root / "broken.plist"
        broken.write_bytes(b"this is not a plist \x00\xff<<<")
        extra("plist 坏了", [str(broken)], 2)
        listing = root / "list.plist"
        listing.write_bytes(plistlib.dumps([KEY], fmt=plistlib.FMT_XML))
        extra("最外层不是字典", [str(listing)], 2)
        empty_app = root / "empty.app"
        empty_app.mkdir()
        extra(".app 目录里没有 Info.plist", [str(empty_app)], 2)
        # 用法错 ⇒ 2
        extra("没带参数", [], 2)
        extra("多余的参数", [str(broken), str(broken)], 2)
        extra("不认识的开关", ["--bogus"], 2)

    samples = table_rows + extras
    print("读文件的检查 %d 次（表里 %d 条 × 3 种形态 = %d 次）；另 %d 条（键不在 / 值是整数 / 文件不存在 / plist 坏了 / 用法错等）。"
          % (checks, table_rows, table_reads, extras))
    if mismatches:
        for line in mismatches:
            print("✗ " + line)
        print("自检没过：%d 处与期望不符（共 %d 个样例）" % (len(mismatches), samples))
        sys.stdout.flush()
        return 1
    print("%d 个样例全部符合" % samples)
    sys.stdout.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
