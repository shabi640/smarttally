//
//  LedgerExport.swift
//  finance
//
//  账本导出。
//
//  账本在 App Group 中本地保存，未启用 CloudKit；自动快照也留在本机。
//  JSON 导出提供可由用户保存到其他设备的恢复路径。
//  SharedModelContainer 打不开时虽然已能退化到内存容器（不再 fatalError），
//  但那只是「App 还能启动、还能看到错误」—— 磁盘上的数据依然可能随一次
//  失败的 schema 变更而回天乏术。这个文件是所有「动数据」改动的唯一退路，
//  必须先于它们存在。
//
//  formatVersion 2（2026-08-08）：Entry 加 createdAt（记账时刻）、快照加 templates
//  （周期账模板）。解码对 v1 旧文件保持容错（decodeIfPresent）——
//  导入端（LedgerImport + TransactionManager.importSnapshot）要能读回任何一份历史导出。
//
//  formatVersion 3（2026-08-11）：Template 加 anchorDay（周期账的日号，数据库 V3）。
//  v1/v2 旧文件里没有这一列 —— 解码时按 `day(nextDueDate)` 回填，
//  **与数据库 V2→V3 迁移的回填口径完全一致**（同 createdAt ?? date 那条）。
//
//  formatVersion 4（2026-08-17）：Entry 加 note（一笔账的备注，数据库 V4）。
//  v1/v2/v3 旧文件里没有这一列 —— `decodeIfPresent` 解出 nil，**不回填任何东西**：
//  那时候的账确实没有备注，nil 就是它的真值（与数据库 V3→V4 的 lightweight 迁移
//  同一个判据，见 `SharedModelContainer.migrateV3toV4` 那块碑）。
//  ⚠️ **旧备份必须照旧读得进来**是本仓的血泪纪律：解码侧一律 `decodeIfPresent`，
//  ⛔ 别因为「新字段」就写成 `decode` —— 那会让用户换机那天恢复不出自己的账本。
//
//  formatVersion 5（2026-08-18，轮 R-L）：Entry 一次加**六列**（数据库 V5）——
//  `entryKind` / `settledAt` / `accountName` / `project` / `quantity` / `unit`。
//  v1–v4 旧文件里没有这六列 —— `decodeIfPresent` 解出 nil，**一列都不回填**
//  （同 note 那条：那时候的账确实没有这些格子，nil 就是真值）。
//
//  formatVersion 6（2026-08-19，轮 R-R）：**Template** 加 `entryKind`（数据库 V6）——
//  ⭐ 这是 `templates` 那一段自 formatVersion 3（anchorDay）之后第一次长列，
//  也是全篇第一次**不是 Entry 在长列**。v1–v5 旧文件里没有它 —— `decodeIfPresent`
//  解出 nil，**不回填任何东西**：那时候的模板确实是普通消费档，nil 就是它的真值
//  （与数据库 V5→V6 的 lightweight 迁移同一个判据，见 `migrateV5toV6` 那块碑）。
//  ⚠️ 与 `anchorDay` 的**回填**形成对照，值得记住：`anchorDay` 是派生值（能从
//  `nextDueDate` 反推），不回填就等于没迁；`entryKind` 是**用户的一次表态**，
//  库里没有它就是「用户从没表过态」，编造一个值就是替他表态。
//
//  formatVersion 7（2026-08-19，轮 R-AA）：Entry 一次加**三列**（数据库 V7）——
//  `splitTag`（共享/分摊标）/ `taxTag`（税务标）/ `warrantyUntil`（保修到期日）。
//  v1–v6 旧文件里没有这三列 —— `decodeIfPresent` 解出 nil，**一列都不回填**
//  （同 note/entryKind 那两条：那时候的账确实不是共享的、没标过税务、没登记过保修）。
//
//  formatVersion 8（2026-09-01，方案三 P2 W2）：**Template** 加 `accountName`（数据库 V8）——
//  ⭐ `templates` 那一段第二次长列（上一次是 formatVersion 6 的 `entryKind`）。
//  v1–v7 旧文件里没有它 —— `decodeIfPresent` 解出 nil，**不回填任何东西**：
//  那时候的模板确实没有「哪张卡」这一格，nil 就是它的真值（与数据库 V7→V8 的
//  lightweight 迁移同一个判据，见 `migrateV7toV8` 那块碑）。
//  ⚠️⚠️ **⛔ 别拿商户名去回填它**（这一列长得最像派生值，所以这句必须写在这里）：
//  商户是收款方（「TfL」），卡名是用户给那张卡起的名字，两者能重合纯属巧合 ——
//  猜错一个卡名 = 凭空多出一张余额算错的卡。与 `anchorDay` 那条**能算所以必须回填**
//  正好相反，两条摆在一起才是完整的判据。
//
//  ⭐⭐ **「导出永远包含全部字段」是这一批字段的硬纪律**（omni-map §4.2）：
//  其中三列（project / quantity / unit）今天**没有任何界面**，`entryKind` 那三个模块档位
//  也要等 R-M 才有入口 —— 但它们照样每次都写进导出文件。理由一句话：
//  **导出是「你的数据」，不是「你现在看得见的数据」**。模块关掉/还没做界面时字段值仍在库里，
//  如果导出跟着可见性走，用户拿到手的备份就会在他自己都不知道的情况下缺一块，
//  而那正是 Copilot Money 头号投诉的形状。
//  ⚠️ 会红的读者：`LedgerCSVTests.everySnapshotEntryFieldIsAccountedForInCSV` ——
//  它把 `Entry` **编码出来的键集**与 CSV 列契约对拍（⛔ 不是再抄一份清单，
//  那样只会防住「忘了改测试」而防不住「忘了登记字段」，kickoff 订正⑱）。
//

//  formatVersion 9（2026-10-01）：Entry 加 splitSourceID，原样备份 AA 支出关联。
//  老文件缺失或关联值不能解成 UUID 时读 nil，不按同人同额猜配；CSV 不输出内部 UUID。
//  formatVersion 10（2026-10-02）：增加预算、目标、模块及显示偏好；导入须明确选择恢复设置。
//  v7 第三轮 S3（2026-11-12）：Entry 多两个可选键 `splitTotal` / `splitPeople`（别人付的 AA 的一共 / 几个人，
//  `Transaction` 同名两格）。**formatVersion 不动**（仍是 10）：只多了两个可选键，旧文件缺键读 nil、读不成数也读 nil；
//  导入时两格照 `OwedShareFacts.normalized` 归一（缺一格 / 坏值两格都折 nil）。**CSV 不加列**（18 列不变）。
//  旧备份照读；损坏或未来版本的设置块不阻止恢复账本。数据库仍使用 LedgerSchemaV9。
//
import Foundation
import SwiftData

