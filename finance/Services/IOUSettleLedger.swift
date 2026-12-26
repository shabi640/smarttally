//
//  IOUSettleLedger.swift
//  finance
//
//  借出借入那一行左滑的**两扇门**（2026-09-01，用户拍板批）。
//  口径 + 写入路径都在这里；页面（`finance/IOUView.swift`）里一次求和都没有。
//
//  ## ⭐⭐ 用户拍板（2026-09-01，逐字）
//
//  「在我的理解中结清就是钱到手了的意思，然后『忘掉』或者不追究才是想忘掉这个记录
//  不管了的意思，你修改左滑改成这两个选项。」
//
//  ⇒ 原来那**一颗**「结清」拆成两扇门，因为它一直在同时表示两件互不相干的事：
//
//  | | 门 A `.moneyBack` | 门 B `.letGo` |
//  |---|---|---|
//  | 屏上叫什么 | 「钱到手了」/「钱还清了」/「两清了」（按余额符号，见 `doorTitle`） | 「算了」 |
//  | 用户在断言什么 | **钱真的过手了** | **我不再追这笔账了** |
//  | 账本里发生什么 | 记一笔**真的**还款把这一格余额抵平 **+** 归档标记 | **只有**归档标记，⛔ 一分钱不动 |
//  | 余额 | 归零（由算术自己归零，⛔ 不是被写成 0） | 原样，还差多少照样印 |
//  | 当月支出 | 那一笔还款进合计（`loanRepay` 2026-09-09 起计入） | **一个数都不动**（下一段） |
//
//  ## ⭐⭐ 2026-09-09 用户改判之后，门 B「算了」**行为一个字没改，而且从今天起它才是对的**
//
//  改判前（D-H：借贷档不计入支出）门 B 有一个用户能看见的洞：我垫出去的 £40 既没回来、
//  也不算支出 —— 按下「算了」之后它**从账本上蒸发**。用户原话点的就是这件事
//  （「然后app内还有算了不追究这个选项，那就更不对了」，逐字在 `LedgerEntryKind` 文件头）。
//  改判之后钱在**垫出去那一刻**就已经进了当月支出，「算了」= 它不会回来 = 它留在支出里。
//  ⇒ **门 B 一分钱不动这条规则，在新旧两版口径下写法相同、含义不同**：以前是漏，现在是对。
//
//  ⚠️⚠️ 说明页上那半句必须**不分方向**地说（⛔ 别写成「垫出去的钱照旧留在支出里」）：
//  门 B 在**负余额**（我欠他）那一档同样在场，而那一档账上留下的是一个**负数**。
//  正确的说法是「**钱怎么走的账上就留着怎么走** —— 借出去的那笔照旧算在支出里，
//  借进来的那笔照旧抵在支出里」。
//  ⇒ 负余额那一档的完整形状：我欠他 200、他说算了 ⇒ **那个月的支出永久少 200**。
//    这不是 bug，是收付实现制的同一条形状（我花的是借来的钱，而我永远不用还了）。
//  ⛔ 门 B 的确认卡文案（`IOUAlertRoute.head` 那句「余额不会因此改变 —— 还差多少照样印在这里」）
//    **一个字不改**：它说的是余额，改判动的是合计，两句都为真（宪章①「极简不解释」）。
//
//  ## ⚠️⚠️ 铁律②在两扇门下的新形态（⛔ 别拿旧碑来撤门 A）
//
//  旧碑一句话是「**结清只打标记、⛔ 不补平账行**」，理由是「钱到底回来没有 App 不知道，
//  编一笔不存在的还款正是宪章⑨要挡的东西」。**那半条理由今天仍然成立，而且正是门 B。**
//  铁律②禁的是「**App 自己编**一笔没发生的还款」——
//  · 门 B 一格都不改，铁律②守的就是它；
//  · 门 A 那一行的作者**是用户**：他按下的按钮上逐字写着「钱到手了」，确认卡上逐字
//    写着会记多少钱的一笔还款。这与报销模块「已回款」那颗按钮**同族** ——
//    报销那边 2026-09-12 起走的是 **C 案**（确认回款 ⇒ 记一行回款；⛔ 不是 B 案的
//    「补一笔普通支出」，那一节在下面「与报销『已回款』的对齐」里当历史留着）。
//    ⚠️⚠️ **同族的只是「那一行的作者是用户」这一点**（他按的那颗按钮上写着「已回款」），
//    ⛔ **不是**「一定先弹卡」：报销那边**全额回款那一档今天不弹卡**
//    （`ExpenseClaimView.settle` 直接写），卡只在**实收 < 垫付**那一趟举。
//  ⇒ 铁律②的真正内容从今天起是：**⛔ 没有用户的断言，谁都不许往账本里加一行还款。**
//    `settledAt` **仍然永不参与余额计算**（那一条一个字没改，`IOUSettleMarkerTests` 照旧钉着）。
//
//  ## ⭐ 三档余额，门不一样（判据只有 `doors(balance:currency:)` 这一处）
//
//  · `balance > 0`（他欠我）→ 两扇门；门 A 记一笔**负数**的还款（钱回来了）。
//  · `balance < 0`（我欠他）→ 两扇门；门 A 记一笔**正数**的还款（钱出去了）。
//    ⭐ 一条算术覆盖两个方向、零分支：金额恒为 **`-balance`**
//    （碑在 `IOUView` 文件头的方向表：我还他 200 → +200）。
//    ⛔ 别把负余额那一档砍掉：「我把欠他的钱还了」与「他把欠我的钱还了」
//    是同一件事的两个方向，砍掉一半等于让借入的人永远只能用门 B 收场。
//  · `balance == 0`（两清）→ **只有一扇门**，名字叫「两清了」，行为 = 只归档。
//    ⭐ 这不是第三扇门，是**门 A 的退化**：要抵平的金额是 0，于是一行都不写。
//    ⛔ 别在这一档摆两颗按钮：门 A 与门 B 在这里做的事**逐字节相同**，
//      两颗一模一样的按钮只会让用户以为自己漏看了什么区别。
//    ⚠️ 也别让它去写一笔 0 元的还款：`TransactionManager.save` 的 `amount != 0`
//      那道 guard 会当场抛 `.invalidAmount`（一笔 0 元的账没有信息量）。
//
//  ## ⛔ 门 A **绝不跨币种**（宪章⑨）
//
//  左滑落在 `IOULedger.Bucket` 上，而那是**对象 × 币种**一格（`Bucket.id` 里带币种码）。
//  门 A 抵平的永远只是**它自己那一格**：金额取那一格的余额、币种取那一格的币种。
//  ⚠️⚠️ **归档那一半不一样，而且这处不对称是有意的**：归档走既有的 `.settle`
//  （`LedgerEditRequest` **没有币种维**，碑在 `IOUView.settleRequest`），所以它按**人**
//  归档、会把这个人别的币种的行一起收进「已结清」。
//  ⇒ 一个人有多币种欠款时，**两扇门的卡上都要多说一句**（`IOUView` 那句
//    「别的币种…也会一起收进已结清」）。⛔ 不许静默跨币种归档 ——
//    钱的作用域与归档的作用域不一样，用户必须在按下去之前看见这件事。
//
//  ## ⚠️ 与报销「已回款」的对齐（2026-09-01 逐项复核，裁定：**⛔ 不统一措辞，但共用一条判据**）
//
//  两处是**同族动作**（都是「用户断言钱过手了」），形态今天已经**对上了**：
//  · 报销那一格（**2026-09-12 C 案起**）：确认回款**总会记一行回款**
//    （`reimbursable` 负数行，金额 = 实收；实收 0 那一档例外 —— 一行都不记）。
//    ⚠️ 上一版这里写的是「全额回款时账本形状一个字节不变，只有实收 < 垫付才补记一行
//    **普通支出**」—— 那是 **B 案**的形状，2026-09-12 起整段作废（会红的读者：
//    `ExpenseClaimTests` 里「全额回款记一行回款：八格逐格对」那条）。
//  · 借贷这一格：余额是**一桶行的和** ⇒ 要归零就**必须**新增一行。
//  · 而报销的「不报了」**不是**门 B：它把 `entryKind` 清成普通消费。
//    ⚠️ **2026-09-12 起它一分钱都不动合计**（垫付行本来就计入，改成普通消费之后
//    照旧计入、同一个数）—— 上一版写的「那一笔重新进本月合计」今天是假的
//    （会红的读者：`ExpenseClaimTests.droppingNeverMovesTheTotal`，130 → 130）。
//    它与门 B 的真正区别在**账本形状**：「不报了」改档位（这一行退出报销那一页）、
//    门 B 一格都不改，只写归档标记。
//    ⚠️ **用户分两批把三档全翻了过来**：2026-09-09 `loanOut`/`loanRepay`、
//    2026-09-12 `reimbursable` —— 所以「两边理由不对称」那句话今天也过期了，
//    两边今天都是「钱出了手就是支出、回来就抵回去」（整段裁定在 `LedgerEntryKind` 文件头）。
//    ⛔ 别因此把「不报了」改成只打标记：那样报销页会留下一行谁都撤不掉的垫付，
//    而用户按的那颗按钮上写着「不报了」。
//  ⇒ 两处措辞仍然**⛔ 不统一**：「已回款」是对着**一笔**说的，门 A 是对着**一桶**说的，
//    卡上那句话要说出的东西不一样（宪章⑨要的是「同一件事同一个名字」，这是**两件事**）。
//
//  ⭐ 真正对齐的是那条**判据**，而它**带条件**（⛔ 别写成「账本多一行 ⇒ 必先弹卡」那种
//  全仓通则 —— 那句话在报销那个模块上今天就有反例）：
//  **账本会多一行、而那一行的金额⛔ 不是用户刚刚亲手指定的那个数时，必须先弹卡、
//  并把那一行逐字说出来。**
//  · 门 A **必弹卡**：要记的金额是**一整格余额**（一桶行的和），用户从没在任何输入框里
//    敲过它，卡是他核对那个数的唯一机会。
//  · 报销那边**只在实收 < 垫付时弹卡**：全额那一档要记的金额**就是屏幕上那一行的金额**
//    （落库后回款行自己可见、撤销条还兜着），再弹一张卡只是复述他刚点的那一行；
//    而实收 < 垫付那一趟有一段钱**留在支出里**，那句话必须落库前说。
//    会红的读者站在同一边：`ExpenseClaimTests` 里「全额回款记一行回款：八格逐格对」
//    那条全程没有任何卡。
//  门 A 那句话仍逐字继承 `ExpenseClaimView.alertMessage(.repay)`（含它的
//  「这个数必须看得见」的 money-blur 豁免）。⛔ 别把它退化成一句「确定吗」。
//  ⚠️ 那条 case 2026-09-12 起叫 `.repay`（B 案时期叫 `.shortfall`）——
//    ⛔ 别照旧名字去 grep，仓里禁跨文件行号锚点、符号名是唯一的导航手段。
//
//  ## ⚠️ 写入顺序：**先写还款行，再跑 `.settle`**（⛔ 别调换）
//
//  新写的那一行也是这个人的借贷行 —— 它同样必须带着结清标记，
//  否则 `IOULedger.Bucket.isSettled`（判据是「**全部**行都带标记」）恒为 false，
//  那个人会带着一个 0 余额永远留在「待办」段里。
//  ⭐⭐ AW4 ㉓（2026-11-01，AW5-F01 · 裁定 D-6 = 方案 B）：那一行**生来就带结清标记** ——
//  `save(...)` 那一步把 `settledAt` 一起写下去，值就是整批要盖的那个 `now`（⛔ 不是另取一个 `Date()`）。
//  修前这里的规矩是反的（「写行时传 nil，让 `.settle` 统一盖章」），代价是这一行被算进了这一批：
//  卡上那个 N（`repaymentPlan` / `IOUView.requestDoor` 在它写下**之前**数的）对不上落库那一批的 N+1，
//  助手回执多印一笔；恰好 `BulkEditLimits.undoCap` 笔未结清时，卡上没有「超过…不提供撤销」那句，
//  落库却圈了 `undoCap + 1` 笔、整条撤不回来。今天的三条：
//  ① 它被 `bulkCandidates` 的幂等判据（已结清的不再动）**排除在这一批之外** ⇒
//     卡上那个 N = 这一批真盖章的行数 = 回执上那个数，撤不回来那一档也判在这同一批行上；
//  ② 它不进 `BulkRestoreEntry` 的还原凭据（不占 `undoCap`）—— 撤销是**把它删掉**
//     （`undoIOUSettle` 的第三步），从来不需要把它写回未结清；
//  ③ 「一次动作一个时刻」照旧：它与整批是同一个 `now`（`repaymentIsPristine` 拿这一个时刻验它）。
//  ⚠️ 这一批此刻**一笔都圈不到**（卡停在屏幕上时那几笔在别处全收进了已结清）⇒ **一个字都不写**、
//    抛 `Refusal.nothingToFile`：生来就结清的那一行不进这一批，照写下去就是一行既没有撤销凭据、
//    也没有撤销条的还款（修前它自己就是那「一笔」，撤销还兜得住）。拒绝那句话与预览那一侧同一句
//    （`repaymentPlan` 的 `.alreadyFiled`、`IOUView.requestDoor` 那一句）。
//
//  ## ⚠️ 三处呈现在新语义下的复核（2026-09-01 逐处走过，**结论都是「不用改」**，记下来免得重查）
//
//  · **钱包页往来区**（`WalletPersonRow` 的欠账镜头）：那一区**不按 `settledAt` 过滤**
//    （目录性表面，人行恒在）。门 A 之后那一格从「欠我 £40」变成「两清」——
//    ⭐ 这比改动前**更**诚实（以前钱回来了却没记，那一行会一直印着 40）。⛔ 不动。
//  · **IOU 页头两格**：`IOULedger.totals` 里那句 `guard sum != 0` 会把抵平后的桶
//    自动踢出「别人欠我 / 我欠别人」——⛔ 不需要为门 A 加任何过滤。
//  · **「已结清」段**：照旧印**真余额**（铁律②）。门 A 进来的人印「两清」、
//    门 B 进来的人可能印「欠我 £40」。⭐ 两种都对，而且从今天起**看得出是哪扇门**造成的
//    —— ⛔ 别为了「看起来干净」在那一页把余额显示成 0。
//
//  ## ⚠️ 原子性与失败态（逐条裁定，⛔ 别改成 `try?`）
//
//  两条路各自 `context.save()`，**不是一次事务**（SwiftData 没有跨 `save()` 的事务）。
//  所以两个方向各自选了一个**失败即回到原状 / 失败即留在可见处**的顺序：
//
//  · **落库**：写行 → `.settle`。`.settle` 抛错时**把刚写下的那一行删掉**（补偿），
//    于是失败 = 一个字节都没变，屏幕上一句「没能保存」。
//    ⚠️ 补偿本身再失败时**不再吞**：那一行留在账本里、余额已抵平、没归档 ——
//    可见、可点、可删，⛔ 不是静默的半截状态。
//  · **撤销**：先 `applyBulkRestore`（标记写回）→ 再删那一行。
//    ⛔ **反过来的顺序更坏**：先删行、再写回标记，第二步失败会留下一个
//    「标着已结清、算术却说还欠 40」的人，而**「已结清」那一页是零动作的**
//    （`IOUSettledListView` 上一颗按钮都没有）—— 屏幕上没有任何出路。
//    本顺序的失败态是「回到待办段、账本里多一笔真的还款」，两样都在眼前。
//    ⭐ AW4 ㉓ 起那一行不在还原凭据里（生来就结清，见「写入顺序」）⇒ 写回标记那一步碰不到它，
//    失败态里它照旧带着那一下的结清时刻、凭据照旧作数 ⇒ 再撤一次：写回那一步零命中直接返回，接着删掉它。
//

