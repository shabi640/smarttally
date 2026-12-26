// 文件名: Transaction.swift
import Foundation
import SwiftData

@Model
final class Transaction {
    var id: UUID
    /// 金额。正数 = 支出，负数 = 退款/收入（V2 起允许负数，0 仍然非法）。
    var amount: Double
    var currencyCode: String
    var merchant: String
    /// 交易日期（小票/账单上印的那个日期，可能是几天前）。
    var date: Date
    var category: String

    /// 记账时刻 —— 用户按下「保存」的那一刻，区别于交易日期 `date`。
    ///
    /// 为什么要分开：幂等守卫的本意是挡「同一次记账动作触发两次」，
    /// 这只能用记账时刻判断。以前锚在 `date` 上，同一天两杯同价咖啡
    /// （OCR 印刷日期相同）第二杯会被静默吞掉。
    /// 默认值 `.distantPast` 只服务于 V1→V2 轻量迁移的占位，
    /// 迁移的 didMigrate 会把旧行回填成各自的 `date`；新建行由 init 写成当前时刻。
    var createdAt: Date = Date.distantPast

    // 位置信息
    var latitude: Double?
    var longitude: Double?
    var locationName: String?

    // ✅ 新增：银行卡名称 (例如 "Visa 1234")
    var cardName: String?

    /// 备注 —— 用户自己写的一句自由文本（数据库 V4，2026-08-17）。
    ///
    /// **nil 与空串不许并存**：写入口（`TransactionManager.save` / `updateTransaction` /
    /// `importTransaction`）一律 trim 后把空串折成 nil，所以「没有备注」在库里
    /// **只有一种表示**。为什么这条纪律必须硬：
    /// · 详情页的判据是 `if let note`，两种表示会让「空备注」渲染出一行空白；
    /// · 搜索的谓词里 note 这一维只表达成 `note != nil`（见 `SearchQuery` 文件头
    ///   与 `TransactionListView` 的 init），空串行会永久留在那张网里 ——
    ///   用户越用备注，搜索的网越大，而其中一部分行根本没有备注。
    ///
    /// ⛔ **AI 永不填这一格**（这是当年 D-6 的原话，照录）：自由文本
    /// 用 `DynamicGenerationSchema` 的 `anyOf:` **约束不到**，模型会编造 ——
    /// 而编造出来的备注长得和用户自己写的一模一样，事后无从分辨。
    ///
    /// ⭐⭐ **2026-09-02 波 3 · B3-01 订正了「结构上的保证」那一句，⛔ 没有翻案上面那条理由**：
    /// 原话是「`TransactionDraft` **没有** note 字段，note 只能由手动表单送进来」——
    /// 今天 `TransactionDraft` **有**这一格了，但值不是模型给的：它是
    /// `LedgerSentenceRules.notePrior` 从**用户自己那句话**里原样切下来的一段
    /// （备注标记之后到句末），而 `LedgerSentenceSchema.fieldPlans` **至今只有两格**
    /// （商户、分类）—— 模型这一跳连见都见不到备注。
    /// ⇒ 「模型会编造」这条理由在**一句话记账**那条路上结构性不成立；
    ///   而它对 **OCR / 截图 / 刷卡**那三条路照旧成立（那三条不走 `notePrior`，
    ///   它们的草稿这一格恒 nil）。
    /// ⛔ **别把 note 加进 `LedgerSentenceSchema.fieldPlans`** —— 加回去的那一刻，
    ///   上面那句话就作废了（整段裁定在 `notePrior` 与 `docs/ai-coverage-rulings` 裁定⑮）。
    /// ⚠️ 落库入口照旧只有 `saveAndFinish(note:)` 那个**独立实参**：
    ///   `save()` 那一层不会自己去草稿里摸这一格。
    var note: String?

    // MARK: - V5（2026-08-18，D-F 横切 + S1 字段一次性合入）
    //
    // ⭐ 这六列**一次**加进 V5，不是一模块一版本（omni-map §4.3：schema 冻结成本
    // 与字段数无关 —— 12 个模块各冻一次是荒谬的）。其中三列今天就有引擎在用
    // （`entryKind` / `settledAt` / `accountName`），三列是**休眠字段**
    // （`project` / `quantity` / `unit`：全 Optional 落库 + 进导出契约，UI 零动）。
    // ⚠️ 休眠不等于白加：它们同样进导出 JSON 与 CSV 列契约（「导出永远包含全部字段」，
    // omni-map §4.2 三条纪律之一），所以下一轮给它们做界面时**不再需要一次 schema 变更**。

