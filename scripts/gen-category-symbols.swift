// gen-category-symbols.swift —— 画稿线稿 → SF Symbols 模板 .symbolset 生成器
//
// 用法：swift scripts/gen-category-symbols.swift finance/Assets.xcassets
//
// ## 为什么需要这一支（三条实测硬事实，全部是本机验出来的）
//
// ① **.symbolset 模板不认 stroke**。模板 SVG 里的 `<path>` 只会被**填充**；
//    照画稿原样写 `fill="none" stroke="#6E6B63" stroke-width="1.8"` 会渲染成一块实心疙瘩。
//    ⇒ 线稿必须**先描边转轮廓再填**（本脚本用 CoreGraphics 的
//    `CGPath.copy(strokingWithWidth:lineCap:lineJoin:miterLimit:)`）。
// ② 模板要求 `Regular-S / Regular-M / Regular-L` 三组齐全（本脚本照生），
//    而这三组在本族里是**同一个形状的三种笔宽**，⛔ 不是三种大小：
//    · 几何**一样大** —— `transform(forVariant:grid:)` 三档共用同一条 `scale = 1000/grid`，
//      L 组只是把 M 组整体右移 950 模板单位换个格子摆，零形变；
//    · 唯一的差别是 `strokeWidth(forVariant:)` 给 S 档 **2.2**、M/L 档 **1.8**。
//    ⇒ `.imageScale(.small)` 选到 S 组＝**大小不变、线变粗**，正是画稿 ⑤区那句
//    「紧凑档 tile 28 / glyph 16 + 线宽补到 2.2（尺寸缩了，视觉墨色不掉）」要的东西。
//    `CategoryTile.glyphScale(forBaseSide:)` 已照此接线，
//    由 `financeTests/CategorySymbolInkTests.imageScaleSelectsStrokeVariant` 现测钉住。
//    ⚠️⚠️ 这里 2026-09-03 早些时候写着相反的话（「三档渲染逐位相同、S 取不到、
//    ⛔ 别拿 .imageScale 接紧凑档」）。那不是设备的行为，是**量具坏了**：
//    当时那份测试的 `measure()` 无条件 `withConfiguration(pointSize:weight:)`，
//    而那是**替换**语义 ⇒ 调用点设的 scale 被抹掉，判据成了恒真式、永远不可能红。
//    ⛔ 别照旧句子再把 `.imageScale` 判死。
//    ⚠️ **字重是另一回事，那条没错**：本脚本只出 `Regular` 一组，
//    SF Symbols 模板的 Ultralight…Black 九档一个都没生 ⇒ 挂 `.fontWeight` 什么都不会发生。
// ③ 缩放规则：渲染高度 = 图形高度(模板单位) / cap 带(706) × 0.7057 × pointSize。
//
// ## 坐标映射（由模板几何反推；每次生成都会复算并打印外接框）
//
// 模板画布 3300×2200；Baseline y=1453、Capline y=747 ⇒ cap 带 706 单位、中心 y=1100。
// 三档的左右边距各 1000 单位宽：S 200…1200（心 700）· M 1150…2150（心 1650）· L 2100…3100（心 2600）。
// 画稿网格 grid×grid（分类 20、空态记号 28）居中落进那 1000 单位：
//     scale = 1000 / grid
//     x' = 心x + scale × (x − grid/2)
//     y' = 1100 + scale × (y − grid/2)
// ⇒ 分类族 scale = 50（1 网格单位在 pointSize 20 下正好 1pt，线宽 1.8 网格单位 = 1.8pt）。
// ⇒ 空态记号 grid 28 ⇒ scale = 35.714，于是 pointSize **28** 下 1 网格单位 = 1pt、线宽仍是 1.8pt
//    —— 也就是画稿那句「渲染 28pt」照字面成立。
//
// ⛔ 画稿上那些 pt² 墨量数字（76.11 / 86.92 / …）**不许抄进代码注释**：
//    那是设计稿上的量，不是屏幕上的量。屏幕上的量由 measure-symbol-ink.swift 现测。

import AppKit
import CoreGraphics
import Foundation

// MARK: - 画稿路径（逐字抄自 components/parts/Components.body.html ⑤区与⑨区）

