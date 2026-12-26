//
//  EntryEditSchema.swift
//  finance
//
//  **对着「那一笔」做的五件事**（AI 全功能覆盖 · 波 4 · B4-02…B4-06，蓝图
//  `docs/ai-coverage-blueprint-2026-09-01.md` §3 波4 表）。
//
//  ⭐⭐ 这一层只回答**第二个**问题：「对那一笔做什么、新值是多少」。
//     「你说的是哪一笔」由 `EntryRef.swift` 回答（B4-01），⛔ 这里一行都不重写。
//     落库在 `SingleEntryEdit.swift`，话术在 `SmartSettingsView`。
//
//  ## ⚠️⚠️ 本波头号风险是**误指一笔**（🎯），而这个文件是那道风险的**分岔口**
//
//  今天（波 4 之前）一句「把刚才星巴克那笔删掉」走的是**批量**那条路：
//  模型抽出 `action=.delete` + `merchant=星巴克`，`hasScope` 为真（商户是一个货真价实的
//  筛选维）⇒ 咽喉放行 ⇒ **本期每一笔星巴克全被删掉**，而卡上说的是「删掉 12 笔」。
//  用户说的是**一笔**。⇒ 本波真正修的是这个，⛔ 不是「多给几条能力」。
//
//  ## ⭐ 三条闸，三个判据，⛔ 一格都不许共用
//
//  | | `LedgerEditRules.unsupported` | **本文件 `pointsAtOneEntry`** | `EntryRefRules.resolve` |
//  |---|---|---|---|
//  | 挡的错 | 改**太多** | 走**错路**（一句单笔话掉进批量） | 改**错那一个** |
//  | 判据 | `hasScope`（参数） | **措辞的单复数**（原话） | **命中数 ≠ 1**（账本） |
//  | 读账本吗 | ⛔ 不读 | ⛔ 不读 | ✅ 必须读 |
//  | 越宽 | 危险 | —— | 安全 |
//  | 越窄 | 安全 | —— | **危险** |
//
//  这一层的失败方向**不对称，而且两个方向都算得出来**（⛔ 别把它读成「保守就好」）：
//   · **该走单笔却没走**（少命中）⇒ 掉回批量那条路 ⇒「把刚才星巴克那笔删掉」删掉 12 笔。
//     **这正是本波要修的东西**，所以分岔的触发条件⛔ 不许写得太严。
//   · **不该走单笔却走了**（多命中）⇒ 命中数几乎必然 ≠ 1 ⇒ `EntryRefRules` 当场拒
//     （零写入、卡上说得出理由）。**一次误拒。**
//  ⇒ 结论：分岔宁可**多**命中一点。⚠️ 但那不等于可以乱收词 —— 见下面 `batchMarkers`
//    那张**反向**哨兵表的碑（它的方向恰好相反）。
//
//  ## ⭐ 零新模型跳（这是本波最值钱的一处设计，⛔ 别在这里加 schema）
//
//  这一层**一次模型调用都不加**：
//   · 「哪一笔」—— 复用「改」动词**已经抽过**的那一份（`LedgerEditRequest` 的筛选维），
//     映射成 `EntryScope`；
//   · 「做什么」—— 代码侧词表（本文件，确定性、零成本）；
//   · 「新值是多少」—— **代码侧从用户自己那句话里读**
//     （`LedgerQueryRules.numberRightAfter`，全 App 唯一那份「紧跟着的那个数」）。
//  ⇒ P9「凭空造金额」恒 0 那条不变量在这一层**结构上**成立：模型见不到这一格。
//  ⛔ 别为了「更聪明」给它加一个 schema —— 那一刻起「4.5」就可能是编出来的，
//    而一笔账的金额被静默改错在账单页上一个像素都看不出来。
//
//  ## ⛔ 这一层**没有**的东西（逐条写下理由，别顺手加）
//
//   · ⛔ 没有 `.latest(n)` 的语言入口 —— 整段裁定在 `refBuilder` 上；
//   · ⛔ 没有「改商户 / 改日期 / 改备注 / 改币种 / 改分类」——
//     整段裁定在 `EntryEditAction.setAmount` 上（B4-03 的翻案边界）；
//   · ⛔ 没有复合指法（先按回执再按筛选维）—— 碑在 `EntryRef` 上；
//   · ⛔ 没有「命中多笔就挑一笔」—— 那是 `EntryRefRules` 的事，而它当场拒。
//

import Foundation

// MARK: - 1. 对那一笔做什么（封闭词表）

/// 单笔（或单桶）那一层做得了的五件事。
///
/// ⚠️ **五档全部是「批量那条路结构上做不到」的事**，这不是巧合，是收表判据：
/// 一件在 `LedgerEditAction` 里已经有档的事（改分类 / 改档位 / 归档 / 改卡名 /
/// 共享标 / 税务标），⛔ 不许在这一层长出第二条路 —— 那就是「一个动作两份实现」。
/// 「单笔改分类」= 一次命中 1 笔的 `.recategorize`，卡上照样印那一笔，
/// ⛔ 别为它在这里开一档。
enum EntryEditAction: String, CaseIterable, Sendable, Hashable {

    /// ⭐ **B4-02**：「把刚才星巴克那笔删掉」。
    ///
    /// ⚠️⚠️ 它与 `LedgerEditAction.delete` 的**回滚档相反**，而那不是笔误：
    /// 批量删除恒 `canUndo == false`（`BulkActionPayload.canUndo` 那一支），
    /// 理由是 200 笔账的完整快照进不了 `UserDefaults`（`BulkEditLimits.undoCap` 那块碑）。
    /// **一笔**的完整快照进得去** ⇒ 蓝图那句「⛔ 它不该是 `.noUndo`——凭据拿得到」
    /// 在这一档上是字面成立的。⇒ 这一档**给撤销**（`EntryRowSnapshot` 逐格存下来，
    /// 撤销 = 照着它再写一行）。
    /// ⚠️ 代价如实记：**撤销回来的那一行是一个新的 `Transaction.id`** ——
    /// 旧的那一个随着删除永远消失了。凡是拿 id 认账的东西（另一条流水记录里的
    /// 回执、`warranty-<id>` 那条待发通知）在撤销之后指不回来，⛔ 别假装它们指得回来。
    case deleteOne

    /// ⭐⭐ **B4-03**：「那笔应该是 4.5 不是 45」。**只有金额一格。**
    ///
    /// ## 这是在案 `LedgerEditRefusal.fieldEdit` 的**收窄翻案**，⛔ 不是撤掉它
    ///
    /// 蓝图原话：「⚠️ 要**翻掉在案的 `fieldEdit` 拒绝** —— 那条今天是安全网，
    /// 翻案的前提是 B4-01 的闸真的立住了；翻案要在碑上写明**安全网换成了什么**。」
    ///
    /// **`.fieldEdit` 那条拒绝一个字都没删**（`LedgerEditRules.refusalMarkers` 逐字未动）。
    /// 变的只有一件事：在它前面多了一道**单笔分岔**，而分岔不命中的句子照旧掉进它。
    /// ⇒ 「把上个月的账都改成 50」（收波判据⑤ 点名那一句）**两道锁一起挡着**：
    ///   ① 它没有单数指示语 ⇒ 分岔结构上不触发；
    ///   ② 掉回批量那条路之后，`50` 不是一个分类 ⇒ `missingTargetCategory` 拒绝。
    ///
    /// ## 安全网换成了什么（四条，缺一条这次翻案就不该做）
    ///  ① **指对那一笔**：`EntryRefRules` 命中数 ≠ 1 当场拒（B4-01 整条）；
    ///  ② **读对那个数**：新值走 `LedgerQueryRules.numberRightAfter`（代码侧、
    ///     全 App 唯一一份「紧跟着的那个数」）⇒ 模型见不到这一格，编不出来；
    ///  ③ **看得见**：确认卡上印 before → after **两行**（金额是账单行的视觉锚点，
    ///     改错了一眼看得出）；
    ///  ④ **撤得回**：旧金额进还原凭据，撤销走同一张卡。
    ///
    /// ## ⛔ 其余五格**一格都不开**（逐格写下理由，⛔ 别下一波顺手补全）
    ///  · **商户 / 备注** —— 新值是**自由文本**，而「⛔ AI 永不填自由文本」那块碑
    ///    （`Transaction.note`）在这一格上一个字没松：波 3 给 `note` 翻案的判据逐字是
    ///    「值不是模型给的、是从用户那句话里**原样切下来**的一段」，而「改成什么」
    ///    这件事**切不出来** —— 一句「把商户改成星巴克」里没有任何分隔符告诉代码
    ///    哪一段是新名字（`notePrior` 靠的是「备注：」那个头 + 到句末）。
    ///  · **日期** —— 撞 P-01（绝对日期在案否决），而那一条的第 ③ 点逐字是
    ///    「记错日期的账会从月合计里**整条消失**且列表里长得正常」。⛔ 本波不翻它。
    ///  · **币种** —— 改一笔账的币种 = 改一个数的**含义**，而这个 App 永不跨币种求和
    ///    （宪章⑨）。它是「同一个数两种含义」那一族，`fieldEdit` 在这一格上照旧成立。
    ///  · **分类** —— **已经有路了**：一次命中 1 笔的 `.recategorize` 就是单笔改分类，
    ///    卡上照样印那一笔。⛔ 不造第二条路。
    case setAmount

    /// ⭐ **B4-04**：「这台冰箱保修到 2029 年 3 月」/「保修三年」。
    ///
    /// ⚠️⚠️ 它是 **AI 侧第一次触发系统通知调度**（写完要跑 `WarrantyReminders.sync`）。
    /// **权限没给时的行为⛔ 不需要本波新裁定 —— 那条裁定 2026-08-19 就写在
    /// `WarrantyReminders` 的文件头上并且有实现**：
    /// 「**永不主动请求权限**：这是角落功能。权限由周期账那条路要过，没给就静默不排 ——
    ///  详情页那一行『保修至』本身就是提醒的兜底形态。」
    /// （代码是 `sync` 里那句 `guard settings.authorizationStatus == .authorized else { return }`。）
    /// ⇒ AI 这条路**原样走同一个 `sync`**，⛔ 不新开一条会请求权限的路径。
    /// ⭐ 本波唯一要新做的一件事是**卡上不许承诺通知**：卡上印的是「保修至 X」
    ///   （一个**事实**），⛔ 不印「到期前会提醒你」（一句在没给权限时是**假**的话）。
    ///
    /// ## ⚠️ 日期值域的裁定：**限定「相对表达 + 显式年月」，⛔ 不整条挂起**
    /// P-01（绝对日期）的三条在案否决，逐条对着这一格核过：
    ///  ① 「**年份没人说**」——⛔ 在这一格上不成立：保修的说法本来就带着年限
    ///     （「保修三年」= 相对表达，锚在**这一笔自己的交易日期**上，零年份歧义）
    ///     或带着年份（「保修到 2029 年」）。
    ///  ② 「**05-03 英美相反**」—— 由**值域**避开：这一格 ⛔ **不收任何纯数字日期**
    ///     （`3/5` / `05-03` 一律读不出来），只收「YYYY 年 M 月」与「<英文月名> YYYY」
    ///     两种**月份说得出口**的形态。
    ///  ③ 「**记错日期的账会从月合计里整条消失**」——⛔ 在这一格上**结构上不成立**：
    ///     `warrantyUntil` 不参与任何一处合计、任何一处筛选、任何一处分桶。
    ///     它错了的全部后果是详情页那一行印错一个日子 + 一条时机不对的通知，
    ///     两处都看得见、都改得掉、且这一档**可撤销**。
    /// ⇒ 三条里两条不成立、一条由值域避开 ⇒ **不挂起**。
    /// ⚠️ 代价如实记：**读得出年份、读不出月份时整条落空**（`.warrantyDateUnclear`），
    ///   ⛔ 不替用户补一个 12 月 —— 那会让「保修到 2029 年 3 月」静默变成晚九个月，
    ///   而那条提醒本来就是为了「还来得及去修」。四语用户走相对表达那一条
    ///   （「garantie de 3 ans」/「3 Jahre Garantie」），理由见 `warrantyMonthHeads`。
    case setWarranty

    /// ⭐ **B4-05**：「只报回来 30，剩下算我自己花的」。
    ///
    /// ⛔ **不做成批量**（蓝图原话）：回款要**逐笔**记一行、日期取**回款那一刻**、
    /// 备注固定串、`allowDuplicate: true` 绕过幂等守卫 —— 四条全部是
    /// `TransactionManager.settleClaim` **已经实现**的语义，
    /// 这一层⛔ 一行算术都不重写（整条转调它）。
    /// ⚠️ 卡上必须印**两行**：归档那一笔 + 记下去的那一笔（蓝图原话「印两行」）。
    /// ⚠️⚠️ **名字是历史**（rawValue 进流水，⛔ 不改）：2026-09-12 C 案之后这一档做的是
    /// 「按实收记一行回款」，少回来的那一段**原样留在支出里**、⛔ 不再补第二行 ——
    /// 整段裁定在 `ExpenseClaimLedger` 文件头。
    case claimShortfall

