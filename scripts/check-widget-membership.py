#!/usr/bin/env python3
"""Widget target 源文件集的机检 —— 「注释里那条核对命令还准不准」。

为什么需要这个脚本（2026-08-22，被一条过期注释坑掉一次换来的）：
`finance/Localization.swift` 里那条 `swiftc -typecheck … -D PAYLOG_WIDGET_EXT …`
是**唯一**能单独核对 Widget 侧编不编得过的东西（`financeTests` 里一条都覆盖不到
appex 的编译条件）。而它是**手抄的一份文件清单** —— 真值在 pbxproj 的
`PBXFileSystemSynchronizedBuildFileExceptionSet` 里，两边靠人记着同步。

⭐ 它漂了一次，代价比想象中大：2026-08-13 那版注释列了 8 个 finance 侧文件、
   自称「这 11 个就是全部源文件」；此后 membership 又进了三个
   （`MoneyBlur.swift` / `Services/DisplayPreferences.swift` / `Services/MoneyRounding.swift`），
   注释一个字没动。照那份命令跑会得到一串 `cannot find 'MoneyRounding' in scope`
   （2026-08-22 实测 **exit 1 / 16 个 error**）—— 而**真代码是好的**
   （`xcodebuild -scheme PayLogWidgetExtension` BUILD SUCCEEDED、0 warning）。
   ⇒ 漏改注释的表现不是「注释旧了」，是「**下一个人以为代码坏了**」，
     然后照着假报错去改好代码。这个脚本就是把那次误判提前到改 membership 当场。

⭐ 断言口径只有一句：**注释里那段命令 = 从 pbxproj 重新生成的那段，逐字节相同。**
   所以它不是「再数一遍」——那 11 / 3 / 14 三个数字是脚本数出来写进去的，
   人抄错也抄不进来（改完跑 `--write` 就是了）。

pbxproj 语义（⚠️ 反直觉，`scripts/add-widget-target.py` 头注同款）：
`membershipExceptions` 对**属主** target（列在自己 `fileSystemSynchronizedGroups` 里的
那个目录）是「**排除**」，对**非属主** target 是「**加入**」。所以 widget 的源文件集 =
（`PayLogWidget/` 下的全部 .swift − 属主排除项）+（`finance/` 那份 exception set 里的 .swift）。

断言：
  1. pbxproj 结构还认得出来（target / 属主目录 / 至少一份「加入」用的 exception set）。
     认不出来 = 工程结构变了，**先更新本脚本再改代码**，⛔ 别让它静默放行。
  2. `membershipExceptions` 点名的文件在磁盘上真的存在 —— 挡「只改了一边」的改名。
  3. `PayLogWidget/*.swift` 这个 glob 仍然**恰好等于** widget 自有的 .swift 全集
     （没有藏在子目录里的、也没有被属主 exception 排除掉的）。
     它一旦不成立，命令看着还对、实际少喂文件 —— 与那次事故同一种坏法。
  4. `Localization.swift` 里 BEGIN/END 之间那段与本脚本生成的逐字节一致。

⚠️ 这个脚本**不编译任何东西**（毫秒级）。它证明的是「命令写得对」，不是「命令跑得过」——
   后者要 `--typecheck`（真调 swiftc，约 8 秒，要 iPhoneOS SDK）。两件事刻意分开：
   前者每次改 membership 都该跑，后者改共享源码时跑。
⚠️ 生成的命令**只带 target 级的 `-D`**（这里是 `PAYLOG_WIDGET_EXT`），
   ⛔ 不带 Debug 配置从 `$(inherited)` 继承来的 `DEBUG` —— 所以 widget 侧
   `#if DEBUG` 里的代码这条命令**看不到**。已知并接受（appex 里今天没有 `#if DEBUG`）。

用法：
    python3 scripts/check-widget-membership.py            # 0 = 全绿
    python3 scripts/check-widget-membership.py --census   # 打清单与数量词
    python3 scripts/check-widget-membership.py --emit     # 打生成的注释块（人工粘贴用）
    python3 scripts/check-widget-membership.py --write    # 就地把注释块写回去（改完 membership 跑这个）
    python3 scripts/check-widget-membership.py --typecheck  # 真跑一遍 swiftc（慢，要 SDK）
"""

