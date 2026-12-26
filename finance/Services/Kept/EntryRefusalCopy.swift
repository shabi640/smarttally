//
//  EntryRefusalCopy.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：搬自已删除的 `finance/SmartSettingsView.swift`（1.0 的助手页）里
//  「波 4 的两族拒绝话术」`EntryRefusalCopy` —— 纯文案函数，零 SwiftUI，代码一个字节没改。
//  保留理由：掌柜的保留服务（`EntryRef`、`EntryEditSchema`、`SingleEntryEdit`、`IOUSettleLedger`）
//  只回拒绝的枚举（`EntryRefRejection` / `EntryEditRefusal`），把它们说成人话的就是这里；
//  E7 的 KeeperEngine 出 `say(String)`（拒绝一句话）时可以直接用。
//

import Foundation

// MARK: - 波 4 的两族拒绝话术（2026-09-02）

/// ⭐⭐ **单笔那一层的二十五句话**（`EntryRefRefusal` 十档 + `EntryEditRefusal` 十五档，2026-10-13 按两个枚举的
/// `case` 实数；10-02 加了回执商户校验与改币种拒绝，10-13 B095 ③ 加了回执时段否决 —— 以 `allCases` 为准）。
/// （2026-09-28 订正：这里原来写「十八句 / 十档」—— `EntryEditRefusal` 自波 4 落地那一刻起就是十四档，
///  「落库那一步才看得出来」那四档当时没数进去。）
///
/// ## ⚠️ 为什么它是一个**文件作用域的 enum**、而不是 View 上的两个 private 方法
/// B4-01 的派工书写的是「判据在枚举上、**话术在 `SmartSettingsView`**」——
/// 这一条一个字没变（话术仍然在本文件里、仍然走 `L()`）。变的只有**可测性**：
/// `private` 连 `@testable import` 都提升不到，而这些话里有一条
/// **不许与 `needsNarrowerScope` 那句共用**的硬约束（两条闸挡的是相反的错），
/// 而那条约束没有机器读者就等于没有。形状先例是
/// `IOUSettleLedger.Refusal.text` / `ExpenseClaimLedger.Refusal.text`
/// （两族都把话术做成了可测的静态函数）。
/// ⚠️ `LedgerEditRefusal` / `LedgerQueryRefusal` 那两族**照旧留在 View 上**：
/// 它们的枚举住在评测台编译的那几个文件里（⛔ 不许出现 `L()`），
/// 而这两族的枚举住在 App 侧 —— 分工的**理由**不同，⛔ 别顺手把那两族也搬过来。
///
/// 2026-09-28 UI 简化第三轮（规格：拒绝话术 = 限制事实 + 下一步，⛔ 不自我辩解、不拟人）：
///   `entryRef` 五句（emptyLedger / tooMany / badIndex / noReceipt / staleReceipt）与 `entryEdit`
///   四句（amountOutOfRange / notAnOpenClaim / receivedNotApplicable / entryGone）改成短句 ——
///   删的是「我不知道是哪一笔」「我更有把握」「这两种情况我不改」这类自述与「所以… / 于是…」的推理。
///   `WaveFourRefusalCopyTests` 那三条约束照旧成立：每句带出路（事实陈述那四档照旧豁免）、
///   不借 `needsNarrowerScope` 那半句、全部两两不同。
enum EntryRefusalCopy {

