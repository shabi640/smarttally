// measure-symbol-ink.swift —— 分类符号族的墨量复核（简报 §4.2-18 的四条判据）
//
// 用法：swift scripts/measure-symbol-ink.swift [finance/Assets.xcassets]
//   不带参数 = 只量「改版前」的 SF Symbols 族（立碑用）。
//   带 Assets 路径 = 连自绘族一起量，并把四条判据逐条判一遍。
//
// ## 这支脚本量的是什么，不量什么
//
// 量：把符号栅格化后按 alpha 加权数格子 ⇒ 着墨面积 pt² 与外接框 pt。
//     ⭐ **重叠只算一次**（栅格化天然如此）—— 这正是设计期选这套测法的理由：
//     「路径长 × 线宽」与几何估算都会把交叉处双计，方向是反的。
//
// ⛔ 不量「屏幕上的最终值」。自绘族在这里是**从模板 SVG 的 Regular-M 路径**读出来的，
//    而屏幕上那一份要经过 actool 编译 + CoreUI 渲染。真正的验收门是
//    `financeTests/CategorySymbolInkTests.swift`（在模拟器上 `UIImage(named:)` 现测）。
//    这支脚本的价值是**不用起模拟器就能复核**，以及把改版前那一族的账留在纸面上。
//
// ## 点数口径：⭐ **全脚本统一 20pt**（2026-09-03 订正）
//
// 原来 `measureSF` 的默认点数是 **17**，而自绘那一侧的 `unitsPerPoint = 50` 把模板铺成 **20pt**
// ⇒ 同一次运行打出来的两张表差一个 **(20/17)² = 1.384** 的系数，而表头只写「实测」。
// 读者（包括写这支脚本的人自己）会直接跨表相减，于是「换族之后墨量掉了一半」这种假结论
// 就地生成 —— 裁定 90 里那个「宿主侧只有 1.4–1.7 倍」的假数正是这么来的。
// ⇒ 今天两侧都在 **pointSize 20** 上量，表头逐张印出点数。
// ⚠️ 换点数**不影响任何一条判据**：四条判据全是**族内**的比值 / 极差（与点数无关），
//    变的只是各表 pt² 的绝对值口径。
//
// ⚠️ 两侧的量法仍然不同（SF 走 `NSImage` 栅格化、自绘走模板路径换算），
//    所以跨侧比较**只在同点数下、只比数量级与方向**上成立，⛔ 别把两侧的 pt² 当同一台仪器的读数。
//    屏幕上的真值一律以设备侧（`financeTests/CategorySymbolInkTests.swift`）为准。

import AppKit
import Foundation

// MARK: - 通用量具

struct Sample { let name: String; let ink: Double; let w: Double; let h: Double }

/// 把一条 CGPath 按 nonZero 填充栅格化，返回（墨量, 宽, 高），单位 = 传入路径的单位。
func rasterize(_ path: CGPath, unitsPerPoint: Double, scale: CGFloat = 24) -> (Double, Double, Double) {
    let b = path.boundingBoxOfPath.insetBy(dx: -2, dy: -2)
    let w = Int((b.width * scale).rounded(.up)), h = Int((b.height * scale).rounded(.up))
    guard w > 0, h > 0,
          let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return (0, 0, 0) }
    ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale); ctx.translateBy(x: -b.minX, y: -b.minY)
    ctx.setFillColor(gray: 0, alpha: 1); ctx.addPath(path); ctx.fillPath()
    guard let data = ctx.data else { return (0, 0, 0) }
    let buf = data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * h)
    var covered = 0.0
    var minx = w, maxx = -1, miny = h, maxy = -1
    for y in 0..<h { for x in 0..<w {
        let a = 1.0 - Double(buf[y * ctx.bytesPerRow + x]) / 255.0
        covered += a
        if a > 0.35 { minx = min(minx, x); maxx = max(maxx, x); miny = min(miny, y); maxy = max(maxy, y) }
    }}
    guard maxx >= 0 else { return (0, 0, 0) }
    // ⚠️ 每一步都标死类型，⛔ 别把它压回一行 `return (a / (u*u), …, …)`：
    // 那一行是本仓 CLAUDE.md 记的那个坑（没标类型的表达式里重载算符候选量撞求解器预算），
    // 本机实测 `swift scripts/measure-symbol-ink.swift` 光前端类型检查就要 **12 分钟**（单核 94%）；
    // 拆开标注之后**几秒**。判据是「编译真的慢」，不是哪种语法。
    let areaUnits: Double = covered / Double(scale * scale)
    let u: Double = unitsPerPoint
    let ink: Double = areaUnits / (u * u)
    let boxW: Double = Double(maxx - minx + 1) / Double(scale) / u
    let boxH: Double = Double(maxy - miny + 1) / Double(scale) / u
    return (ink, boxW, boxH)
}

