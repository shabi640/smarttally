#!/usr/bin/env python3
"""设置面控件 ↔ AI 能力归属检查 —— J1「设置页每一个控件都接 AI 能力或写下豁免」的机检读者。

## 它补的是哪一半

`scripts/check-capability-registry.py` 只认**存储键**（`@AppStorage(…)`）：源码里冒出一个注册表
不认识的键就红。可设置页上有一大半控件**根本不碰存储键** —— 导出 / 导入 / 评分 / 打赏 / 拷贝诊断 /
外链 / 推一页 —— 按键扫描对它们是瞎的（`docs/ai-coverage-closure-2026-09-02.md` 第 1 行那句
「J1 仍仅量存储键而非每个控件」说的就是这件事）。本脚本按**控件**数：设置页（`finance/SettingsView.swift`
整个文件，含同文件里的预算 / 目标 sheet、月周期选择页、导出页、诊断行）与三个只能从设置页进的子页
（`ShortcutSetupView` / `LedgerImportPicker` / `TipJarSheet`）上的每一个控件，都必须落在下面三档之一：

  · `CONTROLS`        —— 这个控件做的事，AI 有一条能力也做得到（列出 `CapabilityKey`）；
  · `EXEMPT_CONTROLS` —— **显式豁免 + 写下理由**（离开 App、付款、由人选去向、纯界面展开…）；
  · 关闭弹窗类        —— `role: .cancel / .close`，或标题是「好 / 取消 / 完成」：统一一条理由
                        （它们只关掉一层呈现，不改任何东西）。

## 断言（逐条照 `check-capability-registry.py` 的姿势）

  ⑤ 扫到的每一个控件都在上面三档里（冒出第四种 → 红；**认不出标题**的控件按「类型::作用域::控件种类」
     落一个结构身份，同样要登记 —— ⛔ 认不出就放过 = 给这道门开一个「换个写法就绕过去」的口子）；
  ⑥ 两张表里的每一行都还对得上源码里一个活的控件（⛔ 不留假名单）；
  ⑦ 表里点名的每条能力都真的在 `CapabilityKey` 枚举里；
  ⑧ 归 `featureGuide` 的那几行（推一页 / 极速记账），它们的落点在 `FeatureCatalog` 里真的有一条
     `destination: .<落点>` 的条目（「带我去」到得了那一页）。

`--census` 打印 J1 的分数：「J1 控件 = N 个（A 个有能力 / B 个显式豁免 / C 个关闭弹窗）」+ 逐条 file:line。
`--self-test` 跑判据自检（合成源码片段，正负对照各几例；不读仓库）。

## 边界（如实写）

  · 只认**语法上**的控件调用点：`Toggle( / Picker( / Button( / Button { / Link( / ShareLink( / ShortcutsLink(
    / TextField( / Menu { / HeroButton( / …` 与本页两个 helper（`pushRow( / menuValueRow(`，它们自己函数体里
    那颗通用 `Button` / `Menu` 不重复计）。`.swipeActions` / `.contextMenu` 里的按钮同样会被扫到。
  · 标题取控件自身表达式内、最多 `SPAN` 行的第一个非赋值 `L("中文", …)`；括号配平、
    下一个控件/声明都会截断窗口。无标题控件用结构身份，⛔ 不借相邻视图/属性的 L()。
  · 「有能力」是**人登记的归属**，不是自动推断：机检保证的是「每个控件都被人看过一遍、写下了归属」，
    ⛔ 不保证那条能力真的做得了同一件事 —— 那一半由 `CapabilityRegistryTests` 与评测台各自守着。
  · ⛔ 不改任何 Swift / UI：本脚本不需要、也不许为它给 SettingsView 加 accessibilityIdentifier 或修饰符
    （设置页因 SwiftUI 类型深度在真机上崩过，一次修饰符约加一层）。

用法：
    python3 scripts/check-settings-capability.py             # 仓根跑，退出码 0/1
    python3 scripts/check-settings-capability.py --census    # 顺带打印 J1 分数与逐条归属
    python3 scripts/check-settings-capability.py --root DIR  # 对着别的目录跑（负对照用）
    python3 scripts/check-settings-capability.py --self-test # 判据自检
"""

