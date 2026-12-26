//
//  LedgerImportFlow.swift
//  finance
//
//  **「选一份备份文件 → 合并进账本」这条路的全部代码**（2026-09-01 波 2 · B2-07 抽出）。
//
//  ## ⭐⭐ 为什么它离开了 `SettingsView`
//
//  这一整段（三个抛点三条 catch、三类数据分开报数、点名冲突 keyword）原来是设置页的
//  几个 `private func`。波 2 给 AI 补上 `importLedger` 那条能力之后**出现了第二个入口**
//  （记账助手页那张确认卡上的「选文件…」），而这个仓库对这种局面只有一个答案：
//  **两条路共用同一份实现**，⛔ 不许各写一版 —— 否则同一份坏文件会因为「从哪条路导入」
//  而得到两句不同的失败话，而那两句话指的下一步完全不同（换文件 / 去腾存储空间）。
//
//  ⚠️⚠️ **文件换了，key 一个字没换** ——`scripts/check-translations.py` 的
//  `ARG_SYMMETRY_WAIVERS` 按 **(文件, key)** 登记，那条「、坏行跳过 %@」的**文件名
//  已随本批同步改成本文件**。⛔ 下次再搬它，那张表要一起改，否则机检会同时报
//  「有一条豁免没人用」和「有一个调用点两侧不对称」。
//
//  ⚠️ 本文件**零 SwiftUI**：它只回答「这次导入发生了什么」（`Outcome`），
//  弹窗与那颗「重新选一个文件」由各自的宿主页面渲染（两页的 alert 形状本来就不同：
//  设置页是一张系统 alert，助手页是一张回执卡）。
//

import Foundation
import SwiftData

/// 「导入一份备份」的唯一实现。
enum LedgerImportFlow {

    /// 一次导入的结局。⚠️ `canRetryPick` ⛔ 不给默认值：新增一档失败时必须当场想清楚
    /// 「换一份文件救得了它吗」——救不了还把人推去挑文件，是这条路上最贵的一句错话。
    struct Outcome {
        let isFailure: Bool
        /// 给不给「重新选一个文件」那颗钮。⛔ 不给默认值：新增一档失败时必须当场想清楚。
        let canRetryPick: Bool
        let text: String
    }

    struct Prepared: Identifiable {
        let id = UUID()
        let snapshot: LedgerSnapshot
    }

    enum Preparation {
        case ready(Prepared)
        case failed(Outcome)
    }

    /// 只读准备：读取并解码选择的备份文件；apply 在用户明确选择后才幂等合并。
    ///
    /// ⭐ **三个抛点必须三条 catch**（2026-08-24）：这条路上原来是一个 `do` 套三个 `try`
    /// 共用一条 `catch`，于是**读文件失败**、**文件真的坏了**、**没能落库**这三件语义
    /// 完全不同的事共用一句「这个文件不是 Smart Tally 的备份，或者已经损坏。」。
    /// 最要命的那一格是第三格：换机恢复时设备存储满 ⇒ `importSnapshot` 里那句
    /// `context.save()` 抛 `NSSQLiteErrorDomain 13`（实测原文 "database or disk is full"）
    /// ⇒ 屏幕告诉用户**他唯一那份好备份坏了**，底下那颗钮还指使他去找一份不存在的第二份文件。
    /// 文件一个字节没错，错的是磁盘。
    /// ⛔ 三档一律不许拼 `error.localizedDescription`（§7-51）—— 实测 SQLITE_FULL 的那句是
    ///    "The operation couldn't be completed. (NSSQLiteErrorDomain error 13.)"，
    ///    正是那条纪律禁的句子。原因照旧只进面包屑（分档写，排查时一眼看出卡在哪一步）。
    @MainActor
    static func prepare(_ result: Result<URL, Error>, appLanguage: String) -> Preparation {
        // 数据库降级（内存容器）时拒绝导入：导进去的数据一退出就全丢，
        // 用户却会以为已经恢复了 —— 比不导入更糟。（正常情况下降级时根本进不到
        // 这个页面，ContentView 会整屏拦截；这里是第二道保险。）
        // ⚠️ `canRetryPick: false` —— 换一份文件救不了降级的数据库，别把人推去挑文件。
        guard !SharedModelContainer.shared.isDegraded else {
            return .failed(Outcome(isFailure: true, canRetryPick: false,
                text: L("数据库当前处于降级状态，导入的数据无法保存，已拒绝导入。请先重启 App 或按首页提示处理数据库问题。",
                        "The database is in degraded mode, so imported data could not be kept. Restart the app or resolve the database issue shown on the home screen first.",
                        appLanguage)))
        }

        let url: URL
        switch result {
        case .failure(let error):
            // 「文件」选择器自己失败（用户取消不会走到这里）。原因交给面包屑，
            // 屏幕上说人话 —— 系统那句话既不跟 App 语言走，也不给下一步。
            LedgerDiagnostics.step("导入失败（选择器）：\(error.localizedDescription)")
            return .failed(Outcome(isFailure: true, canRetryPick: true,
                text: L("读不到这个文件。", "Couldn’t read that file.", appLanguage)))
        case .success(let picked):
            url = picked
        }

        // 「文件」App 给的是 security-scoped URL，不先 startAccessing 读不了。
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        // ① 读文件。scope 拿不到（`accessing == false` 时照样往下读）、iCloud Drive 那份
        //    还没下载完、权限被拒 —— 都落在这一格。词汇跟选择器失败那支**同一句**：
        //    对用户来说这两件事就是同一件（「这个文件我读不到」）。
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            LedgerDiagnostics.step("导入失败（读文件）：\(error)")
            return .failed(Outcome(isFailure: true, canRetryPick: true,
                text: L("读不到这个文件。", "Couldn’t read that file.", appLanguage)))
        }

