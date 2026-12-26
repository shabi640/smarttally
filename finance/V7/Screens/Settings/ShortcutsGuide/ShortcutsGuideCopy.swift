//
//  ShortcutsGuideCopy.swift
//  finance · v7 设置 › 快捷指令（引导页 `STRoute.shortcutsGuide`）的字与常量
//
//  纯函数 / 常量：页面（`ShortcutsGuidePage` 与 `ShortcutsGuideParts`）和单测（`ShortcutsGuideTests`）都直接调这里，视图里不手写第二份。
//  字逐字照稿图 206 / 207（screens.html 的 scStep / scPage 两屏；英文照 i18n-en-12.js），只做中英，英文一律直引号（`L()` 过 `ST.straightQuotes`）。
//  一页两档：截图记账（206：三张带号步骤卡）、刷卡记账（207：一张打开快捷指令的卡 + 七张紧凑步骤卡 + 三句带点的小字）。
//  步骤里点名的动作名 / 参数名取 `ShortcutsGuideNames` 的常量插进去，⛔ 不手写第二份。
//

import Foundation

// MARK: - 链接

enum ShortcutsGuideLinks {
    /// 截图记账那条共享快捷指令的 iCloud 链接。
    /// 这是所有者 2026-08-30 在真机上做好并共享出来的快捷指令，名字「Log Expense From Image」，内容是「截屏 → Log Expense from Image」。
    /// ⛔ 别改这个链接：换一条就是换了一条别的快捷指令，所有者验过的不再是它。
    static let screenshotShortcut = URL(string: "https://www.icloud.com/shortcuts/a510724003294cda8b1bf123200c1f40")!

    /// 快捷指令 App 的 URL scheme：刷卡记账那一档的钮用它直接打开快捷指令 App。
    static let shortcutsApp = URL(string: "shortcuts://")!
}

// MARK: - 步骤里引用的真名

/// 引导步骤里点名的系统 / 动作真名。不翻译。
/// ⚠️ `walletActionName` / `amountParameter` / `merchantParameter` / `locationParameter` 必须和 `LogWalletTransactionIntent`
/// 的 `title` / `@Parameter(title:)` 逐字相同：用户在快捷指令的动作编辑器里看到的就是那几个英文，对不上他就找不到。
enum ShortcutsGuideNames {
    /// 共享快捷指令加进来之后的名字（`ShortcutsGuideLinks.screenshotShortcut` 那条）。稿图上没有印它，这里只记着。
    static let screenshotShortcutName = "Log Expense From Image"
    static let walletActionName = "Log Wallet Transaction"
    static let amountParameter = "Amount"
    static let merchantParameter = "Merchant"
    static let locationParameter = "Location"
}

// MARK: - 数据（一页的字，已按语言取好）

/// 一张步骤卡的字。号码按它在数组里的位置（从 1 起）。
struct ShortcutsGuideStep: Hashable {
    enum TagStyle: Hashable { case ghost, lime }

    var title: String
    /// 标题后面的小标（「三选一」「最要紧」「可选」）；nil = 没有。
    var tag: String?
    var tagStyle: TagStyle = .ghost
    /// 标题下面的小字；nil = 没有。
    var hint: String?
    /// 小字里界面上的名字（钮名 / 页名；按在小字里出现的先后），窄屏折行时一整块不拆（W3，设计 D/answers.md 2.5）。字本身一个没改。
    var hintBlocks: [String] = []
    /// 接线示意（只有「接两根线」那一步有）。
    var wire: [ShortcutsGuideWire] = []
    /// 橙字警告（跟在接线示意下面）。
    var warning: String?
    /// 重点卡（夜里荧光黄边、白天黑边）。
    var isKey = false
}

/// 接线示意里的一行：「参数名 ← 来源 › 值」。参数名是 `ShortcutsGuideNames` 的常量，不翻译。
struct ShortcutsGuideWire: Hashable {
    var param: String
    var source: String
    var value: String
}

/// 「选一种按法」里的一行。
struct ShortcutsGuideWay: Hashable {
    var name: String
    /// 名字后面的小标（「iPhone 15 Pro 及以后」）；nil = 没有。
    var badge: String?
    var path: String
    /// 路径里界面上的名字（钮名 / 页名；按在路径里出现的先后），窄屏折行时一整块不拆；路径里的「›」不出现在行首（设计 D/answers.md 2.5）。字本身一个没改。
    var pathBlocks: [String] = []
}

// MARK: - 文案

enum ShortcutsGuideCopy {

    /// 引导页有几种做法：截图记账、刷卡记账。设置那一行右边的「2 种」读它。
    static let kindCount = 2

    // MARK: 页头与设置里那一行

