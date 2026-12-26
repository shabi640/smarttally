#!/usr/bin/env python3
"""UI 测试种子名契约 —— `-uiTestSeedLedger <名字>` 两侧（App 常量 × 派发臂 × 测试侧副本）的静态读者。

为什么需要这个脚本（PROJECT.md 陈账 E / 台账 U43，2026-10-13 落地）：
  UI 测试靠启动参数 `-uiTestSeedLedger <名字>` 让 App 播一本固定形状的账本
  （`finance/financeApp.swift` 的 `UITestLaunchHooks.applySeed`）。种子名是**跨 target 的字面串**：
  XCUITest runner 取不到 App 侧的常量，只能在 `financeUITests/` 里各抄一份副本。
  失效模式是「App 改了常量、测试侧副本没跟上（或反过来）」：
    · 运行期护栏（`applySeed` 末尾那道 `guard` + `assertionFailure`）只在**真跑到那条 UI 测试**时才炸，
      而全量 UI 门一趟要几十分钟、平时没人跑；
    · 副本数与行号写在注释里（「两份副本」「`grep` 今天回 4 行」），没有机器读者 ⇒ 注释先漂
      （2026-10-11 核实：`spendingBasisSeed` 碑说「一份副本都没有」，测试侧早已在用）。
  这道机检把那份契约搬到秒级：只读源码、不构建、不起模拟器。

判据（每条都配自检正负对照，见 `selftest()`；每次运行都先跑自检）：
  A1  App 侧常量 × 派发臂一一对上：
      · 种子名的四种写法 —— `static let *Seed = "…"`、`static let *Seeds = ["…", …]`、
        `static let *Seeds: [String: …] = ["…": …]` 的键、`applySeed` 里没有常量的**字面串臂**；
      · 派发臂 = `applySeed` 函数体**顶层**、`assertionFailure` 之前的 `if` / `guard` 条件里的
        `name == "<字面串>"`、`name == <常量>`、`<常量>.contains(name)`、`let … = <常量>[name]`，
        `||` 连起来的每一段各算一支（末尾那道 `guard name == A || name == B` 就是两支）；
        嵌套在臂里的比较（`let chosen = name == "draftCategory-selected"`）不算派发臂；
      · 每个常量都要有臂；每支臂引用的要么是字面串、要么是已声明的种子常量；
        顶层条件提到 `name` 却认不出形状 ⇒ 红（新写法不许悄悄放行）；
      · `applySeed` 里那句运行期 `assertionFailure` 必须还在（它是认不出的名字唯一的兜底）。
  A2  测试侧解析出来的每个种子名都在 App 名字集合里 —— 主判据；红时报 `文件:行`。
  A3  每一处 `"-uiTestSeedLedger"` 后面的实参都要解析得了；解析不了 ⇒ 红。认的写法（2026-10-13 在 2f05dfef 上
      `--census` 实数：字面串 9 / 同文件常量 9 / 函数形参 6 / 三元 1 / 数组下标 1，共 26 处）：
      · 裸字面串；
      · 同文件的 `let` 字符串常量或字面串数组；
      · 由上面两种组成的三元（`runtimeProbe ? "gateRuntime" : seedName`）；
      · 同文件数组的下标（`seeds[index]`，取整个数组）；
      · 函数形参：到同文件找该函数所有带标签的调用点（`launch(seed: …)`），
        实参可以是字面串 / 三元 / 同文件常量，`nil` 跳过；
        形参的**非 nil 默认值**也当一个实参解析（省略实参的调用点传进旗的就是它；2026-10-14 N-C5 起 ——
        改前只看带标签的调用点，`launch(seed: String = "漂了的名字")` 配一处 `launch()` 会假绿），
        默认值解析不了（跨文件常量、函数调用……）⇒ 红；默认 nil 的省略照旧跳过；
        既没有带标签的调用点也没有非 nil 默认值、或形参标签是 `_` ⇒ 认不出 ⇒ 红。
      ⛔ `var`、拼接、插值、闭包参数、循环变量一律算认不出（宁可红）。
  A4  零扫描闸：App 名字、派发臂、扫到的测试文件、`"-uiTestSeedLedger"` 引用处，任一为 0 ⇒ 红
      （同 U39：一道什么都没扫到的门不许报绿）。
  A5  旗本身：`UITestLaunchHooks.seedLedgerFlag` 的值 = 测试侧与 `finance/Services/ReviewPromptStore.swift`
      用的字面旗；ReviewPromptStore 里至少一处（评分弹窗靠它在 UI 测试里闭嘴）；
      任何文件里与它编辑距离 1–2 或以 `-uiTestSeed` 打头却不相等的字面串 ⇒ 红（拼错的旗 = 种子静默不播）。

扫描范围：`finance/financeApp.swift`（App 侧）、`finance/Services/ReviewPromptStore.swift`（A5）、
  `financeUITests/**/*.swift`（同步组就是整个文件夹）与 `scripts/shots/*.swift`（截图台把它拷进 financeUITests 跑）。
  ⛔ 不扫 `docs/**`（历史记录里的旧名字不是契约）。注释先剥掉（含嵌套块注释），字符串原样保留。

用法：
  python3 scripts/check-uitest-seeds.py              # 自检 + 全仓判定，红 ⇒ exit 1
  python3 scripts/check-uitest-seeds.py --census     # 另外列出每个名字的全部持有者（文件:行）
  python3 scripts/check-uitest-seeds.py --root <树>  # 换一棵树（git archive 出来的隔离树做反例用）
  `--census` 里「App 有、测试没用」的名字只报告、不判红（`perf1000` 等手工验收用的种子）。

兼容 /usr/bin/python3 3.9（不用 match、不用 `X | Y` 类型）。
"""

import re
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

FLAG_LITERAL_DEFAULT = "-uiTestSeedLedger"

# ---------------------------------------------------------------------------
# Swift 词法：剥注释（保留字符串）+ 只剩代码骨架（字符串内容也抹掉）
# ---------------------------------------------------------------------------


_CODE_SPECIAL = re.compile(r'//|/\*|#*"|[()]')
_BLOCK_EDGE = re.compile(r'/\*|\*/')
_STR_SPECIAL = re.compile(r'[\\"]')
_NOT_NEWLINE = re.compile(r'[^\n]')