    /// 这一行是哪一种资金流动 —— **「算不算进花了多少」的唯一语义载体**。
    ///
    /// nil = 普通消费 / 退款（今天全部存量行的真值）。非 nil 时取
    /// `LedgerEntryKind` 的 rawValue（`topUp` / `loanOut` / `loanRepay` /
    /// `savingsDeposit` / `reimbursable`）。
    ///
    /// ⭐ **判据不在这里**：一律 `countsTowardSpending`（extension 在
    /// `Services/LedgerEntryKind.swift`），⛔ 别在任何调用点写字符串比较。
    /// ⛔ **别配一个 `isExcluded: Bool` 伴生列** —— 两份真相不同步的那天没人说得清哪一列对
    /// （整段理由在 `LedgerEntryKind` 的文件头）。
    /// ⚠️ 存 raw String 而不是 SwiftData 的 enum 属性：这一列要原样进导出 JSON / CSV，
    /// 而且**不认识的档位必须原样保住**（旧版本读新备份时不许把它抹掉）。
    var entryKind: String?

    /// 这笔钱**回来的时刻**。nil = 还没回来（或这一档根本没有「回来」这回事）。
    ///
    /// 语义由 `entryKind` 界定，**一格覆盖两个模块**：
    /// · `reimbursable` + 非 nil = 已报销到账；
    /// · `loanOut` + 非 nil = 对方还清了。
    /// ⭐ 为什么不是 `reimbursedAt` 和 `settledAt` 两列：那是**同一件事的两个名字**
    /// （「这笔钱在哪一刻回到我手里」），两列的下场必然是「报销那条路只写一列、
    /// 借贷那条路只写另一列」，然后任何一个想问「这笔结清了吗」的地方都得判两次。
    /// ⚠️ 它**不是**状态枚举：`nil` / 非 `nil` 就是全部状态，⛔ 别再加 `settleState` 字符串列。
    var settledAt: Date?

    /// 储值账户名（储值卡 / 礼品卡 / 课时卡 / 押金账户）。nil = 这笔账不属于任何储值账户。
    ///
    /// ⭐⭐ **为什么它必须是新的一列，而不能复用 `merchant`**（这一格是本轮唯一
    /// 绕不开的新字符串维度，所以论证写全）：
    /// ① `merchant` 是 `CategoryRule.merchantKeyword` 的**匹配键**、也是分析页商户榜的
    ///    分桶键 —— 把消费行的商户换成卡名，「这个月钱花给了谁」的答案会变成「花在卡上」，
    ///    而商户榜是本仓最强的既有能力之一；
    /// ② 一张卡覆盖多家门店时（礼品卡 / 课时卡本来就是这样），`merchant` 那一格只能二选一 ——
    ///    要么丢门店、要么丢卡；
    /// ③ 人情往来模块**已经**占用了 `merchant`（对象 = 人名，omni-map 别踩清单里
    ///    唯一有意的例外），两个模块同时开就会在同一列上打架，而它们的守卫
    ///    （「不学规则」）判据完全不同。
    /// → 结论：账户是**第三个维度**，不是 `merchant` 的别名。
    ///
    /// ⚠️ 与 `cardName` 的分工：`cardName` 是**付款方式**（"Visa 1234"，今天只由自动记账写）；
    /// `accountName` 是**余额容器** —— 它的充值行与消费行必须能配对算出「卡里还剩多少」。
    ///
    /// ⚠️⚠️ **改名债（S2 成本，如实记在这里）**：账户没有自己的表（同 `merchant`），
    /// 所以「把『星巴克卡』改名成『星巴克』」= 一次**按值批量改写** `Transaction.accountName`。
    /// 现成范式是 `TransactionManager.recategorizeMerchantHistory`（按商户批量改写分类，
    /// 带 Plan 预览「说改 N 笔 = 真改 N 笔」）。R-M 落账户界面时照它抄一份，
    /// ⛔ 别到那时候才发现「改名要不要一起改它」没人回答过 ——
    /// `CategorySchemaInventoryTests` 那条 inventory 测试本轮已经逼着回答了一次。
    /// ⭐ 这笔债**已经兑现**：今天账户的改名 / 合并 / 删除全部走「改」动词（`BulkLedgerEdit`）的
    /// `.setAccount` —— Plan 预览 +「说改 N 笔 = 真改 N 笔」+ 还原凭据（碑在 `StoredValueView` 文件头
    /// 「账户维度」那一节；合并 = 改名成已有的名字，删除 = `.setAccount(nil)`）。
    var accountName: String?