    /// ⭐⭐ **B4-06 门 A**：「老王把欠我的 300 还了」。
    ///
    /// ⚠️⚠️ **它不指一笔账，指一个桶**（人 × 币种）—— 这是本文件唯一一档
    /// **不走 `EntryRef`** 的动作，走的是它的**单桶变体** `RepaymentRefRules`。
    /// ⛔ 别把它塞回 `LedgerEditRequest`：三条在案理由逐字写在
    /// `LedgerEditAction.settle` 那块碑上（无币种维 / 一次圈到两族行 /
    /// 确认卡契约表达不了「新增 M 笔」）。
    ///
    /// ⭐ 余额**代码侧从桶取**，⛔ 不给模型：句子里那个 `300` **一个字都不用**
    /// （`IOUSettleLedger.repayment` 恒取 `-balance`，两个方向同一条算术）。
    /// ⇒ 「说错了金额」这件事在这一档上结构上不存在。
    /// ⚠️ 门 A 绝不跨币种、而归档跨币种 —— 这处不对称**必须上卡**（蓝图原话）。
    case settleWithRepayment
}

// MARK: - 2. 这一层的拒绝边界

/// 单笔那一层**做不了 / 不该做**的几件事。
///
/// ⚠️⚠️ **三张拒绝表的 rawValue 集合两两不相交**（`LedgerEditRefusal` /
/// `EntryRefRefusal` / 本表），且本表 ⛔ 没有任何一档叫 `needsNarrowerScope` ——
/// 判据在 `EntryEditGateSeparationTests.threeRefusalVocabulariesAreDisjoint` 上机检。
/// 用户必须能从话里读出自己踩的是**哪一条**闸。
///
/// ⚠️ 判据（这张枚举）在这里、**话术在 `SmartSettingsView`**（`L()`），
/// 与 `LedgerEditRefusal` / `EntryRefRefusal` 的分工逐字相同。
/// ⚠️ 2026-09-28 UI 简化第三轮：话术整批缩短了（`EntryRefusalCopy.entryEdit`）；下面各档「出路」里
///   引号中的字是当年的**派工稿**，今天屏幕上的字以 `EntryRefusalCopy` 为准 —— 给哪一条下一步没变。
enum EntryEditRefusal: String, CaseIterable, Sendable, Hashable, Error {

    /// 说了要改成多少，而那个数读不出来（「那笔应该是四块五」—— 汉字数字）。
    /// **出路**：「用阿拉伯数字说一遍，比如『那笔应该是 4.5』。」
    case amountUnreadable

    /// 单笔改额只改数值，不能把一句 EUR 更正静默按原行 GBP 写入。
    case currencyChangeNotSupported

    /// 读出来的新值本身立不住（0 / 负数 / 超上界 / NaN）。
    /// ⚠️ 0 与负数分两句话：0 在这本账里非法（`save` 的 `amount != 0`），
    /// 负数是**退款**、是一个 App 里表达得出但这一句话里表达不清的方向。
    /// **出路**：「金额不能是 0；要记一笔退款，在详情页把它改成负数。」
    case amountOutOfRange

    /// 保修那一格：读得出「要登记保修」，但读不出**到哪个月**。
    /// **出路**：「保修到哪个月？说一下年份和月份，比如『保修到 2029 年 3 月』；
    /// 或者说『保修三年』我按购买日算。」
    /// （⚠️ 上面是这一档立项时的话术；今天的原文在 `EntryRefusalCopy.entryEdit(.warrantyDateUnclear)` ——
    ///  AW4 ㉔ 起「N 年」那一句教的是点名这一笔的整句（「这笔账保修 3 年」及四语对应句），碑在那里。）
    /// ⚠️ ⛔ 别在这里替用户补一个 12 月（整段裁定在 `EntryEditAction.setWarranty` 上）。
    case warrantyDateUnclear

    /// 保修那一格：算出来的到期日**已经过去了**。
    /// **出路**：如实说那个日子已经过了，问是不是说错了年份。
    /// ⚠️ ⛔ 不静默照写：一条永远不会响的提醒 + 一行「保修至 2019」是一次
    /// 看不出病因的成功回执。
    case warrantyInThePast

    /// 报销差额：指到的那一笔**不是**一笔待报销的垫付。
    /// ⚠️ 它与 `EntryRefRefusal.noMatch` 是**两件事**：那一条说「一笔都没对上」，
    /// 这一条说「对上了，但它做不了这件事」。
    /// **出路**：「那一笔不是垫付（或者已经报回来了）。要先把它标成垫付吗？」
    case notAnOpenClaim

    /// 报销差额：实收额读不出来（「只报回来一部分」）。
    /// **出路**：「实收多少？用阿拉伯数字说一遍，比如『只报回来 30』。」
    case receivedUnreadable

    /// 报销差额：实收 > 垫付 / 实收是负数 / 原行是退款。
    /// ⚠️ 三种成因由 `ExpenseClaimLedger.Refusal` 分档，这一层只负责把它转出去 ——
    /// **出路**逐条复用那一族**现成的话术**（`ExpenseClaimLedger.Refusal.text`），⛔ 别另写一句。
    case receivedNotApplicable

    /// 门 A：说不出是**谁**（句子里没有对手方，或切出来的名字在账本里查无此人）。
    /// **出路**：「跟谁的账？说个名字，比如『老王把欠我的还了』。」
    case noCounterparty

    /// ⭐⭐ 门 A 的核心闸：**这个人在不止一种币种上有账**。
    /// **出路**：把那几格逐条印出来（`EntryEditRejection` 的独立拒绝文案），
    /// 「老王这边英镑还差 £300、欧元还差 €50，你说的是哪一边？」
    /// ⚠️ 这一条就是「门 A 绝不跨币种」在 AI 这条路上的形态 ——
    /// 手动那条路上用户点的是**某一行**（那一行天然带着币种），
    /// 一句话里没有那一行 ⇒ 说不出币种就**拒**，⛔ 不许挑一个。
    case ambiguousCurrency

    /// 门 A：这个人的账**已经两清了 / 已经全部归档了**。
    /// **出路**：如实说（照 `IOUView` 那句现成的「这些账已经都收进已结清了。」）。
    /// ⭐ 门 A：这个人的账**已经两清了**（余额恰好为 0）。
    /// **出路**：⛔ 没有 —— 它是一句**事实陈述**（同 `EntryRefRefusal.receiptGone`）。
    /// ⚠️ ⛔ 别把「已经全部归档了」并进这一档：那一档余额**不为 0**
    /// （用户先按过门 B），说「已经两清了」是假话 —— 见下面那一条。
    case nothingToRepay

    // MARK: 落库那一步才看得出来的四档（⚠️ 它们**不是**预览算得出的东西）
    //
    // ⭐⭐ **这四档存在的全部理由：⛔ 不许再借 `LedgerIntentError.emptyInput`。**
    //   那一档的上屏文案是 OCR 管线那句「没有检测到文本。请确认屏幕上有账单内容后重试。」——
    //   把用户指向一件**不存在的事**。整段碑在 `IOUSettleLedger.Refusal` 上
    //   （那一族正是为同一个错误立的）。

    /// 门 A：这个人的账**余额还在，但已经全部收进已结清了**（他先按过门 B）。
    /// **出路**：逐字复用 `IOUView` 那句现成的「这些账已经都收进已结清了。」
    case alreadyFiled

    /// 指到的那一笔**在预览与落库之间不见了**（用户在别处删掉了它）。
    /// **出路**：让用户再说一次（今天屏幕上是「那一笔在这中间已经不在账本里了，再说一次。」）。
    /// ⚠️ 它与 `EntryRefRefusal.receiptGone` 说的是同一个事实、但**是两个时刻**：
    /// 那一条是「定位的时候就找不到」，这一条是「找到了、按下去的时候没了」。
    case entryGone

    /// 门 A：那一格**在预览与落库之间不见了**（那几笔账被删光 / 档位被改掉）。
    /// **出路**：逐字复用 `IOUView.confirmDoor` 那句现成的「那几笔账已经不在了。」
    case bucketGone

    /// ⭐ 门 A：那一格的**余额在这中间变过了**。
    /// ⚠️⚠️ 它挡的是 `IOUView.confirmDoor` 那块碑逐字点名的那件事：确认卡停在屏幕上时，
    /// 用户完全可以切出去用控制中心那颗快捷指令给同一个人记一笔 ——
    /// 卡上说「记一笔 £40 的还款」，账本里落下的却是 −£15。
    /// **出路**：逐字复用那句现成的「这几笔账在这中间变过了，再看一眼。」
    case balanceChanged
}

// MARK: - 3. 一次单笔请求

/// 保修到期日的两种说法（⛔ 只有这两种，理由在 `EntryEditAction.setWarranty` 上）。
enum WarrantyTerm: Equatable, Sendable {
    /// 「保修三年」/「2 年保修」/「3 Jahre Garantie」——**锚在这一笔自己的交易日期上**。
    /// ⭐ 零年份歧义（P-01 的第 ① 条否决在这一档上结构性不成立）。
    case relative(months: Int)
    /// 「保修到 2029 年 3 月」/「until March 2029」——**月份必须说得出**。
    /// ⚠️ `month` ⛔ 不是 Optional：读不出月份的那一档落 `.warrantyDateUnclear`，
    /// ⛔ 不在这里用一个默认值把它兜掉（碑在 `EntryEditAction.setWarranty`）。
    case absolute(year: Int, month: Int)

    /// 算出到期日。
    ///
    /// ⚠️ 绝对档取**那个月的最后一刻**（「保修到 2029 年 3 月」= 整个三月都还在保）；
    /// 相对档从购买日往后推 N 个月。⛔ 两档都不做时区偏移 —— 与
    /// `WarrantyReminders.defaultUntil`（`byAdding: .month`）逐字同一份日历算术。
    func resolve(anchor: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .relative(let months):
            return calendar.date(byAdding: .month, value: months, to: anchor)
        case .absolute(let year, let month):
            guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let next = calendar.date(byAdding: .month, value: 1, to: first) else { return nil }
            // 那个月的最后一刻 = 下个月第一天往前一秒。
            return next.addingTimeInterval(-1)
        }
    }
}

/// 一次单笔操作的**全部参数**。⭐ 纯值类型：代码产出它、代码执行它、确认卡渲染它。
///
/// ⚠️ `ref` 与 `person` **互斥**：前四档指一笔账（`ref`），门 A 指一个桶（`person`）。
/// ⛔ 别做成一个都填的复合结构 —— 那是「同一句话上的两个判据」，而两个判据必然漂
/// （碑在 `EntryRef` 上，本仓已为这件事立过四次）。
/// 有草稿时，不能把没读成草稿补丁的单笔编辑直接递给上一张回执。
/// 仅决定是否询问目标，以及在用户明确选回执后固定身份；不写账。
enum AssistantDraftEditChoiceRules {
    static func draftNeedingChoice(pending: AssistantPending?, follow: AssistantFollowUp,
                                   utterance: String) -> LedgerSentenceDraft? {
        guard follow == .fresh, EntryEditRules.actionPrior(utterance) != nil else { return nil }
        switch pending {
        case .card(.logDraft(let draft)), .draftSlot(_, let draft): return draft
        default: return nil
        }
    }

    static func pinnedToReceipt(_ request: EntryEditRequest, receiptID: UUID?) -> EntryEditRequest? {
        guard request.ref != nil else { return nil } // 桶还款不能冒充一笔回执编辑。
        return EntryEditRequest(action: request.action, ref: .justLogged(receiptID),
                                person: request.person, newAmount: request.newAmount,
                                warranty: request.warranty, received: request.received)
    }

    /// An explicit draft choice supplies the target; it does not relax amount/currency guards.
    static func patchForChosenDraft(_ draft: LedgerSentenceDraft, utterance: String,
                                    categories: [String]) -> AssistantDraftPatch {
        guard EntryEditRules.actionPrior(utterance) == .setAmount else {
            return AssistantDraftPatch()
        }
        if
           !AssistantAmountCorrectionRules.mentionsDifferentCurrency(utterance, current: draft.currency),
           let amount = AssistantAmountCorrectionRules.correctedValue(utterance, current: draft.amount),
           let token = LedgerSentenceRules.amountTokens(in: utterance)
                .first(where: { LedgerQueryRules.amountValue($0) == amount }) {
            var patch = AssistantDraftPatch()
            patch.amountToken = token
            return patch
        }
        return AssistantThreadRules.draftPatch(utterance: utterance, categories: categories,
            currentAmountToken: draft.amountToken, currentCurrency: draft.currency)
    }
}

struct EntryEditRequest: Equatable, Sendable {
    let action: EntryEditAction
    /// 前四档：指哪一笔。门 A 恒 nil。
    let ref: EntryRef?
    /// 门 A：跟谁的账（桶的 needle，取自「改」动词已经抽好的那一格）。其余档恒 nil。
    let person: String?
    /// `.setAmount` 的新金额（**已经从原话里读出来的数**，⛔ 不是模型给的）。
    let newAmount: Double?
    /// `.setWarranty` 的年限说法。
    let warranty: WarrantyTerm?
    /// `.claimShortfall` 的实收额。
    let received: Double?

