//
//  AdversarialDataTests.swift
//  financeTests
//
//  **数据正确性对抗测试**（2026-08-14 轮 16 · A2 审计批新增）。
//
//  这一份和隔壁那些「钉住某个功能的契约」的测试不是一回事 —— 它专门去撞
//  **静默记错数 / 静默算错数**：那一类失效不抛错、不变红、屏幕上也看不出来，
//  只有把边界值真喂进去、把两处显示的字面串摆在一起比，才会现形。
//
//  五个方向（对应审计任务书 A2 的五条）：
//  ① 金额边界：亚最小单位（0.005）、半个最小单位（12.125）、3 位小数币种、1e9 量级；
//  ② 日期边界：夏令时切换日 / 闰年 2-29 / 跨年 / 月末锚日撞短月；
//  ③ 导入对抗：损坏或恶意的备份 JSON 走 `importSnapshot`，坏行要被拒、回执要如实；
//     ⭐ 并把「公式注入商户名**经导入落库后再导出 CSV**」这条 App 内闭环走通
//        （此前守卫只在单测里被直接调用过，从没被真实数据点亮）；
//  ④ 搜索：多币种 / 退款 / 折算档下的组合查询，以及「8月」在自定义月周期档下的口径；
//  ⑤ 幂等窗：60 秒守卫在「换个分类再存一次」「跨天 23:59 → 00:00」两种形状下的行为。
//
//  历史审计曾以 withKnownIssue 包装待修断言；后续修复已移除该包装，当前直接断言正确行为。

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 公共夹具

/// 内存容器 + **当前** schema（V9，与 `LedgerImportTests` 同一份写法）。每次调用都是全新空库。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

private func entry(id: UUID = UUID(),
                   amount: Double,
                   currency: String = "GBP",
                   merchant: String,
                   date: Date = Date(),
                   category: String = "日用",
                   createdAt: Date = Date()) -> LedgerSnapshot.Entry {
    .init(id: id, amount: amount, currencyCode: currency, merchant: merchant,
          date: date, category: category, createdAt: createdAt,
          latitude: nil, longitude: nil, locationName: nil, cardName: nil)
}

/// 测试侧独立的最小 RFC4180 解析器。
///
/// ⚠️ 必须按 **Unicode scalar** 遍历：Swift 里 `"\r\n"` 是**一个** `Character`
/// （grapheme cluster），按 `Character` 找 `\r` 一个都找不到。
/// 这条 Swift 语义正是本文件第一条发现（`csvCrlfSplitsOneRowIntoTwo`）的病因本身，
/// 所以解析器绝不能重蹈同一个坑，否则它会「看不见」自己要验的那个 bug。
private func parseCSVRecords(_ text: String) -> [[String]] {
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
                if i + 1 < s.count, s[i + 1] == "\"" { field.unicodeScalars.append("\""); i += 2; continue }
                inQuotes = false; i += 1; continue
            }
            field.unicodeScalars.append(c); i += 1; continue
        }
        if c == "\"" { inQuotes = true; i += 1; continue }
        if c == "," { fields.append(field); field = ""; i += 1; continue }
        if c == "\r", i + 1 < s.count, s[i + 1] == "\n" {
            fields.append(field); records.append(fields); fields = []; field = ""; i += 2; continue
        }
        if c == "\n" || c == "\r" {
            fields.append(field); records.append(fields); fields = []; field = ""; i += 1; continue
        }
        field.unicodeScalars.append(c); i += 1
    }
    if !field.isEmpty || !fields.isEmpty { fields.append(field); records.append(fields) }
    return records
}

private func csvRow(merchant: String = "Tesco",
                    amount: Double = 12.50,
                    currency: String = "GBP",
                    category: String = "日用",
                    note: String? = nil) -> LedgerCSV.Row {
    LedgerCSV.Row(date: Date(timeIntervalSince1970: 1_786_000_000),
                  merchant: merchant, amount: amount, currencyCode: currency,
                  category: category, cardName: nil, locationName: nil,
                  createdAt: Date(timeIntervalSince1970: 1_786_000_000),
                  note: note)
}

// MARK: - ① 金额边界

struct AdversarialAmountBoundaryTests {

    @Test("3 位小数币种（BHD/KWD）的金额在 CSV 里不掉精度 —— 2...6 位那道格式化是够的")
    func csvKeepsThreeDecimalPrecision() {
        // 写死两位会把 12.125 静默四舍五入成 12.13（LedgerCSV.amountString 的注释在案）。
        #expect(LedgerCSV.amountString(12.125) == "12.125")
        #expect(LedgerCSV.amountString(6.225) == "6.225")
        #expect(LedgerCSV.amountString(0.005) == "0.005")
        // 常态两位仍然补零到两位（`42.5` 读起来不像钱）。
        #expect(LedgerCSV.amountString(42.5) == "42.50")
        #expect(LedgerCSV.amountString(-34.99) == "-34.99")
    }

    @Test("1e9~1e11 量级不长浮点尾巴 —— `.precision(2...6)` 不会写出 99999999999.990005")
    func csvLargeAmountsHaveNoFloatTail() {
        // 这几个数的 Double 表示都带尾巴（99999999999.99 实际是 ...990005），
        // 把「至多 6 位」当成「一定写 6 位」的实现会把尾巴原样喷进表格。
        for value: Double in [99_999_999_999.99, 8_999_999_999.99, 987_654_321.15,
                              70_368_744_177.66, 1_000_000_000.10] {
            let text = LedgerCSV.amountString(value)
            let fraction = text.split(separator: ".").last.map(String.init) ?? ""
            #expect(fraction.count == 2, "\(value) 写成了 \(text)")
            #expect(Double(text) == value, "\(text) 解析回来不等于原值")
        }
    }

