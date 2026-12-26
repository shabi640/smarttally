//
//  STPostureProbe.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D1，契约 docs/v7/duo/CONTRACT.md §2.1）
//
//  两样东西：
//    · `STPostureProbe`（`@available(iOS 27.1, *)`）—— 读系统给的数的探针视图：`Color.clear`、不接点击、读屏里藏掉、自己不画任何东西。
//      D4 把它挂在 `RootComposition` 的 `.background {}` 里（契约 §2.1）；**这一单元（D1）没有任何地方引用它**。
//    · `STLayoutModel` —— 放环境用的 `@Observable` 模型：探针把读数 `receive` 进来，按契约 §2.5 的规矩（该立刻换的立刻换、该等的等）得到族 / 样子 / 矩形。
//      不在 27.1 的闸里（只是数据）；D4 往环境里放它。
//  读数的做法照 D0 的探针（finance/V7/Debug/DuoProbeView.swift，量出过可信读数的那一套）。
//

import Observation
import SwiftUI

@MainActor @Observable
final class STLayoutModel {

    private(set) var family: STLayoutFamily = .phone
    /// `family == .duo && posture == nil` = 族已判成 Duo、在等保留区域：壳这段只铺页底色（契约 §2.2）。
    private(set) var posture: STPosture? = nil
    private(set) var inputs: STPostureInputs? = nil
    /// 撑满两格（订阅页 / 引导一类整块的页，契约 §6.5）；谁置它是 D4 的事。
    var span: Bool = false

    var arrangement: STArrangement { posture?.arrangement ?? .single }

    /// Duo 族、样子和读数都有了才有。
    var frames: DuoFrames? {
        guard family == .duo, let posture, let inputs else { return nil }
        return DuoFrames.make(posture: posture, inputs: inputs, span: span)
    }

    @ObservationIgnored private var tracker: STPostureTracker
    @ObservationIgnored private var wakeToken = 0
    private let clock: () -> TimeInterval
    private let wake: (_ after: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Void

    /// `clock` 与 `wake` 是给测试留的口子：默认用系统开机以来的秒数和 `Task.sleep`。
    init(settle: TimeInterval = STPostureTracker.defaultSettle,
         firstWait: TimeInterval = STPostureTracker.defaultFirstWait,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         wake: @escaping (_ after: TimeInterval, _ action: @escaping @MainActor () -> Void) -> Void = STLayoutModel.sleepThenRun) {
        self.tracker = STPostureTracker(settle: settle, firstWait: firstWait)
        self.clock = clock
        self.wake = wake
    }

    /// 探针每来一条读数调一次。
    func receive(_ new: STPostureInputs) {
        tracker.receive(new, at: clock())
        sync()
        arm()
    }

    /// 默认的 `wake`：睡 `after` 秒再在主线程跑 `action`。
    nonisolated static func sleepThenRun(after: TimeInterval, action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(after))
            action()
        }
    }

    /// 把 tracker 的三样抄到上面的属性上，**只在值不一样时才赋值**：
    /// `@Observable` 赋同样的值也会通知，而 `RootComposition` 只读 `family`，不该每来一条读数就重算。
    private func sync() {
        if family != tracker.family { family = tracker.family }
        if posture != tracker.posture { posture = tracker.posture }
        if inputs != tracker.inputs { inputs = tracker.inputs }
    }

    /// 有待换的样子就排一次闹钟；新排的让旧的作废（token 对不上的回调什么都不做）。
    private func arm() {
        guard let deadline = tracker.deadline else { return }
        wakeToken += 1
        let token = wakeToken
        wake(max(0, deadline - clock())) { [weak self] in
            guard let self, token == self.wakeToken else { return }
            self.tracker.advance(to: self.clock())
            self.sync()
            self.arm()
        }
    }
}

/// 读场景大小、安全区、竖条在哪一边、折痕与保留区域、铰链，拼成 `STPostureInputs` 交给 `STLayoutModel`。
/// 要求：挂在铺满整个场景的位置（`RootComposition` 的 `.background {}`），这样 `size` 才是场景大小。
@available(iOS 27.1, *)
struct STPostureProbe: View {

    let model: STLayoutModel

    /// 忽略安全区的那个 reader 读到的三样（一起变、一起存）。
    private struct Reading: Equatable {
        var size: CGSize
        var divisions: [CGRect]
        var occlusions: [STOcclusion]
    }

    @Environment(\.toolbarVerticalEdge) private var barEdge
    /// 第 ⑤ 轮：场景的横向尺寸类别（探针窗口挂在同一个场景里，读到的是场景的）。内屏竖着冷启动靠它在第一条读数就认出 Duo（契约 §2.2）。
    @Environment(\.horizontalSizeClass) private var hsc
    @State private var reading: Reading?
    @State private var safe: EdgeInsets?
    /// 铰链只用来判族（契约 §2.5），置一次就不再变。
    @State private var sawHinge = false

    /// 两个读数都到过之后才有。
    private var inputs: STPostureInputs? {
        guard let reading, let safe else { return nil }
        return STPostureInputs(size: reading.size, safe: safe, barEdge: barEdge, divisions: reading.divisions,
                               occlusions: reading.occlusions, sawHinge: sawHinge, regularWidth: hsc == .regular)
    }

    var body: some View {
        ZStack {
            // 忽略安全区：size 是场景大小；保留区域按场景坐标给。
            GeometryReader { proxy in
                Color.clear.onChange(of: Self.read(proxy), initial: true) { _, new in reading = new }
            }
            .ignoresSafeArea()
            // ⚠️ 契约 §2.1 写的是「同一个 proxy 的 safeAreaInsets」，但 D0 实测忽略了安全区的那个 proxy 报的安全区是 0
            // （14 份夹具原件里全部 188 条 `swiftui.*.root.safeArea` 都是 0），所以安全区要另用一个不忽略安全区的 reader 读。
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.safeAreaInsets, initial: true) { _, new in safe = new }
            }
            Color.clear
                .frame(width: 1, height: 1)
                .onHingeChange { _, new in
                    if !sawHinge, new.hinge != nil { sawHinge = true }
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: inputs, initial: true) { _, new in
            if let new { model.receive(new) }
        }
    }

    private static func read(_ proxy: GeometryProxy) -> Reading {
        Reading(size: proxy.size,
                divisions: proxy.reservedRegions(kind: .division, options: .includeInactive).map(\.frame),
                occlusions: proxy.reservedRegions(kind: .occlusion, options: .includeInactive)
                    .map { STOcclusion(frame: $0.frame, isActive: $0.isActive) })
    }
}
