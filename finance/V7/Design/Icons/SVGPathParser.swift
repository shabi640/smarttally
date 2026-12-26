//
//  SVGPathParser.swift
//  v7 设计层 · SVG 路径 / 元素解析
//
//  只服务 icons.js / kit.js 里那套图标：
//    · path 的 d：M m L l H h V v C c S s Q q T t A a Z z（绝对 / 相对；弧线转三次贝塞尔）
//    · circle / rect（含 rx）/ ellipse / line / polyline / text
//    · 元素属性：fill、stroke（none）、stroke-dasharray、opacity、stroke-opacity、stroke-width
//

import SwiftUI
import CoreGraphics

enum SVGPathParser {
    /// 把 d 字符串解析成 Path（坐标系 = SVG 用户坐标，不缩放）。解析不了的部分直接停下，已解析的保留。
    static func path(_ d: String) -> Path {
        var p = Path()
        var s = Scanner(d)
        var cmd: Character = " "
        var cur = CGPoint.zero, start = CGPoint.zero
        var lastCubicCtrl: CGPoint? = nil, lastQuadCtrl: CGPoint? = nil
        while true {
            s.skipSeparators()
            guard let c = s.peek() else { break }
            if c.isLetter {
                cmd = c; s.advance()
            } else if cmd == " " {
                break
            }
            let rel = cmd.isLowercase
            let base = rel ? cur : .zero
            var prevWasCubic = false, prevWasQuad = false
            switch cmd {
            case "M", "m":
                guard let x = s.number(), let y = s.number() else { return p }
                cur = CGPoint(x: base.x + x, y: base.y + y); start = cur
                p.move(to: cur)
                cmd = rel ? "l" : "L"           // 后续成对数字当 lineTo
            case "L", "l":
                guard let x = s.number(), let y = s.number() else { return p }
                cur = CGPoint(x: base.x + x, y: base.y + y); p.addLine(to: cur)
            case "H", "h":
                guard let x = s.number() else { return p }
                cur = CGPoint(x: (rel ? cur.x : 0) + x, y: cur.y); p.addLine(to: cur)
            case "V", "v":
                guard let y = s.number() else { return p }
                cur = CGPoint(x: cur.x, y: (rel ? cur.y : 0) + y); p.addLine(to: cur)
            case "C", "c":
                guard let x1 = s.number(), let y1 = s.number(), let x2 = s.number(), let y2 = s.number(),
                      let x = s.number(), let y = s.number() else { return p }
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1), c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addCurve(to: cur, control1: c1, control2: c2)
                lastCubicCtrl = c2; prevWasCubic = true
            case "S", "s":
                guard let x2 = s.number(), let y2 = s.number(), let x = s.number(), let y = s.number() else { return p }
                let c1: CGPoint
                if let lc = lastCubicCtrl { c1 = CGPoint(x: 2 * cur.x - lc.x, y: 2 * cur.y - lc.y) } else { c1 = cur }
                let c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addCurve(to: cur, control1: c1, control2: c2)
                lastCubicCtrl = c2; prevWasCubic = true
            case "Q", "q":
                guard let x1 = s.number(), let y1 = s.number(), let x = s.number(), let y = s.number() else { return p }
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1)
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addQuadCurve(to: cur, control: c1)
                lastQuadCtrl = c1; prevWasQuad = true
            case "T", "t":
                guard let x = s.number(), let y = s.number() else { return p }
                let c1: CGPoint
                if let lq = lastQuadCtrl { c1 = CGPoint(x: 2 * cur.x - lq.x, y: 2 * cur.y - lq.y) } else { c1 = cur }
                cur = CGPoint(x: base.x + x, y: base.y + y)
                p.addQuadCurve(to: cur, control: c1)
                lastQuadCtrl = c1; prevWasQuad = true
            case "A", "a":
                guard let rx = s.number(), let ry = s.number(), let rot = s.number(),
                      let large = s.flag(), let sweep = s.flag(),
                      let x = s.number(), let y = s.number() else { return p }
                let end = CGPoint(x: base.x + x, y: base.y + y)
                addArc(&p, from: cur, to: end, rx: rx, ry: ry, rotationDeg: rot, largeArc: large, sweep: sweep)
                cur = end
            case "Z", "z":
                p.closeSubpath(); cur = start
                cmd = " "
                s.skipSeparators()
                if let n = s.peek(), !n.isLetter { cmd = "L" }   // 容错：z 后面直接跟数字
            default:
                return p
            }
            if !prevWasCubic { lastCubicCtrl = nil }
            if !prevWasQuad { lastQuadCtrl = nil }
        }
        return p
    }

    /// SVG 端点式椭圆弧 → 中心式 → 每段 ≤ 90° 的三次贝塞尔（W3C SVG 1.1 附录 F.6）。
    static func addArc(_ p: inout Path, from p0: CGPoint, to p1: CGPoint, rx rxIn: CGFloat, ry ryIn: CGFloat,
                       rotationDeg: CGFloat, largeArc: Bool, sweep: Bool) {
        if p0 == p1 { return }
        var rx = abs(rxIn), ry = abs(ryIn)
        if rx == 0 || ry == 0 { p.addLine(to: p1); return }
        let phi = rotationDeg * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx2 = (p0.x - p1.x) / 2, dy2 = (p0.y - p1.y) / 2
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2
        // 半径不够大时放大
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 { let k = lambda.squareRoot(); rx *= k; ry *= k }
        let num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
        let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
        var coef = den == 0 ? 0 : (max(0, num / den)).squareRoot()
        if largeArc == sweep { coef = -coef }
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)
        let cx = cosPhi * cxp - sinPhi * cyp + (p0.x + p1.x) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (p0.y + p1.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot()
            var a = acos(max(-1, min(1, dot / len)))
            if ux * vy - uy * vx < 0 { a = -a }
            return a
        }
        let theta1 = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var dTheta = angle((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
        if !sweep && dTheta > 0 { dTheta -= 2 * .pi }
        if sweep && dTheta < 0 { dTheta += 2 * .pi }
        let segs = max(1, Int((abs(dTheta) / (.pi / 2)).rounded(.up)))
        let delta = dTheta / CGFloat(segs)
        let t = 4.0 / 3.0 * tan(delta / 4)
        var th = theta1
        func pt(_ a: CGFloat) -> CGPoint {
            CGPoint(x: cx + rx * cos(a) * cosPhi - ry * sin(a) * sinPhi,
                    y: cy + rx * cos(a) * sinPhi + ry * sin(a) * cosPhi)
        }
        func deriv(_ a: CGFloat) -> CGPoint {
            CGPoint(x: -rx * sin(a) * cosPhi - ry * cos(a) * sinPhi,
                    y: -rx * sin(a) * sinPhi + ry * cos(a) * cosPhi)
        }
        for i in 0..<segs {
            let a0 = th, a1 = th + delta
            let s0 = pt(a0), e = i == segs - 1 ? p1 : pt(a1)
            let d0 = deriv(a0), d1 = deriv(a1)
            let c1 = CGPoint(x: s0.x + t * d0.x, y: s0.y + t * d0.y)
            let c2 = CGPoint(x: e.x - t * d1.x, y: e.y - t * d1.y)
            p.addCurve(to: e, control1: c1, control2: c2)
            th = a1
        }
    }

    /// 极简扫描器：数字（含 .5、-1.8、1e-3、粘连的 1.5-2 / .5.5）、弧线 flag（单个 0 / 1）。
    struct Scanner {
        let chars: [Character]
        var i = 0
        init(_ s: String) { chars = Array(s) }
        func peek() -> Character? { i < chars.count ? chars[i] : nil }
        mutating func advance() { i += 1 }
        mutating func skipSeparators() {
            while i < chars.count, chars[i] == " " || chars[i] == "," || chars[i] == "\n" || chars[i] == "\t" || chars[i] == "\r" { i += 1 }
        }
        mutating func flag() -> Bool? {
            skipSeparators()
            guard i < chars.count else { return nil }
            if chars[i] == "0" { i += 1; return false }
            if chars[i] == "1" { i += 1; return true }
            return nil
        }
        mutating func number() -> CGFloat? {
            skipSeparators()
            guard i < chars.count else { return nil }
            var j = i
            var str = ""
            if chars[j] == "-" || chars[j] == "+" { str.append(chars[j]); j += 1 }
            var sawDot = false, sawDigit = false
            while j < chars.count {
                let c = chars[j]
                if c.isNumber && c.isASCII { str.append(c); sawDigit = true; j += 1 }
                else if c == "." && !sawDot { sawDot = true; str.append(c); j += 1 }
                else if (c == "e" || c == "E") && sawDigit {
                    // 指数
                    var k = j + 1
                    var e = "e"
                    if k < chars.count, chars[k] == "-" || chars[k] == "+" { e.append(chars[k]); k += 1 }
                    var expDigits = false
                    while k < chars.count, chars[k].isNumber && chars[k].isASCII { e.append(chars[k]); k += 1; expDigits = true }
                    if expDigits { str += e; j = k }
                    break
                } else { break }
            }
            guard sawDigit, let v = Double(str) else { return nil }
            i = j
            return CGFloat(v)
        }
    }
}

