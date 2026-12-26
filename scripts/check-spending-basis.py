#!/usr/bin/env python3
"""「不计入合计的行」契约检查 —— D-F 横切投资的机检读者（2026-08-18 轮 R-L 新增）。

## 它挡的那件事

V5 起账本里有「不计入合计」的行（**充值 / 存入**，见
`finance/Services/LedgerEntryKind.swift`），全 App 的聚合口径已经逐个接上了
那唯一一个判据。问题是**下一个**：下一轮有人写一个新的「把这批账加起来」的函数，
忘了接判据 —— 后果是屏幕上多出一个**比事实大**的数（充值 £100 + 消费 £5 → 报 £105），
而它**编译过、单测过、四语过、实截也过**（默认账本里一个不计入的行都没有）。
又一个「失败长得像全绿」。

⚠️ **用户分两批改判，上面那份名单从五档收成两档**（原文是「充值 / 借出本金 /
回款 / 存入 / 垫付」）：2026-09-09 `loanOut` / `loanRepay`、2026-09-12 `reimbursable`
先后改判为**计入**（收付实现制：钱出了手就是支出、回来就抵回去），
整段裁定与用户原话在 `LedgerEntryKind` 文件头。
⭐ **本脚本的逻辑一个字没动，也不该动**：它检的是「求和语句有没有交代过判据」，
⛔ 从来不认识具体哪一档算不算 —— 那正是它当初被设计成「只认记号、不认档位」的原因，
所以那次改判在这里是零改动。

⭐ 这是 §8 那条「给『同一个数的第 N 个出口』造一个会变红的读者」的**第三个实例**
（① `check-money-locale` 断言①②：金额 locale；② 断言③：moneyBlur；③ 本文件）。

## 判据

**单位是「求和语句」**：一条把一批账的金额加起来的语句（括号配平口径，注释行剔除）。
识别它靠五个记号之一：
  · `MoneyRounding.displaySum(` —— 全 App 唯一合法的金额聚合口径；
  · `Dictionary(grouping:` 且同一条语句里出现 `amount` —— 按币种/分类分桶那一族；
  · `+= <x>.amount` / `+= amount` —— 手写累加那一族（含 `$0`/`$1` 那种闭包简写位置参数）；
  · `.reduce(0…)` / `.reduce(into: 0…)` 且同一条语句里出现 `.amount` —— 折叠求和那一族；
  · `.map(\\.amount)` / `.map { $0.amount }` —— 先摊平再求和那一族（⛔ 故意留假阳，见记号旁的碑）。

⭐ 后两个记号 + `+=` 的 `$` 是 2026-08-24（轮 R-AI 批二 / V11）补的 —— 原来的三个记号漏掉了
Swift 最常见的三种求和写法，本机实测（探针 4 个形状，补记号前 `0 条求和语句` exit 0、
补记号后 4 条全红 exit 1）：
  ① `let grouped = Dictionary(grouping: rows, by: …)` 换行后接 `.map { … reduce … $1.amount }`
     —— `statements()` 在 grouping 那一行括号就配平收束了，`amount` 落进下一条**不含**
     grouping 的语句里，原第二记号的「与」条件永远不成立；
  ② `rows.map(\\.amount).reduce(0, +)`（map 与 reduce 分两行时同理各自成句）；
  ③ `reduce(into: 0) { $0 += $1.amount }` / `forEach { t += $0.amount }` —— 原 `+=` 记号的
     首字符类写的是 `[A-Za-z_]`，续行类 `[\\w.$]*` 本来就含 `$`、只有首字符类漏了（像笔误）。
⚠️ 仓内活先例：`finance/AnalysisView.swift` 的 `currencies(in:)` 正是形状 ①（今天无害，
   已就地登记）—— 它证明这几个形状是本仓的现役写法，第 16 个聚合照抄它就绕过全套机检。

**范围**：`finance/` + `PayLogWidget/`，去掉测试。⚠️ 纯函数层（`Services/`）同样在内 ——
`ReviewDigest` / `TallyCounter` / `RelationsLedger` 全是那一层的，而它们正是判据最容易
被漏掉的地方（它们看不见 `Transaction`，只看得见调用方递过来的行）。

一条语句算「已交代」有三种方式：
  ① 语句所在的**函数体**里出现判据本体：`countsTowardSpending` / `LedgerEntryKind.counts(`；
  ② 语句所在的行范围里写着 `// spending-basis: <说明>`（≥8 字）——
     **就地登记**，用来记「这一处刻意含全部行」以及「这一处吃的是已经筛好的数组」；
  ③ 语句在**豁免文件**里（`EXEMPT_FILES`，逐个写了理由）。

⭐ 为什么登记是**就地标记**而不是脚本里的一张表：与 `check-money-locale.py` 断言③
同一条理由 —— 表的锚点只能是行号或一段会被改写的代码，两种都会腐烂；标记跟着代码走。
「有没有一处能读完全部登记」由 `--census` 满足。

## 先红后绿（2026-08-18 R-L 实证，可复跑）

    # 把 `finance/TransactionManager.swift` 里 `amounts(in:)` 那句 `.filter(\\.countsTowardSpending)`
    # 删掉，再跑本脚本：
    → ✗ finance/TransactionManager.swift:2130 求和语句没有接「算不算进合计」的判据（退出码 1）

用法（⚠️ 默认根由 `__file__` 定，**与 cwd 无关**，从哪个目录调都是同一个答案）：
    python3 scripts/check-spending-basis.py            # 退出码 0/1
    python3 scripts/check-spending-basis.py --census   # 打印全部就地登记（省得下一轮再数）
    python3 scripts/check-spending-basis.py --root DIR # 对着别的目录跑（复跑旧 commit 用）

## ⛔ 三道防假绿（2026-08-24 轮 R-AI 批二 / V10 补，全部实测过）

原来这道门的根是 `Path(".")` —— 六道机检里独此一份（另外五道全是
`Path(__file__).resolve().parent.parent`），于是**判定结果取决于调用者的 cwd**：
`cd scripts && python3 check-spending-basis.py` 打「✓ 契约满足：**0 条**求和语句全部有归属」
exit 0；从仓库**父**目录跑，`finance/finance/…` 的相对路径让豁免表整个失配、`financeTests/`
被拉进范围，10 条假违规 exit 1；从一个陈旧 worktree 的 cwd 跑，量到的是**旧代码**的数字，
却与文档记的绿基线严丝合缝，肉眼零破绽。⇒ 同一道门给出四种互不相同的结论。

所以现在有三道兜底，任何一道都宁红勿假绿：
  ① 默认根 = `Path(__file__).resolve().parent.parent`；`--root` 也 `.resolve()`（否则同一个
     洞只是挪到 `--root` 这条支路上：相对 `--root` 的 `relative_to` 行为照样随 cwd 分叉）；
  ② `ROOTS` 里任何一个目录不存在 ⇒ 立刻红。⚠️ 安全性核过：`PayLogWidget/` 首次入仓
     `73a323f`（2026-08-12）早于本脚本首次入仓 `98c2518`（2026-08-18），⇒ 一切「复跑旧
     commit」够得着的版本两个 ROOT 都在，硬失败不会误伤 `--root` 回放；
  ③ 一条求和语句都没扫到 ⇒ 视为配置错误，红（`--root /nonexistent-xyz` 原来是 exit 0）。
另：成功那一行把量到的根印出来 —— 这是唯一能让「陈旧绿」现原形的低成本手段。
"""

