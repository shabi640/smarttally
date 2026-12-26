//
//  SettingsData.swift
//  finance · v7 屏幕组 U7（设置）
//
//  16 / 16b 的读与写：
//  · `SettingsFacts.collect`：从引擎读出 `SettingsFacts`（只读；名字按语言取好）。
//  · `SettingsToggle`：四个开关（键 = `StreetSettings.Key.*`），改完一律 `StreetEvents.post(.settingsChanged(key:))`
//    （E7 回报：NotificationEngine 听 22:00 那个键重排 / 全撤）。
//  · `SettingsActions.setHomeCurrency`：改主币种 + `settingsChanged(key: "homeCurrency")`（键名同 E6 备份恢复那一处）。
//  ⛔ 视图里不直接改模型字段；设置只经 `StreetSettings`。
//

import Foundation
import SwiftData

// MARK: - 读

extension SettingsFacts {

    /// 主币种以外的街（币种码）：`StreetEngine.currencies` 去掉主币种，按每条街第一张小票的日子、早的在上。
    /// 设置「主币种」那一行的小字（`currencySmall`，「日元街 1 条」）和主币种弹层（E5）里「去 XX 街」的行用同一份，两边条数不会各算各的。
    @MainActor
    static func otherStreetCodes(home: String, context: ModelContext) -> [String] {
        let main = CurrencyCatalog.normalized(home)
        return StreetEngine.currencies(context: context).filter { CurrencyCatalog.normalized($0) != main }
    }

    /// 从库里读出 16 / 16b 要的全部事实。`lang` 决定店名、规则举例用哪种语言写。
    @MainActor
    static func collect(context: ModelContext, lang: String = AppLanguage.current,
                        bundle: AboutInfo = .current) -> SettingsFacts {
        var f = SettingsFacts()
        let home = StreetSettings.homeCurrency
        f.homeCurrency = home

        // 营业 · 街上的东西「6 个位置 · 有了 11 / 32」
        let collected = ItemsEngine.collected(context: context)
        f.itemsHave = collected.have
        f.itemsTotal = collected.total

        // 电力：现在这一期在用的那条（没有 = 看看派）
        if let plan = PowerEngine.currentPlan(context: context) {
            f.powerAmount = plan.amount
            f.powerCurrency = plan.currencyCode
        } else {
            f.powerCurrency = home
        }

        // 店：开着的、按街上的顺序；额度只在主币种上（契约 §1.2 monthlyLimit「主币种」）
        let open = ShopsEngine.openShops(context: context)
        f.openShopCount = open.count
        f.ownShopCount = open.filter(\.isUserCreated).count
        f.defaultShopCount = open.count - f.ownShopCount
        f.limits = open.compactMap { shop in
            guard let limit = shop.monthlyLimit, limit.isFinite, limit > 0 else { return nil }
            return Limit(shopID: shop.id, name: ShopNaming.displayName(shop, lang: lang), amount: limit, currency: home)
        }

        // 固定账单（支出档）：在跑的按下一张的日子（同一天金额大的在前），停掉的接后面
        let groups = BillsEngine.groups(context: context)
        let running = groups.running.sorted {
            $0.nextDueDate != $1.nextDueDate ? $0.nextDueDate < $1.nextDueDate
                : (abs($0.amount) != abs($1.amount) ? abs($0.amount) > abs($1.amount) : $0.merchant < $1.merchant)
        }
        let stopped = groups.stopped.sorted { $0.merchant < $1.merchant }
        f.bills = (running + stopped).map {
            Bill(name: $0.merchant, amount: abs($0.amount), currency: $0.currency,
                 day: $0.anchorDay > 0 ? $0.anchorDay : StreetClock.calendar.component(.day, from: $0.nextDueDate),
                 askFirst: $0.askFirst, isActive: $0.isActive)
        }

        // 结账日 + 发薪日（固定进账的日号，PeriodEngine 同一口径）
        f.billingDay = StreetSettings.billingDay
        f.payday = PeriodEngine.paydayAnchorDay(context: context)

        // 主币种以外的街（设置那行小字和主币种弹层 E5 里「去 XX 街」的行共用 `otherStreetCodes`，条数才对得上）
        f.otherStreets = otherStreetCodes(home: home, context: context)

        // 钱庄：工资模板、金库、欠条张数（两个方向相加，逐张 = 钱庄页黑块那一份；16b「5 张欠条」）
        let salary = groups.income.first { $0.isActive && $0.categoryName == IncomeSource.salary.rawValue }
        f.salaryDay = salary.map { $0.anchorDay > 0 ? $0.anchorDay : StreetClock.calendar.component(.day, from: $0.nextDueDate) }
        f.salaryAskFirst = salary?.askFirst ?? false
        let bank = StreetEngine.bank(currency: home, context: context)
        f.vault = bank.vault
        f.iouCount = bank.iouCount

        // 规则：规则页排第一的那条做例子（57 屏先列咖啡铺、掌柜学的在前、用过多的在前 ⇒ 星巴克 → 咖啡铺）
        let ruleGroups = RulesEngine.groups(context: context)
        let all = ruleGroups.flatMap(\.rules)
        f.rulesLearned = all.filter { !$0.isUserDefined }.count
        f.rulesMine = all.filter(\.isUserDefined).count
        if let group = ruleGroups.first, let rule = group.rules.first {
            let shopName: String
            if let shop = group.shop {
                shopName = lang.hasPrefix("zh") ? RulesCopy.shopZh(shop) : RulesCopy.shopEn(shop)
            } else {
                let display = ShopNaming.displayName(canonical: group.shopName, lang: lang)
                shopName = lang.hasPrefix("zh") ? RulesCopy.withPu(display) : display
            }
            f.exampleRule = (rule.merchantKeyword, shopName)
        }

        // 回执：52 屏能看的那 20 条
        f.historyCount = HistoryEngine.visible(limit: SettingsCopy.historyVisibleLimit, context: context).count

        f.version = bundle.version
        f.build = bundle.build
        return f
    }
}

