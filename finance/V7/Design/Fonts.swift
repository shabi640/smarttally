//
//  Fonts.swift
//  v7 设计层 · 字体
//
//  三套字（tokens.css）：
//    --font       Noto Sans SC 400 / 500 / 700 / 900（正文、标题）
//    --font-disp  Anton（大数字、频道号、键盘数字），缺字回落 Noto Sans SC
//    --font-mono  Space Mono 400 / 700（小票、字幕），缺字回落 Noto Sans SC
//
//  做法：一律走 CoreText 描述符建 CTFont，再包成 SwiftUI.Font（`Font(CTFont)`）。
//  ① Noto Sans SC 是变量字体（NotoSansSC[wght].ttf，默认实例是 Thin 100，命名实例没有 PostScript 名），
//     所以字重用 wght 轴直接给值（kCTFontVariationAttribute），不靠命名实例；
//  ② Anton / Space Mono 里没有汉字：稿图（Chrome）按 font-family 回落到 Noto Sans SC 的同字重，
//     这里用 kCTFontCascadeListAttribute 指定同样的回落（不让系统回落到苹方）；
//  ③ `Font(CTFont)` 是固定字号，不跟 Dynamic Type —— 用户拍板「字号按 402pt 稿 1:1 固定」。
//

import SwiftUI
import CoreText
#if canImport(UIKit)
import UIKit
#endif

extension ST {
    enum Font {
        /// Noto Sans SC 的四档字重（CSS 400 / 500 / 700 / 900）。
        enum SansWeight: CaseIterable, Hashable, Sendable {
            case regular, medium, bold, black
            /// wght 轴的值
            var axisValue: CGFloat {
                switch self {
                case .regular: return 400
                case .medium: return 500
                case .bold: return 700
                case .black: return 900
                }
            }
        }

        /// 打包的字体文件（finance/Resources/Fonts/，两份 Info.plist 的 UIAppFonts 同名单）。
        static let fileNames = ["Anton-Regular.ttf", "SpaceMono-Regular.ttf", "SpaceMono-Bold.ttf", "NotoSansSC[wght].ttf"]

        /// PostScript 名。Noto 用默认实例的名字 + wght 轴。
        static let antonName = "Anton-Regular"
        static let monoName = "SpaceMono-Regular"
        static let monoBoldName = "SpaceMono-Bold"
        static let notoName = "NotoSansSC-Thin"

        /// wght 轴的 tag（'wght' 的四字节整数）
        static let wghtTag: Int = 0x7767_6874

        // MARK: SwiftUI.Font

        /// Anton（大数字、频道号、键盘数字）。
        static func display(_ size: CGFloat) -> SwiftUI.Font { SwiftUI.Font(ctDisplay(size)) }
        /// Space Mono 400 / 700（小票、字幕）。
        static func mono(_ size: CGFloat, bold: Bool = false) -> SwiftUI.Font { SwiftUI.Font(ctMono(size, bold: bold)) }
        /// Noto Sans SC 400 / 500 / 700 / 900。
        static func sans(_ size: CGFloat, _ weight: SansWeight = .regular) -> SwiftUI.Font { SwiftUI.Font(ctSans(size, weight)) }

        // MARK: CTFont（带缓存）

        static func ctSans(_ size: CGFloat, _ weight: SansWeight) -> CTFont {
            cached("s\(weight.axisValue)-\(size)") {
                registerIfNeeded()
                return CTFontCreateWithFontDescriptor(notoDescriptor(weight), size, nil)
            }
        }

        static func ctMono(_ size: CGFloat, bold: Bool) -> CTFont {
            cached("m\(bold)-\(size)") {
                registerIfNeeded()
                let d = CTFontDescriptorCreateWithAttributes([
                    kCTFontNameAttribute: bold ? monoBoldName : monoName,
                    kCTFontCharacterSetAttribute: googleLatinSubsets as CFCharacterSet,
                    kCTFontCascadeListAttribute: [notoDescriptor(bold ? .bold : .regular)],
                ] as CFDictionary)
                return CTFontCreateWithFontDescriptor(d, size, nil)
            }
        }