/// 账本快照。字段刻意用朴素类型，不依赖 @Model，
/// 这样即使将来 schema 变了，旧的导出文件依然读得懂。
struct LedgerSnapshot: Codable {
    struct Entry: Codable {
        var id: UUID
        var amount: Double
        var currencyCode: String
        var merchant: String
        var date: Date
        var category: String
        var createdAt: Date
        var latitude: Double?
        var longitude: Double?
        var locationName: String?
        var cardName: String?
        /// 备注。formatVersion 4 起有；旧文件缺这一列时解出 nil（= 那时候没有备注）。
        var note: String?

        // MARK: V5 六列（formatVersion 5 起有；旧文件缺列时全部解出 nil，⛔ 一列都不回填）

        /// 资金流动档位（`LedgerEntryKind` 的 rawValue）。nil = 普通消费/退款。
        /// ⚠️ **不认识的串原样保留**：导入端刻意不校验值域（碑在 `importTransaction`）。
        var entryKind: String?
        /// 「这笔钱回来的时刻」。
        var settledAt: Date?
        /// 储值账户名。
        var accountName: String?
        /// 项目 / 行程容器（休眠字段）。
        var project: String?
        /// 计量读数（休眠字段）。**不是钱**。
        var quantity: Double?
        /// `quantity` 的单位（休眠字段）。
        var unit: String?

        // MARK: V7 三列（formatVersion 7 起有；旧文件缺列时全部解出 nil，⛔ 一列都不回填）

        /// 共享/分摊标。nil = 非共享。
        var splitTag: String?
        /// 税务标。nil = 与税务无关。
        var taxTag: String?
        /// 保修到期日。nil = 没登记过保修。
        var warrantyUntil: Date?
        /// 内部关联主键，仅 JSON 备份保留，CSV 保持原列契约。
        var splitSourceID: UUID? = nil
        /// 别人付的 AA 的一共 / 几个人（`Transaction.splitTotal` / `splitPeople`，S3）。仅 JSON 备份保留，CSV 不加列。
        var splitTotal: Double? = nil
        var splitPeople: Int? = nil

        /// ⚠️⚠️ **这是三处手写平行清单的第一处**（另两处：`LedgerExport.snapshot()` 的映射、
        /// `LedgerExport.writeCSVFile` 的 `LedgerCSV.Row` 映射）。加一列必须**三处齐动**，
        /// 漏掉任何一处的表现都是「导出的文件静默少一列」而不是编译错误。
        /// ⭐ 挡它的读者是 `LedgerCSVTests` 里那条**按编码键集对拍**的测试（见文件头）。
        enum CodingKeys: String, CodingKey {
            case id, amount, currencyCode, merchant, date, category, createdAt,
                 latitude, longitude, locationName, cardName, note,
                 entryKind, settledAt, accountName, project, quantity, unit,
                 splitTag, taxTag, warrantyUntil, splitSourceID, splitTotal, splitPeople
        }
    }

    struct Rule: Codable {
        var merchantKeyword: String
        var category: String
    }

    /// 周期账模板的快照（字段口径见 RecurringTemplate.swift）。
    struct Template: Codable {
        var id: UUID
        var merchant: String
        var amount: Double
        var currency: String
        var categoryName: String?
        var period: String
        var nextDueDate: Date
        var isActive: Bool
        /// 周期账的日号（1...31），0 = 无锚日。formatVersion 3 起有；
        /// 旧文件缺这一列时由 `init(from:)` 按 `day(nextDueDate)` 回填。
        var anchorDay: Int = 0
        /// 到期入账那一笔的资金流动档位（`LedgerEntryKind` 的 rawValue）。nil = 普通消费。
        /// formatVersion 6 起有；旧文件缺这一列时解出 nil，**⛔ 什么都不回填**。
        /// ⚠️ **不认识的串原样保留**（导入端刻意不校验值域，碑在 `importSnapshot` 那一格）。
        var entryKind: String?
        /// 到期入账那一笔属于哪张储值卡（`Transaction.accountName` 同一种自由文本）。
        /// nil = 不属于任何卡。formatVersion 8 起有；旧文件缺这一列时解出 nil，
        /// **⛔ 什么都不回填**（尤其⛔ 别拿商户名猜，理由在文件头 formatVersion 8 那段）。
        /// ⚠️ **不认识的组合原样保留**（例如「有卡名但档位是存入」）——
        /// 导入端刻意不校验，碑在 `importSnapshot` 那一格。
        var accountName: String?

        /// ⚠️ 加一列要**三处齐动**（本清单 + 下面那个手写 `init(from:)` + `LedgerExport.snapshot()`
        /// 的 templates 映射）—— 模板不进 CSV（CSV 只有交易），所以比 `Entry` 那三处少一处 CSV、
        /// 却同样有手写解码这一处。
        /// ⚠️⚠️ **`Template` 的编码走合成、解码走手写**，与 `Entry` 是同一个形状 ——
        /// R-AA 在 `Entry` 身上翻过车（漏加一行的表现是「导出有、导回来没了」），
        /// 本列的读者是 `LedgerImportTests` 的模板往返那一条。
        enum CodingKeys: String, CodingKey {
            case id, merchant, amount, currency, categoryName, period,
                 nextDueDate, isActive, anchorDay, entryKind, accountName
        }
    }

    var formatVersion: Int = 10
    var exportedAt: Date
    var transactions: [Entry]
    var categories: [String]
    var rules: [Rule]
    var templates: [Template]
    var settings: LedgerBackupSettings? = nil

    enum CodingKeys: String, CodingKey {
        case formatVersion, exportedAt, transactions, categories, rules, templates, settings
    }
}

// 解码放在 extension 里：类型体内不写 init，保住合成的逐字段 init 给 snapshot() 用；
// encode(to:) 仍由编译器合成。
extension LedgerSnapshot {
    /// 容错解码：v1 旧文件没有 templates —— 给空数组，别让整份备份读不回来。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decodeIfPresent(Int.self, forKey: .formatVersion) ?? 1
        exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        transactions = try container.decodeIfPresent([Entry].self, forKey: .transactions) ?? []
        categories = try container.decodeIfPresent([String].self, forKey: .categories) ?? []
        rules = try container.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        templates = try container.decodeIfPresent([Template].self, forKey: .templates) ?? []
        // A malformed or future settings block must not prevent recovering the ledger.
        settings = try? container.decodeIfPresent(LedgerBackupSettings.self, forKey: .settings)
        if settings?.isValid == false { settings = nil }
    }
}

