//
//  LedgerCSV.swift
//  finance
//
//  账本导出的第二种格式：表格（CSV）。
//
//  为什么要有它：JSON 是**完整备份**（能原样导回来，见 LedgerImport），
//  但它不是「你的数据」的通用形态 —— 用户要把账本拖进 Numbers/Excel 自己算、
//  或者搬去另一个记账 App 时，唯一被普遍接受的中间格式是 CSV。
//  两者是互补不是替代：CSV 只出交易表（分类/规则/周期账模板不在里面），
//  **导出侧单向**，⛔ 不做 CSV 导入（列映射是另一个量级，而且外来的分类串
//  会永久污染 AI `DynamicGenerationSchema` 的 `anyOf:` 词表）。
//
//  ⭐ **不出「折算后金额」列**（拍板在案，别加回来）：汇率是**时点数据**，
//  把某一天的汇率烤进一份会被长期保存的文件里，等于把界面上诚实的「≈」
//  变成一个看起来精确、几个月后就是错的数。CSV 逐笔给**原币金额 + 币种码**，
//  谁要合计谁自己按自己那天的汇率折 —— 这与宪章⑨「永不跨币种求和」同一条。
//
//  ⚠️ 纯 Foundation：零 SwiftUI、零 SwiftData、零 UIKit。
//  输入是下面那个轻量 `Row`（调用方负责把 `Transaction` / `LedgerSnapshot.Entry`
//  映射进来，映射写在 `LedgerExport.swift` 里），于是每一条转义规则都能在单测里钉死。
//
//  三条格式规则，逐条都有理由：
//
//  ① **RFC4180 转义**：字段里含 `,` / `"` / 换行时整个字段包双引号，内部的 `"` 翻倍。
//     记录分隔符用 **CRLF**（RFC4180 明文如此，也是 Excel 在 Windows 侧的期待），
//     最后一条记录后面同样跟一个 CRLF。
//
//  ② **公式注入防护**：字段以 `=` `+` `@` 或制表符开头时，前面补一个单引号。
//     这不是洁癖 —— 商户名来自 OCR，一个叫 `=cmd|...` 的「商户」在 Excel 里
//     是会被当公式求值的。
//     ⚠️ **触发集里的 `\t` 在 merchant 列上结构性走不到**（2026-08-14 审计实证，
//     记一笔，不改）：两个写入口都会先把前导制表符吃掉 ——
//     `TransactionManager.save` 与 `importTransaction` 都做
//     `trimmingCharacters(in: .whitespacesAndNewlines)`。它只对**不被 trim** 的
//     `cardName` / `locationName` 有效（本轮已用真实导入 → 真实
//     `LedgerExport.writeCSVFile` 点亮：`cardName = "\tVisa"` → 单元格 `"'\tVisa"`）。
//     所以上面那句「商户名来自 OCR」讲的是 `=` / `+` / `@` 那三档，不是 `\t` 这一档。
//     ⚠️ **2026-08-17 起第九列 `note` 是这条守卫最真实的一个客户**：备注是用户
//     自己敲的自由文本，`+2 人`、`@Anna` 这种开头一点也不罕见（而 `\t` 同样走不到 ——
//     `TransactionManager.normalizedNote` 的 trim 会先吃掉前导制表符）。
//     ⚠️ 实现上这一守卫对**每一列统一跑一遍**（`escape` 是唯一出口），但触发集
//     只有那四个字符，而金额列的输出（`-12.34` / `42.50`）**不可能**以它们开头 ——
//     于是数值列事实上一次都不会被改动，「只作用于文本列」是靠触发集保证的，
//     不是靠调用点挑列（挑列早晚漏一列）。
//     ⚠️ `-` **刻意不在触发集里**，而且这正是上面那条保证的支点：把它加进去，
//     每一笔退款都会变成 `'-12.34`，整个金额列在表格软件里塌成文本、再也求不了和 ——
//     为了堵一个「商户名恰好以减号开头」的窄口，砸掉整份表最主要的用途。
//     文本字段里的前导减号几乎总是真名的一部分（`-Deposit`）。
//     要调宽窄只改 `formulaTriggers` 这一个常量，改前先读这一段。
//
//  ③ **UTF-8 带 BOM**：Excel（尤其 Windows 版）在没有 BOM 时按系统 ANSI 代码页
//     猜编码，中文商户名和欧洲变音字符会当场变乱码。BOM 是三个字节的代价，
//     换「双击就能打开且不乱码」。Numbers / Google Sheets 对 BOM 无感。
//

import Foundation

enum LedgerCSV {

    // MARK: - 输入

