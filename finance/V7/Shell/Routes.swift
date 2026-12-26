//
//  Routes.swift
//  finance · v7 导航壳（P1-N，契约 §3）
//
//  壳里流动的四种「去哪儿」：push 的页面（`STRoute`）、底部弹层（`STSheet`）、盖满屏的覆盖层（`STOverlay`）、
//  新手引导的四步（`OnboardingStep`）。屏幕组只往 `RouteDestinations` / `SheetDestinations` / `OverlayDestinations`
//  里填视图（总控维护那三份），类型本身由壳定、契约 §3 逐字。
//  ⚠️ `STChannel` 在设计层 `Components/STSpine.swift`（竖栏要用），这里不再定义。
//  ⚠️ `ReceiptDraft` / `KeeperProposal` 归 E7（`finance/V7/Keeper/KeeperTypes.swift`）。
//
//  与 UI-SPEC 的出入（按契约做，写进 N-NOTES ③）：37 一张欠条、48 报销到账、59 改一条规则在稿里是弹层，契约列成 STRoute。
//

import Foundation

// MARK: - 页面（push）

enum STRoute: Hashable {
    case shopPay(shopID: UUID?, draft: ReceiptDraft?)   // 06 进店 / 07 掌柜带路 / 18 AA
    case receipt(UUID)                                  // 14
    case dayRoute(dayKey: String)                       // 26
    case shop(UUID)                                     // 12 / 13
    case bank(BankCounter)                              // 20 借还 / 42 进账 / 43 金库
    case iou(UUID)                                      // 37
    case claim(UUID)                                    // 48
    case items                                          // 22
    case settings                                       // 16 / 16b（一页，可滚）
    case subscription(SubscriptionDoor)                 // 103–107 / 125 设置 › 订阅（第三轮 S2b；`.cancel` = 进去就开苹果的管理订阅弹层，`.notice` = 109 提醒长什么样）
    case shops                                          // 29
    case merge(UUID)                                    // 30
    case newShop                                        // 24
    case search(SearchFilterState?)                     // 31（AI 接口批：带筛选打开；nil = 平常的空搜索页。「看全部 N 张」用，契约 docs/v7/ai/AI-CONTRACTS.md §2.9）
    case bills                                          // 27
    case bill(UUID)                                     // 28
    case rules                                          // 57
    case rule(UUID)                                     // 59
    case history                                        // 52
    case statement(periodKey: String, currency: String) // 11
    case trend                                          // 51
    case taxbox                                         // 65
    case warranties                                     // 67
    case warranty(UUID)                                 // 68
    case widgetsGallery(page: Int)                      // 69 / 70
    case about                                          // 72
    case shortcutsGuide(ShortcutsGuideFocus)            // 设置 › 快捷指令（截图记账 / 刷卡记账两段引导；稿图没有这一页，页面见 `Screens/Settings/ShortcutsGuide/`）
    case restoreBackup                                  // 设置 › 账本 › 从备份恢复（POST-1.0 4.1 的过渡版，等设计出图再换；稿图没有这一页，页面见 `Screens/Settings/RestoreBackupPage.swift`）
    case street(currency: String)                       // 25 另一条街（只换 StreetEngine 的币种）
    case help(id: String)                               // 89 帮助页（AI 接口批唯一的新页面；id = help.json 里一节的 id）
    case paywall(PaywallSource)                         // 99 / 102 / 111 订阅页（第三轮 S2a；整页，没有竖栏和掌柜条；来路见 `PaywallSource`）

    /// 这一页是不是「频道根页的样子」—— 带竖栏 + 掌柜条（kit.css `.page`，右边距 62）。
    /// 只有 25 另一条街：稿里它是 `spine('street') + aibar(…)`（screens.html 25-yen），其余子页都是 `.page.full` + 返回头。
    var showsChannelChrome: Bool {
        if case .street = self { return true }
        return false
    }