extension LedgerSnapshot.Template {
    /// 容错解码：v1/v2 旧文件没有 anchorDay —— 按 `day(nextDueDate)` 回填，
    /// 与数据库 V2→V3 迁移的 didMigrate **完全同一口径**。
    /// 回填成 0（无锚日）也能编译，但那等于把一份从旧版本恢复出来的模板
    /// 重新扔回「撞一次短月就永久掉一级」的老路上。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        merchant = try container.decode(String.self, forKey: .merchant)
        amount = try container.decode(Double.self, forKey: .amount)
        currency = try container.decode(String.self, forKey: .currency)
        categoryName = try container.decodeIfPresent(String.self, forKey: .categoryName)
        period = try container.decode(String.self, forKey: .period)
        nextDueDate = try container.decode(Date.self, forKey: .nextDueDate)
        isActive = try container.decode(Bool.self, forKey: .isActive)
        anchorDay = try container.decodeIfPresent(Int.self, forKey: .anchorDay)
            ?? Calendar.current.component(.day, from: nextDueDate)
        // v1–v5 旧文件没有 entryKind —— 同 `note` 与 V5 那六列的判据：
        // **空值就是那时候的真值**，⛔ 一个字都不回填。
        // ⭐ nil 尤其安全：`LedgerEntryKind.counts(nil) == true`（计入合计）恰好就是
        // 那些文件被导出时每一条模板到期入账的行为，往返零漂移。
        entryKind = try container.decodeIfPresent(String.self, forKey: .entryKind)
        // v1–v7 旧文件没有 accountName —— 同一条判据：**空值就是那时候的真值**。
        // ⭐ nil 同样安全：它落到 `logDueTemplate` 那一笔上就是「不属于任何卡」，
        //   与那些文件被导出时每一次到期确认的行为**逐位相同**，往返零漂移。
        accountName = try container.decodeIfPresent(String.self, forKey: .accountName)
    }
}

extension LedgerSnapshot.Entry {
    /// 容错解码：v1 旧文件没有 createdAt —— 回填为交易日期，
    /// 与数据库 V1→V2 迁移的回填口径**完全一致**（别让导入出来的账
    /// 带着导入时刻的 createdAt 去误撞幂等守卫）。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        amount = try container.decode(Double.self, forKey: .amount)
        currencyCode = try container.decode(String.self, forKey: .currencyCode)
        merchant = try container.decode(String.self, forKey: .merchant)
        date = try container.decode(Date.self, forKey: .date)
        category = try container.decode(String.self, forKey: .category)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? date
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
        locationName = try container.decodeIfPresent(String.self, forKey: .locationName)
        cardName = try container.decodeIfPresent(String.self, forKey: .cardName)
        // v1/v2/v3 旧文件没有 note —— nil 就是那时候的真值，**什么都不回填**。
        note = try container.decodeIfPresent(String.self, forKey: .note)
        // v1–v4 旧文件没有下面这六列 —— 同一条判据：**空值就是那时候的真值**。
        // ⭐ `entryKind` 的 nil 尤其安全：`LedgerEntryKind.counts(nil) == true`
        //（计入合计）恰好就是那些文件被导出时每一笔账的行为，往返零漂移。
        entryKind = try container.decodeIfPresent(String.self, forKey: .entryKind)
        settledAt = try container.decodeIfPresent(Date.self, forKey: .settledAt)
        accountName = try container.decodeIfPresent(String.self, forKey: .accountName)
        project = try container.decodeIfPresent(String.self, forKey: .project)
        quantity = try container.decodeIfPresent(Double.self, forKey: .quantity)
        unit = try container.decodeIfPresent(String.self, forKey: .unit)
        // v1–v6 旧文件没有 V7 这三列 —— 同一条判据，nil 就是那时候的真值。
        // ⚠️ 这个手写解码器是「三处平行清单」之外的**第四处**（R-AA 在它身上翻过车：
        // Entry 编码走合成、解码走这里 —— 漏加一行的表现是「导出有、导回来没了」，
        // 恰好被 `SplitTaxWarrantyTests` 的往返测试当场打红）。
        splitTag = try container.decodeIfPresent(String.self, forKey: .splitTag)
        taxTag = try container.decodeIfPresent(String.self, forKey: .taxTag)
        warrantyUntil = try container.decodeIfPresent(Date.self, forKey: .warrantyUntil)
        splitSourceID = try? container.decodeIfPresent(UUID.self, forKey: .splitSourceID)
        // S3 两格：旧文件没有这两个键 = nil；类型不对（读不成数）也当 nil，不让一格坏值拒掉整份备份。
        splitTotal = (try? container.decodeIfPresent(Double.self, forKey: .splitTotal)) ?? nil
        splitPeople = (try? container.decodeIfPresent(Int.self, forKey: .splitPeople)) ?? nil
    }
}

/// 导出的两种格式。**一个动作、一个参数**（⛔ 不是两个功能）——
/// 判据逐字来自设置页那颗按钮的裁定：「『导出』在用户脑子里是一个动作，格式是这个动作的
/// 一个参数」（`SettingsView.dataSection`）。AI 那条路照抄同一条裁定，于是它也只有
/// **一条**能力 `exportLedger` 带一格参数，⛔ 不是 `exportJSON` / `exportCSV` 两条。
///
/// ⚠️ **声明顺序即建议顺序，⛔ 别排序**：JSON 是**能导回来**的那一份（`导入备份` 只吃它），
/// CSV 是给 Numbers/Excel 的单向表格 —— 设置页那张 `confirmationDialog` 就是这个顺序。
/// ⭐ 这个顺序在 AI 那条路上还多一层作用：P2 实测「没有有效信号时模型按 anyOf 的位置选」，
/// 于是一句不点名格式的「备份一下」会落到 **json** 上，正是这一格该有的默认。
///
/// ⚠️ 2026-08-19 W2 之前它是 `SettingsView` 里的一个 private 嵌套枚举 ——
/// 搬出来是因为 AI 那条路要引用同一份定义（⛔ 两处各写一遍 = 两份会各自漂的格式清单）。
/// ⚠️ `Codable` 是给 `ConfigValue.exportFormat` 的（操作流水存的是**原始值**不是渲染串 ——
/// 那块碑在 `ConfigValue` 上）。rawValue 是 String，合成实现即可。
enum LedgerExportFormat: String, CaseIterable, Sendable, Codable {
    /// 完整备份：交易 + 分类 + 规则 + 周期账模板，`导入备份` 能原样读回来。
    case json
    /// 表格：只有交易表，给 Numbers/Excel。单向，不做 CSV 导入。
    case csv
}

enum LedgerExport {

    /// 按格式写文件。**两条既有写入路径的唯一分派点** ——
    /// 设置页那颗按钮与 AI 那条能力都走它，⛔ 别在调用点各写一次 switch。
    static func writeFile(_ format: LedgerExportFormat, context: ModelContext) throws -> URL {
        switch format {
        case .json: return try writeFile(context: context)
        case .csv:  return try writeCSVFile(context: context)
        }
    }

