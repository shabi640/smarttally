//
//  STBottomSheet.swift —— kit.js `sheet({ title, sub, body, btns, foot })` / kit.css `.sheet` `.scrim`（就地操作的底部弹层）
//
//  .scrim { position: absolute; inset: 0; background: --scrim; z-index: 50 }
//  .sheet { position: absolute; left: 0; right: 0; bottom: 0; z-index: 51; background: --panel; color: --ink;
//           border-top: 3px solid --lime; padding: 10px 16px 34px }
//  .sheet .grab { width: 44px; height: 4px; background: --lime; margin: 0 auto 12px }
//  .sheet .st b { display: block; font: 900 18px/1.3; color: --ink }
//  .sheet .st small { display: block; font: 400 10px/1.5 mono; color: --ink-2; letter-spacing: .06em; margin-top: 4px }
//  按钮：.btrow（margin-top 12、gap 10、等宽）；foot：.note 居中（margin-top 12）
//  白天：.sheet { background: --white; border-top-color: --black }  .grab { background: --black }
//  弹层跟底色走（夜街深灰面板 + 顶上荧光黄；白天纸白 + 黑线）；里面的小票 / 欠条图 / 大金额框永远纸白；
//  字段、键盘、日期格、选店、芯片、列表跟面板走 —— 子组件读 `\.stInSheet`（这里设成 true）。
//  不是系统 sheet：STSheetHost 负责暗幕、从底部滑入、点暗幕关、让键盘。
//  顶边：border-top 3 + padding-top 10 ⇒ 抓手离面板顶 13（D2 订正：原来 3px 线叠在 10 的内边距里，抓手高 3、整张矮 3 ——
//        U8 37 / 48、U9 38 / 50 实拍都量到标题区比稿图高）。
//  键盘：宿主把「面板底边被键盘盖住多少」放进 `\.stKeyboardOverlap`；底边距 = `max(pane.sheetBottom, 这个数)`（`sheetBottom` 读度量表 `\.stPane`，手机默认 34，
//        下安全区 = 0 的 SE 那一份是 16），也就是从 `sheetBottom` 撑到这个数 ⇒ 底下的钮正好落在键盘顶上，
//        面板底色一直铺到屏幕底（键盘圆角后面、半透明的键盘底下看到的都是面板，不是暗幕）。`sheetBottom` 那截（手机上的 34）本来是给 home 条的，
//        键盘起来时 home 条在键盘里，所以不再另留（同 U2 / U5 各自垫高时的样子，U5 32 实拍过）。
//  foot：一句死字（`foot:`），或一段一段能点的（`footParts:` / `STSheetFoot`，68「坏了修过 · 记一笔」橙色那段）。
//
//  放不下（矮屏，例：iPhone SE）：整张弹层的理想高度比宿主给它的高度还高时，弹层最高长到宿主给的高度为止 ——
//        抓手 + 标题（+ 副标题）钉在上面，钮（和钮下面那行 foot）钉在下面，只有中间那段（`body:` 里的东西）能上下滑。
//        实现：外层竖排 `SheetColumn` 排法同 `STFlow`（外边距折叠照旧），多认一块「能滑的那块」，把超出的那截从它的高度里扣掉
//        （扣多少见 `STSheetOverflow.cut`）；中段包在 `SheetScroller` 里，中段的孩子由内层竖排 `SheetContentFlow` 照 `STFlow` 排，
//        只在结尾补一截（`STSheetOverflow.tail`），让「中段最后一块的下外边距」和「后面那块（钮 / foot）的上外边距」折叠出来的总间距和原来一样。
//  放得下时逐点不变：不扣高度；中段**根本不进 ScrollView**（和改之前一样直接排），只有真放不下时才换成 ScrollView。
//        原因（SE 上 62 中文那张放得下的弹层实拍量到的）：中段一直套在 ScrollView 里时，和 1.0 比有 20,704 个像素不同 —— 框、边线、底色全一样，
//        只有中段里的字，每个字形上下错不到 1 个像素。判断的成因（没单独验过）：ScrollView 是一个独立的平台视图，原点先取整到像素上，
//        里面的字再相对它取整，两次取整和原来一次取整（相对整页）落点不同。所以放得下时不能有 ScrollView。
//        放不下时：中段外面包一层 `SheetGivenHeight`，记下外层「给中段的高」；内层竖排量「中段内容的高」；
//        内容高 > 给的高 + 0.5 才把中段换成 ScrollView（`STSheetOverflow.scrolls`）。第一帧照原来的样子画（内容按理想高度排、会画出框），
//        量到了紧接着换成能滑的。
//  键盘起来时（`\.stKeyboardOverlap > 0`）底边距仍撑到键盘顶；这一段原来写「键盘起来时不收」，153-A 起改成也收（见下面「键盘起来时也收」）。
//        键盘起来时也不换中段的样子（`scrolls` 保持原值）：（153-A 之前外层键盘起来时不收、给中段的高 = 理想高，照判会判回「不滑」；现在外层也收，
//        照判会在键盘一起来、给的高缩小时把放得下的弹层判成「滑」。）两种照判都会换掉中段的视图 → 里面正在打字的输入框被拆掉、键盘收回 → 外层又变、判回去……来回打转。
//        键盘落回 0 时不另判：键盘是环境值，落回 0 时 `SheetScroller` 的 body 会重新求值，两个 `onGeometryChange` 的回调是这次求值新做的、
//        带着键盘 = 0；外层收了以后「给中段的高」变了，回调就判一次。（先判一次反而不行：那一下 `givenHeight` 还是键盘起来时的旧值，
//        会先判成「不滑」、随后外层收了又判回「滑」，来回换一次分支。）⚠️ 已知的边角：键盘起来时内容缩到放得下、键盘落回后两个高都没再变，
//        `scrolls` 会留在「滑」，直到下一次高度变化 —— 放得下的内容套着 ScrollView，字形可能有错不到 1 像素的偏差，没单独验过。
//  键盘起来时也收（题 153-A，下一版小屏 R2）：`SheetColumn(clamps: true)` 恒收 —— 外层给中段的高 = 宿主高 − 13 − 键盘高（`.padding(.bottom, keyboard)` 之后的提议），
//        标题 / 抓手钉上、钮 / foot 钉在键盘上，放得下的弹层 `cut` 仍是 0（一个像素不变）。键盘起来时**仍不换中段的样子**（`scrolls` 保持原值，上面那条）：
//        · 本来就在 ScrollView 里：照常截；把正在打字的那一格滚进看得见的地方（`SheetScrollReveal` 读 `STSheetFocusSpan`，目标 = `STSheetOverflow.revealOffset`）；
//        · 本来放得下、键盘起来才放不下（不进 ScrollView，换支会拆掉正在打字的输入框）：内容照旧排（不重建、不换分支），只是 `SheetGivenHeight` 把内容往上多放 `lift`、
//          外面套一个恒在的 `SheetSlotClip` 按给的高裁住（只在 `STSheetOverflow.shiftsContent` 为真时才真裁，其余时候裁口比内容大得多 = 无操作）；`lift` 只认 `STSheetOverflow.lift`。
//        正在打字的那一格在哪：`SheetFocusTracker` 听 UIKit 的 begin / endEditing 通知（输入框都是 SwiftUI 的 TextField，STField / STInputField / ReceiptTextField 共用，不用各改一遍），
//        换算成「中段内容里的上下沿」（内容坐标，扣掉了挪动量 / 滚动量）。
//  弹层最高 = 窗口高 − 窗口顶部安全区（题 153-A 在 SE 上真键盘验出来的补丁）：外层竖排的提议高度再按这个数收一次（`STSheetOverflow.limit`，窗口量法见 `STSheetScreen`）。
//        原因（SE 上实拍量到的）：宿主给的高有两种偏大 —— ① 套了 `.ignoresSafeArea()` 的本页弹层宿主（钱庄 / 账单 / 保修柜 / 报税盒）给的高含状态栏那一截，
//        放不下时弹层顶边落在 y = 0，3pt 线和抓手压在状态栏上（灵动岛机型标题会被岛盖住：68 登记保修键盘起来后 SE 上标题 y = 30.5、顶边 0.0）；
//        ② 壳的宿主在真键盘起来时给的高比屏高 − 顶部安全区多 7.75pt（45 记一笔进账 SE 上顶边 12.3，假键盘 `-v7FakeKeyboard 260` 下却是 20.0）。
//        壳的宿主没键盘时给的高正好 = 窗口高 − 顶部安全区，两数相等 ⇒ 放得下的弹层、键盘没起来的弹层一个像素不变。没有有限的提议高度（nil / 无穷）或取不到窗口时不另限。
//  放不下时一进来停在哪头：`STOverflowStart.anchor`（默认 nil = 停在顶上；改 `.bottom` = 滚到底，所有者的题 151）。现在只有弹层中段读它，进店页没接（见常量的注释）。
//  放不下、中段能滑时的截口（下一版小屏 N1，设计答复 141 第 2 条 + G5）：下面还有内容时中段下沿画一条 18 点渐隐、中段不在顶上时上沿画一条，颜色 = 面板底色；
//        滑到头那一条就没有；放得下的弹层不进 ScrollView，一条都没有（`SheetScrollFade`，判据 `STSheetScrollFade.edges`）。
//  放不下、中段能滑时点亮着的大金额框 = 把中段滚到底（下一版小屏 N2，设计答复 151 末尾那条）：中段最后一块是数字键盘，滚到底键盘就全露了。
//        ScrollView 那一支往中段里放环境值 `\.stSheetRevealEnd`（= 「滚到底」的动作，`SheetScrollReveal`，`.easeOut(duration: 0.22)` 同宿主，减弱动态时不带动画）；
//        放得下那一支不放（保持 nil）⇒ 大金额框不加手势、不加读屏特征，和改之前一样。点了做什么只认 `STSheetAmountTap.outcome`。只做弹层里的，进店页不做。
//  放不下、中段滚到底了就贴着底走（小屏第二轮 W8 件 1，设计 D2 第 1 条 / 141 第 4 条）：中段在底（`STSheetOverflow.isAtBottom`：最多能滑的量 > 1 且滚动量 ≥ 最大量 − 1）时，
//        内容变高 / 变矮（例：AA 弹层 N2 滚到底后再打数，说明小票多一行）仍停在底，整副键盘一直露着；不在底照旧顶上不动（拖到一半再打数，参照物 y 不变）。
//        实现 = `SheetScrollReveal` 里按「在底」给 ScrollView 挂 `.defaultScrollAnchor(.bottom, for: .sizeChanges)`（不在底给 nil）：ScrollView 在内容尺寸变的同一次布局里落定，
//        不是变完再 `scrollTo`，所以看不见「先往下掉再弹回来」。
//  钮行永远一排（题 619 A 第 20 处，`holdsRow: true`：打这张、本月电力）：钮放不下时字折两行、不改上下两排，钮行高不变 ⇒ 打数字时键盘不上下跳（见 `STButtonRow`）。
//  键盘槽（题 608 A，只有手机那一格 = `pane.kind == .phone && pane.compactHeight`，今天只有 SE；调用的人给了 `pad:` 才有）：数字键盘不再是中段的最后一块，
//        挪到「能滑的中段」和钮行之间（`SheetColumn` 的孩子、不带 `SheetScrollMark`），所以被截的只是上面的中段、键盘和钮永远整排看得见，截口 18 点渐隐落在键盘上方。
//        放得下时位置和原来在中段最后一块逐点相同（中段结尾补的那截按「后面那块 = 键盘，上边距 8」算，`STSheetOverflow.tail(nextTop: 8)`；SE 118 中文改前改后逐像素相同）。
//        键高由这里定（`padFit`，`STNumPadFit.sheetStep`：按键高 50 时的理想高度算差，打开期间只往下走），经环境值 `\.stNumPadForced` 交给键盘；槽里不往中段放「滚到底」。
//        放大显示的 320（`\.stTight`）上，从按下第一颗键起键高和行距锁死（`STPadLock`，题 619 A · 补修二）：打字时键盘不挪，中段放不下就在中段里滚。
//        别的屏宽 / 折叠屏 / 没给 `pad:` 的弹层不开槽：键盘留在中段里（调用的人按 `STNumPadFit.slotsPadInSheet` 把键盘放进 `body:` 或 `pad:`），视图树和原来一样。
//        打这张 / 本月电力（题 619 A · T2）也给 `pad:`，但带 `padSlot: .tightOnly`：只有放大显示的 320（`\.stTight`）开槽，SE 上键盘照旧在中段里。
//