def mask_swift(src: str) -> Tuple[str, str]:
    """返回 (nocomment, skeleton)，两串与原文等长、换行位置不变。

    nocomment：注释换成空格，字符串原样；
    skeleton ：注释与字符串**内容**都换成空格（顶层字符串的定界引号保留），给括号配对和找关键字用。
    认得：`//`、嵌套 `/* */`、`"…"`、`\"""…\"""`、原始串 `#"…"#`、插值 `\\( … )`（里面可以再套字符串）。
    ⚡ 按「下一个特殊字符」跳读、整段替换（2026-10-13：逐字符版在主 App 8.8 MB 源码上一趟要几秒，
       `check-privacy-manifest.py --self-test` 要跑十几趟；跳读版与逐字符版在全仓 .swift 上逐字节相同，
       对拍记录在 docs/validation/release-followup-2026-10-11/checks-and-tests/b058-uitest-seeds/）。
    """
    n = len(src)
    nc = list(src)
    sk = list(src)

    def blank(a: int, b: int, both: bool) -> None:
        if a >= b:
            return
        seg = _NOT_NEWLINE.sub(" ", src[a:b])
        sk[a:b] = seg
        if both:
            nc[a:b] = seg

    # 栈元素：("code", 插值括号深度或 None) / ("str", 井号数, 是否多行)
    stack: List[tuple] = [("code", None)]
    interp = 0  # 栈里有几层「插值里的代码」；>0 时一切在骨架里都算字符串内容

    i = 0
    while i < n:
        top = stack[-1]
        if top[0] == "code":
            m = _CODE_SPECIAL.search(src, i)
            if not m:
                if interp:
                    blank(i, n, False)
                break
            j = m.start()
            if interp:
                blank(i, j, False)
            tok = m.group(0)
            if tok == "//":
                e = src.find("\n", j)
                e = n if e < 0 else e
                blank(j, e, True)
                i = e
                continue
            if tok == "/*":
                depth = 0
                k = j
                while True:
                    em = _BLOCK_EDGE.search(src, k)
                    if not em:
                        k = n
                        break
                    depth += 1 if em.group(0) == "/*" else -1
                    k = em.end()
                    if depth == 0:
                        break
                blank(j, k, True)
                i = k
                continue
            if tok.endswith('"'):
                hashes = len(tok) - 1
                multiline = src.startswith('"""', j + hashes)
                width = hashes + (3 if multiline else 1)
                if interp:  # 插值里再套的字符串：定界符在骨架里也抹掉
                    blank(j, j + width, False)
                stack.append(("str", hashes, multiline))
                i = j + width
                continue
            # 圆括号：只在插值里有意义
            if top[1] is not None:
                if tok == "(":
                    stack[-1] = ("code", top[1] + 1)
                elif top[1] == 0:
                    stack.pop()  # 回到字符串
                    interp -= 1
                    blank(j, j + 1, False)
                    i = j + 1
                    continue
                else:
                    stack[-1] = ("code", top[1] - 1)
                blank(j, j + 1, False)
            i = j + 1
            continue
        # 字符串里
        _, hashes, multiline = top
        close = ('"""' if multiline else '"') + "#" * hashes
        esc = "\\" + "#" * hashes
        m = _STR_SPECIAL.search(src, i)
        if not m:
            blank(i, n, False)
            break
        j = m.start()
        blank(i, j, False)
        if src.startswith(esc, j):
            k = j + len(esc)
            if k < n and src[k] == "(":
                blank(j, k + 1, False)
                stack.append(("code", 0))
                interp += 1
                i = k + 1
                continue
            blank(j, min(k + 1, n), False)
            i = k + 1
            continue
        if src.startswith(close, j):
            stack.pop()
            if interp:
                blank(j, j + len(close), False)
            i = j + len(close)
            continue
        blank(j, j + 1, False)
        i = j + 1
    return "".join(nc), "".join(sk)


def line_of(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def match_close(skel: str, open_at: int) -> int:
    """`skel[open_at]` 是 `(` `[` `{` 之一，返回配对的闭括号下标；配不上返回 -1。"""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = []
    i = open_at
    while i < len(skel):
        c = skel[i]
        if c in pairs:
            stack.append(pairs[c])
        elif c in ")]}":
            if not stack or stack[-1] != c:
                return -1
            stack.pop()
            if not stack:
                return i
        i += 1
    return -1


def split_top(skel: str, nc: str, start: int, end: int, sep: str = ",") -> List[Tuple[int, int]]:
    """在 [start, end) 里按顶层分隔符切段，返回 (段起, 段止) 列表（去掉首尾空白）。"""
    parts = []
    depth = 0
    seg = start
    i = start
    while i < end:
        c = skel[i]
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c == sep and depth == 0:
            parts.append((seg, i))
            seg = i + 1
        i += 1
    parts.append((seg, end))
    out = []
    for a, b in parts:
        while a < b and nc[a].isspace():
            a += 1
        while b > a and nc[b - 1].isspace():
            b -= 1
        if a < b:
            out.append((a, b))
    return out


STRING_LIT = re.compile(r'^"((?:[^"\\]|\\.)*)"$')


def plain_literal(text: str) -> Optional[str]:
    """一个**不带插值**的普通字面串 ⇒ 内容；否则 None（插值 / 原始串 / 多行串都算认不出）。"""
    m = STRING_LIT.match(text.strip())
    if not m or "\\(" in m.group(1):
        return None
    return m.group(1)


def string_array(nc: str, skel: str, open_at: int) -> Optional[List[str]]:
    """`[` 在 open_at 处的字面串数组 ⇒ 元素列表；有任何一项不是普通字面串 ⇒ None。"""
    close = match_close(skel, open_at)
    if close < 0:
        return None
    items = []
    for a, b in split_top(skel, nc, open_at + 1, close):
        lit = plain_literal(nc[a:b])
        if lit is None:
            return None
        items.append(lit)
    return items


def edit_distance(a: str, b: str) -> int:
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]


ANY_LITERAL = re.compile(r'"((?:[^"\\\n]|\\.)*)"')