    /// 从数据库读出完整快照。
    ///
    /// 刻意**不**标 @MainActor：隔离跟随传入的 context（谁持有 context 谁来调），
    /// 与 TransactionManager 的姿势一致 —— 手动导出在视图层用它的 context 调；
    /// 2026-11-24 起自动备份（LedgerAutoBackup）不再调它：自动备份改写 v7 的备份格式（`ExportEngine.makeBackup`）。
    /// 现在 `finance/` 里调它的只剩本文件里 1.0 的几个导出函数（`writeFile` / `writeCSVFile` / `writeTaxCSVFile`，
    /// 2026-11-24 grep：这三个在本文件之外没有调用方，v7 的导出走 `ExportEngine`）；测试还在用它造 1.0 格式的文件。
    static func snapshot(context: ModelContext, defaults: UserDefaults = .standard) throws -> LedgerSnapshot {
        let txs = try context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        )
        let cats = try context.fetch(
            FetchDescriptor<TransactionCategory>(sortBy: [SortDescriptor(\.name)])
        )
        let rules = try context.fetch(
            FetchDescriptor<CategoryRule>(sortBy: [SortDescriptor(\.merchantKeyword)])
        )
        let templates = try context.fetch(
            FetchDescriptor<RecurringTemplate>(sortBy: [SortDescriptor(\.nextDueDate)])
        )

