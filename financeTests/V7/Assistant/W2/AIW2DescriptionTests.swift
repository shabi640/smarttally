//
//  AIW2DescriptionTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W2：读取 / 展示工具的说明里让模型要猜的地方（审查清单 C3 的读取与展示那一半）
//
//  查的是运行时原样发给模型的工具定义（`Resources/AssistantTools.json`，由 `scripts/v7/ai/build-tools.py` 从
//  `scripts/v7/ai/tool-descriptions.json` 生成）。每条对着代码的实际行为写（行为本身有错的另在 `AIW2ReadFixTests` / `AIW2DirectionTests`）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW2DescriptionTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW2DescriptionTests {

    /// W2 名下的读取与展示工具（帮助那两个归 W5，写入归 W3）。
    static let tools = ["show_receipts", "show_receipt", "show_page", "show_statement", "show_trend", "show_day", "show_export",
                        "ask_choice", "show_help", "get_overview", "get_spending", "find_receipts", "get_receipt", "get_budget",
                        "get_bank", "get_bills", "get_shops", "get_rules", "get_history", "get_settings", "get_tax_box",
                        "get_warranties", "get_rewards", "get_day"]

    /// C3「参数没有说明文字，多数是 action、scope 这类枚举」：这 24 个工具的每个参数都要有说明。
    @Test func everyParameterOfTheReadAndShowToolsIsDescribed() throws {
        var missing: [String] = []
        for name in Self.tools {
            let properties = try #require(AIW2Catalog.tool(name)?["input_schema"]?["properties"]?.objectValue, "\(name)")
            for (key, schema) in properties where (schema["description"]?.stringValue ?? "").isEmpty {
                missing.append("\(name).\(key)")
            }
        }
        #expect(missing.isEmpty, "没有说明的参数：\(missing.sorted())")
    }

    /// C3「get_budget 的说明写 pace，返回的是 state」：说明里点名返回的那一格和三个取值。
    @Test func getBudgetNamesStateAndItsValues() {
        let text = AIW2Catalog.text("get_budget")
        #expect(text.contains("state"), "\(text)")
        for value in ["normal", "fast", "out"] { #expect(text.contains(value), "\(value)：\(text)") }
    }

    /// C3「handle 加别的筛选是覆盖不是收窄」：`AssistantFilter.parse` 以 handle 为底，再给的参数顶掉同一格（新的格才是收窄）。
    @Test func handleSaysGivenParametersReplaceTheSamePart() {
        for tool in ["show_receipts", "propose_bulk_edit"] {
            let text = AIW2Catalog.paramText(tool, "handle")
            #expect(text.contains("replace"), "\(tool).handle：\(text)")
        }
    }

    /// C3「周从周几开始、last_3_months 含不含本月」：`StreetClock.calendar.firstWeekday == 2`（周一）；
    /// `LedgerPeriodResolver.rollingMonths` = 这个自然月 + 往前 N − 1 个。说明照这个写。
    @Test func periodSaysWeeksStartMondayAndRollingMonthsIncludeThisMonth() throws {
        #expect(StreetClock.calendar.firstWeekday == 2)
        let now = MockupFixture.now                                              // 2026-11-24
        let range = try #require(AssistantPeriod.last3Months.range(now: now))
        #expect(StreetClock.dayKey(range.lowerBound) == "2026-09-01")
        #expect(StreetClock.dayKey(range.upperBound.addingTimeInterval(-1)) == "2026-11-30")
        let week = try #require(AssistantPeriod.thisWeek.range(now: now))
        #expect(StreetClock.dayKey(week.lowerBound) == "2026-11-23")             // 周一
        for tool in ["show_receipts", "find_receipts", "get_spending"] {
            let text = AIW2Catalog.paramText(tool, "period")
            #expect(text.contains("Monday"), "\(tool).period：\(text)")
            #expect(text.contains("last_3_months"), "\(tool).period：\(text)")
            #expect(text.contains("this calendar month"), "\(tool).period：\(text)")
        }
    }

    /// C3「show_statement.period 的键哪种写法有效」：月份键 = 那个月里开始的那一期；日子键要是一期的第一天。
    @Test func showStatementPeriodSaysWhichKeysWork() {
        let text = AIW2Catalog.paramText("show_statement", "period")
        #expect(text.contains("YYYY-MM"), "\(text)")
        #expect(text.contains("first day"), "\(text)")
        #expect(text.contains("starts in"), "\(text)")
    }

    /// C3「show_page.id 是哪种名字」：每种对象认什么名字都写出来（`AssistantPageTargets` 的认法）。
    @Test func showPageIdSaysWhichNameEachPageTakes() {
        let text = AIW2Catalog.paramText("show_page", "id")
        for word in ["shop name", "merchant", "bill name", "person", "item name", "goal name", "short id"] {
            #expect(text.contains(word), "\(word)：\(text)")
        }
    }

    /// C3「find_receipts、show_receipts、get_spending 三者的分工」：三份说明互相点名，各说自己什么时候用。
    @Test func theThreeReceiptToolsPointAtEachOther() {
        let find = AIW2Catalog.text("find_receipts"), show = AIW2Catalog.text("show_receipts"), spend = AIW2Catalog.text("get_spending")
        #expect(find.contains("show_receipts") && find.contains("get_spending"), "\(find)")
        #expect(show.contains("find_receipts") && show.contains("get_spending"), "\(show)")
        #expect(spend.contains("show_receipts") || spend.contains("find_receipts"), "\(spend)")
    }

    /// C3「金额和 search_net 合计的正负含义」+ A6：行的金额是正数、方向在 dir；totals 是带符号的净额；两个方向都有时看 by_dir。
    @Test func receiptToolsExplainAmountsDirAndTheSignedTotal() {
        for tool in ["find_receipts", "show_receipts"] {
            let text = AIW2Catalog.text(tool)
            for word in ["positive", "dir", "by_dir", "search_net", "net"] { #expect(text.contains(word), "\(tool) 缺「\(word)」：\(text)") }
        }
        let fields = AIW2Catalog.paramText("find_receipts", "limit")
        #expect(fields.contains("0 to 20"), "\(fields)")
        let kinds = AIW2Catalog.paramText("find_receipts", "kinds")
        for kind in ["lent", "borrowed", "repayment", "claim", "vault"] { #expect(kinds.contains(kind), "kinds 缺 \(kind)：\(kinds)") }
    }

    /// A6-2：get_receipt 的说明讲 aa 块里的谁付的、方向、还剩多少。
    @Test func getReceiptExplainsTheAABlock() {
        let text = AIW2Catalog.text("get_receipt")
        for word in ["paid_by", "i_owe", "owed_to_me", "left"] { #expect(text.contains(word), "\(word)：\(text)") }
    }

    /// B9：get_history 的说明写清按人筛在留着的 200 条里找。
    @Test func getHistorySaysActorSearchesTheKeptRecords() {
        let text = AIW2Catalog.paramText("get_history", "actor")
        #expect(text.contains("200"), "\(text)")
    }

    /// B10-1 / B10-4：get_bills 写清 income 那一档不带支出合计；get_bank 写清 as_of 只出那一天的欠条与报销。
    @Test func billsAndBankStateTheirScopes() {
        #expect(AIW2Catalog.paramText("get_bills", "status").contains("monthly_fixed"))
        #expect(AIW2Catalog.paramText("get_bank", "as_of").contains("only"))
    }
}
