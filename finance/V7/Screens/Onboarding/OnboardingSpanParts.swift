//
//  OnboardingSpanParts.swift
//  finance · v7 屏幕组 U11 · iPhone Duo 适配 D6 —— 新手引导在「撑满两格」（`\.stPane.kind == .span`）时的排法（稿图 175–178）
//
//  壳（D4-NOTES ⑧）只给框和折痕：内屏横着、`router.onboarding != nil` 时把 App 栈撑到「左边到条的内边」，页面读到
//  `kind == .span`、`crease`（折痕在这一页坐标里的框）、`rail`（条在右，`STDuoPageChrome` 已在右边让出条宽）、`footHeight`（第 2、3 步 92 / 别的 34）。
//  这一页自己在折痕左边画「这一步的话」（顶条 + 大标题或说明条），在折痕右边画这一步真的界面和那颗钮；壳在左半什么都不画。
//
//  这里放四个引导页共用的零件（页面自己的内容在各页文件里，状态、点按、弹层宿主都还在各页自己身上）：
//   · `OnboardingSpanScaffold`：两个竖向 ScrollView（左半 / 右半）+ 可选的钉底大钮，由 `OnboardingSpanColumns`（自定义 `Layout`）按折痕摆；
//   · `OnboardingSpanBubble`：左半的说明条（kit.css `.coach.nonib::after { display: none }`：不带尖角，编号方块照旧），点了 = 下一步；
//   · `OnboardingSpanStreet` + 页眉 + 街：176 / 177 右半的「CH·01 街区 + 今天块 + 街」里页眉和街那两样（今天块各页自己的模型给）；
//   · `OnboardingCopy` 的三句 Duo 专用话（稿图 176 的「在右边…」）。
//   · `OnboardingSpanSheetLayer`（+ `OnboardingSheetSpan` / `OnboardingSpanSheetLayout` / `OnboardingSpanLeftDim`）：第 1 步页面自己挂的弹层宿主在 Duo 上的那一支 ——
//     撑满两格时宿主只占折痕右缘到页面右边（面板不跨折痕），左半另铺一层同色暗幕（所有者选择题 122，先按建议 A）；
//   · `OnboardingSayFlowBubble`：第 2 步的两个气泡在一格带条（外屏 / 分屏）时改成页面里的内容、跟在街下面（所有者选择题 123，先按建议 A；规则 `OnboardingRules.sayBubblesInFlow`）。
//  手机和一格（`kind == .phone / .main`）不走撑满那几样：各页的 `if pane.kind == .span` 之外那一支是原来的代码；后面两样在手机上是空的 / 走原来的那一支。
//
//  数字出处：`kit.css` 行号（design/v7-street/mockups/kit.css，Duo 内屏引导在 1323–1332 行）；「契约」指 docs/v7/duo/CONTRACT.md。
//

import SwiftUI
import SwiftData

// MARK: - 常数