    /// 定位失败及回执校验的拒绝话术；数量由 EntryRefRefusal.allCases 的六语读者核对。
    ///
    /// ⚠️⚠️ **⛔ 一句都不许与 `editRefusalText(.needsNarrowerScope)` 共用** ——
    /// 那一句说「说清楚是哪家店或哪个分类」（**加一个条件**），
    /// 这一族说「把已有条件**收到唯一**」。两条闸挡的是相反的错
    /// （整段碑在 `EntryRef.swift` 文件头）。
    static func entryRef(_ rejection: EntryRefRejection, lang: String) -> String {
        switch rejection.refusal {
        case .receiptMerchantMismatch:
            return L("你说的商户与刚才那笔不一致。请打开要修改的账再试。",
                     "The merchant you named doesn’t match the last saved entry. Open the entry you want to change.",
                     lang)
        // ⭐ B095 ③（2026-10-13）：同上一档的形状（事实 + 打开那一笔），说的是时段那一半。
        case .receiptPeriodMismatch:
            return L("你说的时段与刚才那笔对不上。请打开要修改的账再试。",
                     "The time you mentioned doesn’t match the last saved entry. Open the entry you want to change.",
                     lang)
        case .emptyLedger:
            return L("账本里还没有账。说「咖啡 32」就能记一笔。",
                     "Your ledger is empty. Say “Coffee 32” to log an entry.",
                     lang)
        case .noMatch:
            // ⚠️ ⛔ 别说「说清楚是哪家店」——他**已经说了**，只是没对上。
            return L("按你说的条件一笔都没对上。换个时段或者换家店试试，比如「上个月咖啡那笔」。",
                     "Nothing matched what you described. Try another stretch of time or another shop — for example “that coffee last month”.",
                     lang)
        case .tooMany:
            return L("对上了 \(rejection.matchedCount) 笔。说个金额或日期缩到一笔。",
                     "\(rejection.matchedCount) entries match. Add an amount or a date to narrow it to one.",
                     lang)
        case .notEnoughEntries:
            return L("账本里一共才 \(rejection.ledgerCount) 笔，数不到你说的那一笔。",
                     "There are only \(AssistantActionRecord.entryCountEN(rejection.ledgerCount)) in the ledger — I can’t count that far back.",
                     lang)
        case .badIndex:
            return L("没读懂是倒数第几笔，请说店名或金额。",
                     "Couldn’t tell which one back you meant — name the shop or the amount.",
                     lang)
        case .noReceipt:
            // ⚠️ ⛔ **绝不静默降级成「账本里最新那一笔」**（碑在 `EntryRef.justLogged`）。
            return L("这次对话里还没记过账。你说的是哪家店的那笔？",
                     "Nothing has been logged in this conversation yet. Which shop was it?",
                     lang)
        case .receiptGone:
            // ⚠️ 逐字复用 `deleteLoggedEntry` 里那句现成的（⛔ 别另写一句）。
            return L("那一笔已经不在账本里了。", "That entry is no longer in your ledger.", lang)
        case .staleReceipt:
            // ⚠️ 「下面」指的是这张卡上紧跟着的那两行证据（`EntryRefRejection.samples` 在这一档恰好两笔）。
            return L("在那之后又多了一笔。你说的是下面哪一笔？",
                     "Another entry came in after that one. Which of these do you mean?",
                     lang)
        }
    }

