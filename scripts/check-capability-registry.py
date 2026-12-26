#!/usr/bin/env python3
"""能力注册表契约检查 —— 「加了第 8 个设置却忘了登记」这一族的机检读者。

为什么需要这个脚本：
  `finance/Services/Customization/CapabilityRegistry.swift` 是「AI 能改这个 App 的
  哪些东西」的**唯一**一份目录。它有一个天然的腐蚀方向 —— 加设置的人和写注册表的人
  不是同一次改动：某天有人给设置页加一行 `@AppStorage("somethingNew")`，注册表毫无
  反应，编译过、1100 条测试全绿，而 AI 从此对这个设置视而不见（用户问「帮我改 X」
  会得到「我做不到」，或者更糟 —— 路由把它错判给别的能力）。

  Swift 侧的读者（`CapabilityRegistryTests.userVisibleKeysAreAccountedFor`）只盯得住
  **一个方向**：清单里的每个键都指向一条存在的能力。它盯不住「源码里冒出一个清单外的键」——
  那需要从源码里 grep。两个方向缺一个，这个洞就补不住。

断言三条：
  1. 源码里出现的每一个 `@AppStorage(…)` 键，要么在 CAPABILITIES（有对应能力）、
     要么在 EXEMPT（**显式豁免 + 写下理由**）。冒出第三种 → 红。
  2. CAPABILITIES / EXEMPT 里的每个键都还真的出现在源码里 —— 删了设置却留着清单
     等于养一份假名单（下一个人会照着它做判断）。
  3. CAPABILITIES 里点名的每个能力，在 `CapabilityKey` 枚举里真的有那一支 —— 改了
     case 名而没同步这里 → 红。

  ⚠️ 判据同时认**字面量**和**符号**两种写法：
       `@AppStorage("appLanguage")`        —— 字面量
       `@AppStorage(HomeCurrency.storageKey)` —— 符号（本仓大多数键是这种）
     符号靠扫全源的 `static let <名> = "<字面量>"` 反解。只认字面量的话，
     本仓 7 个用户可见键里有 5 个根本扫不到，这个门等于没有。
  ⚠️ 注释行（`//` / `///`）不算 —— 碑文里必须写得出 `@AppStorage(amountKey)` 这种字样
     （`BudgetStore.swift:24` 就有一处），按行 grep 会把它判成一个键。

先红后绿（2026-08-17 R-B 实证，可复跑）：
    在任意视图里加一行 `@AppStorage("aiChattinessLevel") private var x = 0`
    → ✗ 源码里出现了注册表不认识的存储键：aiChattinessLevel   （退出码 1）

用法：
    python3 scripts/check-capability-registry.py            # 仓根跑，退出码 0/1
    python3 scripts/check-capability-registry.py --census   # 顺带打印数量词
    python3 scripts/check-capability-registry.py --root DIR # 对着别的目录跑
"""

import re
import sys
from pathlib import Path

ROOTS = ["finance", "PayLogWidget"]
REGISTRY = "finance/Services/Customization/CapabilityRegistry.swift"