/// 一枚符号的定义。`d` 是画稿里那几条 `<path d="…">` 的原文。
struct Glyph {
    let asset: String        // Assets.xcassets 里的 .symbolset 名
    let label: String        // 中文名，只进生成物的注释
    let grid: CGFloat        // 画稿 viewBox 边长（分类 20 / 空态 28）
    let subpaths: [String]   // 画稿原文
    /// 虚线（画稿 ⑤区「未归类」那一枚的 stroke-dasharray）。nil = 实线。
    var dash: [CGFloat]? = nil
}

/// ⑤区八枚 + ⑨区空态一枚。⛔ 路径原文照抄，改这里等于改设计。
let glyphs: [Glyph] = [
    Glyph(asset: "paylog.dining", label: "餐饮", grid: 20, subpaths: [
        "M3.4 3.4V7M5.6 3.4V7M7.8 3.4V7",
        "M3.4 7h4.4",
        "M5.6 7v9.6",
        "M14.6 3.4c2.4 1.6 2.4 5.4 0 6.8v6.4",
    ]),
    Glyph(asset: "paylog.groceries", label: "日用", grid: 20, subpaths: [
        "M3.4 8h13.2",
        "M7 8a3 4.4 0 0 1 6 0",
        "M4.8 8l1.5 8.6h7.4L15.2 8",
    ]),
    Glyph(asset: "paylog.transport", label: "交通", grid: 20, subpaths: [
        "M3.4 16.6V6.4a2.8 2.8 0 0 1 2.8-2.8h7.6a2.8 2.8 0 0 1 2.8 2.8v10.2",
        "M5.8 11h8.4",
    ]),
    Glyph(asset: "paylog.shopping", label: "购物", grid: 20, subpaths: [
        "M3.6 7.8v7.2a1.6 1.6 0 0 0 1.6 1.6h9.6a1.6 1.6 0 0 0 1.6-1.6V7.8",
        "M7 7.8a3 4.2 0 0 1 6 0",
    ]),
    Glyph(asset: "paylog.entertainment", label: "娱乐", grid: 20, subpaths: [
        "M5 3.8l10.8 5.6a0.9 0.9 0 0 1 0 1.6l-10.8 5.6a0.9 0.9 0 0 1 -1.4 -0.8V4.6a0.9 0.9 0 0 1 1.4 -0.8Z",
    ]),
    Glyph(asset: "paylog.subscriptions", label: "订阅", grid: 20, subpaths: [
        "M4.2 12.2a6.2 6.2 0 0 1 9.4-7.4",
        "M10.4 3.4h3.6v3.6",
        "M15.8 7.8a6.2 6.2 0 0 1-9.4 7.4",
        "M9.6 16.6H6v-3.6",
    ]),
    Glyph(asset: "paylog.bills", label: "账单", grid: 20, subpaths: [
        "M3.6 3.6h12.8v11.6l-3.2 1.4-3.2-1.4-3.2 1.4-3.2-1.4Z",
    ]),
    // 回落档：虚线圆。⛔ 别把它挪去当空态记号（画稿：「那一枚已经有意思了」）。
    Glyph(asset: "paylog.unfiled", label: "未归类", grid: 20, subpaths: [
        "M10 3.4a6.6 6.6 0 1 0 0.02 0",
    ], dash: [2.6, 2.8]),
    // ⑨区空态：一本摊开的账本。网格 28（画稿 viewBox 就是 28）。
    Glyph(asset: "paylog.ledger.empty", label: "空态记号", grid: 28, subpaths: [
        "M5 23.4V6.2A2.2 2.2 0 0 1 7.2 4h13.6A2.2 2.2 0 0 1 23 6.2v17.2H7.2A2.2 2.2 0 0 1 5 21.6Z",
        "M9.6 10.4h8.8",
        "M9.6 15.2h5.4",
    ]),
]

// MARK: - 迷你 SVG path 解析（只实现画稿真正用到的命令）

/// 支持 M/m L/l H/h V/v C/c A/a Z/z。⛔ 没实现 S/T/Q —— 画稿里一个都没有；
/// 将来的新画稿真用到它们，这里会 fatalError 而不是悄悄画错。
struct PathParser {
    private var scanner: [Character]
    private var i = 0
    init(_ d: String) { scanner = Array(d) }

    private mutating func skipSeparators() {
        while i < scanner.count, scanner[i] == " " || scanner[i] == "," || scanner[i] == "\n" || scanner[i] == "\t" { i += 1 }
    }

    private mutating func peekCommand() -> Character? {
        skipSeparators()
        guard i < scanner.count else { return nil }
        let c = scanner[i]
        return c.isLetter ? c : nil
    }