    static func back(lang: String) -> String { L("设置", "Settings", lang) }
    static func title(lang: String) -> String { L("快捷指令", "Shortcuts", lang) }

    static func settingsLabel(lang: String) -> String {
        L("快捷指令 · 截图记账 · 刷卡记账", "Shortcuts · screenshots · Apple Pay", lang)
    }

    static func settingsSmall(lang: String) -> String {
        L("截一下付款页就记，刷卡自动记；在快捷指令里配一次",
          "Log from a payment screenshot, or automatically when you tap to pay; set up once in Shortcuts", lang)
    }

    // MARK: 顶上两档开关

    static func scanTab(lang: String) -> String { L("截图记账 · 自己按一下", "Screenshot · you tap", lang) }
    static func walletTab(lang: String) -> String { L("刷卡记账 · 自动记", "Apple Pay · automatic", lang) }

    // MARK: 206 截图记账

    static func scanAddButton(lang: String) -> String { L("添加截图记账", "Add screenshot logging", lang) }

    /// 三张带号步骤卡。第 1 步的钮、第 2 步的三行按法在页面里接在这些字后面。
    static func scanSteps(lang: String) -> [ShortcutsGuideStep] {
        [
            ShortcutsGuideStep(
                title: L("添加快捷指令", "Add the shortcut", lang),
                hint: L("点了会离开 App，去「快捷指令」；在那儿点「添加快捷指令」",
                        "This leaves the app for Shortcuts; tap Add Shortcut there", lang),
                // 块要连着句里挨着的收尾标点写（「令」」；」是一块）：折行件按字符范围认块。
                hintBlocks: lang.hasPrefix("zh") ? ["「快捷指令」；", "「添加快捷指令」"] : ["Add Shortcut"]),
            ShortcutsGuideStep(
                title: L("选一种按法", "Pick a trigger", lang),
                tag: L("三选一", "one of three", lang)),
            ShortcutsGuideStep(
                title: L("付完款，按一下", "After paying, trigger it", lang),
                // 这一句偏离稿图 206 是有意的（2026-11-18 总控定）：稿图写的是「弹出「对不对？」，点确认就记上了」，
                // 但 App 实际弹出的是识别结果加一列选项（保存 / 在 App 里改… / 取消），整条链路里没有「对不对？」这几个字。
                // 「保存」取自 `SmartLedgerImageIntent.saveAppearance`（按钮名「保存 \(金额)」/ "Save \(amount)"）。
                hint: L("停在显示金额的那一页再按；核对后点「保存」就记上了",
                        "Stay on the screen that shows the amount, then trigger it; check it and tap Save", lang)),
        ]
    }

    /// 第 2 步里的三行按法。
    static func scanWays(lang: String) -> [ShortcutsGuideWay] {
        [
            ShortcutsGuideWay(name: L("控制中心", "Control Centre", lang), badge: nil,
                              path: L("打开控制中心 › ＋ › 添加控制 › 快捷指令 › 选它",
                                      "Open it › ＋ › Add a Control › Shortcuts › pick it", lang),
                              pathBlocks: lang.hasPrefix("zh") ? ["控制中心", "添加控制", "快捷指令"] : ["Add a Control"]),
            ShortcutsGuideWay(name: L("操作按钮", "Action Button", lang),
                              badge: L("iPhone 15 Pro 及以后", "iPhone 15 Pro and later", lang),
                              path: L("设置 › 操作按钮 › 快捷指令 › 选它", "Settings › Action Button › Shortcut › pick it", lang),
                              pathBlocks: lang.hasPrefix("zh") ? ["设置", "操作按钮", "快捷指令"] : ["Action Button"]),
            ShortcutsGuideWay(name: L("轻点背面", "Back Tap", lang), badge: nil,
                              path: L("设置 › 无障碍 › 触控 › 轻点背面 › 轻点两下 › 选它",
                                      "Settings › Accessibility › Touch › Back Tap › Double Tap › pick it", lang),
                              pathBlocks: lang.hasPrefix("zh") ? ["设置", "无障碍", "触控", "轻点背面", "轻点两下"] : ["Back Tap", "Double Tap"]),
        ]
    }

    /// E8-14 页脚小字。下一版 · 截图记账交给掌柜 AI 读（所有者 2026-12-06 题 495 = A，字以方案 §5.0 ① 为准）：原来是「截图不存，只在手机上读。」，
    /// 现在 Apple 智能用不了、又开着掌柜联网时，认出的文字（不是图）会交给掌柜 AI 读，所以不能再说「只在手机上读」。
    static func scanNote(lang: String) -> String {
        L("截图不存，图不发。Apple 智能用不了、又开着掌柜联网时，认出的文字交给掌柜 AI 读。",
          "The screenshot isn't kept or sent. When Apple Intelligence isn't available and the Keeper is online, Keeper AI reads the recognised text.", lang)
    }