def near_miss_literals(nc: str, skel: str, flag: str) -> List[Tuple[int, str]]:
    """文件里看着像种子旗却不相等的字面串（拼错的旗）。返回 (行, 字面串)。"""
    out = []
    for m in ANY_LITERAL.finditer(nc):
        if skel[m.start()] != '"' or skel[m.end() - 1] != '"':
            continue
        val = m.group(1)
        if val == flag:
            continue
        if val.startswith("-uiTestSeed") or (0 < edit_distance(val, flag) <= 2):
            out.append((line_of(nc, m.start()), val))
    return out


# ---------------------------------------------------------------------------
# App 侧
# ---------------------------------------------------------------------------


class AppSide:
    def __init__(self) -> None:
        self.flag: Optional[str] = None
        self.flag_line = 0
        # 常量名 -> (种类 single/array/dict, [名字], 行)
        self.constants: Dict[str, Tuple[str, List[str], int]] = {}
        # 字面串臂：名字 -> 行
        self.literal_arms: Dict[str, int] = {}
        # 引用常量的臂：常量名 -> [行]
        self.symbol_arms: Dict[str, List[int]] = {}
        self.arm_count = 0
        self.has_runtime_trap = False
        self.problems: List[str] = []

    def names(self) -> Dict[str, List[str]]:
        """名字 -> App 侧持有者描述列表（常量定义 / 字面串臂）。"""
        out: Dict[str, List[str]] = {}
        for const, (kind, values, line) in self.constants.items():
            for v in values:
                out.setdefault(v, []).append(f"{const}（{kind}）:{line}")
        for v, line in self.literal_arms.items():
            out.setdefault(v, []).append(f"applySeed 字面串臂:{line}")
        return out


SEED_SINGLE = re.compile(r'\bstatic\s+let\s+(\w+Seed)\s*(?::\s*String\s*)?=\s*"')
SEED_COLLECTION = re.compile(r'\bstatic\s+let\s+(\w+Seeds)\s*(:\s*\[[^=]*\])?\s*=\s*\[')
FLAG_DECL = re.compile(r'\bstatic\s+let\s+seedLedgerFlag\s*(?::\s*String\s*)?=\s*"((?:[^"\\]|\\.)*)"')
APPLY_SEED = re.compile(r'\bstatic\s+func\s+applySeed\s*\(\s*_\s+name\s*:\s*String\b')
ARM_PARTS = [
    ("literal", re.compile(r'^name\s*==\s*"((?:[^"\\]|\\.)*)"$')),
    ("literal", re.compile(r'^"((?:[^"\\]|\\.)*)"\s*==\s*name$')),
    ("symbol", re.compile(r'^name\s*==\s*([A-Za-z_]\w*)$')),
    ("symbol", re.compile(r'^([A-Za-z_]\w*)\s*==\s*name$')),
    ("symbol", re.compile(r'^([A-Za-z_]\w*)\.contains\(\s*name\s*\)$')),
    ("symbol", re.compile(r'^let\s+\w+\s*=\s*([A-Za-z_]\w*)\s*\[\s*name\s*\]$')),
]


def parse_app(src: str, path_label: str) -> AppSide:
    app = AppSide()
    nc, sk = mask_swift(src)
    m = re.search(r'\benum\s+UITestLaunchHooks\b[^{]*\{', sk)
    if not m:
        app.problems.append(f"A1 {path_label}：找不到 `enum UITestLaunchHooks`")
        return app
    body_open = m.end() - 1
    body_close = match_close(sk, body_open)
    if body_close < 0:
        app.problems.append(f"A1 {path_label}：`enum UITestLaunchHooks` 的花括号配不上")
        return app
    enum_nc = nc[: body_close]

    fm = FLAG_DECL.search(enum_nc, body_open)
    if fm:
        app.flag = fm.group(1)
        app.flag_line = line_of(nc, fm.start())
    else:
        app.problems.append(f"A5 {path_label}：找不到 `static let seedLedgerFlag = \"…\"`")

    for sm in SEED_SINGLE.finditer(enum_nc, body_open):
        q = sm.end() - 1
        end = sk.find('"', q + 1)  # 骨架里字符串内容已抹掉 ⇒ 下一个引号就是闭定界符
        lit = plain_literal(nc[q:end + 1]) if end > 0 else None
        line = line_of(nc, sm.start())
        if lit is None:
            app.problems.append(f"A1 {path_label}:{line}：`{sm.group(1)}` 的值不是普通字面串")
            continue
        app.constants[sm.group(1)] = ("single", [lit], line)

    for cm in SEED_COLLECTION.finditer(enum_nc, body_open):
        name = cm.group(1)
        line = line_of(nc, cm.start())
        open_at = cm.end() - 1
        close = match_close(sk, open_at)
        if close < 0:
            app.problems.append(f"A1 {path_label}:{line}：`{name}` 的方括号配不上")
            continue
        # 按内容判字典：任何一项里有顶层冒号（骨架里字符串内容已抹掉，串里的冒号不算）。
        spans = split_top(sk, nc, open_at + 1, close)
        is_dict = any(len(split_top(sk, nc, a, b, sep=":")) > 1 for a, b in spans)
        if is_dict:
            keys = []
            ok = True
            for a, b in spans:
                kv = split_top(sk, nc, a, b, sep=":")
                lit = plain_literal(nc[kv[0][0]:kv[0][1]]) if len(kv) == 2 else None
                if lit is None:
                    ok = False
                    break
                keys.append(lit)
            if not ok or not keys:
                app.problems.append(f"A1 {path_label}:{line}：`{name}` 的键不全是普通字面串")
                continue
            app.constants[name] = ("dict", keys, line)
        else:
            items = string_array(nc, sk, open_at)
            if not items:
                app.problems.append(f"A1 {path_label}:{line}：`{name}` 不是非空的字面串数组")
                continue
            app.constants[name] = ("array", items, line)

    am = APPLY_SEED.search(enum_nc, body_open)
    if not am:
        app.problems.append(f"A1 {path_label}：找不到 `static func applySeed(_ name: String, …)`")
        return app
    fopen = sk.find("{", am.end())
    fclose = match_close(sk, fopen) if fopen >= 0 else -1
    if fclose < 0:
        app.problems.append(f"A1 {path_label}：`applySeed` 的函数体配不上")
        return app
    trap = re.search(r'\bassertionFailure\s*\(', sk[fopen:fclose])
    app.has_runtime_trap = trap is not None
    trap_at = fopen + trap.start() if trap else fclose
    if not trap:
        app.problems.append(f"A1 {path_label}：`applySeed` 里那句运行期 `assertionFailure` 不见了"
                            "（认不出的种子名会静默 no-op ⇒ 副本过期假绿）")

    # 顶层 if / guard（相对函数体深度 0）
    depth = 0
    i = fopen + 1
    while i < trap_at:
        c = sk[i]
        if c in "([{":
            depth += 1
            i += 1
            continue
        if c in ")]}":
            depth -= 1
            i += 1
            continue
        if depth == 0:
            km = re.match(r'(if|guard|switch)\b', sk[i:i + 8])
            if km and (i == 0 or not (sk[i - 1].isalnum() or sk[i - 1] == "_")):
                kw = km.group(1)
                cond_start = i + len(kw)
                # 条件到「圆括号深度 0 的第一个 {」为止（guard 还要去掉末尾的 else）
                j = cond_start
                pd = 0
                while j < fclose:
                    cj = sk[j]
                    if cj in "([":
                        pd += 1
                    elif cj in ")]":
                        pd -= 1
                    elif cj == "{" and pd == 0:
                        break
                    j += 1
                cond = nc[cond_start:j].strip()
                if kw == "guard":
                    cond = re.sub(r'\belse\s*$', "", cond).strip()
                line = line_of(nc, i)
                if kw == "switch":
                    if re.match(r'^name\b', cond):
                        app.problems.append(f"A1 {path_label}:{line}：`switch name` 派发这种写法本脚本还不认 —— 先扩判据再改写法")
                    i = j
                    continue
                if re.search(r'\bname\b', cond):
                    for a, b in split_top(sk, nc, cond_start, cond_start + len(nc[cond_start:j].rstrip()), sep="|"):
                        part = nc[a:b].strip().strip("|").strip()
                        if kw == "guard":
                            part = re.sub(r'\belse\s*$', "", part).strip()
                        if not part:
                            continue
                        hit = None
                        for kind, rx in ARM_PARTS:
                            pm = rx.match(part)
                            if pm:
                                hit = (kind, pm.group(1))
                                break
                        if hit is None:
                            app.problems.append(f"A1 {path_label}:{line}：认不出的派发臂条件 `{part}`"
                                                "（新写法不许悄悄放行 —— 先扩判据）")
                            continue
                        app.arm_count += 1
                        if hit[0] == "literal":
                            app.literal_arms[hit[1]] = line
                        else:
                            app.symbol_arms.setdefault(hit[1], []).append(line)
                i = j
                continue
        i += 1

    for sym, lines in sorted(app.symbol_arms.items()):
        if sym not in app.constants:
            app.problems.append(f"A1 {path_label}:{lines[0]}：派发臂引用了 `{sym}`，它不是已声明的种子常量")
    for const, (kind, _vals, line) in sorted(app.constants.items()):
        if const not in app.symbol_arms:
            app.problems.append(f"A1 {path_label}:{line}：种子常量 `{const}` 在 `applySeed` 里没有派发臂"
                                "（播种会落进 assertionFailure）")
    return app