import re
import sys
from pathlib import Path

ROOTS = ["finance", "PayLogWidget"]

# ── 求和语句的五种记号 ───────────────────────────────────────────────────
DISPLAY_SUM = re.compile(r"MoneyRounding\.displaySum\(")
GROUPING = re.compile(r"Dictionary\(grouping:")
# ⚠️ 首字符类必须含 `$`：`reduce(into: 0) { $0 += $1.amount }`、`forEach { t += $0.amount }`
#    这一族闭包简写位置参数在 2026-08-24 之前一律逃逸（续行类 `[\w.$]*` 本来就含 `$`，
#    只有首字符类漏了，像笔误）。补 `$` 后真仓**零新增**求和语句 —— 实测现有的 `+=` 命中
#    全是具名变量或字典下标（`cumulative += slice.amount` / `buckets[…] += row.amount` 那种）。
PLUS_EQ_AMOUNT = re.compile(r"\+=\s*[A-Za-z_$][\w.$]*\.amount\b|\+=\s*\bamount\b")
AMOUNT_TOKEN = re.compile(r"\bamount\b|\bamounts\b")
# ⚠️ `.reduce(0…)` 必须配同语句里的 `.amount` 才算数：`finance/`+`PayLogWidget/` 里
#    `.reduce(` 共 16 处代码行（口径：剔整行注释），只有 1 处同语句带 `.amount`
#    （`AnalysisView` 的 `currencies(in:)`），其余 15 处数的是笔数/票数/百分比单位。
#    ⇒ 落地这一档时真仓恰好多出 1 条求和语句、零假阳（实测 35 → 36）。
REDUCE_ZERO = re.compile(r"\.reduce\((into:\s*)?0[^)]*\)")
DOT_AMOUNT = re.compile(r"\.amount\b")
# ⚠️ 这一档**故意留假阳**（脚本自设纪律：粗糙的一侧要留在假阳、不是假阴，见 `function_spans`
#    的碑）：`.map(\.amount)` 之后接的可能是 `.max()` 而不是求和。落地时量到的代价就是
#    1 条假阳（`finance/AnalysisView.swift` 的 `let peak = rows.map(\.amount).max() ?? 0`，
#    已就地登记），实测 36 → 37。
#    （2026-09-29：那一行随「消费最多」的比例底一起删了 —— 那条假阳今天不在了；
#     同一个记号仍在认 `widestAmountText(rows.map(\.amount), …)` 那几处，它们各自就地登记着。）
#    ⛔ 别为了消掉那条假阳把记号收窄成「同语句必须还有 reduce」—— 这一档存在的**全部理由**
#    就是 `rows.map(\.amount)` 与 `.reduce(0, +)` 分两行时会被 `statements()` 切成两条语句，
#    收窄回去正好把它要救的形状又放回盲区。
MAP_AMOUNT = re.compile(r"\.map\(\\?\.amount\)|\.map\s*\{\s*\$0\.amount\s*\}")