import Foundation
import SwiftData

// MARK: - 1. 两扇门（纯值）

/// 借出借入那一行左滑此刻给的是哪一扇门。
enum IOUSettleDoor: String, CaseIterable, Sendable, Hashable {
    /// 门 A：**用户断言钱过手了** —— 记一笔真的还款抵平这一格，再归档。
    case moneyBack
    /// 门 B：**用户断言不再追这笔账** —— 只打归档标记，⛔ 一分钱不动。
    case letGo
}

// MARK: - 1.5 本模块的拒绝（⛔ 别复用 `LedgerIntentError`）

extension IOUSettleLedger {

    /// 这条路**做不到**的那几件事。逐字照 `ExpenseClaimLedger.Refusal` 立的。
    ///
    /// ⚠️⚠️ **⛔ 别再复用 `LedgerIntentError.emptyInput`**（2026-09-01 修）：
    /// 那一档的上屏文案是 OCR 管线那句「没有检测到文本。请确认屏幕上有账单内容后重试。」，
    /// 而借出借入这一页上没有任何截图 —— 它把用户指向一件不存在的事。
    /// ⚠️ ⛔ 也别复用 `ExpenseClaimLedger.Refusal`：它那句「这一笔已经确认过了。」
    /// 在借贷页上是第二句错话，而且会把两个模块焊死。
    enum Refusal: String, CaseIterable, Equatable, Sendable {
        /// 门 A 写下的那一行**后来被动过了** ⇒ 整条撤销拒绝、一格都不动。
        ///
        /// ⚠️ 措辞必须在 `repaymentIsPristine` 的**每一条腿**上都为真
        /// （金额 / 档位 / 结清时刻 / 商户 / 日期 / 币种被改）——
        /// ⛔ 别写死「金额被改了」。
        case repaymentTouched
        /// 门 A 落库那一刻，归档那一半**一笔都圈不到了**（卡停在屏幕上时那几笔在别处全收进了已结清）
        /// ⇒ 还款那一行也不写（AW4 ㉓；理由在文件头「写入顺序」那一节）。
        case nothingToFile
    }
}