import SwiftUI
import UIKit

/// 弹层中段放不下时一进来停在哪头。
/// `nil` = 停在顶上，从头开始（现在的默认，也是放得下时的样子）；`.bottom` = 一进来滚到底（让键盘 / 金额框全露）。
/// 现在只有弹层（`STBottomSheet` 的中段）读这个常量 —— 所有者的题 151，他定了就改这一行（单测 `STBottomSheetOverflowTests` 钉着默认值，改了要一起改）。
/// 进店页（`ShopPayPage`）的页面 ScrollView 没接：它本来就能上下滑，接上一行 `.defaultScrollAnchor` 会让 ShopPayPage 的类型深度变深
///（领班实测 ShopPayPage.o 峰值 50624 → 59024 B）。所有者要是选了「一进来滚到底」，要在 ShopPayPage 的页面 ScrollView 上加
/// `.defaultScrollAnchor(STOverflowStart.anchor, for: .initialOffset)`，并重量类型深度。
enum STOverflowStart {
    static let anchor: UnitPoint? = nil
}

/// 弹层放不下时的两个纯函数（单测直接测它们；排版和结尾补间距都只认这里，不各算一遍）。
enum STSheetOverflow {
    /// 超出多少算「放不下」（pt）。≤ 这个数当放得下，免得浮点尾巴让弹层在放得下时也进收缩那条路。
    static let tolerance: CGFloat = 0.5

    /// 要从「能滑的那块」扣掉多少高度。
    /// - ideal：整列照理想高度排出来的总高；proposed：宿主 / 上层给的高度（nil = 没给）；
    /// - clamps：键盘没起来才收；hasScroller：有没有「能滑的那块」。
    /// 放得下（超出 ≤ 0.5）、不收、没提议高度（nil / 无穷）、没有能滑的那块，都扣 0；放不下才返回超出量。
    static func cut(ideal: CGFloat, proposed: CGFloat?, clamps: Bool, hasScroller: Bool) -> CGFloat {
        guard clamps, hasScroller, let proposed, proposed.isFinite else { return 0 }
        let over = ideal - proposed
        return over > tolerance ? over : 0
    }

    /// 中段该不该换成 ScrollView。
    /// - contentHeight：中段内容的高（内层竖排按理想高度排出来的）；givenHeight：外层实际给中段的高；keyboard：`\.stKeyboardOverlap`；current：现在的值。
    /// 键盘起来时（> 0）保持 current 不变；否则内容比给的高超出 0.5 以上才滑，放得下（含 ≤ 0.5 的浮点尾巴）都不滑。
    static func scrolls(contentHeight: CGFloat, givenHeight: CGFloat, keyboard: CGFloat, current: Bool) -> Bool {
        if keyboard > 0 { return current }
        return contentHeight > givenHeight + tolerance
    }

    /// 外层竖排的提议高度再按「窗口高 − 窗口顶部安全区」收一次，免得弹层顶进状态栏（见文件头）。
    /// - proposed：宿主给外层竖排的高（nil / 无穷 = 没给，原样返回）；screenMax：窗口高 − 窗口顶部安全区（nil = 取不到窗口，不另限）；
    /// - reserve：竖排外面弹层自己加的上下边距（顶 13 + 底 `max(pane.sheetBottom, 键盘)`，手机上 `sheetBottom` = 34）。
    /// 取小的那个；窗口放不下 reserve 时给 0（不给负数）。
    static func limit(proposed: CGFloat?, screenMax: CGFloat?, reserve: CGFloat) -> CGFloat? {
        guard let proposed, proposed.isFinite, let screenMax else { return proposed }
        return min(proposed, max(0, screenMax - reserve))
    }