import re
import sys
from pathlib import Path

# 设置页 + 三个只能从设置页进的子页（plan：J1 的射程；功能库 / 周期账 / 分类等**另有入口**的页不在这里）。
SCOPE_FILES = [
    "finance/SettingsView.swift",
    "finance/ShortcutSetupView.swift",
    "finance/LedgerImportPicker.swift",
    "finance/TipJarSheet.swift",
]
REGISTRY = "finance/Services/Customization/CapabilityRegistry.swift"
CATALOG = "finance/Services/Customization/FeatureCatalog.swift"

CONTROL_KINDS = ("Toggle", "Picker", "Button", "Link", "ShareLink", "ShortcutsLink", "TextField",
                 "SecureField", "Menu", "Stepper", "DatePicker", "PasteButton", "ColorPicker", "Slider",
                 "HeroButton", "NavigationLink")
CONTROL = re.compile(r'(?<![\w.])(' + "|".join(CONTROL_KINDS) + r')\s*[({]')
HELPER_CALL = re.compile(r'(?<![\w.])(pushRow|menuValueRow)\s*\(')
# 本页两个 helper：调用点算控件，函数体里那颗通用 Button / Menu 不重复计。
HELPER_BODIES = {"pushRow", "menuValueRow"}
L_ZH = re.compile(r'(?<![\w.])L\(\s*"((?:[^"\\]|\\.)*)"')
ROUTE = re.compile(r'route:\s*\.(\w+)')
ROLE_DISMISS = re.compile(r'role:\s*\.(?:cancel|close)\b')
DISMISS_TITLES = {"好", "取消", "完成"}
SPAN = 14
TYPE_DECL = re.compile(r'^\s*(?:@\w+\s+)*(?:(?:private|fileprivate|internal|public|final|indirect)\s+)*'
                       r'(?:struct|enum|class|actor|extension)\s+(\w+)')
SCOPE_DECL = re.compile(r'^\s*(?:@\w+(?:\([^)]*\))?\s+)*'
                        r'(?:(?:private|fileprivate|internal|public|static|final|override|nonisolated|mutating)\s+)*'
                        r'(?:func\s+(\w+)|var\s+(\w+)\s*:)')
STRING_LIT = re.compile(r'"(?:[^"\\]|\\.)*"')
CASE_LINE = re.compile(r'^\s*case\s+(\w+)\s*$')

# SettingsView 的推页落点 → FeatureCatalog 的 `FeatureDestination`（名字不完全同名，逐条对照；⑧ 读它）。
ROUTE_TO_DESTINATION = {
    "recurring": "recurringTemplates",
    "categories": "categories",
    "categoryRules": "categoryRules",
    "moduleLibrary": "moduleLibrary",
    "taxTagged": "taxTagged",
    "tutorial": "tutorial",
}
# 不经 pushRow、却同样归 featureGuide 的控件（⑧ 也读它）：身份 → FeatureDestination。
FEATURE_GUIDE_EXTRA_DESTINATIONS = {
    "SettingsView::极速记账": "shortcutSetup",
}