    init(action: EntryEditAction,
         ref: EntryRef? = nil,
         person: String? = nil,
         newAmount: Double? = nil,
         warranty: WarrantyTerm? = nil,
         received: Double? = nil) {
        self.action = action
        self.ref = ref
        self.person = person
        self.newAmount = newAmount
        self.warranty = warranty
        self.received = received
    }
}

// MARK: - 4. 判据（纯函数，零模型、零 SwiftData —— 穷举测试钉在这一层）

enum EntryEditRules {

    // MARK: 4.1 分岔：这句话指的是**一笔**吗

    /// **单数指示语**（六语）。⭐ 它是 `.deleteOne` / `.setAmount` 两档的**前置条件**。
    ///
    /// ⚠️⚠️ **为什么这两档要前置条件、而另外三档不要**（收表判据，⛔ 别推广）：
    /// 删除与改金额在 `LedgerEditAction` 里**各有一个批量档**（`.delete` /
    /// 被 `.fieldEdit` 挡着的那一族）—— 两条路对同一句话都答得上来，所以必须有一个
    /// 明确的**措辞**判据决定走哪条。而保修 / 报销差额 / 门 A 在批量那条路上
    /// **结构上不存在**（没有「批量设保修」这回事），说出口就只有一条路可走。
    ///
    /// ⛔ **别把它与 `AssistantRouterRules.verbMarkers[.edit]` 合并**：那张表回答的是
    /// 「这句话是不是在改账」（「标成」「结清了」「卡改名」全在里面，而那三个都是
    /// **批量**的说法）；这张表回答的是「他说的是一笔还是一批」。合并 = 一份判据
    /// 同时回答两个问题，而「把这个月的账都标成垫付」会当场被判成单笔。
    ///
    /// ⚠️ 拉丁短词纪律（归一化后 ≥4 字符）：整条收**词组**，⛔ 一个裸的
    /// `that` / `this` / `cette` 都没有（`that` 夹在 `thatch` 里、
    /// `cette` 是法语里最常见的指示词之一，裸收等于把「改」动词整族判成单笔）。
    static let singularMarkers: [String] = AssistantLexiconL10n.merge(base: [
        // 中文：⚠️ 「一笔」⛔ 不收裸的（「一笔一笔地看」）——收带指示词的整条。
        "那笔", "这笔", "那一笔", "这一笔", "上一笔", "最后一笔", "最后那笔",
        "刚才那", "刚刚那", "那条账", "这条账", "那一条", "这一条", "刚记的",
        "刚才记的", "刚刚记的", "刚才那笔", "刚刚那笔",
        // ⭐ 「**刚才记错**了，是 35」（2026-09-06 AI 接口审计 · 修复批 —— 简报原句）。
        //   本机实跑（补之前）：这一句一个单数指示语都不命中 ⇒ 单笔层不接手 ⇒
        //   掉回批量那条路，而 `35` 不是分类 ⇒ 一句「我刚才那笔记错了」被答成
        //   「改成哪个分类？」。⚠️ 收的是**「刚 + 记错」整条**，⛔ 不是裸的「记错了」：
        //   后者不回答「一笔还是一批」（「上个月的账都记错了」里也是它），
        //   而这张表的职责只有那一个问题（碑在上面）。
        "刚才记错", "刚刚记错", "刚记错", "刚才输错", "刚刚输错", "刚才打错", "刚刚打错",
        // 英文：⚠️ 全部是词组（`entry` / `one` / `transaction` 前面必须带指示词）。
        "that entry", "this entry", "the last entry", "last entry", "that one",
        "this one", "the one i just", "i just logged", "that transaction",
        "this transaction", "that charge", "the entry i just",
        // ⭐ 与「刚才记错」同批的英文半边（⛔ 别只补中文 —— 那是本仓复发 ≥11 次的形状）。
        "i logged that wrong", "i got that wrong", "i typed that wrong",
        "logged that one wrong",
    ], AssistantLexiconL10n.eSingularEntry)