# 用户可见的设置键 → 归属的 CapabilityKey。
# ⚠️ 这张表与 `CapabilityRegistryTests.userVisibleKeysAreAccountedFor` 是同一份契约的
#    两个方向：那边验「清单指向的能力存在」，这边验「源码里没有清单外的键」。
CAPABILITIES = {
    "monthlyBudgetAmount": ["budgetSet", "budgetClear"],
    # 存钱目标（模块「存钱目标」，2026-08-18 轮 R-I）。键定义在
    # `finance/Services/SavingsGoalStore.swift`（BudgetStore 的镜像，只有一处）。
    "savingsGoalAmount":   ["savingsGoalSet", "savingsGoalClear"],
    "monthPeriodStartDay": ["monthPeriodSet"],
    "homeCurrency":        ["homeCurrencySet"],
    "appLanguage":         ["appLanguageSet"],
    "appLockEnabled":      ["appLockEnable", "appLockDisable"],
    "appLockGraceSeconds": ["appLockGrace"],
    # 模块可见性开关（2026-08-18 轮 R-G）。键定义在
    # `finance/Services/Customization/ModuleRegistry.swift` 的 `ModuleToggle`（**只有一处**），
    # 全部归 moduleEnable / moduleDisable 两条能力。
    # ⚠️ 五个键里今天只有 subscriptionOverview 挂着 @AppStorage（那是唯一就绪的模块，
    #    周期账页读它做门控）。另外四个靠 `static let … = "module.…"` 的定义存在于源码里 ——
    #    本脚本第 ③ 条判据认的正是「这个键还定义着」，不是「还挂着 @AppStorage」。
    # ⚠️ 模块行的 Toggle 走的是 `AppStorage(wrappedValue:_:)` 运行时构造（每行一个键，
    #    ForEach 里拿不到编译期常量），所以那处**扫不到**、也不该扫到。
    "module.subscriptionOverview": ["moduleEnable", "moduleDisable"],
    "module.aaSplit":              ["moduleEnable", "moduleDisable"],
    "module.savingsGoal":          ["moduleEnable", "moduleDisable"],
    "module.relationsLedger":      ["moduleEnable", "moduleDisable"],
    "module.tallyCounter":         ["moduleEnable", "moduleDisable"],
    # S1 三件（2026-08-18 轮 R-M0）。同上：键定义在 `ModuleToggle`（**各一处字面量**），
    # 全部归 moduleEnable / moduleDisable，⛔ 零新 CapabilityKey。
    # ⭐ 判据（本轮写进 `CapabilityRegistry` 文件头）：一条动作进能力注册表的条件是
    #   「它改的是一个**单值**，或一个可枚举的小集合里的一项」。开/关模块正是单值。
    #   而这三件模块的**数据动作**（标垫付 / 确认回款 / 结清 / 账户改名合并删除）
    #   改的是 **N 行账** —— 那归「改」动词（`BulkLedgerEdit` 的 Plan 预览 +
    #   范围安全咽喉 + 还原凭据），因为「说改 N 笔 = 真的改 N 笔」这条纪律只有那条路上有。
    # ⚠️ 这三个键在 `AddTransactionFormView` 里挂着 @AppStorage（表单那一行的门控），
    #   所以第 ③ 条判据扫得到它们 —— 与上面五个的情形略有不同，但归属完全相同。
    "module.expenseClaims":        ["moduleEnable", "moduleDisable"],
    "module.iouLedger":            ["moduleEnable", "moduleDisable"],
    "module.storedValue":          ["moduleEnable", "moduleDisable"],
    # 显示变体两条（2026-08-18 轮 R-K）。键定义在
    # `finance/Services/DisplayPreferences.swift`（`RowDensity` / `AmountPrivacy`，**各一处**）。
    # ⚠️ 它们**不是模块**（不进 ModuleRegistry）：模块管「哪块功能显不显示」，
    #    这两个管「同一块功能长什么样」。归属仍然是能力注册表 —— AI 改得了它们。
    "rowDensity":          ["rowDensitySet"],
    "amountPrivacyBlur":   ["amountBlurEnable", "amountBlurDisable"],
    # ≈ 符号显示（2026-08-31 ②，用户拍板）。键定义在
    # `finance/Services/DisplayPreferences.swift` 的 `ApproxSymbol`（**只有一处**）。
    # ⚠️ 它是本表第一个住 **App Group** 的键（widget 进程也读 ——
    #    @AppStorage 挂载点带 `store: ApproxSymbol.suite`，resolve() 认得这种形态）。
    "approxSymbolShown":   ["approxSymbolEnable", "approxSymbolDisable"],
    # widget 柱子粒度（2026-09-02 ④，用户拍板）。键定义在
    # `finance/Services/DisplayPreferences.swift` 的 `WidgetBarGranularity`（**只有一处**）。
    # ⚠️ 它是本表第二个住 **App Group** 的键（widget 进程每次渲染现读 ——
    #    @AppStorage 挂载点带 `store: WidgetBarGranularity.suite`，resolve() 认得这种形态）。
    # ⚠️ 形状照 `rowDensity`：**一条 `…Set` 能力管两档**（⛔ 不是成对的开/关两条）。
    "widgetBarGranularity": ["widgetBarsSet"],
    # 刷卡记账回执（2026-08-31 真机轮拍板）。键定义在
    # `finance/LogWalletTransactionIntent.swift` 的 `WalletReceipt`（**只有一处**）——
    # ⚠️ 它是本表第一个**不住 Services/ 目录**的键：键跟着它管的那件事走
    #（它管的就是那个 intent 返回的那句回执），同 `LedgerDiagnostics` 的
    # `ledgerFlowEverRan` 与 `AppLock.swift` 里的 `AppLockGrace`。
    # ⚠️ 与紧邻的 ≈ 那一对不同：这个键住 `UserDefaults.standard`（钱包 intent 以后台
    #    无场景模式跑在**主 App 进程**里，与设置页同一个 suite），⛔ 不进 App Group。
    "walletReceiptShown":  ["walletReceiptEnable", "walletReceiptDisable"],
    # ⭐⭐ 波 1（2026-09-01，蓝图 §3 波1 表）。下面这五个键**从 EXEMPT 迁上来**，
    #    每一条的原豁免理由为什么不再成立，逐条写在这里 —— ⛔ 别只从那张表上划掉。
    #
    # 回顾 AI 短评（B1-06）。键定义在 `finance/Services/ReviewRemark.swift`（**只有一处**）。
    # ⚠️ 原豁免理由是**自举**（「让模型打开『让模型说话』的开关」）——
    #    用户 2026-09-01 亲手拍板接受（`docs/ai-coverage-rulings-2026-09-01.md` 第 2 条，
    #    逐字「ai 短评可以开」）。⭐ 自举的**另一半**（擦自己的脚印）仍然关着：
    #    `assistantActionLog` 维持豁免，见下面那条。
    "reviewAIRemark":      ["reviewRemarkEnable", "reviewRemarkDisable"],
    # 快捷指令的 iCloud 链接（B1-09）。键定义在 `finance/ShortcutSetupView.swift` 的
    # `LedgerShortcutLink`（**只有一处**；四处 @AppStorage 挂载点写的都是它）。
    # ⚠️ 原豁免理由（「AI 代填一个链接没有任何可校验的值域」）在**自由 URL** 那一档上
    #    仍然成立 —— 而这条能力**只给一个方向**：恢复成 `LedgerShortcutLink.official`
    #    这个**编译期常量**。值域是一个元素，⛔ 不存在漏斗口。
    #    ⛔ 谁想加一条「设成任意 URL」：那条豁免理由整条还在，先来这里读完。
    "ledgerFlowICloudLink": ["shortcutLinkReset"],
    # 三把「回顾已读」游标（B1-08）。键定义在 `finance/Services/ReviewReminders.swift`
    # 的 `ReviewSeen.Slot.storageKey`（**各一处字面量**；视图那几处 @AppStorage 照旧）。
    # ⚠️ 原豁免理由（「内部游标，改它只会让回顾提前/推迟弹一次」）只有**一半**被推翻：
    #    ⭐ 给的是**语义化重置**（「把八月的回顾再弹一次」，值域 = 此刻重置得动的那几期），
    #    ⛔ **没有**给「设成任意期次」——`ReviewSeen` 上根本没有 `set(_:to:)` 这个 API。
    #    整段裁定写在那个类型上。
    "yearlyReviewLastSeen":  ["reviewSeenReset"],
    "monthlyReviewLastSeen": ["reviewSeenReset"],
    "weeklyDigestLastSeen":  ["reviewSeenReset"],
    # ⭐⭐ 波 5（2026-09-02，蓝图 §3 波5 表 · B5-05）。这个键**从 EXEMPT 迁上来**，
    #    原豁免理由为什么不再成立，逐条写在这里 —— ⛔ 别只从那张表上划掉。
    #
    # 「次数统计」卡数哪几个分类。键定义在 `finance/CounterCard.swift` 的
    # `TallySelection.storageKey`（**只有一处**）。
    # ⚠️ 原豁免理由逐字是「值是一组**自由分类名**（用户自己库里的行），不是可枚举的
    #    档位 —— R-A『自由 String 字段是漏斗口』同判据；AI 代选还得对着活分类表校验
    #    存在性，那是『改』动词那条路的活」。
    #    ⭐ **这两句今天都不成立了**：① 分类三件套（categoryRename / categoryDelete /
    #    ruleUpsert）从 R-C 起天天在走 `.entity(.existingCategory)` **活词表** ——
    #    「自由分类名不可枚举」被这一族证伪；② 「对着活分类表校验存在性」正是
    #    `CapabilityGuard.existingCategory` 已经在做的事，⛔ 不需要改动词那条路。
    #    真正缺的只有**一格多值**，波 5 补上（`CapabilityDomainKind.entitySet`）。
    # ⚠️ 方向拆成三条能力（只数 / 再数 / 别数）而不是一格参数 —— 判据逐字照
    #    `ruleUpsert` ↔ `ruleUpsertWithHistory`（确认卡的标题必须说得出到底要发生什么），
    #    整段裁定在 `CapabilityKey.tallyCountedSet` 上。
    "module.tallyCounter.countedCategories": ["tallyCountedSet", "tallyCountedAdd",
                                              "tallyCountedRemove"],
}