    /// 中段现在是不是「滚到底了」（小屏第二轮 W8 件 1，设计 D2 第 1 条）：最多能滑的量 > 1（真有得滑），且滚动量 ≥ 最大量 − 1（1 点吃浮点尾巴；回弹拉过头也算）。
    /// 放得下（没得滑）的算「不在底」：内容之后再长出来时停在顶上，不被当成「在底」往下拽。
    static func isAtBottom(offset: CGFloat, viewport: CGFloat, content: CGFloat) -> Bool {
        let maxOffset = content - viewport
        return maxOffset > atBottomSlack && offset >= maxOffset - atBottomSlack
    }

    /// `isAtBottom` 的浮点余量（pt）。
    static let atBottomSlack: CGFloat = 1

    /// 正在打字的那一格离看得见的边留多少（pt）。
    static let focusMargin: CGFloat = 10

    /// 把「正在打字的那一格」（内容坐标里的 [focusTop, focusBottom]）露进看得见的那段 [offset, offset + viewport]，返回新的 offset。
    /// 先保证下沿（+ 余量）进来、再保证上沿（− 余量）进来（格子比视口还高时上沿优先），最后夹在 0 … 内容高 − 视口。已经看得见 ⇒ 原样返回 current。
    static func revealOffset(current: CGFloat, viewport: CGFloat, contentHeight: CGFloat, focusTop: CGFloat, focusBottom: CGFloat) -> CGFloat {
        let maxOffset = max(0, contentHeight - viewport)
        var target = current
        let bottomNeed = focusBottom + focusMargin - viewport
        if bottomNeed > target { target = bottomNeed }
        let topLimit = focusTop - focusMargin
        if topLimit < target { target = topLimit }
        return min(max(0, target), maxOffset)
    }

    /// 键盘起来、中段不进 ScrollView、又放不下时：要不要「裁 + 挪」。键盘没起来 / 已经是 ScrollView / 还没量到 / 放得下，都不。
    static func shiftsContent(contentHeight: CGFloat?, givenHeight: CGFloat?, keyboard: CGFloat, scrolls: Bool) -> Bool {
        guard keyboard > 0, !scrolls, let contentHeight, let givenHeight else { return false }
        return contentHeight > givenHeight + tolerance
    }

    /// 不进 ScrollView 那一支把内容往上挪多少（≥ 0）。没有正在打字的格子 / 放得下 ⇒ 0（停在顶上）；不超过「内容高 − 给的高」。
    static func lift(contentHeight: CGFloat, viewport: CGFloat, focusTop: CGFloat?, focusBottom: CGFloat?) -> CGFloat {
        guard viewport.isFinite, let focusTop, let focusBottom else { return 0 }
        guard contentHeight > viewport + tolerance else { return 0 }
        return revealOffset(current: 0, viewport: viewport, contentHeight: contentHeight, focusTop: focusTop, focusBottom: focusBottom)
    }

    /// 内层竖排结尾要补的一截：`collapse(最后一块的下外边距, 后面那块的上外边距) − 后面那块的上外边距`。
    /// 外层再把「上下外边距都是 0 的中段」和后面那块折叠（正的上外边距：`collapse(0, nextTop) = nextTop`），
    /// 两截加起来正好是原来 `STFlow` 里 `collapse(最后一块的下外边距, nextTop)`；后面什么都没有时（nextTop = 0）补的就是原来结尾的下外边距。
    static func tail(prevBottom: CGFloat?, nextTop: CGFloat) -> CGFloat {
        STFlow.collapse(prevBottom ?? 0, nextTop) - nextTop
    }
}

/// 弹层最高能长到多少：前台窗口的高 − 窗口顶部安全区（状态栏 / 灵动岛那一截）。取不到窗口 = nil。
/// 在排版时读（`SheetColumn` 里），转屏 / 分屏跟着变。写法同 `KeeperConsentFit.windowTopInset` / `STPrintedOverlay.windowBottomInset`
///（宿主自己忽略了安全区，从它的几何里读不到这个数）。
@MainActor
enum STSheetScreen {
    static func maxHeight() -> CGFloat? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let window = scene?.keyWindow ?? scene?.windows.first else { return nil }
        return window.bounds.height - window.safeAreaInsets.top
    }
}

/// 中段能滑时，截口那两条渐隐的判据与尺寸（设计答复 141 第 2 条 + G5，下一版小屏 N1）。纯函数，单测直接测；
/// 画的地方只有 `SheetScrollFade`（下面），「画不画」只认这里。放得下（`scrolls == false`）的弹层不进 ScrollView，也就没有这两条。
enum STSheetScrollFade {
    /// 渐隐的高（G5：18 点，同订阅页钮上沿那条 `PaywallDock.fadeHeight`）。
    static let height: CGFloat = 18
    /// 浮点余量（同 `STSheetOverflow.tolerance`）：差不到这么多当作已经在头 / 在底。
    static let tolerance: CGFloat = STSheetOverflow.tolerance

    /// 哪一头还有被截住的内容。`top`：中段不在顶上，标题区下沿那条要画；`bottom`：下面还有内容，钮那一排上沿那条要画。
    struct Edges: Equatable {
        var top: Bool
        var bottom: Bool
    }

    /// 由 ScrollView 的几何量判断。offset = `contentOffset.y`；contentHeight = `contentSize.height`；containerHeight = `containerSize.height`；
    /// insetTop / insetBottom = `contentInsets`（弹层中段里一般是 0；算法同设置页 `SettingsPage` 量「滑到底了没有」那一处）。
    /// 已滑过的量 = offset + insetTop（回弹拉过头时为负，不算「不在顶上」）；最多能滑的量 = 内容 + 上下内边距 − 容器；两头各留 0.5 的浮点余量。
    static func edges(offset: CGFloat, contentHeight: CGFloat, containerHeight: CGFloat,
                      insetTop: CGFloat = 0, insetBottom: CGFloat = 0) -> Edges {
        let scrolled = offset + insetTop
        let maxScroll = contentHeight + insetTop + insetBottom - containerHeight
        return Edges(top: scrolled > tolerance, bottom: maxScroll - scrolled > tolerance)
    }

    /// 还没量到几何时先按「一进来停在哪头」（`STOverflowStart.anchor`）猜：nil / `.top` = 停在顶上，只有下沿那条；`.bottom` = 停在底，只有上沿那条；
    /// 在中间两条都有。量到之后以 `edges` 为准。（进 ScrollView 那一支的弹层，内容一定比给的高，所以「停在顶上」一定有下沿那条。）
    static func initial(anchor: UnitPoint?) -> Edges {
        let y = anchor?.y ?? 0
        return Edges(top: y > 0, bottom: y < 1)
    }
}

/// 弹层里点大金额框做什么（下一版小屏 N2，设计答复 151 末尾那条）。纯函数，单测直接测。
/// - lit：这个框现在亮着（单个数框 `STAmountBox` 永远算亮着；两个数框 `OwedAmountHalf` 看是不是键盘正在填的那个）；
/// - canReveal：能不能把中段滚到底（= `\.stSheetRevealEnd` 非 nil，只有放不下、中段在 ScrollView 里时才有）。
/// 亮着且能滚 ⇒ 滚到底；其余都照旧（单个数框什么都不发生；两个数框里没亮的那个照旧换焦点，亮着却没法滚的也照旧走原来的点按）。
enum STSheetAmountTap {
    enum Outcome: Equatable {
        /// 把中段滚到底。
        case reveal
        /// 照旧。
        case asBefore
    }

    static func outcome(lit: Bool, canReveal: Bool) -> Outcome {
        lit && canReveal ? .reveal : .asBefore
    }
}

/// 弹层中段「滚到底」的动作：`SheetScrollWrap` 只在 ScrollView 那一支（放不下、能滑）里设；放得下时是默认的 nil，读它的人（大金额框）就什么都不加。
/// 默认值写成计算属性：非 Sendable 的闭包类型不能放 `static let`。
struct STSheetRevealEndKey: EnvironmentKey {
    static var defaultValue: (() -> Void)? { nil }
}

