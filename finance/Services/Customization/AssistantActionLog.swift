//
//  AssistantActionLog.swift
//  finance
//
//  「AI 到底替我改过什么」——**一份看得见、能撤销、能删掉的流水**。
//
//  ⭐ 它存在的理由写在产品目标里：**凡 AI 写下的都要在设置页可见 / 可编辑 / 可删除。**
//  确认卡只在**改动发生的那一秒**说了一次话；三天后用户想起「我好像让它改过预算」，
//  没有这份流水就只能靠记忆。所以：
//   · 每一笔 AI 落库都进这里（⛔ 不是采样、不是只记失败）；
//   · 每一条都点名**改动落在设置页的哪个位置**（回执里的 `location`）；
//   · `.undoable` 的一条给一颗「撤销」—— ⭐ 撤销**走同一条确认卡通道**
//     （反向 input → `preview` → 用户确认 → `apply`），⛔ 不是一次静默回写。
//     好处是「撤销一次新建分类」也会如实说「这会把 3 笔账移到未分类」。
//
//  ⚠️ **存的是原始值不是渲染好的串**（`ConfigChange` 里是 `ConfigValue`）：
//     存渲染串会让「后来把界面换成英文」的用户看到一份中英混排的流水。
//     读出来的时候按**当时的界面语言**重新渲染，全程走 `L()`。
//
//  ⚠️ UserDefaults 型 store 的三条既有纪律照旧：键只在这里定义一处、
//     `(defaults:)` 必须可注入（没注入就测不了）、写入口只有一个。
//     ⚠️ 这个键**刻意不是一条能力**（AI 不许改自己的日志），
//     所以它在 `scripts/check-capability-registry.py` 的 EXEMPT 里，理由写在那儿。
//

import Foundation

// MARK: - 一条记录

struct AssistantActionRecord: Codable, Equatable, Identifiable {

    /// 撤销要跑的那一次调用：一条能力 + 一份反向参数。
    /// ⚠️ 它**不是**「回滚补丁」，就是一次普通的能力调用 —— 于是撤销天然走同一道闸门、
    /// 同一张确认卡、同一份 `apply`，⛔ 不存在「只有撤销这条路才有的写入分支」。
    struct UndoSpec: Codable, Equatable {
        /// `CapabilityKey.rawValue`。⚠️ 存串不存枚举：旧版本写下的日志里可能有
        /// 这一版已经改名的 case，那时候该做的是**这一条不给撤销按钮**，
        /// ⛔ 不是让整份 JSON 解码失败、把用户全部历史一起弄丢。
        let key: String
        /// `CapabilityField.rawValue` → 串（就是 `CapabilityInput` 的形状）。
        let fields: [String: String]
        /// ⭐⭐ **集合型那几格**（2026-09-02 波 5 · B5-05）。`CapabilityField.rawValue` → 名单。
        ///
        /// ⚠️ **Optional 是判据不是省事**：这份流水住在 UserDefaults 里，
        /// 而**旧版本写下的记录里没有这个键** —— 合成的 `init(from:)` 对 Optional
        /// 属性走 `decodeIfPresent`，缺席读成 nil；写成非 Optional 会让**整份 JSON
        /// 解码失败、把用户全部历史一起弄丢**（逐字照 `key` 那一格上「⛔ 不是让整份
        /// JSON 解码失败」那句碑）。
        ///
        /// ⚠️⚠️ **它 ⛔ 不违反「别在 `UndoSpec` 里塞一份成员名单」那条碑**（就在下面
        /// 概念卡那一支上）：那条碑禁的是**只有撤销这条路才有的写入** —— 概念卡
        /// 没有任何一条能力能写一份具体的成员名单。而这一格反过来：`tallyCountedSet`
        /// **就是**用户自己说得出的那句话（「次数卡只数咖啡和奶茶」），撤销走的
        /// 正是那条能力的正门、同一道 `existingCategorySet` 闸。
        let lists: [String: [String]]?

        init(key: String, fields: [String: String], lists: [String: [String]]? = nil) {
            self.key = key
            self.fields = fields
            self.lists = lists
        }

        var capability: CapabilityKey? { CapabilityKey(rawValue: key) }

        var input: CapabilityInput {
            var out = CapabilityInput()
            for (name, value) in fields {
                guard let field = CapabilityField(rawValue: name) else { continue }
                out[field] = value
            }
            for (name, value) in lists ?? [:] {
                guard let field = CapabilityField(rawValue: name) else { continue }
                out[list: field] = value
            }
            return out
        }
    }

    /// 批量操作（「改」动词）的键。⚠️ **刻意不是一个 `CapabilityKey`** ——
    /// 能力注册表管的是「AI 能改这个 App 的哪些设置」，而批量改账动的是**账本数据**，
    /// 值域、预览、回滚档全都是另一套（`BulkEditPlan`）。硬塞进注册表会让
    /// `CapabilityRegistryTests` 那份「7 键 + 4 表 CRUD 面」的 inventory 失去意义。
    static let bulkEditKey = "bulkLedgerEdit"

    /// 撤销保留原动作来源，独立键区分“做了”与“已还原”；旧记录继续按旧键读取。
    static let bulkEditUndoKey = "bulkLedgerUndo"

    static func bulkRestoreRecord(source: BulkActionPayload, restoredCount: Int) -> Self {
        Self(key: bulkEditUndoKey, changes: [],
             bulk: BulkActionPayload(action: source.action, matchedCount: restoredCount,
                                     target: nil, restore: [], truncated: false))
    }

    /// 「记」动词记下一笔（2026-08-18 R-F）。理由同 `bulkEditKey`：它动的是账本数据。
    static let logEntryKey = "ledgerEntryLog"

    /// 撤销一次「记」——**删除那一笔及已确认、仍未结清的关联欠账**。
    /// ⚠️ 单列一个键而不是复用 `logEntryKey` + 一个布尔：流水行上「记了一笔」与
    /// 「删掉了刚记的那一笔」必须是两句话（一条读起来像没发生的记录是本仓的红线）。
    static let logEntryUndoKey = "ledgerEntryUndo"