enum OnboardingSpanMetrics {
    /// 左半的左边距：kit.css 1324 `.duo .dpane.obg .ob { padding: 0 16px 0 20px }`
    static let leftInset: CGFloat = 20
    /// 右半第一块的上外边距：kit.css 1327 `.duo .dpane.trail.obg .ob > :first-child { margin-top: 62px }`（175 的三件事、178 的第一张选择卡）
    static let rightFirstTop: CGFloat = 62
    /// 大标题的上外边距：kit.css 1328 `.duo .dpane.obg .ob h1 { margin-top: 26px }`
    static let titleTop: CGFloat = 26
    /// 左半价钱那一行的上外边距：kit.css 1329 `.duo .dpane.lead.obg .price { margin-top: 22px }`
    static let priceTop: CGFloat = 22
    /// 左半说明条的外边距：kit.css 1330 `.duo .dpane.lead.obg .coach.flow { margin: 30px 8px 0 16px }`
    static let bubbleTop: CGFloat = 30
    static let bubbleTrailing: CGFloat = 8
    static let bubbleLeading: CGFloat = 16
    /// 左半示例日结单的上外边距：kit.css 1331 `.duo .dpane.lead.obg .rc { margin-top: 16px }`
    static let slipTop: CGFloat = 16
    /// 左半小字的上外边距：kit.css 1332 `.duo .dpane.lead.obg .note { margin-top: 16px }`
    static let noteTop: CGFloat = 16
    /// 钉底大钮的高与它上面再留的空：同 `OnboardingObPage` 里留给底钮的 `30 + 54 + 16`（那里的 54 是大钮高、16 是离内容的空；30 换成 Duo 的 `dockBottom`）
    static let dockButtonHeight: CGFloat = 54
    static let dockClear: CGFloat = 16
    /// 没读到折痕时（`stPane.crease == nil`，壳在 `.span` 下一定会给；这是兜底）折痕的宽：契约 §0-5「折痕按实测的 40 宽」
    static let creaseFallbackWidth: CGFloat = 40
    /// 一格带条时第 2 步气泡 ① 离街底的外边距：22。设计答复 §25（DESIGN-ANSWERS-9.md「合上（外屏）或分屏时的引导第 2 步」）：气泡「离上一块 22」，
    /// 就是 kit.css 的 `.coach.flow { margin: 22px 6px 0 0 }`（量出来：街 266–437，① 458.7，差 21.7 ≈ 22）。① 朝上的尖角伸出框外约 10，留 22 时尖角尖离街底约 12，碰不到牌子。
    /// 原来取手机覆盖层的 34（`CoachOverlay` 里 `SayCoachBubbles.shopGap`）：那一支的气泡是浮在页面上的、箭头要躲牌子，这里的气泡是页面里的内容、跟着街往下排，两处不是一回事。**手机那份的 34 不动。**
    static let flowShopGap: CGFloat = 22
    /// 一格带条时第 2 步气泡 ② 离气泡 ① 的外边距：`STCoachBubble(flow: true)` 自带的 22（kit.css `.coach.flow { margin: 22px 6px 0 0 }`，STCoachBubble.swift 文件头）
    static let flowBubbleTop: CGFloat = 22
    /// 一格带条时第 2 步气泡 ② 底下再留的空。**取值，不是稿图的数：要盖过尖角和硬影，等折叠屏实拍再定。**
    /// 为什么要留：页底的 foot（掌柜条底下那块页底色，`STKeeperFoot`）是不透明的、盖在内容上，滚到底时气泡 ② 的底边正好贴着 foot 顶；
    /// 而它朝下的尖角和硬影子都伸出框外。`STCoachBubble` 里这两样都是字面量、没有现成常数可引（尖角盒 17 × 17、盒底在框下 7；硬影 `stHardShadow(…, 5)`），
    /// 设计层也没有现成的「气泡外留白」常数，所以这里保留 16（比尖角盒底的 7 和硬影的 5 都大）。
    static let flowKeeperClear: CGFloat = 16
    /// 弹层暗幕淡入淡出的时长：同 `STSheetHost`（`.animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isPresented)`）
    static let scrimFade: Double = 0.22
}

/// 右半滚到底时底下留多少：钉着大钮的页（175 / 178）留给大钮；右半底下有壳摆的掌柜条的页（176 / 177）留 `footHeight`。
enum OnboardingSpanBottom {
    case dock
    case foot

    func inset(_ pane: STPaneMetrics) -> CGFloat {
        switch self {
        case .dock: return pane.dockBottom + OnboardingSpanMetrics.dockButtonHeight + OnboardingSpanMetrics.dockClear
        case .foot: return pane.footHeight
        }
    }
}

// MARK: - 骨架

/// 钉底大钮钉在哪一半：175 / 178 在右半（默认）；177 / 226 在左半（第 ⑤ 轮：G1-14 题 125「177 左半最底下放『下一步』」，原来跟在提醒卡下面没贴底）。
enum OnboardingSpanDockHalf: Equatable {
    case left
    case right
}

