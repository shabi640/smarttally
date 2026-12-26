#!/usr/bin/env python3
"""金额 locale 契约检查 —— 「同一笔钱在两个地方长得不一样」这一族的机检读者。

为什么需要这个脚本（2026-08-16 轮 21 AX2 实证，非对角线矩阵真的掉出来一个）：
  仓里写下来的约定是 **「日期格式跟 App 语言、金额格式跟设备地区」**
  （`PayLogWidget/MonthSpendWidget.swift` 的 `compactMoney` 上方白纸黑字：
   「金额格式跟设备地区走 —— 与 App 内约定一致（⛔ 不套 appLocale）」）。
  而 `appLocale()`（`finance/Localization.swift`）**只给英文补设备地区**，
  zh/de/fr/es/pt 拿到的是无地区的裸 `Locale(identifier: lang)`。
  于是任何一个金额出口只要套上 `appLocale`，在「App 语言 ≠ 设备地区」的机器上
  就会和身边每一个数分家：

      zh-App × en_PT 设备：日历格印 `1234.5`，同一天的段头印 `€1 234,50`
      pt-App × en_GB 设备：格里 `1,2 mil`（`,` 是小数点）、行里 `£1,234.50`（`,` 是千分位）
      —— 同一屏、同一笔钱、同一个字符两种含义。

  这条缺陷**编译过、单测过、四语静态截图也过**（对角线上看不见），
  只有非对角线矩阵才照得出来 —— 所以它需要一个机检读者，而不是下一轮再数一遍。
  ⭐ 这正是 §8 那条「给『同一个数的第 N 个出口』造一个会变红的读者」的第一个实例。

三条金额纪律，加裸货币**零基线**与零扫描护栏（都对应一个会被静默改坏的承诺）：
  0. **裸 currency 样式零基线**（2026-10-18 U84 起，2026-10-22 补齐构造形态）：全 App 印钱只走 `MoneyFormatter`
     （真减号 U+2212 / 千分位 U+202F / 先 `MoneyRounding` 取整）。任何文件里多出一处裸调用就红 ——
     原有登记是两种形态、合计三处：`SAME_SOURCE_HOMES` 里 `MoneyFormatter` 自己那两句同源兜底，
     与 widget 空月的零位单位（`ZERO_WIDGET_UNIT`，`MonthSpendWidget.zeroMoney`，永久例外）。
     另有具名例外 `MoneyRounding.compactPrint` 的一处紧凑样式，按函数范围与逐字声明登记。
     `.formatted(.currency…)`、`format: .currency(…)`、显式 Currency 构造和存进变量的样式都扫描；
     不做跨变量/类型别名的语义追踪。`--census` 把登记处连文件:行号一起打出来。（历史：2026-10-01 U38 建表时是 14 个文件 39 处、
     只许减少；U84 迁完之后表清空。判据自检见 `selftest_legacy_growth`。）
  1. 任何一条 `.formatted(.currency(…))` 语句里都不许出现 `.locale(`
     → 币种金额一律吃 `Locale.autoupdatingCurrent`（= 设备地区）。
     ⭐ **唯一登记的例外**（2026-09-08 收尾轮新增，⛔ 别读成放宽 —— 整段理由与
       「为什么它反而更细」写在下面 `SAME_SOURCE_LOCALE` 那块注释上）：逐字的
       `.locale(f.locale ?? .autoupdatingCurrent)`，且只许住在 `SAME_SOURCE_HOMES`
       登记的文件里。它是 `MoneyFormatter` 两句**兜底串**的同源写法 ——
       主串吃调用方那个格式化器（屏幕上恒是设备地区的快照），兜底就得吃同一个，
       ⛔ 不许再去读全局活代理。`--census` 会把登记到的每一处连文件:行号一起打出来。
  2. 任何一条**说钱**的语句（含 currency/amount/total/net/money 之一）里
     都不许出现 `.locale(appLocale` 或 `locale: appLocale`
     → 挡住「不是 .currency、但印的确实是钱」的那些出口（日历格 `cellText` 就是这一类）。

  ⚠️ 判据只看**语法上下文**、不看语义，所以边界如下（都是实跑校准出来的）：
     · 注释行（`//` / `///`）不算 —— 碑文里必须写得出这些字符串。
     · `appLocale` 挂在**日期**格式化器上时放行（`dateTime` / `Date.FormatStyle` / `.relative(`）——
       日期跟 App 语言正是这套约定的另一半，全仓 20+ 处，⛔ 别把它们判红。
       ⚠️ 判据取的是 `.locale(appLocale` **往前 140 字符**那个窗口，不是整条语句：
       `SmartLedgerImageIntent` 那条回执里「金额」和「日期」在同一条语句上，
       按整条语句判会假阳（校准时真的假阳过一次）。
     · **计数**出口（`CalendarView` 的「2×」、`ReviewView.milestoneLine` 的「第 10,000 笔」、
       `SmartSettingsView` 的笔数答案）**2026-09-07 裁定 221 起跟设备地区** ——
       四处收成一份实现 `TransactionListView.countNumberText`（**不套 appLocale**）
       ⇒ 本规则今天在计数上**零命中**，下面那条普查行也再数不到一个计数。
       （2026-09-28 订正：「2×」09-23 删了、里程碑句 09-24 下屏 / 09-28 删函数，今天屏幕上的
       计数出口只剩助手的笔数答案那一处 —— 判据与本条结论都不变，这里只是名单。）
       ⚠️ 这里原来把实现写成 `count.formatted(.number.locale(.autoupdatingCurrent))`，
       **2026-09-08 补做那一刀起不是了**：它改走一个 `.decimal` 档 `NumberFormatter`
       （吃 `DigitGroupingGuard` 的分组符护栏、缓存走 `RegionKeyedFormatterCache`）。
       ⛔ 别照旧句子去 grep —— 但**本脚本的判据与这次换法无关**（换法里一样没有 `appLocale`）。
       ⚠️ 这里原来写的是「今天仍跟 App 语言……那是一条**待裁定**」——
       裁定 221 拍板那天起就过期了，⛔ 别照它以为口径还开着（这道门恰好是那批派工点名要跑的）。

  3. 视图层每一处**印出钱**的地方都必须挂 `moneyBlur`（2026-08-18 轮 R-K 新增）
     → 用户打开「金额模糊」之后，屏幕上不许再留一个明文金额。
     判据、四种「已交代」的方式、以及为什么豁免登记是**就地标记**而不是脚本里的一张表 ——
     整段写在下面 `断言③` 那个分节头上（⛔ 别只读这里就动手）。

先红后绿（2026-08-16 VF6 实证，可复跑）：
    git archive ea8fed0 finance PayLogWidget | tar -x -C /tmp/x && \
      python3 scripts/check-money-locale.py --root /tmp/x
    → ✗ finance/CalendarView.swift:771 说钱的语句套了 appLocale   （退出码 1）

用法：
    python3 scripts/check-money-locale.py            # 仓根跑，退出码 0/1
    python3 scripts/check-money-locale.py --census   # 顺带打印数量词（省得下一轮再数一遍）
    python3 scripts/check-money-locale.py --root DIR # 对着别的目录跑（复跑旧 commit 用）
"""

