//
//  D3bHost.swift
//  financeTests · iPhone Duo 适配 D3b · 真 `UIWindow` 小工具
//
//  把一棵视图装进真 `UIWindow` 量几何、取图、取点色。D3bSheetTests / D3bInputTests / D5PageTests / D5PressSourceTests /
//  D5PrintedShareTests / D6OnbTests / DuoShellHostTests / DuoShellProbeWindowTests 都在用，所以单独放一个文件，哪份套件也不独占。
//  （原先在 D3bSheetTests.swift 里，内容逐字搬过来，一个字没改。）
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

/// 把一棵视图装进真 `UIWindow`（盖在当前场景上），量几何、取图。窗口大小 = `size`，根上忽略安全区、贴左上角。
@MainActor
enum D3bHost {
    static func mount<V: View>(_ root: V, size: CGSize) throws -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let hosted = root
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        let vc = UIHostingController(rootView: hosted)
        vc.view.backgroundColor = .clear
        window.rootViewController = vc
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    static func unmount(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// 每 50 ms 看一次，最多等 `seconds` 秒；到时条件还不成立返回 false。
    static func waitUntil(_ seconds: Double = 2, _ condition: @MainActor () -> Bool) async -> Bool {
        let steps = Int(seconds * 20)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// 取窗口当前画面（默认 scale 1，点 = 像素；要看真机像素就传 `window.traitCollection.displayScale`）。
    static func snapshot(_ window: UIWindow, scale: CGFloat = 1) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        var ok = false
        let image = renderer.image { _ in
            ok = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return ok ? image : nil
    }

    /// 取图上一个点的 RGBA（0–255）。
    static func pixel(_ image: UIImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int, a: Int)? {
        guard let cg = image.cgImage, x >= 0, y >= 0, x < cg.width, y < cg.height else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (Int(px[0]), Int(px[1]), Int(px[2]), Int(px[3]))
    }
}
