//
//  OnboardingStartPage.swift
//  finance · v7 屏幕组 U11 —— 53 新手引导 1 / 4 · 开街（screens.html `53-ob-start`）
//
//  .ob 整页：GUIDE · 1 / 4 · 开街 · 跳过 → 大字「你的钱 / 是一条街」→ 导语 → 三条怎么玩 → CURRENCY · 主街的币种 + 一排币种芯片
//  （「更多」→ 最小的币种弹层，U7 的主币种弹层没合进来）→ 小字 →「换过手机？导入备份 · CSV / JSON」→ dock「开街 · 英镑街」。
//  第三轮 S2a：最底下虚线隔开一行价钱「£2.99 每月 · 首月免费 · …」（没订阅、价钱取到了才有；字按 F8-32 改过，见 `PaywallCopy.onboardingPriceLine`），
//  点它和点「跳过」一样去订阅页（稿图 §3.13 的 53 那一行；订着的人「跳过」照旧直接完成）。
//  下一版 · 小屏 144 ①（设计 DA §1 144 + D1 Q4，所有者已点头）：这一行「贴住」大钮 —— 放得下就停在原位（402 一个像素不动），原位沉到大钮顶上方 16 以内时停在大钮顶上方 16，
//  配订阅页那一套底托（页面色从虚线上方 8 起铺到底，上沿 18 点渐隐），内容从它后面滑过去（做法见 `OnboardingStickyPrice`）；SE / iPhone 16 上价钱不再藏在大钮后面。
//  小屏第二轮 W8 件 2（设计 D2 第 3 条）：英文价钱行比 SE 的内容宽（360.5 对 343）时，右边小字只在「 · 」处折成两行、整行仍居中（`OnboardingPriceText`）；402 不变。
//  · 选币种只改这一页的选择；写进 `StreetSettings.homeCurrency` 只在按「开街」时（写入只在确认之后）。「跳过」不改币种。
//  · 导入备份：系统文件选择器 → `ImportEngine.read` + `preview`（先核一遍，坏的不动库）→ 手机上已经有账就先问一句（恢复 = 清空再导入，
//    回不去）→ `ImportEngine.importBackup` → 成功直接完成引导进街区，掌柜在条上说「导进来了：N 张小票、M 家店。」；
//    失败按 E6 的七档说话（换文件救得了的给「换一个文件」）。CSV 能选上（稿里写着 CSV / JSON），选了 E6 会说「导入要选 JSON 备份」。
//    ⭐ 账本没打开（`LedgerStoreHealth.isDegraded`，选好文件那一刻定）时，上面那条路导进去也存不住，所以改走「设置 › 从备份恢复」那一套
//    （`RestoreBackupController`，所有者 2026-12-06 答题 431 = A）：确认「用这份备份重建账本？」→ 重建 → 重建好了 / 这回账本打得开了 / 没重建成；
//    选到坏文件 / CSV 摆恢复页那张「没导进来」（字和钮同上面那张）。弹层的字和画法都是恢复页的（`RestoreSheetFaceView`，这里不另写一份）。
//    重建成功之后这一趟不能再写：再点「导入备份」不开文件选择器、再摆一次「重建好了」（`RestoreBackupController.presentRebuiltAgainIfLocked`）；
//    重建不进街区、不完成引导（要完全退出再打开）。账本好好的时候这一页的导入照原样，只多一步：成功之后当场把启动 / 回前台那一串维护跑一遍
//    （`OnboardingImport.replaceLedger` → `StreetMaintenance.runAfterLedgerReplaced`，同恢复页「换掉」成功之后；2026-12-06 补，原来要等下次回前台）。
//  这一页的三张弹层（币种 / 没导进来 / 换掉现在的账？）壳的 `STSheet` 里没有档：用设计层的 `STSheetHost` 就地盖在这一页上
//  （这一步壳不摆竖栏和掌柜条，整页就是这一页）。
//  Duo 撑满两格（稿图 175）时这三张弹层的面板只占折痕右边那一半、不跨折痕，暗幕盖整块屏（左半另铺一层，`OnboardingSpanSheetLayer`，选择题 122）。
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct OnboardingStartPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context

    @Environment(\.stEnglish) private var en
    @Environment(\.stPane) private var pane

    @State private var choice = OnboardingCurrencyChoice.initial()
    @State private var sheet: StartSheet?
    /// 关的时候 `sheet` 已经是 nil，滑下去那 220ms 还得画它（同壳的 `lastSheet`）。
    @State private var lastSheet: StartSheet?
    @State private var picking = false
    /// 等「换掉」确认的那份备份。
    @State private var pendingBackup: Data?
    /// 账本没打开时的「导入备份」：状态和动作都是恢复页那只控制器的（只在 `picked` / `tapImport` 里碰它；账本好好的时候它闲着）。不吃恢复页的稿图摆位。
    @State private var ledgerRestore = RestoreBackupController(usesMockupState: false)
    /// 价钱行贴住大钮（小屏 144 ①）：滚动内容里那一份价钱行的底、大钮的顶（都是屏幕上的 y），各自量了写进来。
    /// 滚动里那份的底比「大钮顶 − 16」还低 = 它原来的位置沉到大钮顶上方 16 以内了 ⇒ 贴住：钉在大钮上方的那份出现（连底托），滚动里那份藏起来（占着位，页面高度不变）。
    @State private var priceFlowBottom: CGFloat = 0
    @State private var dockTop: CGFloat = 0

    enum StartSheet: Equatable {
        case currency
        case importFailed(ImportEngine.Failure)
        case replace(phone: Int, receipts: Int, shops: Int)
        /// 账本没打开：恢复页那一套的弹层（确认重建 / 三种结局 / 没导进来），跟着 `ledgerRestore.sheet` 走。
        case restore(RestoreBackupController.Sheet)
    }

    private var lang: String { en ? "en" : "zh-Hans" }

    /// 贴住了吗（判法见 `OnboardingPriceStick`）。
    private var priceStuck: Bool { OnboardingPriceStick.isStuck(flowBottom: priceFlowBottom, dockTop: dockTop) }

    var body: some View {
        pageBody
            .overlay {
                // 按族分支（契约 §5 第 3 条：`.phone` 一支、其余一支）：手机那一支就是原来的那几行；
                // Duo 那一支换成 `OnboardingSpanSheetLayer`（宿主还是那个 `STSheetHost`）：撑满两格（`.span`）时宿主只占折痕右缘到页面右边、
                // 面板不跨折痕，左半另铺同色暗幕，一格 / 竖着时只是参数不同（所有者选择题 122）。族在进程里粘住，开合不会换这个分支。
                // Duo 上宿主要铺到条那一列（暗幕连条一起压暗），面板由 `STSheetHost` 自己让开条宽一次（契约 §4）：`OnboardingSpanSheetLayer` 里横向忽略 container 安全区
                // （导航栈里的页拿到的是窗口的真安全区，竖条那一边 84，宿主不忽略的话框已经被让掉 84、面板再让 84 就多让一份，同 `NewShopPage` 那两个宿主）。
                if pane.kind == .phone {
                    STSheetHost(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { closeSheet() } })) {
                        if let s = sheet ?? lastSheet { sheetView(s) }
                    }
                } else {
                    OnboardingSpanSheetLayer(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { closeSheet() } })) {
                        if let s = sheet ?? lastSheet { sheetView(s) }
                    }
                }
            }
            .onChange(of: sheet) { _, s in if let s { lastSheet = s } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .commaSeparatedText, .plainText],
                          allowsMultipleSelection: false) { picked($0) }
            #if DEBUG
            .onAppear { openDebugSheet() }
            #endif
    }

    /// 页面本体：撑满两格（Duo 内屏横着，`stPane.kind == .span`）走稿图 175 的两半排法，别的（手机、Duo 一格、内屏竖着）是原来的整页（`stackedPage`，价钱行贴大钮那套也在里面）。
    /// 状态（选的币种、弹层、文件选择器、等确认的备份、账本没打开时的恢复控制器）都在这个结构体身上，两支共用 —— 只有下面那一层视图树按 kind 分，
    /// 换样子（开合）时丢的只有整页那个 ScrollView 的滚动位置（这一页内容短，回到顶上可以接受）。
    @ViewBuilder private var pageBody: some View {
        if pane.kind == .span {
            spanPage
        } else {
            stackedPage
        }
    }

    /// 手机的整页（原来的 `body` 里那一段，一个字没动）；Duo 一格 / 内屏竖着也走它。
    @ViewBuilder private var stackedPage: some View {
        let price = PaywallCopy.onboardingPriceLine(SubscriptionCenter.shared.snapshot, lang: en ? "en" : "zh-Hans")
        OnboardingObPage {
            OnboardingStartContent(choice: choice,
                                   price: price,
                                   onSkip: leaveGuide,
                                   onChip: tapChip,
                                   onImport: tapImport,
                                   onPrice: tapPrice,
                                   priceStuck: priceStuck,
                                   onPriceBottom: { priceFlowBottom = $0 })
        } dock: {
            STButton(OnboardingCopy.openButton(choice.selected), icon: "store", style: .lime, expand: true, fitting: []) {
                OnboardingProgress.openStreet(currency: choice.selected, router: router, context: context)
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { dockTop = $0 }
        } pinned: {
            OnboardingStickyPrice(price: price, stuck: priceStuck, action: tapPrice)
        }
    }

    /// 稿图 175：左半 = 顶条 + 大标题 + 导语 + 价钱（靠左）；右半 = 三件事 + 选币种 + 小字 + 导入备份，底下钉「开街」大钮。
    /// 价钱和导入备份走的是和整页同一批动作（`tapPrice` / `tapImport`），所以账本没打开时的重建、导入失败那几张弹层这里也一样（弹层在 `body` 的 overlay 里，两支共用）。
    /// 价钱行贴大钮（小屏 144，`OnboardingStickyPrice`）这里不接，也不用接：稿图 175（和盖在它上面的 228 / 229 / 235）里价钱在左半、紧跟在导语底下（y 约 262–285 pt），
    /// 大钮在右半最底下（y 约 592–645 pt），两个在不同的列、各自一个 ScrollView，价钱不可能沉到大钮后面；贴住这套是单列整页（`stackedPage`）里价钱落在大钮后面时才用的。
    /// 导入失败（稿图 235）、换掉现在的账（229）、选币种（228）三张弹层两支共用 `body` 里那一层宿主，「导入备份」两支都走 `tapImport`（右半的 `STObLink` 传的就是它）。
    @ViewBuilder private var spanPage: some View {
        let title = OnboardingCopy.startTitle()
        let lead = OnboardingCopy.startLead()
        let price = PaywallCopy.onboardingPriceLine(SubscriptionCenter.shared.snapshot, lang: en ? "en" : "zh-Hans")
        OnboardingSpanScaffold(bottom: .dock) {
            STGuideBar(step: OnboardingStep.start.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.start), onSkip: leaveGuide)
            STObTitle(title.text, bold: title.bold)
                .stMargin(top: OnboardingSpanMetrics.titleTop)
            STObLead(lead)
            if let price {
                OnboardingPriceLine(price: price.price, text: price.text, leading: true, action: tapPrice)
            }
        } right: {
            spanRight
        } dock: {
            STButton(OnboardingCopy.openButton(choice.selected), icon: "store", style: .lime, expand: true, fitting: []) {
                OnboardingProgress.openStreet(currency: choice.selected, router: router, context: context)
            }
        }
    }

    @ViewBuilder private var spanRight: some View {
        let link = OnboardingCopy.importLink()
        STObSteps {
            ForEach(OnboardingCopy.startSteps(), id: \.icon) { s in
                STObStep(icon: s.icon, title: s.title, sub: s.sub)
            }
        }
        .stMargin(top: OnboardingSpanMetrics.rightFirstTop)
        STObKicker(OnboardingCopy.currencyKicker())
        STFilters(items: choice.items(), selected: [choice.selected], onSelect: tapChip)
        STNote(OnboardingCopy.currencyNote())
        STObLink(prefix: link.prefix, link: link.link, suffix: link.suffix, action: tapImport)
    }

    #if DEBUG
    /// 实拍用（DEBUG）：`-v7U11Sheet currency | failed | replace` 一进来就把那张弹层开出来（脚本点不到「更多」和文件选择器；同 U3 的 `-v7U3Pick`）。
    /// 账本没打开时的那几张（恢复页那一套，数是随便给的合理数；只是摆出来看，点钮不会真重建）：`rebuild`（确认重建，1,315 张 / 10 家）、`rebuilt`（重建好了）、
    /// `opensNow`（这回账本打得开了）、`notRebuilt`（没重建成，挪回去没挪全）、`restoreFailed`（没导进来，同 `failed`）。
    private func openDebugSheet() {
        switch UserDefaults.standard.string(forKey: "v7U11Sheet") {
        case "currency": sheet = .currency
        case "failed": sheet = .importFailed(.csvNotSupported)
        case "replace":
            let phone = StreetEngine.allReceiptCount(context: context)
            sheet = .replace(phone: phone, receipts: phone, shops: ShopsEngine.allShops(context: context).count)
        case "rebuild": sheet = .restore(.confirmRebuild(receipts: 1_315, shops: 10))
        case "rebuilt": sheet = .restore(.rebuilt)
        case "opensNow": sheet = .restore(.storeOpensNow)
        case "notRebuilt": sheet = .restore(.rollbackIncomplete)
        case "restoreFailed": sheet = .restore(.failed(.csvNotSupported))
        default: break
        }
    }
    #endif

    /// 「跳过」（稿图 §3.13；第一次打开、没订阅的人去 99，别的直接完成 —— RULINGS F9-54）。不改币种（同原来的「跳过」）。
    /// 底下那一行价钱另走 `OnboardingProgress.priceLineTapped`：那是用户自己点的价钱，不是走完 / 跳过，照 S2a 原样去订阅页。
    private func leaveGuide() {
        OnboardingProgress.leaveGuide(router: router, context: context)
    }

    /// 底下那一行价钱：点了去订阅页（稿图 §3.13「价钱那一行 → 99」）；滚动里那份和钉住的那份都走这里。
    private func tapPrice() {
        OnboardingProgress.priceLineTapped(router: router, context: context)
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
            // 同「设置 › 从备份恢复」那两张（设计 §21）：标题 + 橙边纸条 + 钮。
            let copy = OnboardingCopy.importFailed()
            STBottomSheet(title: copy.title) {
                RestoreSheetNote(text: ImportEngine.message(for: failure), warn: true)
            } buttons: {
                if ImportEngine.canRetryPick(failure) {
                    STButton(copy.retry, style: .paper, small: true, expand: true) { closeSheet(); picking = true }
                }
                STButton(copy.ok, style: .lime, small: true, expand: true) { closeSheet() }
            }
        case .replace(let phone, let receipts, let shops):
            let copy = OnboardingCopy.importReplace(phoneReceipts: phone, backupReceipts: receipts, backupShops: shops)
            STBottomSheet(title: copy.title) {
                RestoreSheetNote(text: copy.sub, warn: true)
            } buttons: {
                STButton(copy.cancel, style: .paper, small: true, expand: true) { closeSheet() }
                STButton(copy.replace, style: .orange, small: true, expand: true) {
                    let data = pendingBackup
                    closeSheet()
                    if let data { restore(data) }
                }
            }
        case .restore(let s):
            RestoreSheetFaceView(face: s.face(lang: lang), onTap: performRestore)
        }
    }

    private func closeSheet() {
        if case .restore = sheet { ledgerRestore.close() }
        sheet = nil
        pendingBackup = nil
    }

    /// 恢复那一套弹层上的钮：收起 / 照弹层做（重建）/ 换一个文件。
    private func performRestore(_ role: RestoreBackupController.ButtonRole) {
        switch role {
        case .dismiss:
            closeSheet()
        case .confirm:
            ledgerRestore.confirm(context: context)
            showRestoreSheet()
        case .retryPick:
            closeSheet()
            picking = true
        }
    }

    /// 控制器摆了弹层就跟着摆（没有就什么都不动）。
    private func showRestoreSheet() {
        if let s = ledgerRestore.sheet { sheet = .restore(s) }
    }

    // MARK: - 导入备份

    /// 点「导入备份」：这一趟已经重建成功过（账本还是没打开、要完全退出再打开）⇒ 不开文件选择器，再摆一次「重建好了」；否则开选择器。
    private func tapImport() {
        if ledgerRestore.presentRebuiltAgainIfLocked() {
            showRestoreSheet()
        } else {
            picking = true
        }
    }

    private func picked(_ result: Result<[URL], Error>) {
        // 账本没打开（选好文件这一刻定）：导进去也存不住，走恢复页那一套（确认重建 / 没导进来）。
        if ledgerRestore.hooks.isDegraded() {
            ledgerRestore.chose(result, context: context)
            showRestoreSheet()
            return
        }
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
        switch OnboardingImport.replaceLedger(with: data, context: context) {
        case .success(let counts):
            OnboardingProgress.finish(router: router, context: context)
            bridge.say(ImportEngine.successMessage(counts))
        case .failure(let failure):
            sheet = .importFailed(failure)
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

    /// 这一步的依赖。默认是真的；单测换成假的。
    struct Hooks {
        /// 账本好好的：清空再导入。
        var importBackup: (Data, ModelContext) throws -> ExportEngine.BackupCounts = { try ImportEngine.importBackup($0, context: $1) }
        /// 导入**成功**之后调一次（失败不调）。默认 = 当场把启动 / 回前台那一串维护跑一遍，和设置 › 从备份恢复「换掉」成功之后是同一个调用
        /// （`StreetMaintenance.runAfterLedgerReplaced`）：导入发的事件只让界面和小组件换成新账，22:00 / 保修 / 「先问我」账单的提醒、告示这一周的题、电力续期
        /// 都要靠这一串才跟上新账，不然要等下次回前台。
        var afterReplace: (ModelContext) -> Void = { context in StreetMaintenance.runAfterLedgerReplaced(context: context) }
    }

    /// 引导第一步「导入备份」的真正动作（账本好好的那条路）：清空再导入 → 成功 ⇒ 调 `afterReplace` 一次、交回各表行数；失败 ⇒ 不调、交回 E6 的那一档。
    /// 完成引导（`OnboardingProgress.finish`）和掌柜条上那一句由页面在拿到结果之后做；维护是起一个 Task 去跑的，在页面这一段同步代码走完之后才开始。
    @MainActor
    static func replaceLedger(with data: Data, context: ModelContext, hooks: Hooks = Hooks()) -> Result<ExportEngine.BackupCounts, ImportEngine.Failure> {
        do {
            let counts = try hooks.importBackup(data, context)
            hooks.afterReplace(context)
            return .success(counts)
        } catch {
            return .failure(failure(error))
        }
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
    /// 价钱行贴住大钮时，滚动里这一份藏起来（钉住的那份顶上去，见 `OnboardingStickyPrice`）。
    var priceStuck = false
    /// 滚动里这一份的底（屏幕上的 y），量到 / 变了就调。
    var onPriceBottom: ((CGFloat) -> Void)?

    @Environment(\.stPane) private var pane

    var body: some View {
        let title = OnboardingCopy.startTitle()
        let link = OnboardingCopy.importLink()
        STFlow {
            STGuideBar(step: OnboardingStep.start.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.start), onSkip: onSkip)
            STObTitle(title.text, bold: title.bold)
            STObLead(OnboardingCopy.startLead())
            OnboardingStartMiddle(currencyFirst: OnboardingStartOrder.currencyFirst(compactHeight: pane.compactHeight), cards: {
                STObSteps {
                    ForEach(OnboardingCopy.startSteps(), id: \.icon) { s in
                        STObStep(icon: s.icon, title: s.title, sub: s.sub)
                    }
                }
            }, currency: {
                STObKicker(OnboardingCopy.currencyKicker())
                STFilters(items: choice.items(), selected: [choice.selected], onSelect: onChip)
                STNote(OnboardingCopy.currencyNote())
            })
            STObLink(prefix: link.prefix, link: link.link, suffix: link.suffix, action: onImport)
            if let price {
                OnboardingPriceLine(price: price.price, text: price.text, action: onPrice, active: !priceStuck, onBottom: onPriceBottom)
            }
        }
    }
}

/// 53 中间两块的先后（小屏 144 ②）：三张卡（`cards`）、币种那一块（小标 + 一排币种钮 + 下面三行小字，`currency`）。
/// 矮屏档（SE，`compactHeight`）上币种在前、三张卡在后：币种这一步是必须看的，三张卡是看着玩的 —— 第二张卡的下半截落进大钮上沿的渐隐里，让人知道还能往下滑；
/// 别的机器顺序不变（三张卡在前）。两种顺序都是同一组子视图（传进来的两块），只换先后；单独成一个小 View，免得 `OnboardingStartContent.body` 多出一层条件。
enum OnboardingStartOrder {
    /// 矮屏档才把币种提前（纯函数，单测钉住）。
    static func currencyFirst(compactHeight: Bool) -> Bool { compactHeight }
}

struct OnboardingStartMiddle<Cards: View, Currency: View>: View {
    let currencyFirst: Bool
    let cards: Cards
    let currency: Currency

    init(currencyFirst: Bool, @ViewBuilder cards: () -> Cards, @ViewBuilder currency: () -> Currency) {
        self.currencyFirst = currencyFirst
        self.cards = cards()
        self.currency = currency()
    }

    var body: some View {
        if currencyFirst {
            currency
            cards
        } else {
            cards
            currency
        }
    }
}

/// 53 最底下那一行（kit.css 订阅那一节「53 开街：价钱先说在前头」）：
/// .ob .price { margin-top: 14px; padding-top: 12px; border-top: 2px dashed --line; display: flex; align-items: baseline;
///              justify-content: center; gap: 10px }      英文：margin-top 8、padding-top 8
/// .ob .price b { font: 400 22px/1 Anton; color: --ink; letter-spacing: .02em }
/// .ob .price span { font: 400 10px/1.5 mono; color: --ink-2; letter-spacing: .04em }
/// 价钱是 StoreKit 给的写法（快照）；点了去订阅页（稿图 §3.13「价钱那一行 → 99」）。
///
/// 小屏 144 ①（设计 DA §1 144 规格 1 + D1 Q4，所有者已点头）：价钱行「贴住」大钮 —— 放得下就停在原位（402 上整页放得下，一个像素不动），
/// 原位沉到大钮顶上方 16 以内时停在大钮顶上方 16（`OnboardingStickyPrice`，内容从它后面滑过去）。同一行最多画两份：滚动里一份（一直在，占着位置）、
/// 贴住时再在大钮上方钉一份；贴住时滚动里那份 `.hidden()`（`active = false`），所以任何时候只有一份看得见、点得到、读屏读得到。
/// `onBottom` 把滚动里这一份的底（屏幕上的 y）报给页面，页面拿它和大钮的顶比出贴不贴住。
private struct OnboardingPriceLine: View {
    let price: String
    let text: String
    /// 撑满两格时在左半（稿图 175、kit.css 1329 `.duo .dpane.lead.obg .price { margin-top: 22px; justify-content: flex-start }`）：靠左、上边距 22。
    /// 默认 false = 手机那一支（居中、上边距 8 / 14，值同原来）。
    var leading: Bool = false
    var action: () -> Void
    /// 这一份现在是不是在用的那份（false = `.hidden()`：看不见、不接点按、读屏不读，只占位置、照样量）。
    var active = true
    var onBottom: ((CGFloat) -> Void)?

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
                    OnboardingPriceText(text: text)
                }
                .frame(maxWidth: .infinity, alignment: leading ? .leading : .center)
                .padding(.top, en ? 8 : 12)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .modifier(OnboardingPriceActive(active: active))
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { onBottom?($0) }
        .stDefaultMargin(top: leading ? OnboardingSpanMetrics.priceTop : (en ? 8 : 14))
    }
}

