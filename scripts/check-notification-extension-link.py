#!/usr/bin/env python3
"""通知展开扩展的链接门禁 —— 「`PayLogNotificationContent` 到底链没链 `UserNotificationsUI`」。

为什么需要这个脚本（2026-10-11 上架前复核，两个单元实测换来的；证据在
`docs/validation/release-followup-2026-10-11/notification-expansion/` 与 `…/notification-link-fix/`）：
扩展 target 的 Frameworks 构建阶段曾经是**空的**。源码虽然写了 `import UserNotificationsUI`，
但只遵守了一个 ObjC 协议、没引用这个框架的任何符号 ⇒ Swift 自动链接**不生成加载命令**
（`otool -L` 里一条 `UserNotifications*` 都没有）。扩展点要求的上下文类
`_UNNotificationContentExtensionVendorContext` 就在 `UserNotificationsUI` 里，进程里没有它，
ExtensionFoundation 直接断言失败、SIGTRAP。用户看到的是：**长按周期账到期通知 → 一块空白卡**。
⭐ 这一条**单测、payload 契约测试、编译、警告全都看不见**（构建 exit 0、0 警告、扩展照样嵌进 App），
   只有长按实看或者读二进制的加载命令才看得见 ⇒ 这道门就是把「读加载命令」变成一条命令。

断言（两段）：
  (a) **静态**（默认，毫秒级，不编译任何东西）：解析 pbxproj，
      `PayLogNotificationContent` target 的 Frameworks 构建阶段里有一条 PBXBuildFile
      指向 `System/Library/Frameworks/UserNotificationsUI.framework`（`sourceTree = SDKROOT`）。
      ⚠️ 只认 Frameworks 构建阶段这一条路：⛔ `OTHER_LDFLAGS = -framework UserNotificationsUI`
         在链接层面等价，但本门**刻意判红** —— 修法定在「Link Binary With Libraries」，
         两条路并存时没人说得清哪条是真的那条。
  (b) **动态**（可选参数：`.app` / `.appex` / `.xcarchive` 路径）：对扩展二进制跑 `otool -L`，
      断言含 `/System/Library/Frameworks/UserNotificationsUI.framework/UserNotificationsUI`。
      ⚠️ Debug 构建（`ENABLE_DEBUG_DYLIB`）的代码在 `<可执行文件>.debug.dylib` 里，
         桩可执行文件本身**不链任何框架** ⇒ 有 `.debug.dylib` 就看它，没有（Release / Archive）就看可执行文件。
      ⚠️ 胖二进制**逐架构**都要有，⛔ 不是「有一个架构有就算」。

⛔ 两段都绿也**只证明「链上了」，⛔ 不证明「卡片渲染对了」** —— 渲染要长按实看
   （`…/notification-link-fix/README.md` 的量具）。反过来，(a) 红就别去长按了：一定是空白卡。

先红后绿（2026-10-12 本机实跑；探针生成器、跑法与每例原始输出在
`docs/validation/release-followup-2026-10-11/notification-link-fix/` 的 `harness/make_probes.py`、
`harness/gate_selftest.sh`、`logs/gate-selftest/`。下面每个退出码都是实跑出来的，⛔ 不是推断）：
  (a) 静态 —— 补丁后的 pbxproj **exit 0**；`git show 9b713e9c:finance.xcodeproj/project.pbxproj` **exit 1**
      （「Frameworks 构建阶段里没有」，现在链的是：空）。另四份变体各 **exit 1**、各红在自己那一句：
      ① 两条 PBXBuildFile 挂进了 **App** 的 Frameworks 阶段、扩展那份是空的；
      ② UNUI 的文件引用换成某台机器 SDK 里的绝对路径（「引用方式不对」）；
      ③ 9b713e9c + 扩展两个配置里写 `OTHER_LDFLAGS = -framework UserNotificationsUI`、阶段仍空（⛔ 刻意判红）；
      ④ target 改名（Gate：「target 有 0 个」）。
  (b) 动态 —— **判红**：1.0(6) Archive 里的扩展（finance-backups 10-03 那份，只读解出；22 条加载命令、
      含 UserNotifications 的 0 条；给 .appex 与给 .xcarchive 同一结论），以及 9b713e9c 的
      Debug-iphoneos（读 .debug.dylib）/ Release-iphoneos 全新构建。**判绿**：补丁后的 Debug 模拟器、
      Release 真机（开发签名）两个 .app，补丁后 Debug-iphoneos / Release-iphoneos 两个全新构建的 .appex，
      另有单独跑的 Release 模拟器 .app —— 每份都恰好 2 条（UserNotifications + UserNotificationsUI）。
      给好的二进制 + 旧 pbxproj 仍 **exit 1**：两段各判各的，⛔ 不互相抵消。
  用法错（`--pbxproj` 不带路径 / 不存在的 .app / 不认识的参数）一律 **exit 2**；`--pbxproj` 指向读不了的文件走 `Gate`（结构性失败，**exit 1**，2026-10-12 实跑 `--pbxproj /nonexistent/project.pbxproj` 核过）；从 `/` 跑与从仓根跑同一结论。

用法（默认根由 `__file__` 定，与 cwd 无关）：
    python3 scripts/check-notification-extension-link.py                  # (a)，0 = 绿
    python3 scripts/check-notification-extension-link.py <.app|.appex|.xcarchive>   # (a) + (b)
    python3 scripts/check-notification-extension-link.py --pbxproj FILE   # (a) 对着别的 pbxproj（复跑旧 commit 用）
退出码：0 = 绿；1 = 红（含「工程结构认不出」）；2 = 用法错 / 路径不存在 / 没有 otool。
"""

