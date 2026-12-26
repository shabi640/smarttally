//
//  STPaneNarrow.swift —— iPhone Duo 适配 · 每一格按自己的宽判「窄屏」（题 530 = A，所有者 2026-12-15「全部按照推荐」）
//
//  手机上 `\.stNarrow` 只在根上量一次（`STNarrowRoot`：窗口宽 < 402），这里一个字不动。
//  折叠屏上窗口都 ≥ 402（外屏 466、内屏 951 / 669），根上量到的恒是 false；所以由折叠屏的壳按格再写一遍（`DuoShell` 每一层往下传 `plan.<那一层>Narrow`）：
//    · 判据同手机：这一格的宽 < 402（`STPaneNarrow.isNarrow`，就是 `STNarrow.isNarrow` 换个参数名）；格宽不含条那一列。
//    · 实测的格宽（docs/v7/duo/FACTS.md §6）：外屏 382（466 − 条 84）、内屏横着右格 371.5（951 − 折痕右缘 495.5 − 条 84）⇒ 窄；
//      内屏横着左格 455.5、内屏竖着 669 ⇒ 不窄。分屏那一格同外屏的算法（格宽 = 窗口宽 − 条宽）。
//  撑满两格的页（引导 175–178、订阅页 164）左右两半各按各的那一格算：壳另给一份 `\.stSpanNarrow`（左半 = 折痕左边那一格、右半 = 折痕右边到条的内边），
//  页面在两半上各挂一个 `STSpanHalfNarrow`；没撑满时 `\.stSpanNarrow` 是 nil，那个修饰符原样读上面传下来的 `\.stNarrow`，一个字不改。
//
//  这一份只放判据和两个环境件；摆在哪一层、给哪个数全在 `DuoShellPlan`（纯函数，单测直接测）。
//

import SwiftUI

enum STPaneNarrow {
    /// 这一格的宽 < 402 = 窄（同手机的判据 `STNarrow.isNarrow`，量的是格宽、不是窗口宽）。刚好 402 不是。
    static func isNarrow(paneWidth: CGFloat) -> Bool {
        STNarrow.isNarrow(windowWidth: paneWidth)
    }
}

/// 撑满两格时左右两半各自的窄屏判据。
struct STSpanNarrow: Equatable, Sendable {
    /// 折痕左边那一格（内屏横着的左格，实测 455.5 宽 ⇒ false）
    var left: Bool
    /// 折痕右边到条的内边（实测 371.5 宽 ⇒ true）
    var right: Bool
}

/// 撑满两格的页里的哪一半。
enum STSpanHalf: Equatable, Sendable { case left, right }

struct STSpanNarrowKey: EnvironmentKey {
    static let defaultValue: STSpanNarrow? = nil
}

extension EnvironmentValues {
    /// 撑满两格时左右两半的窄屏判据（只有折叠屏的壳在撑满时写；别的时候 nil）。
    var stSpanNarrow: STSpanNarrow? {
        get { self[STSpanNarrowKey.self] }
        set { self[STSpanNarrowKey.self] = newValue }
    }
}

/// 撑满两格的页里，这一半按自己那一格的宽判窄屏：`\.stSpanNarrow` 有值就换成那一半的，nil（没撑满、手机、画廊、单测）就原样读上面传下来的 `\.stNarrow`。
struct STSpanHalfNarrow: ViewModifier {
    let half: STSpanHalf

    @Environment(\.stSpanNarrow) private var span
    @Environment(\.stNarrow) private var narrow

    func body(content: Content) -> some View {
        content.environment(\.stNarrow, span.map { half == .left ? $0.left : $0.right } ?? narrow)
    }
}
