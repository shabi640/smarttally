//
//  OnboardingStartPage.swift
//  finance · v7 屏幕组 U11 —— 53 新手引导 1 / 4 · 开街（screens.html `53-ob-start`）
//
//  .ob 整页：GUIDE · 1 / 4 · 开街 · 跳过 → 大字「你的钱 / 是一条街」→ 导语 → 三条怎么玩 → CURRENCY · 主街的币种 + 一排币种芯片
//  （「更多」→ 最小的币种弹层，U7 的主币种弹层没合进来）→ 小字 →「换过手机？导入备份 · CSV / JSON」→ dock「开街 · 英镑街」。
//  第三轮 S2a：最底下虚线隔开一行价钱「£2.99 每月 · 首月免费 · …」（没订阅、价钱取到了才有；字按 F8-32 改过，见 `PaywallCopy.onboardingPriceLine`），
//  点它和点「跳过」一样去订阅页（稿图 §3.13 的 53 那一行；订着的人「跳过」照旧直接完成）。
//  · 选币种只改这一页的选择；写进 `StreetSettings.homeCurrency` 只在按「开街」时（写入只在确认之后）。「跳过」不改币种。
//  · 导入备份：系统文件选择器 → `ImportEngine.read` + `preview`（先核一遍，坏的不动库）→ 手机上已经有账就先问一句（恢复 = 清空再导入，
//    回不去）→ `ImportEngine.importBackup` → 成功直接完成引导进街区，掌柜在条上说「导进来了：N 张小票、M 家店。」；
//    失败按 E6 的七档说话（换文件救得了的给「换一个文件」）。CSV 能选上（稿里写着 CSV / JSON），选了 E6 会说「导入要选 JSON 备份」。
//  这一页的三张弹层（币种 / 没导进来 / 换掉现在的账？）壳的 `STSheet` 里没有档：用设计层的 `STSheetHost` 就地盖在这一页上
//  （这一步壳不摆竖栏和掌柜条，整页就是这一页）。
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct OnboardingStartPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context

    @Environment(\.stEnglish) private var en

    @State private var choice = OnboardingCurrencyChoice.initial()
    @State private var sheet: StartSheet?
    /// 关的时候 `sheet` 已经是 nil，滑下去那 220ms 还得画它（同壳的 `lastSheet`）。
    @State private var lastSheet: StartSheet?
    @State private var picking = false
    /// 等「换掉」确认的那份备份。
    @State private var pendingBackup: Data?

    enum StartSheet: Equatable {
        case currency
        case importFailed(ImportEngine.Failure)
        case replace(phone: Int, receipts: Int, shops: Int)
    }

    var body: some View {
        OnboardingObPage {
            OnboardingStartContent(choice: choice,
                                   price: PaywallCopy.onboardingPriceLine(SubscriptionCenter.shared.snapshot,
                                                                          lang: en ? "en" : "zh-Hans"),
                                   onSkip: leaveGuide,
                                   onChip: tapChip,
                                   onImport: { picking = true },
                                   onPrice: { OnboardingProgress.priceLineTapped(router: router, context: context) })
        } dock: {
            STButton(OnboardingCopy.openButton(choice.selected), icon: "store", style: .lime, expand: true) {
                OnboardingProgress.openStreet(currency: choice.selected, router: router, context: context)
            }
        }
        .overlay {
            STSheetHost(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { closeSheet() } })) {
                if let s = sheet ?? lastSheet { sheetView(s) }
            }
        }
        .onChange(of: sheet) { _, s in if let s { lastSheet = s } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .commaSeparatedText, .plainText],
                      allowsMultipleSelection: false) { picked($0) }
        #if DEBUG
        .onAppear { openDebugSheet() }
        #endif
    }

    #if DEBUG
    /// 实拍用（DEBUG）：`-v7U11Sheet currency | failed | replace` 一进来就把那张弹层开出来（脚本点不到「更多」和文件选择器；同 U3 的 `-v7U3Pick`）。
    private func openDebugSheet() {
        switch UserDefaults.standard.string(forKey: "v7U11Sheet") {
        case "currency": sheet = .currency
        case "failed": sheet = .importFailed(.csvNotSupported)
        case "replace":
            let phone = StreetEngine.allReceiptCount(context: context)
            sheet = .replace(phone: phone, receipts: phone, shops: ShopsEngine.allShops(context: context).count)
        default: break
        }
    }
    #endif

    /// 「跳过」（稿图 §3.13；第一次打开、没订阅的人去 99，别的直接完成 —— RULINGS F9-54）。不改币种（同原来的「跳过」）。
    /// 底下那一行价钱另走 `OnboardingProgress.priceLineTapped`：那是用户自己点的价钱，不是走完 / 跳过，照 S2a 原样去订阅页。
    private func leaveGuide() {
        OnboardingProgress.leaveGuide(router: router, context: context)
    }

    // MARK: - 币种

    private func tapChip(_ item: STFilterItem) {
        if item.id == OnboardingCurrencyChoice.moreID {
            sheet = .currency
        } else {
            choice.selected = item.id
        }
    }

    // MARK: - 弹层

    @ViewBuilder
    private func sheetView(_ s: StartSheet) -> some View {
        switch s {
        case .currency:
            OnboardingCurrencySheet(selected: choice.selected,
                                    onPick: { choice.selected = $0; closeSheet() },
                                    onCancel: closeSheet)
        case .importFailed(let failure):
            let copy = OnboardingCopy.importFailed()
            STBottomSheet(title: copy.title, sub: ImportEngine.message(for: failure)) {
                EmptyView()
            } buttons: {
                if ImportEngine.canRetryPick(failure) {
                    STButton(copy.retry, style: .paper, small: true, expand: true) { closeSheet(); picking = true }
                }
                STButton(copy.ok, style: .lime, small: true, expand: true) { closeSheet() }
            }
        case .replace(let phone, let receipts, let shops):
            let copy = OnboardingCopy.importReplace(phoneReceipts: phone, backupReceipts: receipts, backupShops: shops)
            STBottomSheet(title: copy.title, sub: copy.sub) {
                EmptyView()
            } buttons: {
                STButton(copy.cancel, style: .paper, small: true, expand: true) { closeSheet() }
                STButton(copy.replace, style: .orange, small: true, expand: true) {
                    let data = pendingBackup
                    closeSheet()
                    if let data { restore(data) }
                }
            }
        }
    }

    private func closeSheet() {
        sheet = nil
        pendingBackup = nil
    }

    // MARK: - 导入备份

    private func picked(_ result: Result<[URL], Error>) {
        let url: URL
        switch result {
        case .success(let urls):
            guard let first = urls.first else { return }
            url = first
        case .failure(let error):
            if (error as? CocoaError)?.code == .userCancelled { return }
            sheet = .importFailed(.unreadable)
            return
        }
        do {
            let data = try ImportEngine.read(url: url)
            let backup = try ImportEngine.preview(data)
            let phone = StreetEngine.allReceiptCount(context: context)
            if OnboardingImport.needsConfirm(phoneReceipts: phone) {
                pendingBackup = data
                sheet = .replace(phone: phone, receipts: backup.counts.transactions, shops: backup.counts.categories)
            } else {
                restore(data)
            }
        } catch {
            sheet = .importFailed(OnboardingImport.failure(error))
        }
    }

    private func restore(_ data: Data) {
        do {
            let counts = try ImportEngine.importBackup(data, context: context)
            OnboardingProgress.finish(router: router, context: context)
            bridge.say(ImportEngine.successMessage(counts))
        } catch {
            sheet = .importFailed(OnboardingImport.failure(error))
        }
    }
}