    /// 读一个数。要处理 `9.4-7.4` 这种「负号即分隔符」的紧凑写法。
    private mutating func number() -> CGFloat {
        skipSeparators()
        var s = ""
        if i < scanner.count, scanner[i] == "-" || scanner[i] == "+" { s.append(scanner[i]); i += 1 }
        while i < scanner.count, scanner[i].isNumber || scanner[i] == "." { s.append(scanner[i]); i += 1 }
        guard let v = Double(s) else { fatalError("path 里读不出数字：'\(s)' @\(i)") }
        return CGFloat(v)
    }

    private mutating func flag() -> Bool {
        skipSeparators()
        let c = scanner[i]; i += 1
        return c == "1"
    }

    /// 解析成 CGPath（画稿坐标系，y 向下）。
    mutating func parse() -> CGPath {
        let path = CGMutablePath()
        var cur = CGPoint.zero
        var start = CGPoint.zero
        var cmd: Character = "M"

        while true {
            skipSeparators()
            guard i < scanner.count else { break }
            if let c = peekCommand() { cmd = c; i += 1 }

            switch cmd {
            case "M", "m":
                var p = CGPoint(x: number(), y: number())
                if cmd == "m" { p = CGPoint(x: cur.x + p.x, y: cur.y + p.y) }
                path.move(to: p); cur = p; start = p
                // 同一个 M 后面跟多组坐标 = 隐式 lineto（SVG 规范）
                cmd = (cmd == "M") ? "L" : "l"
            case "L", "l":
                var p = CGPoint(x: number(), y: number())
                if cmd == "l" { p = CGPoint(x: cur.x + p.x, y: cur.y + p.y) }
                path.addLine(to: p); cur = p
            case "H", "h":
                var x = number(); if cmd == "h" { x += cur.x }
                let p = CGPoint(x: x, y: cur.y); path.addLine(to: p); cur = p
            case "V", "v":
                var y = number(); if cmd == "v" { y += cur.y }
                let p = CGPoint(x: cur.x, y: y); path.addLine(to: p); cur = p
            case "C", "c":
                var c1 = CGPoint(x: number(), y: number())
                var c2 = CGPoint(x: number(), y: number())
                var p  = CGPoint(x: number(), y: number())
                if cmd == "c" {
                    c1 = CGPoint(x: cur.x + c1.x, y: cur.y + c1.y)
                    c2 = CGPoint(x: cur.x + c2.x, y: cur.y + c2.y)
                    p  = CGPoint(x: cur.x + p.x,  y: cur.y + p.y)
                }
                path.addCurve(to: p, control1: c1, control2: c2); cur = p
            case "A", "a":
                let rx = number(), ry = number(), rot = number()
                let large = flag(), sweep = flag()
                var p = CGPoint(x: number(), y: number())
                if cmd == "a" { p = CGPoint(x: cur.x + p.x, y: cur.y + p.y) }
                addArc(path, from: cur, to: p, rx: rx, ry: ry, rotDeg: rot, largeArc: large, sweep: sweep)
                cur = p
            case "Z", "z":
                path.closeSubpath(); cur = start
            default:
                fatalError("未实现的 path 命令：\(cmd)")
            }
        }
        return path
    }
}