// MARK: - 2. 口径（纯函数，零 SwiftUI、零 fetch）

enum IOUSettleLedger {

    /// 门 A 要写下去的那笔还款金额。`nil` = 这一格余额本来就是 0，**一行都不写**。
    ///
    /// ⭐ 恒为 `-balance`，**两个方向同一条算术**（碑在文件头的三档表）。
    /// ⚠️ 判零在**最小单位整数**上做（`MoneyRounding.toMinorUnits`），⛔ 不比 Double：
    /// `500.0 - 499.995` 这种浮点尾巴会让「已经两清」被判成「差 0.005」，
    /// 于是账本里凭空多一行 0.01 的还款（同 `ExpenseClaimLedger.settlement` 那条）。
    static func repayment(balance: Double, currency: String) -> Double? {
        guard balance.isFinite else { return nil }
        let code = normalizedCode(currency)
        let minor = MoneyRounding.toMinorUnits(balance, code: code)
        guard minor != 0 else { return nil }
        return MoneyRounding.fromMinorUnits(-minor, code: code)
    }

    /// 这一格此刻给哪几扇门。**判据只有这一处**（⛔ 别在视图里再判一次余额符号）。
    ///
    /// 余额为 0 时只有门 A（退化成「只归档」）—— 理由整段在文件头。
    static func doors(balance: Double, currency: String) -> [IOUSettleDoor] {
        repayment(balance: balance, currency: currency) == nil ? [.moneyBack] : [.moneyBack, .letGo]
    }