# ── 判据本体 ────────────────────────────────────────────────────────────
JUDGEMENT = re.compile(r"countsTowardSpending|LedgerEntryKind\.counts\(")

# ── 就地登记 ────────────────────────────────────────────────────────────
# ⚠️ `//+` 认 `//` 与 `///` 两种写法（碑文常写在文档注释里）。
BASIS_NOTE = re.compile(r"//+\s*spending-basis:\s*(.+)$")
BASIS_NOTE_MIN = 8

# ── 整文件豁免（逐个写理由，⛔ 别往里堆） ──────────────────────────────
EXEMPT_FILES = {
    # 全 App 唯一的取整/求和实现本体。它吃的是一个 `[Double]`，
    # 结构上看不见「这是哪一笔账」—— 判据在**调用方**，不在这里。
    "finance/Services/MoneyRounding.swift":
        "取整算术本体，入参是裸 [Double]，看不见行",
    # 跨币种合并点。同上：它吃 `[CurrencyAmounts]`，行早就被上游筛过了。
    "finance/Services/CurrencyConversion.swift":
        "折算与合并本体，入参已是分好组的金额，看不见行",
    # ⛔⛔ 这里原来有第三个豁免：`finance/Services/RecurringAnnualized.swift`，
    # 理由写的是「分子是周期账模板，不是 Transaction —— 模板表没有 entryKind 这一列」。
    # **2026-08-19（V6 / 轮 R-R）那句话变成假的，豁免已撤销** ——
    # `RecurringTemplate.entryKind` 那一列现在真的存在，那个文件也真的接上了判据
    #（`RecurringAnnualized.isCounted`）。⛔ 别再把它加回来。
    # ⭐ 留下这段话是因为它是本仓第一个**因为前提消失而被撤销**的豁免：
    #   豁免的理由是一句关于世界的命题，命题会过期 —— 每次改 schema 时都该回来读一遍这张表。
}