from __future__ import annotations

import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PBX = ROOT / "finance.xcodeproj" / "project.pbxproj"

TARGET_NAME = "PayLogNotificationContent"
FRAMEWORK = "UserNotificationsUI.framework"
FRAMEWORK_PATH = "System/Library/Frameworks/UserNotificationsUI.framework"
LOAD_COMMAND = "/System/Library/Frameworks/UserNotificationsUI.framework/UserNotificationsUI"


class Gate(SystemExit):
    """结构性失败：脚本读不懂工程了，⛔ 不是「链接坏了」。照样判红（exit 1），⛔ 别让它静默放行。"""

    def __init__(self, msg: str) -> None:
        super().__init__(f"✗ {msg}")


# ── pbxproj 解析（与 `check-widget-membership.py` 同一套，刻意只认本工程这一种形状）──────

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
    # 单行对象（`{isa = PBXBuildFile; fileRef = …; }`）与多行对象都要认：键前是 `{`、空白或 `;`。
    m = re.search(rf"(?:^|[\s{{;]){key} = ([^;]+);", block)
    return _unquote(m.group(1)) if m else None


def listval(block: str, key: str) -> list[str]:
    m = re.search(rf"\n(\t+){key} = \((.*?)\n\1\);", block, re.S)
    if not m:
        return []
    return [v for v in (_unquote(line) for line in m.group(2).splitlines()) if v]


def uuid_of(ref: str) -> str | None:
    m = re.match(r"([0-9A-Fa-f]{24})", ref)
    return m.group(1) if m else None


# ── (a) 静态 ────────────────────────────────────────────────────────────