# ---------------------------------------------------------------------------
# 测试侧
# ---------------------------------------------------------------------------


class Ref:
    """一处 `"-uiTestSeedLedger", <实参>`：旗所在行 + 解析出的 [(种子名, 字面串所在行)] + 写法。"""

    def __init__(self, path: str, line: int, names: List[Tuple[str, int]], form: str) -> None:
        self.path = path
        self.line = line
        self.names = names
        self.form = form


LET_STRING = re.compile(r'\blet\s+(\w+)\s*(?::\s*String\s*)?=\s*"')
LET_ARRAY = re.compile(r'\blet\s+(\w+)\s*(?::\s*\[\s*String\s*\]\s*)?=\s*\[')
FUNC_DECL = re.compile(r'\bfunc\s+(\w+)\s*(?:<[^>]*>)?\s*\(')


class TestFile:
    """一个测试侧文件。解析结果里每个种子名都带着「字面串本身所在的行」，红时报得出该改哪一行。"""

    def __init__(self, label: str, src: str) -> None:
        self.label = label
        self.nc, self.sk = mask_swift(src)
        # 名字 -> [(种类 const/array, [(种子名, 字面串所在行)])]
        self.lets: Dict[str, List[Tuple[str, List[Tuple[str, int]]]]] = {}
        for m in LET_STRING.finditer(self.nc):
            if self.sk[m.end() - 1] != '"':
                continue
            end = self.sk.find('"', m.end())
            lit = plain_literal(self.nc[m.end() - 1:end + 1]) if end > 0 else None
            if lit is not None:
                self.lets.setdefault(m.group(1), []).append(
                    ("const", [(lit, line_of(self.nc, m.end() - 1))]))
        for m in LET_ARRAY.finditer(self.nc):
            if self.sk[m.end() - 1] != "[":
                continue
            close = match_close(self.sk, m.end() - 1)
            if close < 0:
                continue
            items = []
            for a, b in split_top(self.sk, self.nc, m.end(), close):
                lit = plain_literal(self.nc[a:b])
                if lit is None:
                    items = []
                    break
                items.append((lit, line_of(self.nc, a)))
            if items:
                self.lets.setdefault(m.group(1), []).append(("array", items))
        # 函数：名字、形参（内部名 -> 外部标签）、形参默认值区间（内部名 -> (起, 止)）、函数体区间
        self.funcs = []
        for m in FUNC_DECL.finditer(self.sk):
            popen = m.end() - 1
            pclose = match_close(self.sk, popen)
            if pclose < 0:
                continue
            params: Dict[str, str] = {}
            defaults: Dict[str, Tuple[int, int]] = {}
            for a, b in split_top(self.sk, self.nc, popen + 1, pclose):
                head = self.nc[a:b].split(":", 1)[0].split()
                if len(head) == 1:
                    inner = head[0]
                    params[inner] = head[0]
                elif len(head) >= 2:
                    inner = head[-1]
                    params[inner] = head[-2]
                else:
                    continue
                colon = self.sk.find(":", a, b)
                eq = self._top_default_eq(colon + 1, b) if colon >= 0 else -1
                if eq >= 0:
                    defaults[inner] = (eq + 1, b)
            bopen = self.sk.find("{", pclose)
            bclose = match_close(self.sk, bopen) if bopen >= 0 else -1
            if bclose < 0:
                continue
            self.funcs.append((m.group(1), params, bopen, bclose, popen, defaults))
        self.decl_parens = {f[4] for f in self.funcs}

    # 表达式 → ([(种子名, 字面串所在行)], 写法) 或 (None, 原因)
    def resolve_expr(self, a: int, b: int, depth: int = 0) -> Tuple[Optional[List[Tuple[str, int]]], str]:
        text = self.nc[a:b].strip()
        if depth > 6:
            return None, "嵌套过深"
        lit = plain_literal(text)
        if lit is not None:
            lead = len(self.nc[a:b]) - len(self.nc[a:b].lstrip())
            return [(lit, line_of(self.nc, a + lead))], "字面串"
        # 三元：顶层 ? 与 :
        q = self._top_char(a, b, "?")
        if q >= 0:
            colon = self._top_char(q + 1, b, ":")
            if colon < 0:
                return None, f"认不出的三元 `{text}`"
            left, lf = self.resolve_expr(q + 1, colon, depth + 1)
            right, rf = self.resolve_expr(colon + 1, b, depth + 1)
            if left is None:
                return None, lf
            if right is None:
                return None, rf
            return left + right, "三元"
        m = re.match(r'^([A-Za-z_]\w*)\s*\[[^\]]*\]$', text)
        if m:
            vals = [v for kind, v in self.lets.get(m.group(1), []) if kind == "array"]
            if not vals:
                return None, f"`{m.group(1)}[…]` 下标的数组不是同文件字面串数组"
            return [x for v in vals for x in v], "同文件数组下标"
        m = re.match(r'^([A-Za-z_]\w*)$', text)
        if m:
            ident = m.group(1)
            if ident == "nil":
                return [], "nil"
            # 所在函数的同名形参优先（它遮住同文件的同名常量）。
            if any(f[2] < a < f[3] and ident in f[1] for f in self.funcs):
                return self._resolve_param(ident, a)
            consts = self.lets.get(ident, [])
            if consts:
                kinds = {k for k, _ in consts}
                if kinds == {"const"}:
                    return [x for _, v in consts for x in v], "同文件常量"
                return None, f"`{ident}` 在本文件同时/只是数组，不能当单个种子名"
            return self._resolve_param(ident, a)
        return None, f"认不出的实参 `{text}`"

    def _top_default_eq(self, a: int, b: int) -> int:
        """形参段 `label name: Type = 默认值` 里那个顶层 `=`（不是 `==` / `!=` / `<=` / `>=` 的一半）；没有回 -1。"""
        depth = 0
        for i in range(a, b):
            c = self.sk[i]
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif c == "=" and depth == 0:
                prev = self.sk[i - 1] if i > 0 else ""
                nxt = self.sk[i + 1] if i + 1 < len(self.sk) else ""
                if prev in "=!<>" or nxt == "=":
                    continue
                return i
        return -1

    def _top_char(self, a: int, b: int, ch: str) -> int:
        depth = 0
        for i in range(a, b):
            c = self.sk[i]
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif c == ch and depth == 0:
                if ch == "?" and i + 1 < b and self.sk[i + 1] in "?.":
                    continue  # `??` / `?.` 不是三元
                return i
        return -1

    def _resolve_param(self, ident: str, at: int) -> Tuple[Optional[List[Tuple[str, int]]], str]:
        enclosing = [f for f in self.funcs if f[2] < at < f[3] and ident in f[1]]
        if not enclosing:
            return None, f"`{ident}` 既不是同文件 `let` 常量也不是所在函数的形参"
        fname, params, _bo, _bc, _paren, fdefaults = max(enclosing, key=lambda f: f[2])
        label = params[ident]
        if label == "_":
            return None, f"`{fname}` 的形参 `{ident}` 没有标签（`_`），调用点认不出"
        names: List[Tuple[str, int]] = []
        sites = 0
        for cm in re.finditer(r'\b' + re.escape(fname) + r'\s*\(', self.sk):
            popen = cm.end() - 1
            if popen in self.decl_parens:
                continue  # 函数声明本身，不是调用点
            pclose = match_close(self.sk, popen)
            if pclose < 0:
                continue
            for a, b in split_top(self.sk, self.nc, popen + 1, pclose):
                lm = re.match(r'^' + re.escape(label) + r'\s*:', self.nc[a:b])
                if not lm:
                    continue
                sites += 1
                vals, why = self.resolve_expr(a + lm.end(), b, 1)
                if vals is None:
                    return None, f"`{fname}({label}: …)` 调用点 :{line_of(self.nc, a)} {why}"
                names.extend(vals)
        # ⭐ 非 nil 的默认值就是「省略实参的那些调用点」真正传进旗的值 —— 当一个实参解析（2026-10-14 N-C5：
        #    改前只看带标签的调用点，`launch(seed: String = "漂了的名字")` + `launch()` 会假绿）。
        #    ⛔ 不去数哪些调用点省略了它：默认值写在那里就是一个会流进旗的值，漂了就该红。
        #    解析不了（跨文件常量、函数调用……）⇒ 与实参同一条：认不出 ⇒ A3 红。
        used_default = False
        span = fdefaults.get(ident)
        if span is not None:
            dtext = self.nc[span[0]:span[1]].strip()
            if dtext != "nil":
                vals, why = self.resolve_expr(span[0], span[1], 1)
                if vals is None:
                    return None, f"`{fname}` 的形参 `{label}:` 的默认值 `{dtext}` 解析不了 —— {why}"
                names.extend(vals)
                used_default = True
        if sites == 0 and not used_default:
            return None, f"`{fname}` 在本文件找不到任何带 `{label}:` 的调用点"
        return names, f"形参 `{label}:`（{sites} 个调用点{' + 非 nil 默认值' if used_default else ''}）"

    def refs(self, flag: str) -> Tuple[List[Ref], List[str]]:
        out: List[Ref] = []
        bad: List[str] = []
        needle = '"' + flag + '"'
        start = 0
        while True:
            k = self.nc.find(needle, start)
            if k < 0:
                break
            start = k + len(needle)
            if self.sk[k] != '"' or self.sk[k + len(needle) - 1] != '"' or self.sk[k + 1:k + len(needle) - 1].strip():
                continue  # 别的字符串里的一段，不是独立字面串
            line = line_of(self.nc, k)
            j = start
            while j < len(self.sk) and self.sk[j].isspace():
                j += 1
            if j >= len(self.sk) or self.sk[j] != ",":
                bad.append(f"A3 {self.label}:{line}：`{needle}` 后面不是「, 实参」")
                out.append(Ref(self.label, line, [], "认不出"))
                continue
            a = j + 1
            depth = 0
            b = a
            while b < len(self.sk):
                c = self.sk[b]
                if c in "([{":
                    depth += 1
                elif c in ")]}":
                    if depth == 0:
                        break
                    depth -= 1
                elif c == "," and depth == 0:
                    break
                b += 1
            names, form = self.resolve_expr(a, b)
            if names is None:
                bad.append(f"A3 {self.label}:{line}：种子实参解析不了 —— {form}")
                out.append(Ref(self.label, line, [], "认不出"))
                continue
            out.append(Ref(self.label, line, names, form))
        return out, bad


