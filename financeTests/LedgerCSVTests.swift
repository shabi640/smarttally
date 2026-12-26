//
//  LedgerCSVTests.swift
//  financeTests
//
//  CSV 导出的格式契约。
//
//  为什么这一份值得写满：CSV 的失效方式**全是静默的** —— 商户名里一个逗号
//  就让那一行往后整体串列，而文件依然「打得开」；少了 BOM 的中文表头在 Excel 里
//  是一串问号，用户以为是 App 存坏了；金额被公式守卫加上单引号，整列在
//  Numbers 里变成文本，SUM 出来是 0 —— 三种都不会抛错、不会红、不会有人报 bug。
//
//  ⭐ 判据尽量是**解析回来逐字相同**，不是「输出串等于某个字面量」：
//  下面那个 `parseCSV` 是按 RFC4180 写的最小解析器（与实现各写各的），
//  「转义对不对」的唯一诚实判据是「别人按标准读回来，还是不是原来那个值」。
//  ⚠️ 它必须按 **Unicode scalar** 遍历 —— Swift 里 `"\r\n"` 是**一个** Character
//  （grapheme cluster），按 Character 找 `\r` 一个都找不到，整个解析器会静默
//  把全文当成一个字段。（这条踩过，留着别再踩。）
//

import Testing
import Foundation
@testable import finance

// MARK: - 测试侧的最小 RFC4180 解析器

/// 把 CSV 正文解析成 `[记录][字段]`。只实现导出侧会产出的那个子集：
/// 双引号包裹、内部引号翻倍、CRLF 分记录、末尾允许一个 CRLF。
private func parseCSV(_ text: String) -> [[String]] {
    var records: [[String]] = []
    var fields: [String] = []
    var field = ""
    var inQuotes = false
    let s = Array(text.unicodeScalars)
    var i = 0

    while i < s.count {
        let c = s[i]
        if inQuotes {
            if c == "\"" {
                if i + 1 < s.count, s[i + 1] == "\"" {   // 翻倍的引号 = 一个字面引号
                    field.unicodeScalars.append("\"")
                    i += 2
                    continue
                }
                inQuotes = false
                i += 1
                continue
            }
            field.unicodeScalars.append(c)
            i += 1
            continue
        }
        if c == "\"", field.isEmpty {                    // 字段以引号开头 = 被包裹
            inQuotes = true
            i += 1
            continue
        }
        if c == "," {
            fields.append(field)
            field = ""
            i += 1
            continue
        }
        if c == "\r", i + 1 < s.count, s[i + 1] == "\n" {
            fields.append(field)
            field = ""
            records.append(fields)
            fields = []
            i += 2
            continue
        }
        field.unicodeScalars.append(c)
        i += 1
    }
    // 末尾没有 CRLF 时把最后一条收进来（导出侧总是带 CRLF，这一段是防御）。
    if !field.isEmpty || !fields.isEmpty {
        fields.append(field)
        records.append(fields)
    }
    return records
}

// MARK: - 固定夹具

/// 2025-08-12T12:00:00Z。所有日期断言都锚在这个绝对时刻上。
private let fixedDate = Date(timeIntervalSince1970: 1_755_000_000)
/// 比 `fixedDate` 晚 60 秒 —— 「交易日期」与「记账时刻」是两列，别用同一个值，
/// 否则列错位这种缺陷会被两列相同掩盖过去。
private let fixedCreatedAt = Date(timeIntervalSince1970: 1_755_000_060)
/// 断言用的固定时区。⛔ 别用 `.current`：CI 机器和开发机的时区不同，
/// `date` 那一列的日号会跟着漂。
private let utc = TimeZone(identifier: "UTC")!

private func makeRow(date: Date = fixedDate,
                     merchant: String = "Tesco",
                     amount: Double = 12.34,
                     currency: String = "GBP",
                     category: String = "Groceries",
                     card: String? = "Visa 1234",
                     location: String? = "London",
                     createdAt: Date = fixedCreatedAt,
                     note: String? = nil,
                     entryKind: String? = nil,
                     settledAt: Date? = nil,
                     accountName: String? = nil,
                     project: String? = nil,
                     quantity: Double? = nil,
                     unit: String? = nil) -> LedgerCSV.Row {
    LedgerCSV.Row(date: date,
                  merchant: merchant,
                  amount: amount,
                  currencyCode: currency,
                  category: category,
                  cardName: card,
                  locationName: location,
                  createdAt: createdAt,
                  note: note,
                  entryKind: entryKind,
                  settledAt: settledAt,
                  accountName: accountName,
                  project: project,
                  quantity: quantity,
                  unit: unit)
}

