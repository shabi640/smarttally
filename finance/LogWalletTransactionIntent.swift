//
//  LogWalletTransactionIntent.swift
//  finance
//
//  「钱包」个人自动化（iOS 17 时代叫「交易」触发器）专用的静默记账动作。
//
//  它怎么被用：快捷指令 App → 自动化 → 「钱包」→ 勾选 Receive Transaction as Input，
//  用户在自动化编辑器里把 Card or Pass / Merchant / Name / Amount / Date 五个字段
//  **手动**映射到本 intent 的参数上。触发面只有线下 NFC 刷 Apple Pay。
//
//  为什么静默直接入库、不确认（产品裁定，别「顺手」加确认加回来）：
//  · 自动化以**后台无场景模式**拉起主 App 进程跑 perform()，这个上下文里
//    requestConfirmation / requestChoice 直接抛错（thread 731176）——确认在技术上不存在；
//  · 文档否决的「Tier 0 免确认入库」针对的是 OCR/AI 的**猜测值**，而 Wallet 金额是
//    终端真值 —— 猜测才需要确认，真值不需要；
//  · 防线不靠确认靠这四条：解析失败/金额 0 → 抛错（自动化如实显示失败，绝不猜）；
//    isAutoRecord:true 标记，事后可改可删；60 秒幂等窗挡双触发；
//    **保存这一步** rule 恒 .none，不写规则表（老 worktree「一笔 Apple Pay
//    毒化商户规则」的前科）。
//    ⭐ **2026-11-18 所有者推翻了一半**（「刷卡自动记账现在改成用 ai 给商家定一家店，后台静默不需要告诉用户」）：
//    保存之后多一步「定店」（`WalletShopPicker`，流程与理由写在它的文件头）—— **只在规则表一条没命中、存成「其他」时才问 AI**
//    （规则命中 = 一次 AI 都不调）；先问云端（联网同意 + 订阅都在才问；发出去的只有商家名和开着的店名单），云端用不了再问手机上的模型；
//    挑中了就把这一张**悄悄挪进**那家店（不通知、不弹、回执上印挪过去的店）。
//    **只有一种情况写规则**：云端挑中、名字在名单里、那家店写入时还开着 ⇒ 写一条「掌柜学的」规则；手机模型挑中**不写**。
//    ⛔ 别把这条读宽：保存那一步（`saveAndFinish`）依旧一行规则都不写（`WalletSaveFlowTests` 钉着）。
//    ⚠️ 第一条的覆盖面要读准：它挡的是「读不出数 / 读出 0 / 读出非有限值」，
//    挡不住「用户把 Card or Pass 或 Date 错拖到 Amount 上」—— 那种串里有数字，
//    照样解析得出（"Visa •••• 1234" → 1234）。为什么不加「字母太多就拒收」的
//    启发式，见 WalletAmountParser.swift 文件头那段实测；这一层的防线在教程的
//    字段映射步骤里。
//
//  ⭐ **回执可以关掉（2026-08-31 用户拍板，见 `WalletReceipt`）—— 这是防线之外的
//    一颗开关，⛔ 不是第五条防线。** 上面四条一个字都没动：它们管的是「写不写进库」，
//    这颗开关只管「写完了说不说话」。三条裁定连理由一起写死在这里：
//    · **静音只静成功**：真保存与**幂等命中**（「刚记过同一笔」那道诚实分叉）同属
//      「一切正常」族，随开关一起静音 —— 判据是「这一次到底出没出事」，而幂等命中
//      什么事都没出（该在库里的那一笔就在库里，只是不是这一次写的）。
//      ⛔ 别改成按「有没有新行」分：那会让一个真的刷了两次卡的人在静音档下
//      听见半句话 —— 而他恰恰是最不想被打扰的那个（他正站在收银台前）。
//    · **失败永远出声**：解析失败 / 金额 0 / 落库失败照旧 `throw`，自动化那头如实
//      亮红灯。这三条路**在开关之前就退出了**，结构上够不到它 —— ⛔ 别把开关往上挪，
//      「静音」和「把错误咽掉」中间只隔着几行代码的距离。
//    · **诚实边界**：iOS 自己那条「某某自动化已运行」的系统提示 **App 管不着**
//      （它由快捷指令/系统发，不是我们返回的东西）。这颗开关摘掉的只有我们自己
//      返回的那句回执；用户要连系统提示一起静音，得去快捷指令 App 里关那条自动化的
//      「运行时通知」。⛔ 别在设置页承诺「刷完卡一点动静都没有」——那句话我们兑现不了。
//  本动作选择 dialog 纯文字回执；ConfirmationResult 的四种输出开关与
//  DraftEditSession.ConfirmStyle 分别控制宿主结果和确认界面，不在这里混用。
//
//  ⚠️ 元数据纪律与 `SmartLedgerImageIntent` 同一条：title / description /
//  @Parameter title 一律英文、不走 L()——系统在 App 启动前抽取它们，读不到语言设置。
//  运行时 dialog 才走 L()。
//
//  ⚠️⚠️ **@Parameter 一旦发布就是身份，一个字都不能动。** 用户在自动化编辑器里
//  手动把 Wallet 字段拖到这五个参数上，改参数签名 = 他配好的映射当场变「需要修复」，
//  刷卡自动化静默断掉。教程（使用说明页）逐字引用 "Log Wallet Transaction" 这个动作名，
//  title 同样永不翻译、永不改。
//
//  刻意**不**注册 AppShortcut 磁贴（见 FinanceAppShortcuts.swift 文件头）：
//  isDiscoverable 默认 true 已足够被自动化编辑器的动作搜索找到，
//  而磁贴/Siri 短语是给「用户主动触发」的动作准备的 —— 这个动作只该被刷卡触发。
//