// MARK: - 改版前：SF Symbols 那一族

/// 改版前的分类族（2026-09-03 之前 `CategoryStyle` 那张表）+ 当时的回落 `tag.fill`。
/// ⚠️ 这是一份**历史记录**，⛔ 不是今天那张表的镜像：`airplane` / `cross.case` / `house`
///    （旅行 / 健康 / 房租）在 2026-09-03 那一批被**整行删掉**了 —— 留在表里会把
///    「换完之后齐了」这句话变成假话。两台仪器在**同一个点数（20）**下同向：
///    本脚本（宿主）168.90 / 192.55 / 171.58 ÷ 自绘族中位数 79.73 ⇒ **2.12 / 2.42 / 2.15×**；
///    设备侧（`CategorySymbolInkTests.reportRemovedSystemGlyphs`）158.93 / 174.89 / 154.24
///    ÷ 中位数 81.25 ⇒ **1.96 / 2.15 / 1.90×**。
///    ⛔ 别再写「两侧不可换算」——那句话当初是拿 17pt 的 SF 去除 20pt 的自绘中位数
///    得出的假结论（见文件头「点数口径」）。
///    今天那三个名字回落到虚线圆，与任何别的自建分类一样。留在这里只为把「换族的理由」
///    那笔账留在纸面上。
/// ⚠️ 名单里还留着几枚**别处**在用的符号，量它们只为对照，
///    ⛔ 它们不参与「分类族极差」那个数。
let sfCategoryFamily = ["fork.knife", "cart.fill", "tram.fill", "bag.fill", "film",
                        "doc.text", "arrow.triangle.2.circlepath",
                        "airplane", "cross.case", "house", "tag.fill"]
let sfReference = ["list.bullet.rectangle.portrait", "chart.pie", "gearshape", "wallet.bifold"]

/// ⚠️ `pointSize` **没有默认值是故意的**：它原来默认 17，而自绘那一侧钉死在 20 ——
/// 一个不写在调用点的默认值把两张表拆成了两个口径，谁也没看见。⇒ 调用点必须自己写。
func measureSF(_ names: [String], pointSize: CGFloat) -> [Sample] {
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
    var out: [Sample] = []
    for n in names {
        guard let img = NSImage(systemSymbolName: n, accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg) else { print("\(n)\tMISSING"); continue }
        let s = img.size
        let scale = 4.0
        let w = Int(s.width * scale), h = Int(s.height * scale)
        guard w > 0, h > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.black.setFill()
        img.draw(in: NSRect(x: 0, y: 0, width: s.width * scale, height: s.height * scale))
        NSGraphicsContext.restoreGraphicsState()
        var covered = 0.0
        var minx = w, maxx = -1, miny = h, maxy = -1
        for y in 0..<h { for x in 0..<w {
            guard let c = rep.colorAt(x: x, y: y) else { continue }
            let a = c.alphaComponent
            covered += a
            if a > 0.35 { minx = min(minx, x); maxx = max(maxx, x); miny = min(miny, y); maxy = max(maxy, y) }
        }}
        guard maxx >= 0 else { continue }
        out.append(Sample(name: n, ink: covered / (scale * scale),
                          w: Double(maxx - minx + 1) / scale, h: Double(maxy - miny + 1) / scale))
    }
    return out
}