    /// ⭐ **单笔那一层**（2026-09-02 波 4 · B4-02…B4-06）。理由同上面两个键：
    /// 它动的是**账本数据**，而能力注册表管的是「AI 能改这个 App 的哪些设置」。
    /// ⚠️ 五档共用一个键，方向由 `SingleEntryPayload.action` 说 ——
    /// ⛔ 别按档拆五个键：流水行上那句话由 `title` 逐档说清楚，
    /// 而键的作用是「走哪条撤销通道」，五档走的是同一条（`undoSingleEntry`）。
    static let singleEntryKey = "ledgerEntrySingle"

    /// 撤销一次单笔操作。
    /// ⚠️ **单列一个键而不是复用 `singleEntryKey` + 一个布尔** —— 逐字照
    /// `logEntryKey` ↔ `logEntryUndoKey` 那一对：流水行上「删掉了那一笔」与
    /// 「把删掉的那一笔写回去」必须是**两句话**（一条读起来像没发生过的记录是本仓红线）。
    /// ⚠️⚠️ **⛔ 别把这一族记成 `bulkEditKey`**（第一版就是这么写的，当场是句假话）：
    /// 那个键的标题会印成「把 1 笔账改回原来的分类」—— 而撤销的可能是一次**保修登记**。
    static let singleEntryUndoKey = "ledgerEntrySingleUndo"

    let id: UUID
    let date: Date
    /// 落了哪条能力（`CapabilityKey.rawValue`，理由同 `UndoSpec.key`）。
    /// 批量操作那一族用 `bulkEditKey`。
    let key: String
    /// 那次改动的 before → after。**只存真的变了的行**（没变的行进不了流水：
    /// 一条「什么都没改」的记录读起来像一次没发生的改动）。
    let changes: [ConfigChange]
    /// nil = 这一条不给撤销（不可逆 / 交互式 / 构造不出安全的反向参数）。
    let undo: UndoSpec?
    /// 批量操作的载荷（2026-08-18 R-E）：条数 + 落地分类 + **逐笔旧分类**。
    /// ⚠️ 撤销走的是另一条通道（`TransactionManager.bulkRestorePlan`），⛔ 不是 `undo`
    /// —— 那条通道认的是 `CapabilityKey`，而批量改账不在注册表里（见 `bulkEditKey`）。
    /// ⚠️ `Optional` + 合成 `Codable` = 旧版本写下的日志缺这一格照样解得出来。
    let bulk: BulkActionPayload?
    /// 「记」动词记下的那一笔（2026-08-18 R-F）。
    /// ⚠️ 撤销走**第三条**通道（按 id 找到那一笔 → 确认卡 → `TransactionManager.delete`），
    /// ⛔ 不是 `undo`（那条认 `CapabilityKey`）也不是 `bulk`。
    /// ⚠️ `Optional` + 合成 `Codable` = 旧版本写下的日志缺这一格照样解得出来。
    let entry: LoggedEntryPayload?
    /// ⭐ **单笔那一层的载荷**（2026-09-02 波 4 · B4-02…B4-06）。
    ///
    /// ⚠️ 撤销走**第四条**通道（`TransactionManager.undoSingleEntry`，五档各一条既有实现），
    /// ⛔ 不是 `undo`（那条认 `CapabilityKey`）、⛔ 不是 `bulk`（那条是四格反查）、
    /// ⛔ 不是 `entry`（那条只会删）。
    /// ⚠️⚠️ **门 A 那一档同时挂 `single` 与 `bulk`**：还款那一行在这一格，
    /// 归档那一半的逐笔凭据在 `bulk` 里 —— 形状先例是 `ruleUpsertWithHistory`
    /// （`undo` + `bulk` 同时挂在一条记录上）。两半**必须都撤得回**才给按钮
    /// （判据在 `isUndoable`，理由在 `IOUView.confirmDoor` 那块碑上：
    ///  只删行不撤标记是「撤一半」，比不撤更难解释）。
    /// ⚠️ `Optional` + 合成 `Codable` = 旧版本写下的日志缺这一格照样解得出来。
    let single: SingleEntryPayload?

    init(id: UUID = UUID(),
         date: Date = Date(),
         key: String,
         changes: [ConfigChange],
         undo: UndoSpec? = nil,
         bulk: BulkActionPayload? = nil,
         entry: LoggedEntryPayload? = nil,
         single: SingleEntryPayload? = nil) {
        self.id = id
        self.date = date
        self.key = key
        self.changes = changes
        self.undo = undo
        self.bulk = bulk
        self.entry = entry
        self.single = single
    }

    var capability: CapabilityKey? { CapabilityKey(rawValue: key) }

    /// 标题走注册表那一份（⛔ 别在这里另写一套能力名）。认不出的键印 rawValue ——
    /// 那是一条来自别的版本的记录，印原样比印一句假话强。
    private static func iouCountEN(_ count: Int) -> String {
        count == 1 ? "1 IOU" : "\(count) IOUs"
    }

    /// 账本动作的标题已经是完整过去式，设置动作才加「已改」。
    func receiptTitle(_ lang: String) -> String {
        if entry != nil || single != nil || bulk != nil { return title(lang) }
        return L("已改：\(title(lang))", "Changed: \(title(lang))", lang)
    }