        return LedgerSnapshot(
            exportedAt: Date(),
            transactions: txs.map {
                .init(id: $0.id,
                      amount: $0.amount,
                      currencyCode: $0.currencyCode,
                      merchant: $0.merchant,
                      date: $0.date,
                      category: $0.category,
                      createdAt: $0.createdAt,
                      latitude: $0.latitude,
                      longitude: $0.longitude,
                      locationName: $0.locationName,
                      cardName: $0.cardName,
                      note: $0.note,
                      // ⚠️ **平行清单第二处**（见 `Entry.CodingKeys` 上那块碑）。
                      // ⭐ 这六格**永远都写**，不看模块开没开、也不看有没有界面读它 ——
                      //「导出永远包含全部字段」（文件头 formatVersion 5 那一段）。
                      entryKind: $0.entryKind,
                      settledAt: $0.settledAt,
                      accountName: $0.accountName,
                      project: $0.project,
                      quantity: $0.quantity,
                      unit: $0.unit,
                      splitTag: $0.splitTag,
                      taxTag: $0.taxTag,
                      warrantyUntil: $0.warrantyUntil, splitSourceID: $0.splitSourceID,
                      splitTotal: $0.splitTotal, splitPeople: $0.splitPeople)
            },
            categories: cats.map(\.name),
            rules: rules.map { .init(merchantKeyword: $0.merchantKeyword, category: $0.category) },
            templates: templates.map {
                .init(id: $0.id,
                      merchant: $0.merchant,
                      amount: $0.amount,
                      currency: $0.currency,
                      categoryName: $0.categoryName,
                      period: $0.period,
                      nextDueDate: $0.nextDueDate,
                      isActive: $0.isActive,
                      anchorDay: $0.anchorDay,
                      // ⚠️ 模板那份**平行清单的第三处**（另两处是 `Template.CodingKeys`
                      // 与它那个手写 `init(from:)`）。
                      // ⭐ 这两格**永远都写**，不看两个模块开没开 ——
                      //「导出永远包含全部字段」（文件头 formatVersion 5/6/8 那三段）。
                      entryKind: $0.entryKind,
                      accountName: $0.accountName)
            },
            settings: LedgerBackupSettings.capture(defaults)
        )
    }

    /// 手动导出与自动快照共用的编码器 —— 两条路径写出的文件必须长得一模一样，
    /// 导入端（LedgerImport.decode 的 .iso8601 解码策略）才能对得上。
    ///
    /// **不带 `.prettyPrinted`**（2026-08 的 20k 实测轮去掉的）：缩进只服务肉眼，
    /// 却让 2 万行账本的编码时间与文件体积都翻倍 —— 而这份 JSON 每次写库都要编一遍。
    /// ⚠️ `.sortedKeys` 与 `.iso8601` **必须保留**：同一份快照编两次要逐字节相同
    /// （文件 diff 依赖确定性），导入端的日期解码策略也钉在 iso8601 上。
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    /// 写成一个临时文件，返回可供 ShareLink 使用的 URL。
    static func writeFile(context: ModelContext) throws -> URL {
        let snap = try snapshot(context: context)
        let data = try makeEncoder().encode(snap)

        // 文件名带日期，方便在「文件」App 里分辨多次导出（现代 FormatStyle 写法）。
        let stamp = snap.exportedAt.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let name = "SmartTally-\(stamp).json"

        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    /// ⭐⭐ **一笔账算哪一个税年 —— 全 App 唯一一处判据**（⛔ 别在别处再写一次
    /// `calendar.component(.year, …)`）。今天它的读者有两个：这个文件里那份
    /// 税务 CSV（`writeTaxCSVFile`）与整理页的年份切分（`TaxTagged.years`）。
    /// 两者必须给出同一个答案 —— 页面上那份合计与它自己导出的那份文件否则会是两个数（宪章⑨）。
    ///
    /// **裁定：税年 = 自然年**（1 月 1 日–12 月 31 日，按**交易日期**归年）。
    /// · ⛔ **不写死英国口径**（英国个人税年是 4 月 6 日–次年 4 月 5 日）：本 App 面向多区，
    ///   把某一国的税年做成默认，等于让其余每个地区的用户读到一个错的年度合计。
    ///   自然年是这里唯一**中性**的默认。
    /// · ⛔ **不发明「税年起始日」旋钮**（R-AC v1 裁定，2026-08-31 复核维持）：
    ///   今天没有任何一位用户提过它；真要做，那是一个设置键 + 一条 AI 能力 + 一份存量迁移，
    ///   属独立投资 —— ⛔ 不在做整理页这一批里顺手发明。要翻案就从这块碑开始。
    static func taxYear(of date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.year, from: date)
    }

    /// 库里**有没有**打过税务标的行。⚠️ 纯读；判据只有一条：`taxTag != nil`。
    ///
    /// 唯一的读者是设置页数据段那一行「税务标记」的**显隐**（有标记才出现 ——
    /// 入口出现即有内容，整段裁定写在 `TaxTaggedView` 文件头）。
    /// ⭐ 原来这里是 `taxYears(context:)`（返回年份表，给设置页那个导出菜单用）：
    /// 2026-08-31 导出降级成整理页 toolbar 上一颗按钮之后，设置页只需要一个布尔，
    /// 而**年份表由那一页自己从 `@Query` 现算**（`TaxTagged.years`，跟着标记实时变）——
    /// ⛔ 别把年份表加回这里：那会让「有哪些年」重新有两个出处。
    static func hasTaxTaggedRows(context: ModelContext) -> Bool {
        var descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.taxTag != nil })
        // 只问「有没有」——取一行就够，⛔ 别为一个布尔把整批标记行捞回内存。
        descriptor.fetchLimit = 1
        return ((try? context.fetch(descriptor)) ?? []).isEmpty == false
    }

    /// 税务导出（V7 / R-AC）：**只含打了税务标的行**，列契约与全量 CSV 同一份（18 列，
    /// ⛔ 不为它发明变体 —— 同一本账导两次必须得到同样形状的文件，那条老裁定的推论）。
    /// 文件名 `SmartTally-Tax-<年>.csv`。
    /// ⚠️ 文案纪律（`Transaction.taxTag` 的碑）：这是**数据行**导出 ——
    /// ⛔ 任何 UI 都不许称它为「凭证」（票据原件不存在，§0.20-3 的前提没被翻案）。
    /// ⚠️ 归年走上面那条 `taxYear(of:)`（全 App 唯一一处），⛔ 别在这里就地写
    /// `calendar.component(.year, …)` —— 屏幕上那一页按同一个函数切年，两处一漂
    /// 就是「导出来的行和屏幕上看到的不是同一批」。
    ///
    /// ⚠️⚠️ **筛行判据整条转调 `TaxTagged.belongsToTaxYear`**（2026-09-02 收账批）。
    /// 在这之前这里是**就地重写**的一段 `filter { taxTag != nil && taxYear(of:) == year }`：
    /// 谓词与屏幕那一页逐字相同、答案也相同，但 `CapabilityRegistry.exportTaxYear`
    /// 的确认卡上那句「笔数与那份文件同源」是**注释在说、代码没做** —— 任何一次对
    /// 那条判据的改动（比如将来排除某一档 `entryKind`）都只会改到卡上那个数，
    /// 而文件照旧，落成「卡上说 12 行、文件里 9 行」。
    /// ⚠️ ⛔ 不能直接转调 `TaxTagged.rows(_:year:)`：那一支收的是 `[Transaction]`，
    /// 而这里手上是 `[LedgerSnapshot.Entry]`（两种行型）—— 判据因此下沉成两格入参。
    /// ⭐ 行序不变：`snapshot` 本来就按日期倒序取。
    static func writeTaxCSVFile(year: Int, context: ModelContext,
                                calendar: Calendar = .current) throws -> URL {
        let snap = try snapshot(context: context)
        let rows = snap.transactions
            .filter { TaxTagged.belongsToTaxYear(taxTag: $0.taxTag, date: $0.date,
                                                 year: year, calendar: calendar) }
            .map {
                LedgerCSV.Row(date: $0.date, merchant: $0.merchant, amount: $0.amount,
                              currencyCode: $0.currencyCode, category: $0.category,
                              cardName: $0.cardName, locationName: $0.locationName,
                              createdAt: $0.createdAt, note: $0.note,
                              entryKind: $0.entryKind, settledAt: $0.settledAt,
                              accountName: $0.accountName, project: $0.project,
                              quantity: $0.quantity, unit: $0.unit,
                              splitTag: $0.splitTag, taxTag: $0.taxTag,
                              warrantyUntil: $0.warrantyUntil)
            }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SmartTally-Tax-\(year).csv")
        try LedgerCSV.makeData(rows: rows).write(to: url, options: .atomic)
        return url
    }

    /// 写一份**表格（CSV）**，返回可供 ShareLink 使用的 URL。
    ///
    /// ⭐ 数据源刻意是**同一个 `snapshot(context:)`**，不是另开一次 fetch：
    /// 两条导出路径于是逐笔同集合、同顺序（按 `date` 倒序，与账单页一致）。
    /// 自己再写一遍 FetchDescriptor 就等于开了第二份口径，早晚漂
    /// （宪章⑨：同一数据两处显示必须同口径）。
    ///
    /// 代价（已知并接受）：CSV 只用得上 `snapshot.transactions`，
    /// 分类/规则/模板白取了一次 —— 手动导出是低频动作，换「一份口径」值。
    ///
    /// ⛔ 不出折算列、不做 CSV 导入，理由都写在 `LedgerCSV.swift` 的文件头。
    ///
    /// ⚠️ 这段注释 2026-08-31 之前**挂错了地方**（它长在 `taxYears` 头上，
    /// 隔着两个函数遥指这里）—— 顺手归位，⛔ 别再把它挪走。
    static func writeCSVFile(context: ModelContext) throws -> URL {
        let snap = try snapshot(context: context)
        let rows = snap.transactions.map {
            LedgerCSV.Row(date: $0.date,
                          merchant: $0.merchant,
                          amount: $0.amount,
                          currencyCode: $0.currencyCode,
                          category: $0.category,
                          cardName: $0.cardName,
                          locationName: $0.locationName,
                          createdAt: $0.createdAt,
                          note: $0.note,
                          // ⚠️ **平行清单第三处**（见 `Entry.CodingKeys` 上那块碑）。
                          // ⛔ `id` / `latitude` / `longitude` 刻意不进 CSV（理由与豁免
                          // 登记在 `LedgerCSVTests` 那条按键集对拍的测试里），其余每一列都要在。
                          entryKind: $0.entryKind,
                          settledAt: $0.settledAt,
                          accountName: $0.accountName,
                          project: $0.project,
                          quantity: $0.quantity,
                          unit: $0.unit,
                          splitTag: $0.splitTag,
                          taxTag: $0.taxTag,
                          warrantyUntil: $0.warrantyUntil)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(LedgerCSV.fileName(exportedAt: snap.exportedAt))
        try LedgerCSV.makeData(rows: rows).write(to: url, options: .atomic)
        return url
    }
}