/// 两个子视图（左半、右半）+ 可选的第三个（钉底大钮，默认钉在右半底下；`dockHalf == .left` 钉在左半底下，离底一样是 `dockBottom`）。
/// 左半 = 页左 20 到折痕左缘，右半 = 折痕右缘到页右边距（`pageTrailing`）；坐标都从这一层的左边量起（页面坐标 = 壳给的折痕坐标，
/// Duo 内屏横着时条在右、页面左边没有让出的安全区）。折痕本身两边不再另加边距：稿图 1324 / 1325 的 20 / 16 是从「一半的边」量的，
/// 真折痕 40 宽（契约 §0-5）已经让出来了，差在 4pt 以内。
struct OnboardingSpanColumns: Layout {
    var leading: CGFloat
    var trailing: CGFloat
    var crease: CGRect?
    var dockBottom: CGFloat
    var dockHalf: OnboardingSpanDockHalf = .right

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else { return }
        let half = OnboardingSpanMetrics.creaseFallbackWidth / 2
        let creaseMin = bounds.minX + (crease?.minX ?? bounds.width / 2 - half)
        let creaseMax = bounds.minX + (crease?.maxX ?? bounds.width / 2 + half)
        let leftX = bounds.minX + leading
        let leftW = max(0, creaseMin - leftX)
        let rightW = max(0, bounds.maxX - trailing - creaseMax)
        subviews[0].place(at: CGPoint(x: leftX, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: leftW, height: bounds.height))
        subviews[1].place(at: CGPoint(x: creaseMax, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: rightW, height: bounds.height))
        if subviews.count > 2 {
            let dockX = dockHalf == .left ? leftX : creaseMax
            let dockW = dockHalf == .left ? leftW : rightW
            let h = subviews[2].sizeThatFits(ProposedViewSize(width: dockW, height: nil)).height
            subviews[2].place(at: CGPoint(x: dockX, y: bounds.maxY - dockBottom - h), anchor: .topLeading,
                              proposal: ProposedViewSize(width: dockW, height: h))
        }
    }
}

/// 一半：竖向滚动 + STFlow（外边距折叠，和手机的 `STPage` / `OnboardingObPage` 同一套），底下留 `bottomInset`。
struct OnboardingSpanColumn<Content: View>: View {
    var bottomInset: CGFloat
    var content: Content

    var body: some View {
        ScrollView(.vertical) {
            STFlow { content }
                .padding(.bottom, bottomInset)
        }
        .scrollIndicators(.hidden)
    }
}

struct OnboardingSpanScaffold<Left: View, Right: View, Dock: View>: View {
    var bottom: OnboardingSpanBottom
    var dockHalf: OnboardingSpanDockHalf
    var left: Left
    var right: Right
    var dock: Dock

    @Environment(\.stPane) private var pane

    init(bottom: OnboardingSpanBottom, dockHalf: OnboardingSpanDockHalf = .right,
         @ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right, @ViewBuilder dock: () -> Dock) {
        self.bottom = bottom
        self.dockHalf = dockHalf
        self.left = left()
        self.right = right()
        self.dock = dock()
    }

    var body: some View {
        OnboardingSpanColumns(leading: OnboardingSpanMetrics.leftInset, trailing: pane.pageTrailing,
                              crease: pane.crease, dockBottom: pane.dockBottom, dockHalf: dockHalf) {
            // 题 530 = A：两半各按自己那一格的宽判窄屏（壳在撑满时给 `\.stSpanNarrow`；左半 455.5 不窄、右半 371.5 窄）。钉底大钮在右半，读壳给的那一份（= 右格）；
            // 钉在左半（177 / 226）时读左半那一份（和它原来排在左半那一列里时一样）。左半滚到底时让出大钮（同右半的 `.dock`）。
            OnboardingSpanColumn(bottomInset: dockHalf == .left ? OnboardingSpanBottom.dock.inset(pane) : pane.dockBottom, content: left)
                .modifier(STSpanHalfNarrow(half: .left))
            OnboardingSpanColumn(bottomInset: bottom.inset(pane), content: right)
                .modifier(STSpanHalfNarrow(half: .right))
            dock
                .modifier(OnboardingSpanDockNarrow(half: dockHalf))
        }
        .ignoresSafeArea(.container, edges: .vertical)
        .background(ST.Color.page.ignoresSafeArea())
    }
}

