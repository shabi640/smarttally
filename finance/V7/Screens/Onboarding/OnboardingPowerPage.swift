//
//  OnboardingPowerPage.swift
//  finance · v7 屏幕组 U11 —— 56 新手引导 4 / 4 · 要不要通电（screens.html `56-ob-power`）
//
//  .ob 整页：GUIDE · 4 / 4 · 要不要通电 · 跳过 → 大字「想规划着花？/ 可选」→ 导语 → 两张选择卡 → 小字 →
//  PREVIEW · 通电之后街上多这一条 → 电力条 → 小字 → dock「下一步 · 掌柜联网」（没订阅的人：→ 99 订阅页，第三轮 S2a）/
//  「开始记 · 进街区」（订着的人：= 完成，进街区；05 第一天的样子由 `StreetHome` 按数据画）/
//  「看完了」（设置里「再看一遍」开的那一趟：= 完成，回设置；RULINGS F10-75，稿图没画这一种，自检屏 `sub-guide-replay`）。
//  · 选中跟着数据走（数据不说谎）：这一期设了电力 =「设本月电力」选中、电力条是真的（同 02）；没设 =「先看看」选中、电力条是稿里的示例。
//  · 「设本月电力」→ `.power` 弹层（61，U7 的）；设完回来自己就选中了（库存一下就重读）。
//  · 设了之后再点「先看看」也是开 `.power`（「不要电力」在那张弹层上）—— 这一页不替你撤电力（写入只在确认之后）。
//  · 电力条点了同样开 `.power`（同街区）。
//  · 跟简报的出入：简报写「没设用示例灰态」，稿图 56（选的正是「先看看」）里预览条是正常的亮色 —— 照稿图，见 U11-NOTES。
//  · 跟稿图的出入：稿里这条比街上的电力条高 20 —— kit.css `.ob .k { margin-top: 20px }`（本意是「PREVIEW · …」那行小标题）
//    连电力条里面的 `.pwr .k`（「POWER · 本月电力」那一行）也选中了（实测稿图条里的字比实拍低 18～19pt，条顶两边都在 575）。
//    预览就该和街上那条一模一样（「通电之后街上多这一条」），所以用设计层原样的 `STPowerBar`，不照这处层叠。
//

import SwiftUI
import Combine
import SwiftData

struct OnboardingPowerPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stPane) private var pane

    @State private var model: OnboardingPowerModel?

    var body: some View {
        pageBody
            .onAppear { reload() }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in reload() }
            .onChange(of: router.sheet) { _, _ in reload() }
    }

    /// 撑满两格（Duo 内屏横着，`stPane.kind == .span`）走稿图 178 的两半排法，别的是原来的整页。状态（`model`）在这个结构体身上两支共用；
    /// 开合换样子时丢的只有整页 ScrollView 的滚动位置（这一步内容短，可以接受）。
    @ViewBuilder private var pageBody: some View {
        // 第三轮 S2a（F8-34、稿图 56）：没订阅的人钮是「下一步 · 掌柜联网」，走到头 / 跳过都去订阅页（99）；订着的人照旧「开始记 · 进街区」。
        // S4（F9-54）：只有第一次打开才去订阅页（`OnboardingProgress.endsAtPaywall`）。
        // S4 收尾（F10-75，UI-SPEC 56「重看引导时 … 这颗钮写『看完了』，回设置」）：设置里「再看一遍」开的那一趟写「看完了」、走完回设置
        // （回哪儿由 `AppRouter.finishOnboarding` 认 `onboardingReturnChannel`）；掌柜 / 帮助页里开的照旧「开始记 · 进街区」。
        let label = OnboardingProgress.powerButton(router: router)
        if pane.kind == .span {
            spanPage(label: label)
        } else {
            OnboardingObPage {
                OnboardingPowerContent(model: model,
                                       onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) },
                                       onPower: { router.present(.power) })
            } dock: {
                STButton(label, icon: "check", style: .lime, expand: true) {
                    OnboardingProgress.leaveGuide(router: router, context: context)
                }
            }
        }
    }

    /// 稿图 178：左半 = 顶条 + 大标题 + 导语 + 小字（掌柜永远不替你定…）；右半 = 两张选择卡 + 预览小标题 + 电力条 + 小字，底下钉大钮（同 56 那颗）。
    @ViewBuilder
    private func spanPage(label: String) -> some View {
        let title = OnboardingCopy.powerTitle()
        let watch = OnboardingCopy.watchChoice()
        let power = OnboardingCopy.powerChoice()
        let set = model?.powerSet ?? false
        OnboardingSpanScaffold(bottom: .dock) {
            STGuideBar(step: OnboardingStep.power.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.power),
                       onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
            STObTitle(title.text, bold: title.bold)
                .stMargin(top: OnboardingSpanMetrics.titleTop)
            STObLead(OnboardingCopy.powerLead())
            STNote(OnboardingCopy.powerNote())
                .stMargin(top: OnboardingSpanMetrics.noteTop)
        } right: {
            // 同 `OnboardingPowerContent`：「先看看」没设 = 已经选中，点了什么都不变；设了 = 开电力弹层
            STChoiceCard(title: watch.title, sub: watch.sub, on: !set) { if set { router.present(.power) } }
                .stMargin(top: OnboardingSpanMetrics.rightFirstTop)
            STChoiceCard(title: power.title, sub: power.sub, on: set, action: { router.present(.power) })
            STObKicker(OnboardingCopy.previewKicker())
            if let model {
                STPowerBar(on: model.on, pace: model.pace, state: model.state, capL: model.capL, capR: model.capR, obPreview: true)
                    .contentShape(Rectangle())
                    .onTapGesture { router.present(.power) }
                    .stMargin(top: 18)
            }
            STNote(OnboardingCopy.moneyNote())
        } dock: {
            STButton(label, icon: "check", style: .lime, expand: true) {
                OnboardingProgress.leaveGuide(router: router, context: context)
            }
        }
    }

    private func reload() {
        let fresh = OnboardingPowerModel.load(context: context)
        if fresh != model { model = fresh }
    }
}

private struct OnboardingPowerContent: View {
    let model: OnboardingPowerModel?
    var onSkip: () -> Void
    var onPower: () -> Void

    var body: some View {
        let title = OnboardingCopy.powerTitle()
        let watch = OnboardingCopy.watchChoice()
        let power = OnboardingCopy.powerChoice()
        let set = model?.powerSet ?? false
        STFlow {
            STGuideBar(step: OnboardingStep.power.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.power), onSkip: onSkip)
            STObTitle(title.text, bold: title.bold)
            STObLead(OnboardingCopy.powerLead())
            // 「先看看」：没设 = 已经选中，点了什么都不变；设了 = 开电力弹层（撤电力在那张弹层上）
            STChoiceCard(title: watch.title, sub: watch.sub, on: !set) { if set { onPower() } }
            STChoiceCard(title: power.title, sub: power.sub, on: set, action: onPower)
            STNote(OnboardingCopy.powerNote())
            STObKicker(OnboardingCopy.previewKicker())
            if let model {
                STPowerBar(on: model.on, pace: model.pace, state: model.state, capL: model.capL, capR: model.capR, obPreview: true)   // 56 预览条照稿高 20（D2 加的参数，总控接）
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onPower)
                    .stMargin(top: 18)      // .ob .pwr { margin-top: 18px }（STOnboarding 文件头）
            }
            STNote(OnboardingCopy.moneyNote())
        }
    }
}