/// 自动快照（§0.8 ④ 的后一半）：每次数据变动后，把完整账本覆盖写到
/// `Documents/SmartTally-LatestBackup.json` —— 灾难前的最后一份永远存在。
///
/// ⭐ **2026-11-24 起写的是 v7 的备份格式**（`ExportEngine.makeBackup` + `ExportEngine.encoder()`，13 张表全量 + 一小段设置，
/// 与「导出 · JSON 备份」同一份、`ExportEngine.decodeBackup` 认得）。在这之前写的是 1.0 的 `LedgerSnapshot`（formatVersion 10，
/// 只有小票 / 店名 / 规则 / 固定账单 / 四项设置），而 v7 的导入只认 `format == "smart-tally-v7"`，会把它当成「不是 Smart Tally 的备份」——
/// 也就是说用户账本坏了想从这份自动备份恢复，在 v7 里是恢复不进去的。依据：POST-1.0 4.1、RULINGS H5-137 第 56 小点、H5-150、题 107
/// （领班按建议先做，等所有者答；所有者没答之前这是领班的建议、不是他的裁定）。读它的是 `LedgerRestore`（找得到才算数：旧格式 / 坏的一律当没有）。
/// ⚠️ 升级设备上 1.0 格式的旧文件会在第一次写（含退后台那一次）被换成 v7 格式；v7 的库是全新的、不带 1.0 数据（用户决策 #4），旧文件里的内容 v7 本来就读不回去。
/// 写入点：1.0 留下的那些 `write` 调用 + `financeApp` 在 scenePhase 变 `.background` 时调的一次
/// （`finance/V7/` 下只有 `TransactionManager+Keeper.swift` 一处自己调它，v7 的回执 / 规则 / 贴纸写入路径不调，靠退后台那一次兜住）。
///
/// 为什么写在 Documents：配合 Info.plist 的 `UIFileSharingEnabled` +
/// `LSSupportsOpeningDocumentsInPlace`，用户在「文件」App 里能直接摸到这份备份，
/// 它也随 iCloud 整机备份走。删 App 会连它一起删 —— 所以手动「导出账本」
/// （分享到别处）依然保留，两者是互补不是替代。
///
/// **写盘是异步的（串行后台队列 + latest-wins 合并，2026-08 起）。**
/// 这里原来有一段「为什么不做防抖」的论证，前提是「几百行 → 几十 KB → 毫秒级」——
/// 三个数在 2 万行账本上全破（snapshot 395ms + encode 82ms + 写 5.7MB，
/// 实测 ≈0.5s/次，占「保存一笔」总代价的 96%，数据见 当时的命令行探针，已不在仓内；
/// ⚠️ 这几个数量的是 1.0 的快照，2026-11-24 换成 v7 的 13 张表之后没有重量）：
/// 同步写等于每记一笔都在主线程付一次整本账的序列化。现在：
/// · `write(context:)` 只「标脏 + 调度」，微秒级返回；
/// · 串行队列取到任务时在**后台 context**（同一个容器新开的 `ModelContext`）
///   重新 snapshot **此刻**的最新状态写一份 —— 高频连写只落最后一份（latest-wins），
///   永远不会拿旧快照覆盖新快照（队列串行 + 每次现取现编）；
/// · 1.0 的 `financeApp` 在 App 离开前台时调 `flush()` 同步等在途写完成（配 `beginBackgroundTask`）；
///   ⚠️ v7 的 `financeApp` 重写后没有这一步（2026-11-24 grep：`finance/` 里没有 `flush()` 的调用方，只有测试在调）。
///   现在退后台那一次是 `write`、不 `flush`、不挂 `beginBackgroundTask`：写盘在后台队列上、原子替换（`.atomic`），
///   进程挂起 / 被杀时没写完，旧文件原样留着、不会写出半截 —— 只是备份不够新。后台那几秒里一份 v7 备份要多久写完没在真机上量过。
///
/// **丢失窗口的语义**（这是设计，不是漏）：备份从「与写库同步」变成「写库后至队列
/// 空闲时」，在途窗口通常亚秒级。可能让**备份**落后最后一两笔的：进程在窗口里被硬杀（崩溃/强杀），
/// 或退后台那一次没来得及写完就被挂起 —— 账本本身在 SwiftData 里已经落盘，丢的只是备份的新鲜度，
/// 下一次任何写库或退后台立刻补齐。拿这一条换掉「每笔保存卡半秒起」，值。
enum LedgerAutoBackup {

    /// ⚠️ **2026-08-22 品牌改名（PayLog → Smart Tally）改的这一格**，用户拍板：
    /// **⛔ 不做旧文件名兼容** —— 这里不许有「读不到就回落读 `PayLog-LatestBackup.json`」
    /// 的分支，也不许有一次性搬运的迁移代码。
    ///
    /// **代价如实记在这里**：升级前那台设备的 `Documents/PayLog-LatestBackup.json`
    /// 从此是**孤儿文件** —— 它不会丢、不会被删（App 一个字节都不再碰它），
    /// 但也**永远停在改名那一刻的账本**上；新备份写的是本行这个新名字。
    /// 用户想拿回那份旧数据，只有一条路：「文件」App 里手动选中那一份，
    /// 走设置页的「导入账本」（导入按 UUID 幂等合并，重导无副作用）。
    ///
    /// **代价还有一幕（2026-08-24 补记，上面那段漏了它）**：降级页
    /// （`ContentView.degradedContent`）会**指名**这个文件，而它在两种情况下并不存在 ——
    /// ① 从旧版升级上来、第一次成功落库之前数据库就打不开（降级态**永不补写**备份，
    /// 见下面 `write(context:)` 第一条守卫），盘上躺着的是旧名那份；
    /// ② 全新安装首启即降级，盘上一份备份都没有。两种情况下那句话都在灾难现场
    /// **指向空处**，第一种还更糟：能救命的那份就在旁边，用户却被指去找另一个名字。
    /// ⇒ 指路牌因此改成三态（`hint(dirListing:currentName:)`），⛔ 不是靠在文案里
    /// 二选一硬写旧品牌名（那会把 PayLog 请回用户可见文案，正撞下面那条立碑理由）。
    ///
    /// **为什么名字非改不可**（不是为了整齐）：设置页那句 footer 一句话里同时说了
    /// 目录和文件名 —— 目录那半截「文件 → 我的 iPhone → Smart Tally」是**手写死的文案**
    /// （⚠️ 不是插值：真实目录名由 `CFBundleDisplayName` 决定，文案得跟着人工改，
    /// 两者今天都已是 Smart Tally），文件名那半截是 `\(LedgerAutoBackup.fileName)` 插值。
    /// 文件名若留着 PayLog，**同一句话里就会蹦出两个 App 名**。
    /// ⚠️ 同理，UI 里提到这个文件一律**插值**、⛔ 别手抄第二遍字面量。
    static let fileName = "SmartTally-LatestBackup.json"

    /// 备份文件名的**品牌无关后半截**。三态指路牌只认它，⛔ 不认牌子 ——
    /// 于是下次再改前半截的品牌名，降级页照样找得到盘上那份旧文件，不必回来改判据，
    /// 也不必在用户可见文案里出现任何一个旧品牌名。
    /// ⚠️ 与上面 `fileName` 的后半截逐字同形；真要改这个后缀本身时两处一起改。
    static let latestBackupSuffix = "-LatestBackup.json"