        static func ctDisplay(_ size: CGFloat) -> CTFont {
            cached("d-\(size)") {
                registerIfNeeded()
                let d = CTFontDescriptorCreateWithAttributes([
                    kCTFontNameAttribute: antonName,
                    kCTFontCharacterSetAttribute: googleLatinSubsets as CFCharacterSet,
                    kCTFontCascadeListAttribute: [notoDescriptor(.regular)],
                ] as CFDictionary)
                return CTFontCreateWithFontDescriptor(d, size, nil)
            }
        }

        /// 稿图（Chrome + Google Fonts CSS2）里 Anton / Space Mono 只有 latin、latin-ext、vietnamese 三个子集
        /// （各自的 unicode-range）；范围外的字（例：「→」U+2192、「≈」U+2248）Chrome 回落到下一个字体 Noto Sans SC。
        /// 打包的是全量字体，这里把覆盖范围限制回这三个子集，让回落和稿图一致。
        static let googleLatinSubsets: CharacterSet = {
            let ranges: [ClosedRange<UInt32>] = [
                // latin
                0x0000...0x00FF, 0x0131...0x0131, 0x0152...0x0153, 0x02BB...0x02BC, 0x02C6...0x02C6, 0x02DA...0x02DA,
                0x02DC...0x02DC, 0x0304...0x0304, 0x0308...0x0308, 0x0329...0x0329, 0x2000...0x206F, 0x20AC...0x20AC,
                0x2122...0x2122, 0x2191...0x2191, 0x2193...0x2193, 0x2212...0x2212, 0x2215...0x2215, 0xFEFF...0xFEFF, 0xFFFD...0xFFFD,
                // latin-ext
                0x0100...0x02BA, 0x02BD...0x02C5, 0x02C7...0x02CC, 0x02CE...0x02D7, 0x02DD...0x02FF, 0x1D00...0x1DBF,
                0x1E00...0x1E9F, 0x1EF2...0x1EFF, 0x2020...0x2020, 0x20A0...0x20AB, 0x20AD...0x20C0, 0x2113...0x2113,
                0x2C60...0x2C7F, 0xA720...0xA7FF,
                // vietnamese
                0x0300...0x0301, 0x0303...0x0304, 0x0308...0x0309, 0x0323...0x0323, 0x1EA0...0x1EF9,
            ]
            var set = CharacterSet()
            for r in ranges {
                if let lo = Unicode.Scalar(r.lowerBound), let hi = Unicode.Scalar(r.upperBound) { set.insert(charactersIn: lo...hi) }
            }
            return set
        }()

        static func notoDescriptor(_ weight: SansWeight) -> CTFontDescriptor {
            CTFontDescriptorCreateWithAttributes([
                kCTFontNameAttribute: notoName,
                kCTFontVariationAttribute: [wghtTag: weight.axisValue],
            ] as CFDictionary)
        }

        // MARK: 注册

        /// 字体在不在：用 PostScript 名建一个 CTFont，拿回来的名字对得上才算在（不在时 CoreText 静默给回落字体）。
        static func isAvailable(_ postScriptName: String) -> Bool {
            let f = CTFontCreateWithName(postScriptName as CFString, 12, nil)
            return (CTFontCopyPostScriptName(f) as String) == postScriptName
        }