/// 解析出来的记录（含表头那一条）。
private func recordsOf(_ rows: [LedgerCSV.Row]) -> [[String]] {
    parseCSV(LedgerCSV.makeText(rows: rows, timeZone: utc))
}

/// 列名 → 该行里那一格。列位对不上时直接失败，比返回空串好排查。
private func cell(_ record: [String], _ column: String) -> String {
    guard let idx = LedgerCSV.header.firstIndex(of: column), idx < record.count else {
        Issue.record("记录里没有列「\(column)」：\(record)")
        return ""
    }
    return record[idx]
}

// MARK: - RFC4180 转义

struct LedgerCSVEscapingTests {

    @Test("含逗号的字段被包引号，解析回来逐字相同（不串列）")
    func commaIsQuoted() {
        let name = "Marks, Spencer"
        let text = LedgerCSV.makeText(rows: [makeRow(merchant: name)], timeZone: utc)

        #expect(text.contains("\"Marks, Spencer\""), "含逗号的字段必须整段包引号：\(text)")

        let records = parseCSV(text)
        #expect(records.count == 2)
        #expect(records[1].count == LedgerCSV.header.count, "串列了：\(records[1])")
        #expect(cell(records[1], "merchant") == name)
    }

    @Test("字段内部的引号翻倍，解析回来逐字相同")
    func quoteIsDoubled() {
        let name = "The \"Old\" Bell"
        let text = LedgerCSV.makeText(rows: [makeRow(merchant: name)], timeZone: utc)

        #expect(text.contains("\"The \"\"Old\"\" Bell\""), "内部引号必须翻倍：\(text)")
        #expect(cell(parseCSV(text)[1], "merchant") == name)
    }

    @Test("字段里的换行不拆记录 —— 记录数仍是 1+1")
    func newlineStaysInsideOneRecord() {
        let name = "Line1\nLine2"
        let text = LedgerCSV.makeText(rows: [makeRow(merchant: name)], timeZone: utc)

        let records = parseCSV(text)
        #expect(records.count == 2, "换行把一笔拆成了两条记录：\(records)")
        #expect(cell(records[1], "merchant") == name)
    }

    @Test("三种触发字符同时出现在一个字段里也能原样读回来")
    func commaQuoteNewlineTogether() {
        let nasty = "a,b \"c\"\nd"
        let records = recordsOf([makeRow(merchant: nasty, category: nasty, location: nasty)])

        #expect(records.count == 2)
        #expect(cell(records[1], "merchant") == nasty)
        #expect(cell(records[1], "category") == nasty)
        #expect(cell(records[1], "locationName") == nasty)
    }

    @Test("不含触发字符的字段不加引号（别把整张表变成带引号的噪音）")
    func plainFieldIsNotQuoted() {
        #expect(LedgerCSV.escape("Tesco") == "Tesco")
        #expect(LedgerCSV.escape("") == "")
    }
}

// MARK: - 公式注入守卫

struct LedgerCSVFormulaGuardTests {