def statements(path):
    """把一个文件切成「语句」：按括号配平把续行拼起来，注释行整行丢掉。

    ⚠️ 与 `check-money-locale.py` 的同名函数逐字同款（⛔ 别把两份改成一份：
    那边的回看窗口是按它自己的断言校准的，共用会让两边一起腐烂）。
    """
    out, buf, start, depth = [], "", 0, 0
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if line.startswith("//"):
            continue
        code = raw.split("//")[0] if "//" in raw and '"' not in raw.split("//")[0] else raw
        if not buf:
            start = lineno
        buf += " " + code.strip()
        depth += code.count("(") - code.count(")")
        if depth <= 0:
            if buf.strip():
                out.append((start, lineno, buf.strip()))
            buf, depth = "", 0
    if buf.strip():
        out.append((start, len(path.read_text(encoding="utf-8").splitlines()), buf.strip()))
    return out


DECL_HEAD = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*"
    r"(?:(?:private|fileprivate|internal|public|open)(?:\(set\))?\s+)*"
    r"(?:static\s+|class\s+|final\s+|override\s+|mutating\s+|discardableResult\s+)*"
    r"(?:func\s+\w+|init\b|var\s+\w+)")


def function_spans(lines):
    """`(起, 止)` 行号区间 → 每一个 `func` / `init` / 计算属性的函数体。

    ⚠️⚠️ **签名会换行**（本仓到处都是：`static func lines(_ rows: [Transaction],` 那种），
    所以判据不能是「声明那一行以 `{` 结尾」—— 第一版就是那么写的，结果
    `TallyCounter.lines` / `WidgetSnapshotWriter.recentDailySpan` 这些**已经接了判据**的
    函数一个都没被认出来，全部报成违规（假阳 15 处）。
    现在从声明行起**往下最多找 12 行**里的第一个 `{`，再从它开始配平。

    它只用来回答一个问题 ——「判据出现在这条语句所在的那个函数里了吗」。
    ⛔ 别升级成真解析器：粗糙的一侧要留在**假阳**（多要一句就地登记），不是假阴。
    """
    spans = []
    i, n = 0, len(lines)
    while i < n:
        if not DECL_HEAD.match(lines[i]):
            i += 1
            continue
        # 签名可能横跨几行 —— 往下找第一个 `{`。
        open_at = None
        for k in range(i, min(i + 12, n)):
            if "{" in lines[k].split("//")[0]:
                open_at = k
                break
        if open_at is None:
            i += 1
            continue
        depth, j = 0, open_at
        while j < n:
            code = lines[j].split("//")[0]
            depth += code.count("{") - code.count("}")
            if depth <= 0 and j >= open_at:
                break
            j += 1
        spans.append((i + 1, j + 1))
        i = j + 1
    return spans


def is_summing(text):
    if DISPLAY_SUM.search(text):
        return True
    if GROUPING.search(text) and AMOUNT_TOKEN.search(text):
        return True
    if PLUS_EQ_AMOUNT.search(text):
        return True
    if REDUCE_ZERO.search(text) and DOT_AMOUNT.search(text):
        return True
    if MAP_AMOUNT.search(text):
        return True
    return False


def scan(root):
    violations, notes, checked, missing = [], [], 0, []
    for base in ROOTS:
        directory = root / base
        if not directory.exists():
            # ⛔ 原来这里是静默 `continue` —— 它是「根定错了」的静默放行阀：根一歪，
            #    两个 ROOT 一起消失，脚本一条语句不扫却照样打 ✓。现在改成会说话的红。
            missing.append(base)
            continue
        for path in sorted(directory.rglob("*.swift")):
            rel = str(path.relative_to(root))
            if "/.claude/" in rel or rel.startswith(".claude"):
                continue
            raw = path.read_text(encoding="utf-8")
            lines = raw.splitlines()

            # 就地登记：行号 → 说明。
            local_notes = {}
            for lineno, line in enumerate(lines, 1):
                m = BASIS_NOTE.search(line)
                if m and len(m.group(1).strip()) >= BASIS_NOTE_MIN:
                    local_notes[lineno] = m.group(1).strip()
                    notes.append((rel, lineno, m.group(1).strip()))

            if rel in EXEMPT_FILES:
                continue

            spans = function_spans(lines)
            for start, end, text in statements(path):
                if not is_summing(text):
                    continue
                checked += 1
                # ① 判据出现在同一条语句里
                if JUDGEMENT.search(text):
                    continue
                # ① 判据出现在同一个函数体里
                span = next((s for s in spans if s[0] <= start <= s[1]), None)
                if span:
                    body = "\n".join(lines[span[0] - 1:span[1]])
                    if JUDGEMENT.search(body):
                        continue
                # ② 就地登记：写在语句附近（±3 行），**或**写在同一个函数/声明的头上。
                #    ⚠️ 后一档是必需的：一条登记常常是在说「这整个函数吃的是已经筛好的数组」，
                #    而它自然写在 `func` 那一行上面 —— 离语句可能有十几行（`init` 里
                #    `self.total = …` 那种）。第一版只有 ±3 行，于是那些登记全都够不着。
                near = range(start - 3, end + 2)
                if span:
                    near = range(min(span[0] - 3, start - 3), max(span[1], end) + 2)
                if any(n in local_notes for n in near):
                    continue
                violations.append((rel, start, text[:110]))
    return violations, notes, checked, missing