/// 价钱行右边那段小字（`.ob .price span`：mono 10 / 1.5、`--ink-2`、.04em）。
/// 402 及更宽（`wideJudged: true`，卯）：一行放得下、系统折得合规、判不准的都留原来那个 `Text`（理想宽，一个像素不动）。
/// 窄屏（小屏第二轮 W8 件 2，设计 D2 第 3 条，原答复范围内）：一行放不下（英文 360.5 对 SE 的内容宽 343）就只在「 · 」处折成两行，
/// 「·」留在上一行行尾（「a month · Keeper online only ·」/「logging is free」）；整块靠左、两行左对齐、折完报最宽那行的宽（`hug`），
/// 外面 `HStack(.firstTextBaseline)` 仍按首行基线对「£2.99」，整行 `frame(maxWidth: .infinity, alignment: .center)` 居中。读屏标签 = 原句（`STFoldText`）。
/// 滚动里那份和钉住的那份都是这一个视图、提议宽也一样（页面左右各 16），折出来一样高，滑到底那一下不跳。
private struct OnboardingPriceText: View {
    let text: String

    private static let style = STType.mono(10, lh: 1.5, em: 0.04)

    var body: some View {
        STFoldText(text, style: Self.style, naturalWrap: false, hug: true, wideJudged: true,
                   original: Text(verbatim: text).stType(Self.style))
            .foregroundStyle(ST.Color.ink2)
    }
}