    @Test("= + @ 制表符开头的文本字段前缀单引号，且解析回来带着那个单引号")
    func triggersArePrefixed() {
        for raw in ["=1+1", "+SUM(A1)", "@import", "\tTAB"] {
            #expect(LedgerCSV.guardFormula(raw) == "'" + raw, "「\(raw)」没有被守卫")
        }

        let records = recordsOf([makeRow(merchant: "=cmd|'/c calc'!A1")])
        #expect(cell(records[1], "merchant") == "'=cmd|'/c calc'!A1",
                "守卫后的值必须原样进到单元格里")
    }

    @Test("守卫只看首字符：`=` 出现在中间不加前缀")
    func onlyLeadingCharacterMatters() {
        #expect(LedgerCSV.guardFormula("a=b") == "a=b")
        #expect(LedgerCSV.guardFormula("Tesco @ Oxford St") == "Tesco @ Oxford St")
        #expect(LedgerCSV.guardFormula("") == "")
    }

    @Test("负金额原样：`-` 不在触发集里，退款仍是可求和的数值")
    func negativeAmountSurvivesGuard() {
        let records = recordsOf([makeRow(amount: -12.34)])
        let amount = cell(records[1], "amount")

        #expect(amount == "-12.34", "退款金额被改动了：\(amount)")
        #expect(!amount.hasPrefix("'"), "金额列被公式守卫加了单引号，整列会在表格软件里变文本")
        #expect(Double(amount) == -12.34, "金额列必须能被直接解析成数")
        // 契约本身也钉一遍：有人把 `-` 加进触发集时，这一条会先红。
        #expect(!LedgerCSV.formulaTriggers.contains("-"))
        #expect(LedgerCSV.formulaTriggers == ["=", "+", "@", "\t"])
    }

    @Test("守卫是文本列的事：整行八格里只有被污染的那一格带单引号")
    func guardDoesNotLeakToOtherColumns() {
        let records = recordsOf([makeRow(merchant: "=EVIL()", amount: -0.5)])
        let quoted = LedgerCSV.header.filter { cell(records[1], $0).hasPrefix("'") }

        #expect(quoted == ["merchant"], "被加单引号的列不止 merchant：\(quoted)")
    }
}

// MARK: - 单元格取值

struct LedgerCSVValueFormattingTests {

    @Test("金额：小数点、无千分位、至少两位、3 位小数币种不被抹掉")
    func amountFormatting() {
        #expect(LedgerCSV.amountString(12.34) == "12.34")
        #expect(LedgerCSV.amountString(42.5) == "42.50")
        #expect(LedgerCSV.amountString(42) == "42.00")
        #expect(LedgerCSV.amountString(-12.34) == "-12.34")
        // 千分位会当场串列（`,` 就是分隔符），这一条是那道防线。
        #expect(LedgerCSV.amountString(1_234_567.89) == "1234567.89")
        // BHD/KWD/OMR 这些 3 位小数币种：写死两位就是把 0.005 抹掉。
        #expect(LedgerCSV.amountString(12.125) == "12.125")
    }

    @Test("日期列 yyyy-MM-dd，记账时刻列 ISO8601（带 Z）")
    func dateColumns() {
        let records = recordsOf([makeRow()])

        #expect(cell(records[1], "date") == "2025-08-12")
        #expect(cell(records[1], "createdAt") == "2025-08-12T12:01:00Z")
    }

    @Test("date 列按传入时区落日号 —— 与账单页看到的那一天同口径")
    func dateFollowsTimeZone() {
        // 2025-08-12T12:00:00Z 在东十二区已经是 13 号。
        let ahead = TimeZone(secondsFromGMT: 12 * 3600)!
        let text = LedgerCSV.makeText(rows: [makeRow()], timeZone: ahead)

        #expect(cell(parseCSV(text)[1], "date") == "2025-08-13")
        // createdAt 是绝对时刻，不跟着时区跑。
        #expect(cell(parseCSV(text)[1], "createdAt") == "2025-08-12T12:01:00Z")
    }

    @Test("空字段：nil 的卡片/地点与空商户名都是空单元格，不是 \"nil\" 也不是缺一列")
    func emptyFields() {
        let records = recordsOf([makeRow(merchant: "", card: nil, location: nil)])

        #expect(records[1].count == LedgerCSV.header.count)
        #expect(cell(records[1], "merchant") == "")
        #expect(cell(records[1], "cardName") == "")
        #expect(cell(records[1], "locationName") == "")
        // 但同一行里有值的列不受影响。
        #expect(cell(records[1], "currency") == "GBP")
    }

    @Test("文件名是 SmartTally-yyyyMMdd.csv")
    func fileName() {
        #expect(LedgerCSV.fileName(exportedAt: fixedDate, timeZone: utc) == "SmartTally-20250812.csv")
    }
}

// MARK: - 文件形状

struct LedgerCSVFileShapeTests {