    /// 降级页那句备份指路牌该怎么说。
    enum BackupHint: Equatable {
        /// 盘上有当前这个名字的备份 —— 常态，说今天那句原话。
        case named(String)
        /// 当前名字不在，但盘上有**恰好一份**别的 `*-LatestBackup.json`（升级前留下的孤儿）。
        case foundUnderOtherName(String)
        /// 一份都找不到（或找到不止一份，认不准指哪个）—— ⛔ 一个字都不许断言备份存在。
        case none
    }

    /// 纯函数：给一份目录清单，判定指路牌指哪个文件。⛔ 不碰磁盘，测试直接喂数组。
    ///
    /// 判据顺序（三选一，互斥）：
    /// ① 清单里有 `currentName` → `.named`；
    /// ② 否则清单里**恰好一个**以 `latestBackupSuffix` 结尾的文件 → `.foundUnderOtherName`；
    /// ③ 其余（零个，或两个以上认不准）→ `.none`。
    ///
    /// ⚠️「恰好一个」不是洁癖：两份以上时任何一份都可能是别的来源，指错比不指更坏。
    static func hint(dirListing: [String], currentName: String = fileName) -> BackupHint {
        if dirListing.contains(currentName) { return .named(currentName) }
        let orphans = dirListing.filter { $0.hasSuffix(latestBackupSuffix) }
        return orphans.count == 1 ? .foundUnderOtherName(orphans[0]) : .none
    }