# ———————————————————————————————————————————————————————————————————————————————
# 有能力的控件：身份（类型::标题 / 类型::作用域::控件种类）→ [CapabilityKey]。
# ⚠️ 归属是人登记的（碑在文件头「边界」第三条）：每一行的意思是「这个控件做的那件事，AI 那条能力也做得到」。
CONTROLS = {
    # —— 记账方式 / 通用设置
    "SettingsView::主要币种": ["homeCurrencySet"],            # menuValueRow + 里面那颗 Picker
    "SettingsView::刷卡记账回执": ["walletReceiptEnable", "walletReceiptDisable"],
    "SettingsView::紧凑排列": ["rowDensitySet"],
    "SettingsView::金额模糊": ["amountBlurEnable", "amountBlurDisable"],
    "SettingsView::显示 ≈ 符号": ["approxSymbolEnable", "approxSymbolDisable"],
    "SettingsView::回顾 AI 短评": ["reviewRemarkEnable", "reviewRemarkDisable"],
    "SettingsView::小组件柱子": ["widgetBarsSet"],            # menuValueRow + Picker
    "SettingsView::语言": ["appLanguageSet"],                  # menuValueRow + Picker
    "SettingsView::App 锁": ["appLockEnable", "appLockDisable"],
    "SettingsView::重新验证": ["appLockGrace"],                # menuValueRow + Picker
    # —— 月周期：设置页那一行推一页，那一页里每个日子一颗按钮（标题是 `MonthPeriod.settingsValueText`，非 L()）
    "SettingsView::月周期": ["monthPeriodSet"],
    "MonthPeriodPickerView.optionRow::Button": ["monthPeriodSet"],
    # —— 预算 / 存钱目标：设置页那一行弹 sheet；sheet 里输入框、确认、「关闭」三件
    #    ⚠️ 2026-10-19（B063 · toolbar-titles，裁定 325 / 326）：确认钮从文字「设定」换成了无字 ✓
    #    （`Button(role: .confirm)`，没有 L() 标题）⇒ 按结构身份 `<类型>.body::Button` 登记；
    #    同一作用域里的 ✕（`role: .close`）归关闭弹窗类，不占这一格。
    "SettingsView.budgetRow::Button": ["budgetSet", "budgetClear"],
    "BudgetSheet.body::TextField": ["budgetSet"],
    "BudgetSheet.body::Button": ["budgetSet"],
    "BudgetSheet::关闭预算": ["budgetClear"],
    "SavingsGoalSheet.body::TextField": ["savingsGoalSet"],
    "SavingsGoalSheet.body::Button": ["savingsGoalSet"],
    "SavingsGoalSheet::关闭目标": ["savingsGoalClear"],
    # —— 数据：导出 / 导入 / 诊断
    "SettingsView::导出账本": ["exportLedger"],
    "SettingsView::完整备份（JSON）": ["exportLedger"],
    "SettingsView::表格（CSV）": ["exportLedger"],
    "SettingsView::导入备份": ["importLedger"],
    "PresentationLayer::重新选一个文件": ["importLedger"],    # 导入回执那张 alert 上的「换一份文件」
    "SettingsView::清除": ["diagnosticsClear"],
    # —— 推一页的那几行 + 极速记账：AI 的 `featureGuide`（「带我去」）落得到同一页（⑧ 核对落点）
    "SettingsView::周期账": ["featureGuide"],
    "SettingsView::分类管理": ["featureGuide"],
    "SettingsView::分类规则": ["featureGuide"],
    "SettingsView::功能库": ["featureGuide"],
    "SettingsView::税务标记": ["featureGuide"],
    "SettingsView::使用教程": ["featureGuide"],
    "SettingsView::极速记账": ["featureGuide"],
}

