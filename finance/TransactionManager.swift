// 文件名: TransactionManager.swift
import Foundation
import SwiftData

/// 🏦 交易管理器
struct TransactionManager {
    let context: ModelContext

    /// 这个 manager 的**非数据库副作用**说话的那份 UserDefaults（2026-08-18 轮 R-I 新增）。
    ///
    /// 消费者：分类改名/删除时的 seededNames，以及成功新增一笔后的本地评分计数。
    ///
    /// ⚠️ **必须可注入**（碑：新 UserDefaults 型状态一律带 `(defaults:)`，本仓三处碑文）。
    /// 不注入的话，一条改名单测会去写这台机器 `.standard` 里真实存在的模块状态 ——
    /// 而这台模拟器上刚跑过的 UI 测试真的会在那里留下 `module.tallyCounter.seededNames`。
    /// ⚠️ 写成 `var`（而不是 `let … = .standard`）是**必需的**：`let` + 初值的属性
    /// 不进合成 memberwise init，于是根本注入不进来。
    /// ⚠️ ⛔ 别把别的 UserDefaults 读写往这里搬 —— 它不是「manager 的全局设置入口」，
    /// 它只是「这个写入点的副作用落在哪一份 defaults 上」。
    var defaults: UserDefaults = .standard

    /// 「这一行是逐期确认来的」那句话说给谁听（2026-08-25，结清 §7-79 的 AI 旁路那半条）。
    /// 语义、被否决的另一案、以及为什么只记一个 id，全写在 `RecurringConfirmSignal` 上。
    ///
    /// ⚠️ **必须可注入**，理由与上面 `defaults` 逐字同一条：它是**进程级**共享状态，
    /// 不注入的话每一条调 `logDueTemplate` 的单测都在往全 App 那一份上写
    ///（Swift Testing 默认并行跑，别条测试会看见）。生产调用点一律用默认值。
    /// ⚠️ 同样写成 `var`：`let` + 初值的属性不进合成 memberwise init，根本注入不进来。
    var recurringSignal: RecurringConfirmSignal = .shared

    /// `save()` 那道幂等守卫的时间窗（「同一次记账动作触发两次」必然落在这之内）。
    ///
    /// 提成常量是因为它有**两个**认识它的地方：`save()` 的谓词下界，以及
    /// `importTransaction` 给坏 `createdAt` 编造替代值时的上限 —— 两处各写一个 60
    /// 的话，哪天调窗宽就会留下一半（而留下的那一半会静默地把守卫重新武装起来）。
    static let duplicateGuardWindow: TimeInterval = 60

    /// 备注的入库归一：trim 之后空串折成 nil。**全 App 唯一一份**
    /// （`save` / `updateTransaction` / `importTransaction` 三条写入路径都调它）。
    ///
    /// 为什么必须只有一份：nil 与空串并存会让详情页渲染出一行空白、
    /// 也会把空串行永久留在搜索谓词的 `note != nil` 那张网里（理由写在 `Transaction.note`）。
    static func normalizedNote(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        // v7：用户打的弯引号统一成直引号（iOS 智能标点把 ' 打成 ’，正文字体在英文里把它画成全角；设计层 / L() 也都是直引号）
        return ST.straightQuotes(trimmed)
    }

    // MARK: - 核心功能
    
    /// 一次保存的结果。
    ///
    /// ⚠️ `wasDuplicate` 必须被调用方看见，别再把它咽掉。
    /// 60 秒幂等守卫对「轻点两下 / 快捷指令跑了两次」是对的，但对**手动记账**是错的：
    /// 一分钟内买两杯一模一样的 £2.50 咖啡完全正常，而旧行为是**只记一笔、还报成功**。
    /// 账没了，用户还以为记上了 —— 这是最坏的一种失败。
    struct SaveOutcome {
        let transaction: Transaction
        /// 命中了幂等守卫，返回的是**已经存在**的那一笔，没有新建。
        let wasDuplicate: Bool
    }

    /// 保存交易的测试便捷入口；生产入口用 save 并读取幂等结果。
    @discardableResult
    func saveTransaction(
        amount: Double,
        currency: String,
        merchant: String,
        date: Date = Date(),
        category: String? = nil,
        location: (lat: Double, lon: Double, name: String?)? = nil,
        cardName: String? = nil,
        isAutoRecord: Bool = false,
        note: String? = nil
    ) throws -> Transaction {
        try save(amount: amount, currency: currency, merchant: merchant, date: date,
                 category: category, location: location, cardName: cardName,
                 isAutoRecord: isAutoRecord, note: note).transaction
    }

    /// 保存交易，并**如实告诉调用方是不是撞上了幂等守卫**。
    ///
    /// ⭐ **它提交的是整个 context**（SwiftData 的 `context.save()` 语义，不只这里
    /// insert 的那一行）：调用方在调它**之前**改脏的东西会跟着这一次事务一起落地，
    /// 存不下去时也跟着 `saveOrRollback` 那句 `rollback()` 一起被撤掉。
    /// `logDueTemplate` 的「记一笔账 + 推进到期日」就是靠这条做成原子的 ——
    /// ⛔ 别再为这类「记一笔账，顺带改一处状态」的需求给它加 side-effect 形参。
    /// ⚠️ 唯一的坑：**撞守卫那条路一次 save 都不做**（下面 2.5 那段直接 return），
    /// 想搭这趟车的调用方必须自己认领那条路（`logDueTemplate` 里守卫那一支就是范本）。
    ///
    /// - Parameter allowDuplicate: 用户已经明确表示「就是要再记一笔」时传 true，跳过守卫。
    func save(
        amount: Double,
        currency: String,
        merchant: String,
        date: Date = Date(),
        category: String? = nil,
        location: (lat: Double, lon: Double, name: String?)? = nil, // 支持位置信息
        cardName: String? = nil,
        isAutoRecord: Bool = false,
        allowDuplicate: Bool = false,
        /// 备注（V4）。手动表单传用户自己打的字（一句话记账进表单时，`TransactionDraft.note` 只当这一格的初值）；
        /// Siri / 快捷指令的 `LogSentenceIntent` 直接传 `TransactionDraft.note`（B3-01）。那一格由代码侧
        /// `LedgerSentenceRules.notePrior` 从用户原句原样切出，模型侧 schema 里没有它 ——
        /// 所以模型依旧编不出备注来（理由见 `Transaction.note`）。OCR / 截图 / 刷卡那几条路不传。
        /// ⚠️ 它**不进幂等守卫的谓词**：同一次记账动作触发两次，两次带的备注必然相同，
        /// 加这一维挡不住任何东西，却会让「点了两下、第二下之前手改了一个字」变成两笔账。
        note: String? = nil,
        /// 资金流动档位（V5，`LedgerEntryKind` 的 rawValue）。nil = 普通消费/退款。
        ///
        /// 当前由表单、AA、助手/Siri 与回款写入口传入；普通消费/退款保留 nil。
        /// ⚠️ ⛔ **不进幂等守卫的谓词**（同 note 的理由）：同一次记账动作两次触发带的档位必然相同。
        entryKind: String? = nil,
        /// 「这笔钱回来的时刻」（V5）。nil = 还没回来。语义由 `entryKind` 界定，见 `Transaction.settledAt`。
        settledAt: Date? = nil,
        /// 储值账户名（V5）。⚠️ 与 `cardName`（付款方式）是两件事，见 `Transaction.accountName`。
        accountName: String? = nil,
        /// 项目 / 行程容器（V5 休眠字段）。
        project: String? = nil,
        /// 计量读数（R-T 起由表单与 Siri 写入）。**它不是钱**，⛔ 别让它流进任何金额出口。
        quantity: Double? = nil,
        /// `quantity` 的单位（R-T 起启用）。
        unit: String? = nil,
        /// 共享/分摊标（V7）。nil = 非共享。⛔ 不进幂等守卫（同 note 的理由）。
        splitTag: String? = nil,
        /// 税务标（V7）。nil = 与税务无关。
        taxTag: String? = nil,
        /// 保修到期日（V7）。nil = 没登记过保修。
        warrantyUntil: Date? = nil,
        /// 商户格里装的**不是商户**时传 false（借出借入那条写入路径：那一格是**人名**）。
        ///
        /// ⚠️⚠️ 它挡的是下面第 1 步那道判据的**第二条腿**：「没分类」在那里有**两种**
        /// 表示（`nil` 与哨兵 `"Uncategorized"`），显式传一个哨兵与不传**完全等价** ——
        /// 都会去查一趟商户规则表。而借贷行的分类完全可能就是哨兵
        /// （借出借入页那颗 ＋ 不预选分类，`AddTransactionFormView.canSave` 也不要求分类）
        /// ⇒ 一条用户手写的「张三 → 餐饮」规则会把门 A 那笔还款静默归进餐饮。
        /// ⛔ **默认必须是 true** —— 规则表全靠这一趟用起来。
        consultsMerchantRules: Bool = true,
        presetID: UUID? = nil,
        splitSourceID: UUID? = nil,
        /// 这一笔从哪条路进来的（`ReceiptSource`：`shortcut` / `ocr` …）。nil = 不写（别的调用点一个字节没动）。
        /// ⛔ 不进幂等守卫的谓词（同 note 的理由）：同一次记账动作触发两次，来源必然相同。
        source: String? = nil
    ) throws -> SaveOutcome {
        let merchant = ST.straightQuotes(merchant)   // v7：商户名里的弯引号统一成直引号（Nando’s → Nando's）

        // 0. 校验金额。放在这里而不是各个 intent 里，因为这是唯一的写入口 ——
        //    只改某一个 intent 会漏掉其他路径。
        //    NaN 尤其危险：它会让 TransactionDraft.toJson() 抛错，draftCache 静默变 nil，
        //    第二次 perform 于是重跑一遍 AI —— 用户确认的和最终存进去的不是同一笔。
        //    负数是退款/收入（§0.8 ①），合法；0 依旧非法 —— 一笔 0 元的账没有信息量，
        //    多半是解析失败的产物。
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else {
            throw LedgerIntentError.invalidAmount
        }

        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)

        // 0.5 币种归一：trim + 大写。
        //
        // 为什么必须在这里做：`monthTotals` 是拿**原始字符串**按 `currencyCode` 分组的，
        // 于是 `GBP` / `gbp` / `GBP `（尾空格）会被分成**三组**；而
        // `(1234.5).formatted(.currency(code:))` 对 `GBP` 和 `gbp` 渲染**逐字节相同** ——
        // 概览卡上会堆出两行一模一样的「£…」，用户完全无从判断发生了什么。
        // 四条写入路径原来只有 `updateTransaction`/`addTemplate`/`updateTemplate` 归一，
        // `save()` 和导入没有（`merchantCurrencyHistory` 反倒记得 `.uppercased()`，
        // 佐证这是漏而不是设计）。可达性走导入：磁盘 JSON 可手改、也可能来自别的版本，
        // 小写币种的模板经 `logDueTemplate` → `save()` 原样落库，而「待付」那边
        // 又把它归一成大写 —— 同一个模板在两个数字里用两种币种键。
        //
        // ⛔ 只做大小写/空白归一，**不做**「非 ISO 码就回落本币」：非 ISO 码也可能是
        // 用户真的在用的记账单位，改写它是**静默篡改一笔账的币种**，比多一行严重得多。
        // 只有**空串**值得兜底 —— 空币种渲染成裸的 `1234.5`（无符号、无分组、无两位小数），
        // 那个东西谁也读不懂。
        let trimmedCurrency = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let cleanCurrency = trimmedCurrency.isEmpty ? HomeCurrency.current : trimmedCurrency

        // 1. 确定分类：优先使用传入的，否则查规则
        // ⚠️ 「没分类」在这里有**两种**表示（nil 与哨兵 `Uncategorized`）——⛔ 别只判 nil。
        // ⚠️ `consultsMerchantRules` 那道闸：商户格里装的不是商户时（借出借入 = 人名），
        //    这一趟必须整个不跑，否则一条人名规则会静默改写分类（碑在那个形参上）。
        var finalCategory = category
        if consultsMerchantRules, finalCategory == nil || finalCategory == "Uncategorized" {
            finalCategory = suggestCategory(for: cleanMerchant)
        }

        // 大小写折叠：命中已有分类（"food" → "Food"）时沿用已有拼写。
        let actualCategory = canonicalCategoryName(finalCategory ?? "Uncategorized")

        // 2. 确保分类标签存在
        // v7：进账 / 借还 / 存取（entryKind != nil）不属于任何店，⛔ 不给它们建店表行——
        // 否则 "salary" / "Bank" 会变成街上的店、进 ShopNaming.resolve 和掌柜的分类词表（E2 发现，总控 2026-11-09）。
        if entryKind == nil { ensureCategoryExists(name: actualCategory) }

