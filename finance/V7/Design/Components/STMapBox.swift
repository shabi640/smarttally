//
//  STMapBox.swift —— kit.js `mapBox({ stops, w = 338, h = 150, mini })`（小票 / 日结单 / 路线页上的小地图）
//
//  稿图：纸底 #F4F3EE、淡格子 #DAD8CF 1px（竖线 x = 22 起每 36、横线 y = 16 起每 30）当街道、
//        一条河 #C9C6BD（宽 7，mini 4；M0 .68h C .3w .55h, .6w .9h, w .74h）、
//        虚线路线 #0C0C0E 2px（dasharray 4 3，只连线下的站）、
//        站 = 16×16 黑方块（mini 12），编号 Space Mono 700 10（mini 8）荧光黄；线上的站方块 #9A9890、编号 #F4F3EE；
//        站名 Noto Sans SC 700 9 #0C0C0E，在方块右边 +12（靠右 70% 以外的、或 side = left 的放左边 −12、右对齐），mini 不写站名。
//        站的坐标按 338 × 150 定义，别的高度按比例压：y' = round(8 + y / 150 × (h − 16))。
//  App：用户拍板地图是加滤镜的**真实地图静态快照**（E6 的 MapSnapshotService）。传了 snapshot 就用它当底图、不画格子和河；
//        路线和站照画。经纬度 → 框内坐标走 STMapProjection（Web Mercator，留边距、等比、居中），
//        E6 出快照时用同一个投影算区域（见 STMapProjection.normalizedRect），站才对得上图。
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 路线上的一站（契约 §5.6；设计层先定义，E6 的 RouteEngine 直接用、别再定义一遍）。
struct STRouteStop: Hashable, Sendable {
    var receiptID: UUID
    var lat: Double
    var lon: Double
    var label: String
    var isOnline: Bool
    var time: Date

    init(receiptID: UUID, lat: Double, lon: Double, label: String, isOnline: Bool, time: Date) {
        self.receiptID = receiptID; self.lat = lat; self.lon = lon; self.label = label; self.isOnline = isOnline; self.time = time
    }
}

/// 稿图式的一站：直接给框内坐标（338 × 150 设计坐标）。
struct STMapPoint: Hashable, Sendable {
    enum Side: Hashable, Sendable { case auto, left, right }
    var x: CGFloat
    var y: CGFloat
    var label: String?
    var side: Side = .auto
    var online: Bool = false

    init(x: CGFloat, y: CGFloat, label: String? = nil, side: Side = .auto, online: Bool = false) {
        self.x = x; self.y = y; self.label = label; self.side = side; self.online = online
    }
}

/// 经纬度 → 框内坐标（Web Mercator，等比，居中，四边留 padding）。
struct STMapProjection {
    var size: CGSize
    var padding: EdgeInsets = EdgeInsets(top: 22, leading: 30, bottom: 22, trailing: 30)
    /// 归一化的墨卡托坐标（0…1，x 向东、y 向南）
    static func mercator(lat: Double, lon: Double) -> CGPoint {
        let x = (lon + 180) / 360
        let s = sin(max(-85.0511, min(85.0511, lat)) * .pi / 180)
        let y = 0.5 - log((1 + s) / (1 - s)) / (4 * .pi)
        return CGPoint(x: x, y: y)
    }

    /// 框住全部站的归一化墨卡托矩形（含 padding、按框的宽高比扩成等比）。
    /// E6：`MKMapRect(x: r.minX * MKMapSize.world.width, y: r.minY * MKMapSize.world.height, width: r.width * …, height: r.height * …)`
    /// 交给 MKMapSnapshotter.Options.mapRect，快照就和这里的站坐标对齐。
    func normalizedRect(_ stops: [(lat: Double, lon: Double)]) -> CGRect {
        let pts = stops.map { Self.mercator(lat: $0.lat, lon: $0.lon) }
        guard let f = pts.first else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        var minX = f.x, maxX = f.x, minY = f.y, maxY = f.y
        for p in pts { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let innerW = max(1, size.width - padding.leading - padding.trailing)
        let innerH = max(1, size.height - padding.top - padding.bottom)
        // 一站或很近：至少 ~300m 的范围（墨卡托单位，约 1 / 2^17）
        let minSpan = 1.0 / 131072
        var spanX = max(maxX - minX, minSpan), spanY = max(maxY - minY, minSpan)
        // 等比：取更大的比例
        let scale = max(spanX / innerW, spanY / innerH)
        spanX = innerW * scale; spanY = innerH * scale
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        return CGRect(x: cx - (spanX / 2 + padding.leading * scale), y: cy - (spanY / 2 + padding.top * scale),
                      width: size.width * scale, height: size.height * scale)
    }

    func points(_ stops: [STRouteStop]) -> [CGPoint] {
        let r = normalizedRect(stops.map { ($0.lat, $0.lon) })
        return stops.map {
            let m = Self.mercator(lat: $0.lat, lon: $0.lon)
            return CGPoint(x: (m.x - r.minX) / r.width * size.width, y: (m.y - r.minY) / r.height * size.height)
        }
    }
}

struct STMapBox: View {
    #if canImport(UIKit)
    typealias Snapshot = UIImage
    #else
    typealias Snapshot = NSImage
    #endif

    var snapshot: Snapshot?
    var points: [STMapPoint]
    var mini: Bool = false
    /// 设计尺寸（viewBox）：默认 338 × 150；画出来按宽铺满、等比缩放（width: 100%; height: auto）
    var w: CGFloat = 338
    var h: CGFloat = 150
    var onTapStop: (Int) -> Void