    @Test("makeData 带 UTF-8 BOM（EF BB BF），makeText 不带")
    func bomIsPresentOnlyInData() {
        let data = LedgerCSV.makeData(rows: [makeRow()], timeZone: utc)

        #expect(data.prefix(3) == Data([0xEF, 0xBB, 0xBF]), "缺 BOM：Excel 会按 ANSI 代码页猜编码")
        // 正文（给测试与别的消费者用的那一层）不该带 BOM。
        #expect(!LedgerCSV.makeText(rows: [makeRow()], timeZone: utc).hasPrefix("\u{FEFF}"))
        // BOM 之后紧接着就是表头，中间不许有别的东西。
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.hasPrefix("\u{FEFF}date,merchant,amount,"))
    }

    @Test("记录数 = 笔数 + 1（表头）；零笔时只有表头")
    func recordCount() {
        for count in [0, 1, 3, 17] {
            let rows = (0..<count).map { i in makeRow(merchant: "M\(i)", amount: Double(i) + 1) }
            let records = recordsOf(rows)
            #expect(records.count == count + 1, "\(count) 笔应得 \(count + 1) 条记录，实得 \(records.count)")
            #expect(records.first == LedgerCSV.header)
        }
    }

    /// ⚠️ **2026-08-18 从 9 格改成 15 格**（末尾一次追加 V5 六列）。此前：
    /// 2026-08-11 八列首发 → 2026-08-17 追加 `note`（V4）。
    /// 改这个数之前先读 `LedgerCSV.header` 上面那段列契约变更史：
    /// 既有列的**位次一格都没动**，新列只许追加在末尾。
    @Test("每条记录都是 18 格，与表头逐位对应")
    func everyRecordHasEighteenFields() {
        let records = recordsOf([makeRow(), makeRow(merchant: "a,b", card: nil), makeRow(merchant: "")])

        #expect(LedgerCSV.header.count == 18)
        #expect(LedgerCSV.header.last == "warrantyUntil", "warrantyUntil 必须是最后一列（列契约，R-AA）")
        #expect(LedgerCSV.header[14] == "unit", "前十五列位次一格都没动（O2 仍是 unit）")
        for record in records {
            #expect(record.count == 18, "格数不对：\(record)")
        }
    }

    @Test("记录以 CRLF 分隔，最后一条后面也有一个 CRLF")
    func crlfTermination() {
        let text = LedgerCSV.makeText(rows: [makeRow()], timeZone: utc)

        #expect(text.hasSuffix("\r\n"))
        // 表头之后紧跟 CRLF —— 只用 \n 的话 Windows 版 Excel 会把整份表读成一行。
        // ⚠️ 判据锚在**最后一列的列名**上（V4 起是 `note`，此前是 `createdAt`）。
        #expect(text.contains("\(LedgerCSV.header.last!)\r\n"))
        #expect(LedgerCSV.recordSeparator == "\r\n")
    }
}

// MARK: - 编码

struct LedgerCSVEncodingTests {

    @Test("中文与欧洲变音字符往返 UTF-8 不乱码、不丢字")
    func unicodeRoundTrip() {
        let merchants = [
            "宜家家居",                 // 中文
            "Café Crème",              // fr 重音 + 抑扬符
            "Müller Drogeriemarkt",    // de 变音
            "Confeitaria São Roque",   // pt 波浪符
            "Peña Bodegón Español",    // es ñ
            "Ærøskøbing Købmand"       // 北欧扩展拉丁
        ]
        let rows = merchants.map { makeRow(merchant: $0, category: $0, location: $0) }

        let data = LedgerCSV.makeData(rows: rows, timeZone: utc)
        // 真的按 UTF-8 解回来（而不是拿内存里那个 String 直接比）。
        guard let decoded = String(data: data, encoding: .utf8) else {
            Issue.record("导出的字节不是合法 UTF-8")
            return
        }
        let body = String(decoded.dropFirst())   // 去掉 BOM
        let records = parseCSV(body)

        #expect(records.count == merchants.count + 1)
        for (i, name) in merchants.enumerated() {
            #expect(cell(records[i + 1], "merchant") == name, "第 \(i) 行商户名变了")
            #expect(cell(records[i + 1], "category") == name)
            #expect(cell(records[i + 1], "locationName") == name)
        }
        // 一个都不许退化成替换字符。
        #expect(!decoded.contains("\u{FFFD}"))
    }