        // 2.5 幂等：挡掉短时间内的重复记账。
        //
        // 「轻点背面两下」天然容易触发两次，而且在失败信息不可见的年代
        // 用户不确定有没有成功时会再点一次。列表页不显示日期，事后根本
        // 分辨不出来哪两笔是重复的。
        // 币种这一维不能漏 —— 否则 GBP 12.30 和 CNY 12.30 会被判成重复。
        //
        // ⚠️ 锚点是 `createdAt`（记账时刻），不再是交易日期（§0.8 ⑧）。
        // 守卫的本意是「同一次记账动作触发两次」，而同一次动作的两次触发
        // 必然发生在几十秒内 —— 印刷日期判断不了这件事：以前锚在 date 上，
        // 同一天两杯同价咖啡（OCR 印刷日期相同）第二杯会被静默吞掉。
        // 「同一天」保留为辅助条件：同一次动作携带的交易日期必然相同，
        // 而「相册里连续补记不同天的同价消费」「周期账连续确认两期」
        // 日期必然不同 —— 没有这一维它们会被误杀。
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? date.addingTimeInterval(86400)
        let now = Date()
        let createdWindow = now.addingTimeInterval(-Self.duplicateGuardWindow)
        // ⚠️ 幂等谓词的币种一维必须用归一后的值：拿原始串比时，
        //    「同一次动作触发两次」只要两回传进来的大小写不同就判成不重复。
        let dupPredicate = #Predicate<Transaction> { existing in
            existing.merchant == cleanMerchant
                && existing.amount == amount
                && existing.currencyCode == cleanCurrency
                && existing.createdAt >= createdWindow
                && existing.date >= dayStart
                && existing.date < dayEnd
        }
        var dupDescriptor = FetchDescriptor<Transaction>(predicate: dupPredicate)
        dupDescriptor.fetchLimit = 1
        if !allowDuplicate, let duplicate = try? context.fetch(dupDescriptor).first {
            // 把已有那笔还回去，**并且明确标出这是重复**。
            // 以前这里只 return duplicate，调用方照常显示「已保存」——
            // 于是手动连记两杯一样的咖啡，第二杯静默消失还报成功。
            return SaveOutcome(transaction: duplicate, wasDuplicate: true)
        }

        // 3. 创建交易。createdAt = 当前时刻（记账时刻），与交易日期无关。
        let transaction = Transaction(
            amount: amount,
            currencyCode: cleanCurrency,
            merchant: cleanMerchant,
            date: date,
            category: actualCategory,
            latitude: location?.lat,
            longitude: location?.lon,
            locationName: location?.name,
            cardName: cardName ?? (isAutoRecord ? "AI自动记账" : nil),
            createdAt: now,
            note: Self.normalizedNote(note),
            // V5 六格。⚠️ 档位与单位走**同一条 trim + 空串折 nil** 的归一
            //（`LedgerEntryKind.normalized`），理由与 note 逐字相同：nil 与空串并存
            // 会让「这一笔是不是充值」在库里有两种表示，而判据只认得其中一种。
            // ⛔ 不认识的档位串**原样保住**（不折成 nil）—— 抹掉它才是真丢数据。
            entryKind: LedgerEntryKind.normalized(entryKind),
            settledAt: settledAt,
            accountName: LedgerEntryKind.normalized(accountName),
            project: LedgerEntryKind.normalized(project),
            // 非有限的读数一律折成 nil：`quantity` 不进任何算术闸门（它不是钱、没有
            // `amount != 0` 那道 guard），NaN 落库之后每一个读它的地方都要自己防一次。
            quantity: (quantity?.isFinite ?? false) ? quantity : nil,
            unit: LedgerEntryKind.normalized(unit),
            // V7 三格（R-AA）：同一条 trim + 空串折 nil 的归一。
            splitTag: LedgerEntryKind.normalized(splitTag),
            taxTag: LedgerEntryKind.normalized(taxTag),
            warrantyUntil: warrantyUntil,
            splitSourceID: splitSourceID,
            source: source
        )

        if let presetID {
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == presetID })
            descriptor.fetchLimit = 1
            if try context.fetch(descriptor).isEmpty { transaction.id = presetID }
        }
        context.insert(transaction)
        // 规则「用过 N 次」（57 屏）：这是一张**新落库**的店里小票（撞幂等守卫的上面已经 return 了），
        // 它的店恰好是商家规则指向的那家（`ruleThatPlaced`）⇒ 那条规则用过一次，和小票同一次 save 落库。
        // 判的是「存下的店 == 规则此刻指向的店」：刷卡 / 一句话 / 截图记账三条路都落到这里，分类传没传进来都一样判；
        // 用户在确认前换成别家 ⇒ 对不上 ⇒ 不数。⛔ 借还的人名（`consultsMerchantRules == false`）和进账 / 充值 / 存入等档位不是店里的小票，不数。
        if consultsMerchantRules, transaction.entryKind == nil || transaction.entryKind == LedgerEntryKind.reimbursable.rawValue,
           let rule = ruleThatPlaced(merchant: cleanMerchant, in: actualCategory) {
            bumpRuleHit(rule)
        }
        // ⚠️ 走 `saveOrRollback` 而不是裸 `save()`：存不下去时这条 pending insert
        // 必须一起丢掉。留着它 = @Query 驱动的账单页已经多出一行，而下一次任何成功的
        // save（改一条规则、记下一笔）都会把这笔「报了失败的账」冲进库（碑在 `saveOrRollback`）。
        try saveOrRollback()

        // 自动快照：数据落盘成功后调度一次最新备份（后台串行队列 + latest-wins，
        // 失败静默，见 LedgerAutoBackup）—— 同步路径上只剩 widget 快照的毫秒级成本。
        LedgerAutoBackup.write(context: context)

        // v7（P0-A）：1.0 在这里给 App Store 评分提示计数（`ReviewPromptStore`），评价功能已砍、整行删除。
        return SaveOutcome(transaction: transaction, wasDuplicate: false)
    }

    // MARK: - 导入（§0.8 ④，合并语义见 LedgerImport.swift 文件头）

    /// 把一份备份快照合并进本机账本。幂等：重复导入同一份文件零副作用。
    ///
    /// 与 save() 的分工：save() 是「记账动作」入口 —— 生成新 id、走 60 秒幂等守卫；
    /// 导入不是重复记账动作，它要**保留原 id/createdAt/全部字段**、绕过守卫
    /// （否则备份里相隔几秒的两笔合法交易会被误吞），但**不绕过**金额/商户校验 ——
    /// 坏行跳过并计数，绝不让一行坏数据毁掉整次导入。
    @discardableResult
    func importSnapshot(_ snapshot: LedgerSnapshot) throws -> LedgerImportResult {
        var result = LedgerImportResult()

        // 分类索引在循环外**一次**建成（§B 导入 O(N)，2026-08 实测轮）：
        // 下面三个循环里全部的折叠/建分类都查它、更新它，循环内零分类表 fetch。
        // 原来每行交易两三趟全表 fetch（canonicalCategoryName + ensureCategoryExists）
        // 在带上万 pending inserts 的 context 上是 O(N²) 的根 —— 20k 恢复实测 8.7 分钟。
        // 口径未变分毫：折叠还是同一份 foldToCanonical，新建分类立即进索引
        // （承接旧实现「fetch 看得见 pending inserts」的防重复语义）。
        var categoryIndex = categoryFoldIndex()

        // 0. 分类先行：把备份里的分类词表补齐。走大小写折叠，
        //    绝不制造 "Food"/"food" 并存行。
        for name in snapshot.categories {
            ensureCategoryExists(name: name, index: &categoryIndex)
        }

        // 1. 交易：按 id 去重。个人规模几百行，全量取 id 集合一次比对完全够用。
        var existingIDs = Set(
            ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.id))
        for entry in snapshot.transactions {
            switch importTransaction(entry, existingIDs: &existingIDs,
                                     categoryIndex: &categoryIndex) {
            case .added:   result.transactionsAdded += 1
            case .skipped: result.transactionsSkipped += 1
            case .bad:     result.transactionsBad += 1
            }
        }

        // 2. 规则：本机已有**任何一条会命中这个商户**的规则就跳过 ——
        //    导入永不覆盖本机现有规则（本机的规则是「现在的你」纠正过的，
        //    比备份里那份旧判断新）。
        //
        // ⚠️ **判据必须与读取口径一致**（和 `upsertRule` 那块碑同一条教训）。
        // 这里原来是 `merchantKeyword` **精确且大小写敏感**的比对，而读取走
        // `matchingRule` 的三级归一化 —— 于是「永不覆盖本机」这句承诺是假的：
        // 本机有 `Tesco → 日用`、备份里那条 `Tesco Stores → 餐饮` 精确比对不上，
        // 照常插进来，此后 `TESCO STORES 3421` 走第二级归一化命中的是**备份那条**，
        // 本机的规则再也轮不到。更常见的是大小写/标点变体：`TESCO` / `tesco` /
        // `Tesco.` 三条会一起挤进来，再靠第三级「取最长键」系统性压过本机短键。
        // 用户**删掉的错规则**还会靠这条路从旧备份里复活并夺权（删除没有墓碑）。
        //
        // ⚠️ 判据只能拿**导入开始前**的本机规则（`preexisting` 快照）来判，
        // 循环里绝不更新它。否则「重装后首次恢复备份」这个最主要的场景会被打坏：
        // 空账本导入含 `Tesco` + `Tesco Express` 的备份时，第二条会被**刚刚由同一份
        // 备份插进去的第一条**判成冲突丢掉 —— 那两条都是用户自己的规则，
        // 「冲突时本机赢」在这里根本不适用。
        // 同一份文件里的完全重复行改由 `insertedKeywords` 按精确 keyword 挡住（保住幂等）。
        //
        // 顺带：快照 + 纯函数 = CategoryRule 全表**只 fetch 一次**；
        // 逐条调 `matchingRule` 则是每条备份规则各来一遍 `allRules()`，O(N²) 次 fetch。
        let preexisting = allRules()
        var insertedKeywords = Set(preexisting.map(\.merchantKeyword))
        for rule in snapshot.rules {
            let keyword = rule.merchantKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            let category = Self.foldToCanonical(rule.category, in: categoryIndex)
            guard !keyword.isEmpty, Self.isMeaningfulCategory(category) else {
                result.rulesBad += 1
                continue
            }
            if let clash = Self.match(keyword, in: preexisting) {
                result.rulesSkipped += 1
                // 把丢掉的那条**说出来**：判据本身是对的（见上），但它一直是**静默**的 ——
                // 本机有 `Tesco` 时，备份里用户自己的 `Tesco Express` 会被判成冲突丢掉，
                // 而回执只说「跳过 N 条」。用户连丢了什么都不知道，也就无从去规则页重建。
                //
                // ⚠️ 但**分类也一样时不点名**。最常见的一次导入是「恢复自己的备份」，
                // 那时本机每一条规则都会撞上备份里一模一样的自己 —— 回执于是点名叫用户
                // 「去『分类规则』里手动补」一条**本机已经有**的规则，照做只会看到它已经在那儿。
                // 口径与手写路径的 `ruleConflict` 对齐：那边对同键同类明确 return `.noConflict`，
                // 注释写着「分类也一样时保存什么都不会变，拦一下只是噪音」。同一件事不该两条路两套判据。
                // ⚠️ 这里比 `ruleConflict` 松一格（那边还要求**同键**，这里只比分类）：
                // 差别只出现在模糊命中（本机 `Tesco → 日用` 吃掉备份 `Tesco Express → 日用`）——
                // 而那种情况下丢掉的那条**给出的答案与本机那条逐字相同**，说它「丢了」没有可行动的含义。
                // ⛔ 判据本身**一个字没放宽**：`match` 命中就照旧跳过、照旧计进 `rulesSkipped`。
                //    放宽它会重开「用户删掉的错规则从旧备份复活并夺权」那个洞（删除没有墓碑）。
                if Self.foldToCanonical(clash.category, in: categoryIndex) != category {
                    result.rulesSkippedKeywords.append(keyword)
                }
                continue
            }
            guard insertedKeywords.insert(keyword).inserted else {
                result.rulesSkipped += 1
                continue
            }
            context.insert(CategoryRule(merchantKeyword: keyword, category: category))
            ensureCategoryExists(name: category, index: &categoryIndex)
            result.rulesAdded += 1
        }

        // 3. 模板：按 id 去重；校验口径与 addTemplate 一致（备份文件可能被手改过）。
        var existingTemplateIDs = Set(allTemplates().map(\.id))
        for t in snapshot.templates {
            guard !existingTemplateIDs.contains(t.id) else {
                result.templatesSkipped += 1
                continue
            }
            let cleanMerchant = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanMerchant.isEmpty,
                  t.amount.isFinite, t.amount != 0, abs(t.amount) < 1e12,
                  RecurringTemplate.validPeriods.contains(t.period) else {
                result.templatesBad += 1
                continue
            }
            let cleanCategory = Self.foldToCanonical(t.categoryName ?? "", in: categoryIndex)
            // 币种与 save()/addTemplate 同一条归一（trim + 大写，空串兜底本币）——
            // 导入侧原来原样落库，同一个模板于是在「待付」（那边归一）和
            // 「已花」（走 save()）两个数字里用两种币种键。⛔ 空币种不算坏行、不丢账。
            let trimmedCurrency = t.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let template = RecurringTemplate(
                merchant: cleanMerchant,
                amount: t.amount,
                currency: trimmedCurrency.isEmpty ? HomeCurrency.current : trimmedCurrency,
                categoryName: cleanCategory.isEmpty ? nil : cleanCategory,
                period: t.period,
                nextDueDate: t.nextDueDate,
                isActive: t.isActive,
                // 备份里没有 anchorDay（v2 及更早）时由解码侧按 nextDueDate 的日号回填，
                // 口径与数据库 V2→V3 迁移完全一致 —— 见 LedgerExport.Template。
                //
                // ⚠️⚠️ **越界值必须回填，不能原样落库**（2026-08-14 审计）：这里原来写的是
                // `anchorDay: t.anchorDay`，是 anchorDay 五个写入点里**唯一**不校验的一个
                //（另外四个：`addTemplate` 走 `anchorDay(of:)`、`updateTemplate` 走
                // `anchorDay(of:keeping:)`、`SharedModelContainer` 的 V2→V3 迁移、
                // `LedgerExport.Template` 的 v1/v2 解码回填 —— 四个都只产出 1...31）。
                // 手改过的备份里一个 `"anchorDay": 9999` 落库后，
                // `applyAnchorDay` 的 `min(anchorDay, 当月天数)` 会把它变成**粘性月末** ——
                // 而 `advanceDueDate` 的 ⛔ 注释白纸黑字否决过那个行为
                //（「它会把一个真实存在的每月 28 号模板静默升格成月末」）；
                // `0` 则让模板退回「撞一次短月永久掉一级」的老病。
                // 连带的隐身：`RecurringTemplatesView` 的 `(1...31)` 守卫会让越界模板
                // 在列表上**不显示日号**，用户看不出它坏了。
                // ⛔ 不计成 `templatesBad`：模板本身（商户/金额/周期/到期日）全是好的，
                // 为一个可以按 nextDueDate 重算出来的派生字段丢掉整条模板不成比例。
                anchorDay: (1...31).contains(t.anchorDay)
                    ? t.anchorDay
                    : Self.anchorDay(of: t.nextDueDate),
                // 档位（V6）：与 `importTransaction` 那一格逐字同一条纪律 ——
                // **只归一、⛔ 不校验值域**。一份来自更新版本的备份可能带着这里还不认识的
                // 档位串（比如某天真的开了 `reimbursable`），把它折成 nil 才是真丢数据；
                // 而不认识的串在 `LedgerEntryKind.counts` 那里的下场是**计入合计**
                //（= 退回 R-L 之前的行为），失败方向已经在那块碑上选好了。
                entryKind: LedgerEntryKind.normalized(t.entryKind),
                // 卡名（V8）：同上那条纪律 —— **只归一、⛔ 不校验**。
                // ⚠️ ⛔ 尤其别在这里「顺手」清掉「有卡名但档位不是充值」的组合：
                //    那种模板在表单上落进**兜底格**（原样显示、保存不改写），
                //    而这里替它做主 = 一次没人要求过的写入（同 `LedgerEntryKind.normalized`
                //    那条「不认识的串原样保住」的失败方向）。
                accountName: LedgerEntryKind.normalized(t.accountName))
            template.id = t.id   // 保留原 id —— 下次导入据此去重
            context.insert(template)
            existingTemplateIDs.insert(t.id)
            result.templatesAdded += 1
        }

        // ⚠️ 走 `saveOrRollback`：整次导入只有**这一次** save，失败时那批 pending inserts
        // 必须一起丢掉。留着它们更坏 —— 上面 `existingIDs` 那趟 fetch **看得见 pending inserts**
        //（本函数开头那段注释自己写着这件事），于是重试导入同一份文件会把上一次没落库的行
        // 全部认成「已存在，跳过」，结果是一次报了失败的导入再也导不进来。
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return result
    }

    /// 导入单笔交易的三种下场。
    private enum ImportRowOutcome { case added, skipped, bad }

    /// 导入单笔交易：id 已存在 → 跳过；校验不过 → 坏行；否则**原样**插入
    /// （保留原 id、createdAt、位置、卡名 —— 恢复出来的账必须和备份时一模一样）。
    /// `categoryIndex` 是 `importSnapshot` 循环外建好的分类索引（§B 导入 O(N)）——
    /// 这里每行的折叠/建分类只碰它，⛔ 别在这条每行都走的路径上加任何 fetch。
    private func importTransaction(_ entry: LedgerSnapshot.Entry,
                                   existingIDs: inout Set<UUID>,
                                   categoryIndex: inout [String: String]) -> ImportRowOutcome {
        guard !existingIDs.contains(entry.id) else { return .skipped }

        // 金额口径与 save() 一致；商户为空是 save() 允许的合法状态，导入必须收下 ——
        // 丢账比丢名字严重。
        //
        // 这里原来还要求商户非空，比 save() **更严** —— 而 save() 那道 guard 从来只校验金额，
        // 空商户照常入库（AI 整条失败退到 `DraftAudit.heuristicDraft` 时，
        // OCR 前几行捞不到店名就是空串）。两侧口径不一致的后果是**导出/导入往返静默删账**：
        // 落库时收下的账，重装恢复备份时被判成坏行丢掉，用户只看到「坏行跳过 N」。
        //
        // ⛔ 别改成折成 "Unknown" 之类的哨兵值（§0 坑⑨ 那一族的新变种）。空商户今天安全靠两道：
        // AI / OCR 那条路的第一道是 `DraftAudit.isUnusableMerchant` → `blocksRuleLearning` →
        // `DraftEditSession.ruleIntent` 给 `.none`（根本不学）；`learnRuleIfAbsent` / `upsertRule`
        // 的 `!cleanName.isEmpty` 是第二道（规则页、能力注册表这些直调方也靠它）。
        // "Unknown" 过得了 `isUnusableMerchant`，折成它两道一起失守 —— 学出一条
        // `Unknown → 某AI猜的分类`，此后**每一笔认不出商户的账都被自动归成那一类**。
        // 下游对空商户已经全部做了跳过处理（`merchantBuckets` / `matchingRule` /
        // `merchantCurrencyHistory` / 表单常用胶囊），空串原样存最安全；
        // 「没有标题的一行账」由**显示层**兜底（列表页/详情页渲染成「未知商户」）。
        let cleanMerchant = entry.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard entry.amount.isFinite, entry.amount != 0, abs(entry.amount) < 1e12
        else { return .bad }

        // 「记账时刻」的合理性校验（2026-08-14 审计）。
        //
        // 为什么必须有：`createdAt` 不是内容，是元数据，而它同时是 `save()` 那道
        // 幂等守卫的**唯一时间锚**（`existing.createdAt >= now - duplicateGuardWindow`）。
        // 一条 createdAt 落在未来的记录会让那个谓词**恒成立** —— 此后用户每记一笔
        // 同商户同金额同币种同日的**真实新消费**，都会被判成「刚刚记过一笔一样的」，
        // 拿回旧那一笔、新账不入库。守卫对金额有三道红线（isFinite / != 0 / < 1e12），
        // 日期这一维原来一道都没有。
        // 可达性：手改的备份，或时钟异常的设备导出的文件。
        //
        // 三条规矩：
        // ① **合法的过去值一个字不动** —— 恢复出来的账必须和备份时一模一样；
        // ② 坏值（未来 / 非有限）按 **v1 口径回填交易日期**（缺 createdAt 的 v1 文件
        //    与数据库 V1→V2 迁移都是这么做的，见 `LedgerImport` 文件头）；
        // ③ 回填出来的值再**压到幂等窗之外**：我们是在**编造**一个值，
        //    编出一个会武装守卫的值等于编出一个 bug。⚠️ 这一道只作用于②那条路 ——
        //    绝不去动用户备份里真实存在的时刻。
        // ⛔ 只管 `createdAt`，**不动 `entry.date`**：交易日期是用户的内容
        //（补记一笔未来的账是合法的），改它才是静默篡改。
        // ⛔ 也不计成坏行：这一笔的金额/商户/日期全好，为一个元数据丢账不成比例。
        let importedAt = Date()
        let fabricationCeiling = importedAt.addingTimeInterval(-Self.duplicateGuardWindow)
        let createdAt: Date = {
            if entry.createdAt.timeIntervalSinceReferenceDate.isFinite,
               entry.createdAt <= importedAt { return entry.createdAt }
            guard entry.date.timeIntervalSinceReferenceDate.isFinite else { return fabricationCeiling }
            return min(entry.date, fabricationCeiling)
        }()

        // 分类走大小写折叠；折叠出空串（备份里就是空）退回哨兵值。
        let folded = Self.foldToCanonical(entry.category, in: categoryIndex)
        let category = folded.isEmpty ? "Uncategorized" : folded
        ensureCategoryExists(name: category, index: &categoryIndex)

        // 币种与 save() 同一条归一（trim + 大写，空串兜底本币）：导入原来原样落库，
        // 于是备份里的 `gbp` / `GBP ` 会在 `monthTotals` 里各占一行，
        // 而它们渲染出来和 `GBP` 逐字节相同 —— 概览卡堆出两行一模一样的「£…」。
        // ⛔ 非 ISO 码原样保留（那可能是用户真的在用的单位，改写它是静默篡改）。
        let trimmedCurrency = entry.currencyCode
            .trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // v7 S3 两格（别人付的 AA 的一共 / 几个人）：同有同无；缺一格或坏值（NaN、≤ 0、人数不在 2…50）两格都折 nil。
        let splitFacts = OwedShareFacts.normalized(total: entry.splitTotal, people: entry.splitPeople)
        let transaction = Transaction(
            amount: entry.amount,
            currencyCode: trimmedCurrency.isEmpty ? HomeCurrency.current : trimmedCurrency,
            merchant: cleanMerchant,
            date: entry.date,
            category: category,
            latitude: entry.latitude,
            longitude: entry.longitude,
            locationName: entry.locationName,
            cardName: entry.cardName,
            createdAt: createdAt,
            // 备注原样收下（同 trim + 空串折 nil 那条唯一归一）——
            // 备份里没有这一列的旧文件解出来就是 nil，正是「那时候没有备注」的真值。
            note: Self.normalizedNote(entry.note),
            // V5 六格：与 `save()` 同一条归一。
            // ⚠️⚠️ **不认识的 `entryKind` 串一律原样落库**（`normalized` 只 trim、不校验值域）：
            // 一份来自更新版本的备份可能带着这里还没有的档位，把它折成 nil 等于
            // **替未来的自己删数据** —— 用户升回新版本时那一档就该回来。
            // 它在本版本里的行为由 `LedgerEntryKind.counts` 兜底（不认识 = 计入合计 =
            // R-L 之前的行为），失败方向是「多说一笔」而不是「少说一笔」。
            entryKind: LedgerEntryKind.normalized(entry.entryKind),
            settledAt: entry.settledAt.flatMap {
                // 坏时刻（NaN/∞）折成 nil。⛔ 不照 `createdAt` 那样编造替代值：
                // `createdAt` 必须有值（它是幂等守卫的锚），而「这笔钱回来的时刻」
                // 本来就允许没有 —— nil 是它现成的、诚实的空值。
                $0.timeIntervalSinceReferenceDate.isFinite ? $0 : nil
            },
            accountName: LedgerEntryKind.normalized(entry.accountName),
            project: LedgerEntryKind.normalized(entry.project),
            quantity: (entry.quantity?.isFinite ?? false) ? entry.quantity : nil,
            unit: LedgerEntryKind.normalized(entry.unit),
            // V7 三格（R-AA）：同一条归一 —— trim、空串折 nil、值不校验（不认识的
            // splitTag/taxTag 原样保住，同 entryKind 那条「别替未来的自己删数据」）。
            splitTag: LedgerEntryKind.normalized(entry.splitTag),
            taxTag: LedgerEntryKind.normalized(entry.taxTag),
            warrantyUntil: entry.warrantyUntil.flatMap {
                $0.timeIntervalSinceReferenceDate.isFinite ? $0 : nil
            }, splitSourceID: entry.splitSourceID,
            splitTotal: splitFacts.total, splitPeople: splitFacts.people)
        transaction.id = entry.id   // init 生成的新 id 换回原 id —— 这就是幂等合并的键
        context.insert(transaction)
        existingIDs.insert(entry.id)   // 同一份文件里的重复行也只进一次
        return .added
    }
    
    // MARK: - 规则与分类管理
    
    /// 把商户名归一化成可比较的键。
    ///
    /// 银行流水里的商户名带一堆噪音：`TESCO STORES 3421`、`AMZNMktplace*A1B2C`、
    /// `STARBUCKS  #472`。原来是全字符串精确相等，这些**永远**命中不了
    /// 用户手工建的 `Tesco` 规则 —— 「分类闭环」这个卖点因此基本失效。
    static func normalizeMerchant(_ raw: String) -> String {
        var s = raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                            locale: .current)
        // 撇号直接删掉而不是变空格，否则 SAINSBURY'S 会变成 "sainsbury s"，
        // 跟用户建的 "Sainsburys" 规则对不上。（实测过。）
        s = s.replacingOccurrences(of: "'", with: "")
             .replacingOccurrences(of: "\u{2019}", with: "")
        // 去掉尾部的门店号/流水号：#472、3421、*A1B2C
        s = s.icuReplacingOccurrences(of: #"[#*][A-Za-z0-9]+"#, with: " ", options: .regularExpression)
        s = s.icuReplacingOccurrences(of: #"\b\d{3,}\b"#, with: " ", options: .regularExpression)
        // 标点归一成空格，再压缩连续空白
        s = s.icuReplacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespaces)
                .icuReplacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    /// 根据商户名查找建议分类。
    ///
    /// 分三级匹配，先精确后模糊。规则表规模是「你手动纠正过的商户数」——
    /// 几十到几百行，全量取出来在 Swift 侧比对完全够用，也就绕开了
    /// #Predicate 不能调任意函数的限制。
    ///
    /// 命中的规则指向一家**关着的店**时当没命中（下一版 · POST-1.0 7.9；`openShopRule(for:)`，在 `TransactionManager+Shops.swift`）：
    /// 保存 / 改账 / 银行与固定账单没给店名的那几条路都经这里，不再把小票悄悄记进一家招牌收起来的店，落「没分类」（屏上是「其他」）。
    func suggestCategory(for merchant: String) -> String {
        openShopRule(for: merchant)?.category ?? "Uncategorized"
    }

    /// 三级匹配的**唯一**实现：返回**是哪一条规则**命中了这个商户。
    ///
    /// 以前只有 `suggestCategory` 返回一个字符串，于是 App 里无法回答
    /// 「这笔账**为什么**被归成这类」—— 用户看到分类错了，却看不到、也改不到
    /// 那条导致它出错的规则，只能一笔一笔手工纠正，而规则继续错下去。
    /// 规则表是这个 App 唯一「成本随时间增长」的地方，它必须是可见、可改的。
    func matchingRule(for merchant: String) -> CategoryRule? {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }

        // 精确命中走数据库侧的快路径（fetchLimit 1，不把规则表整个读进内存）。
        // 后两级要归一化，#Predicate 调不了任意函数，只能全量取出在 Swift 侧比。
        var exact = FetchDescriptor<CategoryRule>(
            predicate: #Predicate<CategoryRule> { $0.merchantKeyword == cleanName }
        )
        exact.fetchLimit = 1
        if let hit = try? context.fetch(exact).first { return hit }

        return Self.match(cleanName, in: allRules())
    }

    /// 三级判据的**唯一**实现：在**给定的一组规则**里找命中 `merchant` 的那一条。
    ///
    /// 为什么要吃一个规则数组而不是直接读库：`importSnapshot` 的规则合并要拿
    /// 「导入开始前的本机规则快照」当冲突判据（理由见那里的注释），它需要的正是
    /// 同一套三级口径、但**作用在一个它自己指定的集合上**。抽成纯函数之后，
    /// 「读取时怎么命中」和「导入时算不算冲突」共用同一份代码 ——
    /// 这两处口径一旦分家，「永不覆盖本机」就会变成一句假话（那正是它分过的家）。
    ///
    /// 顺序即优先级：① 精确相等 → ② 归一化相等 → ③ 归一化包含（取最长键）。
    /// 传入顺序决定同级并列时谁赢，调用方一律传 `allRules()`（按 keyword 升序，确定）。
    static func match(_ merchant: String, in rules: [CategoryRule]) -> CategoryRule? {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }

        // 1. 精确命中（老行为，最快）
        if let hit = rules.first(where: { $0.merchantKeyword == cleanName }) { return hit }

        // 2. 归一化后比对
        let target = normalizeMerchant(cleanName)
        guard !target.isEmpty else { return nil }

        let normalized = rules
            .map { (rule: $0, key: normalizeMerchant($0.merchantKeyword)) }
            .filter { !$0.key.isEmpty }

        if let hit = normalized.first(where: { $0.key == target }) { return hit.rule }

        // 3. 包含匹配。取**最长**的那条规则键，避免短键（"co"）误伤。
        //
        // ⚠️ **长度下限要卡在「短的那一侧」，两个方向各一次。** 这里的包含是**双向**的
        //    （规则键含商户名 / 商户名含规则键），而下限原来只卡 `hit.key.count >= 3` ——
        //    在 `key.contains(target)` 那个方向上，卡的是**长的那一串**，等于没卡。
        //    后果不是「多命中一条无关规则」，是**静默错账**：商户框逐字输入必经的
        //    1~2 字前缀会去撞规则键的任意子串 —— 打 `Lidl` 的第一下 `l`、第二下 `li`
        //    都被 `netflix`（含 `l`、含 `li`）捞走，胶囊条当场跳到「订阅」，
        //    而用户此刻正盯着商户框、分类条多半还压在键盘下面（实测落库 `Lidl|30.0|EUR|订阅`）。
        //    真正的证据长度是**两串里短的那一条**（重叠部分不可能比它长），所以判据是 min。
        // ⛔ 别改成「只在 `target.contains(key)` 一个方向上匹配」：`key.contains(target)`
        //    是「本机有 `Tesco Express`、用户打 `Tesco`」这条真实路径，删掉它会让规则失效。
        // ⚠️ 同一条纪律在 OPTIMIZATION §0.22-⑥ 已经写过一次（「双向子串匹配会让规则
        //    『Pret』吃掉商户『Pretty Nails』」）—— 那是 3 字对 3 字，本条是 1 字对 7 字。
        let contained = normalized
            .filter { target.contains($0.key) || $0.key.contains(target) }
            .max { $0.key.count < $1.key.count }
        if let hit = contained, min(hit.key.count, target.count) >= 3 { return hit.rule }

        return nil
    }

    /// 把一堆商户名按「同一家店」分桶，返回 `原始商户名 → 桶键` 的映射。
    ///
    /// **为什么需要它**：常用胶囊（`AddTransactionFormView`）和分析页商户 Top5
    /// （`AnalysisView`）原来各自按**原始字符串**分组，于是 `amazon.co.uk` /
    /// `Amazon.co.uk` / `Amazon` 是三家店 —— 前者吃掉 Top5 里的三格（而胶囊条是
    /// 整条手动流程里唯一能零打字的东西），后者让「消费最多」数错。
    ///
    /// 光用 `normalizeMerchant` 不够：它把 `amazon.co.uk` 归一成 `amazon co uk`、
    /// 把 `Amazon` 归一成 `amazon`，两者**不相等**，得再合并一次才行。
    ///
    /// ⚠️ **合并条件比 `matchingRule` 第三级更严**：那里是任意方向的子串包含，
    /// 这里要求短的那个是长的那个的**词边界前缀**（`k == rep` 或 `k` 以 `rep + " "` 开头）。
    /// 理由是两处的错误代价不同 —— 规则表里合错了用户看得见也删得掉（分类规则页），
    /// 而图表里合错了是**静默**的：桶键会一路带进分析页的钻取，点进去也看不出被并了谁。
    ///
    /// 两道闸门各挡一类错，缺一不可：
    /// · **前缀而不是子串包含**：子串包含会把 `H&M`（归一成 `h m`）
    ///   和 `Fresh Market`（`fres·h m·arket`）合成一家店，前缀不会。
    /// · **词边界而不是裸前缀**：裸前缀会把**不相干的店合成一家** ——
    ///   实测反例（61 条真实欧洲商户写法的语料，裸前缀 24 桶 / 词边界 34 桶，
    ///   10 组差异**全部**是「裸前缀合错、词边界拆对」）：
    ///   `Spar` 吃掉 `Sparkasse`（超市吞银行）、`Coop` 吃掉 `Coopers Bar`
    ///   （Coop 是瑞士第一大超市）、`Aldi`+`Aldino Pizzeria`、`Amazon`+`Amazonia Restaurant`、
    ///   `Apple`+`Applebee's`、`Boots`+`Bootsale Cafe`、`Ikea`+`Ikeadesign`、
    ///   `Lidl`+`Lidlington Post Office`、`Pret`+`Pretty Nails`、`Uber`+`Uberto Ristorante`。
    ///   **别把那个空格再删掉。**
    ///
    /// 已知代价只有一条：中间没有分隔符的拼写（`AmazonPrime`、`Coop2000`）不再合并 ——
    /// 61 条语料零命中，且不合并只是多占一行，方向上比合错安全得多。
    /// 真实场景（店名 + 空格 + 门店号/地区/TLD 后缀）词边界前缀已经够用。
    static func merchantBuckets(_ merchants: some Sequence<String>) -> [String: String] {
        var normalizedOf: [String: String] = [:]
        var keys: [String] = []
        for raw in merchants {
            guard normalizedOf[raw] == nil else { continue }
            let n = normalizeMerchant(raw)
            guard !n.isEmpty else { continue }
            normalizedOf[raw] = n
            if !keys.contains(n) { keys.append(n) }
        }
        // 短的在前：短名更一般，拿它当桶的代表。
        keys.sort { ($0.count, $0) < ($1.count, $1) }

        var reps: [String] = []              // 已选出的桶代表，天然按长度递增
        var bucketOfNormalized: [String: String] = [:]
        for k in keys {
            // `first(where:)` 配合上面的排序 = 命中最短的那个代表。
            // 词边界：要么整串相等，要么代表后面紧跟一个空格（归一化已把所有标点压成空格）。
            if let rep = reps.first(where: { $0.count >= 3 && (k == $0 || k.hasPrefix($0 + " ")) }) {
                bucketOfNormalized[k] = rep
            } else {
                reps.append(k)
                bucketOfNormalized[k] = k
            }
        }
        return normalizedOf.mapValues { bucketOfNormalized[$0] ?? $0 }
    }

    // MARK: - 规则读写
    //
    // ⚠️ 这里刻意分成两个语义不同的方法，不要再合并回一个 learnRule。
    //
    // 旧版只有一个 learnRule，内部是「count == 0 才插入」，也就是**永不覆盖**。
    // 它同时被两种完全不同的调用场景使用：
    //   · AI 自动记账后无条件调用 —— 属于「猜的」，不该压过用户的判断
    //   · 用户在 App 里手动改分类 —— 属于「确定的」，必须能改写
    // 结果是用户改了分类，规则表里那条错的还在，同商户下次继续错，
    // 而且全 App 没有任何界面能看到或删除它。账本越用越错就是这么来的。

    /// 用户明确表达意图时用它：覆盖既有规则。
    /// 同时清掉历史上可能存在的重复行（merchantKeyword 没有唯一约束）。
    ///
    /// ⚠️ **`throws` 是 2026-08-17（R-B）改的，别改回 `try?`。** 原来它非 throwing、
    /// 内部一句 `try? context.save()` —— 存不下去时**一个字都不说**，而三个调用点
    /// （规则页的表单、编辑一笔账的「记住该商户」、确认流）全都照单渲染成功：
    /// 表单 dismiss、sheet 关掉、触觉响一记。这正是本文件 `updateCategory` 返回值
    /// 那块碑写下的同一条教训（**假的成功回执比明确的失败更坏**），也是
    /// `renameCategory` 早就改成「save 失败 → rollback → 抛错」的理由。
    /// AI 那条路把它变成硬需求：回执一旦说「已经帮你记住了」，就必须是真的。
    ///
    /// ⚠️ `rollback()` 不能省：SwiftData 的 `save()` 失败**不自己回滚脏对象**，
    /// 而 @Query 驱动的规则页会立刻显示新分类，下一次任何成功的 save 都会把它冲进库。
    func upsertRule(merchant: String, category: String) throws {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        // 折叠大小写：规则里写进去的分类必须沿用已有拼写，别让规则表制造 "Food"/"food" 分裂。
        let cleanCategory = canonicalCategoryName(category)
        guard Self.isMeaningfulCategory(cleanCategory), !cleanName.isEmpty else { return }

        let predicate = #Predicate<CategoryRule> { $0.merchantKeyword == cleanName }
        let existing = (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []

        if let first = existing.first {
            first.category = cleanCategory
            // 历史重复行会让匹配结果不确定，顺手收掉。
            for dup in existing.dropFirst() { context.delete(dup) }
        } else if let fuzzy = matchingRule(for: cleanName) {
            // ⚠️ 读写口径必须一致。
            //
            // 匹配是**归一化**的（`TESCO STORES 3421` 能命中 `Tesco`），
            // 但写入原来是**精确**的 —— 于是你在 `TESCO STORES 3421` 上改一次分类，
            // 会新插一条规则，而那条真正在起作用的 `Tesco` 规则**原封不动地继续错**。
            // 规则越积越多，错的那条永远修不掉。
            // 现在：命中哪条就改哪条，保留它更短、更通用的 keyword。
            fuzzy.category = cleanCategory
        } else {
            context.insert(CategoryRule(merchantKeyword: cleanName, category: cleanCategory))
        }

        ensureCategoryExists(name: cleanCategory)
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
    }

    /// `save()` 失败就把内存里的改动一起退掉再抛 —— **本类型每一条写入路径共用它**。
    ///
    /// 姿势逐字照 `renameCategory`（那里是这条纪律的第一处实现）：SwiftData 的
    /// `save()` 失败不自己回滚脏对象，留着它 = 界面已经显示新值、下一次任何成功的 save
    /// 都会把这份「没存进去的改动」冲进库。⛔ 别在调用点各写一份 do/catch。
    ///
    /// ⭐ 覆盖面（2026-08-24 R-AI 批二补齐，⛔ 别再退回裸 `try context.save()`）：
    /// 今天有 **18 个**调用者 —— `save` / `importSnapshot` / `updateTransaction` /
    /// `setSplitTag` / `setTaxTag` / `setWarranty` / `delete` / `followSplitSource`（替代已移除的旧日期写口）/ `upsertRule` /
    /// `learnRuleIfAbsent` / `deleteRule` / `dedupeExactDuplicateRules` / `updateCategory` /
    /// `createCategory` / `addTemplate` / `updateTemplate` / `deleteTemplate` / `logDueTemplate`。
    /// 原来那句「规则/模板/分类那几条写入路径共用它」是**过期的口径**：其中十条（含
    /// 记一笔那条主路径与整次导入）当时还是裸 `try context.save()` —— 抛得出错、
    /// 却把脏对象留在 context 里。
    /// ⚠️ 例外只有四处，它们**各自带 do/catch + rollback**（行为与这里相同，
    /// 只是 catch 里那段注释是就地的、写的是那一处特有的代价）：
    /// `recategorizeMerchantHistory` / `renameCategory` / `deleteCategory` /
    /// `seedDefaultCategoriesIfEmpty`。⛔ 新写入路径别再学它们，走这一个口。
    private func saveOrRollback() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: 手写规则前的冲突判定
    //
    // `upsertRule` 是**覆盖型**的，而覆盖发生在两个地方：同名时改写那一条（用户大概料得到），
    // 归一化命中时改写**另一条**（用户完全料不到）。第二种是这一组代码存在的全部理由 ——
    // 写「Tesco Express → 餐饮」，落地的是「Tesco」那条规则的分类被改成餐饮：
    // 从此所有 Tesco 都归餐饮，而规则列表里根本没有多出「Tesco Express」。
    // 静默做这件事 = 一次手写把规则表悄悄改坏，是这个 App 里最贵的一种腐蚀。

    /// 手写一条规则时它和已有规则撞成什么样（判据见 `ruleConflict`）。
    ///
    /// ⚠️ 「没冲突」那一格刻意**不叫** `none`：这个值会被 `@State` 装进 `Optional`，
    /// 而 `Optional.none` 和 `RuleConflict.none` 在 `if case` 里长得一模一样。
    enum RuleConflict {
        /// 不撞：保存会**新建**一条，或者改的正是用户此刻正在编辑的那条。
        case noConflict
        /// ① 同键：归一化后同一个 keyword 已经有规则，且分类不同 —— 保存 = 改写它。
        case sameKeyword(existing: CategoryRule)
        /// ② 重叠：三级匹配把新 keyword 判给了 keyword **不同**的另一条规则。
        ///    于是 `upsertRule` 走模糊分支：**不新建**，改的是 `willRewrite` 那条
        ///    （它的 keyword 原封不动）。`alsoOverlapping` 是同样重叠、但这次改不到的其余规则。
        case overlapping(willRewrite: CategoryRule, alsoOverlapping: [CategoryRule])
    }

    /// 保存这条手写规则之前先问一句：它和已有规则撞不撞、撞成什么样。
    ///
    /// ⚠️ **判据只有一份**：命中谁一律问 `match`（三级归一化的唯一实现），这里只做**分类** ——
    /// 把它的返回值分成「同一个键」和「另一个键」两种。反方向（新 keyword 会不会吃掉别的规则）
    /// 同样问 `match`，只是把它作用在一个**只含候选规则**的数组上。
    /// ⛔ 别在这里重写任何一级判据：读取时怎么命中、保存时算不算冲突，必须逐字节是同一套。
    ///
    /// 吃规则数组而不是自己读库，理由和 `match` 一样：这样它是纯的、可单测的。
    ///
    /// - Parameter editing: 正在改写的那条规则（新建时为 nil）。命中它自己不算冲突。
    static func ruleConflict(merchant: String,
                             category: String,
                             in rules: [CategoryRule],
                             editing: CategoryRule? = nil) -> RuleConflict {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, let hit = match(cleanName, in: rules) else { return .noConflict }
        // 编辑态命中的就是它自己 —— 用户改的本来就是这一条，没什么可问的。
        if let editing, hit === editing { return .noConflict }

        // 同键 = `match` 的前两级（精确相等 / 归一化相等）命中。
        if hit.merchantKeyword == cleanName
            || normalizeMerchant(hit.merchantKeyword) == normalizeMerchant(cleanName) {
            // 分类也一样时保存什么都不会变，拦一下只是噪音。
            // 大小写不敏感：`upsertRule` 会走 `canonicalCategoryName` 折回已有拼写。
            guard hit.category.caseInsensitiveCompare(cleanCategory) != .orderedSame else { return .noConflict }
            return .sameKeyword(existing: hit)
        }

        // 重叠。除了会被改写的那条，把其余同样重叠的规则一并点名：
        // 「这条新规则会命中谁」＝ 拿同一份 `match` 反着问一遍。
        // （候选规则只在这个函数里活着，不进 context，也就不会落库。）
        let candidate = CategoryRule(merchantKeyword: cleanName, category: cleanCategory)
        let others = rules.filter {
            $0 !== hit && $0 !== editing && match($0.merchantKeyword, in: [candidate]) != nil
        }
        return .overlapping(willRewrite: hit, alsoOverlapping: others)
    }

    /// AI 猜出来的分类用它：只在还没有规则时才写入，绝不覆盖用户已确认的。
    ///
    /// ⚠️ `throws` 的理由同 `upsertRule`（R-B）。⛔ 别因为「它是 AI 猜的、丢了也无所谓」
    /// 就退回 `try?`：判据不是「这条规则重不重要」，是「回执有没有说它写成了」。
    ///
    /// ⭐⭐ **「不学规则」守卫的咽喉**（2026-08-18 轮 R-I，订正⑭ 的四个写入面之一）。
    /// 模块「人情往来」把**往来对象**放进 `merchant` 格（全仓那条铁律有意的例外），
    /// 于是「张三 · 婚礼 · 200」记完之后，这个函数会学出一条「张三 → 婚礼」——
    /// **从此这个人名永久绑成一个分类**，他请你吃顿饭也被归成婚礼。
    /// 判据单点在 `ModuleRegistry.suppressesRuleLearning`（读的是模块记在案的种子分类名），
    /// ⛔ 别在这里另写一份名单。
    /// ⚠️ 这一档是**静默返回**而不是抛错：调用方（AI 记账落库后顺手学一条）
    /// 从来不为这条规则给回执 —— 「没学」在这里是**正确结果**，不是失败
    /// （同本函数原有的那三道 guard；「假回执」判据问的是「它的回执是什么」，
    /// 而这条路的回执里压根没有规则这回事）。
    /// ⛔ **只拦这一条路**：规则页手写、表单/左滑那颗开关自己打开都走 `upsertRule`，
    /// 那是**明确意图**，一律放行。
    func learnRuleIfAbsent(merchant: String, category: String) throws {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        // 与 upsertRule 同一条折叠：沿用已有分类拼写。
        let cleanCategory = canonicalCategoryName(category)
        guard Self.isMeaningfulCategory(cleanCategory), !cleanName.isEmpty else { return }
        guard !ModuleRegistry.suppressesRuleLearning(forCategory: cleanCategory, defaults) else {
            return
        }

        let predicate = #Predicate<CategoryRule> { $0.merchantKeyword == cleanName }
        let count = (try? context.fetchCount(FetchDescriptor(predicate: predicate))) ?? 0
        guard count == 0 else { return }

        context.insert(CategoryRule(merchantKeyword: cleanName, category: cleanCategory))
        ensureCategoryExists(name: cleanCategory)
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
    }

    /// 列出全部规则（供设置页的规则管理用）。
    func allRules() -> [CategoryRule] {
        let descriptor = FetchDescriptor<CategoryRule>(
            sortBy: [SortDescriptor(\.merchantKeyword)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 删除一条规则。⚠️ `throws` 的理由同 `upsertRule`（R-B）：删除的回执是
    /// 「那一行从列表里消失」—— 存不下去而列表照样把行抹掉，是最难发现的一种假回执
    /// （下次进页面它又回来了，而用户只会以为自己删错了地方）。
    func deleteRule(_ rule: CategoryRule) throws {
        context.delete(rule)
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
    }

    /// 一次性清理：**归一化 keyword 相同、且分类也相同**的规则只留一条，返回删掉的条数。
    ///
    /// 为什么需要：`upsertRule` 只收得掉**精确同名**的重复行（它的 predicate 是精确相等），
    /// 而匹配是归一化的 —— 历史上 `Tesco` / `TESCO` / `Tesco.` 会各留一行，
    /// 归到同一类、命中同一批账。它们除了让规则页看着像坏了之外没有任何作用，
    /// 而「到底命中哪一条」还取决于取出来的顺序（`match` 第二级取 first）。
    ///
    /// ⛔ **keyword 相同但分类不同的一律不动** —— 那是真冲突（两条互相矛盾的规则），
    /// 留给用户在规则页看见并自己处理。程序替他挑一条 = 静默丢掉他的一次表态。
    ///
    /// ⚠️ `throws`（R-B）：它和 `deleteRule` 是同一族写入，别在这里留一条
    /// 「删了 N 条」但其实没存进去的路。**调用点允许吞掉这个错误**（规则页那句
    /// `try?`），理由写在那里 —— 它没有用户回执可假装（静默去重，成败用户都看不见），
    /// 吞错才是允许的。⛔ **带回执的写入点一律不许吞**（2026-08-24 R-AI：分类管理页
    /// 三处 `try?` 正是踩了这条，已改成 do/catch + 失败上屏）。
    @discardableResult
    func dedupeExactDuplicateRules() throws -> Int {
        var seen = Set<String>()
        var doomed: [CategoryRule] = []
        // `allRules()` 按 keyword 升序取，所以留下的是同组里 keyword 排最前的那条 ——
        // 与插入顺序无关，同一个库跑几次结果一样。
        for rule in allRules() {
            let key = Self.normalizeMerchant(rule.merchantKeyword)
            // 归一化成空串的键（整个名字都是数字，见 PureFunctionTests）压根命中不了任何账，
            // 但它们彼此并不是「同一条规则」，别拿一个空键把它们全并掉。
            guard !key.isEmpty else { continue }
            let category = rule.category.trimmingCharacters(in: .whitespacesAndNewlines)
            // \u{1F}（Unit Separator）当分隔符：商户名和分类里都不可能出现它，
            // 拼出来的签名不会把「a + bc」和「ab + c」撞成同一个。
            if !seen.insert(key + "\u{1F}" + category).inserted { doomed.append(rule) }
        }
        // 没得删就别写库 —— 这个方法每次打开规则页都会跑一遍，
        // 无条件 save + 自动备份等于每次进页面重写一遍整个账本快照。
        guard !doomed.isEmpty else { return 0 }

        for rule in doomed { context.delete(rule) }
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return doomed.count
    }

    // MARK: - 分类

    /// 「这次编辑要不要动某一格」——⭐ **`nil` 与「不传」终于分得开的那个类型**
    /// （2026-08-18 轮 R-M0）。
    ///
    /// ⚠️⚠️ 它解决的是本仓一条真实的、写在 `updateTransaction` 上的隐患：
    /// `cardName` 用 `if let` 表达「不传就别动」，`note` 用「没有默认值的 `String?`」
    /// 表达「传什么就是什么」—— 两种写法在**同一个方法签名里**并存，
    /// 而 V5 那几格两种语义都要用（表单没显示那一行时不该动，用户改成「普通」时该清空）。
    /// 拿 `String?` 表达三种语义是不可能的，拿 `String??` 表达是可以的但没人读得懂。
    /// ⛔ 别在别处再发明第二个同款枚举 —— 要用就用这一个。
    enum FieldEdit<Value>: Sendable where Value: Sendable {
        /// 这次不动这一格（库里是什么就还是什么）。
        case keep
        /// 把这一格写成这个值（`nil` 就是**清空**，那是一个明确的动作）。
        case set(Value)
    }

    /// 改一笔**已经存进去**的交易。
    ///
    /// 为什么必须有：详情页在此之前整个是只读的，只有分类能改。
    /// 于是「AI 把金额认错了、但你已经确认保存了」的唯一出路是**删掉重打** ——
    /// 而那时付款页早翻过去了，只能凭记忆。金额恰恰是 AI 最容易错的一格
    /// （这个 session 就抓到两类：凭空做加法、上标便士被粘成整数），
    /// 所以「存完就再也改不了」是这个 App 每周最疼的一处。
    ///
    /// 走这里而不是在视图里直接改属性，是为了守住项目约定：
    /// 金额校验、分类建表、规则语义只有一份实现。
    @discardableResult
    func updateTransaction(_ transaction: Transaction,
                           amount: Double,
                           currency: String,
                           merchant: String,
                           date: Date,
                           category: String?,
                           cardName: String?,
                           /// 备注（V4）。**刻意没有默认值**：这个方法是「按表单里现在的样子
                           /// 全量改写这一笔」，而 `nil` 在这里的语义是**用户把备注删空了**，
                           /// 不是「这次不关心备注」。给它一个 `= nil` 的默认值就等于让任何
                           /// 忘了传的新调用点**静默清空**一格用户亲手写的文字 ——
                           /// 让它编译报错，是唯一能挡住那件事的东西。
                           /// ⚠️ 与隔壁 `cardName` 的 `if let` 写法**故意不同**：卡名今天只由
                           /// 自动记账写（表单恒传 nil），它需要「不传就别动」；备注恰好相反。
                           note: String?,
                           /// 资金流动档（V5，`LedgerEntryKind` 的 rawValue）。**刻意没有默认值**。
                           ///
                           /// ⭐⭐ 它有**三种**语义，所以类型不是 `String?` 而是 `FieldEdit<String?>`：
                           ///  · `.keep`     —— 这次编辑不动这一格；何时如此**由调用方判**，
                           ///                   判据本体是 `LedgerKindEdit.plan` 的**四道** `.keep`
                           ///                   （逐条理由在 `finance/Services/LedgerKindBridge.swift`，
                           ///                   `LedgerKindEditPlanTests` 一条一条钉着）——
                           ///                   ⛔ 别在这里复述枚举；
                           ///  · `.set(nil)` —— 用户把它改成了**普通消费**（清掉那一格）；
                           ///  · `.set(x)`   —— 改成某一档。
                           /// ⛔ **别把它退化成 `String? = nil`**：那样「这次不关心」与
                           ///    「用户把它改成了普通」长得一模一样，而前者写下去就是
                           ///    **静默抹掉**一笔充值的档位 —— 屏幕上唯一的变化是那个小箭头没了，
                           ///    没人会把它和刚才那次编辑联系起来（碑在下面 V5 那段注释里）。
                           entryKind: FieldEdit<String?>,
                           /// 储值账户名（V5）。三种语义同上。
                           accountName: FieldEdit<String?>,
                           /// 次数 / 计量读数（V5 那一格，R-T 唤醒）。三种语义同上，**同样没有默认值**。
                           ///
                           /// ⚠️ **它不是钱**：⛔ 没有 `amount != 0` 那道 guard 兜着，
                           /// 所以非有限值在这里就地折成 nil（与 `save:214` / `importTransaction:491`
                           /// 逐字同一条）—— NaN 落库之后每一个读它的地方都要自己防一次。
                           /// ⚠️ **符号由调用方跟着金额定**（`quantity = sign(金额) × 输入值`，
                           /// 碑在 `Transaction.quantity`），⛔ 这里不替它翻符号：
                           /// 这个方法拿到的 `amount` 已经是最终值，而「用户打的那个正数」
                           /// 只有表单看得见。
                           quantity: FieldEdit<Double?>,
                           /// `quantity` 的单位（V5 那一格，R-T 唤醒）。三种语义同上。
                           /// ⚠️ 值由**代码**给（今天唯一的契约值是 `Transaction.sessionUnit`），
                           /// ⛔ 不是用户打进来的自由文本，理由见 `Transaction.sessionUnit`。
                           unit: FieldEdit<String?>,
                           rememberRule: Bool) throws -> Transaction {
        // 和 saveTransaction 同一条校验 —— 编辑路径不该比新建路径宽松。
        // 负数 = 退款/收入，允许；0 依旧非法。
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else {
            throw LedgerIntentError.invalidAmount
        }
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMerchant.isEmpty else { throw LedgerIntentError.emptyInput }

        let cleanCategory = (category ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // 大小写折叠：命中已有分类时沿用已有拼写。
        let finalCategory = canonicalCategoryName(
            cleanCategory.isEmpty ? suggestCategory(for: cleanMerchant) : cleanCategory)

        transaction.amount = amount
        transaction.currencyCode = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        transaction.merchant = cleanMerchant
        transaction.date = date
        transaction.category = finalCategory
        transaction.note = Self.normalizedNote(note)
        if let cardName { transaction.cardName = cardName }
        // ⭐ V5 两格由 `FieldEdit` 说了算（R-M0 给表单接上了那一行）。
        //    归一化走 `LedgerEntryKind.normalized`（trim + 空串折 nil）—— 与 `save()` /
        //    `importTransaction` 同一条唯一归一，⛔ 别在这里另写一遍。
        if case .set(let raw) = entryKind {
            transaction.entryKind = LedgerEntryKind.normalized(raw)
        }
        if case .set(let raw) = accountName {
            transaction.accountName = LedgerEntryKind.normalized(raw)
        }
        // ⭐ 次数与单位（R-T 给表单接上了那一行「次数」）。归一与 `save()` 逐字同一条：
        //    非有限的读数折成 nil；单位走 `LedgerEntryKind.normalized`（trim + 空串折 nil）。
        if case .set(let raw) = quantity {
            transaction.quantity = (raw?.isFinite ?? false) ? raw : nil
        }
        if case .set(let raw) = unit {
            transaction.unit = LedgerEntryKind.normalized(raw)
        }
        // ⚠️⚠️ **V5 剩下那两格（settledAt / project）这里一个字都不碰 ——
        // 这是「不传就别动」，不是遗漏。**
        // ⭐ `settledAt` 尤其**不该**跟着表单走：它是「这笔钱回来的时刻」，
        //    由报销/借贷两条路上的「确认回款 / 结清」动作写（`.settle`），
        //    而那两个动作各有自己的确认卡与撤销条。让一次普通的改金额顺手清掉它，
        //    等于把一笔已经结清的账悄悄退回待办。
        // `project` 则是表单今天够不着的那一格（仍然休眠），而这个方法是「按表单里现在
        // 的样子全量改写这一笔」：给它加 `= nil` 的默认参数，就等于**每一次编辑都静默
        // 清掉**用户那一笔的项目名 —— 与那次「一笔充值被改一次金额之后重新变成消费、
        // 而屏幕上唯一的变化是那个小箭头没了」是同一种事故。
        // ⭐ **R-T 已经照这条纪律兑现了 `quantity` / `unit`**：两个实参**没有默认值**
        //（让忘记传的新调用点编译报错，同 `note` 那条），⛔ 不是 `cardName` 的
        // `if let` 写法 —— 那一档的语义是「只有自动记账写它」，与「用户在表单里能清空它」不同。
        // ⛔ 下一轮唤醒 `project` 时照抄这一条，别再讨论一遍。

        ensureCategoryExists(name: finalCategory)
        if rememberRule {
            // 用户在编辑页亲手定的分类 = 明确意图，可以覆盖旧规则。
            // ⚠️ `try` 会把这一整次编辑一起退掉（`upsertRule` 失败时已 rollback）——
            // 这是对的：表单承诺的是「改这一笔 **并且** 记住这家店」，
            // 落一半而报成功正是本文件反复禁止的那种假回执。
            try upsertRule(merchant: cleanMerchant, category: finalCategory)
        }
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return transaction
    }

    // MARK: - V7 三格的单点写入（R-AA）
    //
    // ⭐ 三个开关型 setter：只动自己那一格，其余字段一个字节不碰。
    // ⛔ 不走 `updateTransaction`（那是整表编辑，带规则语义与校验）——
    // 详情页/表单上这三格是独立开关，借整表通道等于每按一次开关重算一遍规则。

    /// 「共享」标（分摊结算小结）。`on` = 写入首版契约值 `Transaction.sharedSplitTag`。
    @discardableResult
    func setSplitTag(_ on: Bool, for transaction: Transaction) throws -> Transaction {
        transaction.splitTag = on ? Transaction.sharedSplitTag : nil
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return transaction
    }

    /// 「税务相关」标。`on` = 写入首版契约值 `Transaction.taxRelevantTag`。
    @discardableResult
    func setTaxTag(_ on: Bool, for transaction: Transaction) throws -> Transaction {
        transaction.taxTag = on ? Transaction.taxRelevantTag : nil
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return transaction
    }

    /// 「保修至」。nil = 摘掉徽章（⚠️ nil 是真值不是删除失败，同 V7 迁移那条判据）。
    /// ⚠️ 坏时刻（NaN/∞）折成 nil —— 与 `importTransaction` 的 `warrantyUntil` 同一条。
    @discardableResult
    func setWarranty(until date: Date?, for transaction: Transaction) throws -> Transaction {
        transaction.warrantyUntil = date.flatMap {
            $0.timeIntervalSinceReferenceDate.isFinite ? $0 : nil
        }
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return transaction
    }

    /// 删除一笔交易。原来这里写的是「全 App **唯一**的删除入口」——
    /// ⚠️ 2026-10-12 订正：今天删 `Transaction` 的口不止这一个，但都在 `TransactionManager` 这个类型里
    /// （「所有写入走 Manager」照旧闭合）：本函数（2026-10-01 起顺带删确认过、仍未结清的 AA 欠账，`withSplitDebts:`，
    /// 裁定 314）、只删欠账的 `deleteSplitDebts`（表单放弃，裁定 315）与 `removeSplitDebts`（AA 计算器重算替换，
    /// 交回被删行的快照供编辑态放弃时写回，裁定 317 / B077 F1）、批量删除
    /// `applyBulkEdit`（见下面那条），以及还款 / 回款撤销时 `IOUSettleLedger` / `ExpenseClaimLedger` 两个扩展删掉自己刚写的那一行。
    /// 列表页和详情页原本各自直接 `modelContext.delete`，删除是唯一
    /// 绕开 TransactionManager 的写路径。收进来之后「所有写入走 Manager」
    /// 这条约定才算闭合（以后要做回收站/删除日志也只改这一处）。
    ///
    /// ⚠️ **`throws` 是 2026-08-18（R-E）改的，⛔ 别改回 `try?`。** 原来它非 throwing、
    /// 内部一句 `try? context.save()` —— 而删除的回执是**那一行从列表里消失**
    /// （外加列表页挂在「行数变少」上的那记 `.sensoryFeedback`）。存不下去时那两样
    /// 照样发生：行没了、触觉响了，而库里那一笔还在，下次进页面它又回来了。
    /// 这与 `updateCategory` 返回值那块碑、`deleteRule` 的 `throws` 是同一条教训
    /// （**假的成功回执比明确的失败更坏**），只是它管的是全 App 最不可逆的那个动作。
    ///
    /// ⚠️ `rollback()` 不能省（`saveOrRollback` 里）：SwiftData 的 `save()` 失败
    /// **不自己回滚**已经标记删除的对象，而 @Query 驱动的列表会立刻少一行 ——
    /// 下一次任何成功的 save 都会把这次「没存进去的删除」补进库。
    ///
    /// ⭐ 批量删除（`applyBulkEdit`）**刻意不走这里**：那边要的是一个事务里删 N 笔，
    /// 逐笔调用等于发 N 次 save + N 次自动备份（判据写在 `BulkLedgerEdit.swift`）。
    /// 确认时的欠账 id 是删除上限；执行时重新核对关联、档位和结清状态。
    func delete(_ transaction: Transaction, withSplitDebts ids: [UUID] = []) throws {
        let debts = try eligibleSplitDebts(ids, of: transaction.id)
        for debt in debts { context.delete(debt) }
        context.delete(transaction)
        // 显式 save，别赌 autosave 的时机（和列表页当年的教训一致）。
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
    }

    /// 撤销删除是整组恢复。先核对所有原 id，冲突时一格不动，然后单次导入提交。
    func restoreDeletedRows(_ rows: [EntryRowSnapshot]) throws {
        let entries = try restorableEntries(rows)
        _ = try importSnapshot(LedgerSnapshot(exportedAt: Date(), transactions: entries,
                                             categories: [], rules: [], templates: []))
    }

    /// 整组写回之前的核对（`restoreDeletedRows` 与 `discardSplitDebts` 共用这一份，⛔ 别各写一遍）：
    /// 原 id 两两不同、且此刻一个都没被占；金额口径同 `save()`。任一条不成立 ⇒ 抛，调用方一格都还没动。
    private func restorableEntries(_ rows: [EntryRowSnapshot]) throws -> [LedgerSnapshot.Entry] {
        let entries = rows.map(\.backupEntry)
        guard !entries.isEmpty else { return [] }
        let existing = Set(try context.fetch(FetchDescriptor<Transaction>()).map(\.id))
        let restoredIDs = Set(entries.map(\.id))
        guard restoredIDs.count == entries.count, restoredIDs.isDisjoint(with: existing) else {
            throw EntryEditRefusal.balanceChanged
        }
        guard entries.allSatisfy({ $0.amount.isFinite && $0.amount != 0 && abs($0.amount) < 1e12 }) else {
            throw LedgerIntentError.invalidAmount
        }
        return entries
    }

    /// 删除批量支出时附带未结清欠账；已选中的行只计一次。
    func splitDebtCompanions(of sources: [Transaction]) throws -> [Transaction] {
        var seen = Set(sources.map(\.id))
        var debts: [Transaction] = []
        for source in sources {
            for debt in try splitDebts(of: source.id) where debt.settledAt == nil && seen.insert(debt.id).inserted {
                debts.append(debt)
            }
        }
        return debts
    }

    /// 链接在账本里，导入与重启后仍然有效。单锚点谓词避免可选 UUID 集合谓词。
    func splitDebts(of source: UUID) throws -> [Transaction] {
        let rows = try context.fetch(FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.splitSourceID == source }))
        return rows.filter { $0.entryKind == LedgerEntryKind.loanOut.rawValue && $0.id != source }
            .sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString }
    }

    private func eligibleSplitDebts(_ ids: [UUID], of source: UUID) throws -> [Transaction] {
        let approved = Set(ids)
        return try splitDebts(of: source).filter { approved.contains($0.id) && $0.settledAt == nil }
    }

    @discardableResult
    func deleteSplitDebts(_ ids: [UUID], of source: UUID) throws -> Int {
        try removeSplitDebts(ids, of: source).count
    }

    /// 同 `deleteSplitDebts`（射程逐字同一份 `eligibleSplitDebts`：批准 id ∩ 链到这一笔 ∩ 借出 ∩ 此刻未结清），
    /// 另交回**真被删掉的**那几行删之前的整行快照（⛔ 不是批准名单；一行没删 ⇒ 空数组、零写入）。
    ///
    /// ⭐ 为什么要快照（2026-10-14，B077 对抗审查 F1）：编辑一笔已存在的 AA 支出时，计算器「用这个数」先删掉
    ///   原来那套未结清欠账再写新的（裁定 317）；用户随后按 ✕「放弃修改」时（D2：放弃 = 什么都不变），
    ///   表单要按**原身份**把这几行写回去（`restoreDeletedRows`）—— 只交一个笔数，删掉的就找不回来了。
    func removeSplitDebts(_ ids: [UUID], of source: UUID) throws -> [EntryRowSnapshot] {
        let rows = try eligibleSplitDebts(ids, of: source)
        guard !rows.isEmpty else { return [] }
        let snapshots = rows.map(EntryRowSnapshot.init)
        for row in rows { context.delete(row) }
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return snapshots
    }

    /// ⭐ 表单放弃那一下的**一次落库**（2026-10-15，B077 N-AA6）：删掉这张表单新写的未结清欠账
    /// （射程逐字同 `deleteSplitDebts`：批准 id ∩ 链到这一笔 ∩ 借出 ∩ 此刻未结清），同时按原身份写回
    /// 被重算替换掉的原欠账（`removeSplitDebts` 交回的快照，核对同 `restoreDeletedRows`）。
    ///
    /// ⚠️ 只有**一次** `save`：写回走 `importSnapshot`（它整次导入只存一次、失败 `saveOrRollback` 整体回滚），
    ///   上面那几句 `context.delete` 是同一次 save 里的待提交改动 ⇒ 原 id 被占 / 金额坏 → 一格不删就抛；
    ///   落库失败 → 删除与写回一起回滚。改前表单先删、再写回（两次 save），第二步失败时停在
    ///   「新欠账已删、原欠账没回来」那一态，表单却还开着。
    /// - Returns: 真删掉的新欠账行数（一行都没删、也没有要写回的 ⇒ 0，零写入）。
    @discardableResult
    func discardSplitDebts(_ ids: [UUID], of source: UUID,
                           restoring originals: [EntryRowSnapshot]) throws -> Int {
        let entries = try restorableEntries(originals)
        let rows = try eligibleSplitDebts(ids, of: source)
        guard !rows.isEmpty || !entries.isEmpty else { return 0 }
        for row in rows { context.delete(row) }
        if entries.isEmpty {
            try saveOrRollback()
            LedgerAutoBackup.write(context: context)
        } else {
            _ = try importSnapshot(LedgerSnapshot(exportedAt: Date(), transactions: entries,
                                                 categories: [], rules: [], templates: []))
        }
        return rows.count
    }

    /// 只跟随明确批准的未结清行，不改变记账时刻。
    @discardableResult
    func followSplitSource(_ ids: [UUID], of source: UUID,
                           date: Date? = nil, currency: String? = nil) throws -> Int {
        let cleanCurrency = currency?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let rows = try eligibleSplitDebts(ids, of: source).filter { row in
            (date.map { row.date != $0 } ?? false)
                || (cleanCurrency.map { !$0.isEmpty && row.currencyCode != $0 } ?? false)
        }
        guard !rows.isEmpty else { return 0 }
        for row in rows {
            if let date { row.date = date }
            if let cleanCurrency, !cleanCurrency.isEmpty { row.currencyCode = cleanCurrency }
        }
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return rows.count
    }

    /// 改一笔交易的分类。这是**唯一**的实现 ——
    /// 列表页和详情页原本各有一份，详情页那份漏了 trim 和判空，
    /// 清空输入框点保存会连锁写入空分类 + 空规则。
    ///
    /// - Returns: **真的改了**才是 true；空/纯空格分类会被 guard 挡下并返回 false。
    ///
    /// ⚠️ 为什么必须有返回值：这个 guard 是**静默**的 —— 它挡住了写入，却没办法
    /// 告诉调用方「什么都没发生」。左滑改分类的 sheet 于是把输入框清空后点保存
    /// 渲染成一次成功（关闭 sheet + 成功触觉），而账根本没动。**假的成功回执比
    /// 明确的失败更坏**：用户以为改好了，就不会再改一次。
    /// 「manager 静默 return 而调用点照报成功」这个形状在别处还会长出来
    /// （`ensureCategoryExists` 的 guard 就是同一形状），
    /// 新增这类写入方法时请一并想清楚「没写成」怎么让调用方知道。
    ///
    /// ⚠️ **两种「没写成」，两条通道**（2026-08-17 R-B）：
    /// · `false` = **输入不合法**（空/纯空格分类）—— 静默 guard，调用点据此不关 sheet；
    /// · `throw` = **落库失败**（磁盘/唯一约束）—— 原来是一句 `try? context.save()`，
    ///   也就是把这一档伪装成了 `true`。`upsertRule` 改 throwing 之后这里必须跟着放行，
    ///   否则「记住该商户」写失败仍然会被这一层吞掉。
    @discardableResult
    func updateCategory(for transaction: Transaction, to newCategory: String, rememberRule: Bool) throws -> Bool {
        // 折叠大小写：输入 "food" 而库里已有 "Food" 时沿用已有拼写。
        let clean = canonicalCategoryName(newCategory)
        guard !clean.isEmpty else { return false }

        transaction.category = clean
        ensureCategoryExists(name: clean)

        if rememberRule {
            // 用户手动改分类 = 明确意图，必须能覆盖。
            try upsertRule(merchant: transaction.merchant, category: clean)
        }

        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return true
    }

    // MARK: 一并补齐同商户的历史分类
    //
    // ⚠️ 铁律一个字没变：规则与 AI **都不许自动**改写已经存在的账。这里是一条
    // 用户亲手勾选、标题上点名条数、保存前还要再确认一次的**可选**通路。
    // ⛔ 别把它接到任何自动路径上（AI 记账、规则学习、导入）—— 那正是铁律禁的东西。

    /// 这次批量要**跟随**的那条规则，**以及判「谁归它管」时必须一起看的那张规则表**。
    ///
    /// 跟随的对象是「记住该商户的分类」**真正会写/改的那一条**，不是用户此刻编辑的
    /// 那个商户串：`upsertRule` 精确名没命中时走模糊分支 —— 改的是那条更短、更通用的
    /// 规则，keyword 原封不动（见那里的碑）。于是在 `Tesco Express` 上改分类，落地的是
    /// `Tesco` 那条，而它从今往后连 `Tesco Metro` 一起管；拿商户串当 keyword 就会漏掉
    /// `Tesco Metro`（它和 `Tesco Express` 彼此都不包含）。
    ///
    /// ⭐ **为什么返回的是「一条规则 + 整张表」而不是光一条规则**：契约是「这条规则
    /// 从今往后会**管到**的那些账」，而「谁管这笔账」是**全表竞争**的结果
    /// （`matchingRule` = `match(merchant, in: allRules())`），不是这条规则单独看命中谁。
    /// 库里同时存在 `Tesco` 与 `Tesco Express` 两条规则时（`learnRuleIfAbsent` 的
    /// predicate 是精确相等、`importSnapshot` 一份备份就能同时插进这两条，都是可达状态），
    /// 单看 `Tesco` 会把 `Tesco Express` 的历史账一起改走 —— 而那些账从今往后仍归
    /// `Tesco Express` 那条管。方向反过来的「同一条规则过去和未来两套标准」，
    /// 而且这一步不可撤销。本机 probe 实证（把 `normalizeMerchant` + `match` 逐字复制出来跑，两条规则并存）：
    ///   `TESCO EXPRESS 8842` 单看 Tesco = 命中，全表竞争 = 归 `Tesco Express`。
    ///
    /// 表里那条候选规则 ⛔ 只活在内存里，绝不进 `context`（与 `ruleConflict` 的候选同一个纪律）。
    /// 插进数组时保持 `allRules()` 的 keyword 升序 —— `match` 同级并列按传入顺序定胜负，
    /// 顺序乱了同一个库两次算出来的候选就可能不一样。
    ///
    /// - Parameter followingRule: 这次保存**会不会写规则**。
    ///   ⛔ 不能靠「库里有没有同商户规则」反推：渲染开关标题时规则还没写，而库里
    ///   完全可能早就有一条 —— 两种情形正好相反。只能由调用方把开关状态传进来。
    private func historyFollowContext(merchant: String,
                                      followingRule: Bool) -> (rule: CategoryRule, rules: [CategoryRule])? {
        guard followingRule, !merchant.isEmpty else { return nil }
        var rules = allRules()
        // 命中已有规则 = `upsertRule` 走精确/模糊分支，改的是**这一条**，keyword 不变。
        if let hit = Self.match(merchant, in: rules) { return (hit, rules) }
        // 谁都没命中 = `upsertRule` 会新插一条，keyword 就是这个商户串。
        // 分类值用不上：`match` 只读 merchantKeyword。
        let candidate = CategoryRule(merchantKeyword: merchant, category: "")
        let at = rules.firstIndex { $0.merchantKeyword > merchant } ?? rules.count
        rules.insert(candidate, at: at)
        return (candidate, rules)
    }

    /// 选取判据的**唯一**实现 —— 计数（开关标题上那个 N）和真正落库共用这一份。
    /// ⛔ 别在任何一侧另写一遍过滤：判据一分家就是「说要改 12 笔、实际改了 9 笔」，
    /// 而剩下那 3 笔的去向用户永远看不到。
    ///
    /// 三条判据，缺一不可：
    /// ① 商户 = 「这条规则从今往后会**管到**的那些账」—— 拿 `match`（三级匹配的唯一实现，
    ///    含第三级「归一化包含」）在**完整规则表**上问一遍：赢家是不是这一条。
    ///    ⚠️ 不是「这条规则单独看命中谁」：谁管一笔账是全表竞争的结果，理由见
    ///    `historyFollowContext`（两条重叠规则并存时，单看一条会把归另一条管的账改走）。
    ///    ⚠️ 为批量另立一套窄判据（只认精确 + 归一化）会让**同一条规则的过去和未来
    ///    两套标准**：记账时 `Tesco Express` 就是被 `Tesco` 规则收进去的，补齐时却不算
    ///    同一家店 —— 结果是「说改了 12 笔，库里还剩 8 笔 Tesco Express 没动，而以后
    ///    新来的 Tesco Express 又自动进新分类」。第二个「什么算同一个商户」的定义正是
    ///    本仓反复禁止的那类漂移（`upsertRule` 与 `importSnapshot` 两处碑同一条教训）。
    ///    ⚠️ 复用 `match` 的已知代价**明确接受、⛔ 别去「修」**：`H&M` 归一成 `h m`、
    ///    `Fresh Market` 归一成 `fres·h m·arket`，包含级判成同一家店 —— 但那条规则
    ///    从今往后确实这么管它（`suggestCategory(for: "Fresh Market")` 就是证据），
    ///    所以现在一起改才自洽。⛔ 别换成 `merchantBuckets` 的词边界前缀「更准」：
    ///    那就是上面说的第二个定义。
    ///    ⚠️ 代价的**真实宽度**比 `H&M` 那一类更宽，别以为只有那种巧合：包含判定是
    ///    双向的（`target.contains(key) || key.contains(target)`），而 `count >= 3`
    ///    这道下限**只加在规则键上**，账那一侧没有下限。于是 1–2 个字的商户名会被
    ///    **任何**包含它的规则键收走 —— 本机 probe 实证（同上，逐字复制 `match` 跑出来的）：
    ///    规则 `Sainsburys` 收走商户 `UR`、`Pret A Manger` 收走 `A`、`Amazon` 收走 `ZO`，
    ///    规则 `Bar` 收走 `Rhubarb Cafe`。这仍然与记账时的 `matchingRule` 逐字同一口径
    ///    （那些账从今往后确实归它管），所以不修；确认弹窗**点名商户**就是给这一档兜底的
    ///    （见 `MerchantHistoryPreview.merchants`）。
    /// ② 只动**当前分类 == 旧分类**的账（`.only` 档）。用户特意单独标成别的分类的那几笔
    ///    必须保住 —— 收窄的责任全部由这一条（外加点名条数 + 默认关 + 保存前确认）承担，
    ///    **不由商户判据承担**。
    ///    ⭐ `.anyOtherThan` 档把这一行换成「当前分类 **≠ 目标分类**」（AI 那条路，
    ///    2026-08-19 W2）：整段理由在 `MerchantHistoryScope` 上，⛔ 别在这里再推一遍。
    ///    ⚠️ **这一档收窄的责任换了承担者**：不再由「旧分类」这一维承担，改由
    ///    「用户在句子里明确说了『之前的也一起改』」+ 确认卡点名条数与商户名承担。
    ///    ⛔ 于是 `.anyOtherThan` **只许**从那条明确说了历史的能力上传进来
    ///    （`ruleUpsertWithHistory`），⛔ 不许当成 `.only` 的「更好用的默认」。
    /// ③ 排除正在编辑的那一笔：它由 `updateTransaction` 单独落库，不能被数两遍。
    ///
    /// 分叉只有一处：`followingRule == false` 时这次不写规则，没有规则可跟随 ——
    /// 「以后会管到谁」这个问题不存在，包含级就只剩误伤，退回精确 + 归一化两级。
    ///
    /// 空商户是 `save` 明确支持的合法值（AI 认不出店名时就是空串），但它**不是一个
    /// 「商户」**：跟随规则那条路 `match` 对空串天然返回 nil，窄判据这条路必须自己挡 ——
    /// 不挡就会把库里所有认不出店名的账一锅端，而那些账彼此毫无关系。空旧分类同理。
    ///
    /// 全表取出在 Swift 侧过滤：归一化的后两级 `#Predicate` 表达不了（和 `matchingRule`
    /// 同一个限制）。⚠️ 这一趟是**无谓词全表扫描**，所以调用点必须是编辑表单里
    /// **去过抖的**事件和保存那一次，⛔ 绝不能挂在每一次击键或每一帧上
    /// —— 见 `AddTransactionFormView.merchantHistoryCount` 那条注释。
    private func historyRecategorizeCandidates(merchant: String,
                                               scope: MerchantHistoryScope,
                                               excluding excludedID: PersistentIdentifier?,
                                               followingRule: Bool) -> [Transaction] {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return [] }
        // 分类比较走**折叠键**：`foldToCanonical` 就是拿 `lowercased()` 当键，
        // 所以这和 `canonicalCategoryName` 是同一套口径，只是不必为每一行查一趟分类表。
        // 两边都折 —— 库里的行可能是历史/导入留下的另一种拼写，传进来的旧分类也可能是。
        // ⚠️ 空的那一档两边都返回空数组：`.only("")` 是「没有旧分类」（老行为），
        //    `.anyOtherThan("")` 是「目标分类是空串」—— 那种调用本来就该在上游被挡掉，
        //    在这里放行等于把全表账一锅端。
        let categoryKey: String
        switch scope {
        case .only(let old):            categoryKey = Self.categoryFoldKey(old)
        case .anyOtherThan(let target): categoryKey = Self.categoryFoldKey(target)
        }
        guard !categoryKey.isEmpty else { return [] }

        let follow = historyFollowContext(merchant: cleanName, followingRule: followingRule)
        let target = Self.normalizeMerchant(cleanName)
        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        return all.filter { txn in
            if let excludedID, txn.persistentModelID == excludedID { return false }
            // 判据 ②（两档分岔的唯一一行）。
            let rowKey = Self.categoryFoldKey(txn.category)
            switch scope {
            case .only:         guard rowKey == categoryKey else { return false }
            case .anyOtherThan: guard rowKey != categoryKey else { return false }
            }
            let other = txn.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !other.isEmpty else { return false }
            if let follow {
                // 粗筛：这条规则**单独看**都命中不了的账，在全表竞争里更不可能判给它
                // （`match` 三级逐级只会更严，单条数组上每一级都是全表那一级的必要条件）。
                // 只是为了别让下面那次全表竞争跑在每一行旧分类账上 —— 判据不在这里。
                guard Self.match(other, in: [follow.rule]) != nil else { return false }
                // ⭐ 判据本身：从今往后管着这笔账的，得**就是**这一条规则。
                return Self.match(other, in: follow.rules) === follow.rule
            }
            // 窄判据 = `match` 的前两级，**刻意**不含包含级（理由见上面那条分叉）。
            if other == cleanName { return true }
            let key = Self.normalizeMerchant(other)
            return !key.isEmpty && !target.isEmpty && key == target
        }
    }

    /// 「旧分类」那一维的判据（`historyRecategorizeCandidates` 的判据 ②）。
    ///
    /// ⭐⭐ **为什么它必须是两档，而不是一个字符串**（2026-08-19 W2，AI 的
    /// `ruleUpsertWithHistory` 落地时长出来的）：
    /// · **表单那条路**（`.only`）有一个天然的「旧分类」—— 用户正在编辑的**那一笔**
    ///   改之前是什么分类。判据窄成这样是刻意的：他特意单独标成别的分类的那几笔要保住。
    /// · **AI 那条路**（`.anyOtherThan`）**没有**这样一笔账。「以后星巴克都算餐饮，
    ///   之前的也一起改」里的「之前的」指的是**这条规则从今往后会管到的全部账**，
    ///   而它们此刻散落在若干个分类里（未分类 / 咖啡 / 娱乐…）。
    ///   ⛔ 硬塞一个「旧分类」进去只有两种收场：漏改一大半（静默少做），
    ///   或者按「命中最多的那个分类」猜一个（凭空替用户做了一次裁定）。
    ///
    /// ⚠️⚠️ **两档共用同一份筛选实现**（`historyRecategorizeCandidates`）——
    /// 这正是「同一条规则的过去和未来不许两套标准」那条纪律的延续：分岔只在判据 ②
    /// 这一行上，商户那一维（三级匹配、全表竞争）**一个字都没动**。
    ///
    /// ⚠️ `.anyOtherThan` 的参数是**目标分类**（要改成的那个），不是旧分类：
    /// 「已经在目标分类里的账」本来就不用动，把它们算进 N 会让确认卡上的数虚高，
    /// 而写回去是一次零变化的写入。
    enum MerchantHistoryScope: Equatable, Sendable {
        /// 只动**当前分类 == 这一个**的账（表单那条路）。
        case only(String)
        /// 动**当前分类 ≠ 这一个**的全部账（AI 那条路；参数是目标分类）。
        case anyOtherThan(String)
    }

    /// 批量补齐的**预览**：会改几笔、会动到哪几家店。
    struct MerchantHistoryPreview {
        /// 开关标题「一并改掉这个商户的其他 N 笔」上的那个 N。
        let count: Int
        /// 候选里出现过的商户名（去重，按库里出现的顺序）。
        ///
        /// ⚠️ 确认弹窗必须**点名**它们：判据刻意含第三级「包含」匹配（理由见
        /// `historyRecategorizeCandidates` ①），而包含级已知会把看着毫不相干的店收进来
        /// （`H&M` 捞进 `Fresh Market`；1–2 个字的商户名被任何含它的规则键吃掉）。
        /// 只报一句「其他 N 笔」的话，用户没有任何机会发现这次误伤 —— 而这一步不可撤销。
        let merchants: [String]
    }

    /// 候选预览 —— ⛔ **纯查询，绝不写库**：这个数每次改商户 / 改分类 / 动开关都要重算，
    /// 它一旦有副作用，光是在表单里打字就会改账。
    /// 判据与 `recategorizeMerchantHistory` 是同一份实现（`historyRecategorizeCandidates`）。
    func merchantHistoryRecategorizePreview(merchant: String,
                                            from oldCategory: String,
                                            excluding excludedID: PersistentIdentifier?,
                                            followingRule: Bool) -> MerchantHistoryPreview {
        merchantHistoryRecategorizePreview(merchant: merchant,
                                           scope: .only(oldCategory),
                                           excluding: excludedID,
                                           followingRule: followingRule)
    }

    /// 同上，两档判据的那一份（`.anyOtherThan` 是 AI 那条路专用，见 `MerchantHistoryScope`）。
    func merchantHistoryRecategorizePreview(merchant: String,
                                            scope: MerchantHistoryScope,
                                            excluding excludedID: PersistentIdentifier?,
                                            followingRule: Bool) -> MerchantHistoryPreview {
        let victims = historyRecategorizeCandidates(merchant: merchant, scope: scope,
                                                    excluding: excludedID,
                                                    followingRule: followingRule)
        var seen = Set<String>()
        let names = victims.map(\.merchant).filter { seen.insert($0).inserted }
        return MerchantHistoryPreview(count: victims.count, merchants: names)
    }

    /// 把这个商户历史上**还归在旧分类**的账一并改成新分类，返回**真的改掉**的条数。
    ///
    /// ⛔ 本方法自己**不写规则表**：规则归「记住该商户的分类」那个开关管（`upsertRule`），
    /// 两件事分开 —— 判据里那条「即将落地的规则」只是内存里的候选。
    /// ⛔ 只碰 `category` 这一格。`createdAt` 是**记账时刻**、60 秒幂等守卫锚在它上面，
    /// 批量补分类碰它等于把一批老账的「刚刚记的」重置成现在。
    ///
    /// 调用点在 `updateTransaction` **之后**（`AddTransactionFormView.commitEdit`）：
    /// 那时要跟随的规则已经真的在库里，判据读的是事实，而不是对 `upsertRule`
    /// 走哪条分支的预测。
    @discardableResult
    func recategorizeMerchantHistory(merchant: String,
                                     from oldCategory: String,
                                     to newCategory: String,
                                     excluding excludedID: PersistentIdentifier?,
                                     followingRule: Bool) throws -> Int {
        try recategorizeMerchantHistory(merchant: merchant,
                                        scope: .only(oldCategory),
                                        to: newCategory,
                                        excluding: excludedID,
                                        followingRule: followingRule)
    }

    /// ⭐ 这一批要改的账的**还原凭据**（逐笔旧分类）。⛔ **纯查询**。
    ///
    /// 存在的理由（2026-08-19 W2）：`.anyOtherThan` 那一档下，这 N 笔账的旧分类
    /// **各不相同** —— 于是「撤销」结构上不可能是「反着调一次本函数」
    /// （反向调用会把本来就在目标分类里、这次一根汗毛都没动的账一起冲走）。
    /// 逐笔凭据是唯一算得准的形态，而本仓已经有一份现成的：`BulkRestoreEntry`
    /// （四格反查、跨容器有效、进得了 `AssistantActionLog` 的 JSON）。
    ///
    /// ⚠️ **与落库共用同一份筛选**（`historyRecategorizeCandidates`），⛔ 别在这里另写过滤。
    /// ⚠️ 调用点必须在写入**之前**（写完就只剩新分类了），同
    /// `AssistantActionLog.undoSpec` 那条「必须在 apply 之前算」的纪律。
    func merchantHistoryRestoreCredentials(merchant: String,
                                           scope: MerchantHistoryScope,
                                           excluding excludedID: PersistentIdentifier?,
                                           followingRule: Bool) -> [BulkRestoreEntry] {
        historyRecategorizeCandidates(merchant: merchant, scope: scope,
                                      excluding: excludedID,
                                      followingRule: followingRule)
            .map {
                BulkRestoreEntry(merchant: $0.merchant,
                                 amount: $0.amount,
                                 currency: $0.currencyCode,
                                 date: $0.date,
                                 // 旧分类 —— 要还原回去的那个。
                                 category: $0.category,
                                 // ⚠️ 这一次只碰 `category` 这一格，所以 R-M0 那三格
                                 //    一律留空并把 `touched` 钉成 `.recategorize`：
                                 //    撤销时**只写回它说的那一格**（那块碑在 `touched` 上）。
                                 touched: LedgerEditAction.recategorize.rawValue)
            }
    }

    /// 同上，两档判据的那一份（见 `MerchantHistoryScope`）。
    @discardableResult
    func recategorizeMerchantHistory(merchant: String,
                                     scope: MerchantHistoryScope,
                                     to newCategory: String,
                                     excluding excludedID: PersistentIdentifier?,
                                     followingRule: Bool) throws -> Int {
        // 降级时不能假装成功：内存容器里改掉的分类一退出就没了，而这一步是当着
        // 「不可撤销」说给用户听的（同 `saveAndFinish` 的守卫）。
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        // 折叠大小写：沿用已有拼写，⛔ 别让批量制造出 "Food"/"food" 并存行。
        let canonical = canonicalCategoryName(newCategory)
        // ⚠️ 这道 guard 刻意只挡空串、**不用** `isMeaningfulCategory`：哨兵
        // `Uncategorized` 是交易行上合法的分类值（`updateTransaction` 也这么写），
        // 用户点名要把这 N 笔改回未分类时，静默返回 0 就是「说改 12 笔、实际改 0 笔」。
        // 哨兵不进分类词表那一半由 `ensureCategoryExists` 自己挡（它有同款 guard）。
        // 真正的分叉在上游：新分类是哨兵时 `upsertRule` 根本不会写规则，于是
        // `shouldRememberRule` 判 false → `followingRule` 为 false → 判据退回窄的两级，
        // 不会拿一条永远写不出来的规则去做包含级选取。
        guard !canonical.isEmpty else { return 0 }

        let victims = historyRecategorizeCandidates(merchant: merchant, scope: scope,
                                                    excluding: excludedID,
                                                    followingRule: followingRule)
        // 一笔候选都没有时**连分类行都不建**：0 笔就该是「什么都没发生」。
        guard !victims.isEmpty else { return 0 }

        for txn in victims { txn.category = canonical }
        ensureCategoryExists(name: canonical)
        do {
            // ⚠️ 这里是 `try` 而不是 `try?`：存不下去却回一个「改了 12 笔」就是一张假回执
            //（`updateCategory` 返回值那块碑同一条教训 —— 假的成功比明确的失败更坏）。
            try context.save()
        } catch {
            // ⭐ 存不下去就把这 N 行**在内存里的改动也退掉**。SwiftData 的 `save()` 失败
            // 不会自己回滚脏对象：@Query 驱动的列表会立刻显示这 N 笔的新分类，而 App 里
            // 下一次任何成功的 `save()`（再记一笔账、改一条规则）都会把它们顺带冲进库 ——
            // 用户此刻看到的却是「保存失败」。对一次刚被当着「不可撤销」说出口的批量写入，
            // 这是上面那块碑的镜像失败：明确的失败回执 + 实际改了 N 笔。
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)
        return victims.count
    }

    /// "Uncategorized" 是哨兵值，不是真分类：
    /// 不该进分类词表，也不该被学成规则。大小写不敏感 —— "uncategorized" 也是哨兵。
    ///
    /// ⚠️ 是 `static` 且对外可见，因为「这次保存会不会写规则」的判据
    /// （`AddTransactionFormView.shouldRememberRule`）必须问同一个哨兵定义：
    /// 视图那边自己写一次 `!= "uncategorized"` 就是第二份哨兵定义，
    /// 改掉哨兵值时必然漏掉一处（本仓对「同一件事两份实现」的一贯态度）。
    static func isMeaningfulCategory(_ name: String) -> Bool {
        !name.isEmpty && name.lowercased() != "uncategorized"
    }

    /// 把外部传入的分类名折叠到已有分类的拼写上（trim + 大小写不敏感）。
    ///
    /// "food" 命中已有 "Food" 时返回 "Food" —— 掐死 "Food"/"food" 并存
    /// （AI 输出、手动输入、规则表三路都可能带来大小写不同的同一个分类）。
    /// 没命中时原样（trim 后）返回，由调用方决定要不要建新分类。
    /// ⚠️ `@Attribute(.unique)` 仍是精确唯一 —— 折叠发生在查找层，不碰存储约束。
    /// 分类表就几十行，全量取出在 Swift 侧比对即可（#Predicate 做不了大小写不敏感）。
    /// 每次调用一趟分类表 fetch —— 单次写入路径无所谓；⛔ 循环里别用它，
    /// 导入那种逐行调用要走 `categoryFoldIndex()` 的字典版（口径同一份，见下）。
    func canonicalCategoryName(_ raw: String) -> String {
        Self.foldToCanonical(raw, in: categoryFoldIndex())
    }

    /// 「两个分类名指的是不是同一个分类」的**唯一**判据：trim + `lowercased()`。
    ///
    /// 提成具名函数是因为它现在有四个消费者（`foldToCanonical` / `categoryFoldIndex` /
    /// `historyRecategorizeCandidates` / 下面整套分类管理），而它们原来各写一遍
    /// `.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()`。
    /// 「一个判据两个副本」在本仓已经现形七次 —— 分类管理这一族要靠它回答
    /// 「哪些裸字符串指向要改的这个分类」，判据分了家就会漏改一批账。
    static func categoryFoldKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 大小写折叠的**唯一**实现：trim 后按 `lowercased()` 当键查索引，
    /// 命中还原已有拼写，不命中原样（trim 后）返回。
    /// `canonicalCategoryName`（逐次 fetch 版）与导入的字典版共用这一份 ——
    /// 两处口径一旦分家，导入折出来的分类就会和记账路径对不上。
    private static func foldToCanonical(_ raw: String, in index: [String: String]) -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return clean }
        return index[categoryFoldKey(clean)] ?? clean
    }

    /// 分类表 → 「折叠键（lowercased）: 已有拼写」的索引。
    ///
    /// 同折叠键并存时保留 fetch 顺序里**先来的**那条 —— 与旧实现 `first(where:)`
    /// 同语义（`@Attribute(.unique)` 是精确唯一，"Food"/"FOOD" 理论上可以并存，
    /// 谁当代表本来就取决于 fetch 顺序，这里只是把同一份答案取一次）。
    ///
    /// **为什么值得多这一层**（§B 导入 O(N)，2026-08 实测轮）：`importSnapshot`
    /// 原来每行交易走 `canonicalCategoryName`（全表 fetch）+ `ensureCategoryExists`
    /// （再 fetch + fetchCount）—— 在带着上万 pending inserts 的 context 上，
    /// 每行两三趟 fetch 是 O(N²) 的根：20k 行恢复实测 8.7 分钟
    /// （当时的命令行探针，已不在仓内）。索引在循环外建一次，循环内零 fetch。
    private func categoryFoldIndex() -> [String: String] {
        var index: [String: String] = [:]
        let all = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        for category in all where index[Self.categoryFoldKey(category.name)] == nil {
            index[Self.categoryFoldKey(category.name)] = category.name
        }
        return index
    }

    /// 内部助手：确保分类存在。
    /// 先折叠大小写 —— 已有 "Food" 时传入 "food" 不会再建一行。
    private func ensureCategoryExists(name: String) {
        let canonical = canonicalCategoryName(name)
        guard Self.isMeaningfulCategory(canonical) else { return }

        // canonicalCategoryName 命中已有行时返回的就是已有拼写，
        // 所以这里的精确比对等价于「大小写不敏感地查过一遍」。
        let predicate = #Predicate<TransactionCategory> { $0.name == canonical }
        let count = (try? context.fetchCount(FetchDescriptor(predicate: predicate))) ?? 0

        if count == 0 {
            context.insert(TransactionCategory(name: canonical))
        }
    }

    /// `ensureCategoryExists` 的**字典版**（只给 `importSnapshot` 的循环用）：
    /// 判「存在」查索引而不是 fetchCount，新建的分类**立即回写进索引** ——
    /// 旧实现靠「fetch 看得见 pending inserts」防同一份文件里的 "food"/"Food"
    /// 变体重复建行，索引承接的是同一个不变量。语义与逐次 fetch 版逐字一致。
    private func ensureCategoryExists(name: String, index: inout [String: String]) {
        let canonical = Self.foldToCanonical(name, in: index)
        guard Self.isMeaningfulCategory(canonical) else { return }

        if index[canonical.lowercased()] == nil {
            context.insert(TransactionCategory(name: canonical))
            index[canonical.lowercased()] = canonical
        }
    }

    // MARK: - 分类管理（改名 / 合并 / 删除 / 新建）
    //
    // ⚠️⚠️ **改名必须是原子全量改写，这是这一族唯一的雷。**
    //
    // 分类名在这个库里是**裸字符串**，同一个名字被抄在**四处**：
    //   ① `TransactionCategory.name`        —— 分类行本身（词表，也是 AI `anyOf:` 的取值域）
    //   ② `Transaction.category`            —— 每一笔账各存一份
    //   ③ `CategoryRule.category`           —— 每一条规则各存一份
    //   ④ `RecurringTemplate.categoryName`  —— 每个周期账模板各存一份（可为 nil）
    // 只改 ① 会把账本**裂成两套桶**：老账还叫「餐饮」，新账叫「吃饭」，而概览卡 / 分析页 /
    // 日历 / 回顾页全都按**字符串**分组 —— 同一类钱当场变成两行，且 App 里没有任何界面
    // 能把它们合回去。所以四处必须在**同一个事务**里一起改写（`ContentView.FirstRunSetupView`
    // 与 `defaultCategoryNames` 的两处 ⛔ 注释钉的就是这件事）。
    //
    // ⭐ **全仓 grep 过的另外三处「可能存分类名」，逐条交代，⛔ 别再去改它们**：
    //   · **Widget 快照**（`OverviewWidgetSnapshot`）：字段只有币种、金额、笔数、日期与预算，
    //     **零分类字段**（`WidgetSnapshotStore.swift` 全文 grep `categ` 只命中注释）—— 无事可做。
    //   · **`SaveInsight`**：`SaveInsight.Row.category` 确实是个分类名，但它是每次保存**现算**的
    //     派生值（取数在 `saveInsightFact`，读的就是刚落库的那几行），**不落盘、无缓存** —— 无事可做。
    //   · **交接槽 / 编辑会话**（`DraftHandoffSlot.draftJSON` → `TransactionDraft.categoryName`，
    //     以及 `DraftEditStore` 内存里的会话）：**确实抄了一份**分类名。⛔ **刻意不在这里改写**，
    //     两条理由，都不是懒：
    //       ① 它住在 UserDefaults / 内存，**进不了 SwiftData 的事务** —— `context.save()` 抛错
    //          时回滚不掉，等于把一个不可回滚的副作用塞进一次号称原子的写入；
    //       ② 它是 `@MainActor` 的，而这条路径必须能在 intent / 单测的非隔离上下文里跑。
    //     **代价如实写在这里**：改名前 10 分钟内点过「在 App 里改」、且那张表单一直没弹出来
    //     （被 App 锁或另一张 sheet 挡着）的那一笔，落地时会按**旧名**新建一行分类。
    //     它与「用户在表单的分类框里手打一个新名字」是同一条路径、同样可见（旧名就明摆在
    //     分类框里），不是静默错账 —— 而账本里已有的账一笔都不会受影响。
    //
    // ⛔ **哨兵 `Uncategorized` 既不可改名也不可删除**：它是 `CategoryChip.displayName` 六语显示
    //    映射的锚（库里那一列永远是这几个英文字母，屏幕上按语言显示）。两道 guard 由
    //    `isMeaningfulCategory` 一并承担 —— 那也是全 App 唯一一份哨兵定义。
    //
    // ⚠️ **播种分类被改名之后不再跟随语言**，这是**预期行为**：`defaultCategoryNames` 那七个名字
    //    只在首启那一刻按当时的语言播一次，此后就是普通的用户数据。改名后按新名显示，
    //    切界面语言不会把它变回去 —— 和一个法国用户永远看到 fr 那七个名字是同一条规则。

    /// 一次分类改名（含合并）的**全部后果**。确认弹窗上的数与真正落库的数**共用这一份**。
    ///
    /// ⛔ 别在任何一侧另算一遍：判据一分家就是「说要并 12 笔、实际并了 9 笔」，
    /// 而剩下那 3 笔的去向用户永远看不到（同 `MerchantHistoryPreview` 那块碑）。
    struct CategoryRenamePlan: Equatable {
        /// 源分类**库里的拼写**（点名用）。
        let sourceName: String
        /// 落地后的名字。合并时 = 目标分类**已有的**拼写（大小写折叠命中的那一个）。
        let landingName: String
        /// 目标名字已经是另一个分类 = 这次是**合并**。
        let isMerge: Bool
        /// 会被改写的账 / 规则 / 周期账模板条数（**真的会变的那些**，值已相同的不计）。
        let transactionCount: Int
        let ruleCount: Int
        let templateCount: Int
        /// 一个字节都不会写。用来让「同名改名」在调用点就短路掉（不变量④ 幂等）。
        var changesNothing: Bool {
            transactionCount == 0 && ruleCount == 0 && templateCount == 0
                && sourceName == landingName && !isMerge
        }
    }

    /// 一次删除分类的**全部后果**。同上：弹窗上的数与落库的数共用这一份。
    struct CategoryDeletePlan: Equatable {
        /// 库里的拼写（弹窗点名用）。
        let name: String
        /// 会变成「未分类」的账。
        let transactionCount: Int
        /// 会**一起删掉**的规则。
        let ruleCount: Int
        /// 会被清掉预设分类（改成「到期时按规则表推断」）的周期账模板。
        let templateCount: Int
    }

    /// 改名/合并要动的那几堆东西。预览与落库各取所需，**判据只在这里写一次**。
    private struct CategoryRenameWork {
        let plan: CategoryRenamePlan
        /// 折叠键 == 源的**分类行**（正常只有一行；`@Attribute(.unique)` 是精确唯一，
        /// 历史/导入理论上能留下 "Food" 与 "FOOD" 并存，所以按数组处理）。
        let rows: [TransactionCategory]
        let transactions: [Transaction]
        let rules: [CategoryRule]
        let templates: [RecurringTemplate]
    }

    /// 改名/合并/删除共用的取数：折叠键命中源分类、且当前值**不等于**落地名的那些行。
    ///
    /// 「值已经等于落地名的不算」是幂等的全部实现：同名改名筛出来是三个空数组，
    /// 于是调用点连 `context.save()` 都不会发（不变量④）。
    ///
    /// ⚠️ 全表取出在 Swift 侧过滤：折叠比较 `#Predicate` 表达不了（同 `matchingRule` 的限制）。
    /// 这条路径一辈子只在用户按下「改名/删除」时走一次，不在任何每帧/每击键的路上。
    private func categoryVictims(foldKey: String, landing: String?)
    -> (transactions: [Transaction], rules: [CategoryRule], templates: [RecurringTemplate]) {
        let allTx = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let transactions = allTx.filter {
            Self.categoryFoldKey($0.category) == foldKey && $0.category != landing
        }
        let rules = allRules().filter {
            Self.categoryFoldKey($0.category) == foldKey && $0.category != landing
        }
        let templates = allTemplates().filter {
            guard let name = $0.categoryName else { return false }
            return Self.categoryFoldKey(name) == foldKey && name != landing
        }
        return (transactions, rules, templates)
    }

    private func categoryRenameWork(from oldName: String, to newName: String) -> CategoryRenameWork? {
        let oldKey = Self.categoryFoldKey(oldName)
        let newClean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        // 两头都过哨兵闸：`Uncategorized` 既不能当源（它根本没有分类行）也不能当目标
        //（把一个真分类改名成哨兵值 = 让它在每个界面上都显示成「未分类」，而库里
        //  那一列的语义是「这笔账还没归类」—— 两件不同的事不能共用一个字符串）。
        guard Self.isMeaningfulCategory(oldKey), Self.isMeaningfulCategory(newClean) else { return nil }

        let allRows = (try? context.fetch(
            FetchDescriptor<TransactionCategory>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let rows = allRows.filter { Self.categoryFoldKey($0.name) == oldKey }
        // 源分类不存在 = 没什么可改的。⛔ 别在这里「顺手建一个」。
        guard let primary = rows.first else { return nil }

        // ⭐ 折叠索引**必须排除源分类自己**，否则「只改大小写」这一档会被判成
        //    「改成了自己」而静默变成 no-op：`Food` → `food` 时 `canonicalCategoryName`
        //    会把 `food` 折回 `Food`，用户按了保存却什么都没发生。
        var others: [String: String] = [:]
        for row in allRows where Self.categoryFoldKey(row.name) != oldKey {
            let key = Self.categoryFoldKey(row.name)
            if others[key] == nil { others[key] = row.name }
        }
        let landing = Self.foldToCanonical(newClean, in: others)
        let isMerge = others[Self.categoryFoldKey(landing)] != nil

        let victims = categoryVictims(foldKey: oldKey, landing: landing)
        let plan = CategoryRenamePlan(sourceName: primary.name,
                                      landingName: landing,
                                      isMerge: isMerge,
                                      transactionCount: victims.transactions.count,
                                      ruleCount: victims.rules.count,
                                      templateCount: victims.templates.count)
        return CategoryRenameWork(plan: plan, rows: rows,
                                  transactions: victims.transactions,
                                  rules: victims.rules,
                                  templates: victims.templates)
    }

    /// 改名/合并的**预览** —— ⛔ 纯查询，绝不写库（同 `merchantHistoryRecategorizePreview`：
    /// 这个数在表单里每敲一个字都要重算，它一旦有副作用，光是打字就会改账）。
    /// 名字非法 / 源分类不存在时返回 nil。
    func categoryRenamePlan(from oldName: String, to newName: String) -> CategoryRenamePlan? {
        categoryRenameWork(from: oldName, to: newName)?.plan
    }

    /// **原子全量改写**一个分类的名字。目标名字已经存在（含大小写折叠命中）时即为**合并**。
    ///
    /// 一个事务里改完四处（见本段开头那块碑）：账、规则、周期账模板、分类行。
    /// 返回的 `plan` 与 `categoryRenamePlan` 逐字段相同 —— 弹窗上说的和真的做的是同一件事。
    @discardableResult
    func renameCategory(from oldName: String, to newName: String) throws -> CategoryRenamePlan {
        // 降级容器里改掉的东西一退出就没了，而这一步是当着「不可撤销」说给用户听的
        //（同 `recategorizeMerchantHistory` 的守卫）。
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        guard let work = categoryRenameWork(from: oldName, to: newName) else {
            throw LedgerIntentError.emptyInput
        }
        // 幂等：同名改名（且库里没有大小写/空白变体要归一）**一个字节都不写** ——
        // 连 `context.save()` 和自动备份都不发（不变量④）。
        guard !work.plan.changesNothing else { return work.plan }

        let landing = work.plan.landingName
        for txn in work.transactions { txn.category = landing }
        for rule in work.rules { rule.category = landing }
        for template in work.templates { template.categoryName = landing }

        // ⚠️ **先删重复行、再改名**：`@Attribute(.unique)` 在 save 时校验，
        //    「Food/FOOD 并存时把 Food 改名成 FOOD」这一档若先改名就撞唯一约束。
        //    合并档把源分类行整个删掉（目标行已经在库里）。
        for row in work.rows.dropFirst() { context.delete(row) }
        if work.plan.isMerge {
            if let primary = work.rows.first { context.delete(primary) }
        } else if let primary = work.rows.first, primary.name != landing {
            primary.name = landing
        }

        do {
            // ⚠️ `try` 而不是 `try?`：存不下去却回一份「并了 12 笔」的回执就是假回执
            //（`updateCategory` 返回值那块碑同一条教训）。
            try context.save()
        } catch {
            // 存不下去就把内存里的改动一起退掉 —— SwiftData 的 `save()` 失败不自己回滚脏对象，
            // 而 @Query 驱动的列表会立刻显示新名字，下一次任何成功的 save 都会把它冲进库。
            context.rollback()
            throw error
        }
        // v7（P0-A）：1.0 在这里同步模块库的「种子分类」名单与计次卡的自选分类
        //（`ModuleToggle.renameSeededCategory` / `TallySelection.rename`）；模块库与计次都砍了，两行删除。
        LedgerAutoBackup.write(context: context)
        return work.plan
    }

    /// 删除一个分类的**预览** —— ⛔ 纯查询。名字非法 / 分类不存在时返回 nil。
    func categoryDeletePlan(_ name: String) -> CategoryDeletePlan? {
        let key = Self.categoryFoldKey(name)
        guard Self.isMeaningfulCategory(key) else { return nil }
        let allRows = (try? context.fetch(
            FetchDescriptor<TransactionCategory>(sortBy: [SortDescriptor(\.name)]))) ?? []
        guard let primary = allRows.first(where: { Self.categoryFoldKey($0.name) == key })
        else { return nil }
        // 落地值是哨兵 —— 已经是「未分类」的账当然不算在内。
        let victims = categoryVictims(foldKey: key, landing: nil)
        return CategoryDeletePlan(name: primary.name,
                                  transactionCount: victims.transactions.count,
                                  ruleCount: victims.rules.count,
                                  templateCount: victims.templates.count)
    }

    /// 删除一个分类：账改成哨兵 `Uncategorized`、规则**一起删掉**、周期账模板清掉预设分类、
    /// 分类行删除 —— 全在**同一个事务**里。
    ///
    /// 为什么规则是删而不是改：一条 `Tesco → 已经不存在的分类` 的规则每记一笔就把账归进一个
    /// 词表里没有的名字，等于把刚删掉的分类**从后门种回来**（`save()` 会给它 `ensureCategoryExists`）。
    @discardableResult
    func deleteCategory(_ name: String) throws -> CategoryDeletePlan {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        let key = Self.categoryFoldKey(name)
        guard let plan = categoryDeletePlan(name) else { throw LedgerIntentError.emptyInput }

        let victims = categoryVictims(foldKey: key, landing: nil)
        for txn in victims.transactions { txn.category = "Uncategorized" }
        for rule in victims.rules { context.delete(rule) }
        for template in victims.templates { template.categoryName = nil }

        let allRows = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        for row in allRows where Self.categoryFoldKey(row.name) == key { context.delete(row) }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        // v7（P0-A）：1.0 在这里把被删分类从模块种子名单与计次自选名单里摘掉
        //（`ModuleToggle.forgetSeededCategory` / `TallySelection.forget`）；模块库与计次都砍了，两行删除。
        LedgerAutoBackup.write(context: context)
        return plan
    }

    /// 手动新建一个分类（设置页的 ＋）。
    ///
    /// 返回落地的名字；**已经存在（大小写折叠命中）时返回 nil 且一个字节不写** ——
    /// 调用点据此把保存闸门关掉，不做一次「点了保存、列表里什么都没多出来」的静默失败
    ///（`CategoryRuleFormView.canSave` 那块碑同一条教训）。
    @discardableResult
    func createCategory(named raw: String) throws -> String? {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isMeaningfulCategory(clean) else { throw LedgerIntentError.emptyInput }
        guard existingCategoryName(matching: clean) == nil else { return nil }
        // v7（P0-C1）：用户开的店 —— `isUserCreated`，排在街上现有最大顺序之后（街尾钱庄不在表里）。
        let maxOrder = ((try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? [])
            .map(\.sortOrder).max() ?? -1
        context.insert(TransactionCategory(name: clean,
                                           sortOrder: maxOrder + 1,
                                           isUserCreated: true,
                                           createdAt: StreetClock.now()))
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return clean
    }

    /// 这个名字（大小写折叠后）已经是某个分类了吗 —— 是就返回**库里的拼写**。
    /// 表单的保存闸门与合并提示共用它，⛔ 别在视图里另写一次折叠比较。
    func existingCategoryName(matching raw: String) -> String? {
        let key = Self.categoryFoldKey(raw)
        guard !key.isEmpty else { return nil }
        return categoryFoldIndex()[key]
    }

    /// 首次安装会播种的默认店名（**规范名**，按街上的默认顺序）。**全 App 唯一的一份** —— 转调 `DefaultShops`。
    ///
    /// ⭐ v7（2026-11-09，P0-C1）：原来是「按语言给七个分类名」（中文 7 个 / fr de es pt en 各 7 个），
    /// 那套名字会被永久写进账本、改语言也不跟。v7 起**库里一律存英文规范名**
    /// （Food Coffee Grocery Travel Shopping Fun Home Subs Other，与 `systemKey` 一一对应），
    /// 屏上印什么由 `ShopNaming.displayName` 按当前语言翻 —— 于是切语言店名跟着变，账本不裂。
    /// ⚠️ `language` 形参留着只为源码兼容（1.0 的首启屏还在调它），**不再影响结果**。
    static func defaultCategoryNames(language: String = AppLanguage.current) -> [String] {
        DefaultShops.canonicalNames
    }

    /// 默认店播种：店表为空时种下九家（带 systemKey / iconName / sortOrder）。
    ///
    /// 播种只在**完全空表**时发生一次：用户关掉 / 合并掉某家默认店后绝不回填。
    /// ⚠️⚠️ **`throws` 是 2026-08-18（R-I）改的，⛔ 别改回 `try?`**：存不下去要让调用方看见，
    /// 而不是落在一条没有店的街上（§7-工程-14「假回执」清单的最后一处）。
    /// 姿势逐字照 `saveOrRollback`（这里是 `static`，拿不到实例方法）。
    /// ⚠️ `language` 形参留着只为源码兼容，不再影响播种结果（见 `defaultCategoryNames`）。
    static func seedDefaultCategoriesIfEmpty(context: ModelContext,
                                             language: String = AppLanguage.current) throws {
        let count = (try? context.fetchCount(FetchDescriptor<TransactionCategory>())) ?? 0
        guard count == 0 else { return }

        let now = StreetClock.now()
        for shop in DefaultShops.all {
            context.insert(TransactionCategory(name: shop.canonicalName,
                                               systemKey: shop.systemKey,
                                               iconName: shop.iconName,
                                               sortOrder: shop.sortOrder,
                                               createdAt: now))
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
    
    /// 账本里真的用过的币种，按用得多少排。
    ///
    /// 用来给确认时的币种候选排序 —— 比硬编码一串 GBP/CNY/EUR/USD/HKD 有意义得多：
    /// 你在英国记账，没理由每次都被问要不要记成 HKD。
    /// 只看最近 200 笔，够反映当前的消费习惯，也不至于把整个账本读一遍。
    func recentCurrencies(limit: Int = 4) -> [String] {
        var descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 200
        let recent = (try? context.fetch(descriptor)) ?? []
        let counts = Dictionary(grouping: recent, by: \.currencyCode).mapValues(\.count)
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    /// 这家商户在账本里的既往币种（§0.10 二期：证据议会的 history 信号家族）。
    ///
    /// **刻意不建新表**：这是账本事实的**实时派生** —— 规则表已经是这个 App 唯一
    /// 「成本随时间增长」的地方（见上「规则与分类管理」的注释），第二张会腐烂的表
    /// 坚决不加。用户改错一笔历史，这里的答案立刻跟着变（自愈），零维护状态。
    ///
    /// 匹配口径与 `matchingRule` 同款三级：精确相等 → 归一化相等 → 归一化包含
    /// （短边 ≥ 3 才算，防 "co" 这类短串误伤）。窗口与 `recentCurrencies` 同款
    /// 最近 200 笔 —— 够反映当前习惯，不必读整个账本。
    ///
    /// 裁决规则：**多数决，并列取最近**（fetch 已按日期降序，首见下标越小越新）。
    ///
    /// 消费端是 `DraftAudit` 的证据议会：off-image 强票（1.0），但**永不单独翻案**
    /// （弹劾门槛二要求 ≥1 张 on-image 票，A4 反事实测试钉死）——
    /// 采集在 intent/PhotoBackfill，以参数传进 `decideCurrency` / `audit`。
    ///
    /// ⚠️ 入口闸是 `DraftAudit.isUnusableMerchant`（⛔ 不只是空串）：「支付成功」/ `Done` / `none`
    ///   这类付款状态词与哨兵**不是一家店**，拿它们去查会让所有没认出店名的截图共用一个币种桶。
    ///   两条采集管线（`PhotoBackfillPipeline` / `SmartLedgerImageIntent`）在调用点按同一判据先短路，
    ///   这道闸让函数自己也拒绝 —— 第三个调用方不必记得先判一次。
    func merchantCurrencyHistory(for merchant: String) -> (code: String, count: Int)? {
        let cleanName = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !DraftAudit.isUnusableMerchant(cleanName) else { return nil }
        let target = Self.normalizeMerchant(cleanName)

        var descriptor = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 200
        let recent = (try? context.fetch(descriptor)) ?? []

        let matches = recent.filter { txn in
            let other = txn.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            if other == cleanName { return true }                       // ① 精确
            guard !target.isEmpty else { return false }
            let key = Self.normalizeMerchant(other)
            guard !key.isEmpty else { return false }
            if key == target { return true }                            // ② 归一化相等
            return (key.contains(target) || target.contains(key))       // ③ 包含（短边 ≥3）
                && min(key.count, target.count) >= 3
        }

        var counts: [String: Int] = [:]
        var firstSeen: [String: Int] = [:]
        for (index, txn) in matches.enumerated() {
            let code = txn.currencyCode.uppercased()
            guard DraftAudit.isKnownCurrencyCode(code) else { continue }
            counts[code, default: 0] += 1
            if firstSeen[code] == nil { firstSeen[code] = index }
        }
        let winner = counts.max { a, b in
            if a.value != b.value { return a.value < b.value }
            // 并列：首见下标大的（更旧的）排后面 —— 取最近。
            return (firstSeen[a.key] ?? .max) > (firstSeen[b.key] ?? .max)
        }
        return winner.map { ($0.key, $0.value) }
    }

    // MARK: - 周期账模板（设计意图见 RecurringTemplate.swift 文件头）

    /// 列出全部模板（按下一次到期日排序，最近要到期的在前）。
    func allTemplates() -> [RecurringTemplate] {
        let descriptor = FetchDescriptor<RecurringTemplate>(
            sortBy: [SortDescriptor(\.nextDueDate)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 新建周期账模板。金额校验与交易一致（负数 = 周期性入账，0 非法）。
    ///
    /// - Parameter entryKind: 到期入账那一笔的资金流动档位（V6）。nil = 普通消费。
    ///   ⚠️ 归一走 `LedgerEntryKind.normalized`（trim + 空串折 nil），**⛔ 不校验值域** ——
    ///   与 `save()` 那一格逐字同一条纪律：不认识的串原样留着（碑在 `LedgerEntryKind`）。
    ///   能选哪几档由**视图层**的 `RecurringTemplate.selectableKinds` 说了算，不是这里。
    /// - Parameter accountName: 到期入账那一笔属于哪张储值卡（V8，2026-09-01 W2）。nil = 不属于任何卡。
    ///   ⚠️ 归一同上（`LedgerEntryKind.normalized`），⛔ 同样不校验值域 ——
    ///   它与 `Transaction.accountName` 是同一种自由文本，判据全在 `StoredValueBalance` 那一侧。
    @discardableResult
    func addTemplate(merchant: String,
                     amount: Double,
                     currency: String,
                     categoryName: String? = nil,
                     period: String,
                     nextDueDate: Date,
                     entryKind: String? = nil,
                     accountName: String? = nil) throws -> RecurringTemplate {
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMerchant.isEmpty else { throw LedgerIntentError.emptyInput }
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else {
            throw LedgerIntentError.invalidAmount
        }
        guard RecurringTemplate.validPeriods.contains(period) else {
            throw LedgerIntentError.invalidPeriod
        }
        // 空币种在这里必须**抛错**而不是兜底：模板是用户在表单里亲手填的，
        // 币种是必填项，静默替他选一个本币等于替他做决定。
        // （导入路径不同 —— 那边丢账比丢币种严重，所以走兜底，见 importSnapshot。）
        let cleanCurrency = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanCurrency.isEmpty else { throw LedgerIntentError.emptyInput }

        // 分类同样走大小写折叠；空串还原成 nil（= 到期时按规则表推断）。
        let cleanCategory = canonicalCategoryName(categoryName ?? "")
        let template = RecurringTemplate(
            merchant: cleanMerchant,
            amount: amount,
            currency: cleanCurrency,
            categoryName: cleanCategory.isEmpty ? nil : cleanCategory,
            period: period,
            nextDueDate: nextDueDate,
            // 锚日跟着**所存的** nextDueDate 走 —— 视图层因此零改动：
            // 用户在 DatePicker 里选的那个日号就是他要的日号。
            anchorDay: Self.anchorDay(of: nextDueDate),
            entryKind: LedgerEntryKind.normalized(entryKind),
            accountName: LedgerEntryKind.normalized(accountName)
        )
        context.insert(template)
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return template
    }

    /// 编辑既有模板。校验口径与新建一致 —— 编辑路径不该更宽松。
    ///
    /// - Parameter entryKind: 档位那一格的新值（V6）。⭐ 形态是 `FieldEdit` 而**不是**
    ///   一个裸 `String?`：传裸 `String?` 的话，「这次不关心」与「用户把它改成了普通」
    ///   长得一模一样，于是任何一次「只改个金额」的编辑都会把档位悄悄写成 nil，
    ///   而屏幕上唯一的变化是那一行末尾的小箭头没了。
    ///
    ///   ## ⚠️⚠️ 2026-09-01 P2 W2 改判：**两边不再「刻意不同构」，同走一份判据**
    ///
    ///   这里原来写着「⛔ 两边刻意不同构，别照表单补齐」，理由是模板那一行是一颗
    ///   恒定三档、⛔ 不摆名单外当前值的 `Picker` ⇒ `LedgerKindEdit.plan` 的 ③④ 两道
    ///   触发面结构上不存在。**那个前提今天没有了**：模板那一行已经和记账表单一样换成了
    ///   「去向」（`LedgerDestination` + `DestinationMenu`，两边连控件都是同一个），
    ///   于是「认不出的串 / 模块已关 / 菜单表达不了的组合」在这一行上同样会落进**兜底格**
    ///   （`LedgerDestination.legacy`），而那正是 `LedgerKindEdit.jointPlan` 的 ②③ 接管的东西。
    ///   ⇒ 调用方（`RecurringTemplateFormView.destinationEdit`）今天直接调那份**联合计划**，
    ///     ⛔ 别再在视图里给这两格各写一份 `.keep` 判据（四道的逐条理由全在 `jointPlan` 上）。
    ///   ⚠️ 仍然成立的**唯一**不对称：模板够不着 `.loan`（`RecurringTemplate.selectableKinds`
    ///     里那条**硬否决**），于是 `plan` 的第 ④ 道（`loanRepay` vs `loanOut`）在这条路上
    ///     永远不触发 —— 那是「用不上」，⛔ 不是「不适用」，别据此把它从联合计划里摘掉。
    ///   ⚠️ 默认值 `.keep` 让所有旧调用点一字不动。
    /// - Parameter accountName: 卡名那一格的新值（V8，2026-09-01 W2）。三种语义与
    ///   `entryKind` 逐字相同（`.keep` / `.set(nil)` = 用户把它清掉了 / `.set(x)` = 改成某张卡）。
    ///   ⭐⭐ **它必须与 `entryKind` 在同一次调用里一起写**：屏幕上那两格是**一次选择**
    ///   （一行「去向」），分两次写就会落出「档位改回了普通、卡名还留着健身卡」这种
    ///   菜单里根本选不出来的组合 —— 那条模板到期时会记出一笔既算进本月合计、
    ///   又挂在某张卡余额上的账（同 `LedgerKindEdit.jointPlan` 头上那段）。
    @discardableResult
    func updateTemplate(_ template: RecurringTemplate,
                        merchant: String,
                        amount: Double,
                        currency: String,
                        categoryName: String?,
                        period: String,
                        nextDueDate: Date,
                        isActive: Bool,
                        entryKind: FieldEdit<String?> = .keep,
                        accountName: FieldEdit<String?> = .keep,
                        asOf now: Date = Date()) throws -> RecurringTemplate {
        let cleanMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMerchant.isEmpty else { throw LedgerIntentError.emptyInput }
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else {
            throw LedgerIntentError.invalidAmount
        }
        guard RecurringTemplate.validPeriods.contains(period) else {
            throw LedgerIntentError.invalidPeriod
        }
        let cleanCurrency = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanCurrency.isEmpty else { throw LedgerIntentError.emptyInput }

        let anchor = Self.anchorDay(of: nextDueDate, keeping: template.anchorDay)
        // Resuming skips the paused cycles, including today; it never creates catch-up entries.
        // Compute before mutating so an invalid schedule cannot partially change the template.
        let effectiveDue = !template.isActive && isActive
            ? try Self.nextFutureDueDate(nextDueDate, period: period, anchorDay: anchor, asOf: now)
            : nextDueDate
        let cleanCategory = canonicalCategoryName(categoryName ?? "")
        template.merchant = cleanMerchant
        template.amount = amount
        template.currency = cleanCurrency
        template.categoryName = cleanCategory.isEmpty ? nil : cleanCategory
        template.period = period
        template.nextDueDate = effectiveDue
        template.isActive = isActive
        // 锚日跟着新的 nextDueDate 重设：用户在模板页把日期改到 31 号，
        // 表达的就是「以后每月 31 号」—— 这也是**存量退化模板唯一的修复入口**
        // （迁移只能把现状冻住，原始日号已不可恢复，见 LedgerSchemaV3 的注释）。
        // ⚠️ `keeping:` 不能省 —— 跳过/撤销跳过也会经过这里
        // （`RecurringTemplatesView.setNextDue`），而跳过写回的是一个被钳过的日期。
        // 理由与已知代价见 `anchorDay(of:keeping:)`。
        template.anchorDay = anchor
        // 档位（V6）与卡名（V8）：`.keep` 时一个字节都不碰（见两个参数上那两段碑）。
        // ⚠️ 归一都走 `LedgerEntryKind.normalized`（trim + 空串折 nil）—— 与 `save()` /
        //    `updateTransaction` 逐字同一条唯一归一，⛔ 别在这里另写一遍。
        if case .set(let kind) = entryKind {
            template.entryKind = LedgerEntryKind.normalized(kind)
        }
        if case .set(let name) = accountName {
            template.accountName = LedgerEntryKind.normalized(name)
        }
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
        return template
    }

    /// 删除模板。只删模板本身 —— 已经确认入账的交易是普通账，绝不跟着删。
    ///
    /// ⚠️ **`throws` 是 2026-08-18（R-G）改的，⛔ 别改回 `try?`**（§7-工程-14 的第七处，
    /// 也是这条清单上倒数第二处）。原来内部一句 `try? context.save()`，而删模板的回执
    /// 就是「那一行从列表里消失」—— 存不下去时行照样没了、确认框照样关掉，
    /// 下次进这一页它又回来了，而**模板删掉本来是不可回收的**，用户只会以为自己删错了地方。
    /// 判据与 `delete(_:)` / `deleteRule(_:)` 逐字同一条：**假的成功回执比明确的失败更坏**。
    ///
    /// ⚠️ `saveOrRollback` 里那句 `rollback()` 不能省：SwiftData 的 `save()` 失败
    /// **不自己回滚**已经标记删除的对象，而 @Query 驱动的列表会立刻少一行 ——
    /// 下一次任何成功的 save 都会把这次「没存进去的删除」补进库。
    func deleteTemplate(_ template: RecurringTemplate) throws {
        context.delete(template)
        try saveOrRollback()
        LedgerAutoBackup.write(context: context)
    }

    /// 到期待确认的模板：到期日**落在 `asOf` 那一天或更早**，且启用中。
    ///
    /// ⚠️ 上界是「今天结束」而不是「此刻」，理由是 `nextDueDate` 带着**时分秒**：
    /// 新建表单的默认值是 `Date()`（含创建那一刻的时分），`DatePicker` 又只显示日期，
    /// 于是「晚上 21:40 登记的房租」在到期当天从 00:00 到 21:39 **一个字都不提示** ——
    /// 整个白天首页装作没这回事，而这正是用户要靠它记起来的那一天。
    /// 而且 `advanceDueDate` 保留时分，一次建错跟一辈子（每期都卡在 21:40）。
    ///
    /// 改上界是**零迁移**的：对已经存在的模板立即生效，不需要动任何存量数据。
    /// （新建/编辑时把时分归一到固定时刻是另一件事，由视图层做。）
    ///
    /// 与 `upcomingRecurringTotal` 的「待付」互斥：那边的下界用同一个 `cutoff`，
    /// 否则今天到期的那一期会**同时**出现在到期横幅和待付合计里，被算两遍。
    ///
    /// ⭐ **它与 `dueTemplatesTotal` 刻意没有 `startDay` 形参，⛔ 别顺手补上**
    /// （2026-08-21 R-AG，跟「待付」那一族一起想清楚的）。理由不是漏了，是**它根本不读月窗口**：
    /// 判据只有 `isActive` 与「`nextDueDate` 早于今天结束」，一个 `MonthPeriod` 都不碰 ——
    /// 这正是 `Services/MonthPeriod.swift` 文件头「**不跟随**」那张表里逐字点名的
    /// `dueTemplates` / `advanceDueDate` / `logDueTemplate`（**那是真实扣款日，不是账单周期**）。
    /// 补一个不起作用的形参 = 让调用方以为传进来的值有用，比没有还糟。
    /// ⇒ 这一族**天生就是密封的**：换一台留着 `monthPeriodStartDay` 的模拟器，它的答案一个字不变。
    func dueTemplates(asOf: Date = Date()) -> [RecurringTemplate] {
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: 1,
                                   to: calendar.startOfDay(for: asOf)) ?? asOf
        let predicate = #Predicate<RecurringTemplate> { template in
            template.isActive && template.nextDueDate < cutoff
        }
        let descriptor = FetchDescriptor<RecurringTemplate>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.nextDueDate)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 到期待确认的模板**按币种分组的合计**（「已到期、还没确认的那些钱」）。
    ///
    /// **为什么必须有**：这笔钱在全 App 的三个数字里一个都不出现 —— 首页概览卡只有
    /// 「已花」和「待付」，而 `upcomingRecurringTotal` 的下界正好把逾期期次排除在外；
    /// 到期横幅、二合一横幅、周期账页 caption 一律只写「N 笔」。
    /// 于是「房租 €1,800，8/7 到期一直没确认」这件事，在整个 App 里只以「1 笔」的形式存在，
    /// 三个数字里出现的钱是 €0。金额要钻进 sheet 才逐行可见。
    ///
    /// 口径 = **直接对 `dueTemplates(asOf:)` 的返回值逐条求和**，三条好处：
    /// · 与到期横幅的「N 笔」**结构性同源**（同一个 fetch，不可能对不上）；
    /// · 与 `upcomingRecurringTotal` **天然互斥**（一个只算 `< cutoff` 的当期、
    ///   一个只算 `>= cutoff` 的后续期次），同一笔钱不会被计两遍；
    /// · 跨月逾期照样有数。⛔ 别改成「本月内且 < cutoff 的期次」那种口径 ——
    ///   实测：7/28 到期一直没确认、今天 8/10，那种口径给空，
    ///   而 `upcomingRecurringTotal` 此时已经把 8/28 那期算成 €1,800，
    ///   横幅上会渲染出「1 笔 · €0 待确认」。
    ///
    /// ⚠️ **一条模板只算一期**（就是它当前欠着的那一期），与横幅的笔数一一对应。
    /// 欠了三期的模板在这里也只算一期 —— 与「每确认一次只推进一期」的逐期确认流一致。
    /// 空币种的模板跳过（渲染不出可读的金额），与 `upcomingRecurringTotal` 同款。
    /// ⚠️ 分组保留**每一期**（`sortedByAmounts`）而不是就地累加：合计要走显示基准
    /// （`Σ round(aᵢ)`，§7-42）—— 到期横幅上那个数的可见组成部分就是周期账页上逐条列着的
    /// 那几期，两处必须加得起来。对合法输入零行为变化。
    ///
    /// ⭐⭐ **V6 裁定（R-R）：到期这一族含全部档位，⛔ 不接判据 —— 而且这一格是四格里
    /// 唯一一个「筛了就会把功能弄死」的。**
    /// 三条，从硬到软：
    /// ① `dueTemplates` 是**待办清单**，不是钱的合计。筛掉一条充值模板 = 它**永远不会
    ///    出现在到期横幅、也永远进不了 `RecurringDueSheet`**，而 `logDueTemplate` 的
    ///    App 内唯一调用点就在那张 sheet 里 ⇒ 那条模板**再也无法被确认入账**，
    ///    到期日永远停在那一天。功能当场死掉。
    /// ② 笔数与金额**必须同源**（同一个 `dueTemplates(asOf:)` 的两种投影，见上文）。
    ///    筛金额不筛笔数 = 横幅上「3 笔 · £48」而 sheet 里列着 4 行，两个数当场对不上。
    /// ③ 这个数答的是「这几件待办各自的票面加起来」。⭐ 它与「待付」是**两拨互斥的期次**
    ///    （代码里早有整段注释），所以两者含同一批档位，读起来才是同一件事的两个时态。
    ///
    // spending-basis: 到期待确认是**待办清单**（笔数与金额同源），不是「花了多少」——
    // 含全部档位；筛掉的那条模板会永远进不了确认 sheet，见上面那块碑第 ① 条。
    func dueTemplatesTotal(asOf: Date = Date()) -> [(currency: String, total: Double)] {
        var amounts: [String: [Double]] = [:]
        for template in dueTemplates(asOf: asOf) {
            let code = template.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !code.isEmpty else { continue }
            amounts[code, default: []].append(template.amount)
        }
        return Self.asTotals(Self.sortedByAmounts(amounts))
    }

    /// 用户确认「这一期发生了」：按模板记一笔账（date = 该期到期日）+ nextDueDate
    /// 前进一个周期，**两件事在同一次事务里落地**。
    ///
    /// ⚠️ 一次只前进**一期**。错过多期时（模板到期两个月没打开 App），
    /// 每确认一次记一期、推进一期，下一期若仍到期就还在待确认列表里 ——
    /// 让用户逐期过目，而不是一口气静默补 N 笔（那正是「无确认不进账本」要防的）。
    ///
    /// ⭐⭐ **原子性：推进排在 `save(...)` 之前，这就是全部修法**（2026-08-24，原 §7-79）。
    /// 依据是 SwiftData 的 `context.save()` 提交的是**整个 context 的 pending 变更**，
    /// 不只刚 insert 的那一行 —— 于是「那笔账」和「推进后的模板」是同一次提交，
    /// 中间被强杀也再落不出「账已记、期未推进」那种残余；存不下去时 `save()` 内部的
    /// `saveOrRollback` 一次 `rollback()` 把两者一起撤掉，方向同样自洽。
    /// ⛔ **不需要给 `save()` 加 side-effect 形参**（挂账里写的那条修法方向是**假的**：
    /// 那要改 `saveOrRollback` 全部调用者，而这里一个形参、一个调用点都不用动）。
    /// ⛔ 别把推进挪回 `save(...)` 之后 —— 那正是这条 bug 本身。
    ///
    /// - Parameter amountOverride: 这一期的实际金额与模板不同时传它（**只影响这一笔账，
    ///   不改模板**）。周期账瞄准的是「房租/账单/订阅」，而水电燃气这类账单**每期金额都在变** ——
    ///   没有这个出口，逐期确认流只剩三条歪路：照模板记错、先去改模板（把一次性波动
    ///   焊成新常态）、或事后翻详情页改。
    ///   ⚠️ 传进来的值**必须已经带好符号**：`RecurringTemplate.amount` 为负表示周期性入账，
    ///   符号的所有权留在模板，由调用方按 `template.amount` 的正负给用户输入的正数取负 ——
    ///   manager 不替它猜。金额合法性由 `save()` 那道校验统一负责（非有限/0/≥1e12 抛错）。
    @discardableResult
    func logDueTemplate(_ template: RecurringTemplate,
                        amountOverride: Double? = nil) throws -> SaveOutcome {
        // 这一期的到期日 = 那笔账的交易日期。⚠️ 必须在推进**之前**抓住它。
        let dueDate = template.nextDueDate
        // 推进带上模板的锚日 —— 没有它，1/31 的房租一撞二月就永久变成 28 号。
        template.nextDueDate = Self.advanceDueDate(dueDate,
                                                   period: template.period,
                                                   anchorDay: template.anchorDay)

        let outcome: SaveOutcome
        do {
            // 走统一的 save 入口：金额校验、分类折叠、幂等守卫一个不少。
            // 同一期连点两次会撞幂等守卫（同商户金额币种同日 + `duplicateGuardWindow`
            // 之内），如实上报；不同期的 date 差着整个周期，不会误撞。
            let saved = try save(
                amount: amountOverride ?? template.amount,
                currency: template.currency,
                merchant: template.merchant,
                date: dueDate,
                category: template.categoryName,
                // ⭐⭐ **V6 那一列在这里、也只在这里离开模板表**（R-R）：模板上的档位是
                // 「到期时该给那一笔账写什么」，写下去之后它就是一笔普通的 `Transaction`，
                // 与手记的充值/存入毫无区别 —— 全 App 的「算不算进合计」判据（`monthTotals`
                // 那一族）因此**一行代码都不用改**就把它接住了。
                // ⛔ 别在这里 filter、别在这里判「这一档要不要记」：模板到期了就是到期了，
                //    档位只决定那一笔账**是什么**，不决定它**记不记**。
                entryKind: template.entryKind,
                // ⭐⭐ **V8 那一列同样在这里、也只在这里离开模板表**（2026-09-01 P2 W2）。
                // 这一格是「孤儿充值黑洞」的补丁本身：V6~V7 年代一条充值模板落库时
                // **只带得动档位**，于是那一笔既不进本月合计（`topUp` 不计入）、
                // 也不进任何一张卡的余额（`StoredValueBalance` 按 `accountName` 分桶）——
                // 钱从两个屏幕上同时消失。带上卡名之后它就是一笔与手记**逐位相同**的充值，
                // 卡余额那条算式因此**一行代码都不用改**就把它接住了。
                // ⚠️ 存量模板这一格恒 nil（V7→V8 是纯加法的轻量迁移，⛔ 不回填）——
                //    那些模板照旧记出孤儿充值，它们的出口是口袋页那一行「没写卡名的充值」
                //    和用户自己进表单补一次，⛔ 不在这里替他猜（碑在 `migrateV7toV8`）。
                accountName: template.accountName
            )
            if saved.wasDuplicate {
                // ⚠️ 守卫命中那条路上，`save()` 在 insert **之前**就 return 了 ——
                //    整条路一次 `context.save()` 都没有 ⇒ 上面那次推进此刻**只在内存里**，
                //    得在这里补一次提交，否则它会等着被下一次任意写入顺手冲进库（或强杀丢掉）。
                // ⚠️ 推进本身照常发生，⛔ 别改成「撞守卫就不推进」：撞守卫恰恰说明这一期的账
                //    已经在库里了，不推进 = 这一期永远停在待确认列表里，等窗口一过就是第二笔。
                //    这条语义由 `doubleConfirmingOnePeriodReportsDuplicate` 钉着。
                try saveOrRollback()
                // 这条路上 `save()` 早退在它自己那次备份调度**之前** —— 备份只能由这里发。
                //（走完 insert 的那条路不必再发一次：那次调度已经拍在推进落库之后。）
                LedgerAutoBackup.write(context: context)
            }
            outcome = saved
        } catch {
            // ⚠️ `save()` 有一条**在碰 context 之前**就抛的路（金额校验：非有限 / 0 / ≥1e12，
            //    `amountOverride` 就是它的现实入口）。那条路上没有任何 rollback 替我们退掉
            //    上面那次预先推进，留着它 = 「期推进了、账没记」—— 而且不必再有人调本函数：
            //    **任何别的成功写入**都会把这份没存进去的推进一起冲进库（`saveOrRollback`
            //    那块碑写的就是这件事，本机 macOS 26 SDK 上用同构探针复现过）。
            // ⚠️ 判据是「值对不对」而不是「有没有 rollback 过」：SwiftData 的 `rollback()`
            //    之后直接读这个对象的属性**可能仍是脏值**（同一探针实测），照值比才两条路都对。
            if template.nextDueDate != dueDate { template.nextDueDate = dueDate }
            throw error
        }
        // ⭐⭐ **写入侧标记**（2026-08-25，§7-79 的 AI 旁路那半条）：由**写入方自己**
        // 说出「这一行是逐期确认来的」，而不是靠某个 UI 宿主在旁边举旗。今天本函数有
        // **2 个**生产调用点（`RecurringDueSheet.log` + AI 能力 `recurringConfirmDue`），
        // 通向 **3 条**用户可达的路（那张 sheet 有两个呈现宿主）—— 一处都不用改就全被盖住，
        // 将来第四条也是；旧那面旗 `RecurringConfirmGate` 因此可以整个删掉
        //（墓碑留在 `RecurringTemplatesView`）。语义与判据写在 `RecurringConfirmSignal` 上。
        // ⚠️⚠️ 撞幂等守卫那条路**不标**（2026-08-25 订正，原来这里写的是「也标」）：
        //   那一支还回来的是**库里既有的那一行**（`save()` 里 `wasDuplicate: true` 那个 return），
        //   而它是谁写的，本函数并不知道。两种可能都轮不到在这里标：
        //   · 是这个模板上一次确认写的 ⇒ 槽里**已经**是它，再标一遍是空操作（⑤ 钉着）；
        //   · 是别的路径（手记 / AI / 另一条模板）早先写的 ⇒ 标它就是拿**别人的行**盖掉
        //     本次真正写下的那一行。而 `RecurringConfirmSignal` 只有一个槽，于是槽会被
        //     **反向**拨回一行更旧的账 —— 同构探针跑过这个序：确认 T2 插入 N → 确认 T1
        //     插入 C → 确认与 T2 同形的第二条模板（App 对模板不去重）撞守卫还回 N ⇒
        //     槽 = N，而最新那一行是 C，读者问 C 得到 false（⑧ 钉着）。
        //     顺带还会把用户**手记**的那一笔贴上标（60 秒内手记同商户同额同日、
        //     再从周期账页确认同一期），而手记正是跳月闸要服务的主场景 ——
        //     标了它就等于把「在过去的月份记账屏幕毫无反应」那条静默失败原样修回去。
        //   ⇒ 一句话：**标记只落在本次真的 insert 的那一行上。**
        // ⚠️ 抛错那条路同样标不到（上面 `catch` 已经 `throw` 出去了）——那正是要的：
        //   一行都没落库，也就没有任何行需要被认出来。与上面那条合起来是同一句话：
        //   **本次没写下新的一行，就不动那个槽。**
        // ⛔ 别把这一句挪进 `save()`：那是全 App 唯一的写入口，标在那儿等于给每一笔手记
        //   也贴上这张标，跳月闸当场全灭。
        if !outcome.wasDuplicate {
            recurringSignal.markLogged(outcome.transaction.id)
        }
        return outcome
    }

    // ⛔ 这里原来还有一个 `skipDueTemplate`，已删除（App 内零调用）。
    //    「跳过这期」走的是 `RecurringTemplatesView.setNextDue` → `updateTemplate`，
    //    那条注释白纸黑字写着为什么**不**用 skipDueTemplate：它是 `try?` 吞错的，
    //    保存失败时一声不响，而计数照加、收工时会报一个从未落库的跳过。
    //    留着一个「注释在教人别调它」的方法，只会让下一个人调它。

    /// 到期日前进一个周期。用 Calendar 计算 —— 「一个月」不是 30×86400 秒：
    /// 1 月 31 日的下一期是 2 月 28/29 日，夏令时切换日也不是 24 小时。
    ///
    /// - Parameter anchorDay: 这一档周期账的日号（1...31）。**0 = 没有锚日，保持旧行为。**
    ///   有锚日时，加完月/年之后把日号钳回 `min(anchorDay, 目标月的天数)` ——
    ///   这才是「每月 31 号」的正确语义：1/31 → 2/28 → **3/31** → 4/30 → 5/31。
    ///   没有它，Calendar 的钳位结果会被原样写回 `nextDueDate` 当成下一期的锚点，
    ///   日号只降不升，撞一次短月就永久掉一级（实测 1/31 → 2/28 → 3/28 → 4/28…；
    ///   而且不必等二月，3/31 → 4/30 → 5/30 一样掉）。
    ///   weekly 档不看它 —— 周期是 7 天，没有「日号」这回事。
    ///
    /// ⛔ 别改成「粘性月末」（月末的下一期还是月末）：实测它把 30 号弄得**更错**
    ///   （2026-01-30 → 02-28 → **03-31**），还会把一个真实存在的「每月 28 号」模板
    ///   （在平年二月建的）静默升格成月末。改错方向比不改更糟。
    static func advanceDueDate(_ date: Date, period: String, anchorDay: Int = 0,
                               calendar: Calendar = .current) -> Date {
        switch period {
        case RecurringTemplate.periodWeekly:
            return calendar.date(byAdding: .weekOfYear, value: 1, to: date) ?? date
        case RecurringTemplate.periodYearly:
            guard let stepped = calendar.date(byAdding: .year, value: 1, to: date) else { return date }
            return applyAnchorDay(anchorDay, to: stepped, calendar: calendar)
        default:
            // 合法值只有三种（写入口校验过），default 即 monthly。
            guard let stepped = calendar.date(byAdding: .month, value: 1, to: date) else { return date }
            return applyAnchorDay(anchorDay, to: stepped, calendar: calendar)
        }
    }

    /// First scheduled day after today, using the same cadence and month-end anchor as logging.
    /// The bound rejects corrupt schedules before any write (10,000 weeks covers 192 years).
    static func nextFutureDueDate(_ date: Date, period: String, anchorDay: Int,
                                  asOf now: Date, calendar: Calendar = .current) throws -> Date {
        guard date.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite,
              RecurringTemplate.validPeriods.contains(period),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        else { throw LedgerIntentError.invalidPeriod }
        var due = date
        for _ in 0..<10_000 {
            if due >= tomorrow { return due }
            let stepped = advanceDueDate(due, period: period, anchorDay: anchorDay, calendar: calendar)
            guard stepped > due else { throw LedgerIntentError.invalidPeriod }
            due = stepped
        }
        throw LedgerIntentError.invalidPeriod
    }

    /// 把日号钳回 `min(anchorDay, 目标月天数)`。
    ///
    /// 实现刻意用「加整数天」而不是「把日期拆成 components、改 day、再拼回去」：
    /// 拆装那条路会**静默丢掉亚秒精度**（`dateComponents` 不带 `.nanosecond` 就截到整秒），
    /// 于是 `advanceDueDate` 的返回值不再逐字节等于 `date(byAdding:.month)` ——
    /// 两条老单测当场挂给我看过。加整数天则原样保留时分秒和亚秒
    /// （晚上 21:40 建的房租每一期都还是 21:40 —— `dueTemplates` 的上界注释依赖这条），
    /// 且跨夏令时按日历语义走（保墙上时间，不是死加 86400 秒）。
    ///
    /// 目标日号必然 ≤ 当月天数（`min` 保证），当前日号也是，所以加完仍在同一个月内。
    private static func applyAnchorDay(_ anchorDay: Int, to stepped: Date, calendar: Calendar) -> Date {
        guard anchorDay >= 1,
              let span = calendar.range(of: .day, in: .month, for: stepped) else { return stepped }
        let target = min(anchorDay, span.count)
        let current = calendar.component(.day, from: stepped)
        guard target != current else { return stepped }
        return calendar.date(byAdding: .day, value: target - current, to: stepped) ?? stepped
    }

    /// 从一个到期日反推锚日（写入口用）。
    ///
    /// - Parameter keeping: 模板**已有**的锚日。`date` 与它仍然自洽时（即
    ///   `day(date) == min(keeping, 该月天数)`）保留旧值，不要按当前日号覆盖。
    ///
    /// ⚠️ 这一条是整个修法的成败所在。「跳过这期」走的是
    /// `RecurringTemplatesView.setNextDue` → `updateTemplate`，而跳过写回的正是一个
    /// **被钳过的**日期：锚日 31 的模板从 1/31 跳到 2/28，若在这里无条件按 28 覆盖，
    /// 锚日当场退化成 28 —— 加了一整个 schema 版本的修法会被跳过按钮一键抹掉。
    /// 反过来，用户在模板页真的把日期挪到别的日号时（`min` 对不上），
    /// 那就是他在表达新的日号，照收 —— 这也是**存量退化模板唯一的修复入口**。
    ///
    /// 已知的表达不能：在短月里没法把「每月 31 号」改成「每月 28 号」（两者同日）。
    /// 到任意一个 31 天的月份里改一次即可，代价远小于让跳过按钮抹掉锚日。
    static func anchorDay(of date: Date, keeping existing: Int = 0,
                          calendar: Calendar = .current) -> Int {
        let day = calendar.component(.day, from: date)
        if existing >= 1,
           let span = calendar.range(of: .day, in: .month, for: date),
           day == min(existing, span.count) {
            return existing
        }
        return day
    }

    // MARK: - 概览统计（纯读，不碰任何写入路径）
    //
    // 首屏概览卡和分析页要的几个数字，以前视图层算不出来（数据本来就在库里，只是没人查）。
    // 这一段全是**只读派生**：不 insert、不 save、不写备份。
    //
    // 两条硬约束，改这一段之前先读懂：
    //
    // ① **不合并币种。** 每个方法的返回值都是 `[(currency:…)]` 数组而不是单个数字 ——
    //    账本里同时有 EUR / GBP / CHF 时，「这个月花了多少」没有单一答案。
    //    没有确切汇率就分开列、不猜（同款注释见 `TransactionListView.overviewHeader`、
    //    `AnalysisView`、`StatBlock`）。想改成返回一个总数之前，先想清楚你打算用
    //    哪天的哪个汇率、以及汇率取不到时显示什么 —— 这个 App 的汇率是**三态诚实回退**的。
    //
    // ② **范围压在数据库侧。** 一律 `FetchDescriptor` + `#Predicate`，不许「全表 fetch
    //    回来再 filter」—— 账本随时间单调增长，那种写法今天看不出问题、两年后每次开 App
    //    都要把几千行读进内存。分组求和只能在 Swift 侧做（SwiftData 没有聚合查询），
    //    但进内存的只有那一个月的行。

    /// 某个自然月的 `[月初, 下月初)` 区间。
    ///
    /// 用 `Calendar` 算而不是 `±30 × 86400`：月长不是常数，夏令时切换那天也不是 24 小时
    /// （欧洲用户每年三月和十月各撞一次 —— 差一小时就能把月末那笔账算到隔壁月去）。
    /// 公开出来是给视图层复用的：月份切换器、区间标题都该用同一份算法，别各写各的。
    ///
    /// 主路径走 `Calendar.dateInterval(of:for:)` —— Apple 专为这件事提供的 API。
    /// 手算的「月初 + 加一个月」在**月初 00:00 这个时刻根本不存在**的时区里会翻车：
    /// 那种时区里 `dateComponents([.year,.month])` 反解出来的「月初」被推到 01:00，
    /// 于是本月区间的**上界**比下个月的下界晚一小时，两个月**重叠 3600 秒**。
    /// 全球扫描（443 个时区 × 2015–2035 × 12 月 = 111,636 个组合）实测：
    /// 手算版有且只有 3 处不相接 —— America/Asuncion 2017-10、2023-10、Asia/Amman 2016-04；
    /// `dateInterval` 版 **0 处**，其余 111,633 个组合两版逐字节相同。
    /// 后果不是「谁半夜刷卡」的边角：`TransactionDraft.parseAIDate` 产出的就是**当地零点**，
    /// 那两个月里每一笔 11 月 1 日的 AI 记账都会**同时**落进十月和十一月，`monthTotals` 各算一次。
    /// 目标市场（London/Berlin/Zurich/Lisbon）2015–2035 零命中 —— 这是它定 P3 的理由。
    ///
    /// 手算那两行保留当兜底：`dateInterval` 返回 optional，而这个函数是概览卡、分析页、
    /// 周期账待付三处共用的地基，不能有「算不出来就崩」的路径。
    ///
    /// ⚠️ 2026-08-14（B10）：**算法本体搬进了 `Services/MonthPeriod.naturalRange`**
    /// （一个字符没改），这里只剩一句委托。搬的理由是「自然月」现在是月周期设置的**一档**，
    /// 两档必须共用同一份月边界算法；这个方法名与语义**保持不变** ——
    /// 日历页 / 月年回顾 / 周期账到期 / SaveInsight / 分析页全部继续调它（它们不跟随设置）。
    static func monthRange(of date: Date, calendar: Calendar = .current) -> (start: Date, end: Date) {
        MonthPeriod.naturalRange(of: date, calendar: calendar)
    }

    /// 账本里**真的有账**的那些自然月（月初），**新→旧**。
    ///
    /// ⚠️⚠️ **它是从 `AnalysisView.monthsSweep()` 原样抬上来的**（2026-09-02 波 5），
    /// 算法一个字符没改 —— 抬的理由是那一份此刻有了**第二个读者**
    /// （AI 导航那一格的活词表 `NavigationPeriodVocabulary.keys`）。
    /// ⭐ 判据只有一份：分析页的月份菜单里有哪几个月，AI 说得出的就是哪几个月 ——
    /// 抄第二份的表现是「AI 说去 3 月，而那一页的菜单里根本没有 3 月」。
    ///
    /// 实现（轮 8 性能重构的产物，整段等价性论证留在 `AnalysisView.monthsSweep` 的碑上）：
    /// 两根 `fetchLimit = 1` 探针钉出最早/最晚两个月，然后从头到尾逐月 `fetchCount`
    /// 判有账 —— **全程零行材料化**，20k 行 × 72 个月实测 49ms。
    /// ⛔ 别改回「全表逐行 `monthRange` 去重」：那一版在 20k 行上是全表材料化。
    ///
    /// ⚠️ 未来月份（手滑打成 2031 年的账）**照样列**：它在 [最早, 最晚] 区间里，
    /// 而分析页的菜单一直是列它的 —— 两个读者必须逐元素相同。
    static func monthsWithData(context: ModelContext,
                               calendar: Calendar = .current) -> [Date] {
        var asc = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .forward)])
        asc.fetchLimit = 1
        var desc = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        desc.fetchLimit = 1
        guard let earliest = (try? context.fetch(asc))?.first?.date,
              let latest = (try? context.fetch(desc))?.first?.date else { return [] }

        var out: [Date] = []
        var r = monthRange(of: earliest, calendar: calendar)
        let sweepEnd = monthRange(of: latest, calendar: calendar).end
        while r.start < sweepEnd {
            let (s, e) = (r.start, r.end)
            let hasData = ((try? context.fetchCount(
                FetchDescriptor(predicate: #Predicate<Transaction> { $0.date >= s && $0.date < e })
            )) ?? 0) > 0
            if hasData { out.append(s) }
            // 防御：区间不推进就停（`dateInterval` 对合法历法不会走到；防的是死循环）。
            guard r.end > r.start else { break }
            r = monthRange(of: r.end, calendar: calendar)
        }
        return Array(out.reversed())   // 升序收集 → 反转 = 新→旧
    }

    /// 某月按币种分组的**净额**。
    ///
    /// 「净额」= 直接对 `amount` 求和：退款/入账是负数（`Transaction.amount` 的约定），
    /// 求和天然抵消 —— **别加 `abs()`**，那会把「退了 £30」算成又花了 £30。
    ///
    /// 排序：金额降序，并列时按币种码升序。**顺序必须是确定的** ——
    /// 字典的遍历顺序每次都不一样，直接 `map` 出来会让概览卡上的两行币种
    /// 每次刷新都互换位置，看着像 bug。
    func monthTotals(inMonthOf date: Date) -> [(currency: String, total: Double)] {
        Self.asTotals(monthAmounts(inMonthOf: date))
    }

    /// 同上，但**保留每一笔**（`CurrencyAmounts`）。
    ///
    /// ⭐ 折算档必须从这一份出发（轮 17，§7-22）：显示基准要求折算与取整发生在
    /// **每一笔**上，一个已经加好的合计再也拆不回来。`monthTotals` 现在就是
    /// 它的一次 map —— 两条路只有一次分组、一次取数，口径零漂移。
    func monthAmounts(inMonthOf date: Date) -> [CurrencyAmounts] {
        amounts(in: Self.monthRange(of: date))
    }

    /// 同上，但区间取**用户设置的月周期**（`MonthPeriod`，B10）。
    ///
    /// 自然月档时它与 `monthTotals` 逐字节相同（`MonthPeriod.range` 自然档就是 `monthRange`）——
    /// 两个方法并存不是冗余，而是**口径归属**：跟随设置的调用点（账单页 / 概览卡 /
    /// Widget 快照）调这一个，不跟随的（分析页 / 回顾 / 日历）继续调上面那个。
    /// 名字里刻意不带「month」：自定义档下它算的是一段跨月的区间。
    ///
    /// - Parameter startDay: 月窗口的起始日（`MonthPeriod` 口径：1 = 自然月，2...28 = 每月 N 日）。
    ///   默认读全局设置 ⇒ **生产调用点一个字都不用改**；存在的理由见
    ///   `upcomingRecurringAmounts` 上那段「为什么必须能注进来」的碑。
    func periodTotals(containing date: Date,
                      startDay: Int = MonthPeriod.current) -> [(currency: String, total: Double)] {
        Self.asTotals(periodAmounts(containing: date, startDay: startDay))
    }

    /// 同上，但**保留每一笔**（折算档的入参，理由见 `monthAmounts`）。
    ///
    /// ⚠️⚠️ **`startDay` 是 2026-08-24（R-AI 批二）补的，⛔ 别删**：这三个 period 口
    /// （`periodTotals` / `periodAmounts` / `periodOverPeriodDelta`）是 §7-76 那条通则
    ///（见 `upcomingRecurringAmounts` 的碑：**凡是让 `MonthPeriod` 默认实参落到自己身上的
    /// 公开口，都必须把 `startDay` 透出去**）最后一族没落实的。补之前
    /// `SpendingBasisTests` 那三条绝对值断言（期望 52）在残留
    /// `monthPeriodStartDay ∈ {2,3,4,5}` 的宿主沙箱上**必红** —— 命令行探针逐 startDay 实跑：
    /// sd=1 → 52 绿、sd=2 → 22 红、sd=3/4/5 → 45 红、sd=6…28 → 52 绿。
    /// 已知那台脏机的 25 落在绿档，所以 §7-76 那轮的 A/B 结构上照不出这三条。
    func periodAmounts(containing date: Date,
                       startDay: Int = MonthPeriod.current) -> [CurrencyAmounts] {
        amounts(in: MonthPeriod.range(of: date, startDay: startDay))
    }

    /// 任意区间、按币种分组的**每一笔**。上面四个方法都落到它 —— 分组只写一遍。
    ///
    /// 排序按净额降序、并列币种码升序，
    /// 于是 `asTotals` 只是一次 map，两条路的顺序结构性相同。
    ///
    /// ⭐⭐ **D-F 的咽喉（2026-08-18 轮 R-L）**：`countsTowardSpending` 这一道过滤放在
    /// 这里，`monthTotals` / `monthAmounts` / `periodTotals` / `periodAmounts` /
    /// `rangeAmounts` 五个公开口、以及建在它们之上的 `monthOverMonthDelta` /
    /// `periodOverPeriodDelta` **全部一次性继承** ——
    /// 这正是「一个判据、一处过滤」的意思。⛔ 别把这道过滤复制到任何一个调用点上。
    /// ⚠️ 判据本体在 `LedgerEntryKind.counts`（`Transaction.countsTowardSpending` 只是转发）。
    private func amounts(in range: (start: Date, end: Date)) -> [CurrencyAmounts] {
        Self.sortedByAmounts(
            Dictionary(grouping: transactions(from: range.start, to: range.end)
                            .filter(\.countsTowardSpending),
                       by: \.currencyCode)
                .mapValues { $0.map(\.amount) })
    }

    /// **任意区间**按币种分组的每一笔（「查」动词的取数口，2026-08-18 R-D 新增）。
    ///
    /// 为什么值得有一个公开口：`amounts(in:)` 与 `transactions(from:to:)` 都是 private，
    /// 而查动词的时段词表里有「近 3 月 / 近 12 月 / 今年 / 去年 / 全部」这些**不是一个月**
    /// 的区间 —— 没有这个口，`LedgerQueryEngine` 只能自己再写一遍分组与排序，
    /// 那就等于把「净额降序、并列币种码升序」这条口径抄第二份。
    /// **一句委托**：口径、排序、每一笔的保留全部原样落在 `amounts(in:)` 上。
    func rangeAmounts(from start: Date, to end: Date) -> [CurrencyAmounts] {
        amounts(in: (start: start, end: end))
    }

    /// 任意区间的交易行（同上，给需要逐行过滤的聚合用：按分类 / 按商户 / 最近一笔）。
    ///
    /// ⭐ **它是「事实函数」不是聚合口径**（D-F 裁定，2026-08-18 R-L）：
    /// 这里**不过滤** `countsTowardSpending` —— 调用方要的是「这段时间有哪些账」，
    /// 而不是「这段时间花了多少」。⛔ 但调用方拿它做**求和**时必须自己接上判据
    ///（`LedgerQueryEngine.matchingRows` 就是这么做的，碑写在那里）。
    ///
    /// ⚠️ 谓词压在数据库侧（区间），**分类/商户/币种那几维在内存里过滤** ——
    /// 理由是 `#Predicate` 拼不动「可选维度的任意组合」，而区间已经把行数压住了。
    /// ⛔ 与 `TransactionListView` 那棵 6 段 OR 搜索谓词无关，别把这两件事混在一起
    /// （订正⑪：那条「预算已用光」是那一棵树的局部约束，每个 `#Predicate` 各自类型检查）。
    /// ⚠️ 「全部」时段会真的把整个账本读进内存（20k 笔 ≈305ms 实测）——
    /// 调用方**必须在 `Task` 里调**，⛔ 别进 `body`。
    func rangeTransactions(from start: Date, to end: Date) -> [Transaction] {
        transactions(from: start, to: end)
    }

    /// 该月内**还没到期**的周期账合计（「待付」），按币种分组。
    ///
    /// **为什么值得单独有一个方法**：欧洲用户反复点名的问题是「到发薪日之前我还能花多少」。
    /// 「本月已花 €1,284」只答了一半 —— 另一半是「这个月还有 €890 的房租水电订阅没扣」。
    /// 这半个答案的数据**本来就在库里**（`RecurringTemplate`），以前只是没人查。
    ///
    /// 口径（三条，都有理由）：
    /// · **只算启用中的模板**：`isActive == false` 是「暂停中的订阅」，它不会扣钱。
    /// · **只算 `asOf` 那一天结束之后的期次**。今天到期的、以及已经逾期未确认的那些都不算 ——
    ///   它们属于「到期待确认」那条流程（首页横幅），钱在现实里已经被 Direct Debit 划走了，
    ///   既不该算进「还要花」，也不该和到期横幅重复计一遍。
    ///   ⚠️ 下界必须与 `dueTemplates` 用**同一个** `cutoff`（今天结束）。用「此刻」当下界时
    ///   两处的判据错开半天：今天 21:40 到期的那一期从 00:00 起就已经在到期横幅里，
    ///   却同时还挂在待付合计上 —— 实测同一笔房租 £1,800 在两处各出现一次。
    /// · **同一个模板在本月的多期都要算**：周期账有 weekly 档，一个月能来四五次，
    ///   只数下一期会**系统性低估**待付 —— 而低估这个数字的后果是用户超支。
    ///   所以从 `nextDueDate` 起用 `advanceDueDate` 逐期推进，把落在 `[asOf, 月末)` 里的
    ///   期次全部计入。
    ///
    /// ⚠️ 推进循环有硬上限 `recurringExpansionLimit`：`advanceDueDate` 在 Calendar 算不出
    /// 结果时会原样返回入参，没有上限就是死循环。上限撞顶时结果**偏小**（少算几期），
    /// 这是刻意选的失败方向 —— 这个数字宁可保守，不可虚高。
    ///
    /// ⚠️ **窗口跟随 `MonthPeriod`（B10）**，不是自然月。两条理由：
    /// ① 这个方法存在的理由就是上面那句「到发薪日之前我还能花多少」—— 发薪周期开着的时候，
    ///    自然月窗口回答的是另一个问题；
    /// ② 它的两个消费点（账单页状态卡「待付」那一行 `TransactionListView.upcomingRow` 与
    ///    `RecurringTemplatesView.summarySection`）**必须是同一个数**，所以它们只能一起跟随。
    ///    ⚠️ 2026-09-28 订正：这里原来写的是「那条『三处逐字相同』的硬不变量」—— 周期账页那一处
    ///    今天写「本月待付」（同一个名词 + 范围词），三处共享的是**名词与数**、不是逐字同串；
    ///    ⛔ 别为了凑「逐字」把那一页改回「待付」（理由在 `upcomingRow` 的碑上）。
    /// ⛔ 跟着变的只有**窗口**：`advanceDueDate` / `dueTemplates` / `logDueTemplate`
    ///    那条真实扣款日的链路一个字没动（周期账到期逻辑不跟随月周期设置）。
    ///
    /// ⭐⭐ **D-F 裁定（R-L 立、R-R 重裁，2026-08-19）：这一族仍然含全部档位，⛔ 不接判据 ——
    /// 但理由换了一条，而且这一次是**正面的**，不再是「模板上没有那一格」。**
    ///
    /// R-L 当时写的是「模板表上没有 `entryKind` 那一列，filter 无从判起」，并预告
    /// 「哪天真要做每月自动存钱的模板，那是一次新的 schema 变更」。V6 兑现了那句话 ——
    /// 那一列现在**在**（`RecurringTemplate.entryKind`），所以旧理由整条作废，
    /// 这一格必须重新回答一次「要不要筛」。答案仍然是**不筛**，理由是：
    ///
    /// ⭐ **「待付」问的根本不是「花了多少」，是「还有多少钱要从账户里出去」。**
    /// 判据不用猜 —— 这一格自己的副文案与占位符写着：
    /// 「周期账 · 本月尚未**扣款**」（`TransactionListView.upcomingCaption`，2026-09-23 随副行删了，
    /// 这里留作当年的判据原文）、
    /// 「这个月剩下的日子没有要**扣**的」（`RecurringTemplatesView.summarySection`，今天仍在）。
    /// **扣款 ≠ 花掉**：一笔每月转进存钱账户的 £200 一分钱都没花出去（`counts == false`），
    /// 但它**确确实实会从活期账户里被划走**，而这一格存在的理由（文件头第一段）正是
    /// 「到发薪日之前我还能花多少」。
    ///
    /// ⛔ **筛掉它是「少说一笔」，而本仓的失败方向纪律是「宁可多说一笔」**
    /// （碑在 `LedgerEntryKind` 文件头最后一段：少说的那一笔用户永远发现不了）。
    /// 具体到这一格：筛掉之后，一个只有存钱 standing order 的用户会在 8/28 被划走 £200，
    /// 而 App 在 8/27 说的是「这个月剩下的日子没有要扣的」—— 一句**可以被银行账单当场
    /// 证伪**的假话，且屏幕上没有任何线索。反过来（不筛）的代价只是：确认那一期之后
    /// 「待付」少了 £200 而「已花」没变 —— 那笔钱**在场、可见、可点**（账单列表上带着
    /// `LedgerEntryKind.excludedSymbol` 那个记号），并且在存钱进度里 +£200。
    ///
    /// ⚠️ **同族的另一格给的是相反答案，那不是自相矛盾**：`RecurringAnnualized`
    /// （「固定支出年化」）**接判据、筛掉充值/存入**，因为那一格问的是「一年在这些
    /// **支出**上花多少」，它存在的理由是让用户去退订。把每月存的 £200 算进「一年的
    /// 固定支出 £13,200」会把用户推向**退掉自己的存钱计划**。
    /// ⇒ 通则（写下来，别再逐轮重推）：**「扣款」口径含全部档位，「花掉」口径接判据**；
    ///   两者不是同一个问题，所以不受「同一数据两处显示必须同口径」约束。
    ///
    /// - Parameter startDay: 月窗口的起始日（`MonthPeriod` 口径：1 = 自然月，2...28 = 每月 N 日）。
    ///   默认读全局设置，**生产调用点一个字都不用改**；存在的理由见
    ///   `upcomingRecurringAmounts` 上那段「为什么必须能注进来」的碑。
    func upcomingRecurringTotal(inMonthOf date: Date,
                                asOf: Date = Date(),
                                startDay: Int = MonthPeriod.current) -> [(currency: String, total: Double)] {
        Self.asTotals(upcomingRecurringAmounts(inMonthOf: date, asOf: asOf, startDay: startDay))
    }

    /// 同上，但**保留每一期**（折算档的入参，理由见 `monthAmounts`）。
    ///
    /// ⚠️ 「每一笔」在这里是**每一期**：一个 weekly 模板在本月来四次就是四笔。
    /// 显示基准下这四期各自折算取整再相加 —— 与「待付」旁边任何一处逐期列出的地方
    /// （周期账页）加得起来。
    ///
    /// - Parameter startDay: 月窗口的起始日（`MonthPeriod` 口径）。默认值就是原来的行为
    ///   （`MonthPeriod.range` 自己的默认实参），⇒ **全部生产调用点零改动**。
    ///
    /// ⚠️⚠️ **这个形参是被一次假红逼出来的，⛔ 别当成可有可无的装饰**（2026-08-21 R-AG）。
    /// 原来这一句是 `MonthPeriod.range(of: date)` 走默认实参，而那条默认实参一路通到
    /// `MonthPeriod.current` → `UserDefaults.standard`（`Services/MonthPeriod.swift:60`）——
    /// 于是**测试宿主 App 沙箱里上一次有人留下的 `monthPeriodStartDay` 会改掉这里的月窗口**。
    /// A/B 实证（同一份二进制、同一个 derivedDataPath，只换目的机）：截图轮留下
    /// `monthPeriodStartDay = 25` 的那台 → 全量 1976 passed / 1 failed；干净机 → 1977 / 0。
    /// ⚠️ `MonthPeriod.swift:58` 那句碑「测试一律走带 defaults 注入的读口」**当时是成立的**，
    /// 被绕过的是它管不到的这一段：**公开口没有形参，调用方想注也注不进来**。
    /// ⇒ 通则（写下来，别再逐轮重推）：**凡是让 `MonthPeriod` 默认实参落到自己身上的公开口，
    ///   都必须把 `startDay` 透出去** —— 否则建在它上面的每一条单测都不是密封的。
    ///
    // spending-basis: 「待付」问的是「还有多少钱要从账户里出去」（扣款），不是「花了多少」——
    // 所以这一族含全部档位（含充值/存入），⛔ 不接 LedgerEntryKind.counts。整段裁定在
    // `upcomingRecurringTotal` 的碑上（R-L 立、R-R 重裁）。
    func upcomingRecurringAmounts(inMonthOf date: Date,
                                  asOf: Date = Date(),
                                  startDay: Int = MonthPeriod.current) -> [CurrencyAmounts] {
        let range = MonthPeriod.range(of: date, startDay: startDay)
        let end = range.end
        // 下界取「月初」和「今天结束」里靠后的那个：本月已经过去的日子、以及今天本身
        // 都不叫「待付」（今天到期的归到期横幅管，口径见上）。
        // 看的是过去的月份时 cutoff 在月末之后，整月都不算待付 —— guard 直接返回空。
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: 1,
                                   to: calendar.startOfDay(for: asOf)) ?? asOf
        let floor = max(range.start, cutoff)
        guard floor < end else { return [] }

        // 数据库侧只压得动「启用中 + nextDueDate 在月末之前」。逾期未确认的模板也会被捞进来，
        // 由下面的 `due >= floor` 逐期筛掉 —— 它们的**后续**期次可能正好落在本月内。
        let predicate = #Predicate<RecurringTemplate> { template in
            template.isActive && template.nextDueDate < end
        }
        let templates = (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []

        var totals: [String: [Double]] = [:]
        for template in templates {
            var due = template.nextDueDate
            var steps = 0
            while due < end, steps < Self.recurringExpansionLimit {
                steps += 1
                if due >= floor {
                    let code = template.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    guard !code.isEmpty else { break }
                    totals[code, default: []].append(template.amount)
                }
                // 推进带上锚日：这条投影必须和 `logDueTemplate` 真正会写回的日期是
                // 同一套算法，否则「待付」预测的期次落在哪个月和实际确认出来的对不上。
                due = Self.advanceDueDate(due, period: template.period,
                                          anchorDay: template.anchorDay)
            }
        }
        return Self.sortedByAmounts(totals)
    }

    /// 与**上一个自然月**同币种的差额（本月 − 上月），按币种分组。
    ///
    /// **为什么需要它**：「这个月花了 €1,284」本身不构成信息 —— 用户没有参照系，
    /// 不知道该高兴还是该担心。「比上月多 €120」才构成信息，因为它可以被行动。
    ///
    /// 币种取两个月的**并集**：只在其中一个月出现的币种也要出现在结果里
    /// （「这个月开始花 CHF 了」和「上个月的 CHF 这个月一笔都没有」都是真信息）。
    /// 只在两个月都有的币种上算差额，等于报喜不报忧。
    ///
    /// 差额为 0（两个月一模一样）**照样返回** —— 「和上月持平」是有效答案，
    /// 由视图决定要不要显示，不在这里替它做决定。
    ///
    /// 排序：按差额**绝对值**降序（变化最大的排最前，那才是用户要看的），
    /// 并列时按币种码升序保证顺序确定。
    ///
    /// - Parameter precomputedThisMonth: 调用方**刚刚**算过的本月合计。
    ///   概览卡的 body 里，`monthTotals(本月)` 会被求值三次（一次给「已花」、
    ///   一次在这里面），每次都是一趟真 fetch。传进来就省掉一趟，且口径零漂移
    ///   （同一份数字，不可能对不上）。默认 nil = 今天的行为，其他调用方一字不动。
    ///   ⚠️ 必须真的是 `date` 那个月的合计 —— 传错月份会静默算出一个假差额，
    ///   所以有 `assert` 兜着（Release 下不做检查：这是调用方的编程错误，不是用户数据问题）。
    func monthOverMonthDelta(
        inMonthOf date: Date,
        precomputedThisMonth: [(currency: String, total: Double)]? = nil
    ) -> [(currency: String, delta: Double)] {
        let calendar = Calendar.current
        let start = Self.monthRange(of: date, calendar: calendar).start
        let previousAnchor = calendar.date(byAdding: .month, value: -1, to: start) ?? start

        let thisMonthValues = precomputedThisMonth ?? monthTotals(inMonthOf: date)
        if let precomputed = precomputedThisMonth {
            // assert 的条件是 @autoclosure —— Release 下这趟对照 fetch 根本不会发生。
            assert(Self.sameTotals(precomputed, monthTotals(inMonthOf: date)),
                   "precomputedThisMonth 必须就是 monthTotals(inMonthOf: date)：传错月份会静默算出一个假差额")
        }
        let thisMonth = Dictionary(thisMonthValues.map { ($0.currency, $0.total) },
                                   uniquingKeysWith: +)
        let lastMonth = Dictionary(monthTotals(inMonthOf: previousAnchor).map { ($0.currency, $0.total) },
                                   uniquingKeysWith: +)

        return Set(thisMonth.keys).union(lastMonth.keys)
            .map { (currency: $0, delta: (thisMonth[$0] ?? 0) - (lastMonth[$0] ?? 0)) }
            .sorted { a, b in
                abs(a.delta) != abs(b.delta) ? abs(a.delta) > abs(b.delta) : a.currency < b.currency
            }
    }

    /// 与**上一个周期**同币种的差额，窗口跟随 `MonthPeriod`（B10）。
    ///
    /// 口径、排序、币种取并集、差额为 0 照样返回 —— 与 `monthOverMonthDelta` 逐条相同，
    /// 唯一区别是两个窗口都由 `MonthPeriod` 划（自然月档时两个方法逐字节等价）。
    /// 消费点只有概览卡的堆叠档；分析页的 `baseline` 继续走自然月那一份。
    ///
    /// - Parameter startDay: 月窗口的起始日（同 `periodAmounts` 上那段碑）。
    ///   ⚠️ **两个窗口、那句 `assert`、两次 `periodTotals` 全部吃同一个值** ——
    ///   漏传给 `assert` 的话，Debug 下它会拿「调用方钉死的窗口」去比「环境值的窗口」，
    ///   在留有旧 `monthPeriodStartDay` 的机器上自己炸一条假 assert：补形参反而多开一个洞。
    ///  （`monthOverMonthDelta` 那句 assert 不用动，它全程自然月。）
    func periodOverPeriodDelta(
        containing date: Date,
        precomputedThis: [(currency: String, total: Double)]? = nil,
        startDay: Int = MonthPeriod.current
    ) -> [(currency: String, delta: Double)] {
        let start = MonthPeriod.start(of: date, startDay: startDay)
        let previousAnchor = MonthPeriod.previousStart(before: start, startDay: startDay)

        let thisValues = precomputedThis ?? periodTotals(containing: date, startDay: startDay)
        if let precomputed = precomputedThis {
            assert(Self.sameTotals(precomputed, periodTotals(containing: date, startDay: startDay)),
                   "precomputedThis 必须就是 periodTotals(containing: date)：传错周期会静默算出一个假差额")
        }
        let thisPeriod = Dictionary(thisValues.map { ($0.currency, $0.total) },
                                    uniquingKeysWith: +)
        let lastPeriod = Dictionary(periodTotals(containing: previousAnchor, startDay: startDay)
                                        .map { ($0.currency, $0.total) },
                                    uniquingKeysWith: +)

        return Set(thisPeriod.keys).union(lastPeriod.keys)
            .map { (currency: $0, delta: (thisPeriod[$0] ?? 0) - (lastPeriod[$0] ?? 0)) }
            .sorted { a, b in
                abs(a.delta) != abs(b.delta) ? abs(a.delta) > abs(b.delta) : a.currency < b.currency
            }
    }

    /// 账本里**最近有账**的那个月的月初。一笔账都没有时返回 nil。
    ///
    /// **为什么需要它**：分析页默认停在当月，而当月没数据时用户看到的是一整屏空白 ——
    /// 尤其是刚导入完备份、或者这个月还没来得及记账的时候，观感就是「我的数据没了」。
    /// 有了它，分析页可以默认落在真的有东西可看的那个月。
    ///
    /// ⚠️ 优先取**不在未来**的最新一笔：手动记账允许填任意日期，一次手滑把年份打成 2031，
    /// 就会把分析页永久钉死在一个只有那一笔账的未来月份上（而且用户根本找不到原因）。
    /// 只有整个账本都在未来时（几乎不可能，但不该崩）才退回取最新那笔 ——
    /// 给一个能看的月份，总好过给 nil 让页面停在空白的当月。
    ///
    /// 两次 fetch 都是 `fetchLimit = 1` + 日期倒序，数据库侧直接给一行，不读全表。
    ///
    /// ⭐ **D-F 裁定（R-L）：这一族不接判据** —— 「最近有账的月份」问的是
    /// **哪个月里有东西可看**，而一笔充值在账单页/日历页上是**看得见的一行**。
    /// 接上判据的后果是：一个整月只记了充值的用户，翻到那个月看到的是一屏
    /// 「这个月没有账」，而列表页明明列着那几行 —— 那才是「数据说谎」。
    func mostRecentMonthWithData(asOf: Date = Date()) -> Date? {
        mostRecentDataDate(asOf: asOf).map { Self.monthRange(of: $0, calendar: .current).start }
    }

    /// 上面那条判定挑出来的**那一笔账的日期**（不做任何按月/按周期归拢）。
    ///
    /// 抽出来是因为账单页的首屏落点要落到**周期**开头（跟随 `MonthPeriod`，B10），
    /// 而分析页要的仍然是自然月月初 —— 两个消费点只有最后一步不同，
    /// 「优先取不在未来的最新一笔」那条判定不该抄两遍。
    func mostRecentDataDate(asOf: Date = Date()) -> Date? {
        var past = FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> { $0.date <= asOf },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        past.fetchLimit = 1
        if let latest = (try? context.fetch(past))?.first {
            return latest.date
        }

        var any = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        any.fetchLimit = 1
        return (try? context.fetch(any))?.first?.date
    }

    /// 「近 `months` 个自然月」那个窗口的两端：`[start, end)`，末月 = `month` 落在的自然月。
    ///
    /// ⭐⭐ **抽出来只为一件事：这段加减法全仓只许有一份**（2026-09-02 审查轮 P3）。
    /// 在此之前它有两份逐字同形的拷贝 —— `monthlyNetTotals`（**数据窗**：谓词按它取行）
    /// 与 `WidgetSnapshotWriter.recentMonthlySpan`（**守卫窗**：按它数窗内有没有第二种币）。
    /// 两份今天等价，但**没有任何东西钉着它们相等**：谁哪天动了 `endingIn` 的语义、
    /// `firstAnchor` 的加减法或 `months` 的含义，守卫窗就会比数据窗短 ——
    /// 那时守卫放行、数据里却混着第二种币，屏幕上得到一排「**只算了其中一种钱**」的柱子，
    /// 而那正是那道守卫存在的唯一目的（宪章⑨）。
    /// 会红的读者：`WidgetBarGranularityTests` 的「守卫窗与数据窗逐秒相同」。
    ///
    /// ⚠️ 用 `Calendar` 加减而不是 ±30 天：月长不是常数（同 `monthRange` 那段夏令时的理由）。
    /// ⚠️ `months <= 0` 按 1 处理（= 只有末月那一个自然月）：这个函数**不返回可选**，
    ///    调用方的值域校验在它们自己那一侧（`monthlyNetTotals` 的 `guard months > 0`）。
    static func monthWindow(endingIn month: Date,
                            months: Int,
                            calendar: Calendar = .current) -> (start: Date, end: Date) {
        let lastMonth = monthRange(of: month, calendar: calendar)
        // 往回数 months - 1 个自然月。加不动（合法历法走不到）就退回末月月初 = 只画末月那一格。
        let firstAnchor = calendar.date(byAdding: .month,
                                        value: -(max(months, 1) - 1),
                                        to: lastMonth.start) ?? lastMonth.start
        return (start: monthRange(of: firstAnchor, calendar: calendar).start, end: lastMonth.end)
    }

    /// **单一币种**在最近 N 个自然月里的逐月净额，**旧 → 新**，每个月都出现（没有账的月给 0）。
    ///
    /// 为什么值得单独有一个方法：分析页 hero 的那个数只回答了「这个月花了多少」，
    /// 「是不是花多了」需要旁边站着前 11 个月 —— 而这份数据本来就在库里，只是没人查
    /// （同款理由见 `monthOverMonthDelta`，那个是一根基线，这个是一条趋势）。
    ///
    /// ⭐⭐ **2026-09-02 起它有两个读者，⛔ 谁也不许另写一份**（宪章⑨）：
    /// ① 分析页 hero 卡那排 12 月柱（`AnalysisView.reloadMonthlyBars`）；
    /// ② 主屏中号 widget 的**按月档**柱子（`WidgetSnapshotWriter.recentMonthlySpan`，
    ///    同样传 `months: 12` —— 于是两处画的是**同一个窗的同一批数**，逐根对得上）。
    /// 会红的读者：`WidgetBarGranularityTests` 的
    /// 「写入侧的月柱 == 分析页那一行逐字同参的 monthlyNetTotals」。
    ///
    /// ⭐ **这个函数的币种是必填参数，不是可选筛选**：谓词里就锁死了 `currencyCode == currency`，
    /// **它这条路上**不存在把两个币种加到一起的代码路径 —— 本段铁律①的结构性版本，
    /// 不是靠调用方自觉。
    ///
    /// ⚠️⚠️ **2026-09-09 订正：原来这里写的是「这条**链**上不存在……」，那句话今天是假的。**
    /// 同一天用户拍板「宽 widget 右列改为显示折算成主币种后的那排柱子」，于是隔壁多了一个
    /// `monthlyConvertedTotals` —— 它先把每一笔**落地**成主币种再进桶，跨币种求和这件事
    /// 在那条路上确实发生了。⛔ 别把这两句读成一句：
    /// · **本函数**照旧锁死单币种，一个字节没动（分析页那排 12 月柱、`LedgerQueryEngine`
    ///   的对拍、四条既有断言全部走它）；
    /// · 铁律①**本体没有被推翻** —— 它设的是两个前置问题（「用哪天的汇率」「取不到显示什么」），
    ///   那条新路两问都答得上：**今天这一张缓存表**（`ExchangeRateService.readCache`）+
    ///   **全有或全无**（任一笔折不动整排不画）+ **屏幕上带 ≈**（宪章⑨）。
    /// · 两条路**共用同一份分桶算术**（`monthlyBuckets`）—— 于是「按月分桶再求和」
    ///   仍然只有一份，跨币种那一步被压在**落地**那一瞬间，桶里永远只有一种钱
    ///  （与 `WidgetSnapshotWriter.bucketed` 那条「入参金额是已落地的，这里只分日、不再碰币种」
    ///   逐条同构）。
    ///
    /// 口径与 `monthTotals` 完全一致：**净额**（退款是负数，求和天然抵消，**别加 `abs()`**）——
    /// 同一页上 hero 合计与这排柱子必须是同一个口径，否则「这个月」那根柱子对不上头上那个数。
    ///
    /// 范围压在数据库侧（本段铁律②）：**一趟** fetch，谓词 = [窗口首月初, 末月末) × 该币种。
    /// 刻意不逐月发 N 趟：SwiftData 没有聚合查询，每趟一样要把行材料化，N 趟只是把同一批行
    /// 分 N 次读回来，还多付 N-1 次查询开销（对照 `AnalysisView.monthsSweep` 那边逐月
    /// `fetchCount` —— 那里只要「有没有」，零行材料化才划算，这里要求和，躲不掉行）。
    ///
    /// - Parameters:
    ///   - month: 窗口的**最后**一个月（含）。通常传视图正在看的那个月。
    ///   - currency: ISO 币种码。调用方传的是它当前显示的那一支。
    ///   - months: 窗口长度（含末月）。默认 12。`<= 0` 返回空数组。
    ///   - calendar: 月边界用的日历（默认 `.current`，同 `monthRange`）。
    func monthlyNetTotals(endingIn month: Date,
                          currency: String,
                          months: Int = 12,
                          calendar: Calendar = .current) -> [(monthStart: Date, total: Double)] {
        guard months > 0 else { return [] }
        // ⚠️ 窗口端点走 `monthWindow`（**全仓唯一一份**这段加减法，2026-09-02 审查轮提出来的）：
        //    widget 那道单币种守卫要拿**同一个窗**下谓词，两边各算一遍迟早漂成
        //    「守卫窗比数据窗短 ⇒ 守卫放行、柱子里却混着第二种钱」。
        let window = Self.monthWindow(endingIn: month, months: months, calendar: calendar)
        // ⚠️ #Predicate 捕获的必须是局部常量（不能是元组成员），所以这里落两个 let。
        let windowStart = window.start
        let windowEnd = window.end
        let code = currency
        let predicate = #Predicate<Transaction> {
            $0.date >= windowStart && $0.date < windowEnd && $0.currencyCode == code
        }
        let rows = (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []

        // ⭐ D-F（R-L）：与 hero 同口径 —— 不计入合计的行不进柱子。
        // 这一处必须**手接**判据（`amounts(in:)` 那道咽喉够不着它：这个方法有自己的
        // 一趟 fetch + 自己的分桶），而它上面那句注释白纸黑字写着「同一页上 hero 合计与
        // 这排柱子必须是同一个口径」—— 漏掉这一行，充值月的柱子会比头上那个数高出一截。
        // ⚠️ 2026-09-09 起这道判据在**筛的那一步**（下面那个 `filter`）而不是装桶的循环里 ——
        //    分桶搬进了 `monthlyBuckets`（两条路共用），它按约定只收**已经筛好、已经落地**的行。
        return Self.monthlyBuckets(rows.filter(\.countsTowardSpending)
                                       .map { (row: Transaction) -> (date: Date, amount: Double) in
                                           (date: row.date, amount: row.amount)
                                       },
                                   window: window, months: months, code: code, calendar: calendar)
    }

    /// 近 `months` 个自然月的逐月净额，**逐笔折算到 `target` 之后**再分桶（旧 → 新，末位 = 当月）。
    /// 折不动就整排作废（返回 nil）。
    ///
    /// ## ⭐⭐⭐ 这个函数为什么在 2026-09-09 出现（**它推翻的是一条写过两遍的裁定**）
    ///
    /// 上一版（2026-09-02）的裁定是「多币种窗按月档整排不画，widget 右列落到『多币种』
    /// 三个字」，理由是「这台设备上没有历史汇率，拿今天这一张表折 12 个月 = 每根柱静默混着
    /// 汇率漂移」。⭐ **用户 2026-09-09 亲手推翻了那个结论**（逐字：宽 widget 右侧只显示
    /// 多币种的问题要修，「显示转换成主币种后的表」）。⇒ 今天成立的是：
    /// · **漂移这件事没有被否认**，它被**披露**了 —— 屏幕上那排柱子按宪章⑨带一枚 `≈`
    ///   （左列已经印着「≈ 合计」的月份不重复印，判据在 `OverviewWidgetSnapshot`）；
    /// · **少算钱仍然是不可接受的** —— 所以「全有或全无」这条一个字没松（见下）。
    /// ⭐ **分析页那排 12 月柱 2026-09-20 跟上了**（用户拍板，逐字：「为什么折算档默认不花柱，
    ///    我觉得可以按照折算完的画」—— 「花」是「画」的笔误）：折算档从此也画柱，取数走下面那支
    ///    `monthlyConvertedSpan`（**同一趟 fetch、同一份算术**，只多带一格「这个月真折算过吗」）。
    ///    ⚠️ 这一段 2026-09-09 写的是「那一头折算档照旧显示 34pt 合计、不画柱……还没拍板」，
    ///    那句话到此作废；碑在 `AnalysisMonthPage.anchorBlock`。
    ///
    /// ## 口径三步，逐条指回按天档那份（⛔ 别在这里长出第二份）
    ///
    /// ① 逐笔落地走 `TransactionRowView.rowValue`（**同一个函数**）**再逐笔取一次整** ——
    ///    与 `WidgetSnapshotWriter.convertedDailySpan` 逐字同款。⚠️ `rowValue` 自带的那半步
    ///    只对**真折算过**的行生效（同 target 币的行原样直通），所以那一次 `MoneyRounding.round`
    ///    必须自己补。⚠️ 如实记：桶出口 `displaySum` 本来就对每个元素取一次整，
    ///    所以这一步在**数值上**是恒等的；留着它是为了两条折算路**读起来也是同一份口径**
    ///    （⛔ 谁哪天换掉桶出口，这一步就从冗余变成必需）。
    /// ② **全有或全无**：任一**计入行**折不动（`rowValue` 原样退回原币）→ 返回 nil，
    ///    与 `CurrencyConversion.breakdown` 的裁定③同一条 —— 静默少算钱比不画糟得多。
    /// ③ 分桶与出口走**与单币种路完全同一份** `monthlyBuckets`（含那条
    ///    「没有账的月份必须出现」与 `MoneyRounding.displaySum` 出口）。
    ///
    /// ⚠️ **不计入合计的行在折算前就跳过**（`where row.countsTowardSpending`）：
    ///    一笔折不动的外币充值不该把整排柱子拖没（与按天档那句碑逐字同条）。
    /// ⚠️ 谓词**不锁币种**（那正是这条路存在的理由），代价如实记：材料化的是整窗**全部币种**
    ///    的行，比单币种那条路多；而这一趟只在「按月档 + 窗内确实有外币 + 闸门开着」时才跑
    ///    （闸门在 `WidgetSnapshotWriter.recentMonthlySpan` 的调用点）。
    /// ⚠️ 一趟 fetch（本段铁律②）—— ⛔ 别改成「先取回来判可折性、再取一遍求和」。
    ///
    /// - Parameters:
    ///   - month: 窗口的**最后**一个月（含）。
    ///   - target: 折算目标币（widget 那条路传的是 `HomeCurrency.current`）。
    ///   - table: 汇率表。**必须由调用方递进来**，⛔ 这里不许自己去 `ExchangeRateService()` 取
    ///     —— 那会让每一条读者变成「跑在哪台机器上」决定结果的非确定性测试。
    ///   - months: 窗口长度（含末月）。`<= 0` 返回空数组（与 `monthlyNetTotals` 同款，不是 nil）。
    ///   - calendar: 月边界用的日历。
    ///
    /// - Returns: `bars` = 逐月净额；⭐ `converted` = **这一窗里真的发生过折算吗**
    ///   （2026-09-09 审查轮打出来的）。⚠️ **它不等于「窗内有没有外币」** ——
    ///   守卫那趟 `fetchCount` 数的是**全部行**（刻意的：一笔外币充值也让「一种钱」不成立），
    ///   而这里 `countsTowardSpending` 会把那笔充值筛掉 ⇒ 存在「窗内有外币、却一分钱都没折」
    ///   的形态（最常见：唯一那笔外币是储值卡充值）。那时柱子是**原币精确值**，
    ///   ⛔ 给它盖一枚 `≈` 就是撒谎（宪章⑨反过来的那一面：不该有的精度撤回）。
    ///   ⇒ 调用方拿这一格去填快照的 `barsApprox`，⛔ 别在那边写死 `true`。
    func monthlyConvertedTotals(endingIn month: Date,
                                target: String,
                                table: ExchangeRateTable,
                                months: Int = 12,
                                calendar: Calendar = .current)
    -> (bars: [(monthStart: Date, total: Double)], converted: Bool)? {
        // ⭐ 2026-09-20：算术整段搬进 `monthlyConvertedSpan`（分析页折算档那排柱要多一格
        //   「逐月真折算过吗」）。这里只把那一格摘掉 —— widget 那条路拿到的形状与数值
        //   与搬家前逐位相同（读者：`AnalysisConvertedColumnsTests` 的「旧形状逐位相同」那一条）。
        guard let span = monthlyConvertedSpan(endingIn: month, target: target, table: table,
                                              months: months, calendar: calendar) else { return nil }
        return (bars: span.bars.map { (bar: (monthStart: Date, total: Double, converted: Bool))
                                          -> (monthStart: Date, total: Double) in
                    (monthStart: bar.monthStart, total: bar.total)
                },
                converted: span.converted)
    }

    /// `monthlyConvertedTotals` 的全形：每个月多带一格 **`converted` = 这个月里真的有行被折算过吗**。
    ///
    /// ## 为什么要逐月（2026-09-20，分析页折算档画柱那一批）
    ///
    /// widget 只在整排柱子旁盖**一枚** `≈`，窗口级那一格就够。分析页不一样：当月那根柱头
    /// 直接标着数、十二格每一格都给 VoiceOver 念一个数 —— 宪章⑨「折算值必带 ≈」要逐个数成立，
    /// 而「整窗里别的月份有过一笔外币」不该让一个**全是主币种**的月份也被念成约数
    ///（同一条碑反过来的那一面：不该有的精度撤回，见上面 `converted` 那段）。
    /// ⚠️ 判据与窗口级那一格**逐字同款**（`row.currencyCode != target`，且只看**计入行**）：
    ///    窗口级 = 逐月各格的「或」，⛔ 别让两格各自长出一份判据。
    /// ⚠️ 月归属走 `monthRange(of:calendar:)`，与 `monthlyBuckets` 装桶用的是**同一个函数** ——
    ///    ⛔ 别改成自己拆 `DateComponents`（两份月边界迟早漂）。
    func monthlyConvertedSpan(endingIn month: Date,
                              target: String,
                              table: ExchangeRateTable,
                              months: Int = 12,
                              calendar: Calendar = .current)
    -> (bars: [(monthStart: Date, total: Double, converted: Bool)], converted: Bool)? {
        guard months > 0 else { return ([], false) }
        let window = Self.monthWindow(endingIn: month, months: months, calendar: calendar)
        // ⚠️ #Predicate 捕获的必须是局部常量（同上面那处的坑）。
        let windowStart = window.start
        let windowEnd = window.end
        let predicate = #Predicate<Transaction> {
            $0.date >= windowStart && $0.date < windowEnd
        }
        let rows = (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []

        var landed: [(date: Date, amount: Double)] = []
        landed.reserveCapacity(rows.count)
        // ⭐ **真的折算过吗**（2026-09-09 审查轮）：判据是「这一笔的币不是 target」——
        //   与 `rowValue` 自己那道早退条件（`currency != displayCurrency`）**逐字同款**，
        //   ⛔ 别改成「窗内有没有外币」（那是守卫那一趟的问题，两者差着一道 counts 筛）。
        var converted = false
        // 逐月那一格（2026-09-20）：键 = 月初，与 `monthlyBuckets` 的锚点同一个函数算出来。
        var convertedMonths: Set<Date> = []
        // ⭐ D-F（R-L）：判据在**折算之前**手接 —— 顺序在这里是语义，⛔ 别调换。
        for row in rows where row.countsTowardSpending {
            let shown = TransactionRowView.rowValue(amount: row.amount,
                                                    currency: row.currencyCode,
                                                    displayCurrency: target,
                                                    rateTable: table)
            // ② 全有或全无：这一笔落不到 target（缺那一对汇率）就整排作废。
            guard shown.code == target else { return nil }
            if row.currencyCode != target {
                converted = true
                convertedMonths.insert(Self.monthRange(of: row.date, calendar: calendar).start)
            }
            landed.append((date: row.date,
                           amount: MoneyRounding.round(shown.amount, to: target)))
        }
        let buckets = Self.monthlyBuckets(landed, window: window, months: months,
                                          code: target, calendar: calendar)
        return (bars: buckets.map { (bucket: (monthStart: Date, total: Double))
                                        -> (monthStart: Date, total: Double, converted: Bool) in
                    (monthStart: bucket.monthStart, total: bucket.total,
                     converted: convertedMonths.contains(bucket.monthStart))
                },
                converted: converted)
    }

    /// 按自然月装桶（**单币种路与折算路共用**，2026-09-09 从 `monthlyNetTotals` 原样提出，
    /// 算术一个字没动）。入参金额是**已经筛好、已经落地**的（原币直通或折算取整后），
    /// 这里只分月、⛔ 不再碰币种、⛔ 不再判 `countsTowardSpending`
    ///（与 `WidgetSnapshotWriter.bucketed` 的分工逐条同构）。
    ///
    /// ⭐⭐ 提出来的唯一理由：**「按月分桶再求和」全仓仍然只有这一份**。那三条容易漂掉的
    /// 东西（**没有账的月份必须出现** / 桶里存每一笔 / 出口走 `MoneyRounding.displaySum`）
    /// 因此不必在折算那条路上再赌一次 —— 它们只有一个实现，两条路都从这里出去。
    private static func monthlyBuckets(_ landed: [(date: Date, amount: Double)],
                                       window: (start: Date, end: Date),
                                       months: Int,
                                       code: String,
                                       calendar: Calendar) -> [(monthStart: Date, total: Double)] {
        // 先把每个月的锚点铺满、桶置**空数组**。**没有账的月份必须出现** ——
        // 缺月的柱图会把「那个月没花钱」画成「那个月不存在」，横轴就不再是时间轴了。
        //（`displaySum([]) == 0`，那条契约一个字没变。）
        var anchors: [Date] = []
        anchors.reserveCapacity(months)
        var buckets: [Date: [Double]] = [:]
        var cursor = window.start
        while cursor < window.end {
            anchors.append(cursor)
            buckets[cursor] = []
            let next = monthRange(of: cursor, calendar: calendar).end
            // 防御：区间不推进就停（合法历法走不到，防的是死循环，同 monthsSweep）。
            guard next > cursor else { break }
            cursor = next
        }
        for row in landed {
            buckets[monthRange(of: row.date, calendar: calendar).start, default: []]
                .append(row.amount)
        }
        // ⭐⭐ **桶里存每一笔、出口走 `displaySum`**（2026-08-24 R-AI 批二，§7-42 那条
        // 「零显示前不取整出口」的漏网）：原来这里是裸 `+= row.amount`，于是一笔
        // £12.125 在这排柱子上按 Foundation 默认的**半偶**印成 £12.12，而同一页 hero
        // 走 `CurrencyAmounts`（= `MoneyRounding.displaySum`）印 £12.13 —— 同一个月两个数。
        // ⚠️ ⛔ 别改成 `+= MoneyRounding.round(row.amount, to: code)`：那样
        // `scripts/check-spending-basis.py` 的 `PLUS_EQ_AMOUNT` 记号认不出这条求和语句
        //（实测：全仓 35 条 → 33 条，且**恰好**是脚本自己点名「自己一趟 fetch、够不着咽喉、
        // 必须手接」的这两个函数从此没有会变红的读者），而 `displaySum` 那条记号认得。
        // spending-basis: 判据由两个调用方在**取数那一侧**手接（`monthlyNetTotals` 的 filter、
        // `monthlyConvertedTotals` 的 `where row.countsTowardSpending`）—— 这个函数按约定
        // 只收已经筛好的行，⛔ 不许在这里再判一次（那就是第二份判据）。
        return anchors.map { (anchor: Date) -> (monthStart: Date, total: Double) in
            (monthStart: anchor,
             total: MoneyRounding.displaySum(buckets[anchor] ?? [], times: 1, to: code))
        }
    }

    /// 刚存完一笔后的「保存洞察」事实（纯读：不 insert、不 save、不写备份）。
    ///
    /// 判定与文案全在 `SaveInsight`（纯函数，无容器单测）；这里只负责取数，
    /// 且照本段铁律②把范围压在数据库侧 —— **不许照抄 AnalysisView 的全表 @Query 姿势**：
    /// · 月行：复用 `transactions(inMonthOf:)`，进内存的只有交易**所在月**的行；
    /// · 周窗：仅当交易日落在当前自然周时才有第二趟 fetch（[上周初, 本周末) ×
    ///   同分类同币种 × 正支出，个位数行），否则零趟 —— 周对比事实本来就只在本周成立；
    /// · 退款（amount ≤ 0）零 fetch 直接 nil：纠错/回款不是消费时刻。
    ///
    /// 调用方义务：先过 `SaveInsight.rolls(seed:)` 的确定性 1/3 闸门再来 ——
    /// 2/3 的保存不该为一句可能不存在的话付两趟 fetch。
    /// ⭐ D-F（R-L）：**不计入合计的行既不触发洞察、也不进洞察的参照集**。
    /// 「这个月最大的一笔」「这周餐饮比上周多」问的都是**消费**，一笔 £500 的充值
    /// 会把每一句都变成假话（而且它恰好总是当月最大的一笔）。判据与聚合口径同一条 ——
    /// ⛔ 别在 `SaveInsight`（纯函数、不认识 @Model）里再判一次：那边只该收到
    /// 已经筛好的行，同 `TallyCounter.lines` 与 `RelationsLedger.buckets` 的分工。
    func saveInsightFact(for saved: Transaction, now: Date = Date()) -> SaveInsight.Fact? {
        guard saved.amount > 0, saved.countsTowardSpending else { return nil }
        let calendar = Calendar.current
        func row(_ t: Transaction) -> SaveInsight.Row {
            SaveInsight.Row(merchant: t.merchant, category: t.category,
                            currency: t.currencyCode, amount: t.amount, date: t.date)
        }
        let monthRows = transactions(inMonthOf: saved.date)
            .filter(\.countsTowardSpending).map(row)

        // 周窗 [上周初, 本周末)：周界用 `dateInterval(of: .weekOfYear)`，locale 决定周起始日。
        // 谓词只锚日期区间 —— 周跨月不是边角是常态，窗口自然横跨两个月的行。
        var weekWindowRows: [SaveInsight.Row] = []
        if let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
           saved.date >= thisWeek.start, saved.date < thisWeek.end,
           let windowStart = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeek.start) {
            let windowEnd = thisWeek.end
            let category = saved.category
            let currency = saved.currencyCode
            let predicate = #Predicate<Transaction> {
                $0.date >= windowStart && $0.date < windowEnd
                    && $0.category == category && $0.currencyCode == currency && $0.amount > 0
            }
            // 同一条判据（谓词压不动 `entryKind` 的语义解析 —— 那是个封闭词表映射，
            // 不是一次字符串相等），所以在内存里补这一道；窗内行数是个位数。
            weekWindowRows = ((try? context.fetch(FetchDescriptor(predicate: predicate))) ?? [])
                .filter(\.countsTowardSpending).map(row)
        }
        return SaveInsight.pick(saved: row(saved), monthRows: monthRows,
                                weekWindowRows: weekWindowRows, calendar: calendar, now: now)
    }

    /// 刚存完一笔后的**里程碑**事实（纯读）。全账本笔数**恰好**命中
    /// `SaveInsight.milestones`（100/500/1000/5000/10000）才返回，其余一律 nil。
    ///
    /// · **绕过 1/3 概率闸门**：调用方顺序固定为
    ///   `milestoneFact ?? (rolls ? saveInsightFact : nil)`（契约 §1）——
    ///   一辈子只有五次的事实不该被 2/3 的概率吃掉；常规洞察的闸门顺序不变。
    /// · `fetchCount` 是数据库侧 COUNT，行不进内存（本段铁律②）；每次保存多这一趟
    ///   计数查询是里程碑的固定代价，2/3 沉默的保存也要付 —— 如实接受（LIST 侧注释同）。
    /// · 计数含退款/入账行 ——「第 100 笔账」数的是**记账动作**，不是消费；
    ///   所以这里没有 `amount > 0` 闸（与 `saveInsightFact` 刻意不同）。
    ///   ⭐ **D-F 裁定（R-L）：同理也没有 `countsTowardSpending` 闸** —— 一笔充值
    ///   同样是用户亲手记下的一笔账，「这是第 100 笔」说的是账本的规模，不是花销。
    ///   ⛔ 别顺手给它接上判据：那会让「第 100 笔」这个里程碑在充值多的账本上
    ///   与账单页显示的行数对不上，而里程碑数的就是那个行数。
    /// · 口径是「**当下**账本恰好 n 笔」：删过账再补回来可能第二次命中同一档 ——
    ///   「这是第 100 笔账」说的是此刻账本的事实，依旧为真，不落盘去重。
    /// - Parameter saved: 刚保存的那笔。计数不用它（fetchCount 全账本），
    ///   参数存在是把调用点钉在「保存之后」—— 保存前调，数字差一。
    func milestoneFact(afterSaving saved: Transaction) -> SaveInsight.Fact? {
        guard let count = try? context.fetchCount(FetchDescriptor<Transaction>()),
              SaveInsight.milestones.contains(count) else { return nil }
        return .milestone(n: count)
    }

    // MARK: 概览统计的内部件

    /// 周期账逐期推进的硬上限，防死循环（`advanceDueDate` 算不出结果时会原样返回入参）。
    /// 512 期对最密的 weekly 档也是近十年 —— 正常账本永远撞不到。
    private static let recurringExpansionLimit = 512

    /// 取某月的交易（**自然月**）。谓词压在数据库侧 —— 只有那个月的行进内存。
    private func transactions(inMonthOf date: Date) -> [Transaction] {
        let range = Self.monthRange(of: date)
        return transactions(from: range.start, to: range.end)
    }

    /// 取任意区间的交易。⚠️ `#Predicate` 穿不透元组的 keypath，所以入参是两个裸 `Date`
    /// 而不是 `(start:end:)`（同 `WidgetSnapshotWriter` 里那处注释）。
    private func transactions(from start: Date, to end: Date) -> [Transaction] {
        let predicate = #Predicate<Transaction> { $0.date >= start && $0.date < end }
        return (try? context.fetch(FetchDescriptor(predicate: predicate))) ?? []
    }

    /// 两份「币种 → 合计」是否逐元素相同（只给 `monthOverMonthDelta` 的 assert 用）。
    /// 元组不自带 `==`，写一次比在断言里堆一坨 zip 可读。
    private static func sameTotals(_ a: [(currency: String, total: Double)],
                                   _ b: [(currency: String, total: Double)]) -> Bool {
        a.count == b.count
            && zip(a, b).allSatisfy { $0.currency == $1.currency && $0.total == $1.total }
    }

    /// `[币种: [每一笔]]` → 确定顺序的数组。判据为净额降序、并列币种码升序，于是 `asTotals` 保持顺序不变。
    ///
    /// ⚠️ 组内每一笔的顺序 = `transactions(from:to:)` 的返回顺序（`date` 升序，
    /// 见那个方法）。求和与逐笔取整都与顺序无关，但**定序仍有意义**：
    /// 单测要能对同一批数据拿到同一个数组。
    ///
    /// ⚠️ 2026-08-18（R-D）：从 `private` 放宽到 target 内可见 —— `LedgerQueryEngine`
    /// 过滤完（按分类/商户/币种）之后要按**同一条**判据分组定序。⛔ 放宽的是可见性，
    /// 不是口径：全 App 只许有这一份「净额降序、并列币种码升序」。
    static func sortedByAmounts(_ groups: [String: [Double]]) -> [CurrencyAmounts] {
        groups.map { CurrencyAmounts(currency: $0.key, amounts: $0.value) }
              .sorted { a, b in
                  a.total != b.total ? a.total > b.total : a.currency < b.currency
              }
    }

    /// 丢掉每一笔、只留净额。堆叠档（不折算）用它 —— 那一档屏幕上就是这个数。
    static func asTotals(_ groups: [CurrencyAmounts]) -> [(currency: String, total: Double)] {
        groups.map { (currency: $0.currency, total: $0.total) }
    }

    // MARK: - AI 辅助功能

        /// 获取当前所有的分类名称列表（用于构建 AI Prompt）
        func getAllCategoryNames() -> [String] {
            let descriptor = FetchDescriptor<TransactionCategory>(sortBy: [SortDescriptor(\.name)])
            let categories = (try? context.fetch(descriptor)) ?? []
            return categories.map { $0.name }
        }
}

// MARK: - 借贷档 × 一组商户候选（AA 桥冻结占位名那一趟，2026-09-09）

extension TransactionManager {

    /// **这几种拼写里，库里已经在用的是哪一个** —— 借贷行专用，找不到回 nil。
    ///
    /// 唯一的调用方是 `AASplitIOUBridge.othersName(preferring:manager:)`：AA 桥把留空的
    /// 那几份合成一行「其他人」，而那个占位名如果每次按**当前界面语言**取值，换过语言的
    /// 账本会长出最多六个互不合桶的拼写（「其他人 / Others / Autres …」）——
    /// IOU 页上就是同一堆钱裂成好几行、好几个余额。⇒ 写库前先来这里问一句。
    ///
    /// 口径三条：
    /// · **商户那一维压在数据库侧**（`#Predicate` 的 `[String].contains`，同
    ///   `RelationsView.init` 按分类名下推那一句）—— ⛔ 不许「全表 fetch 回来再 filter」
    ///   （本段铁律②）。候选至多六个，谓词就是一次 `IN (…)`。
    /// · **档位那一维在内存里补**：`#Predicate` 压不动它 —— 那是个封闭词表映射
    ///   （一档对两档 + 不认识的串谁都不是），不是一次字符串相等，判据只有
    ///   `LedgerQueryKind.loan.matches(stored:)` 那一份（碑在 `LedgerKindBridge`）。
    ///   ⛔ 别在这里写 `entryKind == "loanOut"`。
    /// · **多种拼写并存时取最近那一笔的**（`date` 倒序，同日取 `createdAt` 倒序）——
    ///   与 `IOULedger.Bucket.display`「并列取最近那一笔用的写法」同一条口味。
    ///
    /// ⚠️ 刻意**不设 `fetchLimit`**：限了之后「最近那一笔借贷行」可能被前面一堆
    ///    同名的**非**借贷行挤出窗口，于是同一本账时而找得到、时而找不到。
    ///    谓词已经把范围收到「商户恰好等于这几个串」，行数量级是这个占位名的历史笔数。
    /// - Parameter candidates: 要找的那几种拼写（**精确相等**，⛔ 不归一 —— 归一会把
    ///   「其他人 老张」这类兄弟拼写也认成占位名本身）。空数组直接回 nil。
    func existingLoanMerchant(amongst candidates: [String]) -> String? {
        guard !candidates.isEmpty else { return nil }
        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> { candidates.contains($0.merchant) },
            sortBy: [SortDescriptor(\.date, order: .reverse),
                     SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor))?
            .first { LedgerQueryKind.loan.matches(stored: $0.entryKind) }?
            .merchant
    }
}