def main():
    args = sys.argv[1:]
    # ⛔ 默认根跟着**脚本自己**走，不跟着 cwd 走（与另外五道机检同款）。
    #    `--root` 也 `.resolve()`：否则相对 `--root` 的 `relative_to(root)` 照样随 cwd 分叉，
    #    等于把同一个洞挪到这条支路上。
    root = Path(__file__).resolve().parent.parent
    if "--root" in args:
        root = Path(args[args.index("--root") + 1]).resolve()
    census = "--census" in args

    violations, notes, checked, missing = scan(root)

    if missing:
        print(f"✗ 根目录不对：{root} 下没有 " + "、".join(f"{b}/" for b in missing))
        print("  这道门只在仓根形状下才有意义 —— 少一个 ROOT 就是少一半覆盖，"
              "打出来的 ✓ 是假的。")
        print("  · 默认根由脚本位置决定，正常不该走到这里；")
        print("  · 若是 `--root` 回放旧 commit：那份树里必须同时有 "
              + "、".join(f"{b}/" for b in ROOTS) + "。")
        return 1

    if census:
        print(f"就地登记（`// spending-basis:`）共 {len(notes)} 处：")
        for rel, lineno, why in notes:
            print(f"  {rel}:{lineno}  {why}")
        print(f"\n整文件豁免 {len(EXEMPT_FILES)} 个：")
        for rel, why in EXEMPT_FILES.items():
            print(f"  {rel}  —— {why}")
        print(f"\n扫过的求和语句：{checked} 条（根：{root}）")

    if violations:
        for rel, lineno, text in violations:
            print(f"✗ {rel}:{lineno} 求和语句没有接「算不算进合计」的判据")
            print(f"    {text}")
        print()
        print("修法两条，二选一：")
        print("  · 这个聚合该排除不计入合计的行 → 在函数里接上 `countsTowardSpending`；")
        print("  · 这一处刻意含全部行（或吃的是已经筛好的数组）→ 就地写一行")
        print("    `// spending-basis: <为什么>`，理由 ≥8 字。")
        print("  判据本体见 finance/Services/LedgerEntryKind.swift。")
        return 1

    # ⛔ 一条求和语句都没扫到 = 配置错误，不是「契约满足」。
    #    （`--root /nonexistent-xyz` 原来打的就是「✓ … 0 条求和语句全部有归属」exit 0。）
    if checked == 0:
        print(f"✗ 一条求和语句都没扫到（根：{root}）—— 这不可能是真的。")
        print("  多半是根指错了目录，或 --root 指向的树里没有源码。⛔ 不发绿灯。")
        return 1

    # ⚠️ 成功那一行必须把根印出来：光看数字，一个对着**旧代码**量出来的绿
    #    （陈旧 worktree 的 cwd 曾量出「34 条 / 26 处」）会与文档记的基线严丝合缝，
    #    人肉对账查不出来。根印在屏幕上，那种绿才有破绽。
    print(f"✓ 不计入合计的行契约满足："
          f"{checked} 条求和语句全部有归属（就地登记 {len(notes)} 处 / 整文件豁免 {len(EXEMPT_FILES)} 个）"
          f"（根：{root}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