    /// 门上那个名字。⭐ **左滑按钮与确认卡上那颗按钮逐字同串**
    /// （同一个动作一个名字，宪章⑨；顺带零新 key）。
    ///
    /// ⚠️ 门 A 的名字按余额符号分三档，⛔ 不许合成一句：
    /// 余额是负数（我欠他）时印「钱到手了」是**说反了**，而这一格恰恰是
    /// 「借进来的钱我还掉了」唯一的收场路径。
    static func doorTitle(_ door: IOUSettleDoor,
                          balance: Double,
                          currency: String,
                          lang: String) -> String {
        guard door == .moneyBack else { return L("算了", "Let it go", lang) }
        guard let amount = repayment(balance: balance, currency: currency) else {
            return L("两清了", "All square", lang)
        }
        // 还款金额为负 = 钱回到我这（对方欠我的那一档）。
        return amount < 0
            ? L("钱到手了", "Got it back", lang)
            : L("钱还清了", "Paid it back", lang)
    }

    /// 归档那一批**撤不回来**（超过 `BulkEditLimits.undoCap`）时，按下去**之前**当场说的那句实话。
    ///
    /// ⭐ AW5 ㉞（P3D-F01，2026-11-01，D-44）：三个读者、**一句话**（同一件事一个说法，宪章⑨）——
    ///  · 助手页门 A 卡「会记一笔…」后面接的 `archiveUndoCapNote`；
    ///  · 助手多轮「撤销」指到一条撤不回来的门 A 记录时的 `undoRefusalLine`；
    ///  · 借出借入页两扇门的确认框（`IOUAlertRoute.message`）—— 修前这一页一个字不说：201 笔「钱到手了」的确认框
    ///    只有「会按今天记一笔 £201.00 的还款，再把 201 笔 收进已结清。」，按下去没有撤销条、也没有一句为什么
    ///    （part 3d W4-IOU-201），而助手入口对同一个 201 早就当场说了这一句。
    /// ⚠️ 中英逐字是原来那两处的字面量（key 不变 ⇒ 四语译文现成，零新 key）。
    static func undoCapNote(_ lang: String) -> String {
        L("超过 \(BulkEditLimits.undoCap) 笔，这一次不提供撤销 —— 改回去要自己动手。",
          "Over \(BulkEditLimits.undoCap) entries, so this one can’t be undone — you’d have to change them back yourself.",
          lang)
    }

