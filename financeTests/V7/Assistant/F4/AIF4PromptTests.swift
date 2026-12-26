//
//  AIF4PromptTests.swift
//  financeTests · v7 AI 接口批 · 单元 F4：上下文头、静态规则、工具定义的前缀（契约 §2.16；规格 §7.4、§7.5）
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIF4PromptTests {

    /// 种好稿图数据集（结账日 1 号、主币种 GBP）的内存库。
    private func seeded(lang: String = "zh-Hans") throws -> ModelContext {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        return context
    }

    private func ctx(_ context: ModelContext, now: Date = MockupFixture.now, lang: String = "zh-Hans") -> AssistantToolContext {
        let services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                         help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        return AssistantToolContext(modelContext: context, now: now, lang: lang, services: services)
    }

    // MARK: 上下文头

    @Test func headerCarriesTheContextLineFromTheSpec() throws {
        let context = try seeded()
        let receipt = try #require((try context.fetch(FetchDescriptor<Transaction>())).first)
        // 第四轮 W15：带上订阅那两格；用最长的那一档（宽限期 `payment_failed` + `app_sub_ends`）量长度。
        let header = AssistantContextHeader.make(ctx: ctx(context), lastReceiptID: receipt.id,
                                                 subscription: SubscriptionFixtures.snapshot(.grace))
        let shopsZh: [AssistantJSON] = ["咖啡", "日用", "出行", "吃饭", "买买", "玩乐", "健身", "房子", "订阅", "其他"]
        // FX-A 改写（原来断言头里有 `"tz": <时区名>`、`last_receipt` = 固定 8 位短 id）：
        // R2 · L6 `last_receipt` 是整本账里唯一的短 id（`AssistantShortID.unique`）。
        // N1 改写（RULINGS F2-10 / F1-6）：头里又带 `tz`（App 的时区名），不再有 `business_day`（原来断言 == 2026-11-24）。
        let lastShort = try #require(AssistantShortID.unique([receipt.id], context: context)[receipt.id])
        // 第四轮 W7b：界面是中文时多一格 `shops_en`（同一个次序的英文名；自己开的「健身」原样）。
        let shopsEn: [AssistantJSON] = ["Coffee", "Grocery", "Travel", "Food", "Shopping", "Fun", "健身", "Home", "Subs", "Other"]
        let expected: AssistantJSON = [
            "now": "2026-11-24T09:41", "tz": .string(StreetClock.calendar.timeZone.identifier), "weekday": "Tue", "lang": "zh",
            "home_cur": "GBP", "yuan_cur": "CNY", "billing_day": 1, "period": ["2026-11-01", "2026-11-30"], "shops": .array(shopsZh),
            "shops_en": .array(shopsEn), "screen": "keeper", "last_receipt": .string(lastShort),
            "app_sub": "payment_failed", "app_sub_ends": "2026-12-17",
        ]
        #expect(header == expected)
        // 关掉的店（宠物）不在里面
        let shops = header["shops"]?.arrayValue ?? []
        #expect(shops.contains("宠物") == false)
        // 规格 §7.4：约 300 字符；W7b 加了 `shops_en` 那一格（中文界面、十家店约 90 字符），上限从 360 放到 460。
        // W15 加了订阅两格：这一行（中文界面、十家店、带 last_receipt、宽限期那一档最长的两格）2026-11-14 量到 396 字符，460 仍够用、不动。
        // 第五批 W19 加了 `yuan_cur`（稿图数据集里没有四种「元」的小票 ⇒ 主币种英镑时是 CNY）：这一行 2026-11-15 量到 413 字符（+17），460 仍够用、不动。
        let count = header.renderedCount
        #expect(count <= 460, "上下文头 \(count) 字符")
    }

    @Test func headerInEnglishUsesEnglishShopNamesAndDropsAMissingLastReceipt() throws {
        let context = try seeded(lang: "en")
        let header = AssistantContextHeader.make(ctx: ctx(context, lang: "en"), lastReceiptID: UUID())
        #expect(header["lang"]?.stringValue == "en")
        #expect(header["last_receipt"] == nil)
        let shops = header["shops"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(shops.first == "Coffee")
        #expect(shops.contains("Gym"))
        #expect(header["shops_en"] == nil, "英文界面的 shops 本来就是英文名，不再出 shops_en（W7b）")
    }

    /// N1 改写（原名 `headerBeforeFourInTheMorningStillPointsAtYesterdaysBusinessDay`，原来断言 02:30 的 `business_day` == 11-23）：
    /// 过了 0 点就是新的一天，头里只有 `now`，没有 `business_day`。
    @Test func headerAfterMidnightIsTheNewDay() throws {
        let context = try seeded()
        let late = MockupFixture.date(2026, 11, 24, 2, 30)
        let header = AssistantContextHeader.make(ctx: ctx(context, now: late), lastReceiptID: nil)
        #expect(header["now"]?.stringValue == "2026-11-24T02:30")
        #expect(header["business_day"] == nil)
        #expect(header["weekday"]?.stringValue == "Tue")
    }

    @Test func headerPeriodFollowsTheBillingDay() throws {
        let context = try seeded()
        StreetSettings.billingDay = 20
        defer { StreetSettings.billingDay = 1 }
        let header = AssistantContextHeader.make(ctx: ctx(context), lastReceiptID: nil)
        #expect(header["billing_day"]?.intValue == 20)
        let period: AssistantJSON = ["2026-11-20", "2026-12-19"]
        #expect(header["period"] == period)
    }

    // MARK: 静态规则

    @Test func rulesAreTenAtMostAndCarryNothingThatChanges() throws {
        let rules = try #require(AssistantPrompt.rules)
        let numbered = rules.split(separator: "\n").filter { line in
            guard let dot = line.firstIndex(of: ".") else { return false }
            return line[..<dot].allSatisfy(\.isNumber) && line.first?.isNumber == true
        }
        #expect(numbered.count == 10)
        // 前缀里不许有会变的东西：日期、时区、店名
        #expect(rules.range(of: #"20\d\d-\d\d"#, options: .regularExpression) == nil)
        #expect(rules.contains("Europe/") == false)
        #expect(rules.contains("咖啡") == false)
        // 规格 §7.5 的答句预算写进去了
        #expect(rules.contains("about 60 Chinese characters or 30 English words"))
        #expect(rules.contains("about 40 Chinese characters"))
        #expect(rules.contains("about 120 Chinese characters"))
        // 两次读到的是同一串字节（缓存要的）
        let system = try #require(AssistantPrompt.system)
        #expect(system.first?["text"]?.stringValue == rules)
        #expect(rules.hasSuffix("\n") == false)
    }

    // MARK: 工具定义

    @Test func toolDefinitionsSentAtRuntimeAreTheGeneratedFileByteForByte() throws {
        let url = try #require(Bundle(for: AssistantServices.self).url(forResource: AssistantToolCatalog.resourceName, withExtension: "json"))
        let file = try Data(contentsOf: url)
        let definitions = try #require(AssistantToolCatalog.definitions)
        let rendered = definitions.renderedData()
        // 生成脚本写的是同一种规范写法（键排序、无空白）+ 一个换行
        #expect(rendered + Data("\n".utf8) == file)
        // 每个工具、每段说明都是 F4 的文字（不再有 interfaces.json 的原文兜底）
        for tool in definitions.arrayValue ?? [] {
            let text = tool["description"]?.stringValue ?? ""
            #expect(text.count >= 40, "说明太短：\(tool["name"]?.stringValue ?? "?")")
        }
    }
}