    func title(_ lang: String) -> String {
        if key == Self.bulkEditUndoKey, let bulk {
            return AssistantBulkRestoreText.title(action: bulk.editAction, count: bulk.matchedCount,
                                                   applied: true, lang: lang)
        }
        // ⭐ 波 4 的单笔那一族**排在最前**：门 A 那一条同时挂着 `single` 与 `bulk`，
        //   而下面 `bulk` 那一支会把它印成一句「把 5 笔账收进已结清」——
        //   那只说了一半（漏掉了「记了一笔 £300 的还款」，而那半才是钱动了的那一半）。
        if let single { return singleTitle(single, lang) }
        if let entry {
            // ⚠️ 金额格式跟**设备地区**（⛔ 不套 `appLocale` —— 全仓硬约定，
            //    `check-money-locale.py` 是它的读者）。
            let money = MoneyFormatter.string(entry.amount, code: entry.currency)
            let name = entry.merchant.isEmpty
                ? L("未知商户", "Unknown merchant", lang) : entry.merchant
            if key == Self.logEntryUndoKey {
                if let count = entry.splitDebtCount, count > 0 {
                    return L("删掉了 \(count) 笔欠账和刚记的「\(name) \(money)」",
                             "Deleted \(Self.iouCountEN(count)) and the entry you just logged: \(name) \(money)", lang)
                }
                return L("删掉了刚记的「\(name) \(money)」",
                         "Deleted the entry you just logged: \(name) \(money)", lang)
            }
            return L("记了一笔：\(name) \(money)",
                     "Logged \(name) \(money)", lang)
        }
        if let bulk, let action = bulk.editAction {
            let count = bulk.matchedCount
            switch action {
            case .recategorize:
                // ⚠️ `target == nil` 的改分类记录**只有一种来源**：一次撤销
                //   （逐笔写回各自的旧分类，没有统一落点）。印「改成「」」是句假话。
                guard let target = bulk.target else {
                    return L("已把 \(count) 笔账改回原来的分类",
                             "Moved \(Self.entryCountEN(count)) back to their old categories", lang)
                }
                return L("已把 \(count) 笔账改成「\(target)」",
                         "Moved \(Self.entryCountEN(count)) to \u{201C}\(target)\u{201D}", lang)
            case .delete:
                return L("删掉了 \(count) 笔账", "Deleted \(Self.entryCountEN(count))", lang)
            // ⭐ R-M0 三档。⚠️ 与上面 `recategorize` 逐条同构：**目标值必须印出来**，
            //    而目标值缺席（= 那是一条撤销记录，逐笔写回各自的旧值、没有统一落点）时
            //    换一句「改回原来的」——⛔ 印「标成「」」是句假话。
            case .setKind:
                guard let raw = bulk.targetKind,
                      let kind = LedgerQueryKind.fromStored(raw) else {
                    // ⚠️ nil 在这一档有**两种**读法：撤销记录，或者「标成普通」
                    //    （普通消费在库里就是没有值）。两者都印这一句 —— 撤销那一条
                    //    的措辞略宽但不假；⛔ 别为了措辞更准去猜。
                    return L("已把 \(count) 笔账改回原来的种类",
                             "Changed \(Self.entryCountEN(count)) back to what they were", lang)
                }
                let name = LedgerKindLabel.text(kind, lang: lang)
                return L("已把 \(count) 笔账标成「\(name)」",
                         "Marked \(Self.entryCountEN(count)) as \u{201C}\(name)\u{201D}", lang)
            // ⚠️ 动词是**「收进已结清」**（2026-09-01 统一）：借出借入那一页上同一个
            //    `.settle` 动作逐字就是这三个字 —— ⛔ 同一件事两块屏幕上不许两个动词。
            case .settle:
                return L("已把 \(count) 笔账收进已结清",
                         "Filed \(Self.entryCountEN(count)) under Settled", lang)
            case .setAccount:
                guard let name = bulk.targetAccount else {
                    return L("已把 \(count) 笔账从卡上摘掉",
                             "Took \(Self.entryCountEN(count)) off the card", lang)
                }
                return L("已把 \(count) 笔账归到「\(name)」",
                         "Moved \(Self.entryCountEN(count)) onto \u{201C}\(name)\u{201D}", lang)
            // ⭐ 波 3 两档（B3-02 / B3-03）。⚠️ 与上面每一档逐条同构：**方向必须印出来**，
            // ⚠️⚠️ **中文 key 起手多一个「已」**（⛔ 别照上面几档抄掉它）：
            //    确认卡说的是「**要**做这件事」、流水说的是「**做过了**」，英文侧天然分成
            //    Mark / Marked 两个词，而中文不变位 —— 两边共用一条中文 key 时，
            //    fr/de/es/pt 是按**中文 key** 查表的，那四门语言里必然有一档被印错。
            //    `check-translations.py` 反方向那一条（同一中文 key 挂多个英文串）会红，
            //    而上面 `recategorize` / `setAccount` 几档的同款债今天正躺在
            //    `ZH_POLYSEMY_OPEN`（待拆）里 —— ⛔ 本波不许再造第二条。
            //    而方向缺席（= 那是一条撤销记录，逐笔写回各自的旧串、没有统一落点）时
            //    换一句「改回原来的」——⛔ 印一个空方向是句假话。
            case .setSplit:
                guard let target = bulk.targetSplit else {
                    return L("已把 \(count) 笔账的「共享」改回原样",
                             "Put Shared back the way it was on \(Self.entryCountEN(count))", lang)
                }
                return target
                    ? L("已把 \(count) 笔账标成「共享」",
                        "Marked \(Self.entryCountEN(count)) as Shared", lang)
                    : L("已把 \(count) 笔账的「共享」去掉",
                        "Took Shared off \(Self.entryCountEN(count))", lang)
            case .setTaxTag:
                guard let target = bulk.targetTaxTag else {
                    return L("已把 \(count) 笔账的「报税时要用」改回原样",
                             "Put Tax-relevant back the way it was on \(Self.entryCountEN(count))", lang)
                }
                return target
                    ? L("已把 \(count) 笔账标成「报税时要用」",
                        "Marked \(Self.entryCountEN(count)) as Tax-relevant", lang)
                    : L("已把 \(count) 笔账的「报税时要用」去掉",
                        "Took Tax-relevant off \(Self.entryCountEN(count))", lang)
            }
        }
        return capability.map { CapabilityRegistry.capability($0).title(lang) } ?? key
    }

    /// ⭐⭐ **「这一条给不给撤销按钮」——全 App 唯一一份判据**（2026-08-19 R-P 抽出来）。
    ///
    /// 抽它的理由是**它马上要有第二个读者**：R-P 把操作流水挪成独立一页
    /// （`AssistantActionLogView`），而回执卡就地也要给一颗撤销（刚发生的那一件不该
    /// 让人先开菜单再翻一页）。两处各写一遍这三支 OR，就是两份会各自漂移的判据 ——
    /// 研究段 P8 记的正是这个形状（那时两处的判据**已经不一样**：流水行多问一句
    /// `record.key == logEntryKey`）。
    ///
    /// 三支互斥、缺一不可（三条撤销通道各一支，见上面 `undo` / `bulk` / `entry` 的碑）：
    ///   · `undo != nil` —— 设置类能力：反向参数 → 预览 → 确认卡 → `apply`；
    ///   · `bulk?.canUndo == true` —— 批量改账：`bulkRestorePlan` 那条通道；
    ///   · `key == logEntryKey` —— 「记」下的那一笔：撤销 = 把它删掉。
    /// ⚠️ ⛔ **`logEntryUndoKey`（「删掉了刚记的那一笔」）不给** ——「撤销的撤销」
    ///    等于再说一遍那句话，⛔ 不做成来回摆的开关（与批量撤销同一条碑）。
    var isUndoable: Bool {
        guard key != Self.bulkEditUndoKey else { return false }
        return undo != nil || bulk?.canUndo == true || key == Self.logEntryKey
            || singleIsUndoable
    }