// MARK: - 改版后：从模板 SVG 读 Regular-M

/// 生成器只吐 M / L / C / Z 四种命令，所以这里的解析器可以很短。
func parseGenerated(_ d: String) -> CGPath {
    let p = CGMutablePath()
    var i = d.startIndex
    var nums: [CGFloat] = []
    var cmd: Character = " "
    func flush(_ c: Character) {
        switch c {
        case "M": p.move(to: CGPoint(x: nums[0], y: nums[1]))
        case "L": p.addLine(to: CGPoint(x: nums[0], y: nums[1]))
        case "C": p.addCurve(to: CGPoint(x: nums[4], y: nums[5]),
                             control1: CGPoint(x: nums[0], y: nums[1]),
                             control2: CGPoint(x: nums[2], y: nums[3]))
        case "Z": p.closeSubpath()
        default: break
        }
        nums.removeAll()
    }
    while i < d.endIndex {
        let c = d[i]
        if c.isLetter {
            if cmd != " " { flush(cmd) }
            cmd = c; i = d.index(after: i)
            if c == "Z" { flush("Z"); cmd = " " }
            continue
        }
        if c == " " { i = d.index(after: i); continue }
        var s = ""
        if c == "-" { s.append(c); i = d.index(after: i) }
        while i < d.endIndex, d[i].isNumber || d[i] == "." { s.append(d[i]); i = d.index(after: i) }
        nums.append(CGFloat(Double(s) ?? 0))
    }
    if cmd != " " && !nums.isEmpty { flush(cmd) }
    return p
}

/// 自绘族。前七枚 = 播种的七个分类（判据只看它们），第八枚是回落。
let drawnFamily = ["paylog.dining", "paylog.groceries", "paylog.transport", "paylog.shopping",
                   "paylog.entertainment", "paylog.subscriptions", "paylog.bills"]
let drawnFallback = "paylog.unfiled"
let drawnEmptyState = "paylog.ledger.empty"

/// 模板单位 → pt。生成器把画稿的 grid×grid 网格铺满 1000 个模板单位，
/// 而 1 网格单位在「该枚的设计点数」下正好 1pt ⇒ 单位/pt = 1000 / grid。
/// ⚠️ 分类族 grid 20 ⇒ 50（设计点数 20pt）；空态记号 grid 28 ⇒ 35.714（设计点数 28pt）。
/// ⛔ 两者的 pt² **不可互比** —— 它们本来就不在同一个点数上出现。
func unitsPerPoint(_ asset: String) -> Double { asset == drawnEmptyState ? 1000.0 / 28.0 : 50.0 }

func measureDrawn(_ assets: URL, _ names: [String]) -> [Sample] {
    names.compactMap { n in
        let url = assets.appendingPathComponent("\(n).symbolset/\(n).svg")
        guard let svg = try? String(contentsOf: url, encoding: .utf8),
              let r = svg.range(of: "<g id=\"Regular-M\">") else { print("\(n)\tMISSING"); return nil }
        let rest = svg[r.upperBound...]
        guard let a = rest.range(of: "d=\""), let b = rest[a.upperBound...].range(of: "\"") else { return nil }
        let (ink, w, h) = rasterize(parseGenerated(String(rest[a.upperBound..<b.lowerBound])),
                                    unitsPerPoint: unitsPerPoint(n))
        return Sample(name: n, ink: ink, w: w, h: h)
    }
}

// MARK: - 报告

