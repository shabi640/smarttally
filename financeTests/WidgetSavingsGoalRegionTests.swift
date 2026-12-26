import Foundation
import Testing
@testable import finance

struct WidgetSavingsGoalRegionTests {
    private func fields(goal: Double? = 2_000,
                        deposits: [(currency: String, total: Double)] = [],
                        budget: WidgetModuleSnapshot.BudgetBasis? = nil,
                        on: Bool = true) -> WidgetModuleSnapshot.Fields {
        WidgetModuleSnapshot.fields(savingsGoalOn: on, goal: goal, deposits: deposits,
            mainCurrency: "GBP", budget: budget, expenseClaimsOn: true, outstandingClaimCount: 3)
    }

    private func snapshot(_ goal: OverviewWidgetSnapshot.SavingsGoalState?) -> OverviewWidgetSnapshot {
        OverviewWidgetSnapshot(monthStart: Date(timeIntervalSinceReferenceDate: 800_000_000),
            monthEnd: Date(timeIntervalSinceReferenceDate: 900_000_000),
            writtenAt: Date(timeIntervalSinceReferenceDate: 814_000_000),
            language: "en", displayCurrency: "GBP", state: .single,
            totals: [.init(currency: "GBP", total: 1_234.5)], convertedTotal: nil,
            rateDay: nil, txCount: 1, ledgerTxCount: 5, last7Days: nil,
            previousSameSpanTotal: nil, monthlyBudget: 5_000, periodLabel: nil,
            savingsGoalLine: nil, savingsGoal: goal, outstandingClaimCount: 3,
            recentMonths: [100, 200], barsApprox: true)
    }

    private func formatter(_ locale: String) -> (Double, String) -> String {
        { value, code in
            MoneyFormatter.string(value, code: code,
                using: MoneyFormatter.makeFormatter(code: code, locale: Locale(identifier: locale)))
        }
    }

    @Test("快照保存原始目标值；地区改变后主金额及两个目标金额统一使用读取地区")
    func newSnapshotFormatsOnlyAtTheReader() throws {
        let modules = fields(deposits: [("GBP", 300)])
        let original = snapshot(modules.savingsGoal)
        let data = try JSONEncoder().encode(original)
        let stored = String(decoding: data, as: UTF8.self)
        #expect(!stored.contains("£"))
        #expect(!stored.contains("put aside"))
        let loaded = try JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
        #expect(loaded == original)
        #expect(loaded.savingsGoalLine == nil)
        for (appRegion, widgetRegion) in [("en_GB", "de_DE"), ("en_PT", "en_GB"), ("fr_FR", "en_US")] {
            let app = formatter(appRegion)
            let widget = formatter(widgetRegion)
            let primary = widget(loaded.totals[0].total, loaded.totals[0].currency)
            let line = try #require(loaded.savingsGoalText(using: widget))
            #expect(primary == widget(1_234.5, "GBP"))
            #expect(line == "\(widget(300, "GBP")) put aside · goal \(widget(2_000, "GBP"))")
            #expect(line != "\(app(300, "GBP")) put aside · goal \(app(2_000, "GBP"))")
        }
    }