    /// CSV 的一行。字段与 `Transaction` 的真实列一一对应 ——
    /// ⛔ 别在这里发明一列数据库里没有的东西（列存在而永远为空
    /// 比没有这一列更容易被读成「我的字段丢了」）。
    ///
    /// ⚠️ **2026-08-17：第九列 `note` 加进来了**（数据库 V4）。此前这块碑写着
    /// 「这个模型没有 note 字段，别发明一列」—— 那句话当年是对的（模型里真的没有），
    /// 今天模型里有了，所以它成了**必须有**的一列：备注是用户亲手打的字，
    /// 而 CSV 是这个 App 唯一「把我的数据拿出去」的通用出口，
    /// 少一列等于导出的那份文件在静默丢用户的话。
    struct Row: Equatable {
        /// 交易日期（小票/账单上印的那个日期）。渲染成 `yyyy-MM-dd`。
        var date: Date
        var merchant: String
        /// 正数 = 支出，负数 = 退款/收入。**原样输出**，退款靠负号编码。
        var amount: Double
        var currencyCode: String
        var category: String
        var cardName: String?
        var locationName: String?
        /// 记账时刻（按下保存的那一刻）。渲染成 ISO8601（UTC，带时区标记）。
        var createdAt: Date
        /// 备注（V4）。nil = 这一笔没有备注 → 单元格是空的。
        /// ⚠️ 它是**唯一**可能含逗号/引号/换行的用户自由文本列（商户名会被 trim、
        /// 分类是词表里的名字）—— 也就是说文件头 ① 那条 RFC4180 转义从今天起
        /// **真的会被日常数据触发**，不再只是防御性代码。
        var note: String?

        // MARK: V5 六列（2026-08-18 轮 R-L；⛔ 一律追加在末尾，见 `header` 的变更史）

        /// 资金流动档位（`LedgerEntryKind` 的 rawValue）。空 = 普通消费/退款。
        /// ⭐ **这一列是整份表里最需要被导出的一格**：没有它，用户把 CSV 拖进 Excel
        /// 一求和，得到的就是那个被 D-F 判为错误的数（充值 £100 + 消费 £5 = £105）。
        var entryKind: String?
        /// 「这笔钱回来的时刻」。ISO8601（UTC），空 = 还没回来。
        var settledAt: Date?
        /// 储值账户名。
        var accountName: String?
        /// 项目 / 行程容器。
        var project: String?
        /// 计量读数。⚠️⚠️ **它不是钱** —— 渲染走 `quantityString`，
        /// ⛔ 绝不许走 `amountString`（那一支的两位小数下限是「钱的常态」，
        /// 而 `2` 升油被印成 `2.00` 只是把一个数伪装成金额）。
        var quantity: Double?
        /// `quantity` 的单位。
        var unit: String?

        // MARK: V7 三列（2026-08-19 轮 R-AA；照旧⛔ 一律追加在末尾）

        /// 共享/分摊标。空 = 非共享。
        var splitTag: String?
        /// 税务标。空 = 与税务无关。
        var taxTag: String?
        /// 保修到期日。渲染成 `yyyy-MM-dd`（同 `date` 那一列的日粒度 —— 保修期没有时分秒）。
        var warrantyUntil: Date?

        init(date: Date,
             merchant: String,
             amount: Double,
             currencyCode: String,
             category: String,
             cardName: String? = nil,
             locationName: String? = nil,
             createdAt: Date,
             note: String? = nil,
             entryKind: String? = nil,
             settledAt: Date? = nil,
             accountName: String? = nil,
             project: String? = nil,
             quantity: Double? = nil,
             unit: String? = nil,
             splitTag: String? = nil,
             taxTag: String? = nil,
             warrantyUntil: Date? = nil) {
            self.date = date
            self.merchant = merchant
            self.amount = amount
            self.currencyCode = currencyCode
            self.category = category
            self.cardName = cardName
            self.locationName = locationName
            self.createdAt = createdAt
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
        }
    }

    // MARK: - 列契约