import re
import sys
from pathlib import Path

ROOTS = ["finance", "PayLogWidget"]

# 裸 currency 调用的基线：**零**（2026-10-18 U84 迁完，判据 0 见文件头）。
# ⚠️ 历史：2026-10-01 U38 建表时 14 个文件共 39 处（SmartSettings 的 15 含 AA 新增两处）、只许减少；
#    U84 把它们全部迁到 `MoneyFormatter` 之后这张表清空 ⇒ 任何文件新增一处就红。
#    ⛔ 别为了让一处新出口过门往这里登记 —— 新出口走 `MoneyFormatter.string` / `signedString`。
# 不计入这张表的登记形态（`--census` 逐处列出）：
#   ① `SAME_SOURCE_HOMES` 里**逐字**的同源兜底（`MoneyFormatter` 自己那两句，判据 `SAME_SOURCE_LOCALE`）——
#      2026-10-18 收紧：登记文件里**别的**裸调用照样计数（改前整个文件豁免；当天实数 0 处）；
#   ② widget 空月的零位单位（`is_zero_widget_unit`：`ZERO_WIDGET_HOME` 里**接收者是字面量 0** 且配
#      `fractionLength(0)`）—— 2026-10-18 收紧：改前只认 `fractionLength(0)`，同文件任何一个金额挂上它都会被放过。
#   ③ `MoneyRounding.compactPrint` 逐字的一处紧凑 Currency 声明（2026-10-22 扩展扫描后具名登记）；
#      不接受同文件别的函数、改过币种参数的声明或函数里多出来的第二份。
LEGACY_CURRENCY_BASELINE: dict[str, int] = {}
ZERO_WIDGET_HOME = "PayLogWidget/MonthSpendWidget.swift"
# 接收者：紧贴在 `.formatted` 前面的那个字面量 0 / 0.0（前面不能再是标识符字符或点 —— `10.0` / `x.0` 都不算）。
ZERO_RECEIVER = re.compile(r"(?<![\w.])0(?:\.0)?$")
ZERO_UNIT_TAIL = re.compile(
    r"\.formatted\(\s*\.currency\([^()]*\)\s*\.precision\(\s*\.fractionLength\(\s*0\s*\)\s*\)")


def is_zero_widget_unit(stmt, start):
    """`stmt[start:]` 起头的那个 `.formatted(.currency…` 是不是 widget 空月的零位单位。"""
    return bool(ZERO_RECEIVER.search(stmt[:start])) and bool(ZERO_UNIT_TAIL.match(stmt, start))


def legacy_currency_growth(rel, count, baseline=None):
    """这个文件的裸 currency 调用数有没有超过基线（未登记 = 0）。

    `baseline` 只给 `selftest_legacy_growth` 传合成表 —— 生产判据一律读 `LEGACY_CURRENCY_BASELINE`。
    """
    table = LEGACY_CURRENCY_BASELINE if baseline is None else baseline
    return count > table.get(rel, 0)


def selftest_legacy_growth():
    """裸 currency 门的判据自检（每次运行都先跑；一道从没见过红的门与一道坏掉的门长得一样）。

    ⚠️ 2026-10-18 改写：原来是四句写死 `finance/CounterCard.swift` 基线 1 的 `assert` ——
    表一清零就 AssertionError（而且断言的是「那个文件允许 1 处」，零基线之后那是假话）。
    现在用一张**合成表**钉判据的三条性质，外加生产表的零基线两例：
      · 未登记文件的新增 → 红；· 登记文件超过上限 → 红；· 持平 / 减少 → 不红。
    另钉两种登记形态的正则（零位单位 / 同源兜底）各自认得出、也不多认。
    Returns: (例数, 不通过的说明列表)
    """
    synthetic = {"finance/Legacy.swift": 2}
    cases = [
        ("finance/NewView.swift", 1, synthetic, True),
        ("finance/Legacy.swift", 3, synthetic, True),
        ("finance/Legacy.swift", 2, synthetic, False),
        ("finance/Legacy.swift", 1, synthetic, False),
        ("finance/Legacy.swift", 0, synthetic, False),
        ("finance/CounterCard.swift", 1, None, True),
        (ZERO_WIDGET_HOME, 1, None, True),
        ("finance/CounterCard.swift", 0, None, False),
    ]
    bad = []
    for rel, count, table, want in cases:
        got = legacy_currency_growth(rel, count, table)
        if got != want:
            which = "合成表" if table is not None else "生产表"
            bad.append(f"legacy_currency_growth({rel!r}, {count}, {which}) 期望 {want}，实际 {got}")
    shapes = [
        ("0.0.formatted(.currency(code: code).precision(.fractionLength(0)))", True),
        ("return 0.formatted(.currency(code: code).precision(.fractionLength(0)))", True),
        ("value.formatted(.currency(code: code).precision(.fractionLength(0)))", False),
        ("10.0.formatted(.currency(code: code).precision(.fractionLength(0)))", False),
        ("s.0.formatted(.currency(code: code).precision(.fractionLength(0)))", False),
        ("0.0.formatted(.currency(code: code))", False),
        ("0.0.formatted(.currency(code: code).precision(.fractionLength(2)))", False),
    ]
    for text, want in shapes:
        m = CURRENCY_FMT.search(text)
        if m is None or is_zero_widget_unit(text, m.start()) != want:
            bad.append(f"is_zero_widget_unit 对「{text}」期望 {want}")
    same_source = [
        (".locale(f.locale ?? .autoupdatingCurrent)", True),
        (".locale(f.locale ?? appLocale(lang))", False),
        (".locale(.autoupdatingCurrent)", False),
    ]
    for text, want in same_source:
        if bool(SAME_SOURCE_LOCALE.search(text)) != want:
            bad.append(f"SAME_SOURCE_LOCALE 对「{text}」期望 {want}")
    return len(cases) + len(shapes) + len(same_source), bad