import AppIntents
import CoreLocation
import Foundation
import os
import SwiftData

/// 这条路的面包屑走 `Logger`，**不走 `LedgerDiagnostics`**。
///
/// 理由是两条会被写成假话的断言，不是洁癖：
///  · `LedgerDiagnostics.begin()` 会把 `ledgerFlowEverRan` 置真（LedgerDiagnostics.swift:67），
///    而那个 key 是首页「还没开启极速记账」指路牌的**不可逆**判据
///    （TransactionListView.swift:570）。只配了钱包自动化、从没配过截图链路的用户，
///    第一次刷卡就会让那条指路牌永远消失 —— 而钱包自动化恰恰**覆盖不到**
///    网页/App 内的 Apple Pay，正是他最需要那条指路牌的时候。
///  · 面包屑那块面板的主语是**极速记账链路**（SettingsView.swift:422-431 那段注释把
///    「主语必须是那条链路」写死了，空态原话是「极速记账链路还没跑过」）。钱包这条路
///    写进去既冒名顶替，又会把上一次真的截图记账的记录冲掉 —— 而那条记录是那块
///    面板**唯一**的排障价值。
///  同一条边界，相册补账（PhotoBackfill）用 `LedgerDiagnostics.$isMuted` 达成；
///  这里连 `begin()` 都不该调，静音也拦不住它（静音只挡 step/finish）。
///
/// ⚠️ 与 `LedgerDiagnostics` 同一条隐私纪律：只记结构，不记金额、不记商户名。
private let walletLogger = Logger(subsystem: "personal.finance", category: "wallet-automation")

/// 成功回执的开关（2026-08-31 用户拍板）。**一个布尔，默认开 = 改动前的现状。**
///
/// ## 为什么住在这个文件里
///
/// 键跟着它管的那件事走（同 `LedgerDiagnostics` 里的 `ledgerFlowEverRan`、
/// `AppLock.swift` 里的 `AppLockGrace`）—— 它管的就是下面 `perform()` 末尾那句
/// `IntentDialog`，两者同屏可读。⛔ 别塞进 `Services/DisplayPreferences.swift`：
/// 那份文件的主语是**显示变体**（同一块功能长什么样），而这颗开关说的是
/// 「刷完卡要不要出声」——它压根不改任何一个像素。
///
/// ## suite 是 `.standard`，⛔ 不是 App Group
///
/// 钱包自动化以**后台无场景模式拉起主 App 进程**跑 `perform()`（文件头第一段），
/// 设置页那颗 Toggle 也在主 App 进程 —— 同一个 `UserDefaults.standard` 就够，
/// 读写姿势与 `ReviewRemark.isEnabled` 逐字相同。widget 与两个扩展**都不读它**
/// （回执只发生在这一条路上），所以 ⛔ 不必像 `ApproxSymbol` 那样住 App Group：
/// 那一格是为「另一个进程也要读」付的钱，这里没有那个买主。
enum WalletReceipt {