    @Test("表头是逐字的列契约，不跟 App 语言走")
    func headerIsAStableContract() {
        #expect(LedgerCSV.header == ["date", "merchant", "amount", "currency",
                                     "category", "cardName", "locationName", "createdAt",
                                     "note",
                                     "entryKind", "settledAt", "accountName",
                                     "project", "quantity", "unit",
                                     "splitTag", "taxTag", "warrantyUntil"])
        // ⛔ 没有折算列（汇率是时点数据，理由见 LedgerCSV.swift 文件头）。
        #expect(!LedgerCSV.header.contains { $0.lowercased().contains("convert") })
    }

    /// ⭐ 契约的**位次**部分单独钉一条：新列只许追加在末尾。
    /// 判据不是「表头等于那个数组」（上一条已经管了），而是「**前八列一格没动**」——
    /// 用户写在 Excel 里的公式按列号取值（`E2` = 分类），把 note 插到中间
    /// 会让他上个月写的每一条公式静默取错列。
    @Test("既有九列的位次一格都没动（新列只许追加在末尾）")
    func existingColumnsKeepTheirPositions() {
        #expect(Array(LedgerCSV.header.prefix(8)) == ["date", "merchant", "amount", "currency",
                                                      "category", "cardName", "locationName",
                                                      "createdAt"])
        #expect(LedgerCSV.header.firstIndex(of: "note") == 8)
        // ⭐ V5 六列一律排在 note 之后（2026-08-18）：前九列的列号一个没变，
        // 用户按 `I2` 取备注的公式照旧对。
        #expect(LedgerCSV.header.firstIndex(of: "entryKind") == 9)
    }
}

// MARK: - 备注列（V4，2026-08-17）

/// 备注是这份表里**唯一**的用户自由文本列，也就是说 RFC4180 那套转义从今天起
/// 真的会被日常数据触发（商户名会被 trim、分类是词表里的名字，两者都进不了
/// 逗号/换行/引号这些形态；备注三种全能进）。
struct LedgerCSVNoteColumnTests {

    @Test("没有备注的行是空单元格，不是「nil」「null」之类的字面量")
    func absentNoteIsAnEmptyCell() {
        let records = recordsOf([makeRow(note: nil)])
        #expect(cell(records[1], "note") == "")
        // ⛔ 整行里不许出现「nil」这个词（`String(describing:)` 那类失误的读者）。
        #expect(!records[1].contains { $0.lowercased().contains("nil") })
    }

    @Test("备注原样往返：中文、emoji、变音符逐字相同")
    func noteRoundTripsVerbatim() {
        for note in ["出差报销", "Anna 请的 ☕️", "Café 那次", "AA 给小李（12.5 一人）"] {
            let records = recordsOf([makeRow(note: note)])
            #expect(cell(records[1], "note") == note, "备注变了：\(note)")
        }
    }

    @Test("备注里的逗号/引号/换行不许串列 —— 解析回来逐字相同，且格数不变")
    func noteWithSeparatorsNeverSplitsTheRow() {
        for note in ["买了牛奶, 面包", "他说\"下次我请\"", "第一行\n第二行", "第一行\r\n第二行"] {
            let text = LedgerCSV.makeText(rows: [makeRow(note: note)], timeZone: utc)
            let records = parseCSV(text)
            #expect(records.count == 2, "记录被劈开了：\(records)")
            #expect(records[1].count == LedgerCSV.header.count, "串列了：\(records[1])")
            #expect(cell(records[1], "note") == note, "备注变了：\(note)")
            // 顺带确认别的列没被带歪（串列时最先受害的是它后面那一列，
            // 而 note 是最后一列 —— 所以这里查的是**前一列**还在不在原位）。
            #expect(cell(records[1], "createdAt") == LedgerCSV.iso8601String(fixedCreatedAt))
        }
    }

    @Test("以 = + @ 开头的备注被公式守卫加前缀单引号（Excel 不会去求值）")
    func noteIsCoveredByTheFormulaGuard() {
        for note in ["=SUM(A1:A9)", "+2 人", "@Anna"] {
            let records = recordsOf([makeRow(note: note)])
            #expect(cell(records[1], "note") == "'" + note, "守卫没盖到备注列：\(records[1])")
        }
        // ⛔ 减号刻意不在触发集里（否则整个金额列会塌成文本）——
        // 备注列跟着这条裁定走，不单开一套。
        #expect(cell(recordsOf([makeRow(note: "-3 人")])[1], "note") == "-3 人")
    }
}

// MARK: - V5 六列 + 「字段有没有被登记」的结构性读者（2026-08-18 轮 R-L）