/// SVG 端点参数化圆弧 → 三次贝塞尔（W3C SVG 1.1 附录 F.6 的标准算法）。
///
/// ⚠️ 画稿坐标系 y 向下，而 F.6 的推导写在数学坐标系里。整个推导只用到线性变换，
/// 所以公式照抄在 y 向下的系里**依然成立**，只是 sweep 的旋向观感是反的。
/// 正确性不靠这段注释担保：生成时每一枚都会用「轮廓填充 vs 直接描边」对拍墨量。
func addArc(_ path: CGMutablePath, from p0: CGPoint, to p1: CGPoint,
            rx rxIn: CGFloat, ry ryIn: CGFloat, rotDeg: CGFloat,
            largeArc: Bool, sweep: Bool) {
    if rxIn == 0 || ryIn == 0 || (p0.x == p1.x && p0.y == p1.y) {
        path.addLine(to: p1); return
    }
    var rx = abs(rxIn), ry = abs(ryIn)
    let phi = rotDeg * .pi / 180
    let cosP = cos(phi), sinP = sin(phi)

    let dx2 = (p0.x - p1.x) / 2, dy2 = (p0.y - p1.y) / 2
    let x1p =  cosP * dx2 + sinP * dy2
    let y1p = -sinP * dx2 + cosP * dy2

    // 半径太小时按 F.6.6 等比放大，保证有解
    let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
    if lambda > 1 { let s = sqrt(lambda); rx *= s; ry *= s }

    let sign: CGFloat = (largeArc != sweep) ? 1 : -1
    let num = rx*rx*ry*ry - rx*rx*y1p*y1p - ry*ry*x1p*x1p
    let den = rx*rx*y1p*y1p + ry*ry*x1p*x1p
    let co = sign * sqrt(max(0, num / den))
    let cxp =  co * rx * y1p / ry
    let cyp = -co * ry * x1p / rx

    let cx = cosP * cxp - sinP * cyp + (p0.x + p1.x) / 2
    let cy = sinP * cxp + cosP * cyp + (p0.y + p1.y) / 2

    func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
        let dot = ux*vx + uy*vy
        let len = sqrt(ux*ux + uy*uy) * sqrt(vx*vx + vy*vy)
        var a = acos(min(1, max(-1, dot / len)))
        if ux*vy - uy*vx < 0 { a = -a }
        return a
    }
    let theta1 = angle(1, 0, (x1p - cxp)/rx, (y1p - cyp)/ry)
    var delta  = angle((x1p - cxp)/rx, (y1p - cyp)/ry, (-x1p - cxp)/rx, (-y1p - cyp)/ry)
    if !sweep && delta > 0 { delta -= 2 * .pi }
    if  sweep && delta < 0 { delta += 2 * .pi }

    // 每段 ≤90°，用标准 k = 4/3·tan(Δ/4) 控制柄
    let segments = max(1, Int(ceil(abs(delta) / (.pi / 2) - 1e-9)))
    let d = delta / CGFloat(segments)
    let k = 4.0 / 3.0 * tan(d / 4)
    var th = theta1
    for _ in 0..<segments {
        let th2 = th + d
        func map(_ ex: CGFloat, _ ey: CGFloat) -> CGPoint {
            CGPoint(x: cosP * rx * ex - sinP * ry * ey + cx,
                    y: sinP * rx * ex + cosP * ry * ey + cy)
        }
        // 椭圆参数式的导数，映射回画稿空间后就是控制柄方向
        func deriv(_ t: CGFloat) -> CGVector {
            CGVector(dx: -cosP * rx * sin(t) - sinP * ry * cos(t),
                     dy: -sinP * rx * sin(t) + cosP * ry * cos(t))
        }
        let p1e = map(cos(th), sin(th))
        let p2e = map(cos(th2), sin(th2))
        let d1 = deriv(th), d2 = deriv(th2)
        path.addCurve(to: p2e,
                      control1: CGPoint(x: p1e.x + k * d1.dx, y: p1e.y + k * d1.dy),
                      control2: CGPoint(x: p2e.x - k * d2.dx, y: p2e.y - k * d2.dy))
        th = th2
    }
}

// MARK: - 描边转轮廓

/// 画稿线稿 → 填充轮廓。三档变体的线宽不同，所以每档都要单独描一次。
func outline(_ src: CGPath, width: CGFloat, dash: [CGFloat]?) -> CGPath {
    var p = src
    if let dash { p = p.copy(dashingWithPhase: 0, lengths: dash) }
    return p.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
}

// MARK: - 模板几何

let canvasW: CGFloat = 3300, canvasH: CGFloat = 2200
let baseline: CGFloat = 1453, capline: CGFloat = 747
let capCenterY = (baseline + capline) / 2      // 1100
/// 三档的左右边距（与 Guides 里那 12 条线逐位一致）
let margins: [(name: String, left: CGFloat, right: CGFloat)] = [
    ("S", 200, 1200), ("M", 1150, 2150), ("L", 2100, 3100),
]
/// 线宽（画稿网格单位）：S 档补到 2.2 让「尺寸缩了、视觉墨色不掉」，M/L 用画稿的 1.8。
///
/// ⚠️ 这是本族 S/M/L 之间**唯一**的差别 —— 三档的几何变换共用同一条
/// `scale = 1000/grid`（见 `transform(forVariant:grid:)`），⇒ 三档画出来一样大。
/// 名字里的「S/M/L」在这里只是模板要求的三个格子名，⛔ 不是三档光学尺寸。
/// ⚠️ S 档在设备上**取得到**（文件头 ②）：`CategoryTile` 的 28 / 24 两档挂 `.imageScale(.small)`
/// 就落在这行 2.2 上 —— 改这个数会**直接改屏幕上紧凑档的笔宽**，⛔ 不是空转的常量。
func strokeWidth(forVariant v: String) -> CGFloat { v == "S" ? 2.2 : 1.8 }