/// 钉底大钮读哪一半的窄屏：右半 = 壳给的那一份（原样传下去，175 / 178 不变）；左半 = 左半那一份（`STSpanHalfNarrow(half: .left)` 同一个算法）。
struct OnboardingSpanDockNarrow: ViewModifier {
    let half: OnboardingSpanDockHalf

    @Environment(\.stSpanNarrow) private var span
    @Environment(\.stNarrow) private var narrow

    func body(content: Content) -> some View {
        content.environment(\.stNarrow, half == .left ? (span?.left ?? narrow) : narrow)
    }
}

extension OnboardingSpanScaffold where Dock == EmptyView {
    init(bottom: OnboardingSpanBottom, @ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right) {
        self.init(bottom: bottom, left: left, right: right) { EmptyView() }
    }
}

// MARK: - 左半的说明条

/// 左半的说明条（176 的 ① ②、177 的 ③）：荧光黄底、3 黑边、5 硬影子、左上角编号方块 —— 同 `STCoachBubble`，只是不带尖角
/// （kit.css 1330 + `.coach.nonib::after { display: none }`：它说的东西在右半，隔着折痕指不过去，所以话里写「在右边」）。
/// 点了 = 下一步（所有者选择题 126 先按建议 A；和手机点气泡同一个动作，调用方传 `OnboardingProgress.next`）；读屏按钮。
/// 设计层的 `STCoachBubble` 没有「不带尖角」的档，这里是页面里的私有小件（任务单：不动设计层）。
struct OnboardingSpanBubble: View {
    var text: String
    var bold: [String]
    var number: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) { bubble }
            .buttonStyle(STPressStyle())
            .stDefaultMargin(top: OnboardingSpanMetrics.bubbleTop)
    }

    private var bubble: some View {
        STRich.text(STRich.runs(text, bold: bold), boldFont: STType.sans(.black, 13, lh: 1.5).font)
            .stType(.sans(.bold, 13, lh: 1.5))
            .foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 13, leading: 15, bottom: 13, trailing: 15))
            .background(ST.Color.lime)
            .stBorder(3, ST.Color.black)
            .stHardShadow(ST.Color.black, 5)
            .overlay(alignment: .topLeading) {
                Text(verbatim: "\(number)")
                    .stType(.display(17, lh: 1))
                    .foregroundStyle(ST.Color.lime)
                    .fixedSize()
                    .frame(width: 30, height: 30)
                    .background(ST.Color.black)
                    .stBorder(2, ST.Color.lime)
                    .offset(x: -13, y: -13)
            }
            .padding(.leading, OnboardingSpanMetrics.bubbleLeading)
            .padding(.trailing, OnboardingSpanMetrics.bubbleTrailing)
    }
}

// MARK: - 176 / 177 右半的街

/// 176 / 177 右半的「CH·01 街区」页眉和那条街要的数（取自街区的 `StreetHomeModel`，只读不改）。只在撑满两格时读。
struct OnboardingSpanStreet: Equatable {
    var headerSubs: [String]
    var stampCount: Int
    var stampBars: Int
    var shops: [STShopFrontModel]
    var decorations: STStreetDecorations
    var focusShopID: String?

    static func load(context: ModelContext, lang: String = AppLanguage.current) -> OnboardingSpanStreet {
        let home = StreetHomeModel.load(currency: nil, context: context, lang: lang)
        return OnboardingSpanStreet(headerSubs: home.headerSubs, stampCount: home.stampCount, stampBars: home.stampBars,
                                    shops: home.shops, decorations: home.decorations, focusShopID: home.focusShopID)
    }
}