    /// **复数 / 全量哨兵**（六语）—— 命中即**否决**分岔，整句掉回批量那条路。
    ///
    /// ⚠️⚠️ **这张表的失败方向与上面那张相反，收词标准因此也相反 —— ⛔ 别写宽**：
    ///  · **多命中**（一句真的单笔话被否决）⇒ 掉回批量那条路 ⇒
    ///    「把刚才星巴克那笔删掉」**删掉 12 笔**。那正是本波要修的东西。
    ///  · **少命中**（一句批量话走进单笔闸）⇒ 命中数 ≠ 1 ⇒ 当场拒（零写入）。
    /// ⇒ **窄**。⛔ 裸的「都」一个字都不许收：「把**首**都机场那笔删掉」里正夹着它，
    ///   而那一句是一句货真价实的单笔话（同 `Asda` 夹着 `as`、`Europa` 夹着 `euro`
    ///   那一族的坑，只是这一次踩下去的代价是删掉一整批账）。
    ///
    /// ⚠️ 英文半边整条收**词组**：归一化把空白删光，裸的 `all` 夹在
    /// `small` / `really` / `finally` / `wall` 里，裸的 `every` 夹在 `everyone` 里。
    static let batchMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "所有", "全部", "这些", "那些", "每一笔", "每笔", "那几笔", "这几笔",
        "那批", "这批", "凡是", "都删", "都改", "都标", "都算", "的账都", "的账全",
        "all my", "all the", "all of", "every entry", "every transaction",
        "these entries", "those entries", "these ones", "those ones",
        "each of", "them all",
    ], AssistantLexiconL10n.eBatchScope)

    /// 这句话点的是**一笔**吗（措辞判据；⛔ 不读账本、⛔ 不看筛选维）。
    static func pointsAtOneEntry(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        guard !mentionsBatch(utterance) else { return false }
        if singularMarkers.contains(where: { LedgerEditRules.contains(text, $0) }) { return true }
        if namedMerchantForReceiptValidation(utterance) != nil { return true }
        // ⭐ v28（2026-10-31）：删 / 改指令的宾语是一笔（「borra el gasto de 35 €」「delete the £35 Tesco one」「die Ausgabe von 35 € löschen」
        //   「删掉 35 元的支出」）—— 判据整条转调路由那一跳的 `AssistantRouterRules.entryCommandNamesOneEntry`（两跳同一份，⛔ 别抄第二份）。
        //   ⚠️ 只认**没被否定 / 问句 / 撤回**的指令：被否定的那句在路由就落 unclear；用户若在 chips 上自己点「改账」，这一层不接手、掉回批量那条路。
        if AssistantRouterRules.entryCommandNamesOneEntry(utterance) { return true }
        // ⭐ 2026-09-07 blind-dev 批：**裸删除整句**（「删了」「delete the last one」「delete that last one, wrong car」）
        //   没有任何单数指示语，却只可能指刚记的那一笔 —— 判据整条转调路由那一跳的
        //   `AssistantRouterRules.isBareDeleteSentence`（整句相等，⛔ 不是子串；两跳同一份集合，⛔ 别抄第二份）。
        //   落点：`.deleteOne` ⇒ `buildRef` 零筛选维 ⇒ `.justLogged(receiptID)` —— 没有回执落 `.noReceipt`
        //   （追问「删哪一笔」，语料 bd-cd-17 要的正是这一句），有回执 = 那一笔的确认卡。
        //   ⚠️ 批量哨兵在前面已经否决：「删了所有账」「delete everything」结构上进不来。
        return AssistantRouterRules.isBareDeleteSentence(utterance)
    }

    /// ⭐ B095 ③（2026-10-13）：「刚才那笔」（`.justLogged`）的**时段否决** —— 2026-10-01 用户批的拍板单 11e
    /// （说了时段或物品词、又和刚记的那笔对不上就拒绝）的**时段那一半**（商户那一半 eca416e3 早已落地，
    /// `namedMerchantsForReceiptValidation`）。
    ///  · 原话里读得出时段（`LedgerQueryRules.periodPrior`）⇒ 回执那一行的日期必须落在那一段里（区间口径
    ///    `LedgerPeriodResolver.range`，半开 `[start, end)`，与 `EntryRefRules` 的筛选同一条）；
    ///  · 原话点了一段**读不出来**的时段（诱饵「上上周」/ 滚动天窗「前天」「最近 7 天」/ 具体日期 ——
    ///    判据整条是查这边那一份 `LedgerQueryRules.mentionsUnsupportedPeriod` ∪ `mentionsPeriodDecoy`）⇒ 同样拒。
    /// ⚠️ 只否决、⛔ 不选中：时段在这一档仍然**不是一维**（`hasAnyDimension` 的碑、`periodIsNotADimension` 钉着）。
    /// ⚠️ `.setWarranty` 不过这道闸：「这台冰箱保修到 2029 年 3 月」里的年月是**保修期限**，不是那一笔的日期
    ///    （`warrantyRoundTrips` 与语料里的保修句钉着「零误拒」）。
    /// ⚠️ **物品那一半不做**（写进已裁定）：账本行里不存物品名，照字面做只会拒掉保修入口的标准句
    ///    （回执是 Currys / 购物，话里说的是冰箱）—— 等于把 B4-04 收回去。
    /// - Returns: true = 拒（`.receiptPeriodMismatch`）。
    static func receiptPeriodVetoes(_ utterance: String,
                                    action: EntryEditAction,
                                    receiptDate: Date,
                                    now: Date = Date(),
                                    calendar: Calendar = .current,
                                    startDay: Int = MonthPeriod.current) -> Bool {
        guard action != .setWarranty else { return false }
        if let period = LedgerQueryRules.periodPrior(utterance) {
            guard let range = LedgerPeriodResolver.range(period, now: now, calendar: calendar,
                                                         startDay: startDay) else { return false }   // allTime
            return receiptDate < range.start || receiptDate >= range.end
        }
        return LedgerQueryRules.mentionsUnsupportedPeriod(utterance)
            || LedgerQueryRules.mentionsPeriodDecoy(utterance)
    }

    /// 原话在单笔短语里点名的商户，仅用于回执校验；不能据此选中另一笔或构造筛选 ref。
    static func namedMerchantForReceiptValidation(_ utterance: String) -> String? {
        let names = namedMerchantsForReceiptValidation(utterance)
        return names.count == 1 ? names.first : nil
    }

    static func namedMerchantsForReceiptValidation(_ utterance: String) -> [String] {
        let patterns = [
            #"(?<![\p{L}\p{N}])(?:that|this|the last)\s+([^,;!?\n]{1,80}?)\s+(?:entry|transaction|charge)(?![\p{L}\p{N}])"#,
            #"(?<![\p{L}\p{N}])the\s+([^,;!?\n]{1,80}?)\s+(?:entry|transaction|charge)\s+(?:I\s+)?just\s+(?:logged|saved|recorded)(?![\p{L}\p{N}])"#,
            #"(?:刚才|刚刚|最后)(?:在|从)?\s*([^，。；！？\n]{1,48}?)\s*(?:那(?:一)?笔|这(?:一)?笔)"#,
            #"(?:刚才|刚刚)(?:那|这)(?:一)?笔(?:在|从|来自)\s*([^，。；！？\n]{1,48}?)\s*(?=的?(?:改成|改为|换成|调成|删掉|删除|记错|金额|不是))"#,
        ] + AssistantLexiconL10n.eReceiptMerchantPatterns.all
        var names: Set<String> = []
        let generic = Set(["记", "刚记", "记下", "保存", "记的", "刚记的", "记下的", "保存的", "的", "last", "just logged", "last logged", "saved"] + AssistantLexiconL10n.eReceiptMerchantGeneric.all)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            for match in regex.matches(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)) {
                guard let range = Range(match.range(at: 1), in: utterance) else { continue }
                var name = String(utterance[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if name.hasSuffix("的") { name.removeLast() }
                name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, !generic.contains(name.lowercased()) else { continue }
                names.insert(name)
            }
        }
        return names.sorted()
    }

    /// 这句话说的是**一批**吗（否决哨兵）。
    static func mentionsBatch(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        if batchMarkers.contains(where: { LedgerEditRules.contains(text, $0) }) {
            return true
        }
        // ⭐ 「所有账 / all my entries」那张表整条并进来（⛔ 别在这里抄第二份）——
        //    它是「改」动词唯一允许零筛选维的那个口子，说出它的句子必然是批量。
        return LedgerEditRules.mentionsEverything(utterance)
    }

    // MARK: 4.2 动作先验（⚠️ 有序，顺序本身是判据）

    /// 门 A：**断言钱过手了**的那几个说法（六语）。
    ///
    /// ## ⭐⭐ 这就是蓝图说的「把『钱回来了 / 还清了 / paid me back』从 `.settle` 词表**迁**过来」
    ///
    /// ⚠️⚠️ **「迁」的实现⛔ 不是从 `LedgerEditRules.actionMarkers` 里删词**（那张表
    /// 一个字没动），而是**在它前面多一道分岔**，且分岔只在
    /// **`RepaymentRefRules` 真的解析出一个借贷桶**时才成立 ——
    /// 解析不出来就原样掉回 `.settle` 那条路。
    /// ⇒ **零回归是结构性的**：今天走得通的每一句话今天照样走得通
    /// （「星巴克那笔报销回来了」在账本里没有对应的借贷桶 ⇒ 照旧走 `.settle` 门 B）。
    ///
    /// ## ⛔ 「结清了 / settled up」**刻意不迁**
    /// 用户 2026-09-01 拍板原话里确实有「结清就是钱到手了的意思」，而那句话的落地
    /// **正是把左滑那颗按钮改名成「钱到手了 / 算了」** —— 因为「结清」在这个 App 里
    /// 同时是**一段的名字**（「已结清」那一段、`AssistantActionRecord` 那句「收进已结清」）。
    /// 一个既是动作名又是段落名的词⛔ 不做方向判据。
    /// ⇒ 迁的只有**断言钱过手**的那几个说法；「结清了」照旧落门 B，
    ///   而门 B 的确认卡上无条件印着「只写记号、一分钱不动」（`bulkSettleLine`）。
    static let repaymentMarkers: [String] = AssistantLexiconL10n.merge(base: [
        // ⚠️ 每一条都带着**完成体**（「了」/ back）：⛔ 裸的「还」一个都不收
        //    （「还有多少」「还没还」里全是它）。
        "还我了", "还给我了", "还了我", "把钱还了", "钱还我了", "钱还给我了",
        "钱回来了", "钱到手了", "还清了", "已还清", "把欠我的还了", "欠我的还了",
        "还我钱了", "两清了",
        // ⭐⭐ **省略号形态是必需品，⛔ 别当成「顺手补全」删掉**：用户说的那个数
        //   （「把欠我的 **300** 还了」）正好把词组劈成两半，而裸子串匹配当场落空
        //   （本机实跑坐实）。⚠️ 头必须 ≥3 字（「把欠我的」/「欠我的」），
        //   ⛔ 别写成「还.*了」——「还有多少没还了」里也是它。
        "把欠我的.*还", "欠我的.*还了", "欠我的.*还清",
        "paid me back", "paid it back", "paid back", "gave me back",
        "got the money back", "got it back", "has paid me", "payed me back",
        "paid me.*back", "paid.*back the",
    ], AssistantLexiconL10n.eRepayment)

    /// 报销差额：「只报回来 30」那一族（六语）。
    ///
    /// ⚠️ 每一条都带着**「只 / only」那个限定词**：⛔ 裸的「报回来了」不收 ——
    /// 那是**全额**回款，而全额回款是 `.settle`（门 B 同族，账本形状一个字节不变）。
    /// ⇒ 这一档收的恰恰是「回来的比垫出去的**少**」这件事。
    static let claimShortfallMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "只报回来", "只报了", "只回来", "只报销回来", "只收到", "只给了",
        "才报回来", "才回来", "报回来了一部分",
        // ⭐ 省略号形态（同 `repaymentMarkers` 那段碑：数字把词组劈成两半）。
        "只.*报回来", "只报回来.*剩下", "只.*报销回来",
        "only got back", "only got", "only paid back", "only reimbursed",
        "only came back", "partially reimbursed",
        "only paid.*back", "only.*reimbursed", "only got.*back",
    ], AssistantLexiconL10n.eClaimShortfall)

    /// 保修：**带方向**的那一族（六语）——「保修**到** …」。
    ///
    /// ⚠️⚠️ **⛔ 裸的「保修」/ `warranty` 不在这里**（它只留在**域内表**里 ——
    /// 那是**闸门**不是投票）。本机推演出来的反例：「把那笔**保修**的账删掉」——
    /// 动作先验里保修排在删除之前（它在批量那条路上结构上不存在，所以不要单数指示语），
    /// 收了裸词就会把一句删除答成一句「保修到哪个月？」。
    /// ⇒ 裸词那一档由下面 `warrantyMarkersLoose` 兜，而它**必须真的读得出一个年限**
    /// （形状逐字照 `.setAmount` 那道「还要真的读得出一个数」的闸）。
    static let warrantyMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "保修到", "保修至", "保修期到", "保固到", "保固至", "质保到", "质保至",
        "warranty until", "under warranty until", "covered until", "guarantee until",
    ], AssistantLexiconL10n.eWarranty)

    /// 保修：**裸的功能名**（屏幕上那一行逐字是「保修至」）。
    /// ⚠️ 它只在**年限读得出来**时才算数（见 `warrantyMarkers` 那段碑）。
    static let warrantyMarkersLoose: [String] = AssistantLexiconL10n.merge(base: [
        "保修", "保固", "质保", "保修期", "warranty",
    ], AssistantLexiconL10n.eWarrantyLoose)

    /// 更正头：「应该是 4.5」里那个「应该是」（六语）。
    ///
    /// ⭐⭐ **这就是蓝图给 `P5/cfg-rent-amount-fr` 那条在案失败写下的翻案条件的第一半**
    /// （原话：「翻案条件是**先有一个能识别『对比改额』这个句式的判据**」）。
    /// 单笔与草稿现在共用更正判据；它没有接到周期账或路由动词闸上 ——
    /// 那一条失败是 **held-out**（⛔ 不许对着调），且它的落点是**周期账**那一族，
    /// 与这一层指的「那一笔」不是同一个东西。⇒ 那条操作单本波**没有执行**，如实记。
    ///
    /// ⚠️ 每一条都必须**紧跟着一个数**才算数（`numberRightAfter` 那道闸）：
    /// ⛔ 别放宽成「句子里有『应该』就算」——「这笔应该算餐饮」里也有它。
    /// ⚠️⚠️ **⛔ 这张表里一个否定词都没有，而那是本机实跑改出来的**
    /// （第一版收了「不是」/ `et non pas` / `y no` / `und nicht` / `em vez de`）：
    /// 否定词后面紧跟的那个数是**旧值**，不是新值 ——
    /// 「那笔**不是** 45」会当场把 45 读成要改成的那个数，一次**改错一个金额**。
    /// ⭐ 之所以第一版的测试没红，是因为「那笔应该是 4.5 不是 45」里
    /// **正面头更长**（长度倒序里先试）—— 而一句只说了否定的话没有那份运气。
    /// ⇒ 这一族**只收正面头**（「要改成的那个数紧跟在它后面」）。
    static let amountCorrectionHeads = AssistantAmountCorrectionRules.heads

    /// 保修相对档的**时长头**（「保修三年」里那个数跟在保修词后面，或反过来）。
    /// ⚠️ 值是「数字紧跟着的那个时长单位」，判据在 `warrantyTerm` 里。
    static let warrantyYearUnits: [String] = ["年", "year", "years", "yr",
                                              "an", "ans", "année", "annee", "années", "annees",
                                              "jahr", "jahre", "año", "años", "ano", "anos"]
    static let warrantyMonthUnits: [String] = ["个月", "月", "month", "months",
                                               "mois", "monat", "monate", "mes", "meses", "mês"]

    /// **绝对档的月份头**（⛔ 只有中英两套，逐条理由在这里）。
    ///
    /// ⚠️⚠️ **四语的月名刻意不收**：`mars`(fr 三月) 夹在 `Marseille` 里、
    /// `mai`(fr/de 五月) 夹在 `email` / `jamais` 里、`mai`(pt) 夹在 `mais` 里 ——
    /// 这正是本仓栽过 11 次的那张**拉丁短词**表，而它服务的是一个角落功能。
    /// ⇒ 四语走**相对表达**（「garantie de 3 ans」/「3 Jahre Garantie」/
    ///   「garantía de 2 años」/「garantia de 2 anos」，全部由 `warrantyYearUnits` 认），
    ///   说绝对月份时落 `.warrantyDateUnclear` 并在卡上点名该怎么说。
    /// ⚠️ 英文月名靠**「后面紧跟一个四位年份」**那道闸活着（`numberRightAfter` +
    ///   四位数校验）：`may` 夹在 `maybe` 里，但 `maybe 2029` 这种句子在这一格上
    ///   构造不出来（它得同时带着保修词）。
    static let englishMonthHeads: [(String, Int)] = [
        ("january", 1), ("jan", 1), ("february", 2), ("feb", 2), ("march", 3), ("mar", 3),
        ("april", 4), ("apr", 4), ("may", 5), ("june", 6), ("jun", 6), ("july", 7), ("jul", 7),
        ("august", 8), ("aug", 8), ("september", 9), ("sep", 9), ("sept", 9),
        ("october", 10), ("oct", 10), ("november", 11), ("nov", 11), ("december", 12), ("dec", 12),
    ]

    /// 这句话要对那一笔做哪件事。⛔ **零模型调用**。
    ///
    /// 顺序即判据（⛔ 别重排）：
    ///  ① **门 A 最前** —— 「老王把欠我的 300 还了」里有「还了」，而删除那张表里
    ///     没有它；但更要紧的是它必须排在下面每一条前面，否则一句
    ///     「刚才那笔还清了」会先被别的档抢走。
    ///  ② **报销差额** —— 「只报回来 30」；它的标记全带着「只」，与门 A 不重叠。
    ///  ③ **保修** —— 功能名，与谁都不重叠。
    ///  ④ **改金额** —— 要**单数指示语**当前置条件（见 `singularMarkers`）。
    ///  ⑤ **删除** —— 同样要单数指示语；词表**整条转调**
    ///     `LedgerEditRules.actionMarkers` 的删除那一族（⛔ 不抄第二份）。
    ///
    /// - Returns: nil = 这一层不接手，整句**原样**掉回批量那条路（零行为改动）。
    static func actionPrior(_ utterance: String) -> EntryEditAction? {
        guard !mentionsBatch(utterance) else { return nil }
        let text = AssistantRouterRules.normalize(utterance)
        // ⭐ 匹配器整条转调 `LedgerEditRules.contains`（⛔ 别另写一个）——
        //   它认「A.*B」那种**字面量里的省略号写法**，而这一层**非要它不可**：
        //   本机实跑（用裸 `contains` 那一版）「老王把欠我的 **300** 还了」
        //   「sie haben nur **30** erstattet」「só me devolveram **30**」一个都不命中，
        //   因为**用户说的那个数正好把词组劈成两半**。⚠️ 而金额那一格恰恰是
        //   这几句话里必然出现的东西 ⇒ 省略号形态在这一层是常态不是例外。
        func hits(_ markers: [String]) -> Bool {
            markers.contains { LedgerEditRules.contains(text, $0) }
        }
        // ⭐ 删除那一族的词表**整条转调** `LedgerEditRules.actionMarkers`（⛔ 不抄第二份）。
        //   ⚠️ 它要在保修两档**之前**算出来 —— 裸保修词那一支要拿它当否决判据（见下）。
        let deleteMarkers = LedgerEditRules.actionMarkers
            .first { $0.action == .delete }?.markers ?? []
        // ⭐⭐ AW2-F08（2026-10-31，v31 交来的 NF-v31-1）：拉丁字母的单词删词只在**一个词里**出现才算 ——
        //   判据整条转调批量层 v31 加的那一道（`LedgerEditRules.deleteMarkerOnlyStraddlesWords`，⛔ 不抄第二份）。
        //   病例：归一化删掉了空白，「Ana ya me **ha pagado** su parte」→ `hapagado` 里夹着葡语删词 `apaga` ⇒
        //   单数指示语「ese gasto」在场 ⇒ `.deleteOne` —— 一句「她把她那份还我了」被读成**删掉那一笔**（毁数据方向）。
        //   同形还有「me lo ha pagado」「me había pagado」「já me tinha pagado」。批量层 v31 已经挡住，单笔层这一跳漏着。
        //   ⭐ 用的是更严的那一条（`deleteMarkerNeverStartsAWord`：删词得是一个词的开头），它是跨词判据的超集，
        //   顺带挡住 AW2-F09 补进来的德语短祈使 `lösch` 夹在「gelöscht / Löschung」里的那一族。
        let saysDelete = deleteMarkers.contains {
            LedgerEditRules.contains(text, $0) && !LedgerEditRules.deleteMarkerNeverStartsAWord($0, in: utterance)
        }
        // ⚠️⚠️ **两边同时命中时报销差额赢**（2026-09-02 收账批实读改的，⛔ 别换回去）：
        //    `claimShortfallMarkers` 每一条都带着「只 / only / nur / solo / só /
        //    seulement」那个限定词 —— 它比门 A 那一族**更具体**（同「长的赢」那条纪律）。
        //    病例逐字就是本波门面句表自己的那一句：`they only paid back 30 of that claim`
        //    里夹着门 A 的 `paid back` ⇒ 整句被门 A 抢走，而门 A 对一句报销差额
        //    只答得出一句 `.noCounterparty`（英文是六语里唯一重叠的那一门 ——
        //    fr/de/es/pt 的两族词根不同，本机逐句核过）。
        //    ⛔ 这**不是**把「门 A 最前」那条顺序推翻：门 A 仍在保修/改额/删除之前，
        //      变的只有它与报销差额之间那一格，而判据是「哪一条更具体」。
        let saysShortfall = hits(claimShortfallMarkers)
        // ⭐ AW2-F08：门 A 这一格同时认路由那一跳的门 A 形状（`AssistantRouterRules.doorARepaymentShape`，v28 / v31，
        //   ⛔ 不抄第二份）—— 路由正是因为它才把「ese gasto de 20 €, Ana ya me ha pagado su parte」送来改动词的，
        //   而这一层自己的标记表没收「me ha pagado / su parte」，于是整句掉下去、落成了删除（上面那道删词护栏挡住之后，
        //   不认门 A 的话它会掉回批量那条路、被答成「改成哪个分类」）。两跳读同一份门 A 判据，落点才是结清（门 A）。
        if !saysShortfall, hits(repaymentMarkers) || AssistantRouterRules.doorARepaymentShape(utterance) {
            return .settleWithRepayment
        }
        if saysShortfall { return .claimShortfall }
        // ⭐ 保修两档：**带方向**的一律接手（读不出年限时落一句点名的
        //   `.warrantyDateUnclear`）；**裸的功能名**只在年限真的读得出来时接手
        //   （整段理由在 `warrantyMarkers` 上）。
        if hits(warrantyMarkers) { return .setWarranty }
        // ⚠️⚠️ **裸词那一支还要一道「这句话里没有删除动词」的否决**（2026-09-02 收账批补）：
        //    `warrantyMarkers` 那块碑举的反例是「把那笔**保修**的账删掉」，而当时的护栏
        //    「必须真的读得出一个年限」挡不住它带上年限的样子 ——「把那笔**保修 3 年**的账
        //    删掉」里 `3 年` 是在描述**哪一笔**，动作是删。⇒ 判据整条转调上面那份删除词表，
        //    ⛔ 不抄第二份、也⛔ 不给带方向那一档加这道闸（「保修到 X 的那笔删掉」在案照旧
        //    落保修 —— 碑在 `warrantyMarkers` 上）。
        // ⭐⭐ 「洗衣机保修**三年**」（2026-09-06 AI 接口审计 · 修复批）——
        //   `|| mentionsWarrantyDuration` 那一半是新的。汉字数字全 App 不认（在案，
        //   碑在 `relativeWarrantyMonths` 上）⇒ `warrantyTerm` 为 nil ⇒ 补之前整句
        //   **掉回批量那条路**，用户听到的是一句「说清楚是哪家店 / 改成哪个分类」——
        //   **拒绝话术指错方向**（他说的是保修）。
        //   ⭐ 修的不是「认汉字数字」（那会造一份全 App 独此一份的口径），而是
        //     **让这一层接手、落到那句点名的 `.warrantyDateUnclear` 上**：
        //     「保修到哪个月？说一下年份和月份，比如『保修到 2029 年 3 月』；
        //      或者说『保修三年』我按购买日算。」—— 这一族要听的正是这句。
        //   ⚠️ 那道「必须真的读得出一个年限」的闸**没有整条撤掉**：它换成了
        //     「读得出年限 **∨** 句子里说出了一个时长单位」，而 `!saysDelete`
        //     那道否决（「把那笔保修 3 年的账删掉」）一个字没动。
        //   ⇒ 裸的「保修」两个字**照旧不接手**（「把那笔保修的账删掉」走删除；
        //     「保修的账有几笔」在路由那一跳就是查）。
        if hits(warrantyMarkersLoose), !saysDelete,
           warrantyTerm(utterance) != nil || mentionsWarrantyDuration(utterance) {
            return .setWarranty
        }
        // ⭐ 下面两档要单数指示语（整段理由在 `singularMarkers` 上）。
        guard pointsAtOneEntry(utterance) else { return nil }
        // ⚠️ 改金额那一档**还要真的读得出一个数**：「那笔应该算餐饮」里也有「应该」，
        //    而那是一次改分类（`.recategorize` 命中 1 笔就是它）。
        if correctedAmount(utterance) != nil { return .setAmount }
        if saysDelete { return .deleteOne }
        // ⭐ v28：删账指令那一族里动作表没收的说法（scrap / undo … / quita / tira / enlève / streich / 去掉 …）—— 同一份路由判据。
        if let command = AssistantRouterRules.entryCommand(utterance), command.kind == .delete, !command.vetoed { return .deleteOne }
        // ⭐⭐ 「**撤销**刚才那笔」/「undo that entry」（2026-09-06 AI 接口审计 · 修复批）。
        //   ⚠️⚠️ 报告 §5 那条「裸『撤销 / undo』⛔ 别给它开动词标记」**在这里一个字没松**：
        //   它说的是**路由层**的动词闸（三条路 —— 弃卡 / 撤刚记的一笔 / 撤助手上一步 ——
        //   在那一跳打架）。这一档站在 `pointsAtOneEntry` **后面**：宾语必须是**一笔账**
        //   （「刚才那笔」/「that entry」），三条路里的另外两条结构上都进不来
        //   （弃卡由 `AssistantThreadRules.undoPhrases` 整句相等拦在更早一跳；
        //    撤助手那一步的宾语是「你」，由下面那道反向哨兵挡掉）。
        //   ⚠️ 失败方向：这一档落成 `.deleteOne` ⇒ `EntryRef` 命中 ≠ 1 当场拒、
        //     命中 1 笔时确认卡印着那一笔且**可撤销**（`EntryRowSnapshot`）；
        //     不接手则整句掉回批量 ⇒ 一次答非所问的拒绝。
        if hits(undoEntryMarkers), !mentionsAssistantAsObject(utterance) { return .deleteOne }
        return nil
    }

    /// 句子里说出了一个**时长单位**吗（碑在 `actionPrior` 的保修那一支）。
    ///
    /// ⚠️ 判据整条委托全仓唯一那份词边界（`LedgerSentenceRules.occursAsWord`，
    /// 口径 `.latinLetters`）：`an`(fr 年) 夹在 `an entry` 里、`mes`(es 月) 夹在
    /// `mess` 里、`yr` 夹在 `pyramid` 里 —— 裸 `contains` 在这张表上是必栽的
    /// （本仓同形栽过 11 次）。中日韩单位（年 / 月 / 个月）走那个函数的子串那一支。
    static func mentionsWarrantyDuration(_ utterance: String) -> Bool {
        (warrantyYearUnits + warrantyMonthUnits).contains {
            LedgerSentenceRules.occursAsWord($0, in: utterance, boundary: .latinLetters)
        }
    }

    /// 「撤销 / undo」——⚠️ **只在这一层、且只在单数指示语之后**（碑在 `actionPrior`）。
    /// ⚠️ 四语半边本轮**不补**：本轮只审中英，而 `AssistantLexiconL10n.swift` 不在这次的
    /// 改动文件清单里 —— 那半边是一条明写在报告里的覆盖缺口，⛔ 不是「忘了」。
    static let undoEntryMarkers: [String] = [
        "撤销", "撤掉", "撤回", "撤了",
        "undo",
    ]

    /// **反向哨兵**：这句「撤销」的宾语是**助手自己**（B4-07 的 `assistantUndoLast`）。
    ///
    /// ⚠️⚠️ 病例是本仓语料里现成的两句：「撤销**你**刚才那步」/「把**你**刚才改的撤了」——
    /// 它们逐字含着 `singularMarkers` 里的「刚才那」，所以上面那道单数闸拦不住；
    /// 而把它们判成 `.deleteOne` 就是**用户要撤助手的一次改设置、账本上却少了一笔账**。
    /// ⇒ 判据是**宾语**（与 B4-07 分家的那条判据逐字同源）：句子里点了「你 / your / you」。
    /// ⛔ 裸的英文 `you` 走整词（`i just logged that, undo it for **you**` 这种句子
    /// 不存在，但词边界是这张表的纪律不是它的运气）。
    /// ⚠️ 四语半边本轮不补（同 `undoEntryMarkers` 那一条）。
    static let assistantObjectMarkers: [String] = [
        "你刚才", "你刚刚", "你上一步", "你那一步", "你改的", "你做的",
        "you just", "your last", "what you", "you did",
    ]

    static func mentionsAssistantAsObject(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        return assistantObjectMarkers.contains { LedgerEditRules.contains(text, $0) }
    }

    // MARK: 4.3 新值（⭐ 全部代码侧，模型一个字都不给）

    /// 正面更正头决定新值；否定头或明确的旧叙述只提供校验锚，不靠排除法选数。
    /// 字段、日期数字、数量与折扣由共享判据否决；另一币种在定位到行之后再校验。
    /// 保留「记成 45 了，其实是 4.5」的明确更正；两个备选数字仍不猜。
    static func correctedAmount(_ utterance: String) -> Double? {
        AssistantAmountCorrectionRules.correctedValue(utterance)
    }

    /// 「只报回来 **30**」里那个 30。
    ///
    /// ⚠️⚠️ 与 `actionPrior` **共用同一个认省略号的匹配器**（2026-09-02 收账批修）：
    /// 这张表里每一族都带着省略号形态，而德语的可分动词把分词甩到句尾 ——
    /// 「sie haben mir **nur 30 erstattet**」的平写形态在真实句子里根本不出现。
    /// 修之前这一格在德语上恒 nil ⇒ B4-05 德语整条落 `.receivedUnreadable`。
    /// ⛔ 别在这里另写一个扫描器（`numberRightAfter` 是全 App 唯一一份）。
    static func receivedAmount(_ utterance: String) -> Double? {
        LedgerQueryRules.numberRightAfter(utterance, markers: claimShortfallMarkers)
    }

    /// 保修年限 / 到期月。⛔ 两种形态之外一律 nil（整段裁定在 `EntryEditAction.setWarranty`）。
    ///
    /// 顺序：**绝对档先试**（「保修到 2029 年 3 月」里也有「年」，
    /// 相对档先跑会把 `2029` 读成「2029 年保修」）。
    static func warrantyTerm(_ utterance: String, now: Date = Date(),
                             calendar: Calendar = .current) -> WarrantyTerm? {
        let currentYear = calendar.component(.year, from: now)
        // ① 绝对档 · 中日韩形态「YYYY 年 M 月」
        if let (year, month) = cjkYearMonth(utterance),
           year >= currentYear - 1, year <= currentYear + 50 {
            return .absolute(year: year, month: month)
        }
        // ② 绝对档 · 英文形态「<月名> YYYY」（月名后面**紧跟**一个四位年份）
        for (name, month) in englishMonthHeads {
            guard let value = LedgerQueryRules.numberRightAfter(utterance, markers: [name]),
                  value == value.rounded(), value >= 1000, value <= 9999 else { continue }
            let year = Int(value)
            guard year >= currentYear - 1, year <= currentYear + 50 else { continue }
            return .absolute(year: year, month: month)
        }
        // ③ 相对档：「保修三年 / 2 年保修 / warranty for 3 years / 3 Jahre Garantie」
        if let months = relativeWarrantyMonths(utterance) { return .relative(months: months) }
        return nil
    }

    /// 「2029 年 3 月」——⚠️ **月份必须在场**（⛔ 只有年份时返回 nil，理由在枚举上）。
    private static func cjkYearMonth(_ utterance: String) -> (year: Int, month: Int)? {
        let pattern = #"(\d{4})\s*年\s*(\d{1,2})\s*月"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = utterance as NSString
        guard let m = regex.firstMatch(in: utterance,
                                       range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges == 3,
              let year = Int(ns.substring(with: m.range(at: 1))),
              let month = Int(ns.substring(with: m.range(at: 2))),
              (1...12).contains(month) else { return nil }
        return (year, month)
    }

    /// 「保修三年」/「3 年保修」/「warranty for 3 years」/「3 Jahre Garantie」。
    ///
    /// ⚠️ 判据是「一个**阿拉伯数字**紧跟着一个时长单位」——⛔ 汉字数字（「三年」）不认：
    /// 全 App 没有第二处认汉字数字（`amountTokens` 的正则也只认阿拉伯数字），
    /// 在这里开第一处 = 造一份只有这一格才有的口径。
    /// ⇒ 「保修三年」落 `.warrantyDateUnclear`，卡上点名该怎么说。
    /// ⚠️ 上界 50 年：一个 `99 年保修` 多半是把年份说成了年限。
    private static func relativeWarrantyMonths(_ utterance: String) -> Int? {
        let text = utterance.lowercased()
        let months = Set(warrantyMonthUnits.map { $0.lowercased() })
        let years = Set(warrantyYearUnits.map { $0.lowercased() })
        // ⚠️⚠️ **单位由正则自己认，⛔ 不再用「捕一段字再 `hasPrefix`」**（2026-09-02 修）：
        //    原来第二组是贪婪的 `[\p{L}\p{Han}]{1,8}`，于是「把那笔保修 **3 年的账删掉**」
        //    里的单位串是「年的账删掉」，`hasPrefix("年")` 照样为真 —— 一句删除被答成
        //    一句保修。⭐ 把单位写进**候选式**之后，捕获组恒**恰好是那个单位**，
        //    而「3 年保修」这种紧跟着功能名的写法照旧读得出（正则读完「3 年」就停）。
        // ⚠️ 顺序**必须确定**（长度降序 + 字典序）：`Set` 无序，而「个月」必须排在「月」前面。
        let alternation = months.union(years)
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
            .map { unit -> String in
                let escaped = NSRegularExpression.escapedPattern(for: unit)
                // ⚠️ 拉丁单位要一道**后**词边界（`3 yearly` 里夹着 `year`）；
                //    中日韩单位⛔ 不要 ——「3 年保修」里「年」后面紧跟着功能名。
                return unit.first?.isASCII == true ? escaped + #"(?![\p{L}])"# : escaped
            }
            .joined(separator: "|")
        // ⚠️⚠️ **前后都要断数字**（`(?<!\d)` / `(?!\d)`，本机实跑改出来的）：
        //    没有这两道断言时「保修到 **2029** 年」里的 `029` 会被读成 29 ——
        //    整句落成「保修 29 年」（348 个月），而用户说的是一个**年份**。
        //    ⭐ 顺带把四位年份整个挡在这一档之外：绝对档由上面两条路负责。
        let pattern = #"(?<!\d)(\d{1,3})(?!\d)\s*("# + alternation + ")"
        guard !alternation.isEmpty,
              let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard m.numberOfRanges == 3, let value = Int(ns.substring(with: m.range(at: 1))),
                  value >= 1 else { continue }
            let unit = ns.substring(with: m.range(at: 2))
            if months.contains(unit), value <= 600 { return value }
            if years.contains(unit), value <= 50 { return value * 12 }
        }
        return nil
    }

    // MARK: 4.4 指哪一笔（⭐ 只造两种 ref）

    /// ⭐⭐ **路由只造 `.justLogged` 与 `.byFilter`，⛔ `.latest(n)` 没有语言入口。**
    ///
    /// 这是 B4-01 §7 留给本波的第 ② 件事（「一句话该造哪个 ref」）的裁定，三条理由：
    ///  ① **「最后那一笔」与「刚才那笔」在用户嘴里是同一句话。** B4-01 裁定① 已经为
    ///     「刚才」立过一次口径（= 回执那一笔），再给「最后」造第二种口径，
    ///     正是那条裁定驳回的东西（「同一个词在同一条对话里指两样东西」）。
    ///  ② **失败方向不对称**：`.justLogged` 只会**拒**（没有回执 ⇒ `.noReceipt`；
    ///     回执之后又有别的写入 ⇒ `.staleReceipt`，卡上印两笔让用户挑）；
    ///     `.latest(1)` 会**中** —— 中在一笔 AI 从没碰过的账上（控制中心那颗一键记账
    ///     是本仓头号入口，用户完全可能在两句话之间从 widget 记一笔）。
    ///  ③ **`.latest` ⛔ 不是死代码**：`.justLogged` 的**校验**那一半走的就是它那份判据
    ///     （`EntryRefRules` 里的 `newestRows`），而 `EntryRefLatestTests` 那七条正是
    ///     那道校验的穷举读者。
    ///
    /// ⚠️ 「刚才 / 那笔」在有筛选维时**只是修饰语**（B4-01 §7 ② 逐字）：
    /// 「把刚才星巴克那笔删掉」走 `.byFilter(merchant: 星巴克)`，
    /// ⛔ 不是「先按回执定位、再拿商户验一次」（那是复合指法，碑在 `EntryRef` 上）。
    ///
    /// - Parameters:
    ///   - request: 「改」动词**已经抽好**的那一份（⛔ 这一层不再发一次模型调用）。
    ///   - utterance: 原话 —— **时段只从这里读**，见下面那段碑。
    static func buildRef(_ request: LedgerEditRequest,
                         utterance: String,
                         receiptID: UUID?) -> EntryRef {
        let scope = buildScope(request, utterance: utterance)
        return hasAnyDimension(scope) ? .byFilter(scope) : .justLogged(receiptID)
    }

    /// 把「改」动词的筛选维搬成 `EntryScope`。
    ///
    /// ⚠️⚠️ **时段⛔ 不许从 `request.period` 搬**（B4-01 裁定③ 的落地形态）：
    /// 那一格带着一个**默认值**（`.thisPeriod`，`.settle`/`.setAccount` 上是 `.allTime`），
    /// 而在那一层时段是**保护**（收窄 = 少改几笔），在这一层时段是**选中判据**
    /// （收窄 = 更容易恰好命中 1 笔 = 更容易改错那一个）。
    /// ⇒ 时段只认**代码先验**（`LedgerQueryRules.periodPrior` —— 用户自己打的字），
    ///   读不出来一律 `.allTime`（`EntryScope` 的默认值）。
    ///
    /// ⚠️ 目标格（`targetCategory` / `targetKind` / `targetAccount` / 两个布尔）
    /// **一格都不搬**：它们是「改成什么」，不是「改哪些」（碑逐字照 `hasScope`）。
    static func buildScope(_ request: LedgerEditRequest, utterance: String) -> EntryScope {
        EntryScope(period: LedgerQueryRules.periodPrior(utterance) ?? .allTime,
                   // ⭐ AW5 ㉛：商户那一维里夹着这句话自己的金额 ⇒ 不是店名、⛔ 不当筛选维（碑在 `scopeMerchant`）。
                   //   AW6 ㊱：名字里贴着拉丁字母的那串数码（U77Ben 的 77）⛔ 不算金额（同一块碑）。
                   merchant: scopeMerchant(request.merchant, utterance: utterance),
                   category: request.category,
                   // ⚠️ 币种维「改」动词**没有**（那正是门 A 进不了那条路的第一条在案理由）——
                   //    这一层给它留着格子，但一句话里的币种今天由 `merchant`/金额那几维
                   //    间接表达；⛔ 不在这里凭空造一个币种先验（那会**收窄**命中集，
                   //    而收窄在这一层是危险方向）。
                   currency: nil,
                   kind: request.kind,
                   settleState: nil,
                   account: request.account,
                   accountIsEmpty: request.accountIsEmpty,
                   amountAbove: request.amountAbove,
                   amountBelow: request.amountBelow)
    }

    /// ⭐⭐ AW5 ㉛（P3D-F08，2026-11-01，D-44）：**单笔定位的商户那一维，里面夹着这句话自己的金额 ⇒ 它不是一个店名，
    /// ⛔ 不当筛选维**（返回 nil；其余各维照旧）。
    ///
    /// 病例（part 3d B-SENT-EN s01 / B-LOGFIRST-EN s01，AFM 3 真机）：「Cancel the £3 coffee」—— 账本里明明有一笔 coffee £3
    /// （种子里的、或上一句刚记下的），两次都答「Nothing matched what you described…」，没有一次落到删卡上。
    /// 成因读代码 + 零模型探针坐实到这一维（模型那一格真机看不见，⇒ 「模型给了什么」是推断、真机复跑才是证据）：
    ///  · 改动词的商户闸（`LedgerEditRules.sanitizedMerchant`）放过模型抄回来的 `£3 coffee` / `£3` —— 它是原话的真子串，
    ///    前面紧跟着范围词 `the`（闸 ④），没有一道闸认「金额」；`EntryScope.merchant` 于是成了 `£3 coffee`，
    ///    而 `LedgerRowMatcher` 的商户维是子串匹配，没有一行的商户叫这个 ⇒ `resolveFilter` 命中 0 ⇒ `.noMatch`；
    ///  · 其余各维都过不了自己的闸：模型填的分类（咖啡 / Dining / 餐饮）不在原话里（`mentionsAnyCategory`）、
    ///    `coffee` 前面是「£3」不是范围词（闸 ④）、档位 / 卡名 / 金额区间只认代码先验 —— 所以多出来的只可能是这一维；
    ///  · 对照：「cancel the 12 € taxi」真机上落的是回执那一路（先记一笔再说就是删卡），德语「Lösch den Kaffee für 3 €」
    ///    的商户是账本里的 `Kaffee`（闸 ④ 认 `den`）、落删卡 —— 两句的商户维里都没有金额。
    /// 判据**整条转调「记」那一跳的闸 ③**（`LedgerSentenceRules.sanitizedMerchant`：候选含金额 token、或是金额 token 的一段
    /// ⇒ 不是店名），金额 token 用同一份读法（`notePrior` 剪备注 → `dayPrior` 剪日期 → `amountTokens`，同 `AssistantDeltaSchema.saidAmount`
    /// 的前三步）——⛔ 不另写一份「像不像钱」。
    /// ⚠️ **只在单笔这一层摘**，⛔ 别挪进改动词共用的那道商户闸：批量那条路上窄 = 安全（`£3 coffee` 圈到 0 笔 = 什么都不改），
    ///    摘掉它反而把一次批量放宽到别的维度（同一句再带一个分类 = 改掉那个分类下的整段账）；单笔这一层宽 = 安全
    ///    （文件 `EntryRef.swift` 头上那张表：宽 ⇒ 命中多 ⇒ 拒；一维都不剩 ⇒ 回执那一路，回执另有商户 / 时段两道否决）。
    /// ⚠️ 落点：这一维一摘，「Cancel the £3 coffee」与「cancel the 12 € taxi」走同一条路 —— 这段对话里刚记过那一笔 ⇒
    ///    删卡（回执那一笔）；没记过 ⇒ `.noReceipt`（「这次对话里还没记过账。你说的是哪家店的那笔？」，与西语
    ///    「Anula el café de 3 €」在种子账上的落点相同 —— 那一条是 1.0 已知、留给用户的决定，这里⛔ 没去改它）。
    ///
    /// ⭐⭐ AW6 ㊱（2026-11-02，D-50）修订：**名字里贴着拉丁字母的那串数码不是这句话的金额**（跳过它，⛔ 不拿它去比商户）。
    /// 病例（㉛ 自己带进来的回归）：整合头 `e48ad79f` 最终门的 UI 全量 146 条里唯一一红 —— `AssistantAAUndoRefusalUITests`
    /// 「把 U77Ben 那笔删了」90 秒内没出单笔删除卡，助手答的是「这次对话里还没记过账。你说的是哪家店的那笔？」（同一条 10-21 两次、
    /// 10-22 一次都过）。金额读法把名字里的数也读成一个金额（零模型探针：「把 U77Ben 那笔删了」⇒ `["77"]`、「把 Person201 那笔删了」⇒ `["201"]`、
    /// 「Delete the Boots No7 one」⇒ `["7"]`）⇒ 商户维被上面那条摘掉、一维不剩 ⇒ 回执那一路 ⇒ 这段对话没记过 ⇒ `.noReceipt`；
    /// ⚠️ **这段对话刚记过别的一笔时更糟：删卡指着回执那一笔**（读者 `AW6IOUSingleDeleteTests` 修前实测：回执是 Pret 时落 Pret 那一笔的删卡 ——
    /// 这句话里没有回执商户校验认得出的说法，那道否决拦不住）。
    /// 判据（`LedgerSentenceRules.digitsBelongToLatinName`，㊲ 起与周期账金额兜底共用一份）：一串数码**前面或后面紧贴一个拉丁字母**
    /// （`isLetter && isASCII`，同 `amountCandidateSpans` 里 `letterFollows` 的口径）⇒ 名字的一截（U77Ben / Person201 / Boots No7 / 7Eleven / O2）。
    ///  · ⭐ 例外 —— 贴着的是钱的记号 ⇒ 照旧是金额、照旧摘：后面紧跟一个币种说法（`3EUR` / `3eur` / `30quid` / `10euros`，判据整条转调
    ///    `LedgerQueryRules.startsWithCurrencyWord`）、或前面紧贴一个货币符号（`£3coffee` / `€3coffee`）；
    ///  · 中日韩字贴着数照旧是金额（「星巴克3镑」的「克」「镑」不是拉丁字母）⇒ ㉛ 那五种照旧摘：`£3 coffee` · `£3` · `12 € taxi` ·
    ///    `30p sweets`（`30p` 整个是一个候选，后面是空格）· `星巴克3镑`。
    ///  · ⚠️ 已知边（零模型探针实测，落点都是拒、不是写）：`50c` / `30pence`（贴着写、又不在币种表里的单位）、`EUR3`（码写在数前面）、
    ///    `taxi12`（少打一个空格）都算名字 ⇒ 商户维留着 ⇒ 账本里没有叫这个的 ⇒ `.noMatch`（= ㉛ 之前的落点）；
    ///    `Forever 21`（隔着空格的数）与「Delete the Person201 £20 one」（金额 `20` 是名字那串数的一段）不归这一条管、照旧摘。
    /// ⛔ 金额那份读法（`amountCandidateSpans` / `amountTokens`）一个字没动：那是全 App 的读法（记账那一跳与评测台 golden 都读它），
    ///    这一刀只管单笔定位这一层拿不拿名字里的数去比商户。
    static func scopeMerchant(_ merchant: String?, utterance: String) -> String? {
        guard let merchant else { return nil }
        let needle = AssistantRouterRules.normalize(merchant)
        guard !needle.isEmpty else { return nil }
        let body = LedgerSentenceRules.notePrior(utterance).1
        let remainder = LedgerSentenceRules.dayPrior(body).remainder
        // ⭐ AW6 ㊱：候选带着位置读（`amountCandidateSpans` 与 `amountTokens` 是同一份读法、同一个顺序），好看那串数贴着什么。
        for span in LedgerSentenceRules.amountCandidateSpans(in: remainder) {
            if let range = Range(span.range, in: remainder),
               LedgerSentenceRules.digitsBelongToLatinName(range, in: remainder) { continue }
            let normalizedToken = AssistantRouterRules.normalize(span.token)
            guard !normalizedToken.isEmpty else { continue }
            if needle.contains(normalizedToken) || normalizedToken.contains(needle) { return nil }
        }
        return merchant
    }

    // ⭐ AW6 ㊲（D-51）：㊱ 的判据 `digitsBelongToLatinName` 原来是这里的 private 函数，㊲ 起挪进 `LedgerSentenceRules`
    //   （周期账金额兜底 `AssistantDeltaSchema.saidAmount` 也读它 —— 两个读者一份判据），判据的碑跟着它走。

    /// 这个 scope 说出口了任何一维条件吗。
    ///
    /// ⚠️⚠️ ⛔ **别把它读成 `LedgerEditRequest.hasScope`**（那一层的咽喉）：
    /// 同名不同职 —— 那一条是「零筛选维就拒」的**闸**，这一条只是
    /// 「造 `.byFilter` 还是造 `.justLogged`」的**分岔**，两条路都走得通。
    /// ⭐ 时段**不算一维**：`.allTime` 是默认值，而一句「上个月那笔」只说了时段
    /// 时该指的仍然是回执那一笔（时段在那里是修饰语）。
    /// ⭐ B095 ③（2026-10-13）起：回执那一笔的日期**不在**那段时间里（或那段时间读不出来）就拒 ——
    /// 只否决、⛔ 不改为选中别的行（判据在 `receiptPeriodVetoes`，落点在 `TransactionManager.singleEntryPlan`）。
    static func hasAnyDimension(_ scope: EntryScope) -> Bool {
        scope.merchant != nil || scope.category != nil || scope.currency != nil
            || scope.kind != nil || scope.settleState != nil || scope.account != nil
            || scope.accountIsEmpty
            || scope.amountAbove != nil || scope.amountBelow != nil
    }

    // MARK: 4.4b 「改」动词那道**措辞**拒绝闸的让路（B4-03 的翻案落点）

    /// ⭐⭐ **`.fieldEdit` 那条在案拒绝在什么时候让开一步。**
    ///
    /// ## ⚠️⚠️ 为什么必须有这个函数（本机实读改出来的）
    /// 「改」动词那条路上 `LedgerEditRules.refusal(for:)` 跑在**模型抽取之前**，
    /// 而单笔分岔要等抽取完（它要那份筛选维）。⇒ 「把那笔**金额改**成 68」
    /// 会在更早的那一跳落 `.fieldEdit`，**根本走不到分岔** ——
    /// 那样 B4-03 的翻案只对「那笔应该是 4.5」这种**恰好不含 `.fieldEdit` 标记**的
    /// 说法成立，而那不是翻案，是巧合。
    ///
    /// ## ⭐ 判据：**只让 `.fieldEdit` 让路，且只在动作先验真的认得出这一句时**
    /// ⛔ 另外两档（`.duplicateDetection` / `.amountSelection`）**一寸都不让**：
    /// 它们说的是「这件事**全 App 都做不到**」（没有查重判据 / 说不出一个数），
    /// 与「你说的是哪一笔」毫无关系 —— 让开只会把一句明确的拒绝换成一句
    /// 「对上了 12 笔」。
    /// ⭐ 而 `.fieldEdit` 说的恰恰是「改一笔账**这条路不给**」，
    /// 而本波给的就是那条路 ⇒ 它是这三档里唯一有理由让开的。
    ///
    /// ⚠️ 动作先验是**零模型**的（这一跳跑在模型前面），所以这道让路不额外花一次调用。
    /// ⚠️ 反面对照有测试钉着：改商户 / 改日期 / 改币种 / 改备注 **一句都不让路**
    /// （它们的动作先验落空 —— 单笔那一层只开了金额一格）。
    static func overridesRefusal(_ refusal: LedgerEditRefusal, utterance: String) -> Bool {
        refusal == .fieldEdit && actionPrior(utterance) != nil
    }

    // MARK: 4.5 合成（⭐ 全 App 唯一一处「这句话走不走单笔那条路」的裁定）

    /// - Returns: nil = **这一层不接手**，调用方原样走既有的批量那条路
    ///   （⇒ 波 4 之前的每一句话行为逐字节不变，那是结构性的而不是靠人核对的）。
    static func resolve(utterance: String,
                        request: LedgerEditRequest,
                        receiptID: UUID?) -> EntryEditRequest? {
        guard !request.hasCrossClauseScope else { return nil }
        // ⭐ 用户自己说了「所有账」⇒ 这一层结构上不接手（⛔ 与哨兵冗余是刻意的：
        //   两处各筛一次迟早有一处忘了，同 `IOULedger.buckets` 那条约定）。
        guard !request.isExplicitlyEverything else { return nil }
        guard let action = actionPrior(utterance) else { return nil }
        // ⚠️⚠️ **自相矛盾的一句话⛔ 不许在这一层被静默降成一次删除**（2026-09-02 收账批补）。
        //  「把刚才星巴克那笔删掉，顺便标成垫付」抽出来是 `action=.delete` + 一个目标格，
        //   而下面 `.deleteOne` 那一支**只造 ref**、`buildScope` 又刻意「目标格一格都不搬」
        //   ⇒ 卡上只说「删掉这一笔」，按下去账被删了而第二件事一个字都没发生、
        //   也没有一句话告诉他。同一句话若不带「那笔」（走批量）会被明确拒绝。
        //  ⭐ 判据**整条转调** `LedgerEditRules.unsupported`（⛔ 这一层不写第二份），
        //    这一层返回 nil 把整句让回批量那条路去拿那句现成的话
        //    （`.contradictoryTarget`：「要删账、又说了改成什么。⛔ 别挑一个执行」）。
        //  ⚠️ ⛔ 别扩成「任何 `unsupported != nil` 就让路」：`.fieldEdit` 那一档正是
        //    本波刚翻掉的那一条（碑在 `overridesRefusal`），让它回来就是把 B4-03 收回去。
        if action == .deleteOne, LedgerEditRules.unsupported(request) == .contradictoryTarget {
            return nil
        }

        switch action {
        case .settleWithRepayment:
            // ⚠️ 人名取「改」动词已经抽好的那一格（它自己就带着 `counterpartyPrior`
            //    那道兜底，碑在 `LedgerEditRules.resolve` 上）。⛔ 别在这里另切一次。
            let person = request.merchant ?? LedgerQueryRules.counterpartyPrior(utterance)
            return EntryEditRequest(action: action, person: person)

        case .claimShortfall:
            // ⭐⭐ **这一档的两维（垫付 × 未结清）是这个动作的定义域，⛔ 不是替用户加条件。**
            //   `settleClaim` 结构上只对「未结清的垫付行」有定义 —— 它的两条拒绝
            //   （`.notAClaim` / `.alreadySettled`）就是这句话的证明。
            //   ⚠️⚠️ **代价如实记，⛔ 不粉饰**：加两维 = 命中集**变小** = 更容易恰好
            //   命中 1 笔，而那正是 B4-01 裁定③ 点名的危险方向。三条兜底：
            //    ① 两维**只加在这一档上**（`.deleteOne`/`.setAmount` 一维都不加，
            //       `EntryEditScopeTests.onlyClaimShortfallNarrowsTheScope` 钉着）；
            //    ② 卡上印那一笔的商户/金额/日期（用户一眼看得出指错了没有）；
            //    ③ 指到的行如果不是待报销的垫付，落库前还有一道
            //       `.notAnOpenClaim` 拒（判据是**库里那一行**，不是这一层的筛选）。
            let scope = narrowedClaimScope(request, utterance: utterance)
            return EntryEditRequest(action: action,
                                    ref: .byFilter(scope),
                                    received: receivedAmount(utterance))

        case .setAmount:
            return EntryEditRequest(action: action,
                                    ref: buildRef(request, utterance: utterance,
                                                  receiptID: receiptID),
                                    newAmount: correctedAmount(utterance))

        case .setWarranty:
            return EntryEditRequest(action: action,
                                    ref: buildRef(request, utterance: utterance,
                                                  receiptID: receiptID),
                                    warranty: warrantyTerm(utterance))

        case .deleteOne:
            return EntryEditRequest(action: action,
                                    ref: buildRef(request, utterance: utterance,
                                                  receiptID: receiptID))
        }
    }

    /// 报销差额那一档的 scope（整段理由在 `resolve` 的 `.claimShortfall` 分支上）。
    static func narrowedClaimScope(_ request: LedgerEditRequest,
                                   utterance: String) -> EntryScope {
        var scope = buildScope(request, utterance: utterance)
        scope.kind = .reimbursable
        scope.settleState = .outstanding
        return scope
    }
}