    /// ⭐ 单笔那一族（波 4）撤不撤得回。
    ///
    /// ⚠️⚠️ **门 A 是一次合取，⛔ 不是「有一半就给」**：还款那一行由 `single` 撤，
    /// 归档那一半由 `bulk` 撤 —— 逐字照 `IOUView.confirmDoor` 那块碑
    /// （「门 A 写了行、批量却撤不回来（超过 `undoCap`）时**整条撤销都不给** ——
    ///  只删行不撤标记是『撤一半』，比不撤更难解释」）。
    private var singleIsUndoable: Bool {
        // ⛔ **撤销的撤销不给**（逐字照 `logEntryUndoKey` 那条与批量撤销那块碑）：
        //    再撤一次等于把原来那句话再说一遍。
        guard key == Self.singleEntryKey else { return false }
        guard let single, single.canUndo else { return false }
        guard single.entryAction == .settleWithRepayment else { return true }
        return bulk?.canUndo == true
    }

    /// 单笔那一族的流水行标题。⚠️ 五档各一句，⛔ 不许折成一句「改了一笔账」——
    /// 一条读起来像没发生过什么的记录是本仓的红线（碑在 `logEntryUndoKey` 上）。
    ///
    /// ⚠️⚠️ **中文 key 起手一律带「已」**（逐字照波 3 `.setSplit`/`.setTaxTag` 那块碑）：
    /// 确认卡说的是「**要**做这件事」、流水说的是「**做过了**」，英文侧天然分成
    /// Delete / Deleted 两个词而中文不变位 —— 两边共用一条中文 key 时，
    /// fr/de/es/pt 是按**中文 key** 查表的，那四门语言里必然有一档被印错。
    private func singleTitle(_ payload: SingleEntryPayload, _ lang: String) -> String {
        // ⚠️ 金额格式跟**设备地区**（⛔ 不套 `appLocale` —— 全仓硬约定，
        //    `check-money-locale.py` 是它的读者）。
        let money = MoneyFormatter.string(payload.amount, code: payload.currency)
        let name = payload.merchant.isEmpty
            ? L("未知商户", "Unknown merchant", lang) : payload.merchant
        // ⭐ 撤销那一族的五句（⛔ 与下面五句是**两套话**，理由在 `singleEntryUndoKey` 上）。
        if key == Self.singleEntryUndoKey {
            switch payload.entryAction {
            case .deleteOne:
                if let debts = payload.splitDebts, !debts.isEmpty {
                    return L("已把 \(debts.count) 笔欠账和删掉的那一笔写回去",
                             "Restored the deleted entry and \(Self.iouCountEN(debts.count))", lang)
                }
                // ⚠️ 英文侧**必须与撤销卡上那句分开**（那一句是祈使「Put that deleted
                //    entry back」）：同一个英文串挂两条中文 key ⇒ 四语各自分叉，
                //    而英文界面上看不出来（`check-translations.py` 反方向第 ② 条）。
                return L("已把删掉的那一笔写回去", "Deleted entry restored", lang)
            case .setAmount:
                return L("已把「\(name)」的金额改回去", "Changed \(name)’s amount back", lang)
            case .setWarranty:
                return L("已把「\(name)」的保修改回去", "Put \(name)’s warranty back", lang)
            case .claimShortfall:
                // ⚠️ 英文侧**必须与撤销卡上那句分开**（逐字同上面 `.deleteOne` 那条理由）：
                //    2026-09-12 终验把撤销卡按「有没有回款行可删」分成了两支，
                //    其中不带后半句的那一支英文正是 "Put …’s claim back on the to-do list"
                //    ⇒ 同一个英文串挂两条中文 key，四语会各自分叉而英文界面看不出来。
                //    ⇒ 这一句改成**陈述**（它记的是已经发生的事），中文 key 一个字没动。
                return L("已把「\(name)」的报销退回待办",
                         "\(name)’s claim is back on the to-do list", lang)
            case .settleWithRepayment:
                return L("已撤销「\(name)」那笔还款与归档",
                         "Undid \(name)’s repayment and filing", lang)
            case nil:
                return payload.action
            }
        }
        switch payload.entryAction {
        case .deleteOne:
            if let debts = payload.splitDebts, !debts.isEmpty {
                return L("已删掉 \(debts.count) 笔欠账和那一笔「\(name) \(money)」",
                         "Deleted \(Self.iouCountEN(debts.count)) and that entry: \(name) \(money)", lang)
            }
            return L("已删掉那一笔「\(name) \(money)」",
                     "Deleted that entry: \(name) \(money)", lang)
        case .setAmount:
            return L("已把「\(name)」那一笔改成 \(money)",
                     "Changed \(name) to \(money)", lang)
        case .setWarranty:
            guard let until = payload.warrantyAfter else {
                return L("已改了「\(name)」的保修", "Updated the warranty on \(name)", lang)
            }
            let day = until.formatted(.dateTime.year().month().day().locale(appLocale(lang)))
            return L("已把「\(name)」的保修登记到 \(day)",
                     "Logged warranty on \(name) until \(day)", lang)
        case .claimShortfall:
            // ⚠️ `shortfallAmount` 的名字是**持久化契约**（碑在 `SingleEntryPayload` 上）：
            //    2026-09-12 C 案之后它装的是**回款额（正数）**，⛔ 别照名字读成「差额」。
            guard let back = payload.shortfallAmount else {
                return L("已把「\(name)」的报销结清了",
                         "Filed the claim for \(name) as settled", lang)
            }
            let money = MoneyFormatter.string(back, code: payload.currency)
            return L("已把「\(name)」的报销结清，并记了一行 \(money) 的回款",
                     "Settled the claim for \(name) and logged a \(money) repayment", lang)
        case .settleWithRepayment:
            let count = payload.archivedCount ?? 0
            return L("已记下「\(name)」的还款 \(money)，并归档 \(count) 笔",
                     "Logged \(name)’s repayment of \(money) and filed \(Self.entryCountEN(count))",
                     lang)
        case nil:
            // 来自别的版本的记录：印原样比印一句假话强（同 `title` 末尾那条）。
            return payload.action
        }
    }

