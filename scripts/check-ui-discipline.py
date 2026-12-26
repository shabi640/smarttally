#!/usr/bin/env python3
"""UI 纪律计数门 —— 八条「写得出、编得过、看不出来」的样式缺陷的机器读者。

为什么需要这个脚本（2026-09-03 组件定稿 §4.2 第 31 条）：
下面这五条纪律的共同点是**破坏它们不会让任何东西变红** —— 编译过、单测过、
浅暗实截也过，只有把全仓 grep 一遍才数得出来。这个仓库每一条纪律最后都是
靠机检守住的（`check-translations.py` 的称呼档位、`check-money-locale.py` 的
金额 locale 与 moneyBlur），这一支是它们的第六个同族。

八条（每条都对应一种「屏幕上看不出来的坏法」；⑥⑦ 是 2026-09-03 动效批补的，⑧ 是 2026-10-13 GR-2 补的）：
  1. `.caption` 计数必须 = 0
     —— 12pt 那一档**整档废弃**（`DS.Font` 的碑：它与 `meta`(.footnote, 13pt) 只差 1pt，
        差 1pt 的两档不构成层级，只构成噪声）。要更小就跳到 `micro`(.caption2, 11pt)。
  2. `.system(size:)` 计数必须 = 0
     —— 宪章⑥ 明令。写死点数 = 那段字是全 App 唯一不跟随辅助功能字号的东西：
        一个把字调大的人，别的都放大了，偏偏那一处纹丝不动。
  3. **调用点手挂** `monospacedDigit` 必须 = 0
     —— 等宽是「列」的属性，判据该住在字阶里（`DS.Font.*Num` 四支）。
        两种来源并存 = 同一列里有的数等宽有的不等宽，而且没人看得出是哪一处漏了。
        ⚠️ `DesignSystem.swift` 里**字阶自己**那几处是定义、不是调用点，见 SCALE_FILE。
        ⚠️⚠️ **字阶还有第二个家**（2026-09-06 验收轮 6 · r6-M01）：`WidgetMetrics`
        （`PayLogWidget/MonthSpendWidget.swift`）—— 它身上立着碑「只在 widget 里成立的
        取值，**刻意不往 `DS` 里加**」（widget 一格只有 ~130pt 宽，主位金额是它自己的一档）。
        那几处同样是**定义**。⛔ 没有给它再加一条文件名单：整支文件里除了那两行定义
        还有真正的调用点，文件级豁免会把它们一起放走。⇒ 走**就地标记**
        `// ui-discipline: scale-def <理由>`，与第 5 条那条出口同一个机制
        （名单会腐烂、标记跟着代码走 —— 这句话本文件下面就写着）。
  4. `.buttonStyle(.plain)` **只减不增**
     —— 每一处 `.plain` 都是一个被显式关掉按压反馈的可点面。改版当天的基数写在
        BASELINE 里；这条是**趋势门**不是零门：超过基数才红。
  5. 每一处 `.glassProminent` / `.borderedProminent` 必须在同一修饰链挂 `.onAccentLabel()`
     —— 系统实心底按钮样式**不自己配** `onAccent`，漏挂的地方暗档白字压玻璃只有 2.41:1。
        ⚠️ 例外只有一个：toolbar 里的那颗（系统在那儿自己配黑字，挂了也不生效）——
        走就地标记 `// ui-discipline: glass-toolbar <理由>`，⛔ 不进脚本里的名单
        （名单的锚点只能是行号或代码片段，两种都会腐烂；标记跟着代码走）。
  6. **裸写的动画曲线** 必须 = 0（简报 §4.2-27「时长只留三档」，2026-09-03 动效批）
     —— `.snappy(` / `.smooth(` / `.spring(` / `.bouncy(` / `.easeIn(` / `.easeOut(` /
        `.easeInOut(` / `.linear(` / `.interactiveSpring(` / `.interpolatingSpring(`
        这些构造只许出现在 `DS.Motion` 的定义里；调用点一律取 token（`fast` 0.15 /
        `standard` 0.25 / `number` 0.35，或 `fade` / `content(reduce)` / `banner(reduce)`）。
        同族的两种裸默认动画也算：`withAnimation {`（不带参数 = 系统默认 0.35 easeInOut）
        与 `.animation(.default`。⚠️ 每一处裸曲线都是一档**绕开 Reduce Motion 判断**的位移，
        而且屏幕上看不出它比 token 慢了 0.1s —— 改版当天全仓有两处（`CategoryChip` 的 0.2 与
        `ReviewView.entrance` 的 0.35/0.25），正是 §4.2-27 点名的那几处。
  7. `.symbolEffect(.bounce` 必须 = 0（简报 §4.2-26「庆祝动效收成一处」）
     —— 动效批撤掉了导出成功 / 打赏致谢 / 报销收工 / 周期账收工四处一次性弹跳；
        简报里要「保留」的「存钱目标达成」那一处**从来不存在**（`SavingsGoalStore` 文件头
        立着「⛔ 不做里程碑庆祝」的裁决）⇒ 今天全 App 零处，判据就是零。要加回任何一处，
        先改这条判据并写下理由。
  8. 自绘玻璃 `.glassEffect(` 只许落在白名单里（2026-10-13 · glass-review GR-2）
     —— 宪章③：玻璃只进导航 / 控件层，内容层（卡片 / 行 / 图表）禁玻璃。系统控件的玻璃走
        `.glass` / `.glassProminent` 按钮样式（配对归 ⑤ 管）；**自绘**的 `.glassEffect(` 全仓只有
        CLAUDE.md 宪章③末句那条具名例外：App 锁遮罩的锁图标与品牌字（用户 2026-10-03 要的
        玻璃隐私罩，浮层展示件，底层是不透明页底）。在这条之前没有一道机检看它落在哪儿
        （GR-2 逐项核过 10-03 验收那十一道：全 exit 0，没有一道查 `.glassEffect(`）——
        「机检全绿」对宪章③是零覆盖。
        白名单 `GLASS_EFFECT_ALLOWED` 的键 = (文件, 所在**顶层**类型)，值 = 处数，**多了少了都红**：
          · 多 = 有人新写了一处（或挪进了别的类型）：先想清楚它是不是导航 / 控件层，
            再一起改宪章③与这张表 —— ⛔ 别只把数改大就走；
          · 少 = 白名单过期（玻璃撤了 / 换了地方）：宪章③那句例外与这张表一起改。
        ⚠️ 这一条**刻意不走**就地标记（⑤ 那种 `// ui-discipline:` 出口）：标记谁都能顺手加在
        新调用点旁边，等于没有门；这里要的是「新增必须改一次脚本」。键不含行号，⛔ 不会随行号漂移腐烂。

⭐⭐ **2026-09-06 验收轮 6（r6-M01）起：默认就挡**（`--report-only` 才只报数）。
打底那天（2026-09-03）①②③ 在仓库上实跑 **13 / 2 / 5**，所以那一批先只报数
（「一道**恒红**的门等于没有门」）；迁移由后面几个批次逐页做完 ——
本批把三条一次收到 **0 / 0 / 0**，门就该真的关上。
⚠️ ③ 的 0 里有**两处就地登记的字阶定义**（`WidgetMetrics`，见第 3 条正文）：
它们印在报表上、有名有姓，⛔ 不是「数不到」。
⚠️ ④ 的 BASELINE 仍是打底那天的 61（今天实跑 40）—— 那是**趋势门**，⛔ 别顺手收紧成 40：
收成当天的实数就等于把「只减不增」变成「一处都不许再有」，而这条从来不是零门。

判据的边界（都是实跑校准出来的，⛔ 别按印象改）：
  · **注释不算**（`//` / `///` 行整行丢掉）：碑文里必须写得出这些字符串本身 ——
    本文件要求的那些解释性注释，逐字包含 `.caption` / `.system(size:)`。
  · **字符串字面量不算**：`L("…", "…")` 里出现这些词的概率不高，但 `identifier`
    与文案里出现 `.plain` 之类并非不可能。
  · 范围 = `finance/` `PayLogWidget/`（`PayLogNotificationContent/` 2026-11-09 `da2aba6a` 删了），
    ⛔ 不含 `financeTests/` / `financeUITests/`：测试里写 `.system(size:)` 造夹具是合法的。
    ⚠️ 「枚举口径必须含四个 target 目录」是 CLAUDE.md 上那条碑（改名批第一遍漏了整个
    `PayLogWidget/`）—— 这里连 `financeTests` 一起写出来，是为了说明它**是被想过之后
    排除的**，不是漏了。
  · `.caption` 的判据刻意**不吃** `.caption2`（负向断言 `(?!2)`）：`micro` 就是 caption2，
    它是现役档。自检里钉着这一条。

用法：
    python3 scripts/check-ui-discipline.py                # 报数并**真的挡**（默认）
    python3 scripts/check-ui-discipline.py --report-only  # 只报数，恒 exit 0（复跑旧 commit 用）
    python3 scripts/check-ui-discipline.py --list         # 连每一处的 文件:行号 一起打出来
    python3 scripts/check-ui-discipline.py --root DIR     # 对着别的目录跑（复跑旧 commit 用）
"""

