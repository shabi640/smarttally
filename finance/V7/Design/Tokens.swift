//
//  Tokens.swift
//  v7「街区 · 收摊」设计层 · token
//
//  逐条对照 design/v7-street/mockups/tokens.css（夜街 = dark，白天 = light）。
//  稿图 1px = 1pt：这里的每个数都是 tokens.css / kit.css 的原值。
//  ⛔ 别在调用点写裸色值：要么用这里的 token，要么用组件里照抄 kit.css 的那一处。
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// v7 设计层命名空间。颜色 / 字体 / 尺寸都挂在这下面。
enum ST {}

// MARK: - 颜色

extension ST {
    enum Color {
        // ---- 跟主题走的（tokens.css :root / [data-theme="light"]）----
        /// --page：夜街 #0C0C0E / 白天 #EDEBE4
        static let page = dynamic(0x0C0C0E, 0xEDEBE4)
        /// --panel：#151518 / #FFFFFF
        static let panel = dynamic(0x151518, 0xFFFFFF)
        /// --panel-2：#1E1E22 / #F1EFE8
        static let panel2 = dynamic(0x1E1E22, 0xF1EFE8)
        /// --ink：#F4F3EE / #0C0C0E
        static let ink = dynamic(0xF4F3EE, 0x0C0C0E)
        /// --ink-2：#A9A8A1 / #4F4E4A
        static let ink2 = dynamic(0xA9A8A1, 0x4F4E4A)
        /// --ink-3：#6A6A70 / #8B8A85
        static let ink3 = dynamic(0x6A6A70, 0x8B8A85)
        /// --line：#2C2C32 / #D6D4CC
        static let line = dynamic(0x2C2C32, 0xD6D4CC)

        // ---- 固定的（两种主题都不变）----
        /// --black #0C0C0E：招牌、键盘、竖栏
        static let black = hex(0x0C0C0E)
        /// --white #F4F3EE：纸白（小票、海报）
        static let white = hex(0xF4F3EE)
        /// --lime #D8FF2A：主色
        static let lime = hex(0xD8FF2A)
        /// --lime-text：荧光黄当文字用 #D8FF2A / 白天 #6F8A00
        static let limeText = dynamic(0xD8FF2A, 0x6F8A00)
        /// --orange #FF6B1A：大额、警示
        static let orange = hex(0xFF6B1A)
        /// --green #3E8A00：退回来的钱
        static let green = hex(0x3E8A00)
        /// --scrim：rgba(12,12,14,.9) / 白天 .82
        static let scrim = dynamic(0x0C0C0E, 0x0C0C0E, darkAlpha: 0.9, lightAlpha: 0.82)
        /// --shadow-pop 的颜色：6px 6px 0 —— 夜街 lime / 白天 #0C0C0E
        static let popShadow = dynamic(0xD8FF2A, 0x0C0C0E)
        /// --shadow-blk 的颜色：夜街 #000 / 白天 #0C0C0E
        static let blackShadow = dynamic(0x000000, 0x0C0C0E)
        /// 纯白 #FFFFFF（白天把黑块变成「白块黑边」时用的那种白，kit.css 里写死的 #FFFFFF）
        static let pureWhite = hex(0xFFFFFF)

        /// 十六进制 → 固定色（sRGB）。
        static func hex(_ rgb: UInt32, _ alpha: Double = 1) -> SwiftUI.Color {
            SwiftUI.Color(.sRGB,
                          red: Double((rgb >> 16) & 0xFF) / 255,
                          green: Double((rgb >> 8) & 0xFF) / 255,
                          blue: Double(rgb & 0xFF) / 255,
                          opacity: alpha)
        }

        /// 夜街 / 白天两值的动态色：按 userInterfaceStyle 切（dark = 夜街）。
        /// 没指定（.unspecified）按白天处理 —— 与系统默认外观一致。
        static func dynamic(_ dark: UInt32, _ light: UInt32,
                            darkAlpha: Double = 1, lightAlpha: Double = 1) -> SwiftUI.Color {
            #if canImport(UIKit)
            let d = UIColor(stHex: dark, alpha: darkAlpha)
            let l = UIColor(stHex: light, alpha: lightAlpha)
            return SwiftUI.Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l })
            #else
            let d = NSColor(stHex: dark, alpha: darkAlpha)
            let l = NSColor(stHex: light, alpha: lightAlpha)
            return SwiftUI.Color(nsColor: NSColor(name: nil) { ap in
                ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? d : l
            })
            #endif
        }

        /// 占比图（segbar / ranked）的七色（kit.js SHARE_C / SHARE_T）：
        /// 房子订阅黑、吃饭荧光黄、日用橙、再往下灰阶。两种主题都不变（图印在纸上）。
        static let shareFill: [SwiftUI.Color] = [0x0C0C0E, 0xD8FF2A, 0xFF6B1A, 0x6A6A70, 0xA9A8A1, 0xCFCDC4, 0xE8E6DF].map { hex($0) }
        static let shareText: [SwiftUI.Color] = [0xF4F3EE, 0x0C0C0E, 0x0C0C0E, 0xF4F3EE, 0x0C0C0E, 0x0C0C0E, 0x0C0C0E].map { hex($0) }
    }
}

#if canImport(UIKit)
extension UIColor {
    convenience init(stHex rgb: UInt32, alpha: Double = 1) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: CGFloat(alpha))
    }
}
#else
extension NSColor {
    convenience init(stHex rgb: UInt32, alpha: Double = 1) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: CGFloat(alpha))
    }
}
#endif

// MARK: - 尺寸（pt = 稿图 px）

extension ST {
    enum M {
        /// .spine 宽 46
        static let spineWidth: CGFloat = 46
        /// .aibar 高 58、离底 30、左右各 14；.foot 高 104
        static let keeperBarHeight: CGFloat = 58, keeperBarBottom: CGFloat = 30, keeperBarInset: CGFloat = 14, footHeight: CGFloat = 104
        /// .page 左 16、右 62（竖栏 46 + 16）；.page.full 右 16
        static let pageLeading: CGFloat = 16, pageTrailingWithSpine: CGFloat = 62, pageTrailing: CGFloat = 16
        /// 粗边 3、细边 2、偏移阴影 6、按钮切角 12
        static let border: CGFloat = 3, thinBorder: CGFloat = 2, shadow: CGFloat = 6, cut: CGFloat = 12
        /// .shop 宽 78、店与店间距 9；.lamp 高 126
        static let shopWidth: CGFloat = 78, shopGap: CGFloat = 9, lampHeight: CGFloat = 126
        /// .hdr 高 112（含 padding-top 60）；.chh padding-top 60
        static let headerHeight: CGFloat = 112, channelHeaderTop: CGFloat = 60
        /// 触区下限 44
        static let touchMin: CGFloat = 44
        /// 状态栏高 54（.statusbar / .spine top）
        static let statusBarHeight: CGFloat = 54
        /// 稿图机身宽 402
        static let mockupWidth: CGFloat = 402
    }
}