    // MARK: 休眠字段（S1 预写）—— ⭐ `quantity` / `unit` 已于 R-T 唤醒

    /// 项目 / 行程容器（装修账、旅行账、一次搬家）。nil = 不属于任何项目。
    /// ⚠️ 今天**没有任何界面写它、也没有任何界面读它**，它只出现在导出文件里
    /// （⛔ R-T 只唤醒了 `quantity` / `unit` 两格，**这一格仍然休眠**）。
    /// ⛔ 别顺手拿它做搜索维度：`#Predicate` 的类型检查预算在 note 那笔就用光了
    /// （omni-map §4.3），新维度只能「有没有」或纯内存过滤。
    var project: String?

    /// 计量读数 / 数量（抄表的度数、加油的升数、课时卡的次数）。**它不是钱。**
    ///
    /// ⭐ **R-T（2026-08-19）起不再休眠**：储值卡模块在用它 —— 表单里那一行「次数」写它，
    /// 储值卡页那条 `共 N 次 · 已用 M 次 · 还剩 K 次` 读它（`StoredValueBalance.Card`）。
    /// ⭐ **第二条写入路已于 W4（2026-08-19）接通**：一句话记账读出「几次」
    /// （`LedgerSentenceRules.sessionCountPrior`，**代码侧正则**、⛔ 不过模型）→
    /// `TransactionDraft.quantity` → 两个落库点（表单预填 / `LogSentenceIntent`
    /// 的确认框 + `saveAndFinish`）。所以今天写进这一列的有**两条路**：手动表单那一行，
    /// 与「上了一节课 私教 200」这一句。⛔ 两条都过用户确认，一条都没有静默入库。
    /// ⚠️ 它与下面那一格 `unit` 的处置**刻意不同**，别读混：这一格是
    /// **一个数**、判据在代码侧词表/正则里，与 `entryKind` 同一档；而 `unit` 是自由文本，
    /// 那条「⛔ AI 永不填」一个字没松（写侧恒取 `sessionUnit`）。
    /// ⚠️ **符号跟金额走**：一笔卡内退款（`amount < 0`）的次数落成**负数**，否则
    /// 「退了一节课」会让已用 +1（`.decimalPad` 没有负号键，同 `LedgerEntryKind.loanRepay`
    /// 那句「方向由金额符号表达」逐字同一条纪律）。代价如实记：库里因此会出现负
    /// `quantity`，而这一格原本的语义（抄表读数）里负数没有意义。
    ///
    /// ⚠️⚠️ ⛔ **绝不许走任何一个金额出口**（`MoneyFormatter` / `.formatted(.currency)` / `MoneyRounding` /
    /// `SignedAmountText` / `moneyBlur` 一个都不许沾；「那 43 个」是 2026-08 的数，2026-10-18 U84 之后
    /// 裸 `.formatted(.currency` 只剩三处登记过的）：一升油不是一英镑，
    /// 给它套上币种符号是本仓「同一个数两种含义」那一族最容易犯的一次。
    /// 它的渲染是纯数字 + `unit` 那一格的单位串（界面侧唯一一份口径 =
    /// `StoredValueBalance.countText`；文件契约侧是 `LedgerCSV.quantityString`）。
    var quantity: Double?

    /// `quantity` 的单位（示例："L" / "kWh"）。nil = 没有单位（或没有 quantity）。
    ///
    /// ⭐ **已落地的第一个契约值 = `Transaction.sessionUnit`（`"session"`，R-T）**，
    /// 由**代码钉死**、⛔ 不给用户输入（整段裁定在 `sessionUnit` 那条注释上）。
    /// ⚠️ **自由文本，⛔ AI 永不填**（同 `note` 那条：`anyOf:` 约束不到的格子模型会编造）。
    var unit: String?