extension EnvironmentValues {
    var stSheetRevealEnd: (() -> Void)? {
        get { self[STSheetRevealEndKey.self] }
        set { self[STSheetRevealEndKey.self] = newValue }
    }
}

/// 正在打字的那一格在中段内容里的上下沿（内容坐标：扣掉了不进 ScrollView 那一支的挪动量和 ScrollView 的滚动量）。
struct STSheetFocusSpan: Equatable {
    var top: CGFloat
    var bottom: CGFloat
}

/// 中段内容在屏幕上的框（`.global`）；放在引用里、不进 @State：弹层滑入时每帧都会变，不该每帧重画。
private final class SheetFlowFrame {
    var rect: CGRect = .zero
    weak var field: UIView?
}

/// 听 UIKit 的 begin / endEditing 通知（SwiftUI 的 TextField 底下就是 UITextField / UITextView），记下正在打字的那一格在中段内容里的上下沿。
/// 不认中段以外的输入框（中心点不在中段内容框里就忽略）。量两次（当场一次、0.35 秒后一次）：弹层滑入 / 键盘起来的动画里当场量可能偏一点，两次都取内容坐标，重复无害。
private struct SheetFocusTracker: ViewModifier {
    @Binding var span: STSheetFocusSpan?
    @State private var box = SheetFlowFrame()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.rect = $0 }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { began($0) }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { began($0) }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { ended($0) }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification)) { ended($0) }
    }

    private func began(_ note: Notification) {
        guard let view = note.object as? UIView else { return }
        box.field = view
        _ = measure(view)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            if box.field === view { _ = measure(view) }
        }
    }

    private func ended(_ note: Notification) {
        guard let view = note.object as? UIView, box.field === view else { return }
        box.field = nil
        span = nil
    }

    /// 量一次：成了（格子在中段里）返回 true。
    private func measure(_ view: UIView) -> Bool {
        let r = view.convert(view.bounds, to: nil)
        let flow = box.rect
        guard r.midY >= flow.minY - 1, r.midY <= flow.maxY + 1, r.midX >= flow.minX, r.midX <= flow.maxX else { return false }
        let next = STSheetFocusSpan(top: r.minY - flow.minY, bottom: r.maxY - flow.minY)
        if next != span { span = next }
        return true
    }
}

/// 「能滑的那块」的标记（只有 `SheetColumn` 读）。
private struct SheetScrollMark: LayoutValueKey {
    static let defaultValue = false
}

/// 弹层外层竖排：排法逐点同 `STFlow`（外边距折叠用 `STFlow.collapse`，孩子的提议 = `(宽, nil)`，放的时候 = `(宽, 它的高)`）；
/// 只多一件事：键盘没起来（`clamps`）、整列理想总高超出提议高度时，把超出的那截从带 `SheetScrollMark` 的孩子的高度里扣掉。
private struct SheetColumn: Layout {
    var clamps: Bool
    /// 竖排外面弹层自己加的上下边距（顶 13 + 底 `max(pane.sheetBottom, 键盘)`，手机上 `sheetBottom` = 34）；`STSheetOverflow.limit` 用它把提议高度收到「窗口高 − 顶部安全区」以内。
    var reserve: CGFloat = 0

    /// 整列照理想高度排一遍：理想总高、最宽孩子、能滑那块的理想高（没有 = nil）。逐行同 `STFlow.sizeThatFits`。
    private func measure(_ subviews: Subviews, width: CGFloat?) -> (total: CGFloat, maxWidth: CGFloat, scroller: CGFloat?) {
        var y: CGFloat = 0, maxW: CGFloat = 0
        var prevBottom: CGFloat? = nil
        var scroller: CGFloat? = nil
        for sv in subviews {
            let m = sv.stMargins
            y += prevBottom.map { STFlow.collapse($0, m.top) } ?? m.top
            let s = sv.sizeThatFits(ProposedViewSize(width: width, height: nil))
            y += s.height
            maxW = max(maxW, s.width)
            if sv[SheetScrollMark.self] { scroller = s.height }
            prevBottom = m.bottom
        }
        y += prevBottom ?? 0
        return (y, maxW, scroller)
    }

    /// 实际从能滑那块扣掉多少（扣到它的高度为 0 为止，不再往下扣）。`sizeThatFits` 和 `placeSubviews` 共用这一处。
    private func applied(total: CGFloat, scroller: CGFloat?, proposedHeight: CGFloat?) -> CGFloat {
        // 排版在主线程（`Layout` 的回调）；万一不在就不另限（和这条补丁之前一样），不去触发 assumeIsolated 的断言
        let screen: CGFloat? = Thread.isMainThread ? MainActor.assumeIsolated { STSheetScreen.maxHeight() } : nil
        let limit = STSheetOverflow.limit(proposed: proposedHeight, screenMax: screen, reserve: reserve)
        let cut = STSheetOverflow.cut(ideal: total, proposed: limit, clamps: clamps, hasScroller: scroller != nil)
        return min(cut, scroller ?? 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let m = measure(subviews, width: proposal.width)
        let a = applied(total: m.total, scroller: m.scroller, proposedHeight: proposal.height)
        return CGSize(width: proposal.width ?? m.maxWidth, height: m.total - a)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // 用传进来的 proposal.height（和 sizeThatFits 同一个数），不用 bounds：bounds 是已经收完的高度，再拿它算会把「放得下」算成「超出 0」。
        let m = measure(subviews, width: bounds.width)
        let a = applied(total: m.total, scroller: m.scroller, proposedHeight: proposal.height)
        var y = bounds.minY
        var prevBottom: CGFloat? = nil
        for sv in subviews {
            let margins = sv.stMargins
            y += prevBottom.map { STFlow.collapse($0, margins.top) } ?? margins.top
            let s = sv.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let h = sv[SheetScrollMark.self] ? max(0, s.height - a) : s.height
            sv.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h
            prevBottom = margins.bottom
        }
    }
}

/// 中段里孩子的竖排：排法逐点同 `STFlow`，唯一区别是结尾 —— `STFlow` 加最后一块的下外边距，这里加 `STSheetOverflow.tail`
/// （`nextTop` = 中段后面紧跟着那块的上外边距：钮 / foot 都是 12，什么都没有是 0）。
private struct SheetContentFlow: Layout {
    var nextTop: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var y: CGFloat = 0, maxW: CGFloat = 0
        var prevBottom: CGFloat? = nil
        for sv in subviews {
            let m = sv.stMargins
            y += prevBottom.map { STFlow.collapse($0, m.top) } ?? m.top
            let s = sv.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            y += s.height
            maxW = max(maxW, s.width)
            prevBottom = m.bottom
        }
        y += STSheetOverflow.tail(prevBottom: prevBottom, nextTop: nextTop)
        return CGSize(width: proposal.width ?? maxW, height: y)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        var prevBottom: CGFloat? = nil
        for sv in subviews {
            let m = sv.stMargins
            y += prevBottom.map { STFlow.collapse($0, m.top) } ?? m.top
            let s = sv.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            sv.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: s.height))
            y += s.height
            prevBottom = m.bottom
        }
    }
}

/// 只有一个孩子的小竖排：自己报「提议高 ?? 孩子的理想高」（提议宽同理），孩子一律从左上角放、提议 `(宽, 给的高)`。
/// 外层 `SheetColumn` 量它时给 nil 高 ⇒ 报理想高（和改之前一样）；放得下时 `place` 给的就是理想高 ⇒ 一模一样；
/// 放不下时给的是扣过的高 ⇒ 这里报扣过的高，里面的内层竖排照旧按理想高度排（不看提议高度，第一帧会画出框）。
/// 提议高度给孩子，是因为换成 ScrollView 之后它要按这个高度截（内层竖排不看提议高度，给它也一样）。
private struct SheetGivenHeight: Layout {
    /// 内容往上多放多少（键盘起来、不进 ScrollView、放不下时 `STSheetOverflow.lift` 给的；平时 0 = 和改之前一样）。
    var lift: CGFloat = 0