import re
import importlib.util
import sys
from pathlib import Path

# 扫哪些目录。⚠️ `financeTests/` 刻意不在其列（见文件头）。
ROOTS = ["finance", "PayLogWidget"]

# v7（`finance/V7/`）照稿图做，宪章让位（仓库 CLAUDE.md 顶上那段）：②③⑥ 不查它。
# ④⑤⑦⑧ 和错误文案那一条照旧查全部。
V7_DIR = "finance/V7/"
V7_EXEMPT_RULES = ("system-size", "monospacedDigit", "bare-animation")

# 字阶自己住在哪。第 3 条（等宽数字）与第 6 条（动画曲线）在这个文件里数的是**定义**
# 不是调用点，所以它们豁免；其余五条照数（`DesignSystem.swift` 自己也守规矩）。
SCALE_FILE = "finance/DesignSystem.swift"
# ③ 另外豁免的字阶文件：快捷指令确认卡的样式文件，里面的 `.monospacedDigit()` 是它自己的字阶定义。
MONO_SCALE_FILES = (SCALE_FILE, "finance/SnippetStyle.swift")

# 就地豁免标记（第 3、5 两条的出口，见文件头）。tag 决定它豁免哪一条：
#   · `glass-toolbar` → ⑤（toolbar 里那颗系统自己配黑字的玻璃钮）
#   · `scale-def`     → ③（字阶**定义**点，如 widget 自己那把 `WidgetMetrics`）
INLINE_WAIVER = re.compile(r"//\s*ui-discipline:\s*(\S+)\s*(.*)")