    /// 占位页与日志用的名字：「稿图编号 · case 名」。
    var debugName: String {
        switch self {
        case .shopPay(let shopID, let draft):
            return draft != nil ? "07 · shopPay(draft)" : (shopID != nil ? "06 · shopPay(shop)" : "06 · shopPay")
        case .receipt: return "14 · receipt"
        case .dayRoute(let key): return "26 · dayRoute \(key)"
        case .shop: return "12/13 · shop"
        case .bank(let counter):
            switch counter {
            case .ious: return "20 · bank.ious"
            case .income: return "42 · bank.income"
            case .vault: return "43 · bank.vault"
            }
        case .iou: return "37 · iou"
        case .claim: return "48 · claim"
        case .items: return "22 · items"
        case .settings: return "16 · settings"
        case .subscription(let door): return "104 · subscription.\(door.rawValue)"
        case .shops: return "29 · shops"
        case .merge: return "30 · merge"
        case .newShop: return "24 · newShop"
        case .search(let filter): return filter == nil ? "31 · search" : "31 · search(filter)"
        case .bills: return "27 · bills"
        case .bill: return "28 · bill"
        case .rules: return "57 · rules"
        case .rule: return "59 · rule"
        case .history: return "52 · history"
        case .statement(let key, let currency): return "11 · statement \(key) \(currency)"
        case .trend: return "51 · trend"
        case .taxbox: return "65 · taxbox"
        case .warranties: return "67 · warranties"
        case .warranty: return "68 · warranty"
        case .widgetsGallery(let page): return ["69 · widgets", "70 · widgets-2", "71 · lockscreen"][max(0, min(2, page))]   // 0 / 1 / 2 = 69 / 70 / 71
        case .about: return "72 · about"
        case .shortcutsGuide(let focus): return "SG · shortcutsGuide \(focus.rawValue)"
        case .restoreBackup: return "RB · restoreBackup"
        case .street(let currency): return "25 · street \(currency)"
        case .help(let id): return "89 · help \(id)"
        case .paywall(let source): return "99/111 · paywall \(source.rawValue)"
        }
    }
}

/// 快捷指令引导页一进来看哪一段：`scan` = 页顶（截图记账）；`wallet` = 一进来就滚到「刷卡记账」那一段的节头
/// （快捷指令 App 里的磁贴「Set Up Wallet Logging」用它，见 `OpenShortcutsGuideIntent`）。
enum ShortcutsGuideFocus: String, Hashable {
    case scan, wallet
}

/// 钱庄的三个柜台（20 借还 / 42 进账 / 43 金库）。rawValue 就是深链 `paylog://bank/<ious|income|vault>` 的那一节。
enum BankCounter: String, CaseIterable, Hashable {
    case ious, income, vault
}

// MARK: - 底部弹层

enum STSheet: Identifiable, Hashable {
    case limit(shopID: UUID)            // 41
    case rename(shopID: UUID)           // 32
    case pickShop(STShopPickPurpose)    // 33
    case closeShop(shopID: UUID)        // 34
    case billDay(billID: UUID)          // 35
    case deleteBill(UUID)               // 38
    case note(receiptID: UUID)          // 39
    case time(receiptID: UUID)          // 40
    case vaultSave(goalID: UUID?, withdraw: Bool) // 44
    case incomeAdd                      // 45
    case newGoal                        // 46
    case deleteEntry(UUID)              // 47
    case dueBill(UUID)                  // 50
    case pickEntryShop(receiptID: UUID) // 58
    case amount(receiptID: UUID)        // 60
    case power                          // 61
    case period                         // 62
    case tags(receiptID: UUID)          // 64
    case taxExport(taxYear: Int)        // 66
    case exportBackup                   // 16b 导出 / 备份
    case keeperConfirm(KeeperProposal)  // 掌柜改账 / 设电力的确认
    case reorderShops                   // 36（也可就地拖）

    var id: STSheet { self }