    @Test("金额校验的三条红线（非有限 / 0 / ≥1e12）在写入口统一生效")
    @MainActor
    func saveRejectsOutOfRangeAmounts() throws {
        let manager = try makeManager()
        for bad: Double in [0, .nan, .infinity, 1e12, -1e12, 1e15] {
            #expect(throws: LedgerIntentError.self) {
                _ = try manager.save(amount: bad, currency: "GBP", merchant: "X")
            }
        }
        // 1e12 的下一格（差一分）是合法的 —— 红线是 `<`，别顺手改成 `<=`。
        _ = try manager.save(amount: 999_999_999_999.99, currency: "GBP", merchant: "Big")
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 1)
    }

}

// MARK: - ① 金额边界 · CSV 转义

struct AdversarialCSVEscapingTests {

    @Test("字段里的 CRLF 不许把一条记录劈成两条")
    func csvCrlfMustNotSplitOneRow() {
        // ⭐ 本轮最硬的一条（P1）。病因是 Swift 的 grapheme cluster：
        //   `"\r\n"` 是**一个** `Character`，而 `LedgerCSV.quoteTriggers` 是
        //   `Set<Character>` 且只装了单独的 `"\n"` / `"\r"` —— `contains("\r\n")` 为 **false**，
        //   于是含 CRLF 的字段**不会被包引号**，那两个字节直接当成记录分隔符跑掉。
        // 后果不是「多一行」而是**整行列位右移**：断点之后的字段全部错位，
        //   金额落进 merchant 列、币种落进 amount 列 —— 一份「打得开、看着正常」的错表。
        // 可达性：备份 JSON 里的商户名可含任意字符（导入侧只 trim 首尾空白，
        //   `TransactionManager.importTransaction` 不删中间的换行），
        //   locationName / category / cardName 同理。
        // ✅ 已修（2026-08-14 轮 16）：`quoteTriggers` 改成 `Set<Unicode.Scalar>`，
        //    按标量遍历时 CRLF 是 `U+000D` + `U+000A` 两个标量，两个都在集合里。
        #expect(LedgerCSV.escape("Line1\r\nLine2").hasPrefix("\""),
                "含 CRLF 的字段没有被包引号")

        let text = LedgerCSV.makeText(rows: [csvRow(merchant: "Line1\r\nLine2")],
                                      timeZone: TimeZone(identifier: "UTC")!)
        let records = parseCSVRecords(text)
        #expect(records.count == 2, "CRLF 把一笔拆成了 \(records.count - 1) 条记录")
        #expect(records.count == 2 && records[1].count == LedgerCSV.header.count,
                "断点之后整行列位右移：\(records)")
        // 内容也要活着回来：包了引号还得能原样读出那两个字节。
        #expect(records.count == 2 && records[1][1] == "Line1\r\nLine2",
                "商户名没有原样往返：\(records.last?[1] ?? "nil")")
    }

    @Test("单独的 LF / CR 仍然被正确包引号（对照组：只有 CRLF 这一对漏网）")
    func csvLoneNewlinesAreStillQuoted() {
        #expect(LedgerCSV.escape("a\nb").hasPrefix("\""))
        #expect(LedgerCSV.escape("a\rb").hasPrefix("\""))
        // 反过来钉一句：`"\r\n"` 与 `"\n"` / `"\r"` 在 Character 层面就是三个不同的值。
        #expect(!LedgerCSV.formulaTriggers.contains("\r\n"))
        let crlf: Character = "\r\n"
        #expect(crlf != "\n" && crlf != "\r")
    }
}

// MARK: - ② 日期边界

struct AdversarialDateBoundaryTests {

    /// 撞得最狠的几个时区：夏令时在**当地午夜**切换（月初/锚日的 00:00 根本不存在）。
    private static let hostileZones = [
        "America/Asuncion", "America/Santiago", "Asia/Amman", "Asia/Beirut",
        "America/Sao_Paulo", "Australia/Lord_Howe", "Europe/Lisbon", "Europe/London",
    ]