RULES = {
    # ① 已废弃的 12pt 档。三条边界，每条都是校准时真的假阳过一次：
    #   · `(?!2)` 把现役的 `.caption2`（= `DS.Font.micro`）摘出去；
    #   · 前面的负向回顾把**属性访问**摘出去（`self.caption` / `value.caption` ——
    #     `StatBlock` 有一格参数就叫 `caption`，它与字号档毫无关系）；
    #   · `\b` 收尾，免得吃到别的以 caption 开头的名字。
    "caption": re.compile(r"(?<![A-Za-z0-9_)\]])\.caption(?!2)\b"),
    # ② 写死点数。
    "system-size": re.compile(r"\.system\(\s*size\s*:"),
    # ③ 调用点手挂等宽。
    "monospacedDigit": re.compile(r"\.monospacedDigit\(\)"),
    # ④ 被显式关掉按压反馈的可点面。
    "plain-button": re.compile(r"\.buttonStyle\(\s*\.plain\s*\)"),
    # ⑤ 系统实心底玻璃钮。
    "glassProminent": re.compile(r"\.(?:glassProminent|borderedProminent)\b"),
    # ⑥ 裸写的动画曲线（只许在 `DS.Motion` 里出现）。三支并成一条：曲线构造、
    #    无参 `withAnimation {`、`.animation(.default`。`\s*\(` 吃掉 `.spring (` 这种空格写法；
    #    `Animation.easeOut(` 也命中（匹配的是 `.easeOut(` 那一截）。
    "bare-animation": re.compile(
        r"\.(?:snappy|smooth|bouncy|spring|interactiveSpring|interpolatingSpring"
        r"|easeIn|easeOut|easeInOut|linear)\s*\("
        r"|\bwithAnimation\s*\{"
        r"|\.animation\(\s*\.default\b"),
    # ⑦ 一次性庆祝弹跳。
    "bounce": re.compile(r"\.symbolEffect\(\s*\.bounce\b"),
}