    /// 门上那个符号。⛔ 不上色（模块/状态不上色，宪章④）—— 颜色由调用点的 `tint` 说。
    static func doorSymbol(_ door: IOUSettleDoor) -> String {
        switch door {
        case .moneyBack: return "checkmark.circle"
        case .letGo:     return "archivebox"
        }
    }

    /// 门 A 写下的那一行**还是我们刚写下的那一行吗**（撤销时要把它一起删掉）。
    ///
    /// ⚠️ **六格全对才算数**：档位 / 结清时刻 / 商户 / 日期 / 币种 / 金额。
    /// 用户在这中间手动改过它 = 那是他后来的明确表态，⛔ 撤销不许把它删掉
    /// （逐字照抄 `ExpenseClaimLedger.repaymentIsPristine` 那条，理由一模一样；
    /// ⚠️ 那个函数 2026-09-12 之前叫 `shortfallIsPristine`、只有三格 ——
    /// ⛔ 别照旧名字去 grep）。
    ///
    /// ⚠️⚠️ **商户 / 日期 / 币种那三格是 2026-09-01 补的，⛔ 别再摘掉**：
    /// `updateTransaction` 恰好会写这三格、且**明确不碰 `settledAt`**
    /// （碑就在它那一段）—— 少了它们，用户「把这一行改嫁给另一个人」之后
    /// 金额与时刻两条判据仍然成立，撤销会把他刚改到李四名下的那笔钱**静默删掉**
    /// （而 `applyBulkRestore` 的反查因商户对不上根本认不出它，标记也写不回去）。
    /// ⭐ 这六格与 `BulkLedgerEdit.restoreMatches` 那条「这一行现在还是我写下的那个值吗」
    /// 是**同一条纪律**，四格身份（商户/币种/日期/金额）逐字取自它。
    ///
    /// - Parameters:
    ///   - merchant / date / currency: **库里此刻那一行**的三格（可能已被改过）。
    ///   - expectedMerchant / expectedCurrency: 写下去那一刻**落库后**的值（回执记着）。
    ///     ⛔ 别拿 `row.merchant` / `row.currencyCode` 去跟自己比 —— 那是一道永远绿的门。
    ///   - stampedAt: 整批那个结清时刻。日期那一格与它比（门 A 那一行的日期就是它）。
    ///
    /// ⚠️ 档位判据走 `LedgerQueryKind.loan.matches(stored:)`（一档对两档 + 不认识的串
    /// 谁都不是），⛔ 别写 `rawKind == "loanRepay"`。
    /// ⚠️⚠️ **日期比的是 `==`，⛔ 不留容差**（2026-09-12 终验删掉的）：上一版照
    /// `restoreMatches` 抄了一条 1 秒容差，理由写的是「凭据过 JSON 那一趟会被截掉亚秒」——
    /// **那条理由在这里不成立**：亚秒被截掉的凭据在上面两行就被
    /// `settledAt == stampedAt`（精确比）挡住了，根本走不到日期这一格。
    /// ⇒ 那条容差一天也没生效过，却让碑上多一句假话。
    /// ⭐ `restoreMatches` 那边的容差**是真的在干活**（它拿存下来的日期直接去库里捞行，
    /// 前面没有任何一道精确比的闸）—— ⛔ 别照这里的结论去删它。
    /// ⚠️ `ExpenseClaimLedger.repaymentIsPristine` 同批同改（两处形状必须逐字一致）。
    static func repaymentIsPristine(amount: Double,
                                    rawKind: String?,
                                    settledAt: Date?,
                                    merchant: String,
                                    date: Date,
                                    currency: String,
                                    expected: Double,
                                    expectedMerchant: String,
                                    expectedCurrency: String,
                                    stampedAt: Date) -> Bool {
        guard LedgerQueryKind.loan.matches(stored: rawKind) else { return false }
        guard settledAt == stampedAt else { return false }
        guard merchant == expectedMerchant else { return false }
        guard date == stampedAt else { return false }
        // ⚠️ 归一两侧再比：`save()` 落库时已经 trim + 大写过，这一步挡的是回执那一侧。
        let code = normalizedCode(expectedCurrency)
        guard normalizedCode(currency) == code else { return false }
        return MoneyRounding.toMinorUnits(amount, code: code)
            == MoneyRounding.toMinorUnits(expected, code: code)
    }