    /// 英文单复数（⚠️ 中文那半由调用点原样拼「N 笔」，本来就不分单复数）。
    /// 写法照 `AddTransactionFormView.otherEntryCountEN` —— 全仓同一个形状。
    static func entryCountEN(_ count: Int) -> String {
        count == 1 ? "1 entry" : "\(count) entries"
    }
}

// MARK: - 「记」动词的载荷

/// 一次「一句话记账」真正落库之后记下来的东西（2026-08-18 R-F）。
///
/// ⭐ **存的是落库之后从那一笔上读回来的真值**，⛔ 不是草稿卡上的值 ——
/// 用户完全可能在确认表单里把金额或商户改掉，而回执与流水必须说**真正发生的事**
/// （同 `applyBulkEdit` 那条「回执里的数是落库那一刻真的动了几笔」的碑）。
struct LoggedEntryPayload: Codable, Equatable, Sendable {
    /// 那一笔的 `Transaction.id`。⚠️ **存串不存 UUID**：解不出来时该做的是
    /// 「这一条不给撤销按钮」，⛔ 不是让整份流水解码失败、把用户全部历史一起弄丢
    /// （同 `UndoSpec.key` 那条）。
    let transactionID: String
    let merchant: String
    let amount: Double
    let currency: String
    let category: String
    let date: Date
    var splitDebtCount: Int? = nil

    var id: UUID? { UUID(uuidString: transactionID) }
}

// MARK: - 存储

enum AssistantActionLog {

    /// UserDefaults 键。⚠️ 只在这里定义一处。
    static let storageKey = "assistantActionLog"

    /// 上限。⚠️ **有意很小**：这是「最近它替我做了什么」的回执墙，不是审计日志。
    /// 无上限的历史在这个 App 里只有一个下场 —— 一份越来越大、谁也不会翻到底的 JSON。
    static let capacity = 20