# ---------------------------------------------------------------------------
# 判定
# ---------------------------------------------------------------------------


def analyze(app_src: Optional[str], app_label: str,
            review_src: Optional[str], review_label: str,
            tests: List[Tuple[str, str]]) -> Tuple[List[str], dict]:
    problems: List[str] = []
    census = {"names": {}, "arms": 0, "files": len(tests), "refs": 0, "ref_files": 0,
              "holders": {}, "forms": {}}
    if app_src is None:
        problems.append(f"A4 {app_label}：文件不存在")
        app = AppSide()
    else:
        app = parse_app(app_src, app_label)
        problems.extend(app.problems)
    flag = app.flag or FLAG_LITERAL_DEFAULT
    app_names = app.names()
    census["names"] = app_names
    census["arms"] = app.arm_count

    # A4 零扫描闸
    if not app_names:
        problems.append(f"A4 {app_label}：App 侧一个种子名都没扫到")
    if app.arm_count == 0:
        problems.append(f"A4 {app_label}：`applySeed` 里一支派发臂都没扫到")
    if not tests:
        problems.append("A4 测试侧一个 .swift 文件都没扫到（financeUITests/ + scripts/shots/）")

    # A5 ReviewPromptStore
    if review_src is None:
        problems.append(f"A5 {review_label}：文件不存在")
    else:
        rnc, rsk = mask_swift(review_src)
        if rnc.count('"' + flag + '"') == 0:
            problems.append(f"A5 {review_label}：没有一处字面旗 `\"{flag}\"`（评分弹窗在 UI 测试里不会闭嘴）")
        for line, val in near_miss_literals(rnc, rsk, flag):
            problems.append(f"A5 {review_label}:{line}：字面串 `\"{val}\"` 像种子旗却不等于 `\"{flag}\"`")

    holders: Dict[str, List[str]] = {}
    ref_total = 0
    ref_files = 0
    for label, src in tests:
        tf = TestFile(label, src)
        refs, bad = tf.refs(flag)
        problems.extend(bad)
        for line, val in near_miss_literals(tf.nc, tf.sk, flag):
            problems.append(f"A5 {label}:{line}：字面串 `\"{val}\"` 像种子旗却不等于 `\"{flag}\"`")
        if refs:
            ref_files += 1
        ref_total += len(refs)
        for r in refs:
            form = r.form.split("（")[0]
            census["forms"][form] = census["forms"].get(form, 0) + 1
            for nm, nm_line in r.names:
                via = "" if nm_line == r.line else f"，旗在 :{r.line}"
                entry = f"{r.path}:{nm_line}（{form}{via}）"
                if entry not in holders.setdefault(nm, []):
                    holders[nm].append(entry)
                if nm not in app_names:
                    problems.append(f"A2 {r.path}:{nm_line}：种子名 `{nm}` 不在 App 侧"
                                    f"（{app_label} 的 UITestLaunchHooks{via}）")
    if tests and ref_total == 0:
        problems.append(f"A4 测试侧一处 `\"{flag}\"` 都没扫到")
    census["refs"] = ref_total
    census["ref_files"] = ref_files
    census["holders"] = holders
    return problems, census