# 豁免：**不是**AI 该替用户做的事。每条都得写清为什么，⛔ 别为了让脚本变绿往这里加。
EXEMPT_CONTROLS = {
    "SettingsView::记账助手":
        "这一行推的就是 AI 页面本身（记账助手）——给 AI 一个「打开 AI」的能力是空转。",
    "SettingsView::联系与反馈":
        "外链（mailto:）：离开 App，由人决定发不发。",
    "SettingsView::隐私政策":
        "外链：离开 App 去浏览器。",
    "SettingsView::汇率来源：ExchangeRate-API":
        "外链：离开 App 去浏览器。",
    "SettingsView::给 Smart Tally 评分":
        "已裁定不给 AI 评分权（系统评分浮层只该由人按；`reviewPrompt.successfulEntryCount` 同一条理由）。",
    "SettingsView::打赏开发者":
        "涉及付款（打赏页），⛔ AI 不碰付款入口。",
    "ExportedSheet::分享或存到「文件」":
        "系统分享面板：去向（存到文件 / 发给谁）由人选。AI 的 `exportLedger` 做到「生成文件」为止。",
    "SettingsView::拷贝诊断详情":
        "只是把诊断文本写进剪贴板 —— 没有状态可改，AI 代按也不产生任何结果。",
    "SettingsView::诊断信息":
        "诊断那一段的展开 / 收起：纯界面展开，不改任何东西。",
    "LedgerImportPreview::只恢复账本":
        "导入预览里的二选一：`importLedger` 是 `.interactive` 能力，恢复到什么程度由人在这一页定。",
    "LedgerImportPreview::恢复账本和设置":
        "同上（导入预览里的二选一，由人选）。",
    # —— 快捷指令设置页（只能从「极速记账」进）。AI 在这一页唯一做得到的是 `shortcutLinkReset`（把链接恢复成
    #    官方那一个编译期常量），而这一页上**没有**一颗「恢复官方链接」的控件 —— 下面每一颗都是离开 App、
    #    自由 URL 或纯展开，逐条写理由。
    "ShortcutSetupView.builtInShortcutsSection::ShortcutsLink":
        "系统「快捷指令」按钮（`ShortcutsLink`）：离开 App 去「快捷指令」。",
    "ShortcutPrimaryAction::一键添加记账流程":
        "用 iCloud 链接打开「快捷指令」添加流程：离开 App，添加那一步只能由人在「快捷指令」里点。",
    "ShortcutPrimaryAction::重新设置链接":
        "进入粘贴自定义 iCloud 链接的那一屏：自由 URL 没有可校验的值域（`shortcutLinkReset` 只给恢复官方链接一个方向）。",
    "ShortcutPrimaryAction::设置一键添加（首次）":
        "同上：首次进入粘贴链接那一屏（自由 URL，由人粘贴）。",
    "SetUpAnywayFold::仍然要配这条快捷指令":
        "折叠段的展开 / 收起：纯界面展开。",
    "LinkSetupSheet.body::TextField":
        "自定义 iCloud 链接的输入框（自由 URL）。",
    "LinkSetupSheet::粘贴":
        "从剪贴板粘贴自定义链接（自由 URL，由人决定贴什么）。",
    # ⚠️ 2026-10-19（B063 · toolbar-titles，裁定 327）：保存从文字钮换成无字 ✓（`Button(role: .confirm)`），
    #    没有 L() 标题 ⇒ 按结构身份登记；理由一个字没变。
    "LinkSetupSheet.body::Button":
        "保存人工粘贴的自定义链接（自由 URL）。",
    "ManualStepsFold::手动创建快捷指令":
        "手动搭建步骤的展开 / 收起：纯界面展开。",
    "ManualStepsFold::打开快捷指令去搭":
        "离开 App 去「快捷指令」手动搭流程。",
    "TipJarSheet.tierRow::Button":
        "打赏页每一档的购买按钮：涉及付款，⛔ AI 不碰。",
}

DISMISS_REASON = "关闭弹窗类（role .cancel/.close 或标题「好 / 取消 / 完成」）：只关掉一层呈现，不改任何东西。"