    @Test("自定义月周期的区间在夏令时 / 闰年 / 跨年上：包含、相接、往返三条不变量全成立")
    func monthPeriodRangesSurviveDSTLeapAndYearEnd() {
        var checked = 0
        for zid in Self.hostileZones {
            guard let tz = TimeZone(identifier: zid) else { continue }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            cal.locale = Locale(identifier: "en_US_POSIX")

            for year in [2024, 2025, 2026, 2027, 2028] {          // 2024/2028 是闰年
                for month in 1...12 {
                    for day in [1, 15, 28, 29] {
                        guard let probe = cal.date(from: DateComponents(
                            year: year, month: month, day: day, hour: 12)) else { continue }
                        for startDay in [2, 15, 28] {
                            checked += 1
                            let r = MonthPeriod.range(of: probe, calendar: cal, startDay: startDay)
                            // ① 包含：探针必须落在自己那一期里
                            #expect(r.start <= probe && probe < r.end,
                                    "\(zid) \(year)-\(month)-\(day) sd=\(startDay) 没落进自己的区间")
                            // ② 相接：下一期的开头 == 这一期的结尾（不许有缝、不许重叠）
                            let next = MonthPeriod.range(of: r.end, calendar: cal, startDay: startDay)
                            #expect(next.start == r.end,
                                    "\(zid) \(year)-\(month)-\(day) sd=\(startDay) 缝/叠 \(next.start.timeIntervalSince(r.end))s")
                            // ③ 往返：上一期的结尾 == 这一期的开头
                            let prev = MonthPeriod.previousStart(before: probe,
                                                                 calendar: cal, startDay: startDay)
                            let prevRange = MonthPeriod.range(of: prev, calendar: cal, startDay: startDay)
                            #expect(prevRange.end == r.start,
                                    "\(zid) \(year)-\(month)-\(day) sd=\(startDay) 往返对不上")
                        }
                    }
                }
            }
        }
        #expect(checked == Self.hostileZones.count * 5 * 12 * 4 * 3)
    }

    @Test("闰日 2-29：起始日 28 的那一期在 2024 年二月正好是 29 天")
    func leapDayPeriodHasTwentyNineDays() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let feb29 = try #require(cal.date(from: DateComponents(year: 2024, month: 2, day: 29, hour: 10)))
        let r = MonthPeriod.range(of: feb29, calendar: cal, startDay: 28)
        #expect(cal.component(.month, from: r.start) == 2)
        #expect(cal.component(.day, from: r.start) == 28)
        #expect(cal.component(.month, from: r.end) == 3)
        #expect(cal.component(.day, from: r.end) == 28)
        // 2/28 → 3/28 = 29 天（闰年）；平年同一格是 28 天。
        #expect(cal.dateComponents([.day], from: r.start, to: r.end).day == 29)
        let feb2025 = try #require(cal.date(from: DateComponents(year: 2025, month: 2, day: 28, hour: 10)))
        let r25 = MonthPeriod.range(of: feb2025, calendar: cal, startDay: 28)
        #expect(cal.dateComponents([.day], from: r25.start, to: r25.end).day == 28)
    }

    @Test("跨年那一期：12 月起始日的区间跨到次年 1 月，`previous/next` 不掉进同一年")
    func yearEndPeriodCrossesIntoJanuary() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let newYearEve = try #require(cal.date(from: DateComponents(year: 2025, month: 12, day: 31, hour: 23)))
        let r = MonthPeriod.range(of: newYearEve, calendar: cal, startDay: 28)
        #expect(cal.component(.year, from: r.start) == 2025 && cal.component(.month, from: r.start) == 12)
        #expect(cal.component(.year, from: r.end) == 2026 && cal.component(.month, from: r.end) == 1)
        #expect(cal.component(.day, from: r.end) == 28)
    }

    @Test("月末锚日撞短月与闰日：1/31 的模板走 2/29（闰）→ 3/31，日号只钳不掉级")
    func monthEndAnchorSurvivesShortMonths() throws {
        let cal = Calendar.current
        var due = try #require(cal.date(from: DateComponents(year: 2024, month: 1, day: 31, hour: 9, minute: 30)))
        let anchor = 31
        var days: [Int] = []
        for _ in 0..<13 {
            due = TransactionManager.advanceDueDate(due, period: RecurringTemplate.periodMonthly,
                                                    anchorDay: anchor)
            days.append(cal.component(.day, from: due))
        }
        // 2024-02 是闰年 → 钳到 **29**（不是 28），3 月立刻回到 31；
        // 走满 13 期到 2025-02（平年）时钳到 **28** —— 两个二月给出不同的钳位结果，
        // 正是「钳位不写回锚日」这条修法要保住的东西。
        #expect(days == [29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31, 31, 28],
                "锚日掉级了：\(days)")
        // 时分秒必须原样保留（`dueTemplates` 的「今天结束」上界依赖它不漂）。
        #expect(cal.component(.hour, from: due) == 9 && cal.component(.minute, from: due) == 30)
    }

    @Test("平年二月：锚日 31 的模板钳到 28，下一期仍然回到 31")
    func nonLeapFebruaryClampsToTwentyEight() throws {
        let cal = Calendar.current
        let jan31 = try #require(cal.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 12)))
        let feb = TransactionManager.advanceDueDate(jan31, period: RecurringTemplate.periodMonthly,
                                                    anchorDay: 31)
        #expect(cal.component(.day, from: feb) == 28)
        let mar = TransactionManager.advanceDueDate(feb, period: RecurringTemplate.periodMonthly,
                                                    anchorDay: 31)
        #expect(cal.component(.day, from: mar) == 31)
    }
}

// MARK: - ③ 导入对抗

@MainActor
struct AdversarialImportTests {