// MARK: - 5. 门 A 的「单桶」变体（B4-06）

/// 一格待还的账（人 × 币种）——⭐ **值快照**，与 `EntryCandidate` 同一条理由
/// （判据要能在零 SwiftData 的情况下穷举测试）。
///
/// ⚠️ 它 ⛔ **不是** `IOULedger.Bucket` 的替代品：那个类型带着 `[Transaction]`，
/// 是落库那一步真正要用的东西。这一层只需要「有几格、各是多少钱、什么币」——
/// 而「有几格」正是本层唯一的闸。
struct RepaymentBucket: Equatable, Sendable, Identifiable {
    /// 归一化桶键（`merchantBuckets` 选出的桶代表）。落库那一步拿它反查活桶。
    let bucketKey: String
    /// 屏幕上那个拼写。
    let display: String
    let currency: String
    /// 余额：**正 = 对方欠我，负 = 我欠对方**（`IOULedger.Bucket.balance` 逐字同义）。
    let balance: Double
    /// 这一格里的账有几笔（卡上「归档 N 笔」那个数**不取它** —— 那个取 Plan，
    /// 碑在 `IOUView.requestDoor` 上。这一格只用来印「这个人这边有几笔」）。
    let count: Int
    /// 这一格里**还没归档**的笔数。
    ///
    /// ⭐ 它是 `reachesBeyondBucket` 那道披露闸的左边那个数（判据逐字照
    /// `IOUView.reachesBeyondBucket`：圈到的笔数 > 这一桶里还没归档的笔数）。
    /// ⚠️ **它必须在分桶那一刻算**（`IOULedger.Bucket.items` 只有那时拿得到）——
    /// ⛔ 别为它在落库那一层再发一次 fetch：那就是同一份数据捞两遍，
    /// 而两遍之间账本可以变（同 `IOUView.confirmDoor` 那块碑说的那件事）。
    let unsettledCount: Int