    /// UserDefaults / @AppStorage 共用键。**只在这里定义一次。**
    /// ⚠️ 它同时是 `scripts/check-capability-registry.py` 认的那个键：加它就必须同时加
    /// `walletReceiptEnable` / `walletReceiptDisable` 两条能力，否则那道机检红。
    static let storageKey = "walletReceiptShown"

    /// 默认**弹**：改动前的现状，老用户升上来一个字都不变。
    static let defaultOn = true

    /// 这次成功要不要出声。
    ///
    /// ⚠️ 默认档是 true，所以必须走「先问键在不在」那道手续（`bool(forKey:)` 对不存在的
    /// 键返回 false，直接读会把「从没设过」错当「用户关掉了」= 全体老用户升级即静音）——
    /// 同 `ApproxSymbol.isOn` / `AppLockGrace.current`。`ReviewRemark.isEnabled`
    /// 不需要这道手续，正是因为它的默认档是 false。
    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: storageKey) != nil else { return defaultOn }
        return defaults.bool(forKey: storageKey)
    }

    /// 唯一写入点（同 `AmountPrivacy.set` / `ApproxSymbol.set` 的纪律）。
    static func set(_ on: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: storageKey)
    }
}

struct LogWalletTransactionIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Wallet Transaction"
    // searchKeywords：自动化编辑器的动作搜索框里能打出来的词，
    // 与 SmartLedgerImageIntent / OpenQuickAddIntent 同一套抓手逻辑。
    // ⛔ App Intents 元数据（标题、说明、搜索词、参数标题 / 说明、摘要、磁贴短语）里不许出现 apple / siri（不分大小写）：苹果送审机检 ITMS-90626 会整包退回 —— 1.0 送审包就因这里原来写的 "Apple Pay" 被退过一次。
    static var description = IntentDescription(
        "Silently logs a card payment handed over by a Wallet automation — no confirmation, the app stays in the background.",
        searchKeywords: ["Smart Tally", "wallet", "card payment", "transaction", "expense", "记账"])
    // ⚠️ 必须 false：钱包自动化在后台无场景模式跑 perform()，
    // 改成 true 等于每刷一次卡就把 App 顶到用户脸上。
    // scripts/check-appintents-metadata.py 钉着这一条。
    static var openAppWhenRun: Bool = false

    // Amount 是五个字段里唯一必填的：没有金额就没有这笔账。
    // 类型是 String 不是 Double —— Wallet 给的是设备区域格式化的货币文本（"£6.22" /
    // "1.234,56 €"），而且社区实测绑 Double 偶发 0.0（DTS thread 797233 未解）；
    // 拿原文自己解析，坏值才拒得掉、也才能在报错里回显给用户看。
    @Parameter(title: "Amount")
    var amount: String

    @Parameter(title: "Merchant")
    var merchant: String?

    @Parameter(title: "Card")
    var card: String?

    @Parameter(title: "Date")
    var date: Date?

    // description 里点名「3-letter code」：非 ISO 码会被当成没填（makeDraft 的 ISO 校验），
    // 所以得先告诉用户这里要的是什么，别让他把 Merchant 拖上来。
    @Parameter(title: "Currency",
               description: "A 3-letter code such as GBP. Leave empty to detect it from the amount's currency symbol, falling back to your main currency.")
    var currency: String?

    // v7（P1-E6，2026-11-09）：**新增**的第六个参数，可选。位置只来自这里（用户决策 13：App 内不请求定位）——
    // 用户在自动化里加一个「获取当前位置」动作接到这一格，线下刷的每一笔就带上坐标，进 26 屏今天的路线。
    // ⚠️ 上面五个一个字没动（文件头那条纪律）；新增一个可选参数不会让已配好的自动化变「需要修复」（没接的就是 nil）。
    // 标题 / 描述英文、不走 L()（元数据纪律同上）。设置「小票带位置」关着 → perform 里丢弃（`receiptLocation`）。
    @Parameter(title: "Location",
               description: "Optional. Add a 'Get Current Location' action in your automation and pass it here.")
    var location: CLPlacemark?

    static var parameterSummary: some ParameterSummary {
        Summary("Log a Wallet payment of \(\.$amount)") {
            \.$merchant
            \.$card
            \.$date
            \.$currency
            \.$location
        }
    }

    // 返回形态就是 ProvidesDialog 一项，别加别的：OpensIntent / Snippet 在这个
    // 后台宿主里要么被框架丢弃要么画不出来（SmartLedgerImageIntent 文件头两案）。
    // 编译产物实测 outputFlags == 4，scripts/check-appintents-metadata.py 按整值钉着。
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        walletLogger.info("🍎 wallet automation fired (background)")

        var draft: TransactionDraft
        do {
            draft = try Self.makeDraft(amount: amount,
                                       merchant: merchant,
                                       card: card,
                                       date: date,
                                       currency: currency,
                                       homeCurrency: HomeCurrency.current)
        } catch {
            // ⚠️ 只记「解析失败」这个结构，**不记金额原文** —— 原文只进抛出去的那条
            // dialog（用户在自动化那头当场看映射错在哪），日志里不留账本内容。
            walletLogger.error("🍎 amount unparseable — nothing saved (no guessing)")
            throw error
        }
        // v7（E6）：快捷指令传来的坐标 ——「小票带位置」开着才存，关着丢弃（判定在纯函数 `receiptLocation` 里，单测钉着）。
        draft.location = Self.receiptLocation(from: location, locationOnReceipts: StreetSettings.locationOnReceipts)

        // 币种来源与两种已知坏字段形态（商户空 / 日期缺省）都是结构性信息，可以记。
        // 位置只记「有没有、存没存」，⛔ 不记坐标与地名。
        let shape = "currency source=" + currencySource
            + (draft.merchant.isEmpty ? ", empty merchant" : "")
            + (date == nil ? ", date defaulted to now" : "")
            + (location == nil ? "" : (draft.location == nil ? ", location dropped" : ", location kept"))
        walletLogger.info("🍎 parsed (\(shape, privacy: .public))")

        let outcome: TransactionManager.SaveOutcome
        do {
            outcome = try TransactionSharedLogic.saveAndFinish(
                draft: draft,
                rule: .none,               // ⛔ 自动化路径绝不写规则表（毒化前科）
                isAutoRecord: true,
                categoryIsExplicit: false,
                source: ReceiptSource.shortcut)
        } catch {
            walletLogger.error("🍎 save failed (\(String(describing: type(of: error)), privacy: .public))")
            throw error
        }
        if outcome.wasDuplicate {
            walletLogger.info("🍎 hit the 60s idempotency guard — reused the existing row")
        } else {
            walletLogger.info("🍎 saved (wallet automation, silent)")
        }

        // 当场取值（SmartLedgerImageIntent 的 SavedSummary 同款卫生习惯）：
        // dialog 在 perform 返回之后才渲染，@Model 的字段不留到那之后再读。
        // 分类必须读**存进去的那一笔**：草稿传的是空串，真值是规则引擎在 save 里裁的。
        // ⚠️ 这些字段在「定店」之前就取出来：定店要等云端 / 手机模型好几秒，这几秒里用户可能把这一张删了，
        //    删掉之后的 @Model 别再去读。分类那一格定店之后可能变（挪进了某家店）—— 下面取 `shopResult.movedTo`。
        let tx = outcome.transaction
        let txMerchant = tx.merchant
        let txCurrency = tx.currencyCode
        let txAmount = tx.amount
        let savedCategory = tx.category
        let txDate = tx.date
        let txCreatedAt = tx.createdAt
        let txID = tx.id

        // ⭐ 先记、再问、问到了悄悄挪（2026-11-18 所有者；文件头 + `WalletShopPicker` 文件头）。保存已经落库，这一步只可能把「其他」换成一家店：
        // 不抛错、不通知、不弹；日志只记结构。⛔ 这是「规则与 AI 都不许自动改写已有账」那条铁律唯一被批准的例外，
        // 范围卡死在「这一趟刚记下、还在其他里的这一张」（`WalletShopPicker.commit`）。
        let shopResult = await WalletShopPicker.live(context: SharedModelContainer.shared.container.mainContext)
            .assign(outcome)
        walletLogger.info("🍎 \(shopResult.logLine, privacy: .public)")
        // 回执上印的是定店之后的那家店（没挪 = 保存时的样子）。`receiptText` / `receiptBody` 一个字没动，没有别的出口。
        let txCategory = shopResult.movedTo ?? savedCategory

        // 洞察 suffix —— 逐字照 SmartLedgerImageIntent 的七行契约：
        // milestoneFact ?? (rolls ? saveInsightFact : nil)，只挂真保存分支；
        // 幂等命中分支挂的是指路句（真买了两次的用户也要有出路），不挂洞察。
        //
        // ⚠️ 做成**闭包**而不是就地算出一个值（2026-08-31 回执开关）：静音档下它一次都
        //    不该被求值 —— `saveInsightFact` 要把当月的行整段捞出来，那趟查询只为一句
        //    没有任何人会看见的话。求值点在 `receiptText` 里、且在开关那道 guard 之后。
        let insightSuffix: () -> String? = {
            if outcome.wasDuplicate {
                return L("如果你真的又买了一笔，请在 App 里手动记。",
                         "If you really made another purchase, log it manually in the app.")
            }
            // ⚠️ 这里不再直接抓着 `tx`（@Model）：保存与拼回执之间隔着最长约十几秒的「定店」，这几秒里用户可能把这一张删了，
            //    删掉之后的 @Model 别再去读。改成按 `txID`（定店之前取出的）重新取一次 —— 见 `insightLine`。
            return Self.insightLine(forTransactionID: txID, createdAt: txCreatedAt, txDate: txDate,
                                    context: SharedModelContainer.shared.container.mainContext)
        }

        // ⭐ 回执开关那道 guard（判据只有 `receiptText` 里那一处）。
        // ⛔ **失败路径够不到这里** —— 上面三处 `throw` 早就返回了，静音只静成功。
        guard let receipt = Self.receiptText(wasDuplicate: outcome.wasDuplicate,
                                             merchant: txMerchant, currency: txCurrency,
                                             amount: txAmount, category: txCategory,
                                             date: txDate, suffix: insightSuffix) else {
            walletLogger.info("🍎 receipt muted by preference — saved, said nothing")
            return Self.silentSuccess()
        }
        return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral: receipt)))
    }

    /// 「成功，但一个字都不说」。
    ///
    /// ⚠️⚠️ **⛔ 不能写成 `.result()`**：那一支的具体类型是
    /// `IntentResultContainer<Never, Never, Never, Never>`，`Dialog == Never` ⇒ 它压根
    /// 不满足 `ProvidesDialog`（本机 SDK 实核：`extension IntentResultContainer:
    /// ProvidesDialog where Dialog == IntentDialog`，iPhoneOS26.5.sdk），而 `perform()`
    /// 的不透明返回类型要求两个 `return` 是**同一个**具体类型。
    /// ⭐ 于是走另一条路：拿带 dialog 的那个容器，再把它公开可写的 `dialog`（类型就是
    /// `IntentDialog?`）置 nil —— 类型不变、这次返回没有回执。
    /// ⚠️ 签名一个字没动 ⇒ 编译产物的 `outputFlags` 仍是整值 4，
    /// `scripts/check-appintents-metadata.py` 那条契约不受影响（钉的是签名不是返回值）。
    /// ⏳ **真机零次**：钱包触发器在模拟器里不存在，「置 nil 到底弹不弹横幅」只能真机验 ——
    /// 复验步骤在 `scratchpad/launch/device-test-2026-08-30.md`。
    private static func silentSuccess()
        -> IntentResultContainer<Never, Never, Never, IntentDialog> {
        var result = IntentResultContainer<Never, Never, Never, IntentDialog>
            .result(dialog: IntentDialog(stringLiteral: ""))
        result.dialog = nil
        return result
    }

    // MARK: - 洞察那一行（纯静态，单测入口）

    /// 回执尾巴那一句洞察：`milestoneFact ?? (rolls ? saveInsightFact : nil)`（SmartLedgerImageIntent 的七行契约，口径一字没动）。
    ///
    /// ⭐ **按 `id` 重新取这一张小票再算**（2026-11-18，加「定店」之后）：保存与拼回执之间隔着最长约十几秒的定店，
    /// 这几秒里用户可能把这一张删了。取不到（已被删）⇒ `nil`，洞察那一行不挂、回执其余照旧；
    /// 取到了就把**重新取到的那一个**交给 `milestoneFact` / `saveInsightFact`，⛔ 不用 perform 里更早抓着的那个对象。
    /// 只在真保存分支上被调用（幂等命中那一支只回指路句、不读小票）。
    ///
    /// - Parameters:
    ///   - createdAt / txDate: 保存时就取好的标量（定店之前），不再从 @Model 上读。
    @MainActor
    static func insightLine(forTransactionID id: UUID,
                            createdAt: Date,
                            txDate: Date,
                            context: ModelContext,
                            now: Date = Date(),
                            calendar: Calendar = .current,
                            lang: String = AppLanguage.current) -> String? {
        var fetch = FetchDescriptor<Transaction>(predicate: #Predicate<Transaction> { $0.id == id })
        fetch.fetchLimit = 1
        guard let fresh = (try? context.fetch(fetch))?.first else { return nil }
        let manager = TransactionManager(context: context)
        guard let fact = manager.milestoneFact(afterSaving: fresh)
                ?? (SaveInsight.rolls(seed: SaveInsight.seed(for: createdAt))
                    ? manager.saveInsightFact(for: fresh, now: now)
                    : nil) else { return nil }
        // money-blur: 豁免（Siri/快捷指令回执，同 `LogSentenceIntent` 那条）。
        return SaveInsight.text(fact, txDate: txDate, lang: lang, now: now, calendar: calendar)
    }

    // MARK: - 组草稿（纯静态，单测入口）

    /// 五个脏参数 → 一份能直接交给 `saveAndFinish` 的草稿。无 AppIntents 依赖。
    ///
    /// - Parameter homeCurrency: 调用方传 `HomeCurrency.current`。做成参数而不是就地读，
    ///   一是单测不碰 UserDefaults，二是把「⛔ 不许写死币种兜底」钉在签名上 ——
    ///   这里没有任何一个 ISO 码字面量（老版 `?? "CNY"` 的前科）。
    static func makeDraft(amount: String,
                          merchant: String?,
                          card: String?,
                          date: Date?,
                          currency: String?,
                          homeCurrency: String) throws -> TransactionDraft {
        let parsed: (amount: Double, inferredCurrency: String?)
        do {
            parsed = try WalletAmountParser.parse(amount)
        } catch WalletAmountParser.ParseError.zeroAmount {
            // ⚠️ 单列一句，别折进 amountUnparseable：0 这个结果**不代表映射错了**。
            // 加油站/充电桩的预授权就是 0 元，映射完全正确；而 amountUnparseable 的
            // 文案是「请检查金额字段的映射」—— 指着用户去改一个没坏的东西，
            // 他重配一遍自动化只会白折腾，下次刷卡照样是 0。
            throw LedgerIntentError.amountIsZero(amount)
        } catch {
            // 其余两种拒收形态（读不出数 / 非有限）对用户是同一句话：
            // 金额读不出来 + 原文回显 + 检查映射的指路。
            throw LedgerIntentError.amountUnparseable(amount)
        }

        // 币种优先级：参数（**合法且** trim 非空）> 解析器从符号推断 > 主币种。
        //
        // ⚠️ 参数必须过 ISO 校验，这不是给「参数优先」打折 —— 「参数赢过推断」和
        // 「参数得是个币种码」是两件事。落库层刻意不兜（TransactionManager.save 的注释
        // 明写「⛔ 只做大小写/空白归一，不做非 ISO 码回落本币」，因为改写一笔账的币种
        // 比多一行严重），而这条路**没有确认卡片**：截图那条路上同样的坏值会被
        // DraftAudit 判成 score 1.0 的疑点顶进卡片（DraftAudit.swift:451），这里没人接。
        // 用户在自动化编辑器里把 Merchant 拖到 Currency 上，库里就会长出一个
        // currencyCode = "TESCO STORES 3421" 的分组：monthTotals 按原串分组、
        // CurrencyConversion.swift:79 会把未知码整条丢出折算 —— 那笔钱从此不进任何合计。
        // 非法值按「没给」处理，接着落到推断/主币种，不写死任何币种字面量。
        // 归一化用 DraftAudit.canonicalCurrency（"ZŁ"→PLN 这类本地叫法），与截图路同一张表。
        let paramCurrency = currency.map { DraftAudit.canonicalCurrency($0) }
            .flatMap { DraftAudit.isKnownCurrencyCode($0) ? $0 : nil }
        let resolvedCurrency = paramCurrency
            ?? parsed.inferredCurrency.flatMap { DraftAudit.isKnownCurrencyCode($0) ? $0 : nil }
            ?? homeCurrency

        // 商户：trim 后**允许空串**（模型合法，列表/详情/回执都有「未知商户」显示兜底）。
        // ⛔ 不折成 "Unknown" 哨兵 —— 存一个假名字进库，事后就分不清
        // 「Wallet 真没给」和「商户真叫 Unknown」。
        let cleanMerchant = (merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // 卡名：参数非空用参数，否则 "Apple Pay" ——
        // cardName 必须非 nil，否则 TransactionManager.save 会给这笔打上
        // 「AI自动记账」的假标签（它不是 AI 记的，是刷卡记的）。
        let cleanCard = card?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cardName = (cleanCard?.isEmpty == false) ? cleanCard! : "Apple Pay"

        return TransactionDraft(
            amount: parsed.amount,
            currency: resolvedCurrency,
            merchant: cleanMerchant,
            // 空串 → saveAndFinish 还原成 nil → TransactionManager.save 内走
            // suggestCategory 规则引擎：用户自建规则天然优先。保存这一步 AI 不掺和；
            // 规则没命中（存成「其他」）之后的「定店」才问 AI（`WalletShopPicker`，见文件头 2026-11-18 那条）。
            categoryName: "",
            date: date ?? Date(),        // date 参数只管交易日期；createdAt 由模型自己写
            cardName: cardName
        )
    }

    // MARK: - 位置（v7 · E6，纯静态，单测入口）

    /// 快捷指令传来的地点 → 要不要存、存成什么（`TransactionDraft.location`，`saveAndFinish` 原样落到
    /// `latitude / longitude / locationName`）。无 AppIntents 依赖之外的状态，单测直接吃。
    static func receiptLocation(from placemark: CLPlacemark?, locationOnReceipts: Bool) -> TransactionDraft.LocationData? {
        guard let placemark, let coordinate = placemark.location?.coordinate else { return nil }
        return receiptLocation(latitude: coordinate.latitude, longitude: coordinate.longitude,
                               name: placemark.name, thoroughfare: placemark.thoroughfare,
                               locationOnReceipts: locationOnReceipts)
    }

    /// 判定本体（标量版）：
    /// · 设置「小票带位置」关着 → nil（丢弃，⛔ 不存）；
    /// · 坐标不合法（非有限 / 纬度不在 −90…90 / 经度不在 −180…180）→ nil；
    /// · 地名 = placemark 的 `name`，没有就用 `thoroughfare`（街名）；trim 后空串当没有（库里「没有地名」只有 nil 一种表示）。
    static func receiptLocation(latitude: Double, longitude: Double, name: String?, thoroughfare: String?,
                                locationOnReceipts: Bool) -> TransactionDraft.LocationData? {
        guard locationOnReceipts else { return nil }
        guard latitude.isFinite, longitude.isFinite,
              (-90.0...90.0).contains(latitude), (-180.0...180.0).contains(longitude) else { return nil }
        func clean(_ raw: String?) -> String? {
            guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        return TransactionDraft.LocationData(lat: latitude, lon: longitude, name: clean(name) ?? clean(thoroughfare))
    }

    // MARK: - 回执（纯静态，单测入口）

    /// **这一次成功要不要出声，出声说什么。**开关的唯一判据点。
    ///
    /// - Returns: 开关开着 → 拼好的整段回执；关着 → `nil`（= 成功，但一个字都不说）。
    ///
    /// ⭐ 门控放在这里而不是 `perform()` 里，是为了让它**测得到**：`perform()` 要容器、
    /// 要后台宿主，单测碰不着；这个函数吃标量、`defaults` 可注入，与 `receiptPrefix` /
    /// `receiptBody` 同一条约定（`LogWalletTransactionReceiptTests` 钉住）。
    /// ⛔ **别在 `perform()` 里再判一次开关** —— 同一句话两个实现，它们迟早分家。
    ///
    /// ⚠️ **这个函数只在成功族上被调用**（真保存 / 幂等命中）。解析失败、金额 0、
    /// 落库失败三条路在 `perform()` 里就 `throw` 出去了，一个字都不经过这里 ——
    /// 「静音只静成功、失败永远出声」这条裁定的结构性保证就是这句话。
    ///
    /// - Parameter suffix: 洞察尾巴，**闭包不是值**：静音档下它一次都不该被求值
    ///   （`saveInsightFact` 要捞当月整段行）。求值点在开关的 guard 之后。
    static func receiptText(wasDuplicate: Bool,
                            merchant: String,
                            currency: String,
                            amount: Double,
                            category: String,
                            date: Date,
                            suffix: () -> String?,
                            now: Date = Date(),
                            calendar: Calendar = .current,
                            lang: String = AppLanguage.current,
                            defaults: UserDefaults = .standard) -> String? {
        guard WalletReceipt.isOn(defaults) else { return nil }
        var lines = [receiptPrefix(wasDuplicate: wasDuplicate, txDate: date,
                                   now: now, calendar: calendar, lang: lang),
                     receiptBody(merchant: merchant, currency: currency, amount: amount,
                                 category: category, date: date, lang: lang)]
        if let tail = suffix() { lines.append("\n" + tail) }
        return lines.joined(separator: "\n")
    }

    /// 回执首行。诚实分叉两道：幂等命中 ≠ 已保存（两句话必须分开说）；
    /// 交易日期落在非当前月时点名月份（照 RecurringDueSheet「进了7月的账本」的
    /// 同款解药 —— 账进的是交易日期那个月，而用户的概览多半停在本月，
    /// 不点名就是「我的钱找不到了」）。
    static func receiptPrefix(wasDuplicate: Bool,
                              txDate: Date,
                              now: Date = Date(),
                              calendar: Calendar = .current,
                              lang: String = AppLanguage.current) -> String {
        if wasDuplicate {
            return L("这笔刚记过，没有重复记:", "Already logged a moment ago — not logged twice:", lang)
        }
        guard !calendar.isDate(txDate, equalTo: now, toGranularity: .month) else {
            return L("已保存:", "Saved:", lang)
        }
        // 月名（跨年自动带年份）复用 RecurringDueSheet 的唯一实现，别手写第二份。
        let label = RecurringDueSheet.monthLabel(txDate, lang, now: now)
        return L("已保存，进了\(label)的账本:", "Saved into your \(label) ledger:", lang)
    }

    /// 四行摘要，格式与 `SmartLedgerImageIntent.summaryText`（确认框 `summaryDialog` 的正文）对齐
    /// （那边吃的是草稿；这边吃**已入库的真值**）。两处的 emoji 行序号一旦要改必须一起改 ——
    /// ⭐ 2026-10-13 起这句有机器读者：`SmartLedgerSummaryTextTests` 把同一组标量喂给两边、六种语言逐字对拍
    /// （F-10 那次那边的分类行也改走 `CategoryChip.displayName`，两边从此连哨兵的显示都一致）。
    // money-blur: 快捷指令已保存回执只造串，与确认/成功片段同属确认面。
    static func receiptBody(merchant: String,
                            currency: String,
                            amount: Double,
                            category: String,
                            date: Date,
                            lang: String = AppLanguage.current,
                            using money: (Double, String) -> String = { MoneyFormatter.string($0, code: $1) }) -> String {
        // 显示层兜底：空商户 → 「未知商户」（与列表/详情同一句），库里存的仍是空串。
        let shownMerchant = merchant.isEmpty ? L("未知商户", "Unknown merchant", lang) : merchant
        return """
        🏠 \(shownMerchant)
        💰 \(money(amount, currency))
        🏷️ \(ShopNaming.displayName(canonical: category, lang: lang))
        📅 \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted)
                                .locale(appLocale(lang))))
        """
    }

    // MARK: - 诊断辅助

    /// 币种是哪一层拍的板（只给 `walletLogger` 用的结构性信息，不含币种码与金额）。
    /// 重解析一次金额文本的代价可忽略；makeDraft 的返回类型是契约钉死的，
    /// 不为一条日志改它的签名。
    ///
    /// ⚠️ 判据必须与 makeDraft **逐条同款**（含那道 ISO 校验）：报 "parameter" 而实际
    /// 走了推断，排障时读到的是假话 —— 「用户填了个非币种码」恰恰是最该看见的那种。
    private var currencySource: String {
        if let raw = currency,
           DraftAudit.isKnownCurrencyCode(DraftAudit.canonicalCurrency(raw)) {
            return "parameter"
        }
        if currency?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return "parameter rejected (not an ISO code)"
        }
        if (try? WalletAmountParser.parse(amount))?.inferredCurrency != nil {
            return "inferred from symbol"
        }
        return "home currency"
    }
}
