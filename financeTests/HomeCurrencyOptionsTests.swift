//
//  HomeCurrencyOptionsTests.swift
//  financeTests
//
//  钉住一条不变量：**`HomeCurrency.options(...)` 里永远有用户此刻的主币种**
//  （`finance/DraftEditSession.swift` 的 `HomeCurrency.options(recentlyUsed:defaults:)`）。
//
//  为什么这条值得单独钉：这份名单**同时**是三处 Picker 的 tag 表
//  （设置页「主要币种」、新建周期账的币种栏、以及 AI 那格的 anyOf 词表）。
//  SwiftUI 的 Picker 在 `selection` 找不到匹配 tag 时**渲染成空白**且选不回来 ——
//  这一条本仓已经用交易表单栽过一次（`AddTransactionFormView.buildCurrencyChoices`
//  上那块碑：草稿里是 PLN 时选中项显示为空，保存时静默串成别的币种）。
//
//  修之前名单的第一颗种子是 `systemDefault`（**设备地区**币种），不是 `current`
//  （**用户设定的主币种**）。两者在两条现实路径上会分家，而分家的那一刻正好就是
//  「主币种是个冷门码」的那些人：
//    · 首启时选了本地币（瑞典 SEK / 波兰 PLN / 瑞士 CHF），之后改设备地区 ——
//      币种是**刻意钉盘不跟着漂**的（`ContentView` 首启屏那段注释就是这条裁定），
//      于是 systemDefault 换了人，老值还钉着，名单里再没有它；
//    · 靠「最近用过」进的名单：那份名单是**最近 200 笔的前 4**，多记几笔别的币种就掉出去。
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)` + 收尾 remove）——
//     测试绝不碰 `UserDefaults.standard`（本仓三处碑文）。这也是 `options` 带
//     `defaults:` 形参的唯一理由：没有它，这个函数会偷偷读 `.standard`，测不了。
//  ⚠️ 断言刻意**不写死** "GBP"：`systemDefault` 跟跑测试那台机器的 `Locale` 走，
//     写死就是把开发机的地区偷偷编进期望值。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "HomeCurrencyOptionsTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func dropDefaults(_ defaults: UserDefaults) {
    defaults.removeObject(forKey: HomeCurrency.storageKey)
}

/// `options` 里那六个硬编码常见码 —— 逐字来自 `HomeCurrency.options` 的种子。
private let commonCodes = ["GBP", "CNY", "EUR", "USD", "HKD", "JPY"]

/// 一个**合法但既不是本机设备地区币、也不在硬编码六项里**的 ISO 码。
/// 这正是「会触发失效模式」的输入：修之前它进不了名单。
private var exoticCode: String? {
    ["SEK", "PLN", "CHF", "NOK", "THB"].first {
        $0 != HomeCurrency.systemDefault && !commonCodes.contains($0)
    }
}

@Suite("主币种选项 · 名单里永远有当前值")
struct HomeCurrencyOptionsTests {

    @Test("主币种落在「最近用过 + 常见六项」之外时，它仍然排在选项第一位")
    func storedHomeCurrencyLeadsTheOptions() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let exotic = try #require(exoticCode)   // 本机 Locale 不该把这五个全占掉

        #expect(HomeCurrency.set(exotic, defaults))
        // 「最近用过」里**没有** exotic —— 靠它兜底是运气，不是设计。
        let options = HomeCurrency.options(recentlyUsed: ["GBP", "EUR", "USD", "CNY"],
                                           defaults: defaults)

        #expect(options.first == exotic)
        #expect(options.contains(HomeCurrency.current(defaults)))
        // 常见六项一个都没被挤掉（这次修的是「多一项」，不是「换一批」）。
        for code in commonCodes { #expect(options.contains(code)) }
    }

    @Test("设备地区漂走之后，钉盘的主币种照旧在名单里")
    func optionsSurviveARegionChange() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let exotic = try #require(exoticCode)
        #expect(HomeCurrency.set(exotic, defaults))

        // 三种「最近用过」入参（含空）都必须含当前值 —— 修之前这三种全是 false。
        for recents in [[], ["USD"], ["USD", "EUR"]] as [[String]] {
            let options = HomeCurrency.options(recentlyUsed: recents, defaults: defaults)
            #expect(options.contains(exotic), "recentlyUsed=\(recents) 时名单里没有主币种")
        }
    }

    @Test("阴性对照：主币种 == 设备地区币时名单不变长，也不出现重复项")
    func cleanCaseAddsNothing() {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        #expect(HomeCurrency.set(HomeCurrency.systemDefault, defaults))

        let options = HomeCurrency.options(recentlyUsed: ["EUR"], defaults: defaults)
        #expect(options.first == HomeCurrency.systemDefault)
        #expect(Set(options).count == options.count)
        // 这一格就是这条账一直没被抓到的原因：干净输入下修前修后逐字节相同（探针实测）。
        // 期望值按 `options` 的种子顺序现拼（⛔ 别写死码表：systemDefault 跟本机 Locale 走）。
        #expect(options == [HomeCurrency.systemDefault].appendingMissing(["EUR"] + commonCodes))
    }

    @Test("键没写过（全新安装）时首项是设备地区币，且名单合法")
    func unwrittenKeyFallsBackToSystemDefault() {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }

        let options = HomeCurrency.options(defaults: defaults)
        #expect(options.first == HomeCurrency.systemDefault)
        #expect(options.allSatisfy { DraftAudit.isKnownCurrencyCode($0) })
    }

    @Test("存量脏码不进名单，名单里是回落之后那个合法码")
    func dirtyStoredCodeNeverReachesTheOptions() {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        // ⚠️ 绕过 `HomeCurrency.set`（它自带脏码闸）——模拟老版本裸写 UserDefaults 留下的值。
        defaults.set("XQZ", forKey: HomeCurrency.storageKey)

        let options = HomeCurrency.options(defaults: defaults)
        #expect(!options.contains("XQZ"))
        #expect(options.contains(HomeCurrency.current(defaults)))
        #expect(options.allSatisfy { DraftAudit.isKnownCurrencyCode($0) })
    }
}

private extension Array where Element == String {
    /// 期望值拼装小工具：把还没出现过的码按顺序接在后面（与 `options` 的去重同口径）。
    func appendingMissing(_ others: [String]) -> [String] {
        var out = self
        for code in others where !out.contains(code) { out.append(code) }
        return out
    }
}