def static_check(pbx: Path) -> tuple[list[str], list[str]]:
    """返回 (problems, 链接清单)。problems 为空 = 绿。"""
    try:
        text = pbx.read_text(encoding="utf-8")
    except OSError as e:
        raise Gate(f"读不了 pbxproj `{pbx}`：{e}")

    targets = parse_section(text, "PBXNativeTarget")
    hit = [b for b in targets.values() if scalar(b, "name") == TARGET_NAME]
    if len(hit) != 1:
        raise Gate(f"pbxproj 里 `{TARGET_NAME}` target 有 {len(hit)} 个（应当恰好 1 个）—— 先更新本脚本")
    target = hit[0]

    phases = parse_section(text, "PBXFrameworksBuildPhase")
    mine = [u for u in (uuid_of(r) for r in listval(target, "buildPhases")) if u in phases]
    if len(mine) != 1:
        raise Gate(
            f"`{TARGET_NAME}` 的 Frameworks 构建阶段有 {len(mine)} 个（应当恰好 1 个）—— "
            f"工程结构变了，先更新本脚本"
        )
    phase = phases[mine[0]]

    build_files = parse_section(text, "PBXBuildFile")
    file_refs = parse_section(text, "PBXFileReference")

    linked: list[str] = []
    hits: list[str] = []
    problems: list[str] = []
    for ref in listval(phase, "files"):
        bf = uuid_of(ref)
        if bf is None or bf not in build_files:
            problems.append(f"Frameworks 阶段点名了 `{ref}`，PBXBuildFile 段里没有这个对象 —— pbxproj 坏了")
            continue
        fr = uuid_of(scalar(build_files[bf], "fileRef") or "")
        if fr is None or fr not in file_refs:
            problems.append(f"PBXBuildFile {bf} 的 fileRef 在 PBXFileReference 段里找不到 —— pbxproj 坏了")
            continue
        path = scalar(file_refs[fr], "path") or ""
        tree = scalar(file_refs[fr], "sourceTree") or ""
        linked.append(f"{path}（sourceTree = {tree}）")
        if Path(path).name == FRAMEWORK:
            if path == FRAMEWORK_PATH and tree == "SDKROOT":
                hits.append(path)
            else:
                problems.append(
                    f"`{FRAMEWORK}` 在 Frameworks 阶段里，但引用方式不对：path = `{path}`、"
                    f"sourceTree = `{tree}`（应当是 `{FRAMEWORK_PATH}` + `SDKROOT`，"
                    f"指向本机某个 SDK 的绝对路径换台机器就断）"
                )

    if scalar(phase, "runOnlyForDeploymentPostprocessing") not in ("0", None):
        problems.append(
            "Frameworks 阶段被设成 `runOnlyForDeploymentPostprocessing = 1` —— "
            "那样 Debug / 模拟器构建不跑这一步，链接照样是空的"
        )
    if not hits and not any(FRAMEWORK in p for p in problems):
        problems.append(
            f"`{TARGET_NAME}` 的 Frameworks 构建阶段里没有 `{FRAMEWORK}` —— "
            f"扩展进程里没有 `_UNNotificationContentExtensionVendorContext`，"
            f"ExtensionFoundation 断言失败、SIGTRAP，长按通知只剩一块空白卡。"
            f"修法：Xcode → target `{TARGET_NAME}` → Build Phases → Link Binary With Libraries → "
            f"+ `{FRAMEWORK}`（⛔ 别拿 OTHER_LDFLAGS 代替，见模块头注）"
        )
    return problems, linked


# ── (b) 动态 ────────────────────────────────────────────────────────────

def find_appex(p: Path) -> Path:
    if p.suffix == ".appex":
        return p
    if p.suffix == ".app":
        return p / "PlugIns" / f"{TARGET_NAME}.appex"
    if p.suffix == ".xcarchive":
        apps = sorted((p / "Products" / "Applications").glob("*.app"))
        if len(apps) != 1:
            print(f"✗ `{p}` 里 Products/Applications 下的 .app 有 {len(apps)} 个（应当恰好 1 个）", file=sys.stderr)
            raise SystemExit(2)
        return apps[0] / "PlugIns" / f"{TARGET_NAME}.appex"
    print(f"✗ 认不出 `{p}`：只收 .app / .appex / .xcarchive", file=sys.stderr)
    raise SystemExit(2)