# 豁免：**不是**用户可以让 AI 改的东西。每条都得写清为什么，⛔ 别为了让脚本变绿往这里加。
EXEMPT = {
    "reviewPrompt.successfulEntryCount":
        "成功新增记账的内部观测计数，供第十次之后的一次 StoreKit 请求使用。"
        "它不是用户设置，AI 不得改写计数来触发评分提示。",
    "confirmStyle":
        "确认框形态。那行 Picker 已于 2026-08-14 整行下架（过滤完只剩一档，"
        "剩一档的选择器是纯噪音）—— 用户自己都选不了的东西不该有 AI 入口。"
        "键还在只是为了让存量 rawValue 有得迁。",
    "didFirstRun":
        "首启设置屏走过没有。一次性内部标志，不是偏好。",
    "ledgerFlowEverRan":
        "这台设备真的跑过一次完整记账链路（首屏指路牌靠它决定还出不出现）。"
        "它是**观测结果**不是设置 —— 让 AI 写它 = 直接改写一条事实记录。",
    "assistantActionLog":
        "「AI 替我改过什么」的操作流水（R-C 新增）。⛔ **刻意不给 AI 入口**："
        "它是一份**关于 AI 自己的记录**，让模型能改它 = 允许它改写自己的痕迹——"
        "而这份流水存在的全部理由就是「AI 写下的一切都看得见」。"
        "用户侧的可编辑/可删除照常有：对话页里左滑删一条（`AssistantActionLog.remove`）。",
}