    /// 表头。**逐字是列契约，不进 `L()`** —— 这一行是给机器（Excel 公式、
    /// 别的记账 App 的导入向导、用户自己的脚本）读的标识符，不是界面文案。
    /// 跟着 App 语言变的表头意味着同一个账本导出六次得到六份互不兼容的文件，
    /// 而且用户换一次语言，他上个月写的公式就全断了。
    /// ⚠️ 顺序与 `fields(of:)` 逐位对应，改一处必须改两处。
    ///
    /// ⚠️ **列契约变更史**（下游有用户自己写的 Excel 公式与脚本，所以每次都要留痕）：
    /// · 轮 14（2026-08-11）八列首发；
    /// · **2026-08-17 起九列** —— 末尾追加 `note`（数据库 V4 的备注）。
    ///   ⭐ 追加在**最后一位**是刻意的：既有的八列位次一个都没动，
    ///   按列号写的公式（`E2` = 分类）照旧对，只有「最后一列是哪一列」变了。
    ///   ⛔ 以后再加列也一律追加在末尾，别往中间插。
    /// · **2026-08-18 起十五列**（轮 R-L，数据库 V5）—— 末尾一次追加六列：
    ///   `entryKind` / `settledAt` / `accountName` / `project` / `quantity` / `unit`。
    ///   ⭐ 同一条纪律照旧：前九列位次一个都没动（`I2` 仍是备注）。
    ///   ⭐⭐ **`entryKind` 那一列是这次追加的全部理由**：CSV 最主要的用途就是
    ///   「拖进 Excel 自己求和」，而没有这一列的话，用户在表格里对 `amount` 求和
    ///   得到的正是 D-F 判为错误的那个数（充值 £100 + 消费 £5 = 花了 £105）——
    ///   一份**看起来完整、加起来是错的**表格，比缺一列糟得多。
    ///   ⚠️ 其中 `project` / `quantity` / `unit` 今天在 App 里**没有任何界面**，
    ///   照样出列（「导出永远包含全部字段」，`LedgerExport.swift` 文件头）。
    /// · **2026-08-19 起十八列**（轮 R-AA，数据库 V7）—— 末尾一次追加三列：
    ///   `splitTag` / `taxTag` / `warrantyUntil`。同一条纪律照旧：前十五列位次一个都没动。
    static let header: [String] = [
        "date", "merchant", "amount", "currency",
        "category", "cardName", "locationName", "createdAt", "note",
        "entryKind", "settledAt", "accountName", "project", "quantity", "unit",
        "splitTag", "taxTag", "warrantyUntil"
    ]

    /// 记录分隔符。RFC4180 明文 CRLF。
    static let recordSeparator = "\r\n"

    /// UTF-8 BOM（EF BB BF）。理由见文件头 ③。
    static let byteOrderMark = "\u{FEFF}"

    // MARK: - 产出

    /// CSV 正文（**不带 BOM**，纯文本）。单测主要吃这一层。
    ///
    /// - Parameters:
    ///   - rows: 交易行，顺序原样保留（调用方决定排序）。
    ///   - timeZone: `date` 那一列按哪个时区落成日号。默认设备当前时区 ——
    ///     账单页上显示的是哪一天，CSV 里就必须是哪一天（宪章⑨：同一数据两处同口径）。
    ///     ⚠️ `createdAt` 不受它影响：那一列是 ISO8601 绝对时刻（UTC + `Z`），
    ///     跨时区搬运不会漂。
    static func makeText(rows: [Row], timeZone: TimeZone = .current) -> String {
        var out = ""
        // 一行大约 80 字节，先要够；省掉几十次扩容拷贝（2 万行账本上这不是零成本）。
        out.reserveCapacity((rows.count + 1) * 96)
        out += header.map(escape).joined(separator: ",")
        out += recordSeparator
        for row in rows {
            out += fields(of: row, timeZone: timeZone).map(escape).joined(separator: ",")
            out += recordSeparator
        }
        return out
    }

    /// 可以直接写盘的字节：BOM + UTF-8 正文。
    static func makeData(rows: [Row], timeZone: TimeZone = .current) -> Data {
        Data((byteOrderMark + makeText(rows: rows, timeZone: timeZone)).utf8)
    }

    /// 导出文件名 `SmartTally-yyyyMMdd.csv`。
    ///
    /// ⚠️ 与 JSON 那条路的 `SmartTally-yyyy-MM-dd.json` 版式**故意不同**（紧凑日期），
    /// 两份文件在「文件」App 里并排时一眼能分清是哪一种；扩展名本身也够。
    static func fileName(exportedAt: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Self.posixLocale
        f.dateFormat = "yyyyMMdd"
        f.timeZone = timeZone
        return "SmartTally-\(f.string(from: exportedAt)).csv"
    }

    // MARK: - 一行 → 十八个字段

    /// 顺序与 `header` 逐位对应。⚠️ 改一处必须改两处（`header` 上那句碑）。
    static func fields(of row: Row, timeZone: TimeZone = .current) -> [String] {
        [
            dateString(row.date, timeZone: timeZone),
            row.merchant,
            amountString(row.amount),
            row.currencyCode,
            row.category,
            row.cardName ?? "",
            row.locationName ?? "",
            iso8601String(row.createdAt),
            row.note ?? "",
            row.entryKind ?? "",
            row.settledAt.map(iso8601String) ?? "",
            row.accountName ?? "",
            row.project ?? "",
            row.quantity.map(quantityString) ?? "",
            row.unit ?? "",
            row.splitTag ?? "",
            row.taxTag ?? "",
            row.warrantyUntil.map { dateString($0, timeZone: timeZone) } ?? ""
        ]
    }