# 「这条语句在说钱」的词。⛔ 别加 `Locale`/`localized`：
# `appLocale(lang).localizedString(forCurrencyCode:)` 是**币种名**不是金额，加了会假阳。
MONEY_TOKENS = re.compile(r"currency:|currencyCode|\bamount\b|\btotal\b|\bnet\b|Money\b|\bmoney\b")
# 日期格式化器的记号：`appLocale` 挂在它们上面是**对的**，放行。
DATE_TOKENS = re.compile(r"dateTime|Date\.FormatStyle|\.relative\(|FormatStyle\(date:|monthStart|yearStart")
CURRENCY_FMT = re.compile(r"\.formatted\(\s*\.currency")
# 按「构造样式」计数，故存成变量再 .formatted(style) 也不能躲开。
# 小写 .currency 只认省略接收者的样式写法，不把 CapabilityGuard.currency(...) 等业务函数算进来。
CURRENCY_CONSTRUCTOR = re.compile(
    r"(?<![\w.])(?:\.currency\s*\(|FloatingPointFormatStyle\s*<\s*Double\s*>\s*\.\s*Currency\s*\()")
CURRENCY_TYPED_INIT = re.compile(
    r"\b(?:let|var)\s+\w+\s*:\s*FloatingPointFormatStyle\s*<\s*Double\s*>\s*\.\s*Currency"
    r"\s*=\s*\.init\s*\(")
FORMATTED_PREFIX = re.compile(r"\.formatted\(\s*$")
COMPACT_CURRENCY_HOME = "finance/Services/MoneyRounding.swift"
COMPACT_CURRENCY_DECL = "var style = FloatingPointFormatStyle<Double>.Currency(code: code)"


def currency_constructors(stmt):
    """三种出口共享构造判据；类型标注 + .init 是存入变量的另一种形态。"""
    return sorted([*CURRENCY_CONSTRUCTOR.finditer(stmt), *CURRENCY_TYPED_INIT.finditer(stmt)],
                  key=lambda m: m.start())


def currency_expression(stmt, match):
    """只取这一处构造与其链式修饰符，⛔ 不借同语句另一处的 locale 豁免。"""
    end = _close_paren(stmt, match.end() - 1) + 1
    while (following := re.match(r"\s*\.\w+\s*\(", stmt[end:])):
        end = _close_paren(stmt, end + following.end() - 1) + 1
    return stmt[match.start():end]


def compact_currency_site(rel, lineno, stmt, source):
    """只登记 compactPrint 函数里的逐字样式声明，⛔ 不豁免整文件/别的函数/别的声明。"""
    if rel != COMPACT_CURRENCY_HOME or stmt != COMPACT_CURRENCY_DECL:
        return False
    # 具名窄登记：本函数顶层收尾是四空格的 `}`。形状变了就红，须重新审查登记。
    function = re.search(r"(?ms)^    static func compactPrint\(.*?^    }", source)
    return bool(function and source.count("\n", 0, function.start()) + 1 <= lineno
                <= source.count("\n", 0, function.end()) + 1
                and sum(line.strip() == COMPACT_CURRENCY_DECL
                        for line in function.group().splitlines()) == 1)


def selftest_currency_constructors():
    cases = [
        ('amount.formatted(.currency(code: code))', 1),
        ('Text(amount, format: .currency(code: code))', 1),
        ('amount.formatted(FloatingPointFormatStyle<Double>.Currency(code: code))', 1),
        ('let style = FloatingPointFormatStyle<Double>.Currency(code: code)', 1),
        ('let style: FloatingPointFormatStyle<Double>.Currency = .init(code: code)', 1),
        ('let style = .currency(\n code: code)', 1),
        ('Text(a, format: .currency(code: aCode)); Text(b, format: .currency(code: bCode))', 2),
        ('Locale.Currency(code).isISOCurrency', 0),
        ('CapabilityGuard.currency(input[.currency])', 0),
        ('f.numberStyle = .currency', 0),
        ('amount.formatted(.number)', 0),
    ]
    bad = []
    for text, want in cases:
        got = len(currency_constructors(text))
        if got != want:
            bad.append(f"currency 构造期望 {want}，实际 {got}：{text}")
    source = 'enum MoneyRounding {\n    static func compactPrint(_ value: Double) -> String {\n' \
             '        ' + COMPACT_CURRENCY_DECL + '\n    }\n' \
             '    static func unrelated() {\n        ' + COMPACT_CURRENCY_DECL + '\n    }\n}\n'
    exemptions = [
        (COMPACT_CURRENCY_HOME, 3, COMPACT_CURRENCY_DECL, True),
        ('finance/Other.swift', 3, COMPACT_CURRENCY_DECL, False),
        (COMPACT_CURRENCY_HOME, 6, COMPACT_CURRENCY_DECL, False),
        (COMPACT_CURRENCY_HOME, 3, COMPACT_CURRENCY_DECL.replace('code: code', 'code: other'), False),
    ]
    for rel, line, stmt, want in exemptions:
        if compact_currency_site(rel, line, stmt, source) != want:
            bad.append(f"compactPrint 具名登记不符：{rel}:{line} {stmt}")
    two = 'Text(a, format: .currency(code: aCode)); b.formatted(.currency(code: bCode).locale(f.locale ?? .autoupdatingCurrent))'
    expressions = [currency_expression(two, m) for m in currency_constructors(two)]
    if len(expressions) != 2 or HAS_LOCALE.search(expressions[0]) or not SAME_SOURCE_LOCALE.search(expressions[1]):
        bad.append("两处构造不能共享后一处的 locale 登记")
    return len(cases) + len(exemptions) + 1, bad
APP_LOCALE = re.compile(r"\.locale\(\s*appLocale|locale:\s*appLocale")
HAS_LOCALE = re.compile(r"\.locale\(")
# ⭐ 断言①**唯一一种登记形态**（2026-09-08 收尾轮新增）：
#    `.locale(f.locale ?? .autoupdatingCurrent)` = 「locale 取自调用方递进来的那个
#    **格式化器本人**，它没有才退到设备地区」。⛔ 这不是放宽，三条理由：
#    ① 契约的内容是「币种金额吃**设备地区**」。屏幕上那两句兜底的 `f` 恒来自
#       `MoneyFormatter.formatter(for:)`（→ `RegionKeyedFormatterCache` 里那个
#       `Locale.autoupdatingCurrent` 的**快照**）⇒ 仍然是设备地区，一个字节不差；
#       带 `using:` 的重载**只给测试**（那两支自己的碑上写着 ⛔ 别在视图里调）。
#    ② 这个形态**表达不出**规则要挡的那件事：里面没有 `appLocale`，而
#       `.locale(f.locale ?? appLocale(lang))` 这种写法逐字对不上本正则 ⇒ 照旧红，
#       且断言② 会再抓它一次。
#    ③ 同批**加了一条新约束**：这个形态只许出现在下面 `SAME_SOURCE_HOMES` 里 ——
#       别处写一模一样的字也红。⇒ 净效果是判据**更细**，⛔ 不是更松。
#    起因（裁定 221 第三刀的收尾）：`MoneyFormatter` 那两句兜底串原来不带 locale、
#    读的是全局活代理，而主串吃的是快照 —— **同一笔钱两个地区**。补平它就得给 locale。
SAME_SOURCE_LOCALE = re.compile(r"\.locale\(\s*f\.locale\s*\?\?\s*\.autoupdatingCurrent\s*\)")
SAME_SOURCE_HOMES = {"finance/DesignSystem.swift"}
# 判「这个 appLocale 挂在谁身上」的回看窗口。140 = 校准值：够看到 `.formatted(` 那一节，
# 又不至于跨到同一条语句里另一个不相干的格式化器上。
LOOKBACK = 140