        // ② 解码。`LedgerImport.decode` 是 `JSONDecoder` 的薄包装，只抛 `DecodingError` ——
        //    这一格**才**是「文件真的不是备份 / 真的坏了」，原来那句话留在这里是对的。
        //    ⛔ 别把 `DecodingError` 的原话拼上去：它跟系统语言走，而且内容对用户是假的
        //    （`keyNotFound` 会说「it is missing」—— 文件明明就在那儿）。
        let snapshot: LedgerSnapshot
        do {
            snapshot = try LedgerImport.decode(data)
        } catch {
            LedgerDiagnostics.step("导入失败（解码）：\(error)")
            return .failed(Outcome(isFailure: true, canRetryPick: true,
                text: L("这个文件不是 Smart Tally 的备份，或者已经损坏。",
                        "This file isn’t a Smart Tally backup, or it’s damaged.", appLanguage)))
        }

        return .ready(Prepared(snapshot: snapshot))
    }

    /// The preview's explicit choice is the only point that writes ledger data or preferences.
    @MainActor
    static func apply(_ prepared: Prepared, context modelContext: ModelContext,
                      restoreSettings: Bool, appLanguage: String,
                      defaults: UserDefaults = .standard) -> Outcome {
        guard !SharedModelContainer.shared.isDegraded else {
            return Outcome(isFailure: true, canRetryPick: false,
                text: L("数据库当前处于降级状态，导入的数据无法保存，已拒绝导入。请先重启 App 或按首页提示处理数据库问题。",
                        "The database is in degraded mode, so imported data could not be kept. Restart the app or resolve the database issue shown on the home screen first.",
                        appLanguage))
        }

        // ③ 落库。`importSnapshot` 里唯一那句 throwing 语句是 `context.save()`，
        //    所以从这一格抛上来的**必然**是落库失败（磁盘满 / store 异常），与文件无关。
        //    ⭐「这个文件没问题」这半句是这条修复的全部要点：把用户从「我唯一的备份废了」拉回来。
        //    ⚠️ `canRetryPick: false` —— 这一档的下一步在 App 外面（去腾存储空间），
        //       当场重试必然同样失败，换一份文件更是南辕北辙。
        do {
            let outcome = try TransactionManager(context: modelContext, defaults: defaults)
                .importSnapshot(prepared.snapshot)
            let settings = restoreSettings && prepared.snapshot.settings?.isValid == true
                ? prepared.snapshot.settings : nil
            settings?.restore(defaults)
            if defaults === UserDefaults.standard {
                WidgetSnapshotWriter.refresh(context: modelContext)
                if settings != nil { LedgerAutoBackup.write(context: modelContext) }
            }
            // ⚠️ 2026-10-20（B073 A①）：「模块 / modules」→「功能开关 / features」，与预览页 footer 同一个叫法
            //    （碑在 `LedgerImportPicker.choicesSection` 的 footer 上）。
            let restored = settings != nil
                ? "\n" + L("预算、目标、功能开关和偏好设置已恢复。", "Budget, goal, features and preferences restored.", appLanguage)
                : ""
            return Outcome(isFailure: false, canRetryPick: false,
                           text: summary(outcome, appLanguage: appLanguage) + restored)
        } catch {
            LedgerDiagnostics.step("导入失败（入库）：\(error)")
            return Outcome(isFailure: true, canRetryPick: false,
                text: L("这个文件没问题，但没能存进数据库 —— 可能是 iPhone 存储空间不足。腾出空间后再导入一次。",
                        "The file is fine, but it couldn’t be saved — your iPhone may be out of storage. Free up space and import again.",
                        appLanguage))
        }
    }

    /// 导入结果摘要 —— 三类数据分开报数，坏行也如实说。
    ///
    /// ⚠️ 规则那一行原来写「本机已有 N」/「N kept local」，那是**说反话**：跳过的判据是
    /// 「本机已有任何一条**会命中这个商户**的规则」，不是「本机已有这一条」——
    /// 本机有 `Tesco` 时备份里的 `Tesco Express` 会被跳过，而本机根本没有 `Tesco Express`。
    /// 文案要么说清判据，要么别用「已有」这个词。
    /// ⚠️ 「坏行」那一段**只在真有坏行时才出现**（三处都是）。顺利路径上这三个数恒为 0，
    /// 而「坏行」是内部术语 —— 恒显示等于每次恢复备份都请用户去理解一个与他无关的词，
    /// 还平白让人担心自己的备份是不是坏了。计数与判据一个字没改，只是不说 0。
    static func summary(_ r: LedgerImportResult, appLanguage: String) -> String {
        let transactions = L("交易：新增 \(r.transactionsAdded)", "Transactions: \(r.transactionsAdded) added", appLanguage)
            + L("、已有跳过 \(r.transactionsSkipped)", ", \(r.transactionsSkipped) already present", appLanguage)
            + clause(ifNonZero: r.transactionsBad,
                     L("、坏行跳过 \(r.transactionsBad)",
                       ", \(Self.badRowCountEN(r.transactionsBad))", appLanguage))

        let rules = L("规则：新增 \(r.rulesAdded)", "Rules: \(r.rulesAdded) added", appLanguage)
            + L("、与本机规则冲突已跳过 \(r.rulesSkipped)",
                ", \(r.rulesSkipped) skipped (a local rule already covers those merchants)", appLanguage)
            + clause(ifNonZero: r.rulesBad,
                     L("、坏行 \(r.rulesBad)", ", \(r.rulesBad) bad", appLanguage))

        let templates = L("模板：新增 \(r.templatesAdded)", "Templates: \(r.templatesAdded) added", appLanguage)
            + L("、已有跳过 \(r.templatesSkipped)", ", \(r.templatesSkipped) already present", appLanguage)
            + clause(ifNonZero: r.templatesBad,
                     L("、坏行 \(r.templatesBad)", ", \(r.templatesBad) bad", appLanguage))

        return [transactions, rules, templates].joined(separator: "\n")
            + skippedRulesLine(r.rulesSkippedKeywords, appLanguage: appLanguage)
    }

    /// 计数为 0 时这一段整个不出现。
    private static func clause(ifNonZero count: Int, _ text: String) -> String {
        count > 0 ? text : ""
    }

    /// 「坏行跳过 N」的英文半边（中文不分单复数，由调用点原样拼）。
    ///
    /// 抽成静态纯函数与本仓其余几处用户可见计数同款（`AddTransactionFormView.otherEntryCountEN`、
    /// `TransactionListView.itemCountEN` …）—— `EnglishPluralTests` 钉的就是这个形状
    /// （`@State` / `@Query` 驱动的 body 在单测里跑不动，判据必须是纯函数）。
    ///
    /// 修的是英文自己的老 bug：这里原先写死 `", \(r.transactionsBad) bad rows skipped"`，
    /// 恢复备份只坏了一行时英文档写「1 bad rows skipped」。四种译文语言早就按
    /// `BARE_COUNT_PLURALS` 给了 {one, other}（fr「1 ligne invalide ignorée」），
    /// 只有英文这半边一直没跟上。
    static func badRowCountEN(_ count: Int) -> String {
        count == 1 ? "1 bad row skipped" : "\(count) bad rows skipped"
    }

    /// 被判成冲突、因而**没进来**的规则键，原样列出来。
    ///
    /// 判据本身不动（`TransactionManager.importSnapshot`：本机已有任何一条会命中这个商户的
    /// 规则就跳过）—— 放宽它会重开另一个洞：删除没有墓碑，用户删掉的错规则会从旧备份里
    /// 复活并靠归一化夺权。这里修的是**「静默」那一半**：本机有 `Tesco` 时，备份里用户
    /// 自己写的 `Tesco Express` 会被丢掉，而回执只说「跳过 N 条」，用户连丢了什么都不知道，
    /// 也就无从去规则页重建。
    ///
    /// 超过 5 条折叠成「…等 N 条」：这是个 alert，不是日志 —— 一屏放不下就等于没说。
    ///
    /// ⚠️ 名单里**不含**「本机那条分类完全相同」的那些（`importSnapshot` 那里不 append）——
    /// 「恢复自己的备份」时每条规则都会撞上一模一样的自己，点名叫人去补一条他已经有的规则
    /// 是这条回执上最响的一句噪音。于是顺利路径上这一整句根本不出现。
    ///
    /// ⭐ 名单只拼**一份**，分隔符与折叠尾缀自己各走一层 `L()`。
    ///   以前这里中文侧拼「、」+「…等 N 条」、英文侧拼「, 」+「, … N in total」，
    ///   而 `L()` 渲染 fr/de/es/pt 时 `%@` 是用**中文侧**的实参回填的 ——
    ///   法国用户的导入回执于是长这样：`Règles non importées : 咖啡、Netto…等 7 条.`。
    ///   只跳过两条也一样漏：那个全角顿号本身就是中文。
    private static func skippedRulesLine(_ keywords: [String], appLanguage: String) -> String {
        guard !keywords.isEmpty else { return "" }
        let head = keywords.prefix(5)
        let list = head.joined(separator: L("、", ", ", appLanguage))
            + (keywords.count > head.count
               ? L("…等 \(keywords.count) 条", ", … \(keywords.count) in total", appLanguage)
               : "")
        return "\n" + L("没进来的规则：\(list)。可以去「分类规则」里手动补。",
                        "Rules not imported: \(list). You can re-add them under Category rules.",
                        appLanguage)
    }
}