# ---------------------------------------------------------------------------
# 自检
# ---------------------------------------------------------------------------

APP_OK = '''
enum UITestLaunchHooks {
    static let seedLedgerFlag = "-uiTestSeedLedger"
    /// 注释里的 `static let ghostSeed = "ghost"` 不算
    static let pairSeeds = ["pair-a", "pair-b"]
    static let failSeeds: [String: Int] = [
        "fail-a": 1,
        "fail-b": 2
    ]
    static let crashSeed = "crash"
    static let soloSeed = "solo"
    static let gateSeed = "gate"
    static func applySeed(_ name: String, context: Int) {
        if name == "literal-only" { return }
        if pairSeeds.contains(name) {
            let chosen = name == "pair-b"   // 嵌套比较，不是臂
            if chosen { return }
            return
        }
        if name == gateSeed { applySeed(crashSeed, context: context); return }
        if let f = failSeeds[name] { _ = f; return }
        guard name == crashSeed || name == soloSeed else {
            assertionFailure("unknown \\(name)")
            return
        }
        let existing = name == soloSeed ? 1 : 2
        _ = existing
    }
}
'''
REVIEW_OK = 'guard !CommandLine.arguments.contains("-uiTestSeedLedger") else { return }'
TEST_OK = '''
final class T {
    private let seedName = "crash"
    private let seeds = ["fail-a", "fail-b"]
    // app.launchArguments = ["-uiTestSeedLedger", "comment-only"]  ← 注释，不算
    /* 块注释 /* 嵌套 */ "-uiTestSeedLedger", "nested-comment" */
    let url = "http://x"   // 字符串里的 // 不开注释
    func a() { _ = ["-uiTestSeedLedger", "literal-only"] }
    func b() { _ = ["-uiTestSeedLedger", seedName] }
    func c(i: Int) { _ = ["-uiTestSeedLedger", seeds[i]] }
    func d(flag: Bool) { _ = ["-uiTestSeedLedger", flag ? "gate" : seedName] }
    func launch(seed: String? = nil, other: Int = 0) {
        if let seed { _ = ["-uiTestSeedLedger", seed] }
    }
    func e() { launch(seed: "solo"); launch(seed: nil); launch(other: 1); launch(seed: true ? "pair-a" : "pair-b") }
    func verify(with s: String) { _ = ["-uiTestSeedLedger", s] }
    func f() { verify(with: seedName) }
}
'''