/// ⭐⭐ **这一族里最值钱的是第一条**：它不是「再抄一份列清单」，
/// 而是**拿 `LedgerSnapshot.Entry` 编码出来的键集**去对 CSV 列契约。
///
/// kickoff 订正⑱ 的原话：`Entry` 的字段是**三处手写平行清单**
/// （`CodingKeys` / `snapshot()` 映射 / `LedgerCSV.Row` 映射），
/// 而「schemaLevel≠.none 的字段必进导出」那种穷举测试如果自己再抄一份清单，
/// 挡住的只是「忘了改测试」，挡不住「忘了登记字段」。
/// 这里的判据由**编码器**产出：给 `Entry` 加一列而不进 CSV（也不进豁免表）→ 当场红。
struct LedgerCSVFieldInventoryTests {

    /// JSON 键名 → CSV 列名（两边刻意不同名的那一格）。
    private static let renamed = ["currencyCode": "currency"]

    /// **刻意不进 CSV 的键**，逐个写明理由。⛔ 加新豁免必须在这里写一句话。
    private static let exempt: Set<String> = [
        // 内部主键。CSV 是给人和表格软件看的，一列 UUID 只是噪音；
        // 而「按 id 幂等合并」是 JSON 那条路的事（CSV **不做导入**，见文件头）。
        "id",
        // 经纬度。地点的**可读**形态是 `locationName`，那一列在。
        // 两个浮点坐标进表格既读不懂又是隐私面（一份被随手转发的 CSV 里带着家庭住址）。
        "latitude", "longitude",
        // AA 关联是内部主键；CSV 供人阅读且不支持导入。
        "splitSourceID",
        // v7 S3：别人付的 AA 的一共 / 几个人（`Transaction.splitTotal` / `splitPeople`）。只在 JSON 备份里；
        // CSV 的 18 列不变（总控 2026-11-12 裁定：CSV 不加列）。
        "splitTotal", "splitPeople",
    ]

    @Test("⭐ Entry 编码出来的每一个键都在 CSV 列契约里（加一列忘了登记必红）")
    func everySnapshotEntryFieldIsAccountedForInCSV() throws {
        // 造一个**每一格都非 nil** 的 Entry —— Optional 为 nil 时不会出现在编码结果里。
        let entry = LedgerSnapshot.Entry(
            id: UUID(), amount: 1, currencyCode: "GBP", merchant: "M",
            date: fixedDate, category: "C", createdAt: fixedCreatedAt,
            latitude: 1, longitude: 2, locationName: "L", cardName: "Card",
            note: "N", entryKind: LedgerEntryKind.topUp.rawValue,
            settledAt: fixedDate, accountName: "A", project: "P",
            quantity: 1, unit: "U",
            splitTag: "shared", taxTag: "tax", warrantyUntil: fixedDate, splitSourceID: UUID(),
            splitTotal: 96, splitPeople: 4)
        let data = try LedgerExport.makeEncoder().encode(entry)
        let object = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let keys = Set(object.keys)

        // 编码器认识的键一个不少（六列漏一列 → 这里就少一个）。
        #expect(keys.count == 24, "Entry 的字段数变了：\(keys.sorted())")

        let mapped = Set(keys.map { Self.renamed[$0] ?? $0 })
        let missing = mapped.subtracting(LedgerCSV.header).subtracting(Self.exempt)
        #expect(missing.isEmpty,
                "这些字段进了导出 JSON 却没进 CSV 列契约，也没写豁免理由：\(missing.sorted())")

        // 反向：CSV 里没有一列是凭空发明的（`LedgerCSV.Row` 那块碑：
        // 「⛔ 别在这里发明一列数据库里没有的东西」）。
        let extra = Set(LedgerCSV.header).subtracting(mapped)
        #expect(extra.isEmpty, "CSV 里有导出 JSON 不认识的列：\(extra.sorted())")
    }
}

/// V5 六列在 CSV 里的**渲染**（值形态，不是列契约）。
struct LedgerCSVV5ColumnTests {

    @Test("六列都为 nil 时是六个空单元格 —— 不是「nil」，也不是缺列")
    func nilV5ColumnsAreEmptyCells() {
        let records = recordsOf([makeRow()])
        for column in ["entryKind", "settledAt", "accountName", "project", "quantity", "unit"] {
            #expect(cell(records[1], column) == "", "\(column) 不是空单元格：\(records[1])")
        }
        #expect(records[1].count == LedgerCSV.header.count)
    }

