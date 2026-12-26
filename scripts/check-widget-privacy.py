#!/usr/bin/env python3
"""Widget 隐私打码契约的机检 —— 「金额位有没有挂 `.privacySensitive()`」。

为什么需要这个脚本（2026-08-17，真机 device-findings #6 换来的）：
锁屏 widget 的打码链路上有**两半**，而它们的可验性差一个量级 ——

  · **App 侧那一半**：金额位得挂 `.privacySensitive()`。漏挂**不会**编译报错、
    不会测试变红、在模拟器上更看不出来（模拟器压根加不上锁屏 widget，§2「验不了的」在案）。
    也就是说这一半**只有真机能发现，而真机在用户手里**。这个脚本就是那双眼睛。
  · **系统侧那一半**：WidgetKit 得真的把 `\\.redactionReasons` 里的 `.privacy` 挂上来 ——
    而它**只在用户关掉了「设置 → 面容ID与密码 → 锁定时允许访问 → 锁屏小组件」时才挂**
    （Apple 平台安全指南「WidgetKit 安全性」明文）。⛔ **这个脚本管不到那一半，也不假装管得到。**

⭐ 所以这个脚本的断言口径只有一句：**「该挂的地方一处不缺，而且挂在对的层级上」。**
   ⛔ 它绿了**不等于**锁屏上真的打了码（那一半归用户的系统设置）；
   它红了**一定**是 App 侧漏了。两个方向刻意不对称。

断言（每条都对应一种真机才看得见的坏法）：
  1. 五个 family 的金额位各自挂着 —— inline / circular（两支）/ rectangular+small+medium 共用的
     `primaryLineCore` / medium 的迷你柱 / **模块行**（R-S）。
     少一处 = 那一款 widget 在锁屏上明文显示金额。
  2. 预算表盘挂在**整个 `Gauge`** 上，不是挂在里面那句百分比文字上。
     （宿主 Mac `ImageRenderer` 实拍：只挂内层时**环照旧按真实比例画出来** ——
      那个环的填充比例就是「已花 ÷ 预算」，也就是那个被打了码的数。）
  3. 全文件**不许出现 `.unredacted()`** —— 那一句会把系统挂上来的 `.privacy` 就地撤掉，
     是唯一一个能「挂着 `.privacySensitive()` 却仍然明文」的写法。
  5. **模块行的两个数据出口各自只有一个读者**（`savingsGoalText` / `outstandingClaimCount`）。
     v10 目标行改存原始状态，只许经 `mediumModuleLine` 调渲染出口；不直读原始或旧金额串。
     这一条不是洁癖，是断言 1 的**闭合**：
     断言 1 只证明「`moduleLineView` 里挂着」，它证明不了「那两格数据只经这个成员上屏」。
     谁哪天在 `smallBody` 里直接 `Text(s.savingsGoalLine ?? "")` 印一句，
     断言 1 照样绿 —— 而屏幕上多了一个**没挂打码的金额**。
     ⇒ 判据：每格在剥掉注释后的源码里**恰好出现一次**（= 那个唯一的读者）。
     ⚠️ 红掉时该做的事是**把新读者接回 `moduleLineView`**，⛔ 不是把数字从 1 改成 2。

  4. 那句 `.redacted(reason: entry.isPlaceholder ? .placeholder : [])` 允许存在。
     ⚠️ 它长得**非常像** bug（「空集把继承来的 privacy 覆盖掉」），本机实测**不是**：
     `.redacted(reason:)` 是并集不是赋值，空集是 no-op（`redactionReasons.rawValue` 实测
     在 privacy 环境下仍为 2）。这一条写成断言是为了挡住「顺手把它删掉/改掉」的后人 ——
     ⛔ 删它不会修好任何东西，只会让画廊占位骨架失效。

用法：
    python3 scripts/check-widget-privacy.py     # 0 = 全绿
    python3 scripts/check-widget-privacy.py --self-test
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WIDGET = ROOT / "PayLogWidget" / "MonthSpendWidget.swift"

MODIFIER = ".privacySensitive()"


def member_body(source: str, header: str) -> str:
    """从 `header` 那一行起，按花括号配平截出这个成员的正文。

    ⚠️ 刻意不写 Swift 解析器：这个文件的形状稳定，而配平大括号足够钉住
    「这一句挂在哪个成员里」——本脚本要问的正是这个问题。
    ⛔ 但也因此**别拿它去问别的问题**（比如「挂在哪个 View 上」——那要真解析器）。
    """
    start = source.find(header)
    if start < 0:
        raise SystemExit(f"✗ 找不到成员 `{header}` —— 文件结构变了，先更新本脚本再改代码")
    depth = 0
    i = source.index("{", start)
    for j in range(i, len(source)):
        if source[j] == "{":
            depth += 1
        elif source[j] == "}":
            depth -= 1
            if depth == 0:
                return source[start : j + 1]
    raise SystemExit(f"✗ 成员 `{header}` 的花括号没配平")


def strip_comments(text: str) -> str:
    """剥掉 `//` 注释 —— 注释里到处写着 `.privacySensitive()` 这几个字。

    （轮 21 的教训在案：把注释行当代码行数过一次车。）
    """
    return "\n".join(re.sub(r"//.*$", "", line) for line in text.splitlines())


def main(source: str | None = None) -> int:
    if source is None:
        source = WIDGET.read_text(encoding="utf-8")
    code = strip_comments(source)
    problems: list[str] = []

    # ── 断言 1：五个金额位 ──────────────────────────────────────────
    # 形状：(成员名, 人话, 至少要挂几处)
    slots = [
        ("private var familyBody: some View", "锁屏单行 accessoryInline 的金额", 1),
        ("private var circularBody: some View", "锁屏圆形 accessoryCircular 的两支（预算表盘 / 紧凑金额）", 2),
        ("private func primaryLineCore(", "金额主行（rectangular + small + medium 共用）", 1),
        ("private func miniBars(", "中号的近 7 天迷你柱", 1),
        # R-S：模块行两支共用一个挂点（存钱目标那一支印的是钱）。
        # ⚠️ 判据认的是**这一句本身**，⛔ 别改写成 `.privacySensitive(某个 Bool)` ——
        #    那样机检读不出「这里的 false 是对的还是错的」（碑在那个成员上面）。
        ("private func moduleLineView(", "模块行（存钱目标那一支印的是金额）", 1),
    ]
    for header, human, minimum in slots:
        body = strip_comments(member_body(source, header))
        found = body.count(MODIFIER)
        if found < minimum:
            problems.append(
                f"{human}：`{header}` 里只找到 {found} 处 `{MODIFIER}`，至少要 {minimum} 处"
                f" —— 少一处就是那一款 widget 在锁屏上明文显示金额"
            )

    # ── 断言 2：表盘挂在整个 Gauge 上，不是挂在内层标签上 ────────────
    circular = strip_comments(member_body(source, "private var circularBody: some View"))
    gauge_style = circular.find(".gaugeStyle(")
    if gauge_style < 0:
        problems.append("`circularBody` 里找不到 `.gaugeStyle(` —— 文件结构变了，先更新本脚本")
    elif MODIFIER not in circular[gauge_style:]:
        problems.append(
            "预算表盘那一支：`.privacySensitive()` 不在 `.gaugeStyle(` 之后 —— "
            "挂在内层标签上时**环仍然按真实比例画出来**（ImageRenderer 实拍在案），"
            "而那个环就是「已花 ÷ 预算」"
        )
    # 内层 `currentValueLabel:` 那一块不许再挂（挡「两处各挂一份」的漂移）。
    inner = circular.split("currentValueLabel:", 1)
    if len(inner) == 2:
        inner_block = inner[1].split(".gaugeStyle(", 1)[0]
        if MODIFIER in inner_block:
            problems.append(
                "预算表盘的 `currentValueLabel:` 里又挂了一份 `.privacySensitive()` —— "
                "整个 Gauge 上那一句已经覆盖它，两份是同一个判据的两个副本"
            )

    # ── 断言 3：不许 unredacted ─────────────────────────────────────
    if ".unredacted(" in code:
        problems.append(
            "出现了 `.unredacted()` —— 它会把系统挂上来的 `.privacy` 就地撤掉，"
            "是唯一一个「挂着 privacySensitive 却仍然明文」的写法"
        )

    # ── 断言 5：模块行那两格快照字段各自只有一个读者（R-S） ─────────
    # 断言 1 只管「`moduleLineView` 里挂着」；这一条管「数据只从那儿上屏」。
    # ⚠️ 判据要的是**读**（`entry.snapshot?.savingsGoalText` 这种成员访问），所以正则
    #    带一个前导的 `.`：`#Preview` 那三个样例快照里的 `savingsGoalLine: nil` 是
    #    构造器**实参标签**不是读者，混进来会让这条断言恒红（校准时真的红过一次）。
    for field, human, header in [
        ("savingsGoalText", "存钱目标那一行（里面有金额）", "private var mediumModuleLine:"),
        ("outstandingClaimCount", "待回款笔数", "private var claimsLine:"),
    ]:
        seen = len(re.findall(rf"\.{field}\b", code))
        if seen > 1:
            problems.append(
                f"{human}：快照字段 `{field}` 在 widget 里有 {seen} 个读者，应当**只有 1 个**"
                f" —— 它只许经 `moduleLineView` 上屏（那儿才有 `{MODIFIER}`）。"
                f"把多出来的读者接回去，⛔ 别把这个数字改大")
        elif seen == 0:
            problems.append(
                f"{human}：快照字段 `{field}` 在 widget 里一个读者都没有"
                f" —— 模块行没接上（或字段改名了），先更新本脚本再改代码")
        elif not re.search(rf"\.{field}\b", strip_comments(member_body(source, header))):
            problems.append(f"{human}：唯一读者离开了 `{header}`，必须接回有隐私挂点的模块行")

    # 不能绕过新的唯一渲染出口，直接把原始状态或旧地区金额串送上屏。
    for field in ("savingsGoal", "savingsGoalLine"):
        if re.search(rf"\.{field}\b", code):
            problems.append(f"widget 不许直读 `{field}`；目标金额必须经 `savingsGoalText` 和模块行上屏")

    # ── 断言 4：画廊占位那句 redacted 还在 ──────────────────────────
    if not re.search(r"\.redacted\(reason:\s*entry\.isPlaceholder", code):
        problems.append(
            "画廊占位那句 `.redacted(reason: entry.isPlaceholder ? .placeholder : [])` 不在了 —— "
            "它不是 bug（空集是 no-op，本机实测），删掉只会让画廊里那一格失去骨架"
        )

    total = code.count(MODIFIER)
    if problems:
        print("✗ Widget 隐私打码契约不通过：")
        for p in problems:
            print(f"    · {p}")
        print(f"\n  参考：{WIDGET.relative_to(ROOT)} 全文共 {total} 处 `{MODIFIER}`（注释已剥）。")
        print("  ⚠️ 修的是**挂没挂**这一半；「锁屏上到底打不打码」的另一半在用户的系统设置里")
        print("     （设置 → 面容ID与密码 → 锁定时允许访问 → 锁屏小组件），本脚本管不到。")
        return 1

    print(f"✓ 五个 family 的金额位 + 模块行都挂着 `{MODIFIER}`（全文 {total} 处，注释已剥）；")
    print("  预算表盘挂在整个 Gauge 上（环不会漏出「已花 ÷ 预算」）；无 `.unredacted()`；画廊占位那句在；")
    print("  模块行两个数据出口各只有一个读者；不直读原始或旧目标字段（只经 `moduleLineView` 上屏）。")
    print("  ⚠️ 如实记：这只证明 App 侧一处不缺。系统要不要打码由用户的")
    print("     「设置 → 面容ID与密码 → 锁定时允许访问 → 锁屏小组件」决定（默认开 = 不打码）。")
    return 0


def self_test() -> int:
    import contextlib
    import io

    source = WIDGET.read_text(encoding="utf-8")
    call = "entry.snapshot?.savingsGoalText(marksApprox: marksApprox, using: money)"
    moved = source.replace(call, "leakedGoalLine").replace(
        "private var mediumModuleLine:",
        "private var leakedGoalLine: String? { " + call + " }\n    private var mediumModuleLine:")
    cases = [
        ("current", source, 0),
        ("second goal reader", source + "\nlet leaked = entry.snapshot?.savingsGoalText()", 1),
        ("raw goal reader", source + "\nlet leaked = entry.snapshot?.savingsGoal", 1),
        ("legacy string reader", source + "\nlet leaked = entry.snapshot?.savingsGoalLine", 1),
        ("missing goal reader", source.replace(".savingsGoalText(", ".unknownGoalText("), 1),
        ("moved sole goal reader", moved, 1),
        ("second claims reader", source + "\nlet leaked = entry.snapshot?.outstandingClaimCount", 1),
        ("missing claims reader", source.replace(".outstandingClaimCount", ".unknownClaimCount"), 1),
        ("missing module privacy", source.replace(
            member_body(source, "private func moduleLineView("),
            member_body(source, "private func moduleLineView(").replace(MODIFIER, "")), 1),
    ]
    for name, candidate, expected in cases:
        with contextlib.redirect_stdout(io.StringIO()):
            actual = main(candidate)
        if actual != expected:
            print(f"✗ self-test {name}: expected {expected}, got {actual}")
            return 1
    print(f"✓ widget privacy self-test: {len(cases)} variants")
    return 0


if __name__ == "__main__":
    sys.exit(self_test() if "--self-test" in sys.argv else main())