// MARK: - SVG 元素

/// 一个图标里的一个元素（解析后，坐标仍是 SVG 用户坐标）。
struct STIconElement {
    enum Kind {
        case shape(Path)
        case text(String, at: CGPoint, size: CGFloat, bold: Bool, anchorMiddle: Bool)
    }
    var kind: Kind
    /// nil = 继承根；true / false = 本元素显式开 / 关
    var fill: Bool?
    var stroke: Bool?
    var dash: [CGFloat]?
    var opacity: CGFloat = 1
    var strokeOpacity: CGFloat = 1
    var strokeWidth: CGFloat?
}

enum SVGMarkup {
    /// 解析 <svg> 的内层标记（只认图标里出现过的几种元素）。
    static func elements(_ inner: String) -> [STIconElement] {
        var out: [STIconElement] = []
        let s = inner as NSString
        let re = try! NSRegularExpression(pattern: #"<(path|circle|rect|ellipse|line|polyline|text)\b([^>]*?)(/>|>(.*?)</\1>)"#, options: [.dotMatchesLineSeparators])
        let attrRe = try! NSRegularExpression(pattern: #"([A-Za-z][A-Za-z0-9\-]*)="([^"]*)""#)
        for m in re.matches(in: inner, range: NSRange(location: 0, length: s.length)) {
            let tag = s.substring(with: m.range(at: 1))
            let attrStr = s.substring(with: m.range(at: 2))
            let content = m.range(at: 4).location != NSNotFound ? s.substring(with: m.range(at: 4)) : ""
            var a: [String: String] = [:]
            let ns = attrStr as NSString
            for am in attrRe.matches(in: attrStr, range: NSRange(location: 0, length: ns.length)) {
                a[ns.substring(with: am.range(at: 1))] = ns.substring(with: am.range(at: 2))
            }
            func num(_ k: String, _ d: CGFloat = 0) -> CGFloat { a[k].flatMap { Double($0) }.map { CGFloat($0) } ?? d }
            var kind: STIconElement.Kind
            switch tag {
            case "path":
                kind = .shape(SVGPathParser.path(a["d"] ?? ""))
            case "circle":
                let cx = num("cx"), cy = num("cy"), r = num("r")
                kind = .shape(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)))
            case "ellipse":
                let cx = num("cx"), cy = num("cy"), rx = num("rx"), ry = num("ry")
                kind = .shape(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: 2 * rx, height: 2 * ry)))
            case "rect":
                let r = CGRect(x: num("x"), y: num("y"), width: num("width"), height: num("height"))
                let rx = a["rx"] != nil ? num("rx") : num("ry")
                let ry = a["ry"] != nil ? num("ry") : rx
                kind = .shape(rx > 0 ? Path(roundedRect: r, cornerSize: CGSize(width: min(rx, r.width / 2), height: min(ry, r.height / 2))) : Path(r))
            case "line":
                var p = Path(); p.move(to: CGPoint(x: num("x1"), y: num("y1"))); p.addLine(to: CGPoint(x: num("x2"), y: num("y2")))
                kind = .shape(p)
            case "polyline":
                var p = Path()
                var sc = SVGPathParser.Scanner(a["points"] ?? "")
                var first = true
                while let x = sc.number(), let y = sc.number() {
                    if first { p.move(to: CGPoint(x: x, y: y)); first = false } else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
                kind = .shape(p)
            default: // text
                kind = .text(content, at: CGPoint(x: num("x"), y: num("y")), size: num("font-size", 12),
                             bold: (a["font-weight"].flatMap { Int($0) } ?? 400) >= 600,
                             anchorMiddle: a["text-anchor"] == "middle")
            }
            var e = STIconElement(kind: kind)
            if let f = a["fill"] { e.fill = f != "none" }
            if let st = a["stroke"] { e.stroke = st != "none" }
            if let da = a["stroke-dasharray"] {
                var sc = SVGPathParser.Scanner(da)
                var arr: [CGFloat] = []
                while let v = sc.number() { arr.append(v) }
                e.dash = arr
            }
            if let o = a["opacity"].flatMap({ Double($0) }) { e.opacity = CGFloat(o) }
            if let o = a["stroke-opacity"].flatMap({ Double($0) }) { e.strokeOpacity = CGFloat(o) }
            if let w = a["stroke-width"].flatMap({ Double($0) }) { e.strokeWidth = CGFloat(w) }
            out.append(e)
        }
        return out
    }
}
