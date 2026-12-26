//
//  Haptics.swift
//  finance · v7 掌柜（用户决策 15：震动用系统触感）
//
//  系统触感：盖章一下硬的、收摊封口重的两下、给店排序时轻点一下。
//  1.1 起这个文件是从 `PrintSound.swift` 里原样搬出来的：打小票的声音（`PrintSound`）那一半
//  按所有者 2026-12-05「直接不要声音了」整个去掉了，触感没动。
//

import Foundation
import UIKit

/// 系统触感（用户决策 15：震动用系统触感）。
enum Haptics {
    /// 盖章：一下硬的。
    @MainActor static func stamp() {
        let g = UIImpactFeedbackGenerator(style: .rigid)
        g.prepare()
        g.impactOccurred()
    }

    /// 收摊封口：重的两下。
    @MainActor static func seal() {
        let g = UIImpactFeedbackGenerator(style: .heavy)
        g.prepare()
        g.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { g.impactOccurred() }
    }

    /// 点一下：轻的。
    @MainActor static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