    var debugName: String {
        switch self {
        case .limit: return "41 · limit"
        case .rename: return "32 · rename"
        case .pickShop(let purpose): return "33 · pickShop \(purpose.debugName)"
        case .closeShop: return "34 · closeShop"
        case .billDay: return "35 · billDay"
        case .deleteBill: return "38 · deleteBill"
        case .note: return "39 · note"
        case .time: return "40 · time"
        case .vaultSave(_, let withdraw): return withdraw ? "44 · vault withdraw" : "44 · vaultSave"
        case .incomeAdd: return "45 · incomeAdd"
        case .newGoal: return "46 · newGoal"
        case .deleteEntry: return "47 · deleteEntry"
        case .dueBill: return "50 · dueBill"
        case .pickEntryShop: return "58 · pickEntryShop"
        case .amount: return "60 · amount"
        case .power: return "61 · power"
        case .period: return "62 · period"
        case .tags: return "64 · tags"
        case .taxExport(let year): return "66 · taxExport \(year)"
        case .exportBackup: return "16b · exportBackup"
        case .keeperConfirm: return "keeperConfirm"
        case .reorderShops: return "36 · reorderShops"
        }
    }
}

/// 33 选一家店是谁打开的、选完回给谁（UI-SPEC §3.12：「合并页的『换一家』、账单和小票的『换店』都用这一层」；
/// 小票的换店另有 58 `.pickEntryShop`）。契约只给了名字，档位是壳补的（N-NOTES ③）。
/// 选完怎么回去：弹层调 `router.deliverShopPick(shopID, for: purpose)`，打开它的那一页看 `router.shopPick`（见 AppRouter）。
enum STShopPickPurpose: Hashable {
    /// 06 / 07 / 18 进店页的 SHOP 一行（草稿还没落库，选完回给那一页）。
    case shopPay
    /// 30 合并的「换一家」：被并的是 `sourceShopID`，选的是「并进这家」。
    case mergeInto(sourceShopID: UUID)
    /// 28 改一条 / 加一条固定账单的「换店」；还没存的新账单 `billID == nil`。
    case bill(billID: UUID?)

    var debugName: String {
        switch self {
        case .shopPay: return "shopPay"
        case .mergeInto: return "mergeInto"
        case .bill: return "bill"
        }
    }
}

// MARK: - 覆盖层

enum STOverlay: Hashable {
    case printed(receiptID: UUID)       // 08 / 19：打印小票 + 章
    case dayClosed(dayKey: String)      // 04：日结单打出来
    case coach(OnboardingStep)          // 54 / 55 的气泡
    case subscribed                     // 101 / 123：订上了，打一张订阅小票（第三轮 S2a；印什么读订阅快照）

    var debugName: String {
        switch self {
        case .printed: return "08/19 · printed"
        case .dayClosed(let key): return "04 · dayClosed \(key)"
        case .coach(let step): return "coach \(step.mockupID)"
        case .subscribed: return "101/123 · subscribed"
        }
    }
}

// MARK: - 新手引导

/// 新手引导的四步（53–56，UI-SPEC §3.13 那四行）。契约 §3 `STOverlay.coach(OnboardingStep)` 用到它但没定义，壳补上；
/// U11 只用不改（要加档写进报告）。rawValue = 「第 N / 4 步」的 N。
enum OnboardingStep: Int, CaseIterable, Hashable, Codable {
    case start = 1      // 53 开街
    case say = 2        // 54 记第一笔（真的街区 + 掌柜条 + 两个气泡）
    case close = 3      // 55 收摊
    case power = 4      // 56 要不要通电

    /// 稿图编号（`-v7Screen` 用的那个 id）。
    var mockupID: String {
        switch self {
        case .start: return "53-ob-start"
        case .say: return "54-ob-say"
        case .close: return "55-ob-close"
        case .power: return "56-ob-power"
        }
    }

    /// 这一步摆不摆竖栏 + 掌柜条：54 / 55 是「真的街区」（screens.html 54-ob-say / 55-ob-close 带 `spine('street')${aibar(…)}`），
    /// 53 / 56 是整页（`.ob`，没有竖栏和掌柜条）。
    var showsShellChrome: Bool { self == .say || self == .close }

    /// 下一步；最后一步之后是 nil（= 引导完成）。
    var next: OnboardingStep? { OnboardingStep(rawValue: rawValue + 1) }
}