    // MARK: 207 刷卡记账

    static func walletOpenButton(lang: String) -> String { L("打开快捷指令", "Open Shortcuts", lang) }

    /// 钮下面那句。步数按 `walletSteps` 现算，不写死。
    static func walletLead(lang: String) -> String {
        let n = walletSteps(lang: lang).count
        return L("下面 \(n) 步都在「快捷指令」里做", "The \(n) steps below are done in Shortcuts", lang)
    }

    /// 七张紧凑步骤卡。
    static func walletSteps(lang: String) -> [ShortcutsGuideStep] {
        let action = ShortcutsGuideNames.walletActionName
        let amount = ShortcutsGuideNames.amountParameter
        let merchant = ShortcutsGuideNames.merchantParameter
        let location = ShortcutsGuideNames.locationParameter
        let source = L("快捷指令输入 ›", "Shortcut Input ›", lang)
        return [
            ShortcutsGuideStep(title: L("点「自动化」", "Tap Automation", lang)),
            ShortcutsGuideStep(title: L("点 ＋ 新建自动化，选「钱包」", "Tap ＋, then choose Wallet", lang)),
            ShortcutsGuideStep(title: L("选要记的卡（或「任一卡片」），选「立即运行」",
                                        "Pick cards (or Any Card), Run Immediately", lang)),
            ShortcutsGuideStep(title: L("新建一条快捷指令，加动作", "Create a new shortcut, add an action", lang),
                               hint: L("搜「Smart Tally」，选「\(action)」", "Search Smart Tally › \(action)", lang)),
            ShortcutsGuideStep(title: L("接两根线", "Connect two inputs", lang),
                               tag: L("最要紧", "key step", lang), tagStyle: .lime,
                               wire: [ShortcutsGuideWire(param: amount, source: source, value: L("金额", "Amount", lang)),
                                      ShortcutsGuideWire(param: merchant, source: source, value: L("商家名称", "Merchant Name", lang))],
                               warning: L("\(amount) 只能接「金额」。接成卡名或日期，记下来的数是错的。",
                                          "\(amount) must get Amount. A card name or date there logs a wrong number.", lang),
                               isKey: true),
            ShortcutsGuideStep(title: L("想让小票带地点", "To save the place", lang),
                               tag: L("可选", "Optional", lang), tagStyle: .ghost,
                               hint: L("先加「获取当前位置」，接到「\(location)」",
                                       "Add Get Current Location, pass it to \(location)", lang)),
            ShortcutsGuideStep(title: L("点「完成」", "Tap Done", lang)),
        ]
    }

    /// 页底三句，每句前面带一个「·」。
    static func walletNotes(lang: String) -> [String] {
        [
            L("这台 iPhone 当面刷卡时记；网页和 App 里的 Apple Pay 用截图记账。",
              "Logs in-person taps with this iPhone. For Apple Pay online or in apps, use screenshot logging.", lang),
            L("一分钟内同一家、同一金额只记一笔。", "Same merchant and amount within a minute: logged once.", lang),
            L("漏记的，进店补一笔。", "Missed one? Add it in its shop.", lang),
        ]
    }

    // MARK: 全部的字（单测扫一遍用）

    /// 这一页（含设置里那一行）出现的全部可翻译的字，按显示顺序。接线示意里的参数名（Amount / Merchant）是常量、不翻译，不在里面。
    static func allTexts(lang: String) -> [String] {
        var out: [String] = [
            settingsLabel(lang: lang), settingsSmall(lang: lang),
            back(lang: lang), title(lang: lang),
            scanTab(lang: lang), walletTab(lang: lang),
            scanAddButton(lang: lang),
        ]
        out += stepTexts(scanSteps(lang: lang))
        for way in scanWays(lang: lang) {
            out += [way.name, way.path]
            if let badge = way.badge { out.append(badge) }
        }
        out.append(scanNote(lang: lang))
        out += [walletOpenButton(lang: lang), walletLead(lang: lang)]
        out += stepTexts(walletSteps(lang: lang))
        out += walletNotes(lang: lang)
        return out
    }

    private static func stepTexts(_ steps: [ShortcutsGuideStep]) -> [String] {
        var out: [String] = []
        for step in steps {
            out.append(step.title)
            if let tag = step.tag { out.append(tag) }
            if let hint = step.hint { out.append(hint) }
            for row in step.wire { out += [row.source, row.value] }
            if let warning = step.warning { out.append(warning) }
        }
        return out
    }
}