// MARK: - 四个开关

enum SettingsToggle: CaseIterable, Hashable {
    case closeReminder, boardWeekly, location, lateStamps

    /// `settingsChanged(key:)` 里的键 = `StreetSettings.Key.*`（E6 备份恢复发的也是这几个）。
    var storageKey: String {
        switch self {
        case .closeReminder: return StreetSettings.Key.closeReminderOn
        case .boardWeekly: return StreetSettings.Key.boardWeeklyRefreshOn
        case .location: return StreetSettings.Key.locationOnReceipts
        case .lateStamps: return StreetSettings.Key.lateEntryStamps
        }
    }

    var isOn: Bool {
        switch self {
        case .closeReminder: return StreetSettings.closeReminderOn
        case .boardWeekly: return StreetSettings.boardWeeklyRefreshOn
        case .location: return StreetSettings.locationOnReceipts
        case .lateStamps: return StreetSettings.lateEntryStamps
        }
    }

    /// 写设置 + 发 `settingsChanged`。值没变就什么都不做（返回 false）。
    @MainActor @discardableResult
    func set(_ on: Bool, context: ModelContext) -> Bool {
        guard on != isOn else { return false }
        switch self {
        case .closeReminder: StreetSettings.closeReminderOn = on
        case .boardWeekly: StreetSettings.boardWeeklyRefreshOn = on
        case .location: StreetSettings.locationOnReceipts = on
        case .lateStamps: StreetSettings.lateEntryStamps = on
        }
        StreetEvents.post(.settingsChanged(key: storageKey), context: context)
        return true
    }

    /// 现在四个开关的样子（视图的 @State 镜像，设置本身不是可观察的）。
    static func snapshot() -> [SettingsToggle: Bool] {
        Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.isOn) })
    }
}

// MARK: - 掌柜联网（F1）

/// 16b「掌柜联网」那一行的开关（契约 §2.7；第三轮起连订阅一起，RULINGS F8-35 / F9-61；五种状态照新稿 145）。
/// · 显示成开 = **真的在联网**：同意了（`granted`）**而且**订阅着。别的四种都显示成关（小字见 `SubscriptionConsentCopy`）。
/// · 拨了之后做什么（`flip`）：
///   开着 → 拨到关：撤回同意（不问为什么；苹果条款 5.1.1(ii)），同时记下「是自己关掉的」；
///   订着 · 自己关掉的 → 拨到开：直接打开，不再问同意；
///   订着 · 还没点过同意 → 拨到开：摆同意卡（88，不带价钱那一行），点「好，可以」才开；
///   没订 · 点过同意（含自己关掉过的）→ 去订阅页（146），不再问同意；订上了才显示成开；
///   没订 · 也没点过同意 → 摆同意卡（88，带价钱那一行），同意了再去订阅页（那一步由同意卡的「好，可以」办，和聊天里的同意卡同一条路）。
/// 不进 `SettingsToggle`：存的是三态、键在 `AssistantConsentStore`（不在 `StreetSettings.Key.all`，也不随备份走 —— 同意是这台手机上的事）。
/// 撤回即时生效：会话编排每一句现读 `AssistantConsentStore.current` 选大脑（`KeeperConversation.brain`），关掉之后下一句就不联网。
enum SettingsConsentToggle {