# ⚠️⚠️ 2026-09-02 波 5：`module.tallyCounter.countedCategories` **已从这张表迁进
#    CAPABILITIES**（它自己那条豁免理由被 `.entity` 一族证伪，逐条论证写在上面那一段）。
#    ⛔ 别照旧句子回来这里找它。当时豁免数 5 → 4；首发评分后另增内部计数豁免。

APPSTORAGE = re.compile(r'@AppStorage\(\s*([^)]*?)\s*\)')
STATIC_KEY = re.compile(r'static\s+let\s+(\w+)\s*=\s*"([^"]+)"')
TYPE_DECL = re.compile(r'^\s*(?:public\s+|internal\s+|private\s+|fileprivate\s+|final\s+)*'
                       r'(?:enum|struct|class|actor)\s+(\w+)')
CASE_LINE = re.compile(r'^\s*case\s+(\w+)\s*$')

# 这些键**刻意不挂 @AppStorage**，所以扫不到挂载点 —— 但它们确实是用户可见的设置，
# 必须留在清单里。理由随键写死，⛔ 别为了让脚本变绿往这里加。
NO_APPSTORAGE_BY_DESIGN = {
    "appLockEnabled":
        "App 锁开关。设置页那颗 Toggle 的绑定**不是** @AppStorage —— 开启必须先当场"
        "验一次（`AppLock.requestEnable`），验不过就不该落存储。挂 @AppStorage 会绕开"
        "那条规矩（SettingsView 的碑文写着）。视图靠 @Observable 建立刷新依赖。",
}


def code_lines(path):
    """去掉整行注释的源码行（(行号, 内容)）。⛔ 别退回裸 grep：碑文里写得出这些字样。"""
    out = []
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        stripped = raw.strip()
        if stripped.startswith("//"):
            continue
        out.append((lineno, raw.split("//")[0] if "//" in raw else raw))
    return out


def swift_files(root):
    for r in ROOTS:
        base = root / r
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            yield path