    /// 最新的排最前。
    static func records(_ defaults: UserDefaults = .standard) -> [AssistantActionRecord] {
        guard let data = defaults.string(forKey: storageKey)?.data(using: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer()
            if let seconds = try? value.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: seconds)
            }
            // 旧流水仍可读；已经丢掉的亚秒不猜修，撤销继续由原来的精确凭据判断。
            let text = try value.decode(String.self)
            guard let date = ISO8601DateFormatter().date(from: text) else {
                throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid action log date")
            }
            return date
        }
        // 解不出来 = 当空。⛔ 别抛：一份坏掉的流水不该让设置页打不开。
        return (try? decoder.decode([AssistantActionRecord].self, from: data)) ?? []
    }

    /// 多轮那句「撤销」指到的那一条 —— ⭐ **它必须过 `isUndoable`**。
    ///
    /// ⚠️⚠️ 抽这个函数的理由只有一条：多轮那条路（`SmartSettingsView` 的 `.undo(key:)`）
    /// 原来是全仓**唯一不过滤**的撤销入口（另外三处 —— 回执卡 / 流水页 / `undoLast`
    /// 能力 —— 都先问过 `isUndoable`）。不过滤的后果是「撤销的撤销」与「门 A 归档
    /// 撤不回来」两档都能从这条路摆到卡上，而前者按下去会往账本里**净写一行**。
    /// ⚠️ 它同时是那条路的**机器读者的落点**：`undo(_:)` 是 View 的 private，测不到。
    static func undoable(key: String,
                         _ defaults: UserDefaults = .standard) -> AssistantActionRecord? {
        records(defaults).first { $0.key == key && $0.isUndoable }
    }

    /// 追加一条（落库成功之后调）。超出上限时**丢最老的**。
    @discardableResult
    static func append(_ record: AssistantActionRecord,
                       _ defaults: UserDefaults = .standard) -> [AssistantActionRecord] {
        write(Array(([record] + records(defaults)).prefix(capacity)), defaults)
    }

    /// 删一条（用户在流水里左滑）。「可删除」是产品目标的一部分。
    @discardableResult
    static func remove(id: UUID, _ defaults: UserDefaults = .standard) -> [AssistantActionRecord] {
        write(records(defaults).filter { $0.id != id }, defaults)
    }

    @discardableResult
    static func clear(_ defaults: UserDefaults = .standard) -> [AssistantActionRecord] {
        defaults.removeObject(forKey: storageKey)
        return []
    }

    @discardableResult
    private static func write(_ records: [AssistantActionRecord],
                              _ defaults: UserDefaults) -> [AssistantActionRecord] {
        let encoder = JSONEncoder()
        // 原始 referenceDate 秒直接往返，保留嵌套撤销凭据的亚秒。
        // 不经过 Unix epoch 加减：转换本身也可能使 Double 丢掉最低有效位。
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var value = encoder.singleValueContainer()
            try value.encode(date.timeIntervalSinceReferenceDate)
        }
        guard let data = try? encoder.encode(records),
              let text = String(data: data, encoding: .utf8) else {
            return records
        }
        defaults.set(text, forKey: storageKey)
        return records
    }

    // MARK: - 反向参数（撤销）

    /// ⚠️⚠️ **必须在 `apply` 之前调** —— 设置那一族的旧值是现读 UserDefaults 的，
    /// 落库之后再读就只剩新值了。⛔ 这不是可以「顺手挪到后面」的一句。
    ///
    /// 返回 nil = 这一条不给撤销按钮。三种情况：
    ///   · `.confirmTwice`（分类改名/合并、分类删除、周期账删除）—— 改动跨表、
    ///     旧状态在库里已经没有第二份，撤销只能靠猜；
    ///   · `.interactive`（App 锁两条）—— 开关要用户当场过系统本人验证，
    ///     ⛔ 不进任何批处理，撤销也一样；
    ///   · 反向参数构造不出（旧值本来就是「未设置」而这条能力表达不了「清空」）。
    static func undoSpec(for plan: ConfigChangePlan,
                         context: CapabilityContext) -> AssistantActionRecord.UndoSpec? {
        switch plan.key {

        // —— 设置族：旧值现读 defaults（⛔ 别从 plan.changes 反解：
        //    语言那一行存的是**自称**「中文 (简体)」，不是 `zh-Hans` 这个码）。
        case .budgetSet, .budgetClear:
            if let old = BudgetStore.monthlyAmount(context.defaults) {
                return spec(.budgetSet, [.budgetAmount: amountToken(old)])
            }
            // 旧值是「关着」：`budgetSet` 表达不了关闭（≤0 一律拒绝），关闭是另一条能力。
            return plan.key == .budgetSet ? spec(.budgetClear, [:]) : nil

        // 存钱目标两条（R-I）：与预算那两条**逐字同形**。
        case .savingsGoalSet, .savingsGoalClear:
            if let old = SavingsGoalStore.amount(context.defaults) {
                return spec(.savingsGoalSet, [.savingsGoalAmount: amountToken(old)])
            }
            return plan.key == .savingsGoalSet ? spec(.savingsGoalClear, [:]) : nil

        case .monthPeriodSet:
            return spec(.monthPeriodSet,
                        [.monthPeriodDay: String(MonthPeriod.current(context.defaults))])

        case .homeCurrencySet:
            return spec(.homeCurrencySet, [.homeCurrency: HomeCurrency.current(context.defaults)])

        case .appLanguageSet:
            return spec(.appLanguageSet, [.appLanguage: AppLanguage.current(context.defaults)])

        case .appLockGrace:
            return spec(.appLockGrace,
                        [.graceSeconds: String(AppLockGrace.current(context.defaults))])

        // —— 显示变体（2026-08-18 R-K）。两条都属「设置族」：旧值现读 defaults。
        case .rowDensitySet:
            return spec(.rowDensitySet,
                        [.rowDensity: RowDensity.current(context.defaults).rawValue])

        // widget 柱子粒度（2026-09-02 ④）：同属「设置族」，撤销 = **同一条能力带旧值**
        // （⛔ 不是反面那条零参数能力 —— 它根本没有反面，两档共用一条能力）。
        // ⚠️ 旧值读 **App Group** 那份（键住 suite，判档走
        //   `CapabilityRegistry.widgetBarsDefaults`）：裸读 `context.defaults` 会在生产档
        //   恒答默认档 ⇒ 撤销会把用户拨回「按月」而不是他原来那一档。
        case .widgetBarsSet:
            return spec(.widgetBarsSet,
                        [.widgetBars: WidgetBarGranularity
                            .current(CapabilityRegistry.widgetBarsDefaults(context)).rawValue])

        // ⚠️ 撤销 = **反面那条能力**（同模块开关），⛔ 不是「同一条带反过来的参数」——
        //    这两条是零参数能力，方向写在能力名里。
        case .amountBlurEnable:
            return spec(.amountBlurDisable, [:])
        case .amountBlurDisable:
            return spec(.amountBlurEnable, [:])
        // ≈ 符号（2026-08-31 ②）：同上，撤销 = 反面那条零参数能力。
        case .approxSymbolEnable:
            return spec(.approxSymbolDisable, [:])
        case .approxSymbolDisable:
            return spec(.approxSymbolEnable, [:])
        // 刷卡记账回执（2026-08-31）：同上，撤销 = 反面那条零参数能力。
        case .walletReceiptEnable:
            return spec(.walletReceiptDisable, [:])
        case .walletReceiptDisable:
            return spec(.walletReceiptEnable, [:])
        // 回顾 AI 短评（2026-09-01 B1-06）：同上，撤销 = 反面那条零参数能力。
        case .reviewRemarkEnable:
            return spec(.reviewRemarkDisable, [:])
        case .reviewRemarkDisable:
            return spec(.reviewRemarkEnable, [:])

        // —— 库族：旧值就在 plan 的 before 里，现读反而读不到（还没落库/已落库都不对）。
        case .categoryCreate:
            guard case .name(let name) = plan.argument else { return nil }
            return spec(.categoryDelete, [.categoryName: name])

        case .ruleUpsert:
            guard case .rule(let merchant, _) = plan.argument else { return nil }
            // 覆盖前那条规则的分类（`.unset` = 本来没有这条规则 → 反向是删掉它）。
            if let previous = plan.changes.first(where: { $0.field == .category })?.before,
               case .text(let oldCategory) = previous {
                return spec(.ruleUpsert, [.merchant: merchant, .category: oldCategory])
            }
            return spec(.ruleDelete, [.ruleKeyword: merchant])

        // ⭐ 规则 + 历史（W2）：`undo` 这一格只管**规则**那一半 ——
        //    历史那一半的撤销走 `bulk` 通道（逐笔凭据，`plan.historyRestore`），
        //    两半在对话页同一张撤销卡上一起做（`SmartSettingsView.undo`）。
        //    ⚠️ 反向那一条刻意是 `ruleUpsert`/`ruleDelete`（⛔ 不是 `ruleUpsertWithHistory`）：
        //    撤销一次「规则 + 历史」⛔ 不该**再**动一遍历史 —— 那一半已经由逐笔凭据
        //    精确写回去了，用能力再跑一次等于把一批账按「当前分类 ≠ 旧分类」二次改写。
        case .ruleUpsertWithHistory:
            guard case .ruleWithHistory(let merchant, _) = plan.argument else { return nil }
            if let previous = plan.changes.first(where: { $0.field == .category })?.before,
               case .text(let oldCategory) = previous {
                return spec(.ruleUpsert, [.merchant: merchant, .category: oldCategory])
            }
            return spec(.ruleDelete, [.ruleKeyword: merchant])

        case .ruleDelete:
            guard case .ruleKeyword(let keyword) = plan.argument,
                  let category = plan.changes.first(where: { $0.field == .category })?.before,
                  case .text(let name) = category else { return nil }
            return spec(.ruleUpsert, [.merchant: keyword, .category: name])

        case .recurringAdd:
            guard case .recurring(let draft) = plan.argument else { return nil }
            return spec(.recurringDelete, [.merchant: draft.merchant])

        case .recurringSetActive:
            guard case .templateActive(let merchant, let isActive) = plan.argument else { return nil }
            return spec(.recurringSetActive,
                        [.merchant: merchant, .isActive: isActive ? "false" : "true"])

        // —— 模块开关（2026-08-18 R-G）：撤销 = 反过来那一条能力，参数是同一个模块键。
        //    ⚠️ 键从 `plan.argument` 取（⛔ 别从 `changes` 反解：那一行存的是
        //    `ConfigValue.module(key)`，虽然拿得到，但 argument 才是「校验过的参数」
        //    那一份 —— 同 `categoryCreate` 那几条的取法）。
        case .moduleEnable, .moduleDisable:
            guard case .module(let key, let shown) = plan.argument else { return nil }
            return spec(shown ? .moduleDisable : .moduleEnable, [.moduleKey: key.rawValue])

        // —— 概念卡一对（2026-09-01 波 2 · B2-01）：撤销 = 反过来那一条能力，
        //    参数是同一张卡。⚠️ 取法逐字照上面模块那一支（从 `plan.argument` 取，
        //    ⛔ 不从 `changes` 反解 —— argument 才是「校验过的参数」那一份）。
        //
        // ⚠️⚠️ **这一对的撤销刻意是「不对称的」，而那是对的**：一次
        //    `conceptCardDisable`（全组关）的撤销是 `conceptCardEnable`，
        //    而后者只开**默认子集** ⇒ 组里那些不在默认子集里、原来开着的成员**回不来**。
        //    ⭐ 但用户看得见这件事：撤销**走的是同一条确认卡通道**
        //    （`SmartSettingsView.undo`：反向参数 → `preview` → 再确认一次 → `apply`），
        //    而那张卡上印着 `conceptCardWillOpen` 逐条点名开哪几件。
        //    ⛔ 别为了「撤得干净」在 `UndoSpec` 里塞一份成员名单：`UndoSpec` 是
        //    `[String: String]`，而那会长出一条**只有撤销这条路才有的写入**
        //    （本类型头上那块碑禁止的东西）。
        case .conceptCardEnable, .conceptCardDisable:
            guard case .conceptCard(let key, let shown) = plan.argument else { return nil }
            return spec(shown ? .conceptCardDisable : .conceptCardEnable,
                        [.conceptCard: key.rawValue])

        // —— 给不出撤销的那几条，理由见函数头。
        case .categoryRename, .categoryDelete, .recurringUpdate, .recurringDelete,
             .appLockEnable, .appLockDisable, .featureGuide,
             // ⭐ W2 两条 `.noUndo`（整段判据在 `CapabilityReversibility.noUndo` 上）：
             //   它们没有改动任何既有状态，产生的是一件**新东西**（一份导出文件、
             //   一笔按模板记下的账）。⛔ 别顺手给 `recurringConfirmDue` 编一个
             //   「反向能力」—— 删一笔账不在这份目录里，而那一笔的身份是
             //   `PersistentIdentifier`，结构上进不了 `UndoSpec` 那份 `[String: String]`。
             .recurringConfirmDue, .exportLedger,
             // ⭐⭐ 波 1（2026-09-01）。⚠️ 三族三条理由，⛔ 别合并成一句「都不给」：
             //
             // ① **三条读**（`settingsRead` / `capabilityIndex` / `assistantLogRead`）——
             //    它们一个字节都没写，**结构上根本进不了这份流水**
             //    （调用方在读卡那一支就 return 了，不会走到 `append`）。
             //    列在这里只为让这个 switch 保持穷举：⛔ 别加 `default`，那会把
             //    「加了新能力忘回答它撤不撤得回来」这个编译期读者一句话关掉。
             .settingsRead, .capabilityIndex, .assistantLogRead,
             // ② **`reviewSeenReset`（`.noUndo`）** —— 反向参数**构造不出来**：撤销它 =
             //    把那一期重新标成已读，而这份目录里没有任何一条能力能写一个具体的期次键
             //    （那正是本条能力自己拒绝提供的「裸写 lastSeen」）。手动入口现成：
             //    点开那条回顾读一次。整段裁定写在那条能力上。
             .reviewSeenReset,
             // ③ **`shortcutLinkReset`（`.confirmTwice`）/ `diagnosticsClear`（`.noUndo`）** ——
             //    前者覆盖掉的是用户自己粘的那串 URL（写得回去就必须接受自由 URL，
             //    而那是这条能力刻意不提供的东西）；后者清掉的是一次运行的产物
             //    （「撤销」= 再跑一次快捷指令，那是 App 里现成的手动动作）。
             .shortcutLinkReset, .diagnosticsClear,
             // ⭐⭐ 波 2（2026-09-01）。四条三组理由，⛔ 别合并成一句「都不给」：
             //
             // ① **`recurringSkipDue`（`.noUndo`）** —— 撤销它 = 把到期日拨回去，
             //    而这份目录里**没有任何一条能力能写一个具体的到期日**
             //    （`recurringUpdate` 那一格要连着金额/周期/分类一起过一次校验，
             //    拿它当撤销 = 在注册表里长出「只有撤销这条路才有的写入」）。
             //    手动入口现成：周期账页那条撤销条 / 模板表单里把日期改回去。
             .recurringSkipDue,
             // ② **`recurringConfirmDueWithAmount`（`.noUndo`）** —— 与
             //    `recurringConfirmDue` **逐字同一条**：它记的是一笔新账，
             //    而删一笔账不在这份目录里，且那一笔的身份是 `PersistentIdentifier`，
             //    结构上进不了 `UndoSpec` 那份 `[String: String]`。
             .recurringConfirmDueWithAmount,
             // ③ **`importLedger`（`.interactive`）/ `exportTaxYear`（`.noUndo`）** ——
             //    前者根本走不到这里（`apply` 抛 `.interactiveOnly`，落库由那张
             //    `fileImporter` 的回调做，回执**不进这份流水**：它合并的是 N 类数据，
             //    而 `AssistantActionRecord` 存的是 `[ConfigChange]`，形状对不上）；
             //    后者写的是一份**新文件**，没有任何既有状态被改动
             //    （逐字照 `exportLedger`）。
             .importLedger, .exportTaxYear,
             // ⭐⭐ 波 4（2026-09-02）：**`assistantUndoLast`（`.interactive`）**。
             //
             // ⚠️⚠️ 它根本**走不到这里**（`apply` 抛 `.interactiveOnly`，
             //    整段裁定在那条能力上）。而更要紧的一句：**这条能力自己一个字节都不写** ——
             //    它做的事是把**那一条记录本来就有的**撤销卡摆上屏幕，写入由用户按那颗
             //    按钮完成，走的是各自那三条既有通道。⇒ 它没有「撤销」可言
             //    （撤销一次撤销 = 再说一遍原来那句话，与批量撤销那块碑逐字同一条）。
             .assistantUndoLast,
             // ⭐⭐ 波 5（2026-09-02）：**`navigateTo`（`.noWrite`）**。
             //   它**结构上根本进不了这份流水**（调用方在 `readOnlyKeys` 那一支就
             //   return 了，不会走到 `append`）——判据与波 1 那三条读逐字同一条。
             //   ⭐ 而更要紧的一句是**裁定㉞**：导航一个字节都没写，进流水只有两种
             //   长法，两种都坏（整段论证在 `AssistantNavigation.swift` 文件头）。
             //   列在这里只为让这个 switch 保持穷举：⛔ 别加 `default`。
             .navigateTo:
            return nil

        // ⭐⭐ 波 5 · 次数卡三条（2026-09-02 · B5-05）：撤销 = **`tallyCountedSet` +
        //   卡上印过的那份 before**。三条共用这一支 —— 撤销一次 `add` 与撤销一次
        //   `remove` 都是「回到之前那份名单」，⛔ 不是「反着做一遍」：
        //   反着做在**幂等**那一格上会说谎（把一个本来就在数的分类「加上」再「去掉」，
        //   反向操作会把它从名单里摘走，而它原来在）。
        //   ⚠️ before 那一行印的是 `TallySelection.countedCategories`（此刻真在数的
        //   那几个）⇒ 撤销回得到的是**显式名单**那一档，整段代价写在
        //   `CapabilityKey.tallyCountedSet` 的「回滚档」那一节，⛔ 这里不复制第二份。
        case .tallyCountedSet, .tallyCountedAdd, .tallyCountedRemove:
            guard let before = plan.changes.first(where: { $0.field == .countedCategories })?.before,
                  case .categoryList(let names) = before else { return nil }
            // ⚠️ **空名单给不出撤销**：`tallyCountedSet` 的值域是「至少一个分类」
            //   （`existingCategorySet` 空数组当场拒），而那正是它该拒的 ——
            //   「回到一个都不数」在手动 UI 上是「把最后一个也去掉」，
            //   ⛔ 不是一句 AI 说得出的话（碑在 `CapabilityKey.tallyCountedSet`）。
            guard !names.isEmpty else { return nil }
            return spec(.tallyCountedSet, [:], lists: [.countedCategories: names])
        }
    }

    private static func spec(_ key: CapabilityKey,
                             _ fields: [CapabilityField: String],
                             lists: [CapabilityField: [String]] = [:]) -> AssistantActionRecord.UndoSpec {
        var raw: [String: String] = [:]
        for (field, value) in fields { raw[field.rawValue] = value }
        var rawLists: [String: [String]] = [:]
        for (field, value) in lists { rawLists[field.rawValue] = value }
        return AssistantActionRecord.UndoSpec(key: key.rawValue, fields: raw,
                                              lists: rawLists.isEmpty ? nil : rawLists)
    }

    /// 金额回填串。⚠️ 固定两位小数的 `%.2f`，⛔ 别用 `formatted(.number)` ——
    /// 那个跟设备地区走，德区会给出 `400,5`，而这串是要喂回
    /// `AmountFieldText.parse` 的（它认逗号，但让存储值随地区变形不是好主意）。
    static func amountToken(_ amount: Double) -> String {
        String(format: "%.2f", amount)
    }
}