/// 导入备份的两条判定（单测）。
enum OnboardingImport {
    /// 手机上已经有账（任何一行）⇒ 先问「换掉现在的账？」；新装的手机直接导。
    static func needsConfirm(phoneReceipts: Int) -> Bool { phoneReceipts > 0 }

    /// 底下的错误 → E6 的七档（`ImportEngine` 已经分好档的原样用；别的当「存不进去」，不拼系统的英文错误）。
    static func failure(_ error: Error) -> ImportEngine.Failure {
        (error as? ImportEngine.Failure) ?? .saveFailed
    }
}

/// 53 的内容（拆成单独的视图：类型深度别全压在一个 body 上）。
private struct OnboardingStartContent: View {
    let choice: OnboardingCurrencyChoice
    /// 底下那一行价钱（第三轮 S2a）；订着的人、价钱没取到 = nil，不画。
    var price: (price: String, text: String)?
    var onSkip: () -> Void
    var onChip: (STFilterItem) -> Void
    var onImport: () -> Void
    var onPrice: () -> Void

    var body: some View {
        let title = OnboardingCopy.startTitle()
        let link = OnboardingCopy.importLink()
        STFlow {
            STGuideBar(step: OnboardingStep.start.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.start), onSkip: onSkip)
            STObTitle(title.text, bold: title.bold)
            STObLead(OnboardingCopy.startLead())
            STObSteps {
                ForEach(OnboardingCopy.startSteps(), id: \.icon) { s in
                    STObStep(icon: s.icon, title: s.title, sub: s.sub)
                }
            }
            STObKicker(OnboardingCopy.currencyKicker())
            STFilters(items: choice.items(), selected: [choice.selected], onSelect: onChip)
            STNote(OnboardingCopy.currencyNote())
            STObLink(prefix: link.prefix, link: link.link, suffix: link.suffix, action: onImport)
            if let price {
                OnboardingPriceLine(price: price.price, text: price.text, action: onPrice)
            }
        }
    }
}

/// 53 最底下那一行（kit.css 订阅那一节「53 开街：价钱先说在前头」）：
/// .ob .price { margin-top: 14px; padding-top: 12px; border-top: 2px dashed --line; display: flex; align-items: baseline;
///              justify-content: center; gap: 10px }      英文：margin-top 8、padding-top 8
/// .ob .price b { font: 400 22px/1 Anton; color: --ink; letter-spacing: .02em }
/// .ob .price span { font: 400 10px/1.5 mono; color: --ink-2; letter-spacing: .04em }
/// 价钱是 StoreKit 给的写法（快照）；点了去订阅页（稿图 §3.13「价钱那一行 → 99」）。
private struct OnboardingPriceLine: View {
    let price: String
    let text: String
    var action: () -> Void

    @Environment(\.stEnglish) private var en

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                STDashLine(color: ST.Color.line, width: 2)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: price)
                        .stType(.display(22, lh: 1, em: 0.02))
                        .foregroundStyle(ST.Color.ink)
                        .fixedSize()
                    Text(verbatim: text)
                        .stType(.mono(10, lh: 1.5, em: 0.04))
                        .foregroundStyle(ST.Color.ink2)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, en ? 8 : 12)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .stDefaultMargin(top: en ? 8 : 14)
    }
}