        /// 兜底注册：主 App 靠 Info.plist 的 UIAppFonts 自动注册；小组件进程、单测宿主、
        /// 或者 UIAppFonts 没生效时，这里按文件名从 bundle 里找出来注册（进程级）。
        /// 幂等：注册过就直接返回。
        static func registerIfNeeded() {
            registrationLock.lock()
            defer { registrationLock.unlock() }
            if registered { return }
            registered = true
            let required = [antonName, monoName, monoBoldName, notoName]
            if required.allSatisfy(isAvailable) { return }
            for name in fileNames {
                guard let url = fontURL(name) else { continue }
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }

        /// 字体文件在哪：先找本 bundle；在扩展（.appex）里找不到时退到宿主 App 的 bundle。
        static func fontURL(_ fileName: String) -> URL? {
            let ns = fileName as NSString
            let base = ns.deletingPathExtension, ext = ns.pathExtension
            var bundles = [Bundle.main, Bundle(for: BundleToken.self)]
            let mainURL = Bundle.main.bundleURL
            if mainURL.pathExtension == "appex" {
                let app = mainURL.deletingLastPathComponent().deletingLastPathComponent()
                if let b = Bundle(url: app) { bundles.append(b) }
            }
            for b in bundles {
                if let u = b.url(forResource: base, withExtension: ext) { return u }
                if let u = b.url(forResource: base, withExtension: ext, subdirectory: "Fonts") { return u }
            }
            return nil
        }

        private final class BundleToken {}
        private static let registrationLock = NSLock()
        nonisolated(unsafe) private static var registered = false
        private static let cacheLock = NSLock()
        nonisolated(unsafe) private static var cache: [String: CTFont] = [:]

        private static func cached(_ key: String, _ make: () -> CTFont) -> CTFont {
            cacheLock.lock()
            if let f = cache[key] { cacheLock.unlock(); return f }
            cacheLock.unlock()
            let f = make()
            cacheLock.lock(); cache[key] = f; cacheLock.unlock()
            return f
        }
    }
}

// MARK: - 字样（CSS font 简写 → SwiftUI）

/// 一条 CSS 字样：`font: <weight> <size>px/<line-height> <family>; letter-spacing: <em>em`。
///
/// 行高的做法（量过的，见 docs/v7/DESIGN-NOTES.md §3）：
///   · CSS 把字的内容区（ascent + descent）居中放进行盒（line-height × size），
///     即第一行基线离行盒顶 = L/2 + (A − D)/2；
///   · iOS 26 的 `.lineHeight(.exact(points: L))` 让每行正好 L 高，但第一行基线固定落在
///     离顶 1 × 字号处（Noto / Space Mono / Anton 三种字、11 / 20 / 54 三个字号实测一致）；
///   · 两者差一个常数 Δ = L/2 + (A − D)/2 − size，用 `.offset(y: Δ)` 补上（不改布局）。
/// 这样单行、多行、行高小于字体自然行高（line-height: 1）都和 Chrome 排出来的一致。
struct STType: Hashable, Sendable {
    enum Face: Hashable, Sendable {
        case sans(ST.Font.SansWeight)
        case mono(bold: Bool)
        case display
    }

    var face: Face
    var size: CGFloat
    /// CSS line-height 倍数（`11px/1.6` 的 1.6）
    var lineHeight: CGFloat
    /// CSS letter-spacing，单位 em（`.22em` 写 0.22）
    var tracking: CGFloat
    /// text-transform: uppercase
    var uppercase: Bool

    init(_ face: Face, _ size: CGFloat, lh: CGFloat = 1, em: CGFloat = 0, upper: Bool = false) {
        self.face = face; self.size = size; self.lineHeight = lh; self.tracking = em; self.uppercase = upper
    }

    static func sans(_ w: ST.Font.SansWeight, _ size: CGFloat, lh: CGFloat = 1, em: CGFloat = 0, upper: Bool = false) -> STType {
        STType(.sans(w), size, lh: lh, em: em, upper: upper)
    }
    static func mono(_ size: CGFloat, bold: Bool = false, lh: CGFloat = 1, em: CGFloat = 0, upper: Bool = false) -> STType {
        STType(.mono(bold: bold), size, lh: lh, em: em, upper: upper)
    }
    static func display(_ size: CGFloat, lh: CGFloat = 1, em: CGFloat = 0) -> STType {
        STType(.display, size, lh: lh, em: em)
    }

    var ctFont: CTFont {
        switch face {
        case .sans(let w): return ST.Font.ctSans(size, w)
        case .mono(let b): return ST.Font.ctMono(size, bold: b)
        case .display: return ST.Font.ctDisplay(size)
        }
    }
    var font: SwiftUI.Font { SwiftUI.Font(ctFont) }
    /// 行盒高 L
    var lineBox: CGFloat { (size * lineHeight * 1000).rounded() / 1000 }
    /// 字距（pt）
    var trackingPoints: CGFloat { tracking * size }
    /// 基线修正 Δ（见类型注释）
    var baselineShift: CGFloat {
        let f = ctFont
        let a = CTFontGetAscent(f), d = CTFontGetDescent(f)
        return lineBox / 2 + (a - d) / 2 - size
    }

