//
//  KeeperAILabel.swift
//  finance · v7 掌柜频道根页的常驻小字「内容由 AI 生成」（英文 "AI-generated content"）
//
//  所有者 2026-11-24 定的：所有地区都加、进 1.0（裁定记在 `docs/v7/ai/RULINGS.md` H5-148 第 89 小点）；
//  同日看了实拍返工，位置改到打字框（掌柜条）下面（原话见 `docs/v7/ai/RULINGS.md` H5-149）。
//  过渡版：稿图还没画（`docs/v7/ai/MOCKUP-DELTAS.md` 第 20 件），位置与字样先照领班定的摆，稿图来了再对。
//
//  摆在哪：掌柜条正下方，条在哪字就紧贴在它下面（平常、翻旧消息时、键盘弹起时都一样）。钉在屏幕上，不跟会话流滚；
//  键盘起来时和条用同一套 padding 一起浮在键盘上，字在条和键盘之间（摆法照抄 `StreetShell.chrome` 里 `keeperBar` 那几行 padding / frame / `.ignoresSafeArea(.container)`）。
//  只在掌柜频道的根页摆：别的频道、掌柜频道的子页（回执、设置……）都不摆。
//
//  为什么要把条抬高：条下面原来只有 `ST.M.keeperBarBottom`（30），其中条自己的硬影（`StreetShell.chrome` 里 `.stHardShadow(…, 5)` 那个 5，
//  即下面的 `barShadow`）占了 5，再往下是主屏指示条，放不下一行字。所以只在掌柜频道根页把条抬高 `barLift`（8），
//  字的行盒（`type.lineBox`）紧贴在条的硬影下沿下面：字的行盒底离容器底 = 30 + 8 − 5 − 16（`bottomPadding`）。别的频道、子页的条一个像素不动；
//  代价是切进 / 切出掌柜频道根页的那一下，条会挪 8（条的位置由 `barBottom(_:)` 算，壳只调它）。
//  没有横条的手机（SE，条平时离底 14，读 `pane.keeperBar.bottom`）：14 + 8 − 5 − 16 = 1，字几乎贴屏底，所以再抬 `noBarExtraLift`（7，题 590 A），行盒底离屏底 8；条离底、左右都读这一格的度量表。
//
//  为什么放在壳里、不放在 `KeeperHome` 里：字要跟条一起浮在键盘上、不跟会话流滚，得是壳里的钉在屏幕上的一层。
//  为什么是单独一个小 View：真机栈只有 1 MB（见 `paylog-swiftui-type-depth-crash` 那条教训），条件分支包在自己的类型里，壳的 `chrome` 只多一个子视图、不多层级。
//
//  字背后垫的页底色只垫在字那一小块（不铺满整条宽）：键盘起来时会话流从它后面滚过，字不和内容叠在一起；
//  铺满整条宽的话，键盘起来时会在右边竖栏上切出一道页底色。
//

import SwiftUI

struct KeeperAILabel: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.stPane) private var pane

    /// 那一行字（中文 / 英文）。
    static func text(_ lang: String) -> String { L("内容由 AI 生成", "AI-generated content", lang) }

    /// 字样：同 `KeeperStepNote`（mono 10 / 1.6、字距 .04em）。
    static let type = STType.mono(10, lh: 1.6, em: 0.04)

    /// 掌柜聊天页上掌柜条比别的页高多少（给条下面腾出放这行字的地方）。
    static let barLift: CGFloat = 8

    /// 条自己的硬影往下伸多少 —— 对应 `StreetShell.chrome` 里 `.stHardShadow(…, 5)` 那个 5（那边改了这里要跟着改）。
    static let barShadow: CGFloat = 5

    /// 没有横条的手机（SE，下安全区 0）上再多抬多少（题 590 A）：这类手机的条平时离底 14（`pane.keeperBar.bottom`），照 `barLift` 抬 8 以后字的行盒底离屏底只剩 1（14 + 8 − 5 − 16），几乎贴边；
    /// 再抬 7，字的行盒底离屏底 8。有横条的手机一个数不变。
    static let noBarExtraLift: CGFloat = 7

    /// 这一格是不是「没有横条」的手机（`pane.keeperBar.bottom` 比手机常数 30 小；折叠屏的格不算，它们走 `DuoShellPlan`）。
    static func hasNoBar(_ pane: STPaneMetrics) -> Bool {
        pane.kind == .phone && pane.keeperBar.bottom < ST.M.keeperBarBottom
    }

    /// 掌柜频道根页上条比平时抬高多少：`barLift`，没有横条的手机再加 `noBarExtraLift`（手机 8、SE 15）。
    static func lift(_ pane: STPaneMetrics) -> CGFloat {
        barLift + (hasNoBar(pane) ? noBarExtraLift : 0)
    }

    /// 现在掌柜条该离底多少：别的页照旧 `pane.keeperBar.bottom`（手机 30、SE 14），掌柜频道根页抬高 `lift(pane)`。`pane` 不给 = 手机。
    @MainActor
    static func barBottom(_ router: AppRouter, pane: STPaneMetrics = .phone) -> CGFloat {
        pane.keeperBar.bottom + (isShown(router) ? lift(pane) : 0)
    }

    /// 字的行盒底离容器底多少 = 抬高后的条离底 − 条的硬影 − 字的行盒高，行盒顶正好贴在硬影下沿（手机 17、SE 8）。`pane` 不给 = 手机。
    static func bottomPadding(_ pane: STPaneMetrics = .phone) -> CGFloat { pane.keeperBar.bottom + lift(pane) - barShadow - type.lineBox }

    /// 界面测试用的无障碍标识（挂在 Text 本身上）。
    static let identifier = "keeper.aiLabel"

    /// 现在该不该摆：掌柜频道的根页（路由栈是空的）。
    @MainActor
    static func isShown(_ router: AppRouter) -> Bool {
        router.channel == .keeper && router.path(for: .keeper).isEmpty
    }

    var body: some View {
        if Self.isShown(router) {
            Text(verbatim: Self.text(AppLanguage.current))
                .stType(Self.type)
                .foregroundStyle(ST.Color.ink2)       // 这一行是要人看清的告知，用 ink2、不用 ink3
                .lineLimit(1)
                .accessibilityIdentifier(Self.identifier)
                .padding(.horizontal, 8)
                .frame(height: Self.type.lineBox)
                .background(ST.Color.page)
                .frame(maxWidth: .infinity)
                .padding(EdgeInsets(top: 0, leading: pane.keeperBar.leading, bottom: Self.bottomPadding(pane), trailing: pane.keeperBar.trailing))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.container)
        }
    }
}