    /// 单笔那一层的拒绝话术；数量由 EntryEditRefusal.allCases 的六语读者核对。
    /// （事实陈述那三档例外，见 `.nothingToRepay` 那条注释）。
    static func entryEdit(_ refusal: EntryEditRefusal, lang: String) -> String {
        switch refusal {
        case .currencyChangeNotSupported:
            return L("币种改不了；记错了币种，删掉再记一次。",
                     "The currency can’t be changed; if it’s wrong, delete the entry and log it again.",
                     lang)
        case .amountUnreadable:
            return L("我没读出要改成多少。用阿拉伯数字说一遍，比如「那笔应该是 4.5」。",
                     "I couldn’t read the new amount. Use digits — for example “that one should be 4.5”.",
                     lang)
        case .amountOutOfRange:
            // ⚠️ 三种成因合成一句（0 / 已经是这个数 / 退款方向），而**下一步只有一条**：
            //    换一个不是 0 的数再说一遍；要改成退款去它的小票页贴「退款」（1.1：退款是小票上的一张贴纸）。
            return L("金额不能是 0，也不能和原来一样。换一个数再说；要改成退款，到它的小票页贴「退款」。",
                     "The amount can’t be 0 or the same as before. Try another number; to make it a refund, add the “Refund” sticker on its receipt page.",
                     lang)
        case .warrantyDateUnclear:
            // ⭐ AW4 ㉔（2026-11-01，AW5-F02 · 裁定 D-5 = 方案 A）：「N 年」那一句教的是**点名这一笔的整句**
            //   （六语各带路由那一跳现成的「这一笔」改动词标记：这笔 / this entry / cette dépense / diese Buchung /
            //   ese gasto / essa despesa）—— 照着说一遍，路由由先验定成改动词（模型那一票碰不到），
            //   `EntryEditRules` 读出「从购买日起 3 年」。修前教的是裸短语（「保修 3 年」/ “3 year warranty” /
            //   « garantie 3 ans » / „3 Jahre Garantie“ / «garantía de 3 años» / «garantia de 3 anos»）：
            //   零模型 trace（037bd532 那棵树编的二进制）前五种落 chips，葡语那一句被短句形状读成一张
            //   金额 3、主币种的记账草稿（`AW4WarrantyExampleTests` 钉着）。
            //   ⛔ 改引号里的说法之前先跑那条读者（它从这一串里现抠引号内容）。
            return L("保修到哪个月？说「保修到 2029 年 3 月」，或者说「这笔账保修 3 年」我按购买日算。",
                     "Which month does the warranty run to? Say “warranty until March 2029”, or “this entry has a 3 year warranty” and I’ll count from the purchase date.",
                     lang)
        case .warrantyInThePast:
            return L("那个日子已经过去了 —— 是不是年份说错了？",
                     "That date has already passed — did you mean a different year?", lang)
        case .notAnOpenClaim:
            return L("那一笔不是还在等到账的报销。要报销，先在它的小票页贴「报销」。",
                     "That entry isn’t a claim waiting to be paid back. To claim it, add the “Claim” sticker on its receipt page.",
                     lang)
        case .receivedUnreadable:
            return L("实收多少？用阿拉伯数字说一遍，比如「只报回来 30」。",
                     "How much came back? Use digits — for example “they only paid back 30”.",
                     lang)
        case .receivedNotApplicable:
            // ⚠️ 三种成因（实收 > 垫付 / 实收是负数 / 原行是退款）由
            //    `ExpenseClaimLedger.Refusal` 分档，这一句是它们的共同出路。
            return L("实收不能超过垫付额，退款也不能这样结清。请说一个不超过垫付额的数。",
                     "What came back can’t exceed what you paid out, and a refund can’t be settled this way. Give an amount no larger than what you paid out.",
                     lang)
        case .noCounterparty:
            // ⚠️⚠️ **两句出路，缺一不可**（2026-09-02 本机实跑改的）：这一档有**两种**成因 ——
            //   ① 句子里没点名（说个名字就好）；② 点了名，但钱庄的借还里**根本没有
            //   跟这个人的欠条**。而 ② 正是 B4-06 之前 `Zhang San paid me back 200`
            //   落在「记一笔」上时唯一被服务到的那一族用户 —— 只说「说个名字」
            //   等于把他们扔在半路（他们说的名字没错，错的是账本里没有那笔借出）。
            //   ⇒ 第二句把那条路补回来。
            return L("我在钱庄的借还里没找到跟这个人的欠条。说个名字试试，比如「老王把欠我的还了」；要记一笔新的借出，说「借给老王 200」。",
                     "I couldn’t find an IOU with that person. Try naming them — for example “Wang paid me back” — or say “lent Wang 200” to log a new loan.",
                     lang)
        case .ambiguousCurrency:
            // ⭐⭐ 门 A 绝不跨币种（宪章⑨）：说不出币种就拒，⛔ 不许挑一格。
            return L("这个人在不止一种币种上还有账，钱只能按一种币算。你说的是下面哪一格？",
                     "They still owe (or are owed) in more than one currency, and money only settles one at a time. Which of these did you mean?",
                     lang)
        // ⭐ 落库那一步才看得出来的四档（⛔ 一句都不许再借 OCR 那句「没有检测到文本」）。
        case .alreadyFiled:
            // ⚠️ 与 `IOUSettleLedger.Refusal.nothingToFile` 那句逐字同一句（`AW4FixesTests` 钉着两份相等；⛔ 别另写一句）。
            return L("这些欠条已经都结清了。",
                     "These IOUs are already settled.", lang)
        case .entryGone:
            return L("那一笔在这中间已经不在账本里了，再说一次。",
                     "That entry left the ledger in the meantime — say it again.",
                     lang)
        case .bucketGone:
            // ⚠️ 逐字复用 `IOUView.confirmDoor` 那句现成的（⛔ 别另写一句）。
            return L("那几笔账已经不在了。", "Those entries are no longer there.", lang)
        case .balanceChanged:
            // ⚠️ 同上。⭐ 它挡的是「卡上说 £40、库里落 −£15」那件事。
            return L("这几笔账在这中间变过了，再看一眼。",
                     "These entries changed in the meantime — take another look.", lang)
        case .nothingToRepay:
            // ⚠️ 逐字复用 `IOUView` 那句现成的措辞族（⛔ 别另写一句）。
            // ⚠️⚠️ 它与 `.alreadyFiled` / `.bucketGone`（这一族）、`.receiptGone`（定位那一族）是
            //    **这二十二句里仅有的四条没有下一步的**，而那是刻意的：四句都是**事实陈述**
            //    （这个人已经两清了 / 那几张欠条已经全部结清了 / 那几笔不在了 / 那一笔不在了）——
            //    编一句「要不要记一笔新的借出」是把一个用户没提过的动作塞给他。
            //    `everyRefusalOffersAWayOut` 那条测试逐条豁免这四档并写着同一条理由。
            //    （2026-09-28 订正：这里原来写「十八句里仅有的两条」—— 落库那四档当时没数进去。）
            return L("这个人的账已经两清了。", "You’re all square with them already.", lang)
        }
    }

}