    /// 开关现在显示成开不开（= 掌柜真的在联网，与 `get_settings` 的 `keeper_online`、关于页同一个判据）。
    static var isOn: Bool { AssistantBrainPolicy.keeperOnline }

    /// 「自己关掉的」那一笔：设置页拨到关时，那一次答复的时刻（同 `AssistantConsentStore.decidedAt`）。
    /// 只认「之后答复没再变过」—— 同意卡上点了「先不用」、或者又答过一次，`decidedAt` 就不是这一刻了，不算自己关掉的。
    /// ⚠️ 不在 `StreetSettings.Key.all` 里（同 `AssistantConsentStore` 那两个键）；`reset()` 清。
    static let switchedOffKey = "v7.assistantConsentSwitchedOffAt"

    /// 现在是不是「点过同意、自己在设置里关掉的」。
    static var switchedOff: Bool {
        guard AssistantConsentStore.current == .declined,
              let at = AssistantConsentStore.defaults.object(forKey: switchedOffKey) as? Date,
              let decided = AssistantConsentStore.decidedAt else { return false }
        return abs(at.timeIntervalSince(decided)) < 0.001
    }

    /// 清掉「自己关掉的」那一笔（单测；「删掉全部数据」时同意那两个键一起清）。
    static func reset() { AssistantConsentStore.defaults.removeObject(forKey: switchedOffKey) }

    /// 拨了开关之后该做什么（纯函数）。
    enum Flip: Equatable {
        /// 真的在联网时拨到关：撤回联网同意（记下是自己关掉的）。
        case revoke
        /// 没点过同意往开拨：先摆同意卡（没订的人卡上多一行价钱）。
        case consentCard
        /// 点过同意、只差订阅：直接出订阅页，不再摆同意卡。
        case paywall
        /// 订着、自己关掉的往开拨：直接打开，不再问同意。
        case grant
        /// 没订、自己关掉过的往开拨：同意照旧算数（直接记回「同意」），再出订阅页 —— 订上了就显示成开。
        case grantAndPaywall
        /// 没有要做的。
        case none
    }

    static func flip(to on: Bool, consent: AssistantConsent, entitled: Bool, switchedOff: Bool = false) -> Flip {
        guard on else { return AssistantBrainPolicy.cloudAllowed(consent: consent, entitled: entitled) ? .revoke : .none }
        if consent == .granted { return entitled ? .none : .paywall }
        if switchedOff { return entitled ? .grant : .grantAndPaywall }
        return .consentCard
    }

    /// 「该出订阅页了」发给谁（默认 App 里那一份中心 → `PaywallRouting` 推订阅页；单测换成自己的）。
    @MainActor static var paywall: (SubscriptionPaywallOrigin) -> Void = { SubscriptionCenter.shared.requestPaywall($0) }

    /// 摆同意卡（单测换成自己的）。默认：回到掌柜频道的根页（设置本来就在掌柜频道的栈上），在会话流里单开一轮摆一张同意卡
    /// （没有「你」那一条 —— 同「让掌柜联网」从别处来的做法，`KeeperConversation.offerConsent` 的末一支）。卡上的两颗钮照旧接会话编排的
    /// `answerConsent`：「好，可以」→ 记下同意 → 没订阅再出订阅页；「先不用」→ 记下不同意。最后一轮已经摆着一张还没答的卡就不再摆第二张。
    @MainActor static var offerCard: (AppRouter) -> Void = { router in showCard(router: router, chat: .shared) }