    @Test("一份被做过手脚的备份：坏行逐条被拒、好行照进、回执逐项如实")
    func hostileSnapshotIsPartiallyImportedWithTruthfulReceipt() throws {
        let manager = try makeManager()
        let sharedID = UUID()
        let longName = String(repeating: "商", count: 20_000)

        let snapshot = LedgerSnapshot(
            exportedAt: Date(),
            transactions: [
                entry(amount: 12.50, merchant: "好行"),                       // 正常
                entry(amount: 0, merchant: "零金额"),                          // 坏：0
                entry(amount: 1e13, merchant: "天文数字"),                     // 坏：≥1e12
                entry(amount: -34.99, merchant: "退款"),                       // 正常（负数合法）
                entry(amount: 5.00, merchant: ""),                            // **不是**坏行：空商户合法
                entry(amount: 7.00, currency: "", merchant: "空币种"),          // **不是**坏行：兜底本币
                entry(id: sharedID, amount: 1.00, merchant: "重复 id A"),
                entry(id: sharedID, amount: 2.00, merchant: "重复 id B"),      // 同 id → 跳过
                entry(amount: 3.00, merchant: longName),                      // 超长字段：收下
            ],
            categories: ["日用", "  ", ""],
            rules: [.init(merchantKeyword: "", category: "日用")],            // 坏规则：空 keyword
            templates: [])

        let result = try manager.importSnapshot(snapshot)

        #expect(result.transactionsAdded == 6, "好行数不对：\(result)")
        #expect(result.transactionsBad == 2, "坏行数不对（0 金额 + 1e13）：\(result)")
        #expect(result.transactionsSkipped == 1, "重复 id 应当只跳过 1 行：\(result)")
        #expect(result.rulesBad == 1)
        // 回执的三个数必须能对上真正落库的行数 —— 「回执如实」的唯一硬判据。
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>())
                == result.transactionsAdded)

        // 空币种兜底成本币，不是原样落一个空串（空币种会渲染成裸数字）。
        let blank = try #require(try manager.context.fetch(FetchDescriptor<Transaction>())
            .first { $0.merchant == "空币种" })
        #expect(!blank.currencyCode.isEmpty)
        // 空白/空串分类不许在分类表里长出行来。
        let blankCategories = manager.getAllCategoryNames()
            .filter { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        #expect(blankCategories.isEmpty)
        // 超长商户名原样收下（丢账比丢名字严重）。
        let stored = try manager.context.fetch(FetchDescriptor<Transaction>())
        #expect(stored.contains { $0.merchant.count == 20_000 })
    }

    @Test("⭐ 公式注入商户名：经真实导入落库，再经真实 CSV 导出 —— 守卫必须真的被点亮")
    func formulaMerchantSurvivesImportAndIsGuardedOnExport() throws {
        // 这条闭的是轮 15 V1 批留下的最后一个缺口：守卫此前只被单测直接调用过，
        // 从没有一条**真实数据**从「导入 → SwiftData → LedgerExport.writeCSVFile」
        // 走完整条路把它点亮。
        let manager = try makeManager()
        let payloads = ["=SUM(A1)", "+1+1", "@SUM(A1)"]
        var rows = payloads.map { entry(amount: 9.99, merchant: $0) }
        // 制表符那一档只能从**不被 trim 的**字段进来（见下面那条判据的注释）。
        var tabbed = entry(amount: 9.99, merchant: "Tab卡")
        tabbed.cardName = "\tVisa"
        rows.append(tabbed)
        let snapshot = LedgerSnapshot(exportedAt: Date(), transactions: rows,
                                      categories: ["日用"], rules: [], templates: [])
        #expect(try manager.importSnapshot(snapshot).transactionsAdded == rows.count)

        // 真导出：与设置页「导出账本 → 表格（CSV）」同一个函数、同一份 snapshot 口径。
        let url = try LedgerExport.writeCSVFile(context: manager.context)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try Data(contentsOf: url)

        // BOM 仍在（Excel 无 BOM 会按 ANSI 猜编码）。
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        let text = try #require(String(data: data, encoding: .utf8))
        let records = parseCSVRecords(String(text.dropFirst()))   // 去掉 BOM 那个标量
        let merchantIndex = try #require(LedgerCSV.header.firstIndex(of: "merchant"))
        let amountIndex = try #require(LedgerCSV.header.firstIndex(of: "amount"))
        let cardIndex = try #require(LedgerCSV.header.firstIndex(of: "cardName"))

        let merchants = records.dropFirst().map { $0[merchantIndex] }
        for payload in payloads {
            #expect(merchants.contains("'" + payload),
                    "「\(payload)」导出后没有被守卫加前缀单引号：\(merchants)")
        }
        // ⭐ 实测出来的一条：`\t` 这一档在 **merchant 上根本走不到** ——
        // `TransactionManager.importTransaction` 与 `save()` 都对商户名做
        // `trimmingCharacters(in: .whitespacesAndNewlines)`，前导制表符在落库那一刻就没了。
        // 所以 `formulaTriggers` 里的 `\t` 只对**不被 trim 的** cardName / locationName 有效。
        let cards = records.dropFirst().map { $0[cardIndex] }
        #expect(cards.contains("'\tVisa"), "cardName 的前导制表符没被守卫：\(cards)")
        #expect(!merchants.contains { $0.hasPrefix("\t") || $0.hasPrefix("'\t") })

        // 守卫**只**作用在文本列：金额列一个单引号都不许有，否则整列在表格软件里塌成文本。
        for record in records.dropFirst() {
            #expect(!record[amountIndex].hasPrefix("'"))
            #expect(Double(record[amountIndex]) == 9.99)
        }
    }

    @Test("语法级损坏（amount 是字符串）会让**整份**文件读不回来 —— 「坏行跳过」只覆盖语义级")
    func syntacticallyBrokenRowRejectsWholeFile() {
        // 文件头承诺的是「一行坏数据绝不毁掉整次导入」，但那条承诺止步于
        // `importSnapshot` 的语义校验：`[Entry]` 的**解码**是全有或全无的，
        // 一行的类型不对，前面 999 行也一起没了。
        // 这一条把边界钉清楚（不是主张现状正确，是主张它必须被写下来）。
        let broken = #"""
        {"exportedAt":"2026-08-14T00:00:00Z","transactions":[
          {"id":"0F5C4C8E-0000-0000-0000-000000000001","amount":12.5,"currencyCode":"GBP",
           "merchant":"好行","date":"2026-08-14T00:00:00Z","category":"日用",
           "createdAt":"2026-08-14T00:00:00Z"},
          {"id":"0F5C4C8E-0000-0000-0000-000000000002","amount":"12.50","currencyCode":"GBP",
           "merchant":"坏行","date":"2026-08-14T00:00:00Z","category":"日用",
           "createdAt":"2026-08-14T00:00:00Z"}],
          "categories":[],"rules":[],"templates":[]}
        """#
        #expect(throws: (any Error).self) { _ = try LedgerImport.decode(Data(broken.utf8)) }

        // 对照：把坏行拿掉，同一份文件正常解码 —— 证明抛错来自那一行而不是别处。
        let clean = broken.replacingOccurrences(of: #""amount":"12.50""#, with: #""amount":12.50"#)
        #expect(throws: Never.self) { _ = try LedgerImport.decode(Data(clean.utf8)) }
    }

    @Test("模板的 anchorDay 必须被校验：越界值会把「每月 N 日」静默改写成「每月最后一天」")
    func importMustValidateTemplateAnchorDay() throws {
        // `TransactionManager.importSnapshot` 是 anchorDay 的**第五个**写入点，
        // 而它是唯一一个不做任何校验的：`anchorDay: t.anchorDay` 原样落库。
        // 后果由 `applyAnchorDay` 的 `min(anchorDay, 当月天数)` 给出 ——
        // 任何 ≥31 的值都等价于「粘性月末」，而那正是 `advanceDueDate` 的注释里
        // 白纸黑字否决过的行为（它会把真实的「每月 28 号」静默升格成月末）。
        let manager = try makeManager()
        let cal = Calendar.current
        let due = try #require(cal.date(from: DateComponents(year: 2026, month: 1, day: 28, hour: 12)))
        let snapshot = LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [], rules: [],
            templates: [.init(id: UUID(), merchant: "房租", amount: 1800, currency: "GBP",
                              categoryName: "住房", period: RecurringTemplate.periodMonthly,
                              nextDueDate: due, isActive: true, anchorDay: 9999)])
        let result = try manager.importSnapshot(snapshot)
        #expect(result.templatesAdded + result.templatesBad == 1)
        let storedAnchor = manager.allTemplates().first?.anchorDay ?? 0
        let next = TransactionManager.advanceDueDate(
            due, period: RecurringTemplate.periodMonthly, anchorDay: storedAnchor)
        let nextDay = cal.component(.day, from: next)

        // ✅ 已修（2026-08-14 轮 16）：越界值按 `day(nextDueDate)` 回填（= 28），
        //    口径与 v1/v2 解码回填、V2→V3 迁移一致；模板本身不丢（不计坏行）。
        #expect((1...31).contains(storedAnchor) || result.templatesBad == 1,
                "越界 anchorDay=\(storedAnchor) 既没被钳位也没被计成坏行")
        #expect(result.templatesAdded == 1, "模板不该因为一个派生字段越界而被整条丢掉")
        // 真正的后果：推进一期应当仍然落在 28 号，而不是被拉到月末 31。
        #expect(nextDay == 28, "「每月 28 日」被改写成了每月 \(nextDay) 日")
        // 0 走同一条回填（0 = 「没有锚日」，那会让模板撞一次短月就永久掉一级）。
        let manager0 = try makeManager()
        _ = try manager0.importSnapshot(LedgerSnapshot(
            exportedAt: Date(), transactions: [], categories: [], rules: [],
            templates: [.init(id: UUID(), merchant: "房租", amount: 1800, currency: "GBP",
                              categoryName: "住房", period: RecurringTemplate.periodMonthly,
                              nextDueDate: due, isActive: true, anchorDay: 0)]))
        #expect(manager0.allTemplates().first?.anchorDay == 28)
    }

    @Test("未来时刻的 createdAt 会让 60 秒幂等守卫被永久武装 —— 导入必须挡住它")
    func importMustNotArmTheIdempotencyGuardWithFutureCreatedAt() throws {
        // 导入侧对 `date` / `createdAt` 零校验。一条 createdAt 落在几百年后的记录
        // 恒满足守卫的 `existing.createdAt >= now - 60`，于是同商户同金额同币种同日的
        // **真实新消费**会被判成重复：用户按了保存、看到「这笔已经记过了」、账没进去。
        let manager = try makeManager()
        let today = Date()
        let far = today.addingTimeInterval(60 * 60 * 24 * 365 * 100)   // 一百年后
        _ = try manager.importSnapshot(LedgerSnapshot(
            exportedAt: today,
            transactions: [entry(amount: 2.50, merchant: "Costa", date: today, createdAt: far)],
            categories: ["餐饮"], rules: [], templates: []))

        let outcome = try manager.save(amount: 2.50, currency: "GBP", merchant: "Costa",
                                       date: today)
        // ✅ 已修（2026-08-14 轮 16）：坏 createdAt 按 v1 口径回填交易日期，
        //    并压到幂等窗之外（`TransactionManager.duplicateGuardWindow`）。
        // ⚠️ 「压到窗外」这一道是**必需**的，不是保险：只把它封顶在「现在」的话，
        //    这一笔恰好落在窗**内**，守卫照样命中 —— 实测过，这条断言当场就红。
        #expect(!outcome.wasDuplicate,
                "一笔真实新消费被一条 createdAt 在未来的导入行判成了重复")
        // 两笔都在：导入那一笔没丢（坏的是元数据，不是账），新记的那一笔也进来了。
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 2)
        let imported = try #require(manager.context
            .fetch(FetchDescriptor<Transaction>()).first { $0.createdAt < Date() })
        #expect(imported.createdAt <= Date().addingTimeInterval(-TransactionManager.duplicateGuardWindow),
                "编造出来的记账时刻仍然落在幂等窗里")
        // ⛔ 对照：**过去**的 createdAt 原样保留 —— 钳的是未来那一侧，不是「统统改成现在」。
        let past = today.addingTimeInterval(-60 * 60 * 24 * 30)
        let m2 = try makeManager()
        _ = try m2.importSnapshot(LedgerSnapshot(
            exportedAt: today,
            transactions: [entry(amount: 3.50, merchant: "Pret", date: past, createdAt: past)],
            categories: ["餐饮"], rules: [], templates: []))
        let old = try #require(m2.context.fetch(FetchDescriptor<Transaction>()).first)
        #expect(abs(old.createdAt.timeIntervalSince(past)) < 1)
    }
}

// MARK: - ④ 搜索

struct AdversarialSearchTests {

    /// 1 GBP ≈ 1.16959 EUR（与 `AmountSearchTests` 同一张形状表）。
    private let table = ExchangeRateTable.sanitized(
        base: "EUR", day: "2026-08-14", quoteDate: nil,
        rawRates: ["EUR": 1.0, "GBP": 0.855, "CHF": 0.94])

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func query(_ raw: String) -> SearchQuery? {
        SearchQuery.parse(raw: raw, home: "EUR", candidateCurrencies: ["GBP", "EUR", "CHF"],
                          table: table, calendar: calendar)
    }

    @Test("组合查询在折算档下：「18 costa」按屏幕上那个折算值命中原币 £16.06 的行")
    func combinedQueryMatchesConvertedValue() throws {
        let q = try #require(query("18 costa"))
        #expect(q.matches(merchant: "Costa Coffee", category: "餐饮",
                          amount: 16.06, currency: "GBP", date: date(2026, 8, 14), note: nil))
        // 商户对不上 → AND 失败（不是 OR）。
        #expect(!q.matches(merchant: "Tesco", category: "日用",
                           amount: 16.06, currency: "GBP", date: date(2026, 8, 14), note: nil))
        // 金额对不上 → 同样 AND 失败。
        #expect(!q.matches(merchant: "Costa Coffee", category: "餐饮",
                           amount: 30.00, currency: "GBP", date: date(2026, 8, 14), note: nil))
    }

    @Test("退款按绝对值命中，且不会把另一个币种的同名数字一起捞进来")
    func refundMatchesByAbsoluteValueAcrossCurrencies() throws {
        let q = try #require(query("18"))
        #expect(q.matches(merchant: "Amazon", category: "购物",
                          amount: -16.06, currency: "GBP", date: date(2026, 8, 11), note: nil))
        // CHF 的 16.06 折算成 EUR 是 ≈17.09，不该被「18」命中。
        #expect(!q.matches(merchant: "Amazon", category: "购物",
                           amount: 16.06, currency: "CHF", date: date(2026, 8, 11), note: nil))
    }

    @Test("「8月 tesco」按**自然月**匹配，与自定义月周期档无关 —— 这是搜索语法不是界面口径")
    func monthTokenIsCalendarMonthNotUserPeriod() throws {
        let q = try #require(query("8月 tesco"))
        // 起始日 28 的用户，屏幕上「这一期」是 7/28–8/27。搜索的判据仍是日历八月：
        #expect(q.matches(merchant: "Tesco", category: "日用",
                          amount: 12.00, currency: "EUR", date: date(2026, 8, 1), note: nil))
        #expect(q.matches(merchant: "Tesco", category: "日用",
                          amount: 12.00, currency: "EUR", date: date(2026, 8, 31), note: nil))
        // 7/28 在他的「这一期」里，但不在日历八月里 —— 搜不到。
        #expect(!q.matches(merchant: "Tesco", category: "日用",
                           amount: 12.00, currency: "EUR", date: date(2026, 7, 28), note: nil))
        // 任意年份的八月都算（月份 token 刻意不带年份维度）。
        #expect(q.matches(merchant: "Tesco", category: "日用",
                          amount: 12.00, currency: "EUR", date: date(2024, 8, 3), note: nil))
        // 有文字 token 时锚不会落在月份上（否则谓词退化成全表捞）。
        #expect(q.predicateHints.isNetExpressible)
        #expect(q.predicateHints.anchorText == "tesco")
    }

    @Test("整句全是月份名时谓词必须退化成全捞 —— 绝不能只用文字段（那不是超集）")
    func pureMonthQueryFallsBackToFullScan() throws {
        let q = try #require(query("八月"))
        #expect(!q.predicateHints.isNetExpressible)
        #expect(q.matches(merchant: "Tesco", category: "日用",
                          amount: 12.00, currency: "EUR", date: date(2026, 8, 9), note: nil))
    }

    @Test("裸数字永远不当月份：输「8」找的是 8 块钱，不是整个八月")
    func bareNumberIsNeverAMonth() throws {
        let q = try #require(query("8"))
        #expect(!q.matches(merchant: "Tesco", category: "日用",
                           amount: 120.00, currency: "EUR", date: date(2026, 8, 9), note: nil))
        #expect(q.matches(merchant: "Tesco", category: "日用",
                          amount: 8.40, currency: "EUR", date: date(2026, 3, 9), note: nil))
    }
}

// MARK: - ⑤ 幂等窗

@MainActor
struct AdversarialIdempotencyWindowTests {

    @Test("「换个分类再存一次」仍然撞守卫：返回的是原来那一笔，分类**不会**被改写")
    func rerunWithDifferentCategoryHitsGuardAndKeepsOriginalCategory() throws {
        // 守卫的四个维度是 商户 / 金额 / 币种 / 交易日，**分类不在其中**（刻意的）。
        // 值得钉的是「撞上之后会发生什么」：manager 把**已存在**的那一笔原样还回去，
        // 一个字段都不改 —— 于是「改完分类重跑一次」既不会多一笔，也不会把分类改掉。
        // 调用方必须读 `wasDuplicate` 才知道自己的分类没生效。
        let manager = try makeManager()
        let day = Date()
        let first = try manager.save(amount: 4.75, currency: "GBP", merchant: "Costa",
                                     date: day, category: "餐饮")
        #expect(!first.wasDuplicate)

        let second = try manager.save(amount: 4.75, currency: "GBP", merchant: "Costa",
                                      date: day, category: "购物")
        #expect(second.wasDuplicate, "同商户同金额同币种同日 60 秒内应当撞守卫")
        #expect(second.transaction.id == first.transaction.id)
        #expect(second.transaction.category == "餐饮", "撞守卫时不该顺手改写已有那笔的分类")
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 1)

        // 用户明确表示「就是要再记一笔」时能绕过。
        let third = try manager.save(amount: 4.75, currency: "GBP", merchant: "Costa",
                                     date: day, category: "购物", allowDuplicate: true)
        #expect(!third.wasDuplicate)
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 2)
    }

    @Test("跨天 23:59 → 00:00：守卫按**交易日**分组，两秒内的两次记账各留一笔")
    func guardDoesNotSpanMidnight() throws {
        // 守卫谓词里的 `date >= dayStart && date < dayEnd` 是拿**传进来的交易日期**
        // 算的。快捷指令在 23:59:59 与 00:00:01 各跑一次（两次 `Date()` 只差 2 秒、
        // 但分属两天）时，第二次不会被判成重复 —— 结果是账本里多一笔。
        //
        // 方向判定：这是**多一行**（看得见、可删），不是**吞一笔**（看不见、找不回）。
        // 「同一天」那一维本身是刻意留的（没有它，相册连续补记不同天的同价消费会被误杀），
        // 所以这里钉的是**现状与它的理由**，不是主张要改。
        let manager = try makeManager()
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let justBeforeMidnight = try #require(cal.date(byAdding: .second, value: -1, to: today))
        let justAfterMidnight = try #require(cal.date(byAdding: .second, value: 1, to: today))

        let a = try manager.save(amount: 3.20, currency: "GBP", merchant: "Pret",
                                 date: justBeforeMidnight)
        let b = try manager.save(amount: 3.20, currency: "GBP", merchant: "Pret",
                                 date: justAfterMidnight)
        #expect(!a.wasDuplicate)
        #expect(!b.wasDuplicate, "跨天之后守卫不再命中 —— 这是「同一天」那一维的直接后果")
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 2)

        // 反面对照：同一天内的第二次必然被挡住（守卫本身没坏）。
        let c = try manager.save(amount: 3.20, currency: "GBP", merchant: "Pret",
                                 date: justAfterMidnight)
        #expect(c.wasDuplicate)
    }

    @Test("币种大小写归一之后才比：`gbp` 与 `GBP` 是同一笔，不许因为写法不同就漏判")
    func guardComparesNormalizedCurrency() throws {
        let manager = try makeManager()
        let day = Date()
        _ = try manager.save(amount: 9.99, currency: "GBP", merchant: "Netflix", date: day)
        let again = try manager.save(amount: 9.99, currency: " gbp ", merchant: "Netflix", date: day)
        #expect(again.wasDuplicate)
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 1)
    }

    @Test("周期账逐期确认：每期 date 差着整个周期，连续确认不会互相撞守卫")
    func consecutivePeriodsDoNotCollide() throws {
        let manager = try makeManager()
        let cal = Calendar.current
        let due = try #require(cal.date(byAdding: .month, value: -3, to: Date()))
        let template = try manager.addTemplate(merchant: "房租", amount: 1200, currency: "GBP",
                                               categoryName: "住房",
                                               period: RecurringTemplate.periodMonthly,
                                               nextDueDate: due)
        // 连着确认三期：三笔都要真的落库（撞守卫 = 少记一期房租）。
        for _ in 0..<3 { _ = try manager.logDueTemplate(template) }
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 3)
    }
}

// MARK: - V5 六列的对抗输入（2026-08-18 轮 R-L）

/// V5 那六列里有**四根字符串**（entryKind / accountName / project / unit）与
/// **一个裸 Double**（quantity）。它们和商户名/备注一样会走进 CSV 与备份 JSON，
/// 所以那两条老防线（RFC4180 转义 + 公式注入守卫 + 非有限数）必须照样盖到它们 ——
/// ⛔ 别因为「这几列今天还没有界面」就假设值都是干净的：它们的第一批真实数据
/// 会从**导入一份别人的备份**进来。
@MainActor
struct V5ColumnAdversarialTests {

    @Test("恶意/异常的 V5 值：CSV 不串列、公式守卫盖到、JSON 往返逐格相同")
    func hostileV5ValuesSurviveBothExports() throws {
        let manager = try makeManager()
        let saved = try manager.save(
            amount: 12.50, currency: "GBP", merchant: "Pret", date: Date(),
            category: "餐饮", allowDuplicate: true,
            // 换行 + 逗号 + 引号（RFC4180 三件套）都塞进账户名；项目名以 `=` 开头（公式注入）。
            entryKind: LedgerEntryKind.topUp.rawValue,
            accountName: "卡, \"A\"\n第二行",
            project: "=SUM(A1:A9)",
            quantity: 2.5, unit: "@L").transaction

        // ① CSV：格数不变、内容原样读回、守卫盖到。
        let rows = [LedgerCSV.Row(date: saved.date, merchant: saved.merchant,
                                  amount: saved.amount, currencyCode: saved.currencyCode,
                                  category: saved.category, cardName: nil, locationName: nil,
                                  createdAt: saved.createdAt, note: nil,
                                  entryKind: saved.entryKind, settledAt: nil,
                                  accountName: saved.accountName, project: saved.project,
                                  quantity: saved.quantity, unit: saved.unit)]
        let text = LedgerCSV.makeText(rows: rows, timeZone: TimeZone(identifier: "UTC")!)
        // 只数记录分隔符：字段里的换行被包在引号里，⛔ 不许把一条记录劈成两条。
        #expect(text.components(separatedBy: LedgerCSV.recordSeparator).count - 1 == 2,
                "含换行的 accountName 把记录劈开了")
        #expect(text.contains("\"卡, \"\"A\"\"\n第二行\""), "转义没盖到 accountName：\(text)")
        #expect(text.contains("'=SUM(A1:A9)"), "公式守卫没盖到 project")
        #expect(text.contains("'@L"), "公式守卫没盖到 unit")

        // ② JSON：导出 → 解码 → 导入，六格逐格相同。
        let snapshot = try LedgerExport.snapshot(context: manager.context)
        let decoded = try LedgerImport.decode(try LedgerExport.makeEncoder().encode(snapshot))
        let fresh = try makeManager()
        _ = try fresh.importSnapshot(decoded)
        let all = try fresh.context.fetch(FetchDescriptor<Transaction>())
        let back = try #require(all.first { $0.id == saved.id })
        #expect(back.accountName == "卡, \"A\"\n第二行")
        #expect(back.project == "=SUM(A1:A9)")
        #expect(back.unit == "@L")
        #expect(back.quantity == 2.5)
        #expect(back.entryKind == LedgerEntryKind.topUp.rawValue)
    }

    @Test("非有限的 quantity 落库折成 nil —— 它没有 `amount != 0` 那道 guard 兜着")
    func nonFiniteQuantityBecomesNil() throws {
        let manager = try makeManager()
        let nan = try manager.save(amount: 1, currency: "GBP", merchant: "A",
                                   allowDuplicate: true, quantity: Double.nan).transaction
        #expect(nan.quantity == nil)
        let inf = try manager.save(amount: 2, currency: "GBP", merchant: "B",
                                   allowDuplicate: true, quantity: .infinity).transaction
        #expect(inf.quantity == nil)
        // 合法读数一个字不动（含 0 —— 「这次抄表读数是 0」是合法的）。
        let zero = try manager.save(amount: 3, currency: "GBP", merchant: "C",
                                    allowDuplicate: true, quantity: 0).transaction
        #expect(zero.quantity == 0)
    }

    @Test("导入侧：坏 settledAt 折成 nil，但**不认识的 entryKind 原样保住**")
    func importSanitisesSettledAtButKeepsUnknownKind() throws {
        let id = UUID()
        let json = """
        {"formatVersion":5,"exportedAt":"2026-08-17T10:00:00Z","categories":["餐饮"],
         "rules":[],"templates":[],
         "transactions":[{"id":"\(id.uuidString)","amount":12.5,"currencyCode":"GBP",
           "merchant":"Pret","date":"2026-08-01T09:00:00Z","category":"餐饮",
           "createdAt":"2026-08-01T09:00:00Z",
           "entryKind":"someFutureKind","accountName":"  ","quantity":1.5,"unit":"L"}]}
        """
        let decoded = try LedgerImport.decode(Data(json.utf8))
        let manager = try makeManager()
        _ = try manager.importSnapshot(decoded)
        let all = try manager.context.fetch(FetchDescriptor<Transaction>())
        let row = try #require(all.first)
        // ⛔ 别替未来的自己删数据：不认识的档位原样落库，本版本按「计入」处理。
        #expect(row.entryKind == "someFutureKind")
        #expect(row.countsTowardSpending)
        // 纯空白的账户名折成 nil（同 note 那条唯一归一）。
        #expect(row.accountName == nil)
        #expect(row.quantity == 1.5)
        #expect(row.unit == "L")
    }
}