from __future__ import annotations

import glob
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PBX = ROOT / "finance.xcodeproj" / "project.pbxproj"
DOC = ROOT / "finance" / "Localization.swift"

TARGET_NAME = "PayLogWidgetExtension"
GLOB = "PayLogWidget/*.swift"

BEGIN = "//    ── BEGIN widget-typecheck ── 到 END 之间由 `scripts/check-widget-membership.py` 生成并机检，⛔ 别手改 ──"
END = "//    ── END widget-typecheck ──"


class Gate(SystemExit):
    """结构性失败：脚本读不懂工程了，⛔ 不是「代码坏了」。"""

    def __init__(self, msg: str) -> None:
        super().__init__(f"✗ {msg}")


# ── pbxproj 解析（刻意只认本工程这一种形状，见 Gate 的注释）──────────────

def parse_section(text: str, name: str) -> dict[str, str]:
    """把一个 `/* Begin X section */ … /* End X section */` 拆成 uuid → 正文。"""
    m = re.search(rf"/\* Begin {name} section \*/(.*?)/\* End {name} section \*/", text, re.S)
    if not m:
        raise Gate(f"pbxproj 里找不到 `{name}` 段 —— 工程结构变了，先更新本脚本")
    body = m.group(1)
    out: dict[str, str] = {}
    for em in re.finditer(r"\n\t\t([0-9A-Fa-f]{24})[^\n]*= \{", body):
        uuid = em.group(1)
        start = body.index("{", em.start())
        depth = 0
        for j in range(start, len(body)):
            if body[j] == "{":
                depth += 1
            elif body[j] == "}":
                depth -= 1
                if depth == 0:
                    out[uuid] = body[start : j + 1]
                    break
        else:
            raise Gate(f"`{name}` 段里 {uuid} 的花括号没配平")
    return out


def _unquote(s: str) -> str:
    s = re.sub(r"/\*.*?\*/", "", s).strip().rstrip(",").strip()
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        s = s[1:-1]
    return s


def scalar(block: str, key: str) -> str | None:
    m = re.search(rf"\n\t+{key} = ([^;]+);", block)
    return _unquote(m.group(1)) if m else None


def listval(block: str, key: str) -> list[str]:
    m = re.search(rf"\n(\t+){key} = \((.*?)\n\1\);", block, re.S)
    if not m:
        return []
    return [v for v in (_unquote(line) for line in m.group(2).splitlines()) if v]


def target_uuid_of(block: str) -> str:
    """`target = CAFE… /* Name */;` → uuid（注释已剥）。"""
    raw = scalar(block, "target") or ""
    m = re.match(r"([0-9A-Fa-f]{24})", raw)
    if not m:
        raise Gate(f"exception set 的 `target` 读不出 uuid：{raw!r}")
    return m.group(1)


def build_settings(text: str, target_block: str, key: str) -> list[str]:
    """读 target 两个 XCBuildConfiguration 里同一个键，Debug/Release 不一致就红。

    ⚠️ 不做 `$(inherited)` 展开 —— 生成的命令刻意只带 target 级的值（见模块头注）。
    """
    lists = parse_section(text, "XCConfigurationList")
    configs = parse_section(text, "XCBuildConfiguration")
    raw = scalar(target_block, "buildConfigurationList") or ""
    m = re.match(r"([0-9A-Fa-f]{24})", raw)
    if not m or m.group(1) not in lists:
        raise Gate(f"读不到 {TARGET_NAME} 的 buildConfigurationList —— 先更新本脚本")
    seen: list[tuple[str, str]] = []
    for ref in listval(lists[m.group(1)], "buildConfigurations"):
        cid = re.match(r"([0-9A-Fa-f]{24})", ref)
        if not cid or cid.group(1) not in configs:
            continue
        cfg = configs[cid.group(1)]
        seen.append((scalar(cfg, "name") or "?", scalar(cfg, key) or ""))
    if not seen:
        raise Gate(f"{TARGET_NAME} 一个 build configuration 都读不到 —— 先更新本脚本")
    values = {v for _, v in seen}
    if len(values) != 1:
        detail = " / ".join(f"{n}={v!r}" for n, v in seen)
        raise Gate(
            f"{TARGET_NAME} 的 `{key}` 在两个配置里不一样（{detail}）—— "
            f"这条命令只有一份，说不清该用哪个，先想清楚再改本脚本"
        )
    return [t for t in values.pop().split() if t and t != "$(inherited)"]