    @Test("档位由App唯一裁定：真存入、零态、负存入、预算负结余及够到线")
    func businessModesKeepTheirExistingBasis() {
        #expect(fields(deposits: [("GBP", 300), ("EUR", 900)]).savingsGoal
            == .deposited(total: 300, goal: 2_000, currency: "GBP"))
        #expect(fields().savingsGoal == .deposited(total: 0, goal: 2_000, currency: "GBP"))
        #expect(fields(deposits: [("GBP", -40)],
            budget: .init(surplus: 640, currency: "GBP", approx: false)).savingsGoal
            == .toGo(amount: 1_360, currency: "GBP", approximate: false))
        #expect(fields(budget: .init(surplus: -1_234.5, currency: "EUR", approx: true)).savingsGoal
            == .toGo(amount: 3_234.5, currency: "EUR", approximate: true))
        #expect(fields(budget: .init(surplus: 3_456.75, currency: "GBP", approx: false)).savingsGoal
            == .covered(amount: 1_456.75, currency: "GBP", approximate: false))
        #expect(fields(budget: .init(surplus: 2_000, currency: "GBP", approx: false)).savingsGoal
            == .covered(amount: 0, currency: "GBP", approximate: false))
    }

    @Test("模块关闭、目标未设或只有外币存入的隐藏态不伪造零")
    func hiddenModesDoNotFabricateData() {
        for value in [fields(on: false), fields(goal: nil), fields(deposits: [("USD", 500)])] {
            #expect(value.savingsGoal == nil)
            #expect(snapshot(value.savingsGoal).savingsGoalText() == nil)
            #expect(value.outstandingClaimCount == 3)
        }
    }

    @Test("镜像保留approx语义；读取时只摘记号，真存入与开关无关")
    func approximationIsAReaderPreference() throws {
        let raw = try #require(fields(budget: .init(surplus: -1_234.5,
            currency: "GBP", approx: true)).savingsGoal)
        let loaded = try JSONDecoder().decode(OverviewWidgetSnapshot.self,
            from: JSONEncoder().encode(snapshot(raw)))
        let money = formatter("de_DE")
        let on = try #require(loaded.savingsGoalText(marksApprox: true, using: money))
        let off = try #require(loaded.savingsGoalText(marksApprox: false, using: money))
        #expect(on.contains("≈"))
        #expect(!off.contains("≈"))
        #expect(ApproxSymbol.strippingMarks(on) == off)
        #expect(off.contains(money(3_234.5, "GBP")))
        #expect(loaded.savingsGoal == raw)
        let deposited = snapshot(fields(deposits: [("GBP", 300)]).savingsGoal)
        #expect(deposited.savingsGoalText(marksApprox: true, using: money)
            == deposited.savingsGoalText(marksApprox: false, using: money))
    }

    @Test("旧JSON保留主金额、预算与既有状态；预渲染目标句不解析或当零显示")
    func legacySnapshotRemainsReadableWithoutGuessing() throws {
        let original = snapshot(nil)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        json["version"] = 9
        json["savingsGoalLine"] = "£300.00 put aside · goal £2,000.00"
        json.removeValue(forKey: "savingsGoal")
        let loaded = try JSONDecoder().decode(OverviewWidgetSnapshot.self,
            from: JSONSerialization.data(withJSONObject: json))
        #expect(loaded.version == 9)
        #expect(loaded.totals == original.totals)
        #expect(loaded.monthlyBudget == original.monthlyBudget)
        #expect(loaded.barsApprox == original.barsApprox)
        #expect(loaded.outstandingClaimCount == original.outstandingClaimCount)
        #expect(loaded.savingsGoalLine == "£300.00 put aside · goal £2,000.00")
        #expect(loaded.savingsGoal == nil)
        #expect(loaded.savingsGoalText(using: formatter("de_DE")) == nil)
    }

    @Test("新可选字段未知、部分缺失或类型错误时只隐藏目标行，不废掉整份缓存")
    func malformedOptionalGoalDoesNotInvalidateTheSnapshot() throws {
        let original = snapshot(nil)
        let invalid: [Any] = [NSNull(), "not a state", ["futureMode": ["amount": 5]],
            ["deposited": ["total": 300, "currency": "GBP"]],
            ["toGo": ["amount": 20, "currency": "GBP"]],
            ["covered": ["amount": "twenty", "currency": "GBP", "approximate": false]]]
        for value in invalid {
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
            json["savingsGoal"] = value
            let loaded = try JSONDecoder().decode(OverviewWidgetSnapshot.self,
                from: JSONSerialization.data(withJSONObject: json))
            #expect(loaded.totals == original.totals)
            #expect(loaded.monthlyBudget == 5_000)
            #expect(loaded.barsApprox == true)
            #expect(loaded.savingsGoal == nil)
            #expect(loaded.savingsGoalText() == nil)
        }
    }
}
