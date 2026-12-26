//
//  DuoFrames.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D1，契约 docs/v7/duo/CONTRACT.md §2.4）
//
//  样子 + 读数 → 每一格、折痕、条的矩形。纯值、纯函数，不碰视图；D4 的 `DuoShell` 拿它摆格子。
//  坐标：场景左上角为原点；每一格在竖直方向都铺满（y 从 0 到场景高，契约 §2.4 末条），上下安全区由页面自己处理。
//  宽或高算出来小于 0 的一律钳成 0。
//

import CoreGraphics
import SwiftUI

/// 条（rail）：贴在竖条那一边的那一列（契约 §1「条」）。
struct DuoRail: Equatable {
    var edge: HorizontalEdge
    /// 条那一列：在 edge 那一边，宽 = 条宽，y 从 0 到场景高（铺满全高）。
    var frame: CGRect
    /// 条上方的钮从这儿起（不含设计层的间距，那是 D3 / D4 的事）。
    var toolsTop: CGFloat
    /// = `inputs.safe.bottom`（含键盘）：频道四格的底边 = `frame.maxY − bottomInset`。
    var bottomInset: CGFloat
}

struct DuoFrames: Equatable {
    /// App 格（一格时就是那一格）。
    var main: CGRect
    /// 掌柜格：dual / stacked 才有。
    var keeper: CGRect?
    /// 折痕：dual / stacked 用到的那条 division 的框。
    var crease: CGRect?
    /// strip 有；dual 有竖条时有。
    var rail: DuoRail?
    /// 撑满两格：只在 dual、而且找得到竖折痕时才会是 true。
    var spanned: Bool

    /// 契约 §2.4 取值 = 外屏 / 内屏横 / 分屏右实测的 84（FACTS §6；分屏左那一边实测是 0，所以要有个兜底）。
    static let fallbackRailWidth: CGFloat = 84

    /// 样子 + 读数 → 矩形。
    /// dual / stacked 在这条读数上找不到折痕时，按这条读数判出的样子排：`STPostureTracker` 保证走不到这里
    /// （契约 §2.5 第 2 条：两格在新读数上不成立就立刻换成新读数判出的样子），这一支只是让函数对任何输入都有结果。
    /// 不会无限递归：`STPostureRules.posture` 只在对应折痕成立时才判成 dual / stacked，而成立就不会走到这一支。
    static func make(posture: STPosture, inputs: STPostureInputs, span: Bool = false) -> DuoFrames {
        let w = inputs.size.width
        let h = inputs.size.height

        switch posture {
        case .strip(let edge):
            // 用 posture 自己带的 edge，不看 inputs.barEdge：竖条边丢一拍时读数里没有竖条，样子还是 strip（契约 §2.5 第 3 条，
            // 「竖条边一时读不到就用上一次的边」）；样子 strip(trailing) 的那一边就是上一次的边。
            let rail = makeRail(edge: edge, inputs: inputs)
            let pane = trimmedPane(column(rail: rail, width: w, height: h), divisions: inputs.divisions, size: inputs.size)
            return DuoFrames(main: pane, keeper: nil, crease: nil, rail: rail, spanned: false)

        case .dual:
            guard let d = STPostureRules.verticalSplit(inputs) else {
                return make(posture: STPostureRules.posture(inputs), inputs: inputs, span: span)
            }
            let rail = inputs.barEdge.map { makeRail(edge: $0, inputs: inputs) }
            // 掌柜永远在左格、App 在右格，竖条在哪一边都一样：竖条在左的两格实测从没出现过（只有分屏左才有 leading 竖条，而那是一格）；
            // 掌柜放左照 G1-1「左格掌柜常驻」，契约 §2.4 已写成定论（11-17 总控照 G1-1 定）。
            // 竖条在左时条那一列在最左，掌柜格 = [条的内边, 折痕.minX)、App 格 = [折痕.maxX, 场景宽)：这时条不挨 App 格，App 栈的框不连条，由 D4 按这个拼。
            var left: CGFloat = 0
            var right = w
            if let rail {
                if rail.edge == .leading { left = rail.frame.maxX } else { right = rail.frame.minX }
            }
            let keeper = rect(minX: left, maxX: d.minX, height: h)
            // 撑满：App 格改成整个场景去掉条那一列；掌柜格保持不变（D4 拿 opacity 藏它）。
            let main = span ? rect(minX: left, maxX: right, height: h) : rect(minX: d.maxX, maxX: right, height: h)
            return DuoFrames(main: main, keeper: keeper, crease: d, rail: rail, spanned: span)

        case .stacked:
            // 竖着时 span 一律不理：订阅页 / 引导怎么摆还等用户拍板（契约 §10 Q3）。
            guard let d = STPostureRules.horizontalSplit(inputs) else {
                return make(posture: STPostureRules.posture(inputs), inputs: inputs, span: span)
            }
            return DuoFrames(main: CGRect(x: 0, y: 0, width: w, height: max(0, d.minY)),
                             keeper: CGRect(x: 0, y: d.maxY, width: w, height: max(0, h - d.maxY)),
                             crease: d, rail: nil, spanned: false)

        case .plain:
            return DuoFrames(main: CGRect(x: 0, y: 0, width: w, height: h), keeper: nil, crease: nil, rail: nil, spanned: false)
        }
    }