    var id: String { bucketKey + "\u{1F}" + currency }
}

/// 门 A 指不出唯一一格时的收场。⚠️ 复用 `EntryEditRefusal`（⛔ 不另开第四张拒绝表）。
enum RepaymentRefOutcome: Equatable, Sendable {
    case resolved(RepaymentBucket)
    /// ⚠️ 载荷是**候选的那几格**（`.ambiguousCurrency` 要把它们逐条印出来）。
    case refused(EntryEditRefusal, [RepaymentBucket])
}

/// 门 A 的定位判据（纯函数）。
///
/// ⭐⭐ **它是 `EntryRefRules` 的单桶同构体：命中数 ≠ 1 一律拒，⛔ 绝不挑一格。**
/// 两者共用的是**纪律**不是代码 —— 单位不同（一笔账 vs 一格余额），
/// ⛔ 别为了「复用」把桶硬塞进 `EntryCandidate`。
enum RepaymentRefRules {

    /// - Parameters:
    ///   - person: 「改」动词那一跳抽出来的那个名字（可能是 nil —— 见 `utterance`）。
    ///   - utterance: 原话。⭐⭐ **它是这一层的第二条路，而且是主力那一条**：
    ///     门 A 的门面句「**老王**把欠我的 300 还了」里，对手方在**句首** ——
    ///     而 `sanitizedMerchant` 的第 ④ 道闸要求商户**紧跟在一个范围词后面**
    ///     （「把 / 在 / 跟 / at / with」），句首的名字前面什么都没有 ⇒ 整格被丢掉。
    ///     `LedgerQueryRules.counterpartyPrior` 也接不住（它切的是「跟 X 的」）。
    ///     ⇒ 这一层改从**活名单**里扫：把账本里真有的那几个对手方名字拿到原话里比一遍。
    ///     ⭐ 形状逐字照波 3 的 `LedgerSentenceRules.accountPrior`（活名单 × 原话，
    ///       确定性、零模型），而**值域天然封闭**：扫得出来的名字必然是一个真的桶。
    ///     ⛔ **别改成「从句首切一段」**：德语的「Paul hat mir die 300 zurückgezahlt」
    ///       与葡语的「O Paulo devolveu-me os 300」在句首各带着冠词/助动词，
    ///       切段规则会在六语上分裂成六份判据（而那正是本仓栽过多次的形状）。
    ///   - buckets: **全部**借贷桶（`IOULedger.buckets` 的产物折成值快照）。
    /// - Returns: 恰好一格才 `.resolved`。
    static func resolve(person: String?,
                        utterance: String = "",
                        in buckets: [RepaymentBucket]) -> RepaymentRefOutcome {
        let named = namedHits(person, in: buckets)
        // ⚠️ 顺序是判据：**用户点了名就先按名字找**；找不到（或压根没点名）才扫活名单。
        //    ⛔ 反过来会让一句「李四把欠我的还了」在账本里只有老王时**扫到老王**。
        let hits = named.isEmpty ? mentionedHits(in: utterance, buckets: buckets) : named
        guard !hits.isEmpty else { return .refused(.noCounterparty, []) }
        // ⭐ 扫出来的是**两个不同的人** ⇒ 说不出是谁（⛔ 别挑一个）。
        //   ⚠️ 它与下面那道币种闸**是两件事**：这一条说「我没看出是谁」，
        //   那一条说「是他，但他有两种币」。两句话给的下一步不同。
        guard Set(hits.map(\.bucketKey)).count <= 1 else {
            return .refused(.noCounterparty, [])
        }
        // ⭐ 已经两清的那几格摘掉：门 A 对一格 0 余额是**退化成只归档**，
        //   而一句「他把钱还了」对着一格 0 余额说的是一件已经发生过的事。
        //   ⚠️ 判据走 `IOUSettleLedger.repayment`（⛔ 别比 Double —— 浮点尾巴会让
        //   「已经两清」被判成「差 0.005」，账本里凭空多一行 0.01 的还款）。
        let live = hits.filter {
            IOUSettleLedger.repayment(balance: $0.balance, currency: $0.currency) != nil
        }
        guard !live.isEmpty else { return .refused(.nothingToRepay, hits) }
        guard live.count == 1, let only = live.first else {
            // ⭐⭐ 本层的闸：这个人在不止一种币种上有账 ⇒ **说不出是哪一边就拒**。
            //   ⛔ 绝不挑一格：门 A 绝不跨币种（宪章⑨ + `IOUSettleLedger` 文件头），
            //   而挑错一格 = 往账本里记一笔**币种不对**的还款。
            return .refused(.ambiguousCurrency, live)
        }
        return .resolved(only)
    }