    // MARK: - V7（2026-08-19 R-AA，用户拍板「候选功能都做」—— 分摊/税务/保修三列一批合入）
    //
    // ⭐ 三列**一次**加进 V7（omni-map §4.3 同一条判据：schema 冻结成本与字段数无关）。
    // 三列同进导出 JSON 与 CSV 列契约（「导出永远包含全部字段」）。
    // ⚠️⚠️ **2026-09-02 波 3 订正**（原话：「⛔ 三列 AI 都永不填（`TransactionDraft`
    // 结构上没有它们，同 `note` 那块碑）」）—— 今天要分成两半读：
    //  · `splitTag` / `taxTag`：`TransactionDraft` **有**这两格了，值来自
    //    **代码侧方向判据**（`LedgerSentenceRules.mentionsSplit` / `taxPolarity`），
    //    schema 里一格都没加 ⇒ 「模型编不出它来」这句话一个字没松，变的是
    //    「这一格能不能从用户自己那句话里读出来」。两格都在草稿卡与确认框上逐字印过，
    //    且都由用户在表单里改得掉（共享那颗开关 / 起步值为真时在场的「报税时要用」那一行）。
    //  · `warrantyUntil`：**照旧一个字都不给**（它要一个绝对日期，而绝对日期在这条链路上
    //    是在案否决的 P-01 —— 记错日期的账会从月合计里整条消失）。

    /// 共享/分摊标（分摊结算小结）。nil = 非共享；非 nil = 属于该名字的共享账。
    ///
    /// ⭐ 值即**分组名的位置**：首版 UI 只写一个组（`Transaction.sharedSplitTag`），
    /// 但「旅行A」「合租」这类分组将来零 schema 就能长出来。
    /// ⚠️ 语义边界（aaSplit 的碑逐字继承）：它只标「这笔是共享的」——
    /// ⛔ 不存人名、不存欠款状态、不做双边账；月末轧差是**读侧算术**（÷ 人数），
    /// 人数在小结卡上现场可调、⛔ 不落库（两次不同人数的充值让「每人该出」在
    /// 数学上无解 —— rm-spec §3.2 名义单价那条否决的同族）。
    /// ⚠️ 它不改任何合计口径：共享支出照常计入「花了多少」（`countsTowardSpending`
    /// 与这一列无关 —— 钱确实花出去了，分摊的是**谁来还我**，不是「花没花」）。
    var splitTag: String?

    /// 税务标（税务最小承接）。nil = 与税务无关；非 nil = 「报税时要用」。
    ///
    /// ⭐ 值即**税年的位置**（首版 UI 写 `Transaction.taxRelevantTag`，导出时按交易
    /// 日期归年）。⚠️ 只做「标记 + 按年看/按年导出数据」——⛔ 不做申报/计算，⛔ 绝口不提
    /// 「凭证/截图」（截图不持久化，§0.20-3 的前提没被翻案：导出的是**数据行**，
    /// 不是票据原件 —— 这句话要出现在导出入口的文案里，说多了就是会被当场证伪的承诺）。
    /// ⭐ 这条文案红线 2026-08-31 **原样有效**（改判只动了「在哪儿看」，没动「承诺什么」）。
    ///
    /// ⭐⭐ **2026-08-31 真机轮改判：这一列现在有一整页在读它**（`TaxTaggedView`）。
    /// 原裁定（V7 / R-AC）是「标记 + 导出、⛔ 零新页面」；用户用真实用法推翻：
    /// 「『报税时要用』肯定要在 App 里有一个整理 —— 手机上打不开 CSV，还得去电脑，太麻烦。」
    /// ⇒ 打了标之后**在 App 里看得见**（按日分节 + 按币种合计 + 年份切换），
    /// 导出降级成那一页 toolbar 上一颗按钮。⛔ **写入这一格的路径一个字没动**
    /// （仍然只有详情页那颗开关 → `TransactionManager.setTaxTag`）。
    /// 整段改判记录与年度切分的裁定写在 `TaxTaggedView` 文件头。
    var taxTag: String?