# 第 4 条是**趋势门**：61 是 2026-09-03 打底批当天**本脚本自己数出来的**实数，
# ⛔ 别手填、也别照抄别处的数（定稿组件表上写的 65 是另一套口径数出来的 ——
# 那一次连测试目录一起算了）。页面批每迁走一处就该把它调小。
BASELINE = {"plain-button": 61}

# ⑧ 自绘玻璃。`\s*\(` 紧跟名字：`.glassEffectID(` / `.glassEffectUnion(` / `.glassEffectTransition(`
#    （只在已有玻璃上起作用的配套修饰）与 `GlassEffectContainer` 都不算新落点。
GLASS_EFFECT = re.compile(r"\.glassEffect\s*\(")

# ⑧ 的白名单：(文件, 所在顶层类型) → 处数。⛔ 只在改了 CLAUDE.md 宪章③那句具名例外之后才动它（见文件头第 8 条）。
# 现在是空的：原来登记的两处（`AppLock.swift` 的锁图标、隐私遮罩品牌字）随 App 锁在 2026-11-09 `4fbf3dc3` 一起删了，
# v7 没有 App 锁。以后有新落点，照上面那句先改宪章③再登记。
GLASS_EFFECT_ALLOWED = {}

# 顶层声明（第 0 列起笔）。⑧ 拿它判一处 `.glassEffect(` 落在哪个类型里 ——
# 嵌套类型都是缩进的，归到外层那个顶层类型名下（白名单的粒度本来就只到顶层类型）。
TOP_DECL = re.compile(
    r"^(?:@\w+(?:\([^)]*\))?\s+)*"
    r"(?:(?:private|fileprivate|internal|public|open|final|indirect)\s+)*"
    r"(?:struct|class|enum|extension|actor|protocol)\s+([A-Za-z_]\w*)")


def code_lines(path):
    """产出 (行号, 去掉注释与字符串字面量之后的代码)。

    ⛔ 别退回裸 `grep`：本文件与 `DesignSystem.swift` 的碑文里逐字写着
    `.caption` / `.system(size:)` / `.buttonStyle(.plain)`，裸 grep 会把**禁令本身**
    数成违例（校准时真的这样红过一次）。
    """
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        stripped = raw.lstrip()
        if stripped.startswith("//"):
            yield lineno, "", raw
            continue
        # 去掉行尾注释：只在**引号之外**的 `//` 处切。
        code, in_str, i = "", False, 0
        while i < len(raw):
            ch = raw[i]
            if ch == '"' and (i == 0 or raw[i - 1] != "\\"):
                in_str = not in_str
                code += ch
            elif not in_str and ch == "/" and i + 1 < len(raw) and raw[i + 1] == "/":
                break
            else:
                code += ch
            i += 1
        # 再把字符串字面量整段挖空（保留引号，位置不重要 —— 只数计数）。
        code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', code)
        yield lineno, code, raw


def accent_chain(lines, index):
    """同一条修饰链；注释不切断链，下一条 View/声明会切断。"""
    start, end = index, index
    while start > 0:
        code = lines[start - 1][1].strip()
        if code and not code.startswith("."):
            break
        start -= 1
    depth = 0
    for cursor in range(index + 1, len(lines)):
        code = lines[cursor][1].strip()
        if code and not code.startswith(".") and depth <= 0:
            break
        depth += code.count("(") - code.count(")")
        end = cursor
    return "\n".join(row[1] for row in lines[start:end + 1])


def is_diagnostic_call(stmt):
    """只豁免完整的一次诊断调用，不放过同句后接的用户文案。"""
    source = stmt.strip()
    prefix = "LedgerDiagnostics.step("
    if not source.startswith(prefix):
        return False
    depth, quoted, escaped = 1, False, False
    for index in range(len(prefix), len(source)):
        ch = source[index]
        if escaped:
            escaped = False
            continue
        if ch == "\\" and quoted:
            escaped = True
        elif ch == '"':
            quoted = not quoted
        elif not quoted:
            depth += (ch == "(") - (ch == ")")
            if depth == 0:
                return not source[index + 1:].strip()
    return False


