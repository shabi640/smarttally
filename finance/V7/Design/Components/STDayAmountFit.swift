//
//  STDayAmountFit.swift —— 账本日格里金额的三档排法（位数多的钱不许把格子撑坏，宽二）
//
//  格子一排 6 个、永远等宽；金额的字号 / 要不要写币种符号由「整个日历」一起定（同一个日历里不许有的格带符号、有的不带）：
//   ① 每一格 13 号带符号都放得下 = 原样（英镑那套就是这样，一个像素不变）；
//   ② 有的格放不下：带符号，各格自己缩，最小 10；
//   ③ 有任何一格在 ② 里放不下：整个日历去掉符号（别处已经写着币种），各格自己从 13 往下缩，最小 8。
//  数字永远写全。读屏念的仍是带币种的整句（`STDayCell` 给金额挂了读屏标签）。纯函数，单测钉。
//

import SwiftUI

enum STDayAmountFit {
    enum Tier: Equatable, Sendable {
        case original
        case shrunk
        case bare
    }

    /// 金额的字号：`.day .a { font: 400 13px/1 Anton; letter-spacing: .01em }`。
    static let fullSize: CGFloat = 13
    static let shrunkFloor: CGFloat = 10
    static let bareFloor: CGFloat = 8
    /// 每档缩的步长。
    static let step: CGFloat = 0.5
    /// 格宽里留给字的：减去两边各 3 的边、再各留 1 的空。
    static let sideSpace: CGFloat = 8
    /// 位数多时封了的格子把金额抬高多少（加在金额下面的空；金额中心上移一半）：封（10 × 10、离右下 6）不压到数字最后几位。
    static let sealLift: CGFloat = 6
    /// 6 列、列间距 6（`STWall`）。
    static let columns = 6
    static let spacing: CGFloat = 6

    static func cellWidth(wallWidth: CGFloat) -> CGFloat {
        (wallWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns)
    }

    static func inner(cellWidth: CGFloat) -> CGFloat { cellWidth - sideSpace }

    static func width(_ text: String, size: CGFloat) -> CGFloat {
        STMeasure.width(text, .display(size, lh: 1, em: 0.01))
    }

    /// 去掉币种符号 / 代码，留负号和数字：「₩2,491,600」→「2,491,600」，「−VND 1,820,000」→「−1,820,000」，「—」不动（只去紧挨第一个数字前面的符号 / 三字码，前面的字不动）。
    static func bare(_ text: String) -> String { STShopLeftFit.bare(text) }

    /// 最大的字号（13 往下每 0.5 一档、不小于 `floor`），让这段字放进 `inner`；最小一档还放不下就是 `floor`。
    static func size(_ text: String, inner: CGFloat, floor: CGFloat) -> CGFloat {
        var s = fullSize
        while s > floor {
            if width(text, size: s) <= inner + 0.01 { return s }
            s -= step
        }
        return floor
    }

    /// 整个日历排哪一档（没有量到宽 = 原样）。
    static func tier(amounts: [String], cellWidth: CGFloat) -> Tier {
        guard cellWidth > 1 else { return .original }
        let room = inner(cellWidth: cellWidth)
        if amounts.allSatisfy({ width($0, size: fullSize) <= room + 0.01 }) { return .original }
        if amounts.allSatisfy({ width($0, size: shrunkFloor) <= room + 0.01 }) { return .shrunk }
        return .bare
    }

    /// 一格最后写什么、多大字。
    static func resolve(_ text: String, tier: Tier, cellWidth: CGFloat) -> (text: String, size: CGFloat) {
        guard cellWidth > 1 else { return (text, fullSize) }
        let room = inner(cellWidth: cellWidth)
        switch tier {
        case .original: return (text, fullSize)
        case .shrunk: return (text, size(text, inner: room, floor: shrunkFloor))
        case .bare:
            let b = bare(text)
            return (b, size(b, inner: room, floor: bareFloor))
        }
    }
}
