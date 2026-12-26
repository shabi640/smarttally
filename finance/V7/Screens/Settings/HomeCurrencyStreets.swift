//
//  HomeCurrencyStreets.swift
//  finance · v7 屏幕组 U7（E5 主币种弹层里「去别的街」那一块）
//
//  所有者 2026-12-05 题 302 B「都按推荐」：设置「主币种」那一行（小字写着「日元街 1 条」）仍开换主币种的弹层（E5），
//  E5 里币种列表正下方另起一个框，一条别的街一行（「去日元街」），点了去那条街（A29）。
//  · 摆哪些：和设置那行小字同一份（`SettingsFacts.otherStreetCodes`：`StreetEngine.currencies` 去掉主币种，按每条街第一张小票的日子、早的在上），
//    条数不设上限；过了期的老街和这一期的街不区分、不加字。一条都没有 = 这一块整个不画。
//  · 正在搜币种、键盘起来时这一块收起来（列表那时从 300 缩到 150，再多一行会顶出屏），键盘落下再出现。
//  · 点了以后：弹层收起、什么都不存（等于按了「取消」），切到街区那一栏并推出那条街（A29）——
//    和掌柜去处条（D12）带人去日元街同一条路（`router.go(.street)` + `router.push(.street(currency:))`，见 `AssistantPresenter.go`）。
//    街区那一栏原来压着的页不动；最上面已经是这条街时只切过去、不再叠一页。
//  去哪、摆不摆是纯函数（`HomeCurrencyStreets`，单测钉）；框本身是 `HomeCurrencyStreetList`（样子照 A26「去改那一条」`IncomeRepeatClash`：`STList { STListRow }`，上边距 10）。
//

import SwiftUI

enum HomeCurrencyStreets {

    /// 一行的字：「去日元街」/ "Go to the yen street"（街名同设置那行小字：`CurrencyCatalog.streetZh` / `shortNameEn`）。
    static func title(_ code: String, lang: String) -> String {
        L("去\(CurrencyCatalog.streetZh(code))", "Go to the \(CurrencyCatalog.shortNameEn(code)) street", lang)
    }

    /// 这一块画不画：有别的街、且键盘没起来（键盘起来时列表从 300 缩到 150，再多一块会顶出屏）。
    static func shows(streets: [String], keyboardUp: Bool) -> Bool {
        !streets.isEmpty && !keyboardUp
    }

    /// 点了「去 XX 街」之后路由怎么动（弹层由调用方先收起）：切到街区那一栏；街区那一栏原来压着的页不动；
    /// 最上面已经是这条街时不再叠一页，否则推出 `.street(currency:)`（A29）。
    @MainActor
    static func visit(_ code: String, router: AppRouter) {
        let route = STRoute.street(currency: CurrencyCatalog.normalized(code))
        router.go(.street)
        if router.path.last != route { router.push(route) }
    }
}

/// 币种列表下面那个框：一条街一行，右边的灰色「›」是 `STListRow` 自带的；不加小标题、不加小字。
struct HomeCurrencyStreetList: View {
    let streets: [String]
    let lang: String
    var onGo: (String) -> Void

    var body: some View {
        STList {
            ForEach(streets, id: \.self) { code in
                STListRow(label: HomeCurrencyStreets.title(code, lang: lang), cmp: true, onTap: { onGo(code) })
            }
        }
        .stMargin(top: 10)
    }
}