    @Test("档位原样出（含不认识的档位）；结清时刻是 ISO8601 绝对时刻")
    func kindAndSettledAtRender() {
        let records = recordsOf([makeRow(entryKind: LedgerEntryKind.reimbursable.rawValue,
                                         settledAt: fixedDate)])
        #expect(cell(records[1], "entryKind") == "reimbursable")
        #expect(cell(records[1], "settledAt") == LedgerCSV.iso8601String(fixedDate))

        // ⛔ 别替未来的自己删数据：不认识的档位照样出列。
        let future = recordsOf([makeRow(entryKind: "someFutureKind")])
        #expect(cell(future[1], "entryKind") == "someFutureKind")
    }

    /// ⭐⭐ **读数不是钱** —— 这一条钉的是 `Transaction.quantity` 上那块碑。
    @Test("quantity 走 quantityString：整数不补两位小数，locale 仍钉死 POSIX")
    func quantityIsNotFormattedLikeMoney() {
        // 2 升油就是 `2`，⛔ 不是 `2.00`（那是把读数伪装成金额）。
        #expect(LedgerCSV.quantityString(2) == "2")
        #expect(cell(recordsOf([makeRow(quantity: 2, unit: "L")])[1], "quantity") == "2")
        // 小数照出（电表读数），上限六位。
        #expect(LedgerCSV.quantityString(2.5) == "2.5")
        #expect(LedgerCSV.quantityString(1234.5) == "1234.5", "读数列不许出千分位（会串列）")
        // 对照组：同一个数走金额那一支是两位小数 —— 两条格式化刻意不同。
        #expect(LedgerCSV.amountString(2) == "2.00")
    }

    @Test("账户名 / 项目 / 单位是文本列：转义与公式守卫照常盖到它们")
    func textV5ColumnsAreEscapedAndGuarded() {
        let records = recordsOf([makeRow(accountName: "星巴克, 卡",
                                         project: "=SUM(A1)",
                                         quantity: 1, unit: "次")])
        #expect(records[1].count == LedgerCSV.header.count, "串列了：\(records[1])")
        #expect(cell(records[1], "accountName") == "星巴克, 卡")
        #expect(cell(records[1], "project") == "'=SUM(A1)", "公式守卫没盖到 project 列")
        #expect(cell(records[1], "unit") == "次")
    }
}

// MARK: - 课时卡那两格在 CSV 里的样子（2026-08-19 轮 R-T）

/// ⭐ 列契约**零改动**（`quantity` / `unit` 从 V5 起就在十五列里）——
/// 这一族钉的是「第一次真的有值」之后的渲染。
struct LedgerCSVSessionCountTests {

    /// 落库的单位是**英文标识符** `session`（上屏文案另走 `L()`）——
    /// CSV 是文件契约，出的必须是那个标识符，⛔ 不是「次」。
    @Test("单位列出的是 session 这个标识符，⛔ 不是上屏那个「次」")
    func unitColumnCarriesTheIdentifier() {
        let records = recordsOf([makeRow(accountName: "私教卡", quantity: 20,
                                         unit: Transaction.sessionUnit)])
        #expect(cell(records[1], "unit") == "session")
        #expect(cell(records[1], "quantity") == "20", "整数次不该补成 20.00（那是把读数伪装成金额）")
    }

    /// ⭐⭐ **负次数原样出**：卡内退一节课落的是 −1（符号跟金额走）。
    /// `quantityString` 走 `.number`，负号原样带出去 —— 任何一处「顺手取绝对值」
    /// 都会让「退了一节课」在表格里变成「又上了一节课」。
    @Test("退掉的那一节：quantity 列是 -1，⛔ 不被取绝对值")
    func negativeQuantityKeepsItsSign() {
        let records = recordsOf([makeRow(amount: -100, accountName: "私教卡",
                                         quantity: -1, unit: Transaction.sessionUnit)])
        #expect(LedgerCSV.quantityString(-1) == "-1")
        #expect(cell(records[1], "quantity") == "-1")
        #expect(records[1].count == LedgerCSV.header.count, "串列了：\(records[1])")
    }

    /// 半节课（0.5）照出 —— 次数**不是**整数域（同一格以后还要装抄表读数）。
    @Test("半节课：0.5 原样出列")
    func halfSessionRenders() {
        #expect(LedgerCSV.quantityString(0.5) == "0.5")
    }
}