/// 同一份来源文案供撤销卡和流水使用；金额、范围与恢复匹配均不在此处处理。
enum AssistantBulkRestoreText {
    static func title(action: LedgerEditAction?, count: Int, applied: Bool, lang: String) -> String {
        switch action {
        case .recategorize:
            return applied
                ? L("已把 \(count) 笔账改回原来的分类", "Moved \(AssistantActionRecord.entryCountEN(count)) back to their old categories", lang)
                : L("把 \(count) 笔账改回原来的分类", "Move \(AssistantActionRecord.entryCountEN(count)) back to their old categories", lang)
        case .setKind:
            return applied
                ? L("已把 \(count) 笔账改回原来的种类", "Changed \(AssistantActionRecord.entryCountEN(count)) back to what they were", lang)
                : L("把 \(count) 笔账改回原来的种类", "Change \(AssistantActionRecord.entryCountEN(count)) back to what they were", lang)
        case .settle:
            return applied
                ? L("已把 \(count) 笔账的结清状态改回原样", "Restored the previous settlement status of \(AssistantActionRecord.entryCountEN(count))", lang)
                : L("把 \(count) 笔账的结清状态改回原样", "Restore the previous settlement status of \(AssistantActionRecord.entryCountEN(count))", lang)
        case .setAccount:
            return applied
                ? L("已把 \(count) 笔账的归属卡改回原样", "Restored the previous card assignment of \(AssistantActionRecord.entryCountEN(count))", lang)
                : L("把 \(count) 笔账的归属卡改回原样", "Restore the previous card assignment of \(AssistantActionRecord.entryCountEN(count))", lang)
        case .setSplit:
            return applied
                ? L("已把 \(count) 笔账的「共享」改回原样", "Put Shared back the way it was on \(AssistantActionRecord.entryCountEN(count))", lang)
                : L("把 \(count) 笔账的「共享」改回原样", "Restore the previous Shared mark on \(AssistantActionRecord.entryCountEN(count))", lang)
        case .setTaxTag:
            return applied
                ? L("已把 \(count) 笔账的「报税时要用」改回原样", "Put Tax-relevant back the way it was on \(AssistantActionRecord.entryCountEN(count))", lang)
                : L("把 \(count) 笔账的「报税时要用」改回原样", "Restore the previous Tax-relevant mark on \(AssistantActionRecord.entryCountEN(count))", lang)
        case .delete, nil:
            return unavailable(lang)
        }
    }

    static func unavailable(_ lang: String) -> String {
        L("这些账已被改过或删除，没有符合原凭据的账可以还原。",
          "These entries have changed or been deleted. None still match the original restore record.", lang)
    }
}
