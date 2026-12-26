//
//  STIcon.swift
//  v7 设计层 · 线性图标
//
//  icons.js（stroke-width 1.8）+ kit.js extra（stroke-width 2）全部图标，stroke = currentColor（= foregroundStyle）。
//  不用 SF Symbols 代替。CSS 里的 `.xxx svg { width; height; stroke-width }` 覆盖 ⇒ 调用处传 size / strokeWidth
//  （stroke-width 是 SVG 用户坐标单位：24 格的 viewBox 画到 18pt 时 2.4 ⇒ 实际 1.8pt）。
//

import SwiftUI

/// 解析好的图标（缓存）。
struct STIconDef {
    let name: String
    let viewBox: CGRect
    let strokeWidth: CGFloat
    let rootFill: Bool
    let elements: [STIconElement]
}

enum STIconLibrary {
    /// 名字 → 原始数据。kit.js 的 I(n) = extra[n] || icons[n]（同名 extra 优先）。
    static func raw(_ name: String) -> STIconData.Raw? { STIconData.extra[name] ?? STIconData.icons[name] }

    /// 全部可用的图标名（icons.js 顺序在前、extra 新增的在后，去重）。
    static let allNames: [String] = {
        var seen = Set<String>(), out: [String] = []
        for n in STIconData.iconNames + STIconData.extraNames where !seen.contains(n) { seen.insert(n); out.append(n) }
        return out
    }()

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: STIconDef] = [:]

    static func def(_ name: String) -> STIconDef? {
        lock.lock(); defer { lock.unlock() }
        if let d = cache[name] { return d }
        guard let r = raw(name) else { return nil }
        let nums = r.viewBox.split(separator: " ").compactMap { Double($0) }.map { CGFloat($0) }
        let vb = nums.count == 4 ? CGRect(x: nums[0], y: nums[1], width: nums[2], height: nums[3]) : CGRect(x: 0, y: 0, width: 24, height: 24)
        let d = STIconDef(name: name, viewBox: vb, strokeWidth: r.strokeWidth, rootFill: r.fill != "none",
                          elements: SVGMarkup.elements(r.inner))
        cache[name] = d
        return d
    }
}

/// 一个图标。宽默认 = size，高按 viewBox 比例；颜色 = 当前 foregroundStyle。
struct STIcon: View {
    let name: String
    var size: CGFloat
    /// 覆盖根上的 stroke-width（SVG 用户坐标单位；nil = 源文件里的值）
    var strokeWidth: CGFloat?

    init(_ name: String, size: CGFloat = 24, strokeWidth: CGFloat? = nil) {
        self.name = name; self.size = size; self.strokeWidth = strokeWidth
    }

    var body: some View {
        let def = STIconLibrary.def(name)
        let vb = def?.viewBox ?? CGRect(x: 0, y: 0, width: 24, height: 24)
        let w = size, h = size * vb.height / vb.width
        Canvas { ctx, sz in
            guard let def else { return }
            let scale = min(sz.width / vb.width, sz.height / vb.height)
            ctx.translateBy(x: (sz.width - vb.width * scale) / 2, y: (sz.height - vb.height * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -vb.minX, y: -vb.minY)
            let rootSW = strokeWidth ?? def.strokeWidth
            for e in def.elements {
                let fillOn = e.fill ?? def.rootFill
                let strokeOn = e.stroke ?? (rootSW > 0)
                var c = ctx
                c.opacity = e.opacity
                switch e.kind {
                case .shape(let path):
                    if fillOn { c.fill(path, with: .foreground) }
                    if strokeOn {
                        let lw = e.strokeWidth ?? (rootSW > 0 ? rootSW : 1)
                        var sc = c
                        sc.opacity = e.opacity * e.strokeOpacity
                        sc.stroke(path, with: .foreground,
                                  style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round, dash: e.dash ?? []))
                    }
                case .text(let str, let at, let fs, let bold, let middle):
                    // neonOpen 的 OPEN：SVG 写的 monospace，这里用 Space Mono（稿图字体栈里的等宽字）
                    let t = Text(verbatim: str).font(ST.Font.mono(fs, bold: bold))
                    let resolved = c.resolve(t)
                    let m = resolved.measure(in: CGSize(width: 1000, height: 1000))
                    let x = middle ? at.x - m.width / 2 : at.x
                    c.draw(resolved, at: CGPoint(x: x, y: at.y), anchor: UnitPoint(x: 0, y: baselineAnchor(fs, m.height)))
                }
            }
        }
        .frame(width: w, height: h)
        .accessibilityHidden(true)
    }

    /// Text 的基线锚点：Space Mono ascent 1.12em（自然行高 = ascent + descent）
    private func baselineAnchor(_ fs: CGFloat, _ height: CGFloat) -> CGFloat {
        guard height > 0 else { return 0.75 }
        return min(1, (fs * 1.12) / height)
    }
}

extension STIcon {
    /// 24 屏「开新店」的图标格稿图那 12 个（screens.html 24 屏原样）。
    static let newShopGrid = ["gym", "people", "pig", "card", "book", "camera", "globe", "star", "hand", "repeat", "shield", "wallet"]
    /// 默认店的分类符号（kit.js CAT：eat coffee daily go buy play home sub other + bank gym）。
    static let categorySymbols = ["dining", "cup", "groceries", "transport", "shopping", "entertainment", "bills", "subscriptions", "unfiled", "swap", "gym"]
    /// 开新店可选的图标目录：分类符号那组 + 24 屏那 12 个 + 常用的几样（去重，顺序固定）。
    static let catalog: [String] = {
        var seen = Set<String>(), out: [String] = []
        for n in categorySymbols + newShopGrid + ["store", "pin", "bolt", "tax", "warranty", "split", "cal", "lock", "clock", "cake", "books", "records", "bike", "plant", "cat", "dog"]
        where !seen.contains(n) && STIconLibrary.raw(n) != nil { seen.insert(n); out.append(n) }
        return out
    }()
}