    /// 有限的提议才算数（nil / 无穷当没给）。
    private static func finite(_ v: CGFloat?) -> CGFloat? {
        guard let v, v.isFinite else { return nil }
        return v
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let sv = subviews.first else { return .zero }
        let ideal = sv.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: Self.finite(proposal.width) ?? ideal.width, height: Self.finite(proposal.height) ?? ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.minY - lift), anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// 套不套 ScrollView：放进 ViewModifier 里，让中段的类型只在这一处出现（`Content` 占位类型）；
/// 写成 `if scrolls { ScrollView { 中段 } } else { 中段 }` 会让中段的类型出现两次，没碰的弹层用户（别处的页面）类型深度变深。
/// - `scrolls == false`：原样返回，**不进 ScrollView**、不加任何 scroll 修饰；
/// - `scrolls == true`：ScrollView（左右撑到面板边，往右下画的硬影被裁时不被裁掉一截），`.basedOnSize` 回弹，一进来停在 `STOverflowStart.anchor`；
///   截口两条渐隐（下一版小屏 N1，`SheetScrollFade`）：下面还有内容时下沿画一条、不在顶上时上沿画一条；
///   「滚到底」（下一版小屏 N2，`SheetScrollReveal`）：接一个滚动位置，往中段里放环境值 `\.stSheetRevealEnd`。
private struct SheetScrollWrap: ViewModifier {
    var scrolls: Bool
    var focus: STSheetFocusSpan?
    /// 要不要往中段里放「滚到底」（`\.stSheetRevealEnd`）：键盘钉在槽里时（题 608 A）键盘不在中段里，不用滚。
    var reveals: Bool = true

    func body(content: Content) -> some View {
        if scrolls {
            ScrollView(.vertical) {
                content.padding(.horizontal, 16)               // 面板左右的 16：ScrollView 撑到面板边（下面 -16），内容仍然落在原来的位置
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(STOverflowStart.anchor, for: .initialOffset)
            .modifier(SheetScrollReveal(focus: focus, reveals: reveals))         // 滚动位置 + 往中段里放「滚到底」（N2）+ 把正在打字的那一格滚进来（153-A）
            .modifier(SheetScrollFade())                       // 挂在 -16 之前：渐隐跟 ScrollView 一样宽（撑到面板边），不是只盖中间那截
            .padding(.horizontal, -16)
        } else {
            content
        }
    }
}

/// 弹层中段能滑时的截口渐隐（设计答复 141 第 2 条 + G5）：不加箭头、不加字，只有被截住的内容本身 + 18 点从透明到面板底色的渐变。
/// 下沿（贴着钉住的钮那一排的上沿）下面还有内容时画；上沿（贴着钉住的标题区的下沿）中段不在顶上时画；滑到头那一条就没有。
/// 「还有没有」用 `onScrollGeometryChange` 量（判据在 `STSheetScrollFade.edges`）；状态放在这里，不放进 `SheetScroller` 的 body。
/// 面板底色同 `STBottomSheet.body`：夜街 `ST.Color.panel`、白天 `ST.Color.white`。渐隐不接点击、读屏跳过。
private struct SheetScrollFade: ViewModifier {
    @State private var edges = STSheetScrollFade.initial(anchor: STOverflowStart.anchor)
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let base = scheme == .light ? ST.Color.white : ST.Color.panel
        content
            .onScrollGeometryChange(for: STSheetScrollFade.Edges.self) { geo in
                STSheetScrollFade.edges(offset: geo.contentOffset.y, contentHeight: geo.contentSize.height,
                                        containerHeight: geo.containerSize.height,
                                        insetTop: geo.contentInsets.top, insetBottom: geo.contentInsets.bottom)
            } action: { _, new in
                if new != edges { edges = new }
            }
            .overlay(alignment: .top) {
                if edges.top { SheetFadeBand(color: base, fadesDown: true) }
            }
            .overlay(alignment: .bottom) {
                if edges.bottom { SheetFadeBand(color: base, fadesDown: false) }
            }
    }
}

/// 一条渐隐：高 `STSheetScrollFade.height`，左右铺满。`fadesDown == true` = 上沿那条（上面是底色、往下渐隐成透明）；
/// `false` = 下沿那条（上面透明、往下渐变成底色）。
private struct SheetFadeBand: View {
    var color: Color
    var fadesDown: Bool

    var body: some View {
        LinearGradient(colors: fadesDown ? [color, color.opacity(0)] : [color.opacity(0), color],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: STSheetScrollFade.height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 中段能滑时把「滚到底」交给里面的人（下一版小屏 N2，设计答复 151 末尾那条）：给 ScrollView 接一个 iOS 18 的 `ScrollPosition`，
/// 并把 `pos.scrollTo(edge: .bottom)` 包成环境值 `\.stSheetRevealEnd` 往下放 —— 大金额框（`STAmountBox`）/ 两个数框里亮着的那个（`OwedAmountHalf`）点了就调它。
/// 中段最后一块是数字键盘，滚到底键盘全露。动画 `.easeOut(duration: 0.22)` 同 `STSheetHost`；减弱动态时直接跳。
/// 状态放在这里，不放进 `SheetScroller` 的 body；只挂在 ScrollView 那一支上（放得下的弹层不进来，环境值保持 nil）。
/// 不碰 `.defaultScrollAnchor`（一进来停在 `STOverflowStart.anchor`）和 `SheetScrollFade`（它自己量 `onScrollGeometryChange`，程序滚动也量得到）。
private struct SheetScrollReveal: ViewModifier {
    var focus: STSheetFocusSpan?
    var reveals: Bool = true
    @State private var position = ScrollPosition()
    @State private var metrics = SheetScrollMetricsBox()
    /// 中段现在滚到底了没有（`STSheetOverflow.isAtBottom`）：在底时内容 / 视口变了就仍停在底（下面 `.defaultScrollAnchor(… for: .sizeChanges)`）；不在底照旧顶上不动。
    @State private var atBottom = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .defaultScrollAnchor(atBottom ? UnitPoint.bottom : nil, for: .sizeChanges)   // 小屏第二轮 W8 件 1（D2 第 1 条）：在底就贴着底走（N2 滚到底后再打数、说明小票变高 / 变矮，整副键盘一直露着）；ScrollView 在同一次布局里落定，不先掉下去再弹回来
            .environment(\.stSheetRevealEnd, reveals ? revealEnd : nil)
            .onScrollGeometryChange(for: SheetScrollMetrics.self) { geo in
                SheetScrollMetrics(offset: geo.contentOffset.y, viewport: geo.containerSize.height, content: geo.contentSize.height)
            } action: { old, new in
                metrics.value = new
                let bottom = STSheetOverflow.isAtBottom(offset: new.offset, viewport: new.viewport, content: new.content)
                if bottom != atBottom { atBottom = bottom }
                if old.viewport != new.viewport { revealFocus() }     // 键盘起来 / 落下、中段的高变了：再对一次
            }
            .onChange(of: focus) { _, _ in revealFocus() }
    }

    private var revealEnd: () -> Void {
        let animation: Animation? = reduceMotion ? nil : .easeOut(duration: 0.22)
        return {
            withAnimation(animation) { position.scrollTo(edge: .bottom) }
        }
    }

    /// 正在打字的那一格不在看得见的那段里就滚进来（已经看得见 = 什么都不做；用户自己滑开不会被拽回来，只在格子 / 视口变时才对）。
    private func revealFocus() {
        guard let focus else { return }
        let m = metrics.value
        let target = STSheetOverflow.revealOffset(current: m.offset, viewport: m.viewport, contentHeight: m.content,
                                                  focusTop: focus.top, focusBottom: focus.bottom)
        guard abs(target - m.offset) > STSheetOverflow.tolerance else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { position.scrollTo(y: target) }
    }
}

/// ScrollView 现在的滚动量 / 视口高 / 内容高（`SheetScrollReveal` 用）。
private struct SheetScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var viewport: CGFloat = 0
    var content: CGFloat = 0
}

/// 放在引用里、不进 @State：滚动时每帧都在变，只在要对的时候读。
private final class SheetScrollMetricsBox {
    var value = SheetScrollMetrics()
}

/// 中段那一格的裁口：恒在（不换分支、不重建）。`clips == false` 时裁口比内容大得多（左右各 32、上下各 4000）= 无操作；
/// `clips == true`（键盘起来、不进 ScrollView、放不下）才真按给的高裁，左右仍留 32（右下的硬影不被裁）。
private struct SheetSlotClip: ViewModifier {
    var clips: Bool