/// 页眉：「CH·01 街区」+ 日期副标题 + 章数（稿 176 / 177 的 `chh({ no: '01', title: '街区', sub, right: stamps(n) })`）。
/// 同 `StreetHome` 的写法，只是章数不是按钮 —— 引导里点了它会离开引导（稿图上它也只是显示）。
struct OnboardingSpanHeader: View {
    var street: OnboardingSpanStreet

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(street.headerSubs.enumerated()), id: \.offset) { _, sub in
                STChannelHeader(no: "01", title: L("街区", "Street"), sub: sub) {
                    STStampCounter(n: StreetMoney.grouped(street.stampCount), bars: street.stampBars)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: L("\(street.stampCount) 个章", "\(street.stampCount) stamps")))
                }
            }
        }
    }
}

/// 那条街：点招牌 = 真的进店（同街区：钱庄 → 20 借还，其余 → 06 进店）；天上 / 牌子 → 22 东西。
/// 上外边距 26：同手机 54 页里 `STStreetScroller` 自带外边距那一句。
struct OnboardingSpanStreetScroller: View {
    var street: OnboardingSpanStreet

    @Environment(AppRouter.self) private var router

    var body: some View {
        STStreetScroller(shops: street.shops, decorations: street.decorations, focusShopID: street.focusShopID,
                         onTapShop: { tapShop($0) },
                         onTapSky: { router.push(.items) },
                         onTapPlaque: { router.push(.items) })
            .stMargin(top: 26)
    }

    private func tapShop(_ shop: STShopFrontModel) {
        if shop.id == StreetHomeModel.bankShopID {
            router.push(.bank(.ious))
        } else if let id = UUID(uuidString: shop.id) {
            router.push(.shopPay(shopID: id, draft: nil))
        }
    }
}

// MARK: - 文案（稿图 176：话里写「在右边」）

extension OnboardingCopy {
    /// 说明条 ①（稿 176）：手机 54 气泡 ① 前面加「在右边」。英文照 `i18n-en-8.js`「175–184 Duo 补稿」。
    /// 主线 `sayBubbleShop` 整套换文案时（`07ce34f1`）删掉了后半句「房子、订阅这两家想设再设。」/「Home and Subs can wait.」，这一句跟着取主线的、不留旧句（稿图 176 也只有前半句）。
    static func sayBubbleShopSpan(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        (L("在右边点一块招牌进店，自己填金额。",
           "On the right, tap a sign to enter the shop and type the amount yourself.", lang),
         [L("招牌", "sign", lang)])
    }

    /// 说明条 ②（稿 176）：「在右边底下跟掌柜说一句」—— 掌柜条在右半底下（引导里说的那一句不进对话）。
    /// 例句的店名照主线 2026-12-16 的换法（文133–文144，RULINGS 第 225 条）：稿图 176 写的「星巴克 4.6」，App 里是「咖啡 4.6」/ "Coffee 4.6"，句子别的字不动。
    static func sayBubbleKeeperSpan(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        (L("或者在右边底下跟掌柜说一句「咖啡 4.6」，店和时间它填，你看一眼就付。",
           "Or, at the bottom right, tell the Keeper \"Coffee 4.6\": it fills in shop and time, you check and pay.", lang),
         [L("跟掌柜说一句", "tell the Keeper", lang)])
    }

    /// 说明条底下的小字（稿 176 的 `.note`）。
    static func sayNoteSpan(lang: String = AppLanguage.current) -> String {
        L("记一张小票，那家店的灯就亮。不用设任何东西。", "Log a receipt and that shop lights up. Nothing to set up.", lang)
    }
}

// MARK: - 第 1 步页面自己的弹层宿主（Duo 那一支）