class Membership:
    """从 pbxproj 解出来的 widget target 源文件集。"""

    def __init__(self) -> None:
        text = PBX.read_text(encoding="utf-8")
        self.text = text

        targets = parse_section(text, "PBXNativeTarget")
        hit = [(u, b) for u, b in targets.items() if scalar(b, "name") == TARGET_NAME]
        if len(hit) != 1:
            raise Gate(f"pbxproj 里 `{TARGET_NAME}` target 有 {len(hit)} 个（应当恰好 1 个）")
        self.target_uuid, self.target_block = hit[0]

        groups = parse_section(text, "PBXFileSystemSynchronizedRootGroup")
        excsets = parse_section(text, "PBXFileSystemSynchronizedBuildFileExceptionSet")

        owned_uuids = {
            m.group(1)
            for m in (
                re.match(r"([0-9A-Fa-f]{24})", r)
                for r in listval(self.target_block, "fileSystemSynchronizedGroups")
            )
            if m
        }
        if not owned_uuids:
            raise Gate(f"{TARGET_NAME} 没有 `fileSystemSynchronizedGroups` —— 先更新本脚本")

        self.owned: list[str] = []       # widget 自有目录里的 .swift（已扣掉排除项）
        self.owned_dirs: list[str] = []  # 那些目录本身（用来核对 glob）
        self.shared: list[str] = []      # 从别的目录「加入」进来的 .swift
        self.non_swift: list[str] = []   # 加入进来的非 .swift（资源，命令不带）

        for guid, gblock in groups.items():
            gpath = scalar(gblock, "path") or ""
            names: list[str] = []
            for ref in listval(gblock, "exceptions"):
                eid = re.match(r"([0-9A-Fa-f]{24})", ref)
                if not eid or eid.group(1) not in excsets:
                    continue
                eblock = excsets[eid.group(1)]
                if target_uuid_of(eblock) != self.target_uuid:
                    continue
                names += listval(eblock, "membershipExceptions")
            if guid in owned_uuids:
                # 属主：exception = 排除
                self.owned_dirs.append(gpath)
                excluded = set(names)
                for p in sorted(str(f.relative_to(ROOT)) for f in (ROOT / gpath).rglob("*.swift")):
                    if p[len(gpath) + 1 :] not in excluded:
                        self.owned.append(p)
            else:
                # 非属主：exception = 加入
                for n in names:
                    (self.shared if n.endswith(".swift") else self.non_swift).append(f"{gpath}/{n}")

        if not self.shared:
            raise Gate(
                f"没有任何目录把 .swift「加入」{TARGET_NAME} —— "
                f"共享文件那条链断了（或本脚本读错了），先查 pbxproj"
            )

        conds = build_settings(text, self.target_block, "SWIFT_ACTIVE_COMPILATION_CONDITIONS")
        dep = build_settings(text, self.target_block, "IPHONEOS_DEPLOYMENT_TARGET")
        if len(dep) != 1:
            raise Gate(f"`IPHONEOS_DEPLOYMENT_TARGET` 读出来是 {dep!r}，应当恰好一个值")
        self.conditions = conds
        self.deployment = dep[0]

    # ── 断言 2 / 3 ────────────────────────────────────────────────
    def structural_problems(self) -> list[str]:
        problems: list[str] = []
        for p in self.shared + self.non_swift:
            if not (ROOT / p).exists():
                problems.append(
                    f"pbxproj 的 membershipExceptions 点名了 `{p}`，磁盘上没有这个文件 —— "
                    f"改名/挪走时只改了一边（Xcode 不会为此报错，widget 会静默少编一个文件）"
                )
        if self.owned_dirs != [GLOB.split("/")[0]]:
            problems.append(
                f"widget 属主目录变成了 {self.owned_dirs} —— 命令里那个 `{GLOB}` 是照 "
                f"`{GLOB.split('/')[0]}/` 写死的，先更新本脚本"
            )
        else:
            expanded = sorted(
                str(Path(p).relative_to("."))
                for p in glob.glob(GLOB, root_dir=str(ROOT))
            )
            if expanded != sorted(self.owned):
                miss = sorted(set(self.owned) - set(expanded))
                extra = sorted(set(expanded) - set(self.owned))
                problems.append(
                    f"`{GLOB}` 这个 glob 已经不等于 widget 自有的 .swift 全集了"
                    + (f"；glob 漏掉：{miss}（子目录里的？被 glob 吃不到）" if miss else "")
                    + (f"；glob 多给：{extra}（被 pbxproj 排除了却还会被喂进去）" if extra else "")
                    + " —— 命令看着还对、实际喂错文件，正是这条注释上次坏掉的那种坏法"
                )
        return problems

    # ── 生成注释块（断言 4 的右边）───────────────────────────────
    def render(self) -> str:
        d = " ".join(f"-D {c}" for c in self.conditions)
        lines = [
            BEGIN,
            "//    swiftc -typecheck -sdk $(xcrun --sdk iphoneos --show-sdk-path) \\",
            f"//      -target arm64-apple-ios{self.deployment} {d} \\",
            f"//      {GLOB} \\",
        ]
        for i, p in enumerate(self.shared):
            tail = "" if i == len(self.shared) - 1 else " \\"
            lines.append(f"//      {p}{tail}")
        n_shared, n_owned = len(self.shared), len(self.owned)
        lines += [
            f"//    （widget target 的全部源文件 = {n_shared + n_owned} 个 .swift：`{GLOB.split('/')[0]}/` 下 {n_owned} 个",
            f"//      （上面那个 glob 展开的）+ `finance/` 侧 {n_shared} 个（逐条对应 pbxproj 里那份",
            "//      membershipExceptions）。⛔ 少给一个就是满屏 `cannot find … in scope` —— 那不是代码坏了。）",
            END,
        ]
        return "\n".join(lines)