    /// 真去备份目录列一次名字，再交给上面那个纯函数。**这是一次同步磁盘 IO** ——
    /// ⛔ 别在 SwiftUI 的 `body` 里调（每次重绘都会再跑一趟），在 `.task` 里算一次落 @State。
    /// 目录读不到（理论上不会）时返回 `.none`：说「去看看」总好过指一个不存在的名字。
    static func currentHint() -> BackupHint {
        guard let dir = targetDirectory(),
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path)
        else { return .none }
        return hint(dirListing: names)
    }

    // MARK: 串行后台队列 + latest-wins

    /// 所有备份写盘都排在这条串行队列上 —— 同一时刻至多一个在途写，
    /// 文件天然免并发写。`.utility`：备份晚几百毫秒无感，别抢主线程/渲染的 CPU。
    private static let queue = DispatchQueue(label: "personal.finance.LedgerAutoBackup",
                                             qos: .utility)

    /// 保护下面两个可变状态（write 可能从主线程/intent 线程/队列线程并发进来）。
    private static let stateLock = NSLock()
    /// true = 队列里已经有一个**还没开跑**的快照任务。此时新的 write 不再入队 ——
    /// 那个在途任务开跑时会重新 snapshot，天然带上此刻之前所有已落库的变动。
    private static var isScheduled = false
    /// 真正执行过的后台备份次数。只给测试当观察口（latest-wins 是否真的合并了）；
    /// 读取时机 = `flush()` 返回之后（队列排空即内存同步点）。
    private(set) static var performedBackupCount = 0

    /// 把当前账本覆盖写成最新备份（标脏 + 调度，立即返回）。**写失败静默** ——
    /// 备份是保险丝，磁盘满/沙盒异常时不该反过来打断记账本身。
    ///
    /// ⚠️ 调用方约定不变：先 `context.save()` 再来 —— 后台任务从 store 现取，
    /// 没落库的变动它看不见。2026-10-01 实数：28 个调用点，TransactionManager 23，
    /// IOUSettleLedger 1、SingleEntryEdit 1、BulkLedgerEdit 2、ExpenseClaimLedger 1。
    /// 重数只匹配非注释行里的调用，并排除本文件；改写入族时同步核实。
    /// （2026-11-24 起另有 `financeApp` 在 scenePhase 变 `.background` 时调一次，上面的数没把它算进去。）
    static func write(context: ModelContext) {
        // 降级（内存容器）时绝不写：那份数据不是真账本，
        // 拿它覆盖掉磁盘上最后一份好备份，正是这个功能要防的那种灾难。
        // （判据与 `SharedModelContainer.shared.isDegraded` 相同：`LedgerStoreHealth.isDegraded` 在生产里就是读它；
        //  多出来的 `forcedDegraded` 是 task-local，只有单测会设，给「降级不写」留一个能测的口子。）
        guard !LedgerStoreHealth.isDegraded else { return }
        // 单测进程里也不写：测试用的是内存容器里的假数据，
        // 不能覆盖宿主 App（可能带着真账本）Documents 里的真备份。
        // 唯一例外：测试显式设了 `testTargetDirectory` —— 那时写的是测试自己的
        // 临时目录，真 Documents 依旧一个字节摸不到。
        if isRunningTests, testTargetDirectory == nil { return }
        // Widget 快照走同一个「数据变动」收口（含上面两条守卫：降级/测试进程都不写）。
        // TransactionManager 的全部写入点都调本函数，一行覆盖全域；
        // 规则/模板类变动多刷一次快照是幂等无害的。
        // ⚠️ 保持在**同步**路径上不动（轮 6 验收依赖「记完即刷新」）。
        // ⚠️⚠️ **它已经不是当年那句「月窗 fetch + 两个 count，<5ms」了** —— 那句话从 R-S
        //   （模块两格）起就在替一个越长越重的调用背书，2026-09-02 按月档落地后差一个量级。
        //   今天一趟 `refresh` 的真实成本，逐条对着 `WidgetSnapshotWriter.refresh` 数：
        //   ① 当期月窗 fetch（`periodAmounts`）—— 行材料化；
        //   ② 整表 `fetchCount`（`counts` 的 ledger 格）—— 零行材料化；
        //   ③ **两趟全时段** fetch（`moduleFields` 的存入行 / 垫付行）—— 行材料化，
        //      且**模块开关关着时照样跑**（那边的碑写着这是刻意的，为了让闸测得到）；
        //   ④ 右列柱子，**按月档是默认档**（`WidgetBarGranularity.defaultGranularity`）：
        //      一趟 12 个自然月窗的 `fetchCount`（异币种存在性，零行材料化）；数到 0 就
        //      接 `TransactionManager.monthlyNetTotals` 把**近 12 个月该币种的全部行**
        //      读回内存求和（SwiftData 没有聚合查询，那边的碑写着「躲不掉行」）；
        //      数到非 0 则改为再来一趟本币 `fetchCount` 判理由（两趟 count、零行）。
        //      按天档只有一趟 14 天窗 fetch —— 写入侧文件头那句「按月那趟比按天那趟
        //      大一个量级」说的就是 ④ 与它的差。
        //   ⛔ 别再往这句话里塞没量过的数字：要留一个耗时，就先在真机上量一次，
        //      并把**账本规模**一起写进来（「N 笔账 / M 个月」），否则下一个人还会照它判断。
        //   贵的仍然是整本账的序列化 —— 那一趟在下面的后台串行队列上、且被 latest-wins 合并；
        //   ⚠️ **上面这一趟不被合并**，每个写入点逐次付全价。⚠️ 但放大的是「一笔一笔
        //   记账 / 改账」那条路：导入（`TransactionManager` 的导入函数，整次导入一次
        //   `save()` + 一次 `write`）与批量改账（`Services/BulkLedgerEdit`，循环外
        //   一次 `save()` + 一次 `write`）各自**只调一次**本函数，⛔ 不是逐行调。
        //   真要把这一趟挪去后台，第一步是先确认轮 6 那条「记完即刷新」的验收还成不成立。
        WidgetSnapshotWriter.refresh(context: context)

        guard let dir = targetDirectory() else { return }
        // iCloud 容器的解析是慢的（Apple 原文 "might take a nontrivial amount of time"），
        // 所以在这里**先把它排出去**：`prepare()` 只入队不等待，微秒级返回。
        // ⛔ 别把它挪进下面 `queue.async` 那块 —— 那条队列被 `flush()` 在主线程上同步等，
        // 见 `LedgerBackupLocation` 文件头那段。
        LedgerBackupLocation.prepare()
        // ModelContext 不是 Sendable，⛔ 不许带过线程；容器可以（Sendable），
        // 后台任务用它新开自己的 context —— SwiftData 允许同容器多 context。
        let container = context.container
        // 测试进程里，只有**显式装了假容器**时才镜像 —— 真 iCloud 一个字节都摸不到。
        // ⭐ 判据刻意不是「`testTargetDirectory == nil` 就不镜像」：那样写会把
        //    「本地照写 + iCloud 挂掉」这条最该被钉住的降级路径变成测不到的暗路。
        let mirrorsToICloud = !isRunningTests || LedgerBackupLocation.testContainer != nil

        stateLock.lock()
        let alreadyScheduled = isScheduled
        isScheduled = true
        stateLock.unlock()
        // 已有还没开跑的在途任务：它会捞到比现在更新的状态，本次只标脏不入队。
        // 这就是 latest-wins —— 导入 20k 行那种连环写只真正落盘一次。
        guard !alreadyScheduled else { return }

        queue.async {
            // 先清标记再快照：快照期间来的新 write 会重新入队
            //（它的数据可能不在本份快照里，必须再写一轮才能保住「最新」承诺）。
            stateLock.lock()
            isScheduled = false
            stateLock.unlock()

            // 计数必须在**每一条**出口都走一次（含下面「编不出来就 return」那条）——
            // 测试拿它当「队列真的跑完一轮」的观察口，漏一条就会读到假的合并次数。
            defer {
                stateLock.lock()
                performedBackupCount += 1
                stateLock.unlock()
            }

            let context = ModelContext(container)
            let data: Data
            do {
                // v7 格式（见类型头注）：和「导出 · JSON 备份」同一个 `makeBackup` + 同一个 encoder；
                // `context` 是上面新开的后台 context，⛔ 不用调用方那一个（ModelContext 不过线程）。
                let backup = try ExportEngine.makeBackup(context: context)
                data = try ExportEngine.encoder().encode(backup)
            } catch {
                // 快照取不到 / 编不出来：两个去处都没得写。静默吞掉，理由见上。
                return
            }

            // ① **本地那份，永远照写**。它是唯一被承诺过的备份（设置页那句 footer、
            //    降级页那三行指路都指着它），⛔ 任何情况下都不许让位给 iCloud。
            do {
                try data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
            } catch {
                // 静默吞掉，理由见上。要排查时在「文件」App 里看这份文件的修改时间即可。
            }

            // ② **iCloud 镜像，是加出来的一份**。刻意排在 ① 之后、且**不看 ① 的成败** ——
            //    本地写失败（磁盘满）恰恰是最需要云上那份的时候。
            //    ⛔ 返回值只记不判：它一个分支都不许影响上面的本地备份。
            //
            //    ⚠️⚠️ **今天这一句是哑的**：主 App 没有
            //    `com.apple.developer.ubiquity-container-identifiers` entitlement，
            //    容器恒解不出来 ⇒ 每次都是 `.noContainer` ⇒ 行为与加它之前逐字节相同。
            //    ⭐ **给装 entitlement 的那个人**：那一刻这句就真的开始往 iCloud 写了，
            //    所以 entitlement 必须与下面两件事**同一个 commit** 落地，缺一件就是上架级问题：
            //      · 设置页那句 footer 与教程页的「不上传云端」措辞改写（现在会变成假话）；
            //      · 一个用户可关的开关（默认关）—— 把账本副本放进 iCloud 是需要同意的事。
            //    判据见 docs/uk-launch-parity.md §2-⑪ 与 §2-⑫。
            if mirrorsToICloud {
                LedgerBackupLocation.mirror(data, fileName: fileName)
            }
        }
    }

    /// **同步**等在途备份全部落盘（含还压在队列里没开跑的那份）。
    ///
    /// 谁在调：1.0 的 `financeApp` 在 scenePhase 离开 `.active` 时（备份异步化后唯一
    /// 像样的丢失窗口是「进程带着在途写被杀」，flush 把「正常退后台」从窗口里排除掉）。
    /// ⚠️ v7 的 `financeApp` 不调它了（2026-11-24 grep：`finance/` 里零调用方，只有 `LedgerAutoBackupTests` 在用）；
    /// 退后台那一次只 `write`，见类型头注。
    /// 语义：返回即「flush 之前调度的所有备份已在磁盘上」。队列空时是纯 no-op（微秒级）；
    /// 最坏等一次全量写（20k 账本实测亚秒级）。可从任意线程调。
    static func flush() {
        queue.sync {}
    }

    /// 是否运行在测试进程里（XCTest / Swift Testing 都跑在 xctest 宿主内）。
    private static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil
    }

    /// 备份要写进的目录。生产 = 真 Documents；测试缝开着时 = 测试自己的临时目录。
    private static func targetDirectory() -> URL? {
        if let testTargetDirectory { return testTargetDirectory }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    // MARK: 测试缝（仅 financeTests 用，生产代码 ⛔ 勿碰）

    /// 非 nil 时：备份写到这个目录而不是真 Documents，且测试进程守卫对其放行。
    /// 它存在的唯一理由是让 latest-wins / flush 的语义可测 ——
    /// 测试进程写的永远是自己的临时目录，宿主 App 的真备份照旧一个字节不碰。
    static var testTargetDirectory: URL?

    /// 往串行队列里塞一个任务 —— 测试用它占住队列，
    /// 制造「在途任务还没开跑」的窗口来验证 latest-wins 合并与 flush 的同步语义。
    static func testEnqueueQueueTask(_ block: @escaping @Sendable () -> Void) {
        queue.async(execute: block)
    }
}