    // MARK: - 小工具（都是本类型自己的 static，不给任何已有类型加 extension）

    /// 竖直方向铺满的一列：`[minX, maxX)`，宽小于 0 钳成 0。
    private static func rect(minX: CGFloat, maxX: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: minX, y: 0, width: max(0, maxX - minX), height: height)
    }

    /// 整个场景去掉条那一列（没有条 = 整个场景）。
    private static func column(rail: DuoRail?, width: CGFloat, height: CGFloat) -> CGRect {
        guard let rail else { return CGRect(x: 0, y: 0, width: width, height: height) }
        switch rail.edge {
        case .trailing: return rect(minX: 0, maxX: rail.frame.minX, height: height)
        case .leading: return rect(minX: rail.frame.maxX, maxX: width, height: height)
        }
    }

    /// 条：宽 = edge 那一边的安全区（≤ 容差时用兜底宽）；`toolsTop` 取条那一列里 active 的 occlusion 的最低点与上安全区里大的那个。
    /// 「整个落在条那一列里」而不是「碰到」：换姿态时外屏那条 (382, 0, 84 × 174) 转过来变成 (777, 382, 174 × 84)，
    /// 只碰到条那一列，不该算（夹具 duo-1113-session 第 9 条）。
    /// 但同一条读数里转过来的前摄 (884.667, 399.667, 37 × 37) 整个落在条里，照样算进去：
    /// 所以合 → 开、折痕还没来的那 0.385 s（第 9 → 11 条）里 toolsTop 是 436.667（DuoFramesTests 第 18 条）。
    private static func makeRail(edge: HorizontalEdge, inputs: STPostureInputs) -> DuoRail {
        let tol = STPostureRules.edgeTolerance
        let side = edge == .leading ? inputs.safe.leading : inputs.safe.trailing
        let width = side <= tol ? fallbackRailWidth : side
        let frame = edge == .trailing
            ? CGRect(x: inputs.size.width - width, y: 0, width: width, height: inputs.size.height)
            : CGRect(x: 0, y: 0, width: width, height: inputs.size.height)
        var top = inputs.safe.top
        for o in inputs.occlusions where o.isActive && o.frame.minX >= frame.minX - tol && o.frame.maxX <= frame.maxX + tol {
            top = max(top, o.frame.maxY)
        }
        return DuoRail(edge: edge, frame: frame, toolsTop: top, bottomInset: inputs.safe.bottom)
    }

    /// strip 的一格：修掉贴着格边的折痕（分屏时 division 被截成 13.5 宽贴在场景一侧，契约 §2.4「strip」）。
    /// 每条 division 依次对当时的格判断：竖贯全高、是条状、和这一格横向有重叠，才看它贴哪一边。
    /// 折痕在格的中间、或修完宽度 ≤ 0 的，不动。新规矩下折痕一来就换成两格（契约 §2.5 第 1 条），所以 strip 碰到格中间的折痕只剩纯函数的边界情形
    /// （例：夹具 duo-1113-session 第 11 条的读数配上 strip(trailing)，DuoFramesTests 第 19 条）。
    private static func trimmedPane(_ whole: CGRect, divisions: [CGRect], size: CGSize) -> CGRect {
        let tol = STPostureRules.edgeTolerance
        var pane = whole
        for d in divisions {
            guard d.minY <= tol, d.maxY >= size.height - tol, d.height > d.width,
                  d.minX < pane.maxX, d.maxX > pane.minX else { continue }
            let candidate: CGRect
            if d.maxX >= pane.maxX - tol {
                candidate = rect(minX: pane.minX, maxX: d.minX, height: size.height)
            } else if d.minX <= pane.minX + tol {
                candidate = rect(minX: d.maxX, maxX: pane.maxX, height: size.height)
            } else {
                continue
            }
            if candidate.width > 0 { pane = candidate }
        }
        return pane
    }
}