def main():
    root = Path(__file__).resolve().parent.parent
    if "--root" in sys.argv:
        root = Path(sys.argv[sys.argv.index("--root") + 1]).resolve()

    # ① 反解符号：`enum HomeCurrency { static let storageKey = "homeCurrency" }`
    #    → {"HomeCurrency.storageKey": "homeCurrency"}。
    #    ⚠️ **必须带类型限定**：本仓有 6 个类型各自叫 `storageKey`（HomeCurrency /
    #    AppLanguage / ConfirmStyle / MonthPeriod / AppLock / AppLockGrace），
    #    只按短名反解会全部撞在一起、一个都认不出来（写这条脚本时真的撞过一次）。
    qualified, by_short, defined_values = {}, {}, set()
    for path in swift_files(root):
        current_type = None
        for _, line in code_lines(path):
            declared = TYPE_DECL.match(line)
            if declared:
                current_type = declared.group(1)
            for name, value in STATIC_KEY.findall(line):
                defined_values.add(value)
                by_short.setdefault(name, set()).add(value)
                if current_type:
                    qualified[f"{current_type}.{name}"] = value

    def resolve(argument):
        """把 `@AppStorage(...)` 的实参折成一个存储键；折不出来返回 None。"""
        argument = argument.strip()
        # App Group 键的形态：`@AppStorage(键, store: 某个 suite)`（2026-08-31 ②起有了
        # 第一个用户）。store 不改变「这是哪个键」，砍掉它再照旧反解 —— ⛔ 这不是放松：
        # 砍完解不出来照样判红。
        if "," in argument:
            argument = argument.split(",", 1)[0].strip()
        if argument.startswith('"') and argument.endswith('"'):
            return argument[1:-1]
        if argument in qualified:
            return qualified[argument]
        values = by_short.get(argument.split(".")[-1])
        if values and len(values) == 1:
            return next(iter(values))
        return None

    failures, sites, unresolved = [], {}, []
    for path in swift_files(root):
        rel = path.relative_to(root)
        for lineno, line in code_lines(path):
            for argument in APPSTORAGE.findall(line):
                key = resolve(argument)
                if key is None:
                    unresolved.append(f"{rel}:{lineno} 认不出这个键：@AppStorage({argument})")
                    continue
                sites.setdefault(key, []).append(f"{rel}:{lineno}")

    known = set(CAPABILITIES) | set(EXEMPT)

    # ② 源码里冒出清单外的键。
    for key in sorted(set(sites) - known):
        failures.append(
            f"源码里出现了注册表不认识的存储键：{key}\n"
            f"      → 出现在 {', '.join(sites[key][:3])}\n"
            f"      → 它要么进 CapabilityRegistry（给 AI 一个入口，凡有唯一写入函数的都该给），\n"
            f"        要么进本脚本的 EXEMPT **并写下为什么不给**。别默默放着。")

    # ③ 清单里有、源码里没了 = 假名单。
    #    ⚠️ 判据是「这个键**还定义着**」（`static let … = "…"` 或字面量挂载点），
    #    不是「还挂着 @AppStorage」—— `appLockEnabled` 刻意不挂（见 NO_APPSTORAGE_BY_DESIGN）。
    live = defined_values | set(sites)
    for key in sorted(known - live):
        failures.append(
            f"清单里的键在源码里已经不存在了：{key}\n"
            f"      → 设置删了就把这一行也删掉，⛔ 别留一份下一个人会照着做判断的假名单。")

    # ④ 点名的能力必须真的在 CapabilityKey 里。
    registry_path = root / REGISTRY
    if not registry_path.is_file():
        failures.append(f"找不到注册表文件：{REGISTRY}")
        declared = set()
    else:
        text = registry_path.read_text(encoding="utf-8")
        enum_body = text.split("enum CapabilityKey", 1)[-1].split("\n}", 1)[0]
        declared = {m.group(1) for m in
                    (CASE_LINE.match(line) for line in enum_body.splitlines()) if m}
    for key, capabilities in sorted(CAPABILITIES.items()):
        for capability in capabilities:
            if capability not in declared:
                failures.append(
                    f"键 {key} 指向的能力 `{capability}` 不在 CapabilityKey 里\n"
                    f"      → 改了 case 名就把这里一起改（枚举 rawValue 是对外契约）。")

    # 认不出的实参一律判红：放过它等于给这个门开一个「换个写法就绕过去」的口子。
    failures.extend(unresolved)

    if "--census" in sys.argv:
        print(f"数量词（{root}，本次实数）：")
        print(f"  · 存储键 = {len(set(sites) | known)} 个"
              f"（{len(CAPABILITIES)} 个有能力 / {len(EXEMPT)} 个显式豁免；"
              f"其中 {len(sites)} 个挂着 @AppStorage）")
        print(f"  · @AppStorage 挂载点 = {sum(len(v) for v in sites.values())} 处")
        print(f"  · CapabilityKey = {len(declared)} 条能力")
        for key in sorted(set(sites) | known):
            mark = "能力" if key in CAPABILITIES else ("豁免" if key in EXEMPT else "??")
            count = len(sites.get(key, []))
            tail = f"× {count}" if count else "（刻意不挂 @AppStorage）"
            print(f"      [{mark}] {key} {tail}")

    if failures:
        print("\n✗ 能力注册表契约被破坏：")
        for f in failures:
            print(f"    · {f}")
        return 1

    print(f"✓ 能力注册表契约满足：{len(set(sites) | known)} 个存储键全部有归属"
          f"（{len(CAPABILITIES)} 个进注册表 / {len(EXEMPT)} 个显式豁免）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