def selftest() -> List[str]:
    bad: List[str] = []

    def run(app=APP_OK, review=REVIEW_OK, tests=None):
        if tests is None:
            tests = [("T.swift", TEST_OK)]
        return analyze(app, "App.swift", review, "Review.swift", tests)

    def expect_green(label, **kw):
        probs, census = run(**kw)
        if probs:
            bad.append(f"[该绿却红] {label}：{probs}")
        return census

    def expect_red(label, tag, needle="", **kw):
        probs, _ = run(**kw)
        hit = [p for p in probs if p.startswith(tag) and needle in p]
        if not hit:
            bad.append(f"[该红却绿] {label}：期望 {tag} 含 {needle!r}，实际 {probs}")

    # 词法
    nc, sk = mask_swift('let a = "x // y" // tail\nlet b = "\\(f("q"))" /* c /* d */ e */ + 1')
    if "tail" in nc or " e " in nc.split("\n")[1] or '"x // y"' not in nc:
        bad.append(f"[词法] 剥注释出错：{nc!r}")
    if len(nc) != len(sk) or nc.count("\n") != 1:
        bad.append("[词法] 两串不等长或换行没保住")
    nc2, sk2 = mask_swift('let r = #"a"b"# ; let m = """\nx "y" \\(z)\n""" // c')
    if "// c" in nc2 or 'a"b' not in nc2:
        bad.append(f"[词法] 原始串 / 多行串出错：{nc2!r}")

    # 正对照：全绿，且计数正确
    census = expect_green("基准样本")
    names = set(census["names"])
    want = {"pair-a", "pair-b", "fail-a", "fail-b", "crash", "solo", "gate", "literal-only"}
    if names != want:
        bad.append(f"[计数] App 名字集合 {sorted(names)} ≠ {sorted(want)}（注释里的 ghost 不该进来）")
    if census["arms"] != 6:
        bad.append(f"[计数] 派发臂 {census['arms']} ≠ 6（嵌套的 `let chosen = name == …` 与 `let existing` 不算）")
    if census["refs"] != 6:
        bad.append(f"[计数] 引用处 {census['refs']} ≠ 6（注释里那两处不算）")
    holders = census["holders"]
    for nm in ["literal-only", "crash", "fail-a", "fail-b", "gate", "solo", "pair-a", "pair-b"]:
        if nm not in holders:
            bad.append(f"[解析] 测试侧没解析出 `{nm}`")
    if "comment-only" in holders or "nested-comment" in holders:
        bad.append("[解析] 注释里的种子名被算进来了")

    # A1：常量没臂 / 臂引用未知符号 / 只有嵌套比较不算臂 / 认不出的臂 / 护栏没了
    expect_red("常量没有派发臂", "A1", "`gateSeed`",
               app=APP_OK.replace("if name == gateSeed { applySeed(crashSeed, context: context); return }", ""))
    expect_red("臂引用未声明符号", "A1", "`mysterySeed`",
               app=APP_OK.replace("if name == gateSeed", "if name == mysterySeed"))
    expect_red("只在嵌套比较里出现的常量不算有臂", "A1", "`gateSeed`",
               app=APP_OK.replace("if name == gateSeed { applySeed(crashSeed, context: context); return }",
                                  "if name == \"x\" { let g = name == gateSeed; _ = g; return }"))
    expect_red("只在嵌套 if 里出现的常量不算有臂（臂只认函数体顶层）", "A1", "`gateSeed`",
               app=APP_OK.replace("if name == gateSeed { applySeed(crashSeed, context: context); return }",
                                  "if name == \"x\" {\n            if name == gateSeed { return }\n            return\n        }"))
    expect_red("认不出的臂形状", "A1", "认不出的派发臂",
               app=APP_OK.replace('if name == "literal-only"', 'if name.hasPrefix("lit")'))
    expect_red("运行期 assertionFailure 被删", "A1", "assertionFailure",
               app=APP_OK.replace('assertionFailure("unknown \\(name)")', "_ = 0"))
    expect_red("switch 派发不认", "A1", "switch",
               app=APP_OK.replace('if name == "literal-only" { return }',
                                  'switch name { case "literal-only": return\n default: break }'))

    # A2：测试侧名字不在 App 里
    lit_line = TEST_OK.split("\n").index('    func a() { _ = ["-uiTestSeedLedger", "literal-only"] }') + 1
    expect_red("裸字面串漂移（且报对行号）", "A2", f"T.swift:{lit_line}：种子名 `literal-onlyX`",
               tests=[("T.swift", TEST_OK.replace('"literal-only"]', '"literal-onlyX"]'))])
    expect_red("App 常量改值、测试副本没跟", "A2", "`crash`",
               app=APP_OK.replace('static let crashSeed = "crash"', 'static let crashSeed = "crash2"'))
    expect_red("数组下标里的一项漂移", "A2", "`fail-c`",
               tests=[("T.swift", TEST_OK.replace('"fail-b"]', '"fail-c"]'))])
    expect_red("形参调用点漂移", "A2", "`soloX`",
               tests=[("T.swift", TEST_OK.replace('launch(seed: "solo")', 'launch(seed: "soloX")'))])

    # A3：认不出的写法一律红
    expect_red("未定义的标识符", "A3", "mystery",
               tests=[("T.swift", TEST_OK + '\nfunc g() { _ = ["-uiTestSeedLedger", mystery] }\n')])
    expect_red("拼接", "A3", "认不出的实参",
               tests=[("T.swift", TEST_OK + '\nfunc g() { _ = ["-uiTestSeedLedger", "cr" + "ash"] }\n')])
    expect_red("插值", "A3", "",
               tests=[("T.swift", TEST_OK + '\nfunc g(x: Int) { _ = ["-uiTestSeedLedger", "crash\\(x)"] }\ng(x: 1)\n')])
    expect_red("var 不认", "A3", "",
               tests=[("T.swift", TEST_OK + '\nvar vSeed = "crash"\nfunc g() { _ = ["-uiTestSeedLedger", vSeed] }\n')])
    expect_red("形参无标签", "A3", "`_`",
               tests=[("T.swift", TEST_OK + '\nfunc h(_ s: String) { _ = ["-uiTestSeedLedger", s] }\nfunc k() { h("crash") }\n')])
    expect_red("形参没有任何带标签的调用点", "A3", "找不到任何带",
               tests=[("T.swift", TEST_OK + '\nfunc h2(seed2: String) { _ = ["-uiTestSeedLedger", seed2] }\n')])
    expect_red("旗后面不是逗号", "A3", "后面不是",
               tests=[("T.swift", TEST_OK + '\nlet f = ["-uiTestSeedLedger"]\n')])
    # 形参的非 nil 默认值当实参（2026-10-14 N-C5：改前这三例分别是 假绿 / 假绿 / 假红）
    expect_red("形参字面量默认值漂移（省略实参的那处调用用它）", "A2", "`driftedName`",
               tests=[("T.swift", TEST_OK + '\nfunc launchD(seed: String = "driftedName") { _ = ["-uiTestSeedLedger", seed] }'
                                            '\nfunc useD() { launchD(); launchD(seed: "crash") }\n')])
    expect_red("形参默认值解析不了（跨文件常量）", "A3", "的默认值 `Fixtures.seedName` 解析不了",
               tests=[("T.swift", TEST_OK + '\nfunc launchD(seed: String = Fixtures.seedName) { _ = ["-uiTestSeedLedger", seed] }'
                                            '\nfunc useD() { launchD(seed: "crash") }\n')])
    expect_green("形参字面量默认值合法、调用点全省略",
                 tests=[("T.swift", TEST_OK + '\nfunc launchD(seed: String = "gate") { _ = ["-uiTestSeedLedger", seed] }'
                                              '\nfunc useD() { launchD() }\n')])

    # A4：零扫描
    probs, _ = analyze(None, "App.swift", REVIEW_OK, "Review.swift", [])
    if not [p for p in probs if p.startswith("A4")]:
        bad.append(f"[该红却绿] 空树：{probs}")
    expect_red("测试侧零引用", "A4", "一处",
               tests=[("T.swift", "final class Empty {}")])
    expect_red("App 侧零臂", "A4", "派发臂",
               app=APP_OK.replace("static func applySeed(_ name: String, context: Int) {",
                                  "static func applySeed(_ name: String, context: Int) {\n return\n }\n static func unused() {"))

    # A5：旗
    expect_red("测试侧拼错的旗", "A5", "-uiTestSeedLeger",
               tests=[("T.swift", TEST_OK + '\nlet typo = ["-uiTestSeedLeger", "crash"]\n')])
    expect_red("ReviewPromptStore 丢了旗", "A5", "Review.swift",
               review='guard !CommandLine.arguments.contains("-uiTestDeepLink") else { return }')
    expect_green("别的 -uiTest 旗不算拼错",
                 tests=[("T.swift", TEST_OK + '\nlet other = ["-uiTestHoldGate", "YES", "-uiTestDeepLink", "paylog://add"]\n')])
    expect_red("App 侧旗改名、测试没跟（零引用）", "A4", "",
               app=APP_OK.replace('"-uiTestSeedLedger"', '"-uiTestSeedBook"'),
               review='x.contains("-uiTestSeedBook")')
    return bad


# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------


def main() -> int:
    args = sys.argv[1:]
    root = Path(__file__).resolve().parent.parent
    if "--root" in args:
        root = Path(args[args.index("--root") + 1]).resolve()
    census_mode = "--census" in args

    bad = selftest()
    if bad:
        print("✗ check-uitest-seeds 自检失败（判据本身坏了，结论不可信）：")
        for b in bad:
            print("  · " + b)
        return 1

    app_path = root / "finance" / "financeApp.swift"
    review_path = root / "finance" / "Services" / "ReviewPromptStore.swift"
    test_paths = []
    ui_dir = root / "financeUITests"
    if ui_dir.is_dir():
        test_paths += sorted(ui_dir.rglob("*.swift"))
    shots_dir = root / "scripts" / "shots"
    if shots_dir.is_dir():
        test_paths += sorted(shots_dir.glob("*.swift"))

    def rel(p: Path) -> str:
        try:
            return str(p.relative_to(root))
        except ValueError:
            return str(p)

    app_src = app_path.read_text(encoding="utf-8") if app_path.is_file() else None
    review_src = review_path.read_text(encoding="utf-8") if review_path.is_file() else None
    tests = [(rel(p), p.read_text(encoding="utf-8")) for p in test_paths]
    problems, census = analyze(app_src, rel(app_path), review_src, rel(review_path), tests)

    names = census["names"]
    holders = census["holders"]
    print(f"· 根：{root}")
    print(f"· App 种子名 {len(names)} 个 · 派发臂 {census['arms']} 支 · "
          f"测试侧扫了 {census['files']} 个文件，其中 {census['ref_files']} 个有 `-uiTestSeedLedger`，共 {census['refs']} 处")
    if census["forms"]:
        print("· 测试侧实参写法：" + "，".join(f"{k} {v}" for k, v in sorted(census["forms"].items())))
    if census_mode:
        print("── census：每个名字的持有者 ──")
        for nm in sorted(names):
            print(f"  {nm}")
            for h in names[nm]:
                print(f"      App   {h}")
            for h in holders.get(nm, []):
                print(f"      测试  {h}")
            if nm not in holders:
                print("      （测试侧没有用；只报告，不判红）")
        stray = sorted(set(holders) - set(names))
        for nm in stray:
            print(f"  {nm}   ⚠️ App 侧没有")
            for h in holders[nm]:
                print(f"      测试  {h}")
    if problems:
        print(f"✗ 种子名契约 {len(problems)} 处不满足：")
        for p in problems:
            print("  · " + p)
        return 1
    print("✓ 种子名契约全部满足（A1 常量×派发臂 / A2 测试侧名字 / A3 实参可解析 / A4 非零扫描 / A5 旗一致）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