func table(_ title: String, _ s: [Sample]) {
    print("\n── \(title) ──")
    for x in s {
        print(String(format: "%-34@ ink=%7.2fpt²  box=%5.2f×%5.2fpt", x.name as NSString, x.ink, x.w, x.h))
    }
    guard s.count > 1 else { return }
    let inks = s.map(\.ink).sorted()
    let median = inks[inks.count / 2]
    let spread = inks.last! / inks.first!
    let inBand = s.filter { $0.ink >= median * 0.75 && $0.ink <= median * 1.25 }.count
    let dw = s.map(\.w).max()! - s.map(\.w).min()!
    let dh = s.map(\.h).max()! - s.map(\.h).min()!
    print(String(format: "   中位数 %.2f · 极差 %.3f× · ±25%% 带内 %d/%d · 框极差 宽 %.2f / 高 %.2fpt",
                 median, spread, inBand, s.count, dw, dh))
}

// ⭐ 两侧同点数（20）—— 见文件头「点数口径」。⛔ 别把这个 20 改回 17。
let sfFamily = measureSF(sfCategoryFamily, pointSize: 20)
table("改版前 · SF Symbols 分类族 @20pt（含当时的回落 tag.fill）", sfFamily)
table("对照 · 底栏导航四枚 @20pt（⛔ 不参与分类族判据）", measureSF(sfReference, pointSize: 20))

guard CommandLine.arguments.count > 1 else {
    print("\n（没传 Assets 路径 ⇒ 只量了改版前那一族。传 finance/Assets.xcassets 可以连自绘族一起判。）")
    exit(0)
}
let assets = URL(fileURLWithPath: CommandLine.arguments[1])
let drawn = measureDrawn(assets, drawnFamily)
table("改版后 · 自绘族 @20pt（播种七枚，判据只看这七枚）", drawn)
// ⚠️ 回落与空态记号**分开两张表**：它们的设计点数不同（20 / 28），
// 放同一张表会打出一个「极差 1.45×」的假数 —— 那是两个点数之差，不是墨色之差。
table("改版后 · 回落（@20pt，报数，⛔ 不进族内极差）", measureDrawn(assets, [drawnFallback]))
table("改版后 · 空态记号（@28pt，报数）", measureDrawn(assets, [drawnEmptyState]))

// —— 四条判据 ——
print("\n── 简报 §4.2-18 的四条判据 ──")
var failed = 0
func judge(_ name: String, _ ok: Bool, _ detail: String) {
    print("\(ok ? "✅" : "❌") \(name)：\(detail)")
    if !ok { failed += 1 }
}
let inks = drawn.map(\.ink).sorted()
let median = inks[inks.count / 2]
let spread = inks.last! / inks.first!
judge("族内极差 ≤ 1.6×", spread <= 1.6, String(format: "%.3f×", spread))
let inBand = drawn.filter { $0.ink >= median * 0.75 && $0.ink <= median * 1.25 }.count
judge("±25% 带内 ≥ 90%", Double(inBand) / Double(drawn.count) >= 0.9, "\(inBand)/\(drawn.count)")
let dw = drawn.map(\.w).max()! - drawn.map(\.w).min()!
let dh = drawn.map(\.h).max()! - drawn.map(\.h).min()!
judge("外接框宽高各自极差 ≤ 2pt", dw <= 2 && dh <= 2, String(format: "宽 %.2f / 高 %.2fpt", dw, dh))
if let fb = measureDrawn(assets, [drawnFallback]).first {
    judge("回落 ≤ 中位数", fb.ink <= median, String(format: "%.2f ≤ %.2f", fb.ink, median))
}
// 立碑用的对照：改版前那一族的极差是多少
let sfInks = sfFamily.map(\.ink).sorted()
if let lo = sfInks.first, let hi = sfInks.last {
    print(String(format: "\n（对照：改版前那一族极差 %.2f× —— 换族的理由就是这个数。）", hi / lo))
}
exit(failed == 0 ? 0 : 1)