/// 撑满两格时弹层宿主怎么分（纯值，单测直接调）。
/// 选择题 122（先按建议 A）：第 1 步页面自己挂的弹层（选主币种 / 没导进来 / 换掉现在的账？）撑满时面板只占折痕右边那一半、不跨折痕，暗幕盖整块屏
/// （壳自己的弹层与覆盖层同样只盖右半、左半另铺暗幕，那是壳那一半的事）。
enum OnboardingSheetSpan {
    /// 宿主左缘（页面坐标，= 折痕右缘 `crease.maxX`）：撑满两格而且读到折痕才有；nil = 不分，宿主占整块（手机、Duo 一格、竖着；
    /// 壳在 `.span` 下一定给折痕，没给就当没分，面板可能横跨一回，不为不会发生的事另造一套兜底）。
    static func hostLeading(_ pane: STPaneMetrics) -> CGFloat? {
        guard pane.kind == .span, let crease = pane.crease else { return nil }
        return crease.maxX
    }

    /// 左半暗幕露不露：宿主开着、而且分了（只有撑满两格才分）。
    static func leftDimShown(pane: STPaneMetrics, presented: Bool) -> Bool {
        presented && hostLeading(pane) != nil
    }
}

/// 两个子视图：[左半暗幕, 宿主]。`split` 是折痕右缘（从这一层左边量起）：左半暗幕 = 左边到 `split`，宿主 = `split` 到右边（连条那一列）；
/// `split == nil`（不撑满）时左半暗幕 0 宽、宿主占整块 —— 只是参数不同，两个子视图一直都在（不换子树）。
struct OnboardingSpanSheetLayout: Layout {
    var split: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else { return }
        let x = bounds.minX + min(max(0, split ?? 0), bounds.width)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: x - bounds.minX, height: bounds.height))
        subviews[1].place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.maxX - x, height: bounds.height))
    }
}

/// 左半暗幕：同 `STSheetHost` 的暗幕（`ST.Color.scrim`，`.ignoresSafeArea()`；淡入淡出 `.easeOut(0.22)`，减弱动态时不动画；
/// 点它 = 点宿主暗幕：`dismissOnScrim` 时把 `isPresented` 置 false，由调用方给 `dismiss`），读屏藏掉（宿主那一块暗幕才是读屏的「关闭」钮）。
/// 不露时 `opacity 0` 且不接点击，底下左半照常点得到。
struct OnboardingSpanLeftDim: View {
    var shown: Bool
    var dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ST.Color.scrim
            .ignoresSafeArea()
            .opacity(shown ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: OnboardingSpanMetrics.scrimFade), value: shown)
            .onTapGesture { dismiss() }
            .accessibilityHidden(true)
            .allowsHitTesting(shown)
    }
}

/// 第 1 步页面自己挂的弹层宿主（`OnboardingStartPage`）在 Duo 上的那一支（`kind != .phone`；手机那一支还是页面里原来那几行）。
/// 宿主 `STSheetHost` 照旧（暗幕、面板让条宽、让键盘、往登记处报，都是它自己的），这里只管它的框：
///  · 撑满两格（`.span`）：宿主只占折痕右缘到页面右边（连条那一列：横向忽略 container 安全区，同上一轮加在宿主后面那一句），面板在这一块里排；
///    左半（页面左边到折痕右缘）另铺一层同色暗幕，宿主开着时才露；
///  · 一格 / 竖着：`split == nil`，宿主占整块、左半暗幕 0 宽不露 —— 只改参数，宿主所在的子树开合时不换（宿主里有面板的状态）。
struct OnboardingSpanSheetLayer<Sheet: View>: View {
    @Binding var isPresented: Bool
    var dismissOnScrim: Bool = true
    @ViewBuilder var sheet: () -> Sheet

    @Environment(\.stPane) private var pane

    init(isPresented: Binding<Bool>, dismissOnScrim: Bool = true, @ViewBuilder sheet: @escaping () -> Sheet) {
        self._isPresented = isPresented; self.dismissOnScrim = dismissOnScrim; self.sheet = sheet
    }