func transform(forVariant v: String, grid: CGFloat) -> CGAffineTransform {
    let m = margins.first { $0.name == v }!
    let scale = 1000 / grid
    let cx = (m.left + m.right) / 2
    return CGAffineTransform(translationX: cx - scale * grid / 2, y: capCenterY - scale * grid / 2)
        .scaledBy(x: scale, y: scale)
}

// MARK: - 输出 d 串

func dString(_ path: CGPath) -> String {
    var out = ""
    func f(_ v: CGFloat) -> String {
        // 两位小数够用：模板单位 1 ≈ 屏幕上 0.02pt @20pt 的 1/50
        let r = (v * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(format: "%.2f", r)
    }
    path.applyWithBlock { elPtr in
        let el = elPtr.pointee
        let pts = el.points
        switch el.type {
        case .moveToPoint:    out += "M\(f(pts[0].x)) \(f(pts[0].y))"
        case .addLineToPoint: out += "L\(f(pts[0].x)) \(f(pts[0].y))"
        case .addQuadCurveToPoint:
            out += "Q\(f(pts[0].x)) \(f(pts[0].y)) \(f(pts[1].x)) \(f(pts[1].y))"
        case .addCurveToPoint:
            out += "C\(f(pts[0].x)) \(f(pts[0].y)) \(f(pts[1].x)) \(f(pts[1].y)) \(f(pts[2].x)) \(f(pts[2].y))"
        case .closeSubpath:   out += "Z"
        @unknown default: fatalError("未知 CGPathElement")
        }
    }
    return out
}

// MARK: - 复核：把一条路径栅格化

/// 返回覆盖面积（画稿网格单位²）与外接框。`stroke` 非 nil = 直接描边，nil = nonZero 填充。
func raster(_ path: CGPath, stroke: (width: CGFloat, dash: [CGFloat]?)?, scale: CGFloat) -> (ink: Double, box: CGSize) {
    let pad = (stroke?.width ?? 0) + 4
    let b = path.boundingBoxOfPath.insetBy(dx: -pad, dy: -pad)
    let w = Int((b.width * scale).rounded(.up)), h = Int((b.height * scale).rounded(.up))
    guard w > 0, h > 0,
          let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return (0, .zero) }
    ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.scaleBy(x: scale, y: scale); ctx.translateBy(x: -b.minX, y: -b.minY)
    ctx.setFillColor(gray: 0, alpha: 1); ctx.setStrokeColor(gray: 0, alpha: 1)
    ctx.addPath(path)
    if let s = stroke {
        ctx.setLineWidth(s.width); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        if let d = s.dash { ctx.setLineDash(phase: 0, lengths: d) }
        ctx.strokePath()
    } else {
        ctx.fillPath()   // nonZero，与 SVG 默认 fill-rule 一致
    }
    guard let data = ctx.data else { return (0, .zero) }
    let buf = data.bindMemory(to: UInt8.self, capacity: ctx.bytesPerRow * h)
    var covered = 0.0
    var minx = w, maxx = -1, miny = h, maxy = -1
    let rowBytes = ctx.bytesPerRow
    for y in 0..<h {
        for x in 0..<w {
            let a = 1.0 - Double(buf[y * rowBytes + x]) / 255.0
            covered += a
            if a > 0.35 { minx = min(minx, x); maxx = max(maxx, x); miny = min(miny, y); maxy = max(maxy, y) }
        }
    }
    let px = 1.0 / Double(scale * scale)
    let box = maxx >= 0 ? CGSize(width: CGFloat(maxx - minx + 1) / scale,
                                 height: CGFloat(maxy - miny + 1) / scale) : .zero
    return (covered * px, box)
}

// MARK: - 生成

let guides = margins.flatMap { m in [
    "  <line id=\"Baseline-\(m.name)\" x1=\"0\" y1=\"\(Int(baseline))\" x2=\"\(Int(canvasW))\" y2=\"\(Int(baseline))\"/>",
    "  <line id=\"Capline-\(m.name)\" x1=\"0\" y1=\"\(Int(capline))\" x2=\"\(Int(canvasW))\" y2=\"\(Int(capline))\"/>",
    "  <line id=\"left-margin-\(m.name)\" x1=\"\(Int(m.left))\" y1=\"400\" x2=\"\(Int(m.left))\" y2=\"1800\"/>",
    "  <line id=\"right-margin-\(m.name)\" x1=\"\(Int(m.right))\" y1=\"400\" x2=\"\(Int(m.right))\" y2=\"1800\"/>",
] }.joined(separator: "\n")