    /// 保修到期日。nil = 没登记过保修。
    ///
    /// ⭐ 角落功能（调研原话「一个徽章 + 一条通知，不加任何新页面」）：详情页一行
    /// 「保修至」+ 到期前一条本地通知（前缀 `warranty-`，与 `recurring-`/`review-`
    /// 三家互不越界 —— 各自只清自己前缀，测试钉着）。⛔ 不进卖点、不天天刷存在感。
    var warrantyUntil: Date?

    /// AA 欠账对应的原支出 id（V9）。只记欠账与历史行均为 nil，禁止猜配回填。
    var splitSourceID: UUID?

    // MARK: - v7（StreetSchemaV1，2026-11-09）—— 契约 §1.2，纯加法、全部带默认值
    //
    // v7 是全新的库（不带 1.0 数据、没有迁移计划），这五格的默认值只是「新建行没填」的真值。
    // 派生属性（isRefund / isLateEntry / isAA / isTax / isClaim / kind / dayKey）在
    // `finance/V7/Domain/Models/Transaction+V7.swift`，不落库。

    /// 贴纸「线上」：线上的小票不上地图（26 今天的路线、日结单顶上的小地图）。
    var isOnline: Bool = false
    /// 附图文件名：`Documents/Photos/<uuid>.jpg`（保修发票 / 鞋盒附图）。nil = 没有附图。
    var photoFileName: String? = nil
    /// 保修序列号（68 屏 SERIAL）。
    var serialNumber: String? = nil
    /// 金库存 / 取对应的目标（`entryKind == savingsDeposit` 时）；金额正存负取。
    var vaultGoalID: UUID? = nil
    /// 这张小票从哪条路来：`"manual" | "keeper" | "shortcut" | "ocr" | "bill" | "autoSave" | "settlement"`。
    /// nil = 没记来源（1.0 写入口不填它）。来源 bill / autoSave / settlement 不发章（StampEngine 判）。
    var source: String? = nil

    // MARK: v7 R3（2026-11-09 修轮）—— 直接加在 StreetSchemaV1 里（库还没上架；SwiftData 加可选属性是轻量迁移，
    // 旧库能开的实测记在 docs/v7/R3-NOTES.md）。两格都进撤销快照（`TransactionSnapshot`）与 JSON 备份。

    /// 打出这张小票的固定账单（`RecurringTemplate.id`）。只有 `BillsEngine` 打出来的小票（自动补打 / 50 屏「打这张」）写它。
    /// nil = 不是账单打的，或者是这一格出现之前打的旧行（夹具、R3 之前的库）—— 那些旧行由
    /// `BillsEngine.postedReceipts` 按商户名回落去认。账单删了这一格照旧留着（撤销删除时同 id 的账单回来，小票自然认回去）。
    var billID: UUID? = nil

    /// 报税备注（64 屏贴「税」时的 REASON「报税备注 · 可不写」、65 屏长按「写一句报税备注」）。nil = 没写。
    /// ⚠️ 和小票备注 `note` 是两格：小票上的备注行读 `note`；鞋盒（65）、导出鞋盒（66）的「报税备注」列、会计 PDF 读这一格。
    /// 写它不发「写了一句」的章（64 屏「不改金额，不改章」）。撕掉「税」时一起清掉（`TransactionManager.applySticker`）。
    /// 归一同 `note`：trim、空串折 nil（`TransactionManager.normalizedNote`）。
    var taxNote: String? = nil

    // MARK: v7 第三轮 S3（2026-11-12）—— 同 R3 的办法，直接加在 StreetSchemaV1 里（库还没上架；总控裁定）。
    // 旧库能开的单测是 `StreetSchemaS3Tests`。两格都进撤销快照（`TransactionSnapshot`）与两种 JSON 备份；CSV 不加列。

    /// 「别人付的 AA」那句交代里的**一共多少**（正数，小票那个币种）。
    /// ⚠️ 只写在「别人付的 AA」那张**我的那份**上（店里的小票、`splitTag = shared`、指回它的欠条是一张我欠的）：
    /// 别人付的时一共从行上算不回来（库里只有我的那份和一张欠条）。**我付的 AA 不写**（一共 = 我的那份 + 各张欠条，从行上算）；
    /// 只知道我的那份（没说一共）= nil。读写只走 `OwedShareFacts`（`IOUEngine+OwedShare.swift`），和下面那一格同有同无。
    /// ⛔ 它不是这张小票的金额：算花掉、电力、账本那格一律读 `amount`。
    var splitTotal: Double? = nil

