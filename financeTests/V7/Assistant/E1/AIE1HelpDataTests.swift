//
//  AIE1HelpDataTests.swift
//  financeTests · v7 AI 接口批 · 单元 E1：打包的 `AssistantHelp.json` 本身
//
//  字数上限、area / page 取值、标签、related、removed 条目齐、口径条目齐、分组名、没有代码名漏进文字。
//  字节稳定（重跑 build-help.py 不变）由 `python3 -I scripts/v7/ai/build-help.py --check` 守，不在 App 测试里。
//  跑法：`bash scripts/v7/test.sh financeTests/AIE1HelpDataTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIE1HelpDataTests {

    static var sections: [AssistantHelpSection] { AssistantHelpIndex.bundled.sections }

    @Test func bundledFileLoadsAndIsBigEnough() {
        #expect(Self.sections.count >= 100)
        #expect(Set(Self.sections.map(\.id)).count == Self.sections.count)
    }

    @Test func everyAreaOfTheToolDefinitionHasSections() {
        for area in AssistantHelpTools.areas {
            #expect(Self.sections.contains { $0.area == area }, "area \(area) 没有任何一节")
        }
        for section in Self.sections {
            #expect(AssistantHelpTools.areas.contains(section.area), "\(section.id) 的 area \(section.area)")
        }
    }

    @Test func pagesAreAssistantPageValues() {
        let allowed = Set(AssistantPage.allCases.map(\.rawValue))
        for section in Self.sections {
            if let page = section.page { #expect(allowed.contains(page), "\(section.id) 的 page \(page)") }
        }
    }

    @Test func paraLengthsAndLabels() {
        let labels: Set<String> = ["一句话", "为什么这样", "收摊", "哪些跟着走", "想改", "现在怎么办"]
        let labelsEn: Set<String> = ["IN SHORT", "WHY", "Close up", "WHAT FOLLOWS IT", "TO CHANGE IT", "INSTEAD"]
        for section in Self.sections {
            #expect(section.paras.isEmpty == false, "\(section.id) 没有段")
            for (i, para) in section.paras.enumerated() {
                let limit = i == 0 ? 360 : AssistantHelpIndex.paraCharLimit
                #expect(para.body.zh.isEmpty == false && para.body.en.isEmpty == false, "\(section.id) 第 \(i + 1) 段缺一种语言")
                #expect(para.body.zh.count <= limit, "\(section.id) 第 \(i + 1) 段中文 \(para.body.zh.count) 字")
                #expect(para.body.en.count <= limit, "\(section.id) 第 \(i + 1) 段英文 \(para.body.en.count) 字")
                if let label = para.label {
                    #expect(labels.contains(label.zh) && labelsEn.contains(label.en), "\(section.id) 的标签 \(label)")
                }
            }
            #expect(section.paras.first?.label?.zh == "一句话", "\(section.id) 第一段必须是「一句话」")
        }
    }

    @Test func relatedPointToExistingSectionsAndTitlesExistInBothLanguages() {
        let ids = Set(Self.sections.map(\.id))
        for section in Self.sections {
            #expect(section.related.count <= 4)
            for r in section.related { #expect(ids.contains(r), "\(section.id) 的 related \(r) 不存在") }
            #expect(section.title.zh.isEmpty == false && section.title.en.isEmpty == false)
            #expect(section.keysZh.isEmpty == false && section.keysEn.isEmpty == false, "\(section.id) 缺检索键")
        }
    }

    @Test func groupNamesArePresentAndConsistent() {
        var seen: [String: String] = [:]          // 中文分组名 → 英文分组名
        for section in Self.sections {
            let group = section.group
            #expect(group != nil && group?.zh.isEmpty == false && group?.en.isEmpty == false, "\(section.id) 没有分组名")
            guard let group else { continue }
            if let known = seen[group.zh] { #expect(known == group.en, "分组 \(group.zh) 有两种英文：\(known) / \(group.en)") }
            seen[group.zh] = group.en
            #expect(section.groupName("zh-Hans") == group.zh)
            #expect(section.groupName("en") == group.en)
        }
        // 稿图 89 那一节（营业日）的分组名就是「收摊和日期」。
        let business = Self.sections.first { $0.id == "num.business_day_key" }
        #expect(business?.group?.zh == "收摊和日期")
        #expect(business?.group?.en == "Closing up and dates")
    }

    @Test func removedFeaturesAreAllThereAndOnlyRemovedOnesAreFlagged() {
        let required = ["removed.app_lock", "removed.stored_value", "removed.tally", "removed.weekly_review", "removed.tip_jar",
                        "removed.modules_tutorial", "removed.display_switches", "removed.control_center",
                        "removed.legacy_budget_and_wallet"]
        let byID = Dictionary(uniqueKeysWithValues: Self.sections.map { ($0.id, $0) })
        for id in required {
            let section = byID[id]
            #expect(section?.removed == true, "\(id)")
            #expect(section?.area == "removed", "\(id)")
            // 每一条都写了替代办法（第二段 = 「现在怎么办」）
            #expect(section?.paras.count ?? 0 >= 2, "\(id)")
        }
        for section in Self.sections { #expect(section.removed == (section.area == "removed"), "\(section.id)") }
    }

    @Test func basisSectionsAreThere() {
        let ids = Set(Self.sections.map(\.id))
        for id in ["num.spend_basis", "num.search_vs_spend", "num.power_basis", "num.iou_two_methods", "num.business_day_key",
                   "num.period_vs_calendar", "num.fixed_bills_in_totals", "period.set_billing_day", "currency.never_summed"] {
            #expect(ids.contains(id), "缺口径条目 \(id)")
        }
    }

    /// 口径的四个说法：数一数几句关键话在，免得改稿时把含义写偏。
    @Test func basisWordingMatchesTheFourBasisNames() throws {
        let byID = Dictionary(uniqueKeysWithValues: Self.sections.map { ($0.id, $0) })
        let spend = try #require(byID["num.spend_basis"]).paras.first?.body.zh ?? ""
        #expect(spend.contains("普通小票") && spend.contains("退款") && spend.contains("借出借入") && spend.contains("金库"))
        let search = try #require(byID["num.search_vs_spend"]).paras.first?.body.zh ?? ""
        #expect(search.contains("带着正负号") && search.contains("钱庄"))
        let power = try #require(byID["num.power_basis"]).paras.first?.body.zh ?? ""
        #expect(power.contains("不含固定账单") && power.contains("算进电力"))
        // W10 合流后（RULINGS H3-91）欠条只有逐张一种：招牌、小组件、设置页「N 张欠条」都取钱庄页那一份（`IOUEngine.summary`）。
        // 原来这里钉「逐张」和「人 × 币种」（招牌按人 × 币种轧净）—— 后一半的前提没了，改钉「永远不相抵」、钉「人 × 币种」不在。
        let iou = try #require(byID["num.iou_two_methods"]).paras.first?.body.zh ?? ""
        #expect(iou.contains("逐张") && iou.contains("永远不相抵") && iou.contains("人 × 币种") == false)
        let period = try #require(byID["num.period_vs_calendar"]).paras.first?.body.zh ?? ""
        #expect(period.contains("结账日") && period.contains("日历月"))
    }

    @Test func noCodeNamesLeakIntoUserFacingText() throws {
        let forbidden = try NSRegularExpression(pattern: #"\.swift|[A-Z][a-z]+[A-Z][a-z]+(Engine|Manager|Writer|Sheet|Page)|UserDefaults|SwiftData|ChangeRecord|StreetSettings|entryKind|countsTowardSpending|\bfinance/"#)
        for section in Self.sections {
            let texts = [section.title.zh, section.title.en] + section.paras.flatMap { [$0.body.zh, $0.body.en] }
            for text in texts {
                let range = NSRange(text.startIndex..., in: text)
                #expect(forbidden.firstMatch(in: text, range: range) == nil, "\(section.id)：\(text.prefix(60))")
            }
        }
    }
}