    private struct Cut: Shape {
        var clips: Bool
        func path(in rect: CGRect) -> Path {
            Path(rect.insetBy(dx: -32, dy: clips ? 0 : -4000))
        }
    }

    func body(content: Content) -> some View {
        content.clipShape(Cut(clips: clips))
    }
}

/// 弹层中段（`body:` 里的东西）。两种样子二选一（`scrolls`，由 `SheetScrollWrap` 换）：
/// - 放得下（默认，也是第一帧）：只有内层竖排，**不进 ScrollView** —— 和 1.0 直接排在外层里一样，逐像素同（原因见文件头）；
/// - 放不下：内层竖排放进 ScrollView。
/// 怎么知道放不下：外面包一层 `SheetGivenHeight` 记「外层给中段的高」，内层竖排（`SheetScrollWrap` 里面那一层）记「中段内容的高」，
/// 两样谁变了就判一次（两样都量到了才判）。键盘起来时不判（见文件头）。
private struct SheetScroller<Content: View>: View {
    var nextTop: CGFloat
    /// 键盘钉在槽里时 false（题 608 A）：不往中段里放「滚到底」。
    var reveals: Bool
    /// 键盘槽用：每次判完，把「中段被截掉多少」（= 内容的高 − 给的高）交上去；没有键盘槽 = nil，什么都不做。
    var onCut: ((CGFloat) -> Void)?
    /// 换店那张用（`onMiddleSizes(_:)`）：每次判完交「内容的高、给的高」两个数；平时 nil。
    var onSizes: ((CGFloat, CGFloat) -> Void)?
    var content: Content
    /// 现在是不是 ScrollView 那一支。进来先当放得下。
    @State private var scrolls = false
    /// 外层给中段的高 / 中段内容的高；没量到前是 nil（只量到一边就判会把放得下的判成放不下）。
    @State private var givenHeight: CGFloat?
    @State private var contentHeight: CGFloat?
    /// 正在打字的那一格在中段内容里的上下沿（`SheetFocusTracker` 写）；没有 = nil。
    @State private var focus: STSheetFocusSpan?
    @Environment(\.stKeyboardOverlap) private var keyboard

    init(nextTop: CGFloat, reveals: Bool = true, onCut: ((CGFloat) -> Void)? = nil,
         onSizes: ((CGFloat, CGFloat) -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.nextTop = nextTop; self.reveals = reveals; self.onCut = onCut; self.onSizes = onSizes; self.content = content()
    }

    var body: some View {
        // 键盘高度在这里取成局部值再交给回调（回调里不再读环境，免得读到上一次的）。
        let kb = keyboard
        // 键盘起来、中段不进 ScrollView 又放不下：裁住 + 往上挪，让正在打字的那一格露出来（见文件头；其余时候 shifts = false、lift = 0，一个像素不变）。
        let shifts = STSheetOverflow.shiftsContent(contentHeight: contentHeight, givenHeight: givenHeight, keyboard: kb, scrolls: scrolls)
        let lift = shifts ? STSheetOverflow.lift(contentHeight: contentHeight ?? 0, viewport: givenHeight ?? 0,
                                                 focusTop: focus?.top, focusBottom: focus?.bottom) : 0
        // 量「内容的高」挂在内层竖排上（在 SheetScrollWrap 里面、ScrollView 里面），两支都量得到内容的高；挂到外面量到的会是 ScrollView 的高。
        let flow = SheetContentFlow(nextTop: nextTop) { content }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                contentHeight = new
                judge(keyboard: kb)
            }
            .modifier(SheetFocusTracker(span: $focus))
        SheetGivenHeight(lift: lift) {
            flow.modifier(SheetScrollWrap(scrolls: scrolls, focus: focus, reveals: reveals))
        }
        .modifier(SheetSlotClip(clips: shifts))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
            givenHeight = new
            judge(keyboard: kb)
        }
    }

    /// 只在真变了时赋值（别每次 geometry 回调都写 `scrolls`）。
    private func judge(keyboard: CGFloat) {
        guard let givenHeight, let contentHeight else { return }
        let next = STSheetOverflow.scrolls(contentHeight: contentHeight, givenHeight: givenHeight, keyboard: keyboard, current: scrolls)
        if next != scrolls { scrolls = next }
        if let onCut, keyboard == 0 { onCut(contentHeight - givenHeight) }
        if let onSizes, keyboard == 0 { onSizes(contentHeight, givenHeight) }
    }
}

/// 弹层标题下面的副标题（mono 10 / 1.5、字距 .06em）：所有宽都一样（小屏这一轮起 402 及更宽也接，`wideJudged: true`：一行放得下 / 系统折得合规 / 判不准 = 原来的 `STRich.plain`，一个像素不挪）；
/// 带「 · 」的一行放不下，就只在「 · 」处折、「·」留在上一行行尾（W1，设计 DA §3 第一类；compact-switch I A9：66 英「23 receipts · £1,842 · 4.6 → today · Tax stickers」/「only」⇒
/// 「…4.6 → today ·」/「Tax stickers only」，连带 V 的 B 组 37、96、44、116、50 英 / 60 中）。`STFoldText(judgeDots: true, hyphen: .whenSplit)`：
/// 系统自己折得合规（只在「 · 」后断、没拆整块）的，还是原来那个 `Text`，一个像素不挪；读屏标签 = 原句。不带「 · 」的副标题一律原视图（W1 管不到）。
struct STSheetSubtitle: View {
    let text: String

    private static let style = STType.mono(10, lh: 1.5, em: 0.06)

    var body: some View {
        if text.contains(" · ") {
            STFoldText(text, style: Self.style, hyphen: .whenSplit, judgeDots: true, wideJudged: true, original: STRich.plain(text).stType(Self.style))
        } else {
            STRich.plain(text).stType(Self.style)
        }
    }
}

extension STBottomSheet {
    /// 中段每判一次就把「内容的高、给的高」交给 `action`（nil = 什么都不做）。只给没有键盘槽的弹层用。
    func onMiddleSizes(_ action: ((CGFloat, CGFloat) -> Void)?) -> Self {
        var copy = self
        copy.middleSizes = action
        return copy
    }
}

struct STBottomSheet<Content: View, Buttons: View, Pad: View>: View {
    var title: String
    var sub: String?
    var foot: String?
    var footParts: [STSheetFootPart] = []
    var content: Content
    var pad: Pad
    var buttons: Buttons
    /// 键盘槽给哪些屏开（见 `STPadSlot`）；调用的人用同一个值判 `body:` / `pad:`。
    var padSlot: STPadSlot = .compact
    /// 钮行放不下时字折两行、不改上下两排（见 `STButtonRow(holdsRow:)`）。
    var holdsRow = false
    /// 没有键盘槽的弹层想知道中段「内容的高、给的高」（换店那张在放大显示的 320 上用，`onMiddleSizes(_:)`）；平时 nil。
    var middleSizes: ((CGFloat, CGFloat) -> Void)? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.stKeyboardOverlap) private var keyboard
    @Environment(\.stPane) private var pane
    @Environment(\.stTight) private var tight
    /// 键盘槽里的键高（题 608 A）：打开时 50，量到被截了就往下走（`STNumPadFit.sheetStep`，只往下、不回头）；弹层关了再开重新判。没有槽 = 不写。
    @State private var padFit = STNumPadFit.Layout.normal
    /// 按过键没有（题 619 A · 补修二）：只在放大显示的 320（`\.stTight`）上用 —— 按过以后 `padFit` 不再变。
    @State private var padLock = STPadLock()