def otool_arches(binary: Path) -> dict[str, list[str]]:
    """`otool -L` → {架构: [加载的 dylib 路径…]}；瘦二进制的架构记成 `(single)`。"""
    try:
        r = subprocess.run(["otool", "-L", str(binary)], capture_output=True, text=True)
    except FileNotFoundError:
        print("✗ 找不到 `otool` —— 这台机器没装 Xcode 命令行工具", file=sys.stderr)
        raise SystemExit(2)
    if r.returncode != 0:
        print(f"✗ `otool -L {binary}` exit {r.returncode}：{r.stderr.strip()}", file=sys.stderr)
        raise SystemExit(2)
    arches: dict[str, list[str]] = {}
    cur = None
    for line in r.stdout.splitlines():
        if not line.startswith(("\t", " ")):
            m = re.search(r"\(architecture (\S+)\):$", line)
            cur = m.group(1) if m else "(single)"
            arches.setdefault(cur, [])
        elif cur is not None and line.strip():
            arches[cur].append(line.strip().split(" (compatibility")[0])
    if not arches:
        print(f"✗ `otool -L {binary}` 一行加载命令都没读到 —— 这不是 Mach-O？", file=sys.stderr)
        raise SystemExit(2)
    return arches


def dynamic_check(target: Path) -> tuple[list[str], list[str]]:
    appex = find_appex(target)
    if not appex.is_dir():
        print(f"✗ 找不到扩展包 `{appex}`", file=sys.stderr)
        raise SystemExit(2)
    exe = TARGET_NAME
    info = appex / "Info.plist"
    if info.exists():
        with info.open("rb") as fh:
            exe = plistlib.load(fh).get("CFBundleExecutable", TARGET_NAME)
    debug_dylib = appex / f"{exe}.debug.dylib"
    binary = debug_dylib if debug_dylib.exists() else appex / exe
    if not binary.exists():
        print(f"✗ 扩展包里没有可执行文件 `{binary.name}`", file=sys.stderr)
        raise SystemExit(2)
    notes = [f"读的是 `{binary}`" + ("（Debug：代码在 .debug.dylib 里）" if binary == debug_dylib else "")]
    problems: list[str] = []
    for arch, libs in otool_arches(binary).items():
        found = [l for l in libs if l == LOAD_COMMAND]
        un = [l for l in libs if "UserNotifications" in l]
        notes.append(f"{arch}: {len(libs)} 条加载命令，含 UserNotifications 的 {len(un)} 条" +
                     "".join(f"\n        {l}" for l in un))
        if not found:
            problems.append(
                f"{binary.name}（{arch}）没有 `{LOAD_COMMAND}` 这条加载命令 —— "
                f"这个二进制装上去，长按通知就是空白卡（扩展进程 SIGTRAP）"
            )
    return problems, notes


def main() -> int:
    args = sys.argv[1:]
    pbx = PBX
    if "--pbxproj" in args:
        i = args.index("--pbxproj")
        if i + 1 >= len(args):
            print("✗ `--pbxproj` 后面要跟一个文件路径", file=sys.stderr)
            return 2
        pbx = Path(args[i + 1]).resolve()
        del args[i : i + 2]
    if len(args) > 1 or any(a.startswith("-") for a in args):
        usage = (__doc__ or "").find("用法（")
        print((__doc__ or "")[usage:] if usage >= 0 else "用法见模块头注", file=sys.stderr)
        return 2

    red = False
    problems, linked = static_check(pbx)
    if problems:
        red = True
        print(f"✗ (a) 静态：`{TARGET_NAME}` 的 Frameworks 构建阶段不合格（{pbx}）")
        for p in problems:
            print(f"    · {p}")
        print(f"    现在链的是：{linked if linked else '（空）'}")
    else:
        print(f"✓ (a) 静态：`{TARGET_NAME}` 的 Frameworks 构建阶段含 `{FRAMEWORK}`（{pbx}）")
        for l in linked:
            print(f"    · {l}")

    if args:
        problems, notes = dynamic_check(Path(args[0]).resolve())
        if problems:
            red = True
            print("✗ (b) 动态：扩展二进制缺 UserNotificationsUI 加载命令")
            for p in problems:
                print(f"    · {p}")
        else:
            print("✓ (b) 动态：扩展二进制含 UserNotificationsUI 加载命令（逐架构）")
        for n in notes:
            print(f"    {n}")

    if red:
        print("\n  ⚠️ 这道门红 = 长按通知必是空白卡；修法见上，⛔ 别靠「编译过了」放行。")
        return 1
    print("  ⚠️ 绿只证明「链上了」，⛔ 不证明「卡片渲染对了」—— 渲染要长按实看。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