/// 在用的那份原样；不在用的那份 `.hidden()`（占位置、不画、不接点按、读屏不读）。
private struct OnboardingPriceActive: ViewModifier {
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active { content } else { content.hidden() }
    }
}

/// 价钱行贴不贴住大钮（小屏 144 ①；纯函数，单测钉住）。
enum OnboardingPriceStick {
    /// 贴住时价钱行的底离大钮顶多少（= 今天每台机器滚到底时看到的样子：`OnboardingObPage` 末尾垫 30 + 54 + 16）。
    static let aboveButton: CGFloat = 16
    /// 超出不到这么多当没超出（浮点 / 半个像素）。
    static let tolerance: CGFloat = 0.5

    /// 滚动里那份价钱行的底（`flowBottom`）比「大钮顶（`dockTop`）− 16」还低 ⇒ 贴住。两个数都是屏幕上的 y；大钮还没量到（`dockTop` ≤ 0）不贴。
    static func isStuck(flowBottom: CGFloat, dockTop: CGFloat) -> Bool {
        dockTop > 0 && flowBottom > dockTop - aboveButton + tolerance
    }
}

/// 钉在大钮正上方的价钱行 + 底托（小屏 144 ①）：价钱行的底离大钮顶 16（= 今天每台机器滚到底时看到的样子，`OnboardingObPage` 末尾垫 30 + 54 + 16）；
/// 虚线到价钱的内边距就是 `OnboardingPriceLine` 自己的（中 12 / 英 8），三段距离一个点不改。
/// 贴住（`stuck`）时才有（不贴住时整块不在页面里，不挡点按、读屏也只有滚动里那一份）：画底托 —— 页面色从虚线上方 8 起铺到屏幕底、左右铺满（订阅页那一套样子，`PaywallDock`），上沿 18 点渐隐（内容从后面滑过去、上沿淡出）；
/// 底托挡住后面内容的点按，价钱行自己照旧能点（→ 99）。没贴住（放得下 / 滚到底）时整块不画、不挡点按。没有价钱行（订着的人 / 没取到价钱）什么都不画，只剩大钮。
private struct OnboardingStickyPrice: View {
    let price: (price: String, text: String)?
    let stuck: Bool
    var action: () -> Void