    /// 同上那句交代里的**几个人**（含我，2…`AASplit.maxPeople`）。与 `splitTotal` 同有同无；我付的 AA 不写（= 欠条张数 + 1）。
    var splitPeople: Int? = nil

    init(amount: Double, currencyCode: String = "GBP", merchant: String, date: Date, category: String = "Uncategorized", latitude: Double? = nil, longitude: Double? = nil, locationName: String? = nil, cardName: String? = nil, createdAt: Date = Date(), note: String? = nil, entryKind: String? = nil, settledAt: Date? = nil, accountName: String? = nil, project: String? = nil, quantity: Double? = nil, unit: String? = nil, splitTag: String? = nil, taxTag: String? = nil, warrantyUntil: Date? = nil, splitSourceID: UUID? = nil, isOnline: Bool = false, photoFileName: String? = nil, serialNumber: String? = nil, vaultGoalID: UUID? = nil, source: String? = nil, billID: UUID? = nil, taxNote: String? = nil, splitTotal: Double? = nil, splitPeople: Int? = nil) {
        self.id = UUID()
        self.amount = amount
        self.currencyCode = currencyCode
        self.merchant = merchant
        self.date = date
        self.category = category
        self.createdAt = createdAt
        self.latitude = latitude
        self.longitude = longitude
        self.locationName = locationName
        self.cardName = cardName
        self.note = note
        self.entryKind = entryKind
        self.settledAt = settledAt
        self.accountName = accountName
        self.project = project
        self.quantity = quantity
        self.unit = unit
        self.splitTag = splitTag
        self.taxTag = taxTag
        self.warrantyUntil = warrantyUntil
        self.splitSourceID = splitSourceID
        self.isOnline = isOnline
        self.photoFileName = photoFileName
        self.serialNumber = serialNumber
        self.vaultGoalID = vaultGoalID
        self.source = source
        self.billID = billID
        self.taxNote = taxNote
        self.splitTotal = splitTotal
        self.splitPeople = splitPeople
    }
}

extension Transaction {

    /// `unit` 的第一个契约值：**课时卡的「次」**（R-T，2026-08-19）。
    ///
    /// ⚠️ 英文标识符（与 `LedgerEntryKind` 的 rawValue 同族，符合 CLAUDE.md
    /// 「标识符用英文」）；**上屏文案另走 `L("次", "sessions", …)`** ——
    /// 同 `topUp` → 「充值」那条「存的值与印的字不对称」，已在案。
    ///
    /// ⛔⛔ **不做自由 `unit` 输入框**（v1 裁定，三条理由）：
    /// ① `unit` 是自由文本，用户手填会立刻分裂成 `次 / 节 / 堂 / 課 / 次数`；
    /// ② 它是次数的**隐含分桶键** —— 同 `accountName` 折叠键那条教训：分成两桶时
    ///    屏幕上两行长得一模一样、各算一半，而没有任何东西告诉用户发生了什么；
    /// ③ 「只有一档的选择器」在别踩清单上，而单位今天只有一档。
    /// ⚠️ **开放多单位的前置**：`StoredValueBalance` 的桶要先从「账户 × 币种」长成
    /// 「账户 × 币种 × 单位」（与「同一张卡两种币是两行」逐字同一条），
    /// ⛔ 别在没有第三维的情况下先开自由单位。
    static let sessionUnit = "session"

    /// `splitTag` 的首版契约值：**「共享」那一个组**（R-AA，2026-08-19）。
    /// 表单的「共享」开关写它；分组 UI 长出来之前全库只有这一个值。
    /// ⚠️ 英文标识符（同 `sessionUnit` 那条纪律）；上屏文案另走 `L("共享", "Shared", …)`。
    static let sharedSplitTag = "shared"

    /// `taxTag` 的首版契约值：**「报税时要用」**（R-AA，2026-08-19）。
    /// 详情页的「税务相关」开关写它；归年一律按**交易日期**（判据单点
    /// `LedgerExport.taxYear(of:)`，整理页与导出的 CSV 共用它），⛔ 不把年份写进这一格
    /// （日期已经带着年，再存一份就是两份真相）。
    static let taxRelevantTag = "tax"
}