def strip_comment(raw):
    """去掉行尾 `//` 注释（字符串里的 `//` 不算）。整行注释返回空串。"""
    if raw.strip().startswith("//"):
        return ""
    out, i, in_str = [], 0, False
    while i < len(raw):
        ch = raw[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < len(raw):
                out.append(raw[i + 1]); i += 2; continue
            if ch == '"':
                in_str = False
        else:
            if raw.startswith("//", i):
                break
            if ch == '"':
                in_str = True
            out.append(ch)
        i += 1
    return "".join(out)


def mask_strings(line):
    """抹字符串但保留偏移，供控件起点与括号配平共用。"""
    return STRING_LIT.sub(lambda m: " " * len(m.group()), line)


def control_window(lines, idx, start):
    """只看这一颗控件的调用/尾随闭包，不越过它去借同一容器或下一属性的文案。"""
    window = []
    parens = braces = brackets = 0
    opened = False
    for j in range(idx, min(idx + SPAN, len(lines))):
        masked = mask_strings(lines[j])
        if j > idx and (CONTROL.search(masked) or HELPER_CALL.search(masked)
                        or TYPE_DECL.match(masked) or SCOPE_DECL.match(masked)):
            break
        part = lines[j][start:] if j == idx else lines[j]
        window.append(part)
        code = mask_strings(part)
        opened |= any(c in code for c in "({[")
        parens += code.count("(") - code.count(")")
        braces += code.count("{") - code.count("}")
        brackets += code.count("[") - code.count("]")
        if opened and parens <= 0 and braces <= 0 and brackets <= 0:
            # Swift 允许尾随闭包/label 从下一行起。只延续这些语法，不吃相邻 Text/属性。
            following = next((mask_strings(line).strip()
                              for line in lines[j + 1:min(idx + SPAN, len(lines))]
                              if line.strip()), "")
            if re.match(r"^(?:label\s*:\s*)?\{", following):
                continue
            break
    return window


def scan_source(text, rel="<memory>"):
    """一份 Swift 源码 → [(行号, 身份, 种类, 标题或 None, 是否关闭弹窗, route)]。

    作用域靠一条声明栈 + 括号深度（字符串先抹掉）：每条声明记下它所在的深度，`{` 开过之后深度
    回到那一层就出栈；没开 `{` 的声明（存储属性 / 参数折行还没到 `{` 的签名）在同深度来下一条声明时丢弃。
    """
    lines = [strip_comment(raw) for raw in text.splitlines()]
    sites = []
    stack, depth = [], 0          # 每格：[种类("type"/"scope"), 名字, 深度, 已开 `{`]

    def current():
        type_name, scope = "<file>", None
        for kind_, name, _, _ in stack:
            if kind_ == "type":
                type_name, scope = name, None
            else:
                scope = name
        return type_name, scope

    for idx, line in enumerate(lines):
        bare = STRING_LIT.sub('""', line)
        m_type = TYPE_DECL.match(bare)
        m_scope = None if m_type else SCOPE_DECL.match(bare)
        if m_type or m_scope:
            while stack and not stack[-1][3] and stack[-1][2] >= depth:
                stack.pop()
            if m_type:
                stack.append(["type", m_type.group(1), depth, False])
            else:
                stack.append(["scope", m_scope.group(1) or m_scope.group(2), depth, False])
        masked = mask_strings(line)
        hits = [(m.start(), m.group(1), "control") for m in CONTROL.finditer(masked)]
        hits += [(m.start(), m.group(1), "helper") for m in HELPER_CALL.finditer(masked)]
        if m_scope and m_scope.group(1) in HELPER_BODIES:
            hits = []   # helper 的定义行本身（`private func pushRow(`）不算调用点
        type_name, scope = current()
        for start, kind, cls in sorted(hits)[:1]:   # 一行最多认一个控件（射程里没有一行两个控件的写法）
            if cls == "control" and scope in HELPER_BODIES:
                continue
            title = None
            route = None
            window = control_window(lines, idx, start)
            joined = "\n".join(window)
            # 标题取第一个**不是赋值右值**的 L()：Toggle 的 setter 里常有一句 `x = L(…)`（弹窗文案，
            # ≈ 符号那颗就是），那不是这颗控件的名字。
            for m in L_ZH.finditer(joined):
                if joined[:m.start()].rstrip().endswith("="):
                    continue
                title = m.group(1)
                break
            r = ROUTE.search(joined)
            if r:
                route = r.group(1)
            identity = f"{type_name}::{title}" if title else f"{type_name}.{scope}::{kind}"
            dismiss = bool(ROLE_DISMISS.search("\n".join(window[:2]))) or title in DISMISS_TITLES
            sites.append((idx + 1, identity, kind, title, dismiss, route))
        # 括号深度（字符串已抹掉）：开过 `{` 的声明在深度回到它那一层时出栈；
        # 外层结束（深度掉到某条声明之下）时连同没开过 `{` 的一并出栈。
        depth += bare.count("{") - bare.count("}")
        for entry in stack:
            if not entry[3] and depth > entry[2]:
                entry[3] = True
        while stack and (depth < stack[-1][2] or (stack[-1][3] and depth <= stack[-1][2])):
            stack.pop()
    return sites


def capability_keys(root):
    path = root / REGISTRY
    if not path.is_file():
        return None
    text = path.read_text(encoding="utf-8")
    body = text.split("enum CapabilityKey", 1)[-1].split("\n}", 1)[0]
    return {m.group(1) for m in (CASE_LINE.match(l) for l in body.splitlines()) if m}


def catalog_destinations(root):
    path = root / CATALOG
    if not path.is_file():
        return None
    return set(re.findall(r'destination:\s*\.(\w+)', path.read_text(encoding="utf-8")))


def check(root):
    failures, sites = [], []
    for rel in SCOPE_FILES:
        path = root / rel
        if not path.is_file():
            failures.append(f"找不到射程里的文件：{rel}（改名 / 搬家就把 SCOPE_FILES 一起改）")
            continue
        for lineno, identity, kind, title, dismiss, route in scan_source(path.read_text(encoding="utf-8"), rel):
            sites.append((f"{rel}:{lineno}", identity, kind, title, dismiss, route))

    keys = capability_keys(root)
    if keys is None:
        failures.append(f"找不到注册表文件：{REGISTRY}")
        keys = set()
    destinations = catalog_destinations(root)
    if destinations is None:
        failures.append(f"找不到功能目录文件：{CATALOG}")
        destinations = set()

    # ⑤ 每个控件都有归属。
    for where, identity, kind, title, dismiss, _ in sites:
        if dismiss or identity in CONTROLS or identity in EXEMPT_CONTROLS:
            continue
        label = f"「{title}」" if title else "（认不出 L() 标题，按结构身份登记）"
        failures.append(
            f"设置面冒出一个没有归属的控件：{identity}\n"
            f"      → {kind}{label} 在 {where}\n"
            f"      → 它要么进 CONTROLS（AI 有一条能力做得到同一件事），要么进 EXEMPT_CONTROLS **并写下为什么不给**。")

    # ⑥ 两张表里的每一行都对得上一个活的控件。
    live = {identity for _, identity, *_ in sites}
    for identity in sorted((set(CONTROLS) | set(EXEMPT_CONTROLS)) - live):
        failures.append(
            f"表里的控件在源码里已经对不上了：{identity}\n"
            f"      → 控件删了 / 改了标题就把这一行一起改，⛔ 别留一份下一个人会照着做判断的假名单。")
    for identity in sorted(set(CONTROLS) & set(EXEMPT_CONTROLS)):
        failures.append(f"同一个控件同时在 CONTROLS 与 EXEMPT_CONTROLS 里：{identity}")

    # ⑦ 点名的能力都在 CapabilityKey 里。
    for identity, caps in sorted(CONTROLS.items()):
        if not caps:
            failures.append(f"{identity} 在 CONTROLS 里却一条能力都没写（没有能力就进豁免表）")
        for cap in caps:
            if cap not in keys:
                failures.append(f"{identity} 指向的能力 `{cap}` 不在 CapabilityKey 里")

    # ⑧ featureGuide 那几行的落点在功能目录里真的有条目。
    routes = {}
    for where, identity, kind, title, dismiss, route in sites:
        if route:
            routes.setdefault(identity, set()).add(route)
    for identity, caps in sorted(CONTROLS.items()):
        if "featureGuide" not in caps:
            continue
        wanted = set()
        if identity in FEATURE_GUIDE_EXTRA_DESTINATIONS:
            wanted.add(FEATURE_GUIDE_EXTRA_DESTINATIONS[identity])
        for route in routes.get(identity, set()):
            if route not in ROUTE_TO_DESTINATION:
                failures.append(f"{identity} 的推页落点 `.{route}` 没在 ROUTE_TO_DESTINATION 里对照到功能目录")
                continue
            wanted.add(ROUTE_TO_DESTINATION[route])
        if not wanted:
            failures.append(f"{identity} 归 featureGuide，却读不出它推向哪一页（没有 route，也不在 FEATURE_GUIDE_EXTRA_DESTINATIONS）")
        for dest in sorted(wanted - destinations):
            failures.append(f"{identity} 归 featureGuide，可功能目录里没有一条 `destination: .{dest}` 的条目 ——「带我去」到不了那一页")

    return failures, sites, keys


def census(sites, root):
    with_cap = [s for s in sites if not s[4] and s[1] in CONTROLS]
    exempt = [s for s in sites if not s[4] and s[1] in EXEMPT_CONTROLS]
    dismiss = [s for s in sites if s[4]]
    print(f"数量词（{root}，本次实数）：")
    print(f"  · J1 控件 = {len(sites)} 个（{len(with_cap)} 个有能力 / {len(exempt)} 个显式豁免 / {len(dismiss)} 个关闭弹窗）")
    print(f"  · 表：CONTROLS {len(CONTROLS)} 行 / EXEMPT_CONTROLS {len(EXEMPT_CONTROLS)} 行")
    for rel in SCOPE_FILES:
        mine = [s for s in sites if s[0].startswith(rel + ":")]
        print(f"  · {rel}：{len(mine)} 个")
        for where, identity, kind, title, dismiss_flag, route in mine:
            if dismiss_flag:
                mark = "关闭弹窗"
            elif identity in CONTROLS:
                mark = "能力 " + "/".join(CONTROLS[identity])
            elif identity in EXEMPT_CONTROLS:
                mark = "豁免"
            else:
                mark = "??"
            print(f"      [{mark}] {where} {kind} {identity}" + (f" → .{route}" if route else ""))


def self_test():
    """判据自检：合成片段，正负对照（⛔ 不读仓库）。"""
    cases = [
        # (说明, 源码, 期望的 [(身份, 是否关闭弹窗)])
        ("Toggle 的标题在 label 闭包里",
         'struct SettingsView: View {\n  var body: some View {\n    Toggle(isOn: $x) {\n      Text(L("金额模糊", "Blur amounts", appLanguage))\n    }\n  }\n}\n',
         [("SettingsView::金额模糊", False)]),
        ("role .cancel ⇒ 关闭弹窗",
         'struct SettingsView: View {\n  var body: some View {\n    Button(L("好", "OK", appLanguage), role: .cancel) { x = nil }\n  }\n}\n',
         [("SettingsView::好", True)]),
        ("pushRow 调用点算控件、定义体里那颗 Button 不算，route 读得出",
         'struct SettingsView: View {\n  var body: some View {\n    pushRow(L("周期账", "Recurring", appLanguage),\n            systemImage: "repeat", route: .recurring)\n  }\n'
         '  private func pushRow(_ title: String,\n                       route: SettingsPushRoute) -> some View {\n    Button {\n      pushRoute = route\n    } label: { Text(title) }\n  }\n}\n',
         [("SettingsView::周期账", False)]),
        ("认不出标题 ⇒ 结构身份（类型.作用域::种类）",
         'struct MonthPeriodPickerView: View {\n  func dayRow(_ day: Int) -> some View {\n    Button {\n      onSelect(day)\n    } label: { Text(MonthPeriod.settingsValueText(day)) }\n  }\n}\n',
         [("MonthPeriodPickerView.dayRow::Button", False)]),
        ("注释里的控件字样不算",
         'struct SettingsView: View {\n  // Toggle(isOn: $x) { Text(L("假的", "Fake", lang)) }\n  var body: some View { EmptyView() }\n}\n',
         []),
        ("字符串里的 `Button(` 不算、`LedgerShortcutLink {` 不算",
         'enum LedgerShortcutLink {\n  static let hint = "Button(this is text)"\n}\n',
         []),
        ("两个控件挨着：前一个不偷后一个的标题",
         'struct SettingsView: View {\n  var body: some View {\n    Button {\n      go()\n    } label: { Image(systemName: "x") }\n    Button(L("清除", "Clear", appLanguage)) { clear() }\n  }\n}\n',
         [("SettingsView.body::Button", False), ("SettingsView::清除", False)]),
        ("LedgerImportPreview 无字关闭钮不能借下一属性的账目数量",
         'struct LedgerImportPreview: View {\n  var body: some View {\n'
         '    NavigationStack {\n      Form { EmptyView() }\n      .toolbar {\n'
         '        ToolbarItem(placement: .cancellationAction) {\n'
         '          Button(role: .close) { dismiss() }\n        }\n      }\n    }\n  }\n'
         '  private var ledgerSection: some View {\n    Section {\n'
         '      LabeledContent(L("账目数量", "Number of entries", lang), value: "3")\n'
         '    }\n  }\n}\n',
         [("LedgerImportPreview.body::Button", True)]),
        ("同一嵌套容器里的后继非控件 L() 也不能借名",
         'struct SettingsView: View {\n  var body: some View {\n    VStack {\n'
         '      Button { go() } label: { Image(systemName: "x") }\n'
         '      Text(L("相邻说明", "Nearby copy", lang))\n    }\n  }\n}\n',
         [("SettingsView.body::Button", False)]),
        ("多行无字 role 钮不借下一个作用域",
         'struct SettingsView: View {\n  var body: some View {\n    Button(\n'
         '      role: .close\n    ) {\n      dismiss()\n    }\n  }\n'
         '  var caption: some View { Text(L("说明", "Caption", lang)) }\n}\n',
         [("SettingsView.body::Button", True)]),
        ("有名 role 控件的直接标题与关闭判据不变",
         'struct SettingsView: View {\n  var body: some View {\n'
         '    Button(L("取消", "Cancel", lang), role: .close) { dismiss() }\n  }\n}\n',
         [("SettingsView::取消", True)]),
        ("有名控件的嵌套 label 仍可取名，action 赋值 L() 不抢名",
         'struct SettingsView: View {\n  var body: some View {\n'
         '    Button {\n      message = L("操作说明", "Action copy", lang)\n'
         '    } label: {\n      HStack { Text(L("清除", "Clear", lang)) }\n    }\n  }\n}\n',
         [("SettingsView::清除", False)]),
        ("有名控件的未标名尾随 label 可从下一行起",
         'struct SettingsView: View {\n  var body: some View {\n'
         '    Button(action: go)\n    { Text(L("清除", "Clear", lang)) }\n  }\n}\n',
         [("SettingsView::清除", False)]),
        ("有名控件的 label: 尾随闭包可从下一行起",
         'struct SettingsView: View {\n  var body: some View {\n'
         '    Button { go() }\n    label: { Text(L("清除", "Clear", lang)) }\n  }\n}\n',
         [("SettingsView::清除", False)]),
    ]
    bad = 0
    for name, src, want in cases:
        got = [(s[1], s[4]) for s in scan_source(src)]
        ok = got == want
        bad += 0 if ok else 1
        print(("  ✓ " if ok else "  ✗ ") + name + ("" if ok else f"\n      want {want}\n      got  {got}"))
    print(f"判据自检 {len(cases)} 例，{'全部通过' if not bad else f'{bad} 例失败'}")
    return 1 if bad else 0


def main():
    if "--self-test" in sys.argv:
        return self_test()
    root = Path(__file__).resolve().parent.parent
    if "--root" in sys.argv:
        root = Path(sys.argv[sys.argv.index("--root") + 1]).resolve()
    failures, sites, keys = check(root)
    if "--census" in sys.argv:
        census(sites, root)
    if failures:
        print("\n✗ 设置面控件 ↔ AI 能力归属被破坏：")
        for f in failures:
            print(f"    · {f}")
        return 1
    with_cap = sum(1 for s in sites if not s[4] and s[1] in CONTROLS)
    exempt = sum(1 for s in sites if not s[4] and s[1] in EXEMPT_CONTROLS)
    dismiss = sum(1 for s in sites if s[4])
    print(f"✓ 设置面控件全部有归属：J1 控件 {len(sites)} 个"
          f"（{with_cap} 个有能力 / {exempt} 个显式豁免 / {dismiss} 个关闭弹窗；CapabilityKey = {len(keys)}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