    var body: some View {
        OnboardingSpanSheetLayout(split: OnboardingSheetSpan.hostLeading(pane)) {
            OnboardingSpanLeftDim(shown: OnboardingSheetSpan.leftDimShown(pane: pane, presented: isPresented)) {
                if dismissOnScrim { isPresented = false }
            }
            STSheetHost(isPresented: $isPresented, dismissOnScrim: dismissOnScrim, sheet: sheet)
        }
        .ignoresSafeArea(.container, edges: .horizontal)
    }
}

// MARK: - 第 2 步的两个气泡（一格带条时在页面里）

/// 第 2 步页面里的两个气泡（外屏 / 分屏，`OnboardingRules.sayBubblesInFlow`）：跟在街的下面，① 尖角朝上（指街）、② 尖角朝下（指掌柜条；掌柜被请到左格时不带，见 `showsNib`）。
/// 字照手机那两句（`OnboardingCopy.sayBubbleShop()` / `sayBubbleKeeper()`），点了 = 下一步（同手机覆盖层气泡）；写法同 55 页的文档流气泡 ③
/// （`STCoachBubble(…, flow: true)`），外面套一层读屏能按的 `Button`（同手机覆盖层里那两个）。
/// 整页是 `STPage`（能上下滚，底部已留 `stPane.footHeight`，最后一个气泡滚到底在掌柜条上面；尖角和影子另留 `flowKeeperClear`，见那个常数）。
enum OnboardingSayFlowBubble: Int, CaseIterable, Hashable {
    case shop = 1
    case keeper = 2

    /// 左上角的编号方块（手机覆盖层里也是 1、2）。
    var number: Int { rawValue }

    var direction: STCoachBubble.Direction {
        switch self {
        case .shop: return .up
        case .keeper: return .down
        }
    }

    /// 画不画尖角：① 一直画（朝上指街）；② 平常画（朝下指它底下的掌柜条），引导里掌柜被请到左格看答案时（`router.onboardingKeeperPeek`，稿图 231 / 232）不画 ——
    /// 条这时回到左格底下了，不在这个气泡下面，尖角指不到东西（kit.css `.coach.nonib::after { display: none }`；稿图 230 / 230b / 236 条和气泡在同一格，照旧带尖角）。
    func showsNib(keeperPeek: Bool) -> Bool {
        !(self == .keeper && keeperPeek)
    }

    /// 上外边距：① 离街底 22（设计答复 §25「离上一块 22」），② 离 ① 22（`flow` 气泡自带的）。
    var topMargin: CGFloat {
        switch self {
        case .shop: return OnboardingSpanMetrics.flowShopGap
        case .keeper: return OnboardingSpanMetrics.flowBubbleTop
        }
    }

    /// 下外边距：只有最后一个（②）留 `flowKeeperClear`，让朝下的尖角和硬影子滚到底时不被 foot 盖住。
    var bottomMargin: CGFloat {
        switch self {
        case .shop: return 0
        case .keeper: return OnboardingSpanMetrics.flowKeeperClear
        }
    }

    func copy(lang: String = AppLanguage.current) -> (text: String, bold: [String]) {
        switch self {
        case .shop: return OnboardingCopy.sayBubbleShop(lang: lang)
        case .keeper: return OnboardingCopy.sayBubbleKeeper(lang: lang)
        }
    }

    /// 这一格要摆哪几个：一格带条 = ① ②，竖着拿、掌柜被请到下格看答案时的上格也是（`keeperPeek`，稿图 232）；别的（手机、撑满、竖着撑满整块屏）= 空。
    static func bubbles(for pane: STPaneMetrics, keeperPeek: Bool = false) -> [OnboardingSayFlowBubble] {
        OnboardingRules.sayBubblesInFlow(pane, keeperPeek: keeperPeek) ? allCases : []
    }
}