    /// `offerCard` 默认做的那一下（单测传自己的会话流）。
    /// 下一版 · 中国内地：`onDeviceReady` 默认走 `OnDeviceModelGate.ready`（内地店面 = false：不调手机上的 Apple 模型，卡上「先不用」那一行落「掌柜先歇着」）。
    /// 下一版 · 订阅前先出同意卡（POST-1.0 1.8，`SubscribeConsentGate`）：`then` 是卡上记的「答应之后要替他做的那件事」，订阅页 / 设置 › 订阅上点了
    /// 「开始订阅」「兑换」被送来的才带；设置里的开关、别处摆的一律不传 = nil，行为不变。
    /// 最后一轮已经摆着一张还没答的卡：照旧不摆第二张；这次带了 `then`（用户刚点了「开始订阅」/ 兑码，意图明确）⇒ 把那张旧卡的 `then` 改成这次的，
    /// 点「好，可以」之后照样替他按那颗钮（旧卡押着一句话时顺序也照旧：`answerConsent` 先出订阅页、订上了再接着办那一句）；这次没带 `then` ⇒ 不动那张卡。
    @MainActor static func showCard(router: AppRouter, chat: KeeperChat, onDeviceReady: Bool = OnDeviceModelGate.ready, then: StoreAction? = nil) {
        router.showKeeperChat()             // 两格时设置还留在掌柜层、会话流在左格多一张同意卡（Duo 契约 §3.2，Q2）
        var waitingCard: KeeperConsentCardModel?
        for block in chat.turns.last?.blocks ?? [] {
            if case .consent(let card) = block, card.decision == nil { waitingCard = card; break }
        }
        if let waitingCard {
            if let then { waitingCard.then = then }
            return
        }
        chat.begin(said: "", at: StreetClock.now()).add(.consent(KeeperConsentCardModel(onDeviceReady: onDeviceReady, then: then)))
    }

    /// 设置页拨了开关（或点了没订阅那一行 = 往开拨）。返回做了哪一种。
    @MainActor @discardableResult
    static func handleFlip(to on: Bool, entitled: Bool, router: AppRouter, context: ModelContext, now: Date? = nil) -> Flip {
        let action = flip(to: on, consent: AssistantConsentStore.current, entitled: entitled, switchedOff: switchedOff)
        switch action {
        case .revoke:
            let at = now ?? StreetClock.now()
            set(false, context: context, now: at)
            AssistantConsentStore.defaults.set(at, forKey: switchedOffKey)
        case .consentCard: offerCard(router)
        case .paywall: paywall(.settingsToggle)
        case .grant: set(true, context: context, now: now)
        case .grantAndPaywall:
            set(true, context: context, now: now)
            paywall(.settingsToggle)
        case .none: break
        }
        return action
    }

    /// 写答复 + `settingsChanged(key: v7.assistantConsent)`（会话编排要「新开一段」可以听这个）。答复没变就什么都不做（返回 false）。
    /// 没问过的时候在这里「关」也算答过：之后不再摆同意卡（「让掌柜联网」的钮仍能把卡再摆一次）。
    /// 第三轮 S4：设置页用它撤回（`.revoke`）与「自己关掉的」再打开（`.grant` / `.grantAndPaywall`）；没点过同意的往开拨走同意卡
    /// （S1 原来在这里写完同意顺手发「该出订阅页了」，那一支随 F9-61 挪进了 `handleFlip`）。
    @MainActor @discardableResult
    static func set(_ on: Bool, context: ModelContext, now: Date? = nil) -> Bool {
        let target: AssistantConsent = on ? .granted : .declined
        guard AssistantConsentStore.current != target else { return false }
        AssistantConsentStore.set(target, now: now ?? StreetClock.now())
        StreetEvents.post(.settingsChanged(key: AssistantConsentStore.consentKey), context: context)
        return true
    }
}

// MARK: - 写

enum SettingsActions {

    /// `settingsChanged(key:)` 里主币种的键（E6 `BackupSettings.apply` 用的同一个）。
    static let homeCurrencyKey = "homeCurrency"

    /// 改主币种：只影响新记的默认币种与电力所在的街（简报）；旧小票、往期月结单一张不动。
    /// 不认识的码 / 没变 → false，什么都不写。
    @MainActor @discardableResult
    static func setHomeCurrency(_ code: String, context: ModelContext) -> Bool {
        let c = CurrencyCatalog.normalized(code)
        guard CurrencyCatalog.isKnown(c), c != StreetSettings.homeCurrency else { return false }
        StreetSettings.homeCurrency = c
        guard StreetSettings.homeCurrency == c else { return false }
        StreetEvents.post(.settingsChanged(key: homeCurrencyKey), context: context)
        return true
    }
}