# ── 注释块的读写 ────────────────────────────────────────────────

def locate(doc: str) -> tuple[int, int]:
    starts = [i for i, l in enumerate(doc.splitlines()) if l.startswith(BEGIN[:24])]
    ends = [i for i, l in enumerate(doc.splitlines()) if l.startswith(END[:22])]
    if len(starts) != 1 or len(ends) != 1:
        raise Gate(
            f"{DOC.relative_to(ROOT)} 里的 BEGIN/END 标记有 {len(starts)}/{len(ends)} 个"
            f"（各应恰好 1 个）—— 标记被改掉或删掉了，先跑 `--emit` 看该长什么样"
        )
    if starts[0] > ends[0]:
        raise Gate("BEGIN 跑到 END 后面去了 —— 先跑 `--emit` 看该长什么样")
    return starts[0], ends[0]


def main() -> int:
    args = sys.argv[1:]
    m = Membership()

    if "--emit" in args:
        print(m.render())
        return 0

    if "--census" in args:
        print(f"widget target = {TARGET_NAME}（{m.target_uuid}）")
        print(f"编译条件 {m.conditions} · 部署目标 iOS {m.deployment}")
        print(f"\n自有（`{m.owned_dirs[0]}/`，{len(m.owned)} 个 .swift）：")
        for p in m.owned:
            print(f"    · {p}")
        print(f"\n加入（membershipExceptions，{len(m.shared)} 个 .swift）：")
        for p in m.shared:
            print(f"    · {p}")
        if m.non_swift:
            print(f"\n加入的非 .swift（{len(m.non_swift)} 个，命令不带）：")
            for p in m.non_swift:
                print(f"    · {p}")
        print(f"\n合计 {len(m.owned) + len(m.shared)} 个 .swift")
        return 0

    doc = DOC.read_text(encoding="utf-8")

    if "--write" in args:
        lines = doc.splitlines()
        a, b = locate(doc)
        new = lines[:a] + m.render().splitlines() + lines[b + 1 :]
        out = "\n".join(new) + ("\n" if doc.endswith("\n") else "")
        if out == doc:
            print("✓ 注释块本来就是对的，一个字节没改")
            return 0
        DOC.write_text(out, encoding="utf-8")
        print(f"✓ 已重写 {DOC.relative_to(ROOT)} 里的 widget-typecheck 块")
        print("  ⚠️ 别忘了跑一次 `--typecheck` 确认新命令真的过（写得对 ≠ 跑得过）")
        return 0

    if "--typecheck" in args:
        sdk = subprocess.run(
            ["xcrun", "--sdk", "iphoneos", "--show-sdk-path"],
            capture_output=True, text=True,
        )
        if sdk.returncode != 0:
            print("✗ 取不到 iPhoneOS SDK 路径 —— 这台机器没装/没选对 Xcode")
            print(f"    {sdk.stderr.strip()}")
            return 2
        argv = ["swiftc", "-typecheck", "-sdk", sdk.stdout.strip(),
                "-target", f"arm64-apple-ios{m.deployment}"]
        for c in m.conditions:
            argv += ["-D", c]
        sources = sorted(glob.glob(GLOB, root_dir=str(ROOT))) + m.shared
        argv += sources
        print(f"→ swiftc -typecheck，{len(sources)} 个源文件…")
        r = subprocess.run(argv, cwd=ROOT)
        print("✓ widget 侧类型检查通过（零输出）" if r.returncode == 0
              else f"✗ swiftc exit {r.returncode} —— ⚠️ 先跑一次不带 `--typecheck` 的本脚本："
                   f"命令写错和代码写错长得一模一样")
        return r.returncode

    # ── 默认：全部断言 ──────────────────────────────────────────
    problems = m.structural_problems()

    a, b = locate(doc)
    have = "\n".join(doc.splitlines()[a : b + 1])
    want = m.render()
    if have != want:
        problems.append(
            f"{DOC.relative_to(ROOT)} 里那段核对命令与 pbxproj 对不上了（跑 `--write` 就地改掉）"
        )

    if problems:
        print("✗ Widget 源文件集契约不通过：")
        for p in problems:
            print(f"    · {p}")
        if have != want:
            print("\n  ── 注释里现在是 ──")
            for l in have.splitlines():
                print(f"  {l}")
            print("  ── 从 pbxproj 生成的应当是 ──")
            for l in want.splitlines():
                print(f"  {l}")
        print("\n  ⚠️ 红在这里**不代表代码坏了** —— 这道门管的是「那条命令还准不准」。")
        print("     真代码好不好由 `xcodebuild -scheme PayLogWidgetExtension` 说了算。")
        return 1

    print(f"✓ `{DOC.relative_to(ROOT)}` 里那条核对命令 = 从 pbxproj 生成的那条（逐字节）；")
    print(f"  widget 源文件集 {len(m.owned) + len(m.shared)} 个 .swift"
          f"（{m.owned_dirs[0]}/ {len(m.owned)} + finance/ {len(m.shared)}），"
          f"点名的文件都在磁盘上，`{GLOB}` 仍等于自有全集。")
    print("  ⚠️ 这只证明命令写得对。跑不跑得过要 `--typecheck`（真调 swiftc）。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
