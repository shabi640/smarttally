//
//  HomeCurrencySheet.swift
//  finance · v7 屏幕组 U7（16b「主币种」那一行点开的弹层）
//
//  稿图没画这一张（16b 主币种那行在稿里 data-go 25 日元街；简报定「币种选择弹层：常用在前 + 搜索」）。
//  零件全用设计层：STBottomSheet + STSearchBar + STList / STListRow（弹层配色）+ STNote + 两颗钮。
//  顺序与叫法见 `CurrencyCatalog`。确认 → `SettingsActions.setHomeCurrency`（写 `StreetSettings.homeCurrency` +
//  `settingsChanged(key: "homeCurrency")`）。改主币种只影响新记的默认币种与电力所在的街；旧小票、往期月结单一张不动。
//  本月电力不跟着换币种（£1,200 换成日元不是同一个数）：电力还在旧币种上时底下一行字说清楚，要换就重新设一次。
//  1.1 起（所有者 2026-12-05 题 302 B）：币种列表正下方另起一个框「去 XX 街」（`HomeCurrencyStreetList`），一条别的街一行（过了期的老街也列，
//  数据和设置那行小字同一份 `SettingsFacts.otherStreetCodes`），点了 = 弹层收起、什么都不存（等于「取消」）、切到街区并推出那条街（A29，`HomeCurrencyStreets.visit`）；
//  一条别的街都没有时整块不画；键盘起来（搜币种）时收起、落下再出现（动画同列表缩放的 easeOut 0.25）。
//  这张弹层只有设置页托着（`SettingsPage.showCurrency`）：用户点「主币种」那一行开，掌柜的去处条（D12）带人去设置页后由预填槽 `AssistantPrefill.homeCurrency` 开；
//  两种开法都经 `onClose` 收。
//

import SwiftUI
import SwiftData

struct HomeCurrencySheet: View {
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(\.stEnglish) private var en
    /// 键盘起来时列表 300 → 150（面板 + 键盘 336 才不顶出屏；同 U11 的 53 币种弹层，总控 11-09）。
    @Environment(\.stKeyboardOverlap) private var keyboardOverlap

    @State private var loaded = false
    @State private var home = StreetSettings.homeCurrency
    @State private var selected = StreetSettings.homeCurrency
    @State private var codes: [String] = []
    /// 主币种以外的街（「去 XX 街」那几行；和设置那行小字同一份）。
    @State private var streets: [String] = []
    /// 键盘起来了没（`keyboardOverlap > 0` 的镜像，用 `withAnimation` 改，「去 XX 街」那一块才有出入场的动画）。
    @State private var keyboardUp = false
    @State private var query = ""
    @State private var powerCurrency: String?

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        let shown = codes.filter { CurrencyCatalog.matches($0, query: query) }
        STBottomSheet(title: L("主币种 · 主街的币种", "Main currency", lang),
                      sub: L("现在 \(CurrencyCatalog.title(home)) · 新记的小票默认用它；旧小票、往期月结单一张不动",
                             "Now \(CurrencyCatalog.title(home)) · new receipts default to it; old receipts and statements stay as they are", lang)) {
            STSearchBar(text: $query, placeholder: L("搜币种 · GBP / 日元 / dollar", "Search · GBP / yen / dollar", lang),
                        onClear: { query = "" })
            ScrollView {
                if shown.isEmpty {
                    STNote(L("没有这个币种", "No currency matches", lang), center: true)
                        .padding(.vertical, 12)
                } else {
                    STList {
                        ForEach(shown, id: \.self) { code in row(code) }
                    }
                    .padding(.bottom, 2)
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: keyboardOverlap > 0 ? 150 : 300)
            .animation(.easeOut(duration: 0.25), value: keyboardOverlap)
            .stDefaultMargin(top: 10)
            if HomeCurrencyStreets.shows(streets: streets, keyboardUp: keyboardUp) {
                HomeCurrencyStreetList(streets: streets, lang: lang) { goToStreet($0) }
                    .transition(.opacity)
            }
            if let pc = powerCurrency, pc != selected {
                STNote(L("本月电力还按 \(pc) 算 · 换到新币种要重新设一次", "This month's power stays in \(pc) · set it again to switch", lang),
                       color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("取消", "Cancel", lang), style: .paper, small: true, expand: true) { onClose() }
            STButton(L("就 \(CurrencyCatalog.title(selected))", "Use \(CurrencyCatalog.title(selected))", lang), icon: "check",
                     style: .lime, small: true, expand: true) {
                SettingsActions.setHomeCurrency(selected, context: context)
                if selected != home { AssistantSettingSheets.homeCurrencySaved(selected) }   // 掌柜摆着的那个预览了结（C2）
                onClose()
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            home = StreetSettings.homeCurrency
            selected = home
            codes = CurrencyCatalog.ordered(home: home, streets: StreetEngine.currencies(context: context))
            streets = SettingsFacts.otherStreetCodes(home: home, context: context)
            // 掌柜预选的币种（`propose_setting(home_currency)`，C2）：取走即清；只是先选好，按「就 …」才写。
            if let code = AssistantPrefill.homeCurrency {
                AssistantPrefill.homeCurrency = nil
                if !codes.contains(code) { codes.insert(code, at: 0) }
                selected = code
            }
            powerCurrency = PowerEngine.currentPlan(context: context)?.currencyCode
        }
        .onChange(of: keyboardOverlap, initial: true) { _, now in
            withAnimation(.easeOut(duration: 0.25)) { keyboardUp = now > 0 }
        }
    }

    /// 「去 XX 街」：弹层先收起（什么都不存，等于「取消」），再切到街区推出那条街。
    private func goToStreet(_ code: String) {
        onClose()
        HomeCurrencyStreets.visit(code, router: router)
    }

    private func row(_ code: String) -> some View {
        let name = en ? CurrencyCatalog.nameEn(code) : CurrencyCatalog.nameZh(code)
        let small = code == home ? L("\(name) · 现在", "\(name) · now", lang) : name
        return STListRow(label: CurrencyCatalog.title(code), small: small, cmp: true, onTap: { selected = code }) {
            if code == selected {
                STIcon("check", size: 18, strokeWidth: 2.4)
                    .foregroundStyle(ST.Color.ink)
            } else {
                Color.clear.frame(width: 18, height: 18)
            }
        }
        .accessibilityAddTraits(code == selected ? .isSelected : [])
    }
}