    // 改一项
    func size(_ s: CGFloat) -> STType { var t = self; t.size = s; return t }
    func em(_ e: CGFloat) -> STType { var t = self; t.tracking = e; return t }
    func lh(_ l: CGFloat) -> STType { var t = self; t.lineHeight = l; return t }
    func face(_ f: Face) -> STType { var t = self; t.face = f; return t }
    func bold(_ b: Bool = true) -> STType {
        var t = self
        switch face {
        case .mono: t.face = .mono(bold: b)
        case .sans: t.face = .sans(b ? .bold : .regular)
        case .display: break
        }
        return t
    }
}

extension View {
    /// 套一条 CSS 字样：字体 + 字距 + 行高（含基线修正）。只套在 Text 上（offset 会把整个视图挪）。
    func stType(_ t: STType) -> some View {
        self
            .font(t.font)
            .tracking(t.trackingPoints)
            .textCase(t.uppercase ? .uppercase : nil)
            .lineHeight(.exact(points: t.lineBox))
            .offset(y: t.baselineShift)
            // offset 不改对齐参考线：把基线参考线也挪到画出来的位置，HStack(alignment: .firstTextBaseline) 才按看得见的基线对齐
            .alignmentGuide(.firstTextBaseline) { $0[.firstTextBaseline] + t.baselineShift }
            .alignmentGuide(.lastTextBaseline) { $0[.lastTextBaseline] + t.baselineShift }
    }
}

// MARK: - 币种代码和数不拆开（宽四）

extension String {
    /// 显示层：三字母币种代码（「VND」「CHF」）和它后面的数之间的那个普通空格换成不换行空格（U+00A0），系统自己折行时不会把「VND」留在上一行、
    /// 数字掉到下一行（「电力剩 VND / 11,132,000」）。没有三字码的句子（英镑 / 日元 / 韩元带符号的）原样返回、一个字不变。
    /// ⚠️ 只给**画在屏上的那一个 Text** 用；`STMoney` 吐出来的字串、读屏标签、导出、发给模型的字串一律不碰（调用方把读屏标签设回原句）。
    var stGlued: String {
        guard contains(" ") else { return self }
        let chars = Array(self)
        guard chars.count >= 5 else { return self }
        var out = chars
        var changed = false
        var i = 0
        while i + 4 < chars.count {
            // 三个大写 ASCII 字母，前面不是字母（整个词就是三字码），后面一个普通空格
            if chars[i].isASCII, chars[i].isUppercase, chars[i + 1].isASCII, chars[i + 1].isUppercase, chars[i + 2].isASCII, chars[i + 2].isUppercase,
               chars[i + 3] == " ", i == 0 || !chars[i - 1].isLetter,
               Self.glueCodes.contains(String(chars[i...(i + 2)])) {
                var j = i + 4
                while j < chars.count, "−-+(~≈".contains(chars[j]) { j += 1 }
                if j < chars.count, chars[j].isNumber {
                    out[i + 3] = "\u{00A0}"
                    changed = true
                }
                i += 4
            } else {
                i += 1
            }
        }
        return changed ? String(out) : self
    }

    /// 「VND」「+VND」「−VND」：头上可以有正负号 / 括号，去掉之后正好是一个真币种码。
    var isSignedCurrencyCode: Bool {
        let core = drop(while: { "−-+(~≈".contains($0) })
        return core.count == 3 && Self.glueCodes.contains(String(core))
    }

    /// 真币种码（同 `STFold.currencyCodes`；放在这里是因为小组件 target 编不到 `STFold`）。
    static let glueCodes = Set(Locale.commonISOCurrencyCodes)
}

/// `Text(...)` + 字样 的简写。
/// 句子里有「三字码 + 空格 + 数」（`VND 1,464,000`）时，画出来的字里那个空格换成不换行空格（`stGlued`），读屏仍念原句。
struct STText: View {
    let text: String
    let type: STType
    var color: SwiftUI.Color?
    init(_ text: String, _ type: STType, color: SwiftUI.Color? = nil) {
        self.text = text; self.type = type; self.color = color
    }
    var body: some View {
        let shown = text.stGlued
        if shown != text {
            colored(Text(verbatim: shown)).accessibilityLabel(Text(verbatim: text))
        } else {
            colored(Text(verbatim: text))
        }
    }

    @ViewBuilder private func colored(_ t: Text) -> some View {
        if let color {
            t.stType(type).foregroundStyle(color)
        } else {
            t.stType(type)
        }
    }
}