    /// 门 A 那一行沿用哪个分类：**这一桶里最近那一笔的分类**
    /// （同 `settleClaim` 写**回款行**时「分类/商户沿用原垫付行」那条 ——
    /// ⚠️ 2026-09-12 之前那句写的是「补记差额行」，B 案那条路已作废）。
    ///
    /// ⚠️ 必须显式传下去，⛔ 别让 `save()` 去跑 `suggestCategory`：
    /// 那一趟会查商户规则表，而这一格里装的是**人名** —— 一条用户手写的
    /// 「张三 → 餐饮」规则会把这笔还款归进餐饮（借出借入是「⛔ 别把新维度塞进
    /// merchant」那条铁律的有意例外，代价就得在每条写入路径上自己付）。
    /// ⚠️⚠️ **显式传不够**（2026-09-01 修）：`save()` 那道判据是
    /// `finalCategory == nil || finalCategory == "Uncategorized"` —— 哨兵与 nil
    /// 在它眼里是**同一件事**，而这里返回的正是桶里最近那一笔的原值，
    /// 它完全可能就是哨兵（借出借入页那颗 ＋ 不预选分类、`canSave` 也不要求分类）。
    /// ⇒ 真正的守卫是 `settleIOU` 那一句 `consultsMerchantRules: false`，
    /// ⛔ 别把它摘掉，也⛔ 别在这里把哨兵折成别的值（那会凭空造出一个用户没选过的分类）。
    static func repaymentCategory(_ items: [Transaction]) -> String? {
        items.max { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }?.category
    }

    /// 币种码归一（trim + 大写）—— 与 `IOULedger` / `ExpenseClaimLedger` 同一条。
    private static func normalizedCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }
}

// MARK: - 3. 写入路径（全部 **throwing**，⛔ 没有一条 `try?`）

/// ⭐⭐ **为什么这两个函数长在这里、而不是 `TransactionManager.swift` 里**：
/// 逐字照 `ExpenseClaimLedger` 那条先例（「写入路径按主题分文件、以
/// `extension TransactionManager` 落地」，`BulkLedgerEdit.swift` 是第一例）。
///
/// ⚠️⚠️ **它没有绕开「结清走 `.settle`」那条纪律**（`IOUView.settleRequest` 上那块碑）：
/// 归档那一半**原样**调 `applyBulkEdit(.settle)`，⛔ 这里一个 `settledAt =` 都没写。
/// 这个 extension 只多做一件 `.settle` **结构上做不到**的事 —— 记一笔真的还款。
/// 而 `.settle` 做不到它的三条理由（⛔ 别想着把门 A 塞进那条批量路）：
/// ① `LedgerEditRequest` **没有币种维**，而门 A 绝不跨币种；
/// ② 一次 `.settle` 可能同时圈到**报销行与借贷行**（「把上个月的都结清」），
///    而「记一笔还款」这件事只在借贷行上有定义；
/// ③ 那张确认卡的契约是「**改** N 笔」，门 A 会**新增** M 笔 —— 卡上没有一格能表达它。
extension TransactionManager {

    /// 一次左滑落库的回执。**如实说发生了什么** —— 撤销条与撤销动作都读它。
    struct IOUSettleReceipt {
        /// 按的是哪一扇门。
        let door: IOUSettleDoor
        /// 门 A 记下的那一行还款（`nil` = 门 B，或余额本来就是 0 ⇒ 账本形状一个字节没变）。
        let repayment: Transaction?
        /// 那一行的金额（`nil` = 没写行）。⚠️ 与 `repayment` 同生同灭。
        let repaymentAmount: Double?
        /// 那一行**落库那一刻**的商户与币种（`nil` = 没写行）。⚠️ 与 `repayment` 同生同灭。
        ///
        /// ⚠️⚠️ 存的是 `save()` 归一**之后**从库里读回来的值（⛔ 不是递进来的那两个参数）：
        /// 它们是验凭据时的**期望值** —— 拿库里此刻的 `row.merchant` 去跟自己比
        /// 是一道永远绿的门（碑在 `repaymentIsPristine`）。
        let repaymentMerchant: String?
        let repaymentCurrency: String?
        /// 整批盖下去的那个结清时刻（撤销凭据的一半）。
        let stampedAt: Date
        /// 归档那一半的结果（助手回执上「归档 N 笔」那个数取自它，⛔ 不取确认卡上的预览数）。
        /// ⭐ AW4 ㉓ 起门 A 写下的那一行不在这一批里（生来就结清）⇒ 它数的与卡上那个 N 是同一批行。
        let plan: BulkEditPlan
        /// 归档那一半的还原凭据。
        let payload: BulkActionPayload
    }

    /// ⭐ 按下一扇门。
    ///
    /// - Parameters:
    ///   - door: 哪一扇（`IOUSettleLedger.doors` 给的那几扇之一）。
    ///   - request: 归档那一半的批量请求（`IOUView.settleRequest(for:)` 的产物 ——
    ///     ⛔ 别在这里另造一个：Plan 与落库必须共用同一条筛选）。
    ///   - balance: **这一格**（对象 × 币种）此刻的余额。
    ///   - currency / merchant / category: 那一行还款要写成什么样。
    ///     ⚠️ `merchant` 传桶的 **display**（屏幕上那个拼写），⛔ 不是 `bucketKey`
    ///     （归一化产物，可能不是任何一种真实拼写）——同 `IOUCounterpartyView` 那颗 ＋
    ///     的预填走 display 的理由逐字相同。
    ///   - now: 记账日 + 结清时刻（⚠️ 由调用方传，测试要钉得死）。
    /// - Throws: `LedgerIntentError.databaseUnavailable` / `.invalidAmount` /
    ///   `BulkLedgerRefusal.invalidRequest`（批量请求不成立）；门 A 要写行、归档那一半却一笔都圈不到时
    ///   抛本模块的 `Refusal.nothingToFile`（一个字都不写）。撤销时还原凭据不可用抛
    ///   `BulkLedgerRefusal.cannotRestore`；还款行被改过仍抛本模块的 `Refusal`。
    @discardableResult
    func settleIOU(door: IOUSettleDoor,
                   request: LedgerEditRequest,
                   balance: Double,
                   currency: String,
                   merchant: String,
                   category: String?,
                   now: Date = Date()) throws -> IOUSettleReceipt {
        // 降级容器：改掉的东西一退出就没了，而这一步是当着一句「钱到手了」说给用户听的。
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }

        var written: Transaction?
        var writtenAmount: Double?
        if door == .moneyBack,
           let amount = IOUSettleLedger.repayment(balance: balance, currency: currency) {
            // ⭐ AW4 ㉓：这一批此刻一笔都圈不到 ⇒ 一个字都不写（理由在文件头「写入顺序」那一节）。
            //   ⚠️ 判在写行**之前**，筛选整条走落库那一份（`bulkEditPlan`，⛔ 别另写一份「这个人还有没有没归档的行」）；
            //   Plan 立不住（nil）的那一档照旧交给下面 `applyBulkEdit` 去抛 `.invalidRequest`（补偿那一支兜着）。
            if let pending = bulkEditPlan(request, now: now), pending.changesNothing {
                throw IOUSettleLedger.Refusal.nothingToFile
            }
            // ⭐ 档位落 `loanRepay`：这一行的语义逐字就是那一档的定义
            //   （「借出的钱回来了（对方还款）/ 我还掉借入的钱」），而
            //   `LedgerKindBridge` 文件头早就把这条路点了名 ——
            //   「`loanRepay` 仍然会出现在库里（…以及**将来借贷页自己那条写入路径**）」。
            //   ⚠️ 两档在余额算术里**逐字同权**（`IOULedger.signedPrincipal` 就是 `amount`），
            //   所以这一格挑哪一个都不影响任何数字，挑的是**诚实**。
            // ⚠️ `allowDuplicate: true`：用户此刻是**明确要求**记这一笔（他刚在卡上按了确认），
            //   而连按两次门 A / 余额恰好等于今天刚记的一笔时会撞上 60 秒幂等守卫、
            //   被静默吞掉（同 `settleClaim` 写回款行那条豁免 —— ⚠️ 2026-09-12 之前
            //   那句写的是「补记差额行」，B 案那条路已作废）。
            // ⭐ AW4 ㉓（D-6 方案 B）：`settledAt` **就在这里写**，值是整批那个 `now` —— 这一行生来就结清，
            //   于是不进这一批、不进还原凭据、不占 `undoCap`（整段理由在文件头「写入顺序」那一节；
            //   修前这里写的是「⚠️ `settledAt` 不在这里写」）。
            // ⚠️⚠️ `consultsMerchantRules: false`：这一格里装的是**人名**，
            //   ⛔ 不许拿它去查商户规则表（整段理由在 `repaymentCategory` 的碑上 ——
            //   显式传分类**不够**：哨兵 `Uncategorized` 与 nil 在 `save()` 眼里是同一件事）。
            written = try save(amount: amount,
                               currency: currency,
                               merchant: merchant,
                               date: now,
                               category: category,
                               allowDuplicate: true,
                               entryKind: LedgerEntryKind.loanRepay.rawValue,
                               settledAt: now,
                               consultsMerchantRules: false).transaction
            writtenAmount = amount
        }