    /// 契约写法：真实数据（经纬度）。
    init(snapshot: Snapshot?, stops: [STRouteStop], mini: Bool = false, w: CGFloat = 338, h: CGFloat = 150,
         onTapStop: @escaping (Int) -> Void = { _ in }) {
        self.snapshot = snapshot; self.mini = mini; self.w = w; self.h = h; self.onTapStop = onTapStop
        let proj = STMapProjection(size: CGSize(width: w, height: h))
        let pts = proj.points(stops)
        self.points = zip(stops, pts).map { STMapPoint(x: $1.x, y: $1.y, label: $0.label, online: $0.isOnline) }
        self.pointsAreFinal = true
    }

    /// 稿图写法：站的坐标按 338 × 150 给（kit.js STOPS）。
    init(points: [STMapPoint], mini: Bool = false, w: CGFloat = 338, h: CGFloat = 150, snapshot: Snapshot? = nil,
         onTapStop: @escaping (Int) -> Void = { _ in }) {
        self.snapshot = snapshot; self.points = points; self.mini = mini; self.w = w; self.h = h; self.onTapStop = onTapStop
        self.pointsAreFinal = false
    }

    /// true = points 已经是这个 w × h 里的坐标（经纬度算出来的），不再按 150 高压
    private var pointsAreFinal: Bool

    var body: some View {
        Canvas { ctx, size in
            let k = size.width / w
            ctx.scaleBy(x: k, y: k)
            draw(&ctx)
        }
        .aspectRatio(w / h, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background {
            if let snapshot {
                #if canImport(UIKit)
                Image(uiImage: snapshot).resizable().scaledToFill()
                #else
                Image(nsImage: snapshot).resizable().scaledToFill()
                #endif
            }
        }
        .clipped()
        .accessibilityLabel(Text(verbatim: points.compactMap(\.label).joined(separator: ", ")))
    }

    private func sy(_ y: CGFloat) -> CGFloat {
        if pointsAreFinal || h == 150 { return y }
        return (8 + (y / 150) * (h - 16)).rounded()
    }

    private func draw(_ ctx: inout GraphicsContext) {
        if snapshot == nil {
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(ST.Color.hex(0xF4F3EE)))
            var grid = Path()
            var x: CGFloat = 22
            while x < w { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: h)); x += 36 }
            var y: CGFloat = 16
            while y < h { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y)); y += 30 }
            ctx.stroke(grid, with: .color(ST.Color.hex(0xDAD8CF)), lineWidth: 1)
            var river = Path()
            river.move(to: CGPoint(x: 0, y: (h * 0.68).rounded()))
            river.addCurve(to: CGPoint(x: w, y: (h * 0.74).rounded()),
                           control1: CGPoint(x: (w * 0.3).rounded(), y: (h * 0.55).rounded()),
                           control2: CGPoint(x: (w * 0.6).rounded(), y: (h * 0.9).rounded()))
            ctx.stroke(river, with: .color(ST.Color.hex(0xC9C6BD)), lineWidth: mini ? 4 : 7)
        }
        let offline = points.filter { !$0.online }
        if offline.count > 1 {
            var route = Path()
            for (i, p) in offline.enumerated() {
                let pt = CGPoint(x: p.x, y: sy(p.y))
                if i == 0 { route.move(to: pt) } else { route.addLine(to: pt) }
            }
            ctx.stroke(route, with: .color(ST.Color.hex(0x0C0C0E)), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
        }
        let half: CGFloat = mini ? 6 : 8
        let fs: CGFloat = mini ? 8 : 10
        for (i, p) in points.enumerated() {
            let y = sy(p.y)
            ctx.fill(Path(CGRect(x: p.x - half, y: y - half, width: half * 2, height: half * 2)),
                     with: .color(p.online ? ST.Color.hex(0x9A9890) : ST.Color.hex(0x0C0C0E)))
            let num = ctx.resolve(Text(verbatim: "\(i + 1)").font(ST.Font.mono(fs, bold: true))
                .foregroundStyle(p.online ? ST.Color.hex(0xF4F3EE) : ST.Color.lime))
            // SVG text：x 居中、y = 基线（y + 3 / + 4）
            ctx.draw(num, at: CGPoint(x: p.x, y: y + (mini ? 3 : 4)), anchor: UnitPoint(x: 0.5, y: Self.baselineAnchor(.mono(fs, bold: true))))
            if !mini, let label = p.label, !label.isEmpty {
                let left = p.side == .left || (p.side == .auto && p.x > w * 0.7)
                let t = ctx.resolve(Text(verbatim: label).font(ST.Font.sans(9, .bold)).foregroundStyle(ST.Color.hex(0x0C0C0E)))
                ctx.draw(t, at: CGPoint(x: left ? p.x - 12 : p.x + 12, y: y + 4),
                         anchor: UnitPoint(x: left ? 1 : 0, y: Self.baselineAnchor(.sans(.bold, 9))))
            }
        }
    }

    /// 自然行高里基线的位置（ascent / (ascent + descent)）：画 SVG text 用（y = 基线）。
    static func baselineAnchor(_ t: STType) -> CGFloat {
        let f = t.ctFont
        let a = CTFontGetAscent(f), d = CTFontGetDescent(f)
        return a / (a + d)
    }
}