def statements(path):
    """把一个文件切成「语句」：按括号配平把续行拼起来，注释行整行丢掉。

    ⛔ 别退回逐行 grep —— `cellText(locale: appLocale(appLanguage))` 今天在一行上，
    明天被 SwiftFormat 折成三行，逐行判据就静默失效了（本仓库「失败长得像全绿」那一族）。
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
                out.append((start, buf.strip()))
            buf, depth = "", 0
    if buf.strip():
        out.append((start, buf.strip()))
    return out


# ═══════════════════════════════════════════════════════════════════════════
# 断言③：说钱的出口必须挂 `moneyBlur`（2026-08-18 轮 R-K 新增）
# ═══════════════════════════════════════════════════════════════════════════
#
# 契约：用户打开「金额模糊」之后，**屏幕上不许再有一个明文金额**。
#
# 为什么它必须是机检而不是「记得挂」：漏挂一处的后果是那一个数**明文躺在屏幕上**，
# 而编译过、单测过、浅暗实截也过（截图是在开关**关着**的默认态拍的）——
# 又一个「失败长得像全绿」。⭐ 这正是 §8 那条「给『同一个数的第 N 个出口』
# 造一个会变红的读者」的第二个实例（第一个是本文件的断言①②）。
#
# 判据（三段，缺一不可）：
#   · **单位是「视图链」**：一条语句 + 紧跟其后所有以 `.` 开头的修饰符行。
#     ⛔ 别退回「按语句」——`Text(…)` 与它下面那五行 `.font(…)` 在括号配平口径下
#     是六条语句，按语句判的话 `.moneyBlur()` 永远不和金额在同一条上。
#   · **范围是 App 的视图层**：`finance/` 去掉 `finance/Services/`。
#     Services 是纯函数层（`BudgetStore.lineText` 造串、`ReviewDigest` 算数），
#     它**造**钱串但不**印**钱串 —— 印在哪里是视图层的事，模糊也只能挂在那里。
#     ⛔ PayLogWidget 整个不在范围内：那是另一套语义（系统锁屏 redaction），
#        归 `check-widget-privacy.py`，两边刻意不互相接管。
#   · **钱记号**：`.formatted(.currency(` 或 `MONEY_PRODUCERS` 里登记的造串函数。
#     那张表自带防腐 —— 表里的名字必须还出现在源码里，删了函数却留着表 = 红。
#
# 一条链算「已交代」有四种方式：
#   ① 链上出现 `moneyBlur`；
#   ② 链是 `SignedAmountText(…)`（组件内部自带 —— 见 BLUR_CARRIERS）；
#   ③ 链里的钱**只**落在**语音通道**上（`.accessibilityLabel/Value/Hint/InputLabels(…)` 的实参、
#      `spoken:` 那个实参、`spoken(…)` 的实参、`let/var/func spoken` 这条声明本身）——
#      ⭐ 这是**结构性跳过**不是豁免：模糊挡的是肩后偷瞄，而 VoiceOver 是那位用户
#      读账本的唯一通道，把它一起糊掉等于对着盲人用户关掉整个 App；
#      ⚠️⚠️ **「只」字是 2026-09-29 收紧的**：原判据是「链上**出现**语音记号就整条跳过」，
#      于是一条链**既在屏幕上印钱、又挂着语音标签**时整条被放过 —— 周期账到期确认 sheet
#      展开态右上角那颗「模板 £X」（`RecurringTemplatesView.templateAmount`）就是这么
#      明文漏过去的（它的 `Text` 里有 `SignedAmountText.string(`，链上挂着
#      `.accessibilityLabel(`，一个 `.moneyBlur()` 都没有，门照样绿）。
#      现判据：把语音那几段**挖掉**（`visible_part`），剩下的部分里还有钱记号 = 屏幕上
#      印着钱 ⇒ 照常要求①/②/④；挖完就没有钱了才算③。判据自检（`selftest_blur`）
#      两种形状各钉一对，每次运行都先跑；
#   ④ 链的行范围里写着 `// money-blur: <说明>`（≥8 字）。
#
# ⭐ 为什么豁免登记是**就地标记**而不是脚本里的一张表：这类表的锚点只能是行号或
#   一段会被改写的代码片段，两种都会腐烂（本仓 §7 里已有两次「表还在、代码搬家了」）。
#   标记跟着代码走，改不坏；而「有没有一处集中的地方能读完全部豁免」这个需求由
#   `--census` 满足 —— 它把每一条标记连同文件:行号与说明一起打出来。
#
# 先红后绿（2026-08-18 R-K 实证，可复跑）：
#     把 `finance/CounterCard.swift` 里那一行的 `.moneyBlur()` 删掉
#     → ✗ finance/CounterCard.swift:208 说钱的出口没挂 moneyBlur   （退出码 1）
# 先红后绿（2026-09-29 语音通道那一支收紧，本机实跑）：整棵 `finance/` 拷一份，
#     把 `RecurringTemplatesView.templateAmount` 展开态那一支的 `.moneyBlur()` 删掉 ——
#     收紧前的脚本（`git show HEAD:` 那一版）exit **0**、覆盖 7 处（这条链被语音记号整条放过）；
#     收紧后 exit **1**，报的正是那颗「模板 £X」。原样的树上收紧后仍 exit 0，
#     覆盖 7 → **9** 处：多出来的两条就是「既印钱又挂语音标签」、此前被整条跳过的链
#     （上面那颗「模板 £X」与分币种 sheet 的分量金额），两条都已经挂着 `.moneyBlur()`。
#     判据自检另做了两个变异体：退回「见语音记号就跳」→ 自检红 4 例；「不挖语音段」→ 自检红 3 例。

# 视图链的钱记号②：**造钱串的函数**（视图层直接调它们 = 那一处就是一个金额出口）。
# ⚠️ 每一条都必须还定义在源码里（下面 `producers_are_alive` 验），⛔ 别留死名字。
MONEY_PRODUCERS = {
    "SignedAmountText.string(": "finance/DesignSystem.swift",
    # ⭐ 2026-09-03 验收轮 1：全 App 唯一的「Double → 金额串」出口（真减号 / 窄空格护栏在它身上）。
    #    `SignedAmountText.money` 与账单 / 分析 / 回顾 / 分币种 / 钱包五页迁过去的调用点都经它 ——
    #    视图层直接调它 = 那一处就是一个金额出口，与 `.formatted(.currency(` 同一条纪律。
    "MoneyFormatter.string(":   "finance/DesignSystem.swift",
    "MoneyFormatter.signedString(": "finance/DesignSystem.swift",
    "BudgetStore.lineText(":    "finance/Services/BudgetStore.swift",
    "SavingsGoalStore.lineText(": "finance/Services/SavingsGoalStore.swift",
    "SaveInsight.text(":        "finance/Services/SaveInsight.swift",
    # ⚠️ 日历格里那个**没有币种符号**的数（「35」/「1.2k」）。它印的仍然是钱，
    #    只是符号由整页语境交代 —— 判据是「这个数说的是不是钱」，不是「带不带 £」。
    "cellText(":                "finance/CalendarView.swift",
    # 借出借入的余额标签（「欠我 £40」/「我欠 £200」，R-M2）。方向由**词**说、
    # 颜色中性，所以它不走 SignedAmountText —— 但那串字里就是一个金额。
    "IOUBalanceLabel.text(":    "finance/IOUView.swift",
}
# ⚠️ 钱记号还有第三种写法：`FloatingPointFormatStyle<Double>.Currency(...)` 先造样式、
#    再 `.formatted(style)`。`StatBlock.formatted` 就是这么写的（DesignSystem.swift）——
#    只认 `.formatted(.currency(` 的话，全 App 最大的那个数字（概览卡 hero）扫不到。
CURRENCY_STYLE = re.compile(r"FloatingPointFormatStyle<Double>\.Currency\(")
# 自带模糊的组件：链以它起头 = 已交代。⚠️ 判据是**构造器**形态（名字后面直接跟 `(`），
# 与静态造串函数 `SignedAmountText.string(` 刚好分得开。
BLUR_CARRIERS = re.compile(r"\bSignedAmountText\(")
BLUR_MODIFIER = re.compile(r"moneyBlur")
# 语音通道：结构性跳过（见上）。⚠️ 它现在只是**闸门**（链上有没有语音记号）——
#   真正决定跳不跳的是 `visible_part` 挖掉语音那几段之后还剩不剩钱（2026-09-29 收紧）。
SPOKEN_CONTEXT = re.compile(r"\.accessibility(Label|Value|Hint|InputLabels)\(|spoken:|\bspoken\b")
# 语音那几段的**起点**，分三种形状（`visible_part` 各自按括号配平找终点）：
#   · 调用：`.accessibilityLabel(` / `…Value(` / `…Hint(` / `…InputLabels(`、`spoken(`
#     （`SignedAmountText.spoken(` / `money.spoken(`）→ 挖掉整个实参表；
#   · 带标签的实参：`spoken:` → 挖到同一层的下一个 `,` 或收尾 `)`；
#   · 声明：`let spoken =` / `var spoken` / `func spoken(` 起头的整条链 → 整条都是语音串。
#   ⚠️ 与 `SPOKEN_CONTEXT` 同一个词界：`spokenLabel:` / `spokenText` 这类**不**算
#      （原判据就不认它们，收紧这一刀 ⛔ 不顺手放宽）。
SPOKEN_CALL = re.compile(r"\.accessibility(?:Label|Value|Hint|InputLabels)\(|\bspoken\(")
SPOKEN_ARG = re.compile(r"\bspoken:")
SPOKEN_DECL = re.compile(r"^(?:@?\w+\s+)*(?:let|var|func)\s+spoken\b")
# 就地豁免/转交标记。
# ⚠️ `//+` 认 `//` 与 `///` 两种写法：造串函数上的说明常常写在文档注释里。
BLUR_NOTE = re.compile(r"//+\s*money-blur:\s*(.+)$")
BLUR_NOTE_MIN = 8


def view_chains(path):
    """把一个文件切成「视图链」：语句 + 紧随其后的整条 `.` 修饰符链。

    与 `statements()` 的区别只有一条：括号配平归零之后**再往下看一眼**，
    下一行还是以 `.` 开头就把它接上（那是 SwiftUI 的修饰符续行）。
    ⛔ 不要把 `statements()` 改成这个口径 —— 断言①② 的回看窗口是按语句校准的，
       链更长会把两个不相干的格式化器拼进同一条上下文里（假阳）。
    """
    raw_lines = path.read_text(encoding="utf-8").splitlines()
    out, buf, start, depth = [], "", 0, 0
    i, n = 0, len(raw_lines)
    while i < n:
        raw = raw_lines[i]
        if raw.strip().startswith("//"):
            i += 1
            continue
        code = raw.split("//")[0] if "//" in raw and '"' not in raw.split("//")[0] else raw
        if not buf:
            start = i + 1
        buf += " " + code.strip()
        depth += code.count("(") - code.count(")")
        if depth <= 0:
            j = i + 1
            while j < n and (not raw_lines[j].strip() or raw_lines[j].strip().startswith("//")):
                j += 1
            if j < n and raw_lines[j].strip().startswith("."):
                i, depth = j, 0
                continue
            if buf.strip():
                out.append((start, i + 1, buf.strip()))
            buf, depth = "", 0
        i += 1
    if buf.strip():
        out.append((start, n, buf.strip()))
    return out


def indent_of(line):
    return len(line) - len(line.lstrip())


def blur_notes(raw_lines):
    """扫出文件里全部 `// money-blur:` 标记，各自算出它**管到哪一行**。

    ⭐ 覆盖范围是**词法作用域**，不是「往下 N 行」（行数阈值会在下一次重排里静默失准）：
      · 标记下面第一行代码以 `{` 结尾（= 它在给一个声明作注）→ 管到那个声明的收尾 `}`
        （按缩进配对）。写在 `private var refundBreakdown: … {` 上面的那条就是这一档，
        一条说明覆盖它体内的三条链。
      · 否则（标记贴着某一句写）→ 管到**当前作用域**结束，也就是第一条缩进比标记还浅的行。
        写在 `let others = …` 上面的那条就是这一档。
    ⛔ 想让一条说明管到别的作用域去 —— 别改这个函数，去那个作用域再写一条。
       两行注释的成本远低于「一条说明悄悄覆盖了三个不相干的金额出口」。

    Returns: [(lineno, reason, start, end)]
    """
    out, n = [], len(raw_lines)
    for i, raw in enumerate(raw_lines, 1):
        m = BLUR_NOTE.search(raw)
        if not m or len(m.group(1).strip()) < BLUR_NOTE_MIN:
            continue
        reason, base = m.group(1).strip(), indent_of(raw)
        j = i  # 下一行（1-based 里 raw_lines[i] 就是第 i+1 行）
        while j < n and (not raw_lines[j].strip() or raw_lines[j].strip().startswith("//")):
            j += 1
        # ⚠️ 声明头可能跨行（`private func f(a: X,\n  b: Y) -> Z {`）——
        #    只看第一行会漏判「它其实开了一个块」，于是退化成 Rule B 并一路吃到
        #    整个 struct 结尾（校准时踩过：一条说明覆盖了五个不相干的出口）。
        #    按括号配平先找到声明头的**最后一行**，再问它是不是以 `{` 收尾。
        end, k, depth = n, j, 0
        while k < n:
            depth += raw_lines[k].count("(") - raw_lines[k].count(")")
            if depth <= 0:
                break
            k += 1
        if j < n and k < n and raw_lines[k].rstrip().endswith("{"):
            opener, j = indent_of(raw_lines[j]), k
            for k in range(j + 1, n):
                line = raw_lines[k]
                if line.strip().startswith("}") and indent_of(line) == opener:
                    end = k + 1
                    break
        else:
            for k in range(j, n):
                line = raw_lines[k]
                if line.strip() and indent_of(line) < base:
                    end = k
                    break
        out.append((i, reason, i, end))
    return out


def blur_note(notes, first, last):
    """这条链落在哪条说明的管辖范围里。没有 → None。"""
    for lineno, reason, start, end in notes:
        if start <= last and first <= end:
            return lineno, reason
    return None


def money_in(text):
    """这段代码里有没有钱记号（`.formatted(.currency(` / 样式构造 / 登记的造串函数）。"""
    return bool(CURRENCY_FMT.search(text)) or \
        bool(CURRENCY_STYLE.search(text)) or \
        any(tok in text for tok in MONEY_PRODUCERS)


def _close_paren(text, open_at):
    """`text[open_at] == "("` 的配对 `)` 下标；到结尾都没配平 → `len(text)`。

    ⚠️ 括号计数不认字符串字面量 —— 与 `statements()` / `view_chains()` 同一个口径
       （Swift 插值 `\\(…)` 自己是配平的；中文全角括号不是 ASCII 括号）。
    """
    depth = 0
    for k in range(open_at, len(text)):
        if text[k] == "(":
            depth += 1
        elif text[k] == ")":
            depth -= 1
            if depth == 0:
                return k
    return len(text)


def _arg_end(text, start):
    """带标签实参（`spoken: <这一段>`）的终点：同一层的下一个 `,` 或把它收尾的 `)`。"""
    depth = 0
    for k in range(start, len(text)):
        c = text[k]
        if c == "(":
            depth += 1
        elif c == ")":
            if depth == 0:
                return k
            depth -= 1
        elif c == "," and depth == 0:
            return k
    return len(text)


def visible_part(chain):
    """把一条视图链里**只进语音通道**的那几段挖掉，剩下的就是屏幕上看得见的部分。

    挖法见 `SPOKEN_CALL` / `SPOKEN_ARG` / `SPOKEN_DECL` 上面那段注释。
    ⚠️ 只挖**实参**，调用者名字本身留着（`SignedAmountText.spoken(…)` 挖完剩
       `SignedAmountText.spoken()`）—— 名字不是钱记号，留着不影响判据，也方便打印出来看。
    """
    if SPOKEN_DECL.match(chain):
        return ""
    out, i = [], 0
    while i < len(chain):
        call = SPOKEN_CALL.search(chain, i)
        arg = SPOKEN_ARG.search(chain, i)
        hit = min((m for m in (call, arg) if m), key=lambda m: m.start(), default=None)
        if hit is None:
            out.append(chain[i:])
            break
        out.append(chain[i:hit.end()])
        if hit is call:
            close = _close_paren(chain, hit.end() - 1)
            out.append(")")
            i = close + 1
        else:
            i = _arg_end(chain, hit.end())
    return "".join(out)


def classify_chain(chain):
    """断言③ 对一条视图链的裁决（⚠️ 不看 `// money-blur:` 就地登记 —— 那一档按行号算，
    在 `check_money_blur` 里接着判）。

    Returns:
      · "no-money"  —— 链里没有钱记号；
      · "spoken"    —— 有钱，但全在语音通道里（③ 结构性跳过）；
      · "covered"   —— 屏幕上印着钱，链上挂了 `moneyBlur` 或以 `SignedAmountText(` 起头；
      · "bare"      —— 屏幕上印着钱、没交代（除非落在一条就地登记的管辖范围里，否则红）。
    """
    if not money_in(chain):
        return "no-money"
    # ⭐ 2026-09-29 收紧：语音记号只放过「钱只在语音那几段里」的链（整段理由在文件头断言③）。
    if SPOKEN_CONTEXT.search(chain) and not money_in(visible_part(chain)):
        return "spoken"
    if BLUR_MODIFIER.search(chain) or BLUR_CARRIERS.search(chain):
        return "covered"
    return "bare"


def selftest_blur():
    """断言③ 的判据自检 —— 每种形状写成「该红的」与「不该红的」一对。

    ⭐ 头两对是这次收紧的由来（2026-09-29）：`RecurringTemplatesView.templateAmount` 那条链
       **既印钱又挂语音标签**，原判据整条放过。第一例逐字是那条链去掉 `.moneyBlur()` 的样子。
    Returns: (跑过的例数, 不通过的说明列表)
    """
    template = ('Text("\\(L("模板 ", "Template ", appLanguage))\\(Text(SignedAmountText.string('
                'template.amount, code: template.currency)).foregroundStyle(template.amount < 0 ? '
                'DS.Palette.refund : DS.Ink.secondary))") .font(DS.Font.meta) '
                '.foregroundStyle(DS.Ink.secondary) .accessibilityLabel( L("模板金额 \\(SignedAmountText'
                '.spoken(template.amount, code: template.currency, lang: appLanguage))", "Template amount '
                '\\(SignedAmountText.spoken(template.amount, code: template.currency, lang: appLanguage))", '
                'appLanguage)) .lineLimit(1) .minimumScaleFactor(0.5)')
    cases = [
        # ① 屏幕上印钱 + 挂语音标签：没糊 = 红，糊了 = 绿。
        (template, "bare"),
        (template + " .moneyBlur()", "covered"),
        ('Text(MoneyFormatter.string(total, code: code)) .font(DS.Font.meta) '
         '.accessibilityValue(SignedAmountText.spoken(total, code: code))', "bare"),
        # ② 钱**只**在语音通道里：结构性跳过（三种挂法各一例）。
        ('} .accessibilityElement(children: .combine) '
         '.accessibilityLabel(L("合计 \\(MoneyFormatter.string(total, code: code))", '
         '"Total \\(MoneyFormatter.string(total, code: code))", appLanguage))', "spoken"),
        ('AmountRow(title: title, spoken: MoneyFormatter.string(total, code: code))', "spoken"),
        ('let spoken = MoneyFormatter.string(total, code: code)', "spoken"),
        # ③ `spoken:` 只挖它自己那一个实参 —— 同一个调用的另一个实参在屏幕上印钱照样红。
        ('AmountRow(title: MoneyFormatter.string(total, code: code), spoken: said)', "bare"),
        # ④ 与语音无关的老形状（回归）：没糊红、糊了绿、组件自带算交代、没有钱不管。
        #    （光一颗 `SignedAmountText(…)` 没有钱记号，走不到「组件自带」那一支 —— 那一支
        #     只在同一条链上**另有**钱记号时才起作用，所以这一例给它配了一个。）
        ('Text(total.formatted(.currency(code: code))) .font(DS.Font.meta)', "bare"),
        ('Text(total.formatted(.currency(code: code))) .moneyBlur()', "covered"),
        ('SignedAmountText(amount: total, currencyCode: code) '
         '.help(SignedAmountText.string(total, code: code))', "covered"),
        ('SignedAmountText(amount: total, currencyCode: code) .bold()', "no-money"),
        ('Text(L("分类", "Category", appLanguage)) .accessibilityLabel(Text("x"))', "no-money"),
        # ⑤ 词界与原判据相同：`spokenLabel:` 不是语音记号，⛔ 别被顺手放宽。
        ('Row(spokenLabel: MoneyFormatter.string(total, code: code))', "bare"),
    ]
    bad = []
    for chain, want in cases:
        got = classify_chain(chain)
        if got != want:
            bad.append(f"期望 {want}，实际 {got}：{chain[:120]}")
    return len(cases), bad


def check_money_blur(root):
    """断言③。返回 (failures, notes, covered_count)。"""
    failures, notes, covered = [], [], 0
    base = root / "finance"
    if not base.is_dir():
        return failures, notes, covered

    # 防腐：登记的造串函数必须还定义在源码里。
    all_source = "\n".join(p.read_text(encoding="utf-8")
                           for p in sorted(base.rglob("*.swift")))
    for token, home in sorted(MONEY_PRODUCERS.items()):
        symbol = token.split(".")[-1].rstrip("(")
        if f"func {symbol}" not in all_source:
            failures.append(
                f"{home} MONEY_PRODUCERS 登记的 `{token}` 在源码里已经找不到\n"
                f"      → 删了函数就把这张表里那一行也删掉；留着 = 养一份假名单。")

    for path in sorted(base.rglob("*.swift")):
        rel = path.relative_to(root)
        # 纯函数层：造钱串但不印钱串（见文件头断言③ 的判据）。
        if str(rel).startswith("finance/Services/"):
            continue
        raw_lines = path.read_text(encoding="utf-8").splitlines()
        # ⚠️ 变量名刻意不叫 `notes`：那是本函数的**累加器**，同名会把它逐文件清空
        #   （校准时真的踩过一次 —— 断言照常绿，只有 `--census` 的数字变成 0）。
        file_notes = blur_notes(raw_lines)
        for first, last, chain in view_chains(path):
            verdict = classify_chain(chain)
            if verdict in ("no-money", "spoken"):      # ③ 钱只在语音通道里，结构性跳过
                continue
            if verdict == "covered":
                covered += 1
                continue
            note = blur_note(file_notes, first, last)  # ④ 就地登记
            if note:
                notes.append((f"{rel}:{note[0]}", note[1]))
                continue
            failures.append(
                f"{rel}:{first} 说钱的出口没挂 moneyBlur\n"
                f"      → 用户开了「金额模糊」之后这个数会**明文**留在屏幕上。\n"
                f"        挂 `.moneyBlur()`；确实不该糊就在这几行里写一句\n"
                f"        `// money-blur: 为什么这一处不糊 / 糊在哪个消费点`。\n"
                f"      {chain[:150]}")
    return failures, notes, covered


def main():
    root = Path(__file__).resolve().parent.parent
    if "--root" in sys.argv:
        root = Path(sys.argv[sys.argv.index("--root") + 1]).resolve()
    failures, currency_outlets, applocale_sites, date_sites = [], 0, 0, 0
    same_source_sites, compact_sites = [], []
    scanned_files = 0
    legacy_counts = {}
    legacy_sites = []
    zero_unit_sites = []
    # ⓪ 裸 currency 门的判据先自检（合成表；理由见 `selftest_legacy_growth`）。
    n_legacy_cases, legacy_selftest = selftest_legacy_growth()
    failures += [f"裸 currency 零基线门的判据自检不通过（这道门的结果不可信）：{x}" for x in legacy_selftest]
    n_constructors, constructor_selftest = selftest_currency_constructors()
    failures += [f"currency 构造判据自检不通过（这道门的结果不可信）：{x}" for x in constructor_selftest]

    for r in ROOTS:
        base = root / r
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            scanned_files += 1
            rel = path.relative_to(root)
            source = path.read_text(encoding="utf-8")
            for lineno, stmt in statements(path):
                # ⓪/① 按构造处数，而非只认 .formatted(.currency；见文件头边界。
                for m in currency_constructors(stmt):
                    currency_outlets += 1
                    tail = currency_expression(stmt, m)
                    given = HAS_LOCALE.findall(tail)
                    same = SAME_SOURCE_LOCALE.findall(tail)
                    same_source_form = bool(given) and len(same) == len(given)
                    # ⓪ 零基线：登记形态之外，每一处都计数（各形态都按**这一处**判，
                    #    ⛔ 不再按「整个文件」或「整条语句里有没有 fractionLength(0)」判）。
                    formatted = FORMATTED_PREFIX.search(stmt[:m.start()])
                    if compact_currency_site(str(rel), lineno, stmt, source):
                        compact_sites.append(f"{rel}:{lineno}")
                        continue
                    if (str(rel) == ZERO_WIDGET_HOME and formatted
                            and is_zero_widget_unit(stmt, formatted.start())):
                        zero_unit_sites.append(f"{rel}:{lineno}")
                    elif not (same_source_form and str(rel) in SAME_SOURCE_HOMES):
                        legacy_counts[str(rel)] = legacy_counts.get(str(rel), 0) + 1
                        legacy_sites.append(f"{rel}:{lineno}")
                    if same_source_form:
                        # 登记形态（见 SAME_SOURCE_LOCALE 那块注释）。⚠️ 只许住在登记的文件里。
                        if str(rel) in SAME_SOURCE_HOMES:
                            same_source_sites.append(f"{rel}:{lineno}")
                            continue
                        failures.append(
                            f"{rel}:{lineno} 「同源兜底」那个形态出现在登记之外的文件里\n"
                            f"      → `.locale(f.locale ?? .autoupdatingCurrent)` 只许住在 "
                            f"{sorted(SAME_SOURCE_HOMES)}（金额造串那一层）。\n"
                            f"      {tail[:140]}")
                        continue
                    if given:
                        failures.append(
                            f"{rel}:{lineno} 金额出口显式给了 locale\n"
                            f"      → `.formatted(.currency…)` 一律吃 Locale.autoupdatingCurrent（设备地区）。\n"
                            f"      唯一登记的例外是逐字的 `.locale(f.locale ?? .autoupdatingCurrent)`\n"
                            f"        （造串那一层的同源兜底，理由在本脚本 SAME_SOURCE_LOCALE 那块注释上）。\n"
                            f"      {tail[:140]}")
                # ② 说钱的调用不许套 appLocale；挂在日期格式化器上的放行。
                for m in APP_LOCALE.finditer(stmt):
                    context = stmt[max(0, m.start() - LOOKBACK):m.start()]
                    if DATE_TOKENS.search(context):
                        date_sites += 1
                        continue
                    applocale_sites += 1
                    if MONEY_TOKENS.search(context):
                        failures.append(
                            f"{rel}:{lineno} 说钱的调用套了 appLocale\n"
                            f"      → appLocale 只给英文补设备地区，其余五语拿到的是**语言**；\n"
                            f"        非对角线（App 语言 ≠ 设备地区）下这个数会和身边每一个数分家。\n"
                            f"      …{context[-110:]}{stmt[m.start():m.start() + 30]}")

    if scanned_files == 0:
        print(f"✗ {'、'.join(ROOTS)} 下没有 Swift 源文件：{root}")
        return 1
    for rel, count in legacy_counts.items():
        if legacy_currency_growth(rel, count):
            sites = "、".join(s.split(":")[-1] for s in legacy_sites if s.rsplit(":", 1)[0] == rel)
            failures.append(f"{rel} 裸 currency 样式构造 {count} 处（行 {sites}）超过基线 "
                            f"{LEGACY_CURRENCY_BASELINE.get(rel, 0)}\n"
                            f"      → 全 App 印钱只走 `MoneyFormatter.string` / `signedString`"
                            f"（真减号 U+2212、千分位 U+202F、先 `MoneyRounding` 取整）；⛔ 别往基线表里登记。")

    print(f"扫描 {'、'.join(ROOTS)}：{scanned_files} 个 Swift 文件；"
          f"裸 currency 零基线门已核对（基线/登记自检 {n_legacy_cases} 例；构造自检 {n_constructors} 例）")
    # ③ 说钱的出口必须挂 moneyBlur（R-K）。判据先自检（一道从没见过红的门与一道坏掉的门长得一样）。
    n_cases, selftest_failures = selftest_blur()
    failures += [f"断言③ 的判据自检不通过（这道门的结果不可信）：{x}" for x in selftest_failures]
    blur_failures, blur_notes, blur_covered = check_money_blur(root)
    failures += blur_failures

    if "--census" in sys.argv:
        print(f"数量词（{root}，本次实数）：")
        print(f"  · currency 样式构造 = {currency_outlets} 处"
              f"（其中 {len(same_source_sites)} 处走登记的同源兜底形态，其余一律不给 locale）")
        for site in same_source_sites:
            print(f"      · 同源兜底：{site}  `.locale(f.locale ?? .autoupdatingCurrent)`")
        for site in zero_unit_sites:
            print(f"      · widget 零位单位（永久例外）：{site}  `0.0.formatted(.currency(…).precision(.fractionLength(0)))`")
        for site in compact_sites:
            print(f"      · 具名紧凑样式（MoneyRounding.compactPrint）：{site}  `{COMPACT_CURRENCY_DECL}`")
        print(f"  · 裸 currency（登记形态之外，零基线）= {len(legacy_sites)} 处"
              + ("" if not legacy_sites else "：" + "、".join(legacy_sites)))
        print(f"  · `appLocale` 挂在日期格式化器上 = {date_sites} 处（这是约定的另一半，应当如此）")
        # ⚠️ 括号里那句 2026-09-07 订正过：裁定 221 之后计数不再套 appLocale，
        #    这一格**应当全是日期格式化器**（`let style: Date.FormatStyle = …` 声明在上一行、
        #    落在 140 字符回看窗之外，所以没被上面那条豁免认出来），⛔ 不是漏网的计数。
        #    那一天的实数是 2 处：`AddTransactionFormView.dateValueText` 与 `MonthPeriod.label(of:)`
        #    （改前是 6 处，多出来的 4 处正是那四个计数出口 —— 本机实跑对照过）。
        print(f"  · `appLocale` 挂在非日期格式化器上 = {applocale_sites} 处"
              f"（应当全是**日期**格式化器 —— `Date.FormatStyle` 的声明落在 140 字符回看窗之外；"
              f"⛔ 不是漏网的计数，计数 2026-09-07 起跟设备地区，见文件头）")
        print(f"  · 视图层挂着 `moneyBlur` 的金额出口 = {blur_covered} 处")
        print(f"  · 就地登记的 `// money-blur:` 说明 = {len(blur_notes)} 处：")
        for site, why in blur_notes:
            print(f"      – {site}  {why}")

    if failures:
        print("\n✗ 金额契约被破坏：")
        for f in failures:
            print(f"    · {f}")
        return 1

    print("✓ 金额契约满足：没有一个金额出口跟 App 语言走，"
          f"也没有一个视图层出口漏挂 moneyBlur（覆盖 {blur_covered} 处 + 登记 {len(blur_notes)} 处；"
          f"断言③ 判据自检 {n_cases} 例）；裸 currency 样式零基线"
          f"（登记形态 {len(same_source_sites) + len(zero_unit_sites) + len(compact_sites)} 处：同源兜底 {len(same_source_sites)} + "
          f"widget 零位单位 {len(zero_unit_sites)} + compactPrint {len(compact_sites)}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