// MARK: - 「这一行是逐期确认来的」——写入侧标记（2026-08-25，结清 §7-79 的 AI 旁路半条）

/// 逐期确认周期账时 `logDueTemplate` 留下的一句**进程内**的话：
/// 「刚落库的那一行是我记的，不是用户手记的。」
///
/// 唯一的读者是账单页那道「记完账跟着新账跳月」的 `.onChange`
/// （`TransactionListView`）：计划内支出不该把月份标题拖走。
/// ⚠️ 2026-09-28 订正：这里原来写「跳月 ＋ 给一行洞察」「也不该烧掉一次洞察 / 里程碑 / 模块提议」——
///   账单页那行洞察 2026-09-28 UI 简化第三轮删了（推翻裁定 21 / 152），首页模块提议 2026-09-24 就撤了，
///   这道闸今天只管跳月。下面凡是写「跳月/洞察闸」「烧掉一次洞察」的，读作「跳月闸」（历史描述照留）。
///
/// ## 它替掉了什么
///
/// 原来这件事由 **UI 举旗**（`RecurringConfirmGate`，住在 `RecurringTemplatesView`，
/// 2026-08-25 已删）：到期确认 sheet `.onAppear` 举、`.onDisappear` 降，闸门按
/// 「那一行落库的**时刻** sheet 在不在场」判。它盖得住两个 sheet 宿主，却**结构上**
/// 盖不住没有 sheet 的第三条路 —— AI 能力 `recurringConfirmDue` 直接调 `logDueTemplate`
/// （`Services/Customization/CapabilityRegistry.swift`），于是每由 AI 确认一期，
/// 账单页就静默倒退一个月，还顺手烧掉一次洞察。
/// 标记搬到写入侧之后，「谁在确认」由**唯一那条写入路径**自己说，
/// 调用点一个都不用认领 —— 今天 3 条用户可达的路（到期 sheet 的两个呈现宿主 + AI），
/// 将来第四条自动被盖住。
///
/// ## ⛔ 被否决的另一案（§7-79 原文并列给的那半个）
///
/// 「给 `SaveOutcome` 加一格 `wasRecurringConfirmation`」**不成立**：那一格只到得了
/// `logDueTemplate` 的**调用方**，而这道闸的读者根本不是调用方 —— 它是被 `@Query`
/// 的变更通知叫醒的，手上只有那一行。要把那一格送到读者手上，每个调用点都得自己
/// 转交一次，那正是「呈现方穷举所有宿主」：`SheetGate` 与 `RecurringConfirmGate`
/// 两块碑各自栽在这上面一次，⛔ 别栽第三次。
///
/// ## 判据为什么是「哪一行」而不是「哪一段时刻」
///
/// 旧旗只能按时刻圈（它压根不知道写下了哪些行），于是必须处理「旗降了但 @Query 通知
/// 晚一拍」那条时序 —— 那正是它当年那格「按 `row.createdAt` 判、不按『现在』判」的
/// 全部理由。写入侧的标记直接点名**那一行的 id**：通知晚多久到都还是同一行，
/// 时序结构上不再是变量。⇒ 那条判据的**目的**原样保住，**实现**不再需要。
/// ⭐ 顺带比旧旗更准：旧旗把 sheet 在场期间**任何**来源写进来的行一起圈走，
/// 新标记只认 `logDueTemplate` **本次真的 insert 的**那一行 —— 撞幂等守卫那一支
/// 还回来的是**库里既有的**那一行（可能是别的路径写的，也可能是上一次确认自己写的），
/// 因此**不标**（闸是 `logDueTemplate` 末尾那句 `if !outcome.wasDuplicate`，
/// 两种可能各自的理由与那条交错探针序列写在那里）。
///
/// ## 为什么只记**一个** id 就够
///
/// 读者是账单页那支 `fetchLimit = 1`、按 `createdAt` 倒序的探针（`newestRows`）——
/// 它任何时刻只答得出「最后落库的那一行是不是」。连着确认几期时，先记的那几行在视图
/// 醒过来的**那一刻**问不到 —— 它们已经不是最新的了。
/// ⚠️⚠️ 这段话有个**前提**：槽里那一行永远是本进程里最后一次**真的 insert** 的确认行。
/// 它由 `logDueTemplate` 末尾那道 `if !outcome.wasDuplicate` 守着 —— 把那道闸拆掉，
/// 撞守卫那支就能把槽拨回一行**更旧**的账，「先记的那几行已经不是最新」当场变成假话
/// （2026-08-25 订正：这道闸原来不在，这一相同构探针复现过；⑧ 就是钉它的）。
/// ⚠️ 「问不到」是有边界的，⛔ 别读成「永远问不到」：**删掉较新那一行**就能让先记的
/// 那一行重新变成最新，届时问得到、而答案是 false（跳月/洞察闸放行）。那一相与
/// `TransactionListView` 那道跳月/洞察闸（`.onChange(of: newestRows.first?.id)` 里
/// 「三道**共用**闸门缺一不可」那段注释）已裁定接受的「两笔相隔 <10 秒再删较新那笔」
/// 是同一件事（`73a323f`，2026-08-12，早于这个类），不涉及周期账的两笔手记账
/// 同样复现。⛔ 别为这个窄相把标记改成一张表 —— 代价（进程内无界增长、没有清除
/// 时机、⑦ 那条测试连同它的裁定注释一起重写）远大于它买到的东西。
///
/// ⚠️ 标记**从不清除**：id 是 UUID，认错人得先撞 UUID；而「在它后面又落了一行（现实里
/// 就是关掉 sheet 再按 ＋ 手记一笔）、那一行随后被删掉」时，**带着标记的这一行**重新
/// 变成最新，它仍然该被认出来（那一笔确实是逐期确认来的）—— 手记那一行不带标记，
/// `markLogged` 全 App 只有 `logDueTemplate` 末尾那一句一个调用点，而那一句自己还挡着
/// 撞守卫那支 ⇒ **不是 `logDueTemplate` 亲手 insert 的行，永远拿不到标记**。
/// ⛔ 这句的主语是**带着标记的那一行**，别读成「任何确认过的行」：被后一次确认覆盖掉的
/// 旧确认行救不回来，而那与「清不清除」无关（覆盖不是清除），那是上面那一段的事。
///
/// ⚠️ 刻意**不是** `@MainActor`（旧旗是）：写它的 `TransactionManager` 是个不带隔离的
/// 普通 struct，状态因此由 `NSLock` 看住 —— 同 `LedgerAutoBackup.stateLock` /
/// `LedgerBackupLocation.lock` 两处先例。
final class RecurringConfirmSignal: @unchecked Sendable {

    /// 全 App 那一份。⛔ 单测别动它 —— 注入 `TransactionManager.recurringSignal`
    ///（Swift Testing 默认并行跑，动 `shared` 就是让别条测试看见你的写入）。
    static let shared = RecurringConfirmSignal()

    private let lock = NSLock()
    private var lastLoggedRowID: UUID?

    /// 写入方调它。⛔ 全 App 唯一该调它的是 `TransactionManager.logDueTemplate`。
    func markLogged(_ rowID: UUID) {
        lock.lock()
        defer { lock.unlock() }
        lastLoggedRowID = rowID
    }

    /// 读者调它：这一行是逐期确认来的吗。**没标过 = false**（什么都不抑制）。
    func wasRecurringConfirmation(_ rowID: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return lastLoggedRowID == rowID
    }
}