    /// 键盘槽（题 608 A）：`pad:` 里放数字键盘，只有手机那一格（SE）把它放在能滑的中段和钮行之间（钉住，不随中段滑）；
    /// 别的屏宽 / 折叠屏键盘留在中段里 —— 调用的人自己按 `STNumPadFit.slotsPadInSheet` 把键盘放进 `body:`（槽没开时）或 `pad:`（槽开时），所以非 SE 的视图树和没有槽时一样。
    init(title: String, sub: String? = nil, foot: String? = nil, footParts: [STSheetFootPart] = [], padSlot: STPadSlot = .compact,
         holdsRow: Bool = false,
         @ViewBuilder body: () -> Content, @ViewBuilder pad: () -> Pad, @ViewBuilder buttons: () -> Buttons) {
        self.title = title; self.sub = sub; self.foot = foot; self.footParts = footParts; self.padSlot = padSlot; self.holdsRow = holdsRow
        self.content = body(); self.pad = pad(); self.buttons = buttons()
    }

    var body: some View {
        let light = scheme == .light
        // 中段后面紧跟着那块的上外边距：钮（STButtonRow）/ foot（STNote、STSheetFoot）默认都是 12，什么都没有是 0。
        let slot = STNumPadFit.slotsPadInSheet(hasPad: Pad.self != EmptyView.self, pane: pane, only: padSlot, tight: tight)
        let nextTop: CGFloat = slot ? STNumPadFit.sheetPadTop : ((Buttons.self != EmptyView.self || foot != nil || !footParts.isEmpty) ? 12 : 0)
        SheetColumn(clamps: true, reserve: 13 + max(pane.sheetBottom, keyboard)) {   // 键盘起来时也收（题 153-A，见文件头）；reserve = 外面的上 13 + 下边距，给「窗口高 − 顶部安全区」那一收用；下边距读 `pane.sheetBottom`（默认 34），和下面真的 `.padding(.bottom)` 是同一个数
            Rectangle()
                .fill(light ? ST.Color.black : ST.Color.lime)
                .frame(width: 44, height: 4)
                .frame(maxWidth: .infinity)
                .stDefaultMargin(bottom: pane.compactHeight ? 8 : 12)   // 141 第 1 条前半：矮屏档（SE）抓手下 12 → 8；开关（`STPhoneTier.enabled`）关着时 `compactHeight` 恒 false，任何手机都是 12
            VStack(alignment: .leading, spacing: 0) {
                STRich.plain(title)
                    .stType(.sans(.black, 18, lh: 1.3))
                    .foregroundStyle(ST.Color.ink)
                if let sub {
                    STSheetSubtitle(text: sub)
                        .foregroundStyle(ST.Color.ink2)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if Content.self != EmptyView.self {
                SheetScroller(nextTop: nextTop, reveals: !slot, onCut: slot ? { cut in
                    // 放大显示的 320 上按过键就锁死：打字时内容长高 / 变矮的那一下，两个高是先后报上来的，会量出一个假的「被截」（打这张打到 9 位删一位就收键盘）
                    let next = STNumPadFit.sheetStep(current: padFit, cut: cut, locked: tight && padLock.pressed)
                    if next != padFit { padFit = next }
                } : nil, onSizes: middleSizes) { content }
                    .stMargin(top: 0, bottom: 0)                 // 外边距都挪进 SheetContentFlow 里折叠了，外层看见的是「上下都是 0 的一整块」
                    .layoutValue(key: SheetScrollMark.self, value: true)
            }
            if slot {
                pad.environment(\.stNumPadForced, padFit)       // 键盘钉在钮上面（题 608 A）：不带 `SheetScrollMark`，被截的只是上面的中段
                    .environment(\.stNumPadLock, padLock)
            }
            if Buttons.self != EmptyView.self {
                STButtonRow(holdsRow: holdsRow) { buttons }
            }
            if let foot {
                STNote(foot, center: true)
            } else if !footParts.isEmpty {
                STSheetFoot(parts: footParts)
            }
        }
        .environment(\.stInSheet, true)
        .padding(.top, 3 + 10)                       // border-top 3 + padding-top 10
        .padding(.horizontal, 16)
        .padding(.bottom, max(pane.sheetBottom, keyboard))   // padding-bottom 34（读 `pane.sheetBottom`，默认 34；SE 那一份 16）；键盘起来时撑到键盘顶（见文件头）
        .frame(maxWidth: .infinity)
        // 手机 `.all` = 原来的默认；Duo 上面板的边贴着条那一列（条在安全区里），底色不许往条里铺（D3a-NOTES ②、契约 §6.2 末条）。
        .background(light ? ST.Color.white : ST.Color.panel, ignoresSafeAreaEdges: pane.kind == .phone ? .all : [])
        .overlay(alignment: .top) {
            Rectangle().fill(light ? ST.Color.black : ST.Color.lime).frame(height: 3)
        }
        .padding(.top, 0)
    }
}

extension STBottomSheet where Pad == EmptyView {
    init(title: String, sub: String? = nil, foot: String? = nil, footParts: [STSheetFootPart] = [], holdsRow: Bool = false,
         @ViewBuilder body: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        self.init(title: title, sub: sub, foot: foot, footParts: footParts, holdsRow: holdsRow, body: body, pad: { EmptyView() }, buttons: buttons)
    }
}

extension STBottomSheet where Buttons == EmptyView, Pad == EmptyView {
    init(title: String, sub: String? = nil, foot: String? = nil, footParts: [STSheetFootPart] = [],
         @ViewBuilder body: () -> Content) {
        self.init(title: title, sub: sub, foot: foot, footParts: footParts, body: body, pad: { EmptyView() }, buttons: { EmptyView() })
    }
}

/// foot 里的一段：字 + 能不能点（nil = 只是字）+ 橙色（稿图 68：`<span style="color:var(--orange)">坏了修过 · 记一笔</span>`）。
struct STSheetFootPart: Identifiable {
    let id: String
    let text: String
    var orange: Bool
    /// 这一段是一整句话、单独占一行（题 400：59 的「删这条规则 · 以后 <商家> 掌柜重新猜」）：横向撑满、居中、放不下自己折，和它原来在中段里的 `STNote(center: true)` 一个写法；
    /// 默认 false = 和别的段并排、不折行（68 的三段）。
    var wraps: Bool
    var action: (() -> Void)?

    init(id: String, text: String, orange: Bool = false, wraps: Bool = false, action: (() -> Void)? = nil) {
        self.id = id; self.text = text; self.orange = orange; self.wraps = wraps; self.action = action
    }
}

/// 弹层底下那行（kit.css `.note` 居中：mono 10px / 1.6、.04em、--ink-3、margin-top 12），一段一段各自能点，段间「 · 」。
/// 每段的触区补到 44（`stTouchTarget`）。放进 `STBottomSheet(footParts:)`，或者 body 里自己摆（按钮行在 body 里的弹层）。
/// （收编 U10 的 `WarrantyFoot`：样子逐条照它，U10 68 实拍对过。）
struct STSheetFoot: View {
    let parts: [STSheetFootPart]

    init(parts: [STSheetFootPart]) { self.parts = parts }

    static let type = STType.mono(10, lh: 1.6, em: 0.04)

    var body: some View {
        let type = Self.type
        HStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.element.id) { i, p in
                if i > 0 {
                    Text(verbatim: " · ").stType(type).foregroundStyle(ST.Color.ink3)
                }
                let label = STSheetFootLabel(text: p.text, color: p.orange ? ST.Color.orange : ST.Color.ink3, alone: p.wraps && parts.count == 1)
                if let action = p.action {
                    Button(action: action) { label }
                        .buttonStyle(STPressStyle())
                        .stTouchTarget()
                } else {
                    label
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }
}

/// foot 里一段的字（`STSheetFoot` 用）。
/// 几段并排（68 的三段）：每段原来那一个不折行的 `Text`（`.fixedSize()`），一个像素不变。
/// 只有一段、又标了 `wraps`（`alone`，题 400：59 底下的「删这条规则 · 以后 <商家> 掌柜重新猜」从中段的 `STNote` 搬进 foot）：和原来的 `STNote(center: true)` 一个写法 ——
/// 横向撑满、居中、放不下自己折（402 上商家名再长也只是折行，不顶出屏；一行放得下时和原来逐像素同位置）。
/// 所有宽（设计 D2 第 8 条；窄屏先做，小屏这一轮起 402 也接，`wideJudged: true`）：这种单独一整句的段里带「 · 」且一行放不下，就只在「 · 」处折、「·」留在上一行行尾、每行居中（W1，`STFoldText`；同 37 底下那行 `BankFoot` 的样子），
/// 读屏标签 = 原句；一行放得下 = 原视图。几段并排的（68）窄屏上也照旧不折（那三段加起来 SE 放得下）。
private struct STSheetFootLabel: View {
    let text: String
    let color: Color
    var alone = false

    var body: some View {
        let type = STSheetFoot.type
        if alone && text.contains(" · ") {
            STFoldText(text, style: type, naturalWrap: false, wideJudged: true, original: Text(verbatim: text).stType(type))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        } else if alone {
            Text(verbatim: text)
                .stType(type)
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Text(verbatim: text)
                .stType(type)
                .foregroundStyle(color)
                .fixedSize()
        }
    }
}

/// 弹层宿主：暗幕（--scrim）+ 从底部滑入的面板；点暗幕关。盖在竖栏和掌柜条上面（壳把它放在 ZStack 最上层）。
/// 用法：`STSheetHost(isPresented: $show) { STBottomSheet(...) }`；壳里也可以 `item:` 版按 STSheet 枚举出内容。
/// 让键盘：宿主整层贴屏幕底（忽略底部安全区），所以 `STKeyboard` 记的「键盘盖住屏幕底多高」就是盖住面板多高，交给面板
/// （`\.stKeyboardOverlap`，`STBottomSheet` 把底边距撑到键盘顶）。放得下时宿主外面套没套 `.ignoresSafeArea()` 位置都一样（钱庄 / 鞋盒 / 保修柜的本页弹层就套着）；放不下时弹层最高 = 宿主的高，套了的宿主多出状态栏那一截（进店页 / 小票页因此不套）。
/// 放在这里面的面板都该是 `STBottomSheet`；自己画的面板要让键盘就读 `\.stKeyboardOverlap`。⚠️ 宿主要是不贴屏幕底（没见过），会多让。
/// Duo（`stPane.kind != .phone`，契约 §4；手机上下面三样都不走）：
///   ① 暗幕照旧盖宿主整个框（宿主在 App 格 + 条那一列的框里，所以条一起压暗，稿图 151 / 161），面板让开条那一列（只在格里，稿图 151）；
///   ② 键盘按宿主自己的底边算（宿主底边 − 键盘顶边；`STKeyboard.top`），不再假定宿主贴着屏幕底；
///   ③ 开 / 关往环境里的登记处 `\.stOpenSheets` 报一声（壳拿它在内屏竖着时把 App 格撑满整块屏，稿图 184）。
struct STSheetHost<Sheet: View>: View {
    @Binding var isPresented: Bool
    var dismissOnScrim: Bool = true
    @ViewBuilder var sheet: () -> Sheet

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stPane) private var pane
    @Environment(\.stOpenSheets) private var openSheets
    @State private var registration = UUID()
    /// 宿主自己的底边（全局坐标 = 窗口坐标，Duo 上窗口贴着屏）；只在 Duo 上量，手机恒为 nil。
    @State private var hostBottom: CGFloat? = nil

    init(isPresented: Binding<Bool>, dismissOnScrim: Bool = true, @ViewBuilder sheet: @escaping () -> Sheet) {
        self._isPresented = isPresented; self.dismissOnScrim = dismissOnScrim; self.sheet = sheet
    }

    var body: some View {
        // 宿主一进树就开始听键盘（壳的弹层宿主开机就在）：键盘先起来、弹层后开（掌柜条打着字时掌柜开确认层）也知道键盘多高。
        // 只取 shared、不读 height ⇒ 没开弹层时键盘动不会让宿主重画。
        let _ = STKeyboard.shared
        ZStack(alignment: .bottom) {
            if isPresented {
                ST.Color.scrim
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { if dismissOnScrim { isPresented = false } }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(Text(verbatim: ST.t("关闭", "Close")))
                sheet()
                    .environment(\.stKeyboardOverlap, keyboardOverlap)
                    .modifier(STSheetRailInset())
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
                #if DEBUG
                if let fake = STKeyboard.fakeHeight {
                    STFakeKeyboard(height: fake).zIndex(2)
                }
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isPresented)
        .modifier(STSheetHostDuoHooks(isPresented: isPresented, active: pane.kind != .phone, registry: openSheets,
                                      id: registration, hostBottom: $hostBottom))
    }

    /// 键盘盖住宿主底下多高（没开弹层不读键盘，免得键盘一动所有宿主都重画）。
    private var keyboardOverlap: CGFloat {
        guard isPresented else { return 0 }
        #if DEBUG
        if let fake = STKeyboard.fakeHeight { return fake }
        #endif
        if pane.kind != .phone {
            return Self.overlap(hostBottom: hostBottom, keyboardTop: STKeyboard.shared.top, fallback: STKeyboard.shared.height)
        }
        return STKeyboard.shared.height
    }

    /// Duo 上键盘盖住宿主底下多高：没有键盘（`keyboardTop == nil`）⇒ 0；不知道宿主底边 ⇒ `fallback`（= 老算法的「屏高 − 键盘顶」）；
    /// 否则 `max(0, 宿主底边 − 键盘顶边)`（宿主在内屏竖着的上格里、底边在键盘顶上面时是 0）。
    static func overlap(hostBottom: CGFloat?, keyboardTop: CGFloat?, fallback: CGFloat) -> CGFloat {
        guard let keyboardTop else { return 0 }
        guard let hostBottom else { return fallback }
        return max(0, hostBottom - keyboardTop)
    }
}

/// 面板让开条那一列（契约 §4）：`stPane.rail` 在哪一边就在哪一边留出条宽；手机上 `rail == nil`、`kind == .phone` ⇒ 两边都是 0。
/// 暗幕不让（照旧盖整个框）。`STPrintedOverlay` 的出票口 / 小票 / 贴纸也用同一个（稿图 150）。
struct STSheetRailInset: ViewModifier {
    @Environment(\.stPane) private var pane

    func body(content: Content) -> some View {
        content
            .padding(.leading, pane.sheetRailInset(.leading))
            .padding(.trailing, pane.sheetRailInset(.trailing))
    }
}

extension STPaneMetrics {
    /// 条在 `edge` 那一边时的条宽，否则 0（手机恒为 0）。
    func sheetRailInset(_ edge: HorizontalEdge) -> CGFloat {
        guard kind != .phone, let rail, rail.edge == edge else { return 0 }
        return rail.width
    }
}

/// `STSheetHost` 的 Duo 钩子（具名结构体 = 类型边界，免得加深宿主 body 的类型）：
/// 量宿主自己的底边（键盘按它算）、开 / 关往登记处报。`active == false`（手机）：不写任何状态、不报。
private struct STSheetHostDuoHooks: ViewModifier {
    var isPresented: Bool
    var active: Bool
    var registry: STOpenSheets?
    var id: UUID
    @Binding var hostBottom: CGFloat?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                active ? proxy.frame(in: .global).maxY : 0
            } action: { bottom in
                if active { hostBottom = bottom }
            }
            .onChange(of: isPresented, initial: true) { report() }
            .onDisappear { if active { registry?.set(id, open: false) } }
    }

    private func report() {
        guard active, let registry else { return }
        registry.set(id, open: isPresented)
    }
}

#if DEBUG
/// `-v7FakeKeyboard <pt>` 时画在宿主底下的一块灰（只是示意键盘占的地方，实拍看弹层让得对不对用）。
private struct STFakeKeyboard: View {
    let height: CGFloat
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
            .fill(Color(white: 0.42).opacity(0.92))
            .overlay {
                Text(verbatim: "KEYBOARD · DEBUG")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
