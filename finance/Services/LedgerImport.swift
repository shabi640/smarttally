//
//  LedgerImport.swift
//  finance
//
//  账本导入（§0.8 ④）—— LedgerExport 的另一半。
//
//  合并语义（实现在 TransactionManager.importSnapshot，因为所有写入必须走 Manager）：
//  · **幂等**：重复导入同一份文件零副作用 —— 交易/模板按 id 去重，规则按 merchantKeyword 去重。
//  · **永不覆盖本机**：备份是过去的自己，本机是现在的自己 —— 冲突时本机赢。
//    规则的「冲突」按**读取时的三级归一化口径**判（`TransactionManager.match`），不是精确字符串相等：
//    本机有 `Tesco` 时，备份里的 `Tesco Stores` / `TESCO` / `tesco` 全部算冲突。
//    判据只看**导入开始前**的本机规则 —— 空账本首次恢复时，同一份备份里的多条规则不互相排斥。
//    被判成冲突、**且分类与本机那条不同**的 keyword 会原样列进 `rulesSkippedKeywords`
//    —— 判据可以严，但不能**静默**；分类也一样时点名只是噪音（照着去补会发现它本来就在）。
//  · v3 文件的模板带 anchorDay（周期账日号）；v1/v2 旧文件缺它时按 day(nextDueDate) 回填，
//    与数据库 V2→V3 迁移同一口径。
//  · **坏行跳过并计数**：一行坏数据（零金额/非法周期）绝不毁掉整次导入。
//    ⚠️⚠️ **这条承诺只覆盖「语义级」损坏，不覆盖「语法级」**（2026-08-14 审计钉清）：
//    `[LedgerSnapshot.Entry]` 的**解码**是全有或全无的 —— 一行 `"amount": "12.50"`
//    （字符串而不是数字）就让 `JSONDecoder` 抛 typeMismatch，前面 999 行一起没，
//    用户只看到「导入失败」。**这是刻意的**：一份备份恢复不该在语法都对不上时
//    继续往库里塞半份数据（那会让「永不覆盖本机 + 按 id 幂等」两条语义都失去参照）。
//    记在这里是因为上面那句话单读会让人做出错误的可靠性假设。
//    钉在 `financeTests/AdversarialDataTests.syntacticallyBrokenRowRejectsWholeFile`
//    （含「拿掉坏行后同一份文件正常解码」的对照）。
//  · **派生字段越界时静默回填，不丢行**（2026-08-14 审计补的两格，实现在 `importSnapshot`）：
//    `template.anchorDay` 不在 1...31 时按 `day(nextDueDate)` 重算（越界值等价于
//    「粘性月末」，那是 `advanceDueDate` 明文否决过的行为）；
//    `entry.createdAt` 封顶在导入时刻（未来时刻会让 `save()` 的 60 秒幂等守卫**永久武装**，
//    此后同商户同金额的真实新消费全被判成重复）。两格都**不计成坏行** —— 它们是元数据/
//    派生字段，为它们丢掉一整条账或模板不成比例。⛔ `entry.date` 不钳：那是用户的内容。
//    ⚠️ **空商户不是坏行**：`save()` 只校验金额，空商户是它允许的合法状态
//    （AI 整条失败退到 heuristicDraft 时捞不到店名就是空串）。导入侧一度比写入侧更严，
//    结果是导出/导入往返**静默删账** —— 两侧口径必须一致，丢账比丢名字严重。
//  · v1 旧文件（无 createdAt/templates）照读 —— 容错在 LedgerSnapshot 的 init(from:) 里，
//    缺失的 createdAt 回填为交易日期（与数据库 V1→V2 迁移同一口径）。
//

import Foundation

/// 一次导入的结果 —— 三类数据分开计数，让用户看得见「到底进来了什么」。
struct LedgerImportResult: Equatable {
    /// 新插入的交易数。
    var transactionsAdded = 0
    /// 因 id 已存在而跳过的交易数（幂等去重，正常现象）。
    var transactionsSkipped = 0
    /// 校验不过（零金额/非有限金额等）而跳过的坏行数。**空商户不算坏行**，见文件头。
    var transactionsBad = 0

    var rulesAdded = 0
    /// 本机已有会命中同一商户的规则（三级归一化口径）、或同一份文件里的重复行，
    /// 而跳过的数量 —— 本机的规则永远比备份里的新。
    var rulesSkipped = 0
    /// **因为与本机规则冲突而没进来**的那些 keyword，原样列出。
    ///
    /// 为什么必须有：判据本身是对的（本机赢，且删除没有墓碑 —— 放宽它会让用户
    /// 删掉的错规则从旧备份里复活并夺权），但它一直是**静默**的。
    /// 本机有 `Tesco` 时，备份里用户自己写的 `Tesco Express` 会被判成冲突丢掉，
    /// 而回执只说「跳过 N 条」—— 用户连丢了什么都不知道，也就无从去规则页重建。
    /// 回执把这些名字列出来（多了折叠成「…等 N 条」），至少让人看得见。
    ///
    /// ⚠️ 只收**冲突**跳过的那些。两种跳过不进这里：
    /// · 同一份文件里的重复行 —— 那条规则已经插进去了，说它「丢了」是撒谎；
    /// · 本机那条的**分类完全相同** —— 「恢复自己的备份」时每条规则都会撞上一模一样的自己，
    ///   点名叫用户去补一条本机已经有的规则，照做只会看到它本来就在那儿（口径同
    ///   `TransactionManager.ruleConflict` 对同类返回 `.noConflict`）。
    /// 两种情况都仍然计进 `rulesSkipped` —— 数字不撒谎，只是不点名。
    /// ⚠️ 因此 `rulesSkippedKeywords.count <= rulesSkipped`，两者**不再恒等**。
    var rulesSkippedKeywords: [String] = []
    var rulesBad = 0

    var templatesAdded = 0
    var templatesSkipped = 0
    var templatesBad = 0
}

enum LedgerImport {

    /// 解码一份导出文件。v1（无 createdAt/templates）、v2（无 anchorDay）与 v3 都能读。
    /// 日期策略必须与 LedgerExport.makeEncoder() 的 .iso8601 对齐。
    static func decode(_ data: Data) throws -> LedgerSnapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(LedgerSnapshot.self, from: data)
    }
}