        do {
            let result = try applyBulkEdit(request, now: now)
            return IOUSettleReceipt(door: door, repayment: written, repaymentAmount: writtenAmount,
                                    repaymentMerchant: written?.merchant,
                                    repaymentCurrency: written?.currencyCode,
                                    stampedAt: now, plan: result.plan, payload: result.payload)
        } catch {
            // 补偿：把刚写下的那一行删掉 —— 失败必须回到**一个字节都没变**。
            // ⚠️ 补偿自己失败时⛔ 不吞：抛出去的仍是**原来那个**错误（它才是用户要看的那句话），
            //    而那一行留在账本里是可见、可点、可删的（⛔ 不是静默的半截状态）。
            if let written {
                context.delete(written)
                try? saveIOUSettleEdit()
            }
            throw error
        }
    }

    /// **撤销**刚才那一下：归档标记逐笔写回，并把门 A 记下的那一行删掉。
    ///
    /// ⚠️ 顺序（先验凭据 → 写回标记 → 删行）与它的失败态整段写在文件头，⛔ 别调换。
    /// ⚠️⚠️ **凭据必须在 `applyBulkRestore` 之前验**：验不过就一格都不动（下一条）。
    /// （AW4 ㉓ 之前还有第二条理由：那一步会把这一行的 `settledAt` 写回 nil。今天那一行
    /// 生来就结清、不在还原凭据里，写回那一步碰不到它 —— 碑在文件头「写入顺序」。）
    /// ⚠️ 凭据无效（那一行被用户改过 / 结清时刻被别处动过）时**整个撤销拒绝、一格都不动**
    /// （逐字照 `unsettleClaim` 那条「⛔ 不许删一半」）：留着标记比留着一笔
    /// 用户改过的账再多删一行诚实。
    /// ⚠️⚠️ **连拒绝话术也照它**：抛本模块自己的 `IOUSettleLedger.Refusal`，
    /// ⛔ 别再借 `LedgerIntentError.emptyInput`（那句话是 OCR 管线的，说的不是这件事）。
    func undoIOUSettle(_ receipt: IOUSettleReceipt) throws {
        try undoIOUSettle(repayment: receipt.repayment,
                          repaymentAmount: receipt.repaymentAmount,
                          repaymentMerchant: receipt.repaymentMerchant,
                          repaymentCurrency: receipt.repaymentCurrency,
                          stampedAt: receipt.stampedAt,
                          payload: receipt.payload)
    }

    /// ⭐ 上面那一条的**逐格形态**（2026-09-02 波 4 抬出来的）。
    ///
    /// ⚠️⚠️ **抬它的理由，⛔ 别下次又把两条合回去**：AI 那条路（B4-06 门 A）的撤销
    /// 发生在**另一次会话**里 —— 凭据从 `AssistantActionLog` 的 JSON 里解出来，
    /// 手上根本没有一个 `IOUSettleReceipt`（那个类型带着活的 `Transaction` 引用与
    /// 一整个 `BulkEditPlan`）。给它编一个假回执 = 让「撤销」这条路上出现一个
    /// 只有它才有的构造，而本仓对这种东西的既有答案是「⛔ 不存在只有撤销这条路
    /// 才有的写入分支」（`AssistantActionRecord.UndoSpec` 那块碑）。
    /// ⇒ 把**它真正读的那几格**抬成参数，上面那条退化成一行转调。
    /// ⚠️ 顺序（先验凭据 → 写回标记 → 删行）与失败态整段写在文件头，⛔ 别调换。
    func undoIOUSettle(repayment: Transaction?,
                       repaymentAmount: Double?,
                       repaymentMerchant: String?,
                       repaymentCurrency: String?,
                       stampedAt: Date,
                       payload: BulkActionPayload) throws {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }

        var deletable: Transaction?
        if let row = repayment, let amount = repaymentAmount,
           let merchant = repaymentMerchant, let currency = repaymentCurrency {
            // ⚠️ 拒绝抛的是**本模块自己的** `Refusal`（⛔ 不是 `LedgerIntentError.emptyInput` ——
            //    那一档的上屏文案是 OCR 那句「没有检测到文本」，与这一页毫无关系）。
            guard IOUSettleLedger.repaymentIsPristine(amount: row.amount,
                                                      rawKind: row.entryKind,
                                                      settledAt: row.settledAt,
                                                      merchant: row.merchant,
                                                      date: row.date,
                                                      currency: row.currencyCode,
                                                      expected: amount,
                                                      expectedMerchant: merchant,
                                                      expectedCurrency: currency,
                                                      stampedAt: stampedAt)
            else { throw IOUSettleLedger.Refusal.repaymentTouched }
            deletable = row
        }

        _ = try applyBulkRestore(payload)

        guard let deletable else { return }
        context.delete(deletable)
        try saveIOUSettleEdit()
    }

    /// 存 + 自动备份，失败就回滚。⚠️ SwiftData 的 `save()` 失败**不自己回滚**
    /// （逐字同 `ExpenseClaimLedger` 那份 `saveClaimEdit`）。
    private func saveIOUSettleEdit() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)
    }
}

// MARK: - 4. 拒绝话术（点名做不到的是哪一件）

extension IOUSettleLedger.Refusal: LocalizedError {

    /// ⚠️ 这一族**不走 `L()`**：`LocalizedError.errorDescription` 拿不到 `appLanguage`
    /// （它是 `@AppStorage`，只在视图层有）。⇒ 页面上一律走 `text(_:lang:)`，
    /// 这一格只服务 `print` / 面包屑那一档。
    /// ⛔ 别在 UI 上印它 —— 那会跟着**系统**语言走，而这个 App 有自己的语言开关。
    /// （逐字照 `ExpenseClaimLedger.Refusal` 那一段。）
    var errorDescription: String? { "iou-settle refusal: \(rawValue)" }

    /// 屏幕上那句话。**点名做不到的是哪一件**，⛔ 不是一句「保存失败」。
    ///
    /// ⚠️ 「被动过」这一档的措辞要在 `repaymentIsPristine` 的**每一条腿**上都为真
    /// （金额 / 档位 / 结清时刻 / 商户 / 日期 / 币种）——⛔ 别写死「金额被改了」。
    static func text(_ refusal: IOUSettleLedger.Refusal, lang: String) -> String {
        switch refusal {
        case .repaymentTouched:
            return L("那笔还款后来被动过了，这一下撤不回来。",
                     "That repayment has changed since — this can’t be undone.", lang)
        case .nothingToFile:
            // ⚠️ 逐字复用 `IOUView.requestDoor` 那句现成的（⛔ 别另写一句）—— 助手那一侧的预览拒绝
            //    `EntryRefusalCopy.entryEdit(.alreadyFiled)` 也是这一句：同一件事一个说法。
            return L("这些账已经都收进已结清了。",
                     "These entries are already filed under Settled.", lang)
        }
    }
}