    // MARK: - 单元格格式

    /// 金额：小数点、无千分位、负数原样、至少两位小数。
    ///
    /// · **locale 钉死 `en_US_POSIX`**：裸 `.formatted()` 跟设备地区走 ——
    ///   德区设备会写出 `42,50`，而那个逗号就是 CSV 的分隔符，整个表当场串列。
    /// · **`grouping(.never)`**：`1,234.50` 同理会串列。
    /// · **两位到六位**：两位是钱的常态（`42.5` → `42.50` 读起来才是钱）；
    ///   上限六位是给 3 位小数币种（BHD/KWD/OMR/TND…）留的余量，
    ///   写死两位会把 `12.125` 悄悄四舍五入成 `12.13`。
    /// · ⛔ 这一列的输出**永远不会被公式守卫改动**：`-` 不在 `formulaTriggers` 里，
    ///   而数字/小数点也不在 —— 理由与代价见文件头 ②。
    static func amountString(_ amount: Double) -> String {
        amount.formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(2...6))
                .locale(Self.posixLocale)
        )
    }

    /// 计量读数（V5）。**刻意不是 `amountString`** ——
    ///
    /// · 下限 **0 位**小数（不是 2）：`2` 升油就该印 `2`，印成 `2.00` 是把一个读数
    ///   伪装成金额，而这份表里紧挨着它的那一列（`amount`）恰恰就是金额；
    /// · 上限六位与 `amountString` 相同（电表读数、油耗都可能带小数）；
    /// · locale 同样钉死 `en_US_POSIX`（德区设备的 `2,5` 会当场把这一列串成两列 ——
    ///   这条守卫与金额那条是同一个理由，⛔ 别因为「它不是钱」就省掉）。
    static func quantityString(_ quantity: Double) -> String {
        quantity.formatted(
            .number
                .grouping(.never)
                .precision(.fractionLength(0...6))
                .locale(Self.posixLocale)
        )
    }

    /// 交易日期 `yyyy-MM-dd`（按传入时区落日号）。
    static func dateString(_ date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Self.posixLocale
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = timeZone
        return f.string(from: date)
    }

    /// 记账时刻，ISO8601 绝对时刻（`2026-08-14T06:37:00Z`）。
    static func iso8601String(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    // MARK: - 转义

    /// 公式注入的触发字符（文件头 ②）。改这一个常量就是改整条守卫的宽窄。
    static let formulaTriggers: Set<Character> = ["=", "+", "@", "\t"]

    /// 需要给整个字段包引号的字符（RFC4180）。
    ///
    /// ⚠️⚠️ **必须是 `Unicode.Scalar` 不是 `Character`** —— 这一行踩过一次，代价是
    /// 一份「打得开、看着正常」的错表。Swift 的 `Character` 是 **grapheme cluster**：
    /// `"\r\n"` 是**一个** `Character`，它既不等于 `"\n"` 也不等于 `"\r"`，于是
    /// `Set<Character>` 版的 `contains` 对含 CRLF 的字段返回 **false** →
    /// 那个字段不包引号 → 那两个字节被下游当成**记录分隔符**，一条记录被劈成两条，
    /// 断点之后整行列位右移（币种落进 amount 列）。
    /// 按标量遍历时 CRLF 是 `U+000D` + `U+000A` 两个标量，两个都在集合里，命中。
    /// ⛔ 别为了「读起来顺」改回 `Set<Character>`；本文件 :16-19 的警戒注释与
    /// `financeTests/AdversarialDataTests.csvCrlfMustNotSplitOneRow` 钉的就是这一条。
    private static let quoteTriggers: Set<Unicode.Scalar> = [",", "\"", "\n", "\r"]

    /// 一个字段 → 一个可以直接拼进 CSV 的单元格。
    ///
    /// 顺序是**先守卫再包引号**：单引号补在最前面之后，包不包引号只看内容里
    /// 有没有 `,` / `"` / 换行，两条规则互不干扰。
    static func escape(_ field: String) -> String {
        let guarded = guardFormula(field)
        guard guarded.unicodeScalars.contains(where: { quoteTriggers.contains($0) })
        else { return guarded }
        return "\"" + guarded.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// 文本字段的公式注入守卫：首字符命中就前缀一个单引号。空串原样返回。
    static func guardFormula(_ field: String) -> String {
        guard let first = field.first, formulaTriggers.contains(first) else { return field }
        return "'" + field
    }

    // MARK: -

    /// 所有格式化共用的固定 locale。**不是 `Locale.current`** —— 理由见 `amountString`。
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
}