    var body: some View {
        if let price, stuck {
            // `STFlow` 包一层：宽 = 提议宽、价钱行按自己的宽靠左排、超出的往右溢出，和滚动里那一份一样（英文价钱行比 SE 的内容宽还宽 17.5：
            // 不包的话它的理想宽会把整个底栏撑宽、整页往左挪）；第一块的外边距（8 / 14）清成 0，不然会多出一截。
            STFlow {
                OnboardingPriceLine(price: price.price, text: price.text, action: action)
                    .stMargin(top: 0)
            }
                .padding(.leading, ST.M.pageLeading)
                .padding(.trailing, ST.M.pageTrailing)
                .padding(.bottom, OnboardingPriceStick.aboveButton)
                .background(alignment: .top) { OnboardingPriceBase() }
        }
    }
}

/// 价钱行的底托：从价钱行（虚线）上方 8 起铺页面色，往下铺过大钮和 home 条那一截（够长就行，屏幕外的不画）；再往上 18 点是渐隐。
private struct OnboardingPriceBase: View {
    /// 虚线上方留的 8，和上沿渐隐的高 18（kit.css 订阅那一节 `::before { height: 18px }`）。
    private let above: CGFloat = 8, fade: CGFloat = 18

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [ST.Color.page.opacity(0), ST.Color.page], startPoint: .top, endPoint: .bottom)
                .frame(height: fade)
                .allowsHitTesting(false)
            ST.Color.page
        }
        .frame(height: fade + above + 400, alignment: .top)
        .offset(y: -(fade + above))
    }
}