    /// 用户点名的那个人对上了哪几格。
    ///
    /// ⚠️ 匹配判据**逐字照 `LedgerRowMatcher` 的借贷支**（词边界，⛔ 不是子串）：
    /// 「张三」不许圈进「张三丰」。两处必须同一条 —— 这一层认得出的那个人，
    /// 落库那一步（走 `.settle`）圈的必须是同一批行。
    /// ⚠️ 下面 `mentionedHits`（扫活名单那一条）有**它自己的**两档判据（拉丁词边界 /
    /// 中日韩右邻功能字）—— ⛔ 别把两处合并：这一条比的是**两个名字**，
    /// 那一条要的是「这个名字在一句自然语言里是不是以一个词的样子出现」。
    private static func namedHits(_ person: String?,
                                  in buckets: [RepaymentBucket]) -> [RepaymentBucket] {
        let needle = (person ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        let key = TransactionManager.normalizeMerchant(needle)
        return buckets.filter { bucket in
            let rowKey = TransactionManager.normalizeMerchant(bucket.bucketKey)
            let displayKey = TransactionManager.normalizeMerchant(bucket.display)
            guard !key.isEmpty else { return bucket.display.lowercased() == needle.lowercased() }
            return rowKey == key || rowKey.hasPrefix(key + " ") || key.hasPrefix(rowKey + " ")
                || displayKey == key || displayKey.hasPrefix(key + " ")
        }
    }

    /// 原话里**提到**了哪几格（活名单 × 原话，整段理由在 `resolve` 的 `utterance` 上）。
    ///
    /// ## ⚠️⚠️ 扫完整张活名单再交卷，⛔ 循环里不许 `return`（2026-09-02 收账批修）
    /// 原来命中第一个名字就 `return`，于是「老王把欠我的 300 还了，李四那笔还没还」
    /// **结构上**只可能扫出一个人 —— `resolve` 上面那道「扫出来的是两个不同的人 ⇒ 拒」
    /// 在这条路上**永远触发不了**（它只对 `namedHits` 活着）。而挑中谁由
    /// `IOULedger.buckets` 的序（**最近一笔的日期**倒序）决定，与用户说的是谁毫无关系
    /// ⇒ 一半概率把还款记到**没还钱的那个人**头上并归档他整格账，全程零拒绝。
    ///
    /// ⭐ **长名字优先靠「盖掉已命中的那一段」实现，⛔ 不是靠「先命中就收工」**：
    /// 「张三丰把钱还了」在账本里同时有「张三」「张三丰」两格时，长的先中并把那一段
    /// 抹成 `\u{1F}`，短的就不会在长的身体里再中一次；而「张三丰和张三都还了」里
    /// 短名字**另有一次出现** ⇒ 两族并存 ⇒ 上面那道闸拒。
    /// ⛔ 别改成「收集所有 `contains` 命中就按族数判」：那会把「张三丰把钱还了」拒掉。
    ///
    /// ## ⚠️⚠️ 判在**原话**上、按**词边界**判，⛔ 不是裸 `contains`（同一批修的第二条）
    /// 原来先 `AssistantRouterRules.normalize`（**删光空白**）再 `text.contains(needle)`，
    /// 于是西语「me devolvió el dinero de la se**man·a** pasada」里夹着的 `ana`
    /// 指到账本里那格 `Ana`，按下去账本里多一行**记在 Ana 名下**的还款、她的账全被归档。
    /// 同族：`alquiler` ⊃ `Al`、`Woche` ⊃ `Wo` —— 本仓「字母词夹在真词里」那张老单子。
    /// ⇒ 拉丁名走**词边界**（口径逐字同 `LedgerWordBoundary.strict`：字母与数字都破边界），
    ///   ⛔ 边界**不许**在归一化串上判 —— 那个串没有空白，词边界当场不存在
    ///   （碑逐字在 `LedgerSentenceRules.occursAsWord` 上）。
    /// ⚠️ ⛔ **不能整条转调 `occursAsWord`**：它只答「出现过吗」，而这里要的是**位置**
    ///   （长名字先中之后得把那一段盖掉）—— 同 `sessionCountPatterns` 那条让步。
    ///
    /// ## ⚠️⚠️ 中日韩名字靠「右邻是不是功能字」，⛔ 靠不了词边界
    /// 汉字之间本来就没有词边界可言，「张三丰」里的「张三」在**任何**词边界口径下都命中。
    /// ⇒ 判据换成：命中处的**右邻**必须是句末 / 空白 / 标点 / 数字 / 一个
    /// `LedgerQueryRules.cjkFunctionCharacters`（实测门面句：「老王**把**欠我的 300 还了」
    /// 「老王**还**我了」「老王**钱**还给我了」全在那张表里；「张三**丰**」不在 ⇒ 拒）。
    /// ⛔ **别判左邻**：「昨**天**张三把钱还了」会当场坏掉（天不在那张表里），
    ///   而中文人名的延伸本来就在右边。
    /// ⛔ 也别为了救一次漏网往 `cjkFunctionCharacters` 里加字 —— 那是残余闸共用的表：
    ///   这边漏一次只是多问一句，那边松一格是把一个答案静默过滤掉一大半。
    ///
    /// ⚠️ 拉丁名下限从 2 抬到 **3**：两个字母的拉丁串与这四门语言的冠词/介词
    /// （`al` `de` `la` `el` `me` `lo` `da` `do` `du` `le` `un`）分不开，
    /// 而 `qFunctionWords` 只收 ≥3 字母的词、兜不住它们。
    /// ⛔ 别抬到 4：`contentLetterThreshold` 那个 4 是**残余字母**的口径、不是名字长度，
    ///   而 4 会把 `Ana` / `Bob` / `Léa` 一起否掉 —— `Ana` 正是这条修法的病例本人。
    ///
    /// ⚠️ 交卷按 **bucketKey 族**，⛔ 不按 display 过滤：同一个人的两种币种 display
    /// 可以不同（display = 那一格里最常见的拼写，碑在 `IOULedger.bucket(from:)`；
    /// 而 `merchantBuckets` 会把 "Paul Smith" 并进代表 "paul"）——
    /// 按 display 过滤只取回其中一格 ⇒ `.ambiguousCurrency` 那道闸**看不见第二格**，
    /// 一句 "Paul Smith paid me back" 会静默按一种币种落账。
    private static func mentionedHits(in utterance: String,
                                      buckets: [RepaymentBucket]) -> [RepaymentBucket] {
        var hay = Array(utterance.lowercased())
        guard !hay.isEmpty else { return [] }
        // ⚠️ 序必须**确定**（长度降序 + 字典序）：等长时 `sorted(by:)` 不保证稳定，
        //    而「先盖哪一段」⛔ 不许由排序实现决定。
        // ⚠️ 闭包标返回类型是本仓的硬纪律（CLAUDE.md「认症状」那条）——
        //    不标这一行本机 `swiftc` 直接 `unable to type-check in reasonable time`。
        let names: [ScannedName] = Set(buckets.map(\.display))
            .map { (display: String) -> ScannedName in
                ScannedName(display: display,
                            needle: display.lowercased()
                                .trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .sorted { (a: ScannedName, b: ScannedName) -> Bool in
                if a.needle.count != b.needle.count { return a.needle.count > b.needle.count }
                if a.needle != b.needle { return a.needle < b.needle }
                return a.display < b.display
            }

        var keys: Set<String> = []
        for name in names {
            // ⛔ 归一化后为空的退化名（纯符号 / 纯数字）跳过：`normalizeMerchant` 把它们
            //    抹成空串，随后那道族过滤会一口气对上**所有**同族桶。
            let key = TransactionManager.normalizeMerchant(name.display)
            let needle = Array(name.needle)
            guard !key.isEmpty, !needle.isEmpty else { continue }
            let latin = needle.first?.isASCII == true || needle.last?.isASCII == true
            guard needle.count >= (latin ? 3 : 2) else { continue }
            guard let at = occurrence(of: needle, latin: latin, in: hay) else { continue }
            // 盖掉这一次命中（`\u{1F}` 在任何名字里都不会出现），长名字先走一步。
            for i in at..<(at + needle.count) { hay[i] = "\u{1F}" }
            for bucket in buckets
            where TransactionManager.normalizeMerchant(bucket.display) == key {
                keys.insert(bucket.bucketKey)
            }
        }
        guard !keys.isEmpty else { return [] }
        return buckets.filter { keys.contains($0.bucketKey) }
    }

    /// 扫活名单时的一格（⚠️ 具名结构体而不是带标签元组 —— 元组那一版在本机
    /// `swiftc` 上直接 `unable to type-check in reasonable time`）。
    private struct ScannedName {
        let display: String
        let needle: String
    }

    /// `needle` 在 `hay` 里**第一次以一个词的样子**出现的位置（⛔ 两档判据别统一，
    /// 各自的病例写在 `mentionedHits` 那两段碑上）。
    private static func occurrence(of needle: [Character], latin: Bool,
                                   in hay: [Character]) -> Int? {
        guard !needle.isEmpty, hay.count >= needle.count else { return nil }
        /// 拉丁词边界：字母与数字都破边界（口径同 `LedgerWordBoundary.strict`）。
        func breaksLatinBoundary(_ ch: Character?) -> Bool {
            guard let ch else { return false }          // 句首 / 句末天然是边界
            return ch.isLetter || ch.isNumber
        }
        /// 中日韩名字的右邻：句末 / 空白 / 标点 / 数字 / 一个功能字才算「名字到这儿为止」。
        func endsCJKName(_ ch: Character?) -> Bool {
            guard let ch else { return true }
            if ch.isWhitespace || !ch.isLetter { return true }
            return LedgerQueryRules.cjkFunctionCharacters.contains(ch)
        }
        var i = 0
        while i + needle.count <= hay.count {
            if Array(hay[i..<(i + needle.count)]) == needle {
                let after: Character? = i + needle.count < hay.count ? hay[i + needle.count] : nil
                let before: Character? = i > 0 ? hay[i - 1] : nil
                if latin {
                    if !breaksLatinBoundary(before) && !breaksLatinBoundary(after) { return i }
                } else if endsCJKName(after) {
                    return i
                }
            }
            i += 1
        }
        return nil
    }

    /// 从 `IOULedger.Bucket` 折出值快照（⚠️ 逐格照抄，⛔ 不在这里做任何算术）。
    static func snapshot(_ bucket: IOULedger.Bucket) -> RepaymentBucket {
        RepaymentBucket(bucketKey: bucket.bucketKey, display: bucket.display,
                        currency: bucket.currency, balance: bucket.balance,
                        count: bucket.count,
                        // ⚠️ 判据逐字照 `.settle` 的候选筛选（那一支排除已结清的行），
                        //    两边才可比 —— 碑在 `IOUView.reachesBeyondBucket` 上。
                        unsettledCount: bucket.items.filter { $0.settledAt == nil }.count)
    }
}