def error_copy_issues(stmt):
    issues = []
    if ".localizedDescription" in stmt and not is_diagnostic_call(stmt):
        issues.append("用户可见路径使用 localizedDescription；使用本地化错误文案")
    # 这四个是 LedgerIntentError 当前的 String 关联值；参数/用户数据传变量，不烤死中文。
    if re.search(r'(?:LedgerIntentError\s*\.\s*|\.\s*)'
                 r'(?:modelUnavailable|aiFailed|amountUnparseable|amountIsZero)'
                 r'\s*\(\s*"[^"\n]*[\u3400-\u9fff]', stmt):
        issues.append("错误枚举关联值含直接写死的中文")
    return issues


def scan_error_copy(root):
    # 复用金额检查的续行/括号口径；不合并两份 view-chain 判据。
    spec = importlib.util.spec_from_file_location("money_statements", Path(__file__).with_name("check-money-locale.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    issues = []
    for folder in ROOTS:
        for path in sorted((root / folder).rglob("*.swift")):
            for lineno, statement in module.statements(path):
                for reason in error_copy_issues(statement):
                    issues.append(f"{path.relative_to(root)}:{lineno} {reason}")
    return issues


def glass_sites_in(rel, lines):
    """⑧：一份文件里每一处 `.glassEffect(` 落在哪个顶层类型里 → [(文件, 顶层类型, 行号)]。

    `lines` 是 `code_lines` 的产出（注释行的 code 是空串、字符串字面量已挖空），
    所以碑文与文案里写着的 `.glassEffect(` 不算落点。顶层类型 = 最近一行**第 0 列起笔**的声明。
    """
    owner, sites = "<文件顶层>", []
    for lineno, code, _ in lines:
        if code[:1].strip():
            decl = TOP_DECL.match(code)
            if decl:
                owner = decl.group(1)
        for _ in GLASS_EFFECT.finditer(code):
            sites.append((rel, owner, lineno))
    return sites


def glass_effect_issues(sites, allowed=None):
    """⑧ 的判据：`sites` = [(文件, 顶层类型, 行号)]，对照白名单出问题清单（空 = 满足）。

    多了少了都红（理由见文件头第 8 条）。报文带行号只是为了好找 —— 判据本身不看行号。
    """
    allowed = GLASS_EFFECT_ALLOWED if allowed is None else allowed
    found = {}
    for rel, owner, lineno in sites:
        found.setdefault((rel, owner), []).append(lineno)
    issues = []
    for (rel, owner), linenos in sorted(found.items()):
        where = f"{rel}:{','.join(str(n) for n in linenos)}"
        if (rel, owner) not in allowed:
            issues.append(f"{where} `{owner}` 里的 `.glassEffect(` 不在白名单（宪章③：内容层禁玻璃；"
                          f"确属导航 / 控件层就先改宪章③与 `GLASS_EFFECT_ALLOWED`）")
        elif len(linenos) != allowed[(rel, owner)]:
            issues.append(f"{where} `{owner}` 白名单登记 {allowed[(rel, owner)]} 处、实数 {len(linenos)} 处")
    for (rel, owner), count in sorted(allowed.items()):
        if (rel, owner) not in found:
            issues.append(f"白名单过期：{rel} `{owner}` 登记 {count} 处、实数 0 处 —— "
                          f"连 CLAUDE.md 宪章③那句具名例外一起改")
    return issues


def scan(root):
    hits = {name: [] for name in RULES}
    glass_missing, waivers, scale_defs, glass_sites = [], [], [], []
    for r in ROOTS:
        base = root / r
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            rel = str(path.relative_to(root))
            lines = list(code_lines(path))
            raws = [raw for _, _, raw in lines]
            glass_sites += glass_sites_in(rel, lines)
            for idx, (lineno, code, raw) in enumerate(lines):
                for name, pattern in RULES.items():
                    if name == "monospacedDigit" and rel in MONO_SCALE_FILES:
                        continue          # 字阶自己是定义点，不是调用点
                    if name == "bare-animation" and rel == SCALE_FILE:
                        continue          # 动效 token 自己是定义点，不是调用点
                    if rel.startswith(V7_DIR) and name in V7_EXEMPT_RULES:
                        continue          # v7 照稿图做，②③⑥ 不查
                    found = list(pattern.finditer(code))
                    if not found:
                        continue
                    # ③ 的就地出口：字阶定义点（见文件头）。窗口口径同 ⑤：同行或相邻两行。
                    if name == "monospacedDigit":
                        window = "\n".join(raws[max(0, idx - 2):idx + 3])
                        waiver = INLINE_WAIVER.search(window)
                        if waiver and waiver.group(1) == "scale-def":
                            scale_defs.append((f"{rel}:{lineno}", waiver.group(2).strip()))
                            continue
                    for _ in found:
                        hits[name].append(f"{rel}:{lineno}")
                # ⑤ 的配对判据：同一条修饰链里有 `.onAccentLabel()`。
                if RULES["glassProminent"].search(code):
                    window = "\n".join(raws[max(0, idx - 2):idx + 3])
                    waiver = INLINE_WAIVER.search(window)
                    if ".onAccentLabel()" in accent_chain(lines, idx):
                        pass
                    elif waiver and waiver.group(1) == "glass-toolbar":
                        waivers.append((f"{rel}:{lineno}", waiver.group(2).strip()))
                    else:
                        glass_missing.append(f"{rel}:{lineno}")
    return hits, glass_missing, waivers, scale_defs, glass_sites


def selftest():
    """判据自检 —— 每一条都写成「该数的」与「不该数的」一对。"""
    cases = [
        ("caption", ".font(.caption)", 1),
        ("caption", ".font(.caption2)", 0),          # 现役档，⛔ 别误伤
        ("caption", ".font(DS.Font.micro)", 0),
        ("caption", "self.caption = caption", 0),     # 属性访问，⛔ 别误伤
        ("caption", "@ScaledMetric(relativeTo: .caption)", 1),
        ("system-size", ".system(size: 12)", 1),
        ("system-size", ".system(.footnote)", 0),
        ("monospacedDigit", ".monospacedDigit()", 1),
        ("monospacedDigit", "DS.Font.metaNum", 0),
        ("monospacedDigit", "WidgetMetrics.circularAmount", 0),
        ("plain-button", ".buttonStyle(.plain)", 1),
        ("plain-button", ".buttonStyle(PressableRowStyle(reduceMotion: r))", 0),
        ("glassProminent", ".buttonStyle(.glassProminent)", 1),
        ("glassProminent", ".buttonStyle(.borderedProminent)", 1),
        ("bare-animation", ".animation(.snappy(duration: 0.2), value: x)", 1),
        ("bare-animation", "Animation.easeOut(duration: 0.25)", 1),
        ("bare-animation", "withAnimation { x = 1 }", 1),
        ("bare-animation", ".animation(.default, value: x)", 1),
        ("bare-animation", "withAnimation(DS.Motion.fade) { x = 1 }", 0),
        ("bare-animation", ".animation(DS.Motion.number, value: x)", 0),
        ("bare-animation", "LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom)", 0),
        ("bounce", ".symbolEffect(.bounce, options: .nonRepeating, value: t)", 1),
        ("bounce", ".symbolEffect(.wiggle, value: t)", 0),
        ("bounce", ".contentTransition(.symbolEffect(.replace))", 0),
    ]
    bad = []
    assert error_copy_issues('Text(error.localizedDescription)')
    assert not error_copy_issues('LedgerDiagnostics.step("Import: \\(error.localizedDescription)")')
    assert error_copy_issues('throw LedgerIntentError.aiFailed("识别没跑通")')
    assert not error_copy_issues('throw LedgerIntentError.aiFailed(reason)')
    assert not error_copy_issues('throw LedgerIntentError.aiFailed("recognition failed")')
    assert ".onAccentLabel()" in accent_chain(
        [(1, ".buttonStyle(.borderedProminent)", ""), (2, "", "// reason"),
         (3, ".onAccentLabel()", "")], 0)
    assert ".onAccentLabel()" not in accent_chain(
        [(1, ".buttonStyle(.borderedProminent)", ""), (2, "Text(\"other\")", ""),
         (3, ".onAccentLabel()", "")], 0)
    assert error_copy_issues('LedgerDiagnostics.step(error.localizedDescription); Text(error.localizedDescription)')
    for name, snippet, want in cases:
        got = len(RULES[name].findall(snippet))
        if got != want:
            bad.append(f"{name} / {snippet!r}：期望 {want}，实际 {got}")
    return len(cases) + 8 + selftest_glass_effect(bad), bad


def selftest_glass_effect(bad):
    """⑧ 的自检（2026-10-13 GR-2）：正则、顶层类型归属、白名单判据、端到端四层，每层都有正负对照。
    失败写进 `bad`，返回例数。"""
    n = 0
    # ① 正则：新落点要数；只在已有玻璃上起作用的配套修饰、容器、系统按钮样式不数。
    for snippet, want in [
        (".glassEffect(.regular, in: .circle)", 1),
        (".glassEffect()", 1),
        (".glassEffect (.regular.interactive())", 1),
        ('.glassEffectID("lock", in: namespace)', 0),
        (".glassEffectUnion(id: 1, namespace: ns)", 0),
        ("GlassEffectContainer(spacing: 8) {", 0),
        (".buttonStyle(.glass)", 0),
    ]:
        n += 1
        got = len(GLASS_EFFECT.findall(snippet))
        if got != want:
            bad.append(f"⑧ 正则 / {snippet!r}：期望 {want}，实际 {got}")
    # ② 顶层声明：第 0 列起笔才算；缩进的嵌套类型不改归属。
    for line, want in [
        ("private struct AppLockOverlayColumn: View {", "AppLockOverlayColumn"),
        ("struct AppLockContainer<Content: View>: View {", "AppLockContainer"),
        ("@MainActor final class AppLockShield {", "AppLockShield"),
        ("extension View {", "View"),
        ("    struct Nested: View {", None),
        ("let structure = 1", None),
    ]:
        n += 1
        m = TOP_DECL.match(line) if line[:1].strip() else None
        got = m.group(1) if m else None
        if got != want:
            bad.append(f"⑧ 顶层声明 / {line!r}：期望 {want}，实际 {got}")
    # ③ 白名单判据：恰好等于白名单 → 零问题（正对照）；新落点 / 同类型多一处 / 白名单过期 → 各报一条（负对照）。
    allowed = {("a.swift", "Lock"): 1, ("a.swift", "Cover"): 1}
    exact = [("a.swift", "Lock", 10), ("a.swift", "Cover", 20)]
    n += 1
    if glass_effect_issues(exact, allowed):
        bad.append(f"⑧ 白名单正对照：恰好等于白名单却报了 {glass_effect_issues(exact, allowed)}")
    for label, sites in [("新落点", exact + [("b.swift", "SectionCard", 5)]),
                         ("同类型多一处", exact + [("a.swift", "Cover", 21)]),
                         ("白名单过期", exact[:1])]:
        n += 1
        if len(glass_effect_issues(sites, allowed)) != 1:
            bad.append(f"⑧ 白名单负对照「{label}」：期望恰好 1 条，实际 {glass_effect_issues(sites, allowed)}")
    # ④ 端到端：一段假源码走 `code_lines` 同一口径 —— 注释与字符串里的 `.glassEffect(` 不算，
    #    真落点归到各自的顶层类型（嵌套类型归外层）。
    sample = "\n".join([
        "struct Card: View {",                                        # 1
        "    var body: some View {",                                  # 2
        "        // .glassEffect(.regular)  注释不算",                   # 3
        '        Text(".glassEffect(").glassEffect(.regular, in: .capsule)',  # 4：字符串不算、链上那处算
        "    }",                                                      # 5
        "    struct Inner: View {",                                   # 6
        "        var body: some View { Color.clear.glassEffect() }",  # 7：嵌套 ⇒ 仍归 Card
        "    }",                                                      # 8
        "}",                                                          # 9
        "private struct AppLockOverlayColumn: View {",                # 10
        '    var body: some View { Image(systemName: "lock").glassEffect(.regular, in: .circle) }',  # 11
        "}",                                                          # 12
    ])
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "Sample.swift"
        path.write_text(sample, encoding="utf-8")
        got = glass_sites_in("Sample.swift", list(code_lines(path)))
    want = [("Sample.swift", "Card", 4), ("Sample.swift", "Card", 7),
            ("Sample.swift", "AppLockOverlayColumn", 11)]
    n += 1
    if got != want:
        bad.append(f"⑧ 端到端：期望 {want}，实际 {got}")
    n += 1
    if not glass_effect_issues(got, {("Sample.swift", "AppLockOverlayColumn"): 1}):
        bad.append("⑧ 端到端负对照：`Card` 里两处不在白名单却没报")
    return n


def main():
    root = Path(__file__).resolve().parent.parent
    if "--root" in sys.argv:
        root = Path(sys.argv[sys.argv.index("--root") + 1]).resolve()
    # ⭐ 2026-09-06 验收轮 6（r6-M01）：**默认就挡**。
    # 打底那天①②③ 在仓库上是 13 / 2 / 5，所以那一批只报数（「一道恒红的门等于没有门」）；
    # 本批把三条都收到 0（`WidgetMetrics` 那两处走就地 `scale-def` 标记），门就该真的关上。
    # `--report-only` 是复跑旧 commit 时的出口（配 `--root`），⛔ 不是给新改动开的后门。
    enforce = "--report-only" not in sys.argv
    show = "--list" in sys.argv

    n_cases, selftest_failures = selftest()
    hits, glass_missing, waivers, scale_defs, glass_sites = scan(root)
    glass_issues = glass_effect_issues(glass_sites)

    print(f"UI 纪律计数（{root}，扫 {'、'.join(ROOTS)}；判据自检 {n_cases} 例）")
    labels = {
        "caption": "① `.caption`（12pt 已废弃档，目标 0）",
        "system-size": "② `.system(size:)`（宪章⑥，目标 0）",
        "monospacedDigit": "③ 调用点手挂 `monospacedDigit`（目标 0，字阶文件豁免）",
        "plain-button": f"④ `.buttonStyle(.plain)`（只减不增，基数 {BASELINE['plain-button']}）",
        "glassProminent": "⑤ `.glassProminent` / `.borderedProminent`（每处必须挂 `.onAccentLabel()`）",
        "bare-animation": "⑥ 裸写的动画曲线 / 裸默认动画（只许在 `DS.Motion` 里，目标 0）",
        "bounce": "⑦ `.symbolEffect(.bounce`（庆祝动效收成零处，目标 0）",
    }
    for name in ["caption", "system-size", "monospacedDigit", "plain-button", "glassProminent",
                 "bare-animation", "bounce"]:
        print(f"  {labels[name]}：{len(hits[name])} 处")
        if show:
            for site in hits[name]:
                print(f"      – {site}")
    print(f"  ⑤ 里漏挂 `.onAccentLabel()` 的：{len(glass_missing)} 处")
    if show or glass_missing:
        for site in glass_missing:
            print(f"      – {site}")
    if scale_defs:
        print(f"  ③ 就地登记的字阶定义（`// ui-discipline: scale-def`）：{len(scale_defs)} 处")
        for site, why in scale_defs:
            print(f"      – {site}  {why}")
    if waivers:
        print(f"  ⑤ 就地登记的例外（`// ui-discipline: glass-toolbar`）：{len(waivers)} 处")
        for site, why in waivers:
            print(f"      – {site}  {why}")
    print(f"  ⑧ 自绘玻璃 `.glassEffect(`（只许落在白名单，登记 {sum(GLASS_EFFECT_ALLOWED.values())} 处）："
          f"{len(glass_sites)} 处")
    for rel, owner, lineno in glass_sites:
        print(f"      – {rel}:{lineno}  `{owner}`")

    failures = []
    failures += scan_error_copy(root)
    if selftest_failures:
        failures += [f"判据自检不通过：{x}" for x in selftest_failures]
    for name in ["caption", "system-size", "monospacedDigit", "bare-animation", "bounce"]:
        if hits[name]:
            failures.append(f"{labels[name]} 仍有 {len(hits[name])} 处")
    if len(hits["plain-button"]) > BASELINE["plain-button"]:
        failures.append(
            f"`.buttonStyle(.plain)` 从基数 {BASELINE['plain-button']} 涨到 "
            f"{len(hits['plain-button'])} —— 这一条只减不增")
    if glass_missing:
        failures.append(f"{len(glass_missing)} 处 `.glassProminent` 漏挂 `.onAccentLabel()`")
    failures += [f"⑧ {x}" for x in glass_issues]

    if not failures:
        print("\n✓ 八条 UI 规则与两道错误文案护栏全部满足。")
        return 0
    if not enforce:
        # `--report-only`：只报数（复跑旧 commit 用）。
        print(f"\n⚠️ {len(failures)} 条未达标（`--report-only` 只报数、不挡）：")
        for f in failures:
            print(f"    · {f}")
        return 0
    print(f"\n✗ UI 纪律不通过（{len(failures)} 条）：")
    for f in failures:
        print(f"    · {f}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
