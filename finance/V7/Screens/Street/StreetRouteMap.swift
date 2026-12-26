//
//  StreetRouteMap.swift
//  finance · v7 屏幕组 U1（街区）—— 路线小地图（04 日结单顶上的 mini、26 路线页的大图）
//
//  底图 = E6 `MapSnapshotService.image(for:size:dark:)`（真实地图静态快照 + 滤镜，缓存在 Caches/MapSnapshots）；
//  快照没回来（没网、第一次拍、模拟器慢）之前 `STMapBox` 自己画稿图那张纸底格子 + 河，站和虚线照画 —— 不留白、不转圈。
//  尺寸：快照按 `STMapBox` 的设计尺寸（w × h）拍，和站的投影是同一个区域（DESIGN-NOTES ⑤-3 / E6-NOTES ②）。
//

import SwiftUI
import UIKit

struct StreetRouteMap: View {
    var stops: [STRouteStop]
    var mini: Bool = false
    var w: CGFloat = 338
    var h: CGFloat = 150
    var onTapStop: (Int) -> Void = { _ in }

    @Environment(\.colorScheme) private var scheme
    @State private var snapshot: UIImage?

    private struct Key: Equatable {
        var stops: [STRouteStop]
        var dark: Bool
        var w: CGFloat
        var h: CGFloat
    }

    var body: some View {
        STMapBox(snapshot: snapshot, stops: stops, mini: mini, w: w, h: h, onTapStop: onTapStop)
            .task(id: Key(stops: stops, dark: scheme == .dark, w: w, h: h)) {
                guard !stops.isEmpty else { snapshot = nil; return }
                let image = await MapSnapshotService.image(for: stops, size: CGSize(width: w, height: h), dark: scheme == .dark)
                if !Task.isCancelled { snapshot = image }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: stops.map(\.label).joined(separator: " → ")))
    }
}