guard CommandLine.arguments.count > 1 else {
    FileHandle.standardError.write("用法：swift gen-category-symbols.swift <.../Assets.xcassets>\n".data(using: .utf8)!)
    exit(2)
}
let assetsDir = URL(fileURLWithPath: CommandLine.arguments[1])

print("枚举 \(glyphs.count) 枚 · 输出 \(assetsDir.path)\n")
print("asset                    档  描边墨量   轮廓墨量   差      外接框(网格单位)")

var failures: [String] = []

for g in glyphs {
    // 画稿坐标系里的原始线稿（三档共用）
    let raw = CGMutablePath()
    for d in g.subpaths {
        var p = PathParser(d)
        raw.addPath(p.parse())
    }

    var groups: [String] = []
    for m in margins {
        let w = strokeWidth(forVariant: m.name)
        let filled = outline(raw, width: w, dash: g.dash)

        // —— 复核：轮廓填充 vs 直接描边，墨量必须逐格吻合 ——
        // 这是本脚本唯一可能悄悄画错的地方：nonZero 填充遇到自相交的描边轮廓
        // 有可能把重叠段抵消成洞。⇒ 不靠肉眼，靠两种画法的墨量对拍。
        let byStroke = raster(raw, stroke: (w, g.dash), scale: 24)
        let byFill   = raster(filled, stroke: nil, scale: 24)
        let delta = abs(byFill.ink - byStroke.ink) / max(byStroke.ink, 0.0001)
        let ok = delta < 0.01
        let mark = ok ? "ok" : String(format: "✗%.2f%%", delta * 100)
        if !ok { failures.append("\(g.asset)/\(m.name) 轮廓与描边差 \(mark)") }
        print(String(format: "%-24@ %@   %7.3f    %7.3f  %-7@ %.2f×%.2f",
                     g.asset as NSString, m.name as NSString,
                     byStroke.ink, byFill.ink, mark as NSString,
                     byFill.box.width, byFill.box.height))

        var t = transform(forVariant: m.name, grid: g.grid)
        let placed = filled.copy(using: &t)!
        groups.append("  <g id=\"Regular-\(m.name)\">\n   <path d=\"\(dString(placed))\"/>\n  </g>")
    }

    let svg = """
    <?xml version="1.0" encoding="UTF-8"?>
    <svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="\(Int(canvasW))" height="\(Int(canvasH))">
     <!-- \(g.label)：画稿网格 \(Int(g.grid))×\(Int(g.grid))，端点与拐角 round。
          线稿已描边转轮廓（模板只填充、不认 stroke）。
          ⚠️ Regular-S/M/L 三组**一样大**，只差笔宽（S 2.2 / M·L 1.8 网格单位）：
             L 组就是 M 组整体右移 950 模板单位，零形变。
             ⇒ .imageScale(.small) 选到 S 组＝大小不变、线变粗，紧凑档就是靠它把线宽补到 2.2
             （CategoryTile.glyphScale(forBaseSide:)，CategorySymbolInkTests 现测钉住）。
          由 scripts/gen-category-symbols.swift 生成，⛔ 别手改（改画稿路径后重跑那支脚本）。 -->
     <g id="Guides">
    \(guides)
     </g>
     <g id="Symbols">
    \(groups.joined(separator: "\n"))
     </g>
    </svg>

    """

    let dir = assetsDir.appendingPathComponent("\(g.asset).symbolset")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try! svg.write(to: dir.appendingPathComponent("\(g.asset).svg"), atomically: true, encoding: .utf8)
    let contents = """
    {
      "info" : {
        "author" : "xcode",
        "version" : 1
      },
      "symbols" : [
        {
          "filename" : "\(g.asset).svg",
          "idiom" : "universal"
        }
      ]
    }

    """
    try! contents.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}

print()
if failures.isEmpty {
    print("✅ \(glyphs.count) 枚全部生成；轮廓填充与直接描边逐枚墨量吻合（<1%）")
} else {
    print("❌ 以下变体的轮廓与描边对不上：")
    failures.forEach { print("   " + $0) }
    exit(1)
}
