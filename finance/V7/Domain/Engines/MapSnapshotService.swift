//
//  MapSnapshotService.swift
//  finance · v7 引擎（P1-E6：位置与地图）
//
//  小票 / 日结单 / 今天的路线上那张小地图的**底图**：MapKit 真实地图的静态快照 + CIFilter 滤镜 + 文件缓存（用户决策 13）。
//  站、虚线路线、编号方块由设计层 `STMapBox` 叠在图上 —— 这里只给图。契约 §5.6。
//
//  ## 区域：和 STMapBox 用同一个投影（总控 11-09 补一条 / DESIGN-NOTES ⑤-3）
//  `STMapBox(snapshot:stops:w:h:)` 用 `STMapProjection(size: w × h)` 把经纬度换成框内坐标（Web Mercator、等比、居中、四边留 22 / 30）。
//  底图必须是**同一个矩形**，站才压得住图上的那个路口：`STMapProjection(size:).normalizedRect(stops)` × `MKMapSize.world`
//  = `MKMapSnapshotter.Options.mapRect`。⇒ 调用方传的 `size` 要和交给 `STMapBox` 的 `w × h` 一样（默认 338 × 150；26 屏 h 200；14 屏 h 64），
//  `stops` 也传同一组（`RouteEngine.stops` 出的就是线下有坐标的那些）。
//  ⚠️ 简报写的「框住全部线下站点 + 20% 边距、单站 500 m 跨度」由投影自己的留边与最小跨度代替（设计层定的数，改它要改 STMapBox.swift）；
//     各自算一个区域的话，站会和底图错开。
//
//  ## 滤镜
//  稿图 26 / 14 / 04 的小地图在**夜街和白天都是纸底**（26-route-dark.png 与 26-route-light.png 的地图是同一张浅纸色图），
//  而 `STMapBox` 的站是黑方块、路线是黑虚线、站名是黑字 —— 只压得住浅底。⇒ 默认两种主题都出纸色：
//  · `paper`：快照按浅色界面取（`userInterfaceStyle = .light`）→ 去色（CIPhotoEffectMono）→ 稍微提亮、降对比 → 乘上纸色 #F4F3EE；
//  · `night`（简报原样的夜街配方，留着但默认不用）：按深色界面取 → 去色 → 压暗、略提对比 → 叠一层 #0C0C0E 70%。
//    `nightTone` 改成 `.night` 就切过去（E6-NOTES ③ 写了为什么默认没用它：黑站黑字会沉进黑底）。
//
//  ## 缓存
//  `Caches/MapSnapshots/<sha256>.png`，键 = 版本 + 色调 + 坐标串（去重、排序：同一组站换个顺序是同一张图）+ size + scale。
//  命中直接读（内存里再留一层 NSCache）；同一个键同时被要两次只拍一张。离线（NWPathMonitor 说没网）且没缓存 → nil，⛔ 不缓存空白图，
//  UI 画 kit.js 那种示意图（`STMapBox(snapshot: nil, …)` 自带）。
//
//  整个过程在后台（`Task.detached`），不阻塞主线程。
//

import Foundation
import UIKit
import MapKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CryptoKit
import Network

enum MapSnapshotService {

    /// 滤镜色调。
    enum Tone: String, Sendable {
        /// 纸底（稿图两种主题都是它）。
        case paper
        /// 简报原样的夜街配方：去色压暗 + #0C0C0E 70%。
        case night
    }

    /// 缓存键的版本：滤镜配方改了就加一，旧缓存自然失效。
    static let cacheVersion = "v1"

    /// 夜街用哪种色调（默认纸底，见文件头）。
    nonisolated(unsafe) static var nightTone: Tone = .paper

    /// 测试用：缓存目录换到临时目录（nil = `Caches/MapSnapshots/`）。
    nonisolated(unsafe) static var cacheDirectoryOverride: URL?

    // MARK: - 入口（契约）

    /// 底图。`stops` 与交给 `STMapBox` 的同一组；`size` = `STMapBox` 的 `w × h`（点）。
    /// 没有站 / 尺寸为 0 / 离线且没缓存 / 拍失败 → nil。
    static func image(for stops: [STRouteStop], size: CGSize, dark: Bool) async -> UIImage? {
        await image(for: stops, size: size, dark: dark, scale: 0)
    }

    /// 同上，`scale` 指定像素倍数（0 = 跟屏幕：`UITraitCollection.current.displayScale`，拿不到按 3）。
    static func image(for stops: [STRouteStop], size: CGSize, dark: Bool, scale: CGFloat) async -> UIImage? {
        let usable = stops.filter { RouteEngine.isValid(lat: $0.lat, lon: $0.lon) }
        guard !usable.isEmpty, size.width >= 1, size.height >= 1 else { return nil }
        let tone = tone(dark: dark)
        let pixelScale = scale > 0 ? scale : await screenScale()
        let key = cacheKey(stops: usable, size: size, tone: tone, scale: pixelScale)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        let image = await inFlight.run(key: key) {
            await Task.detached(priority: .utility) {
                await produce(stops: usable, size: size, tone: tone, scale: pixelScale, key: key)
            }.value
        }
        if let image { memory.setObject(image, forKey: key as NSString) }
        return image
    }

    // MARK: - 键与路径

    /// `dark` → 色调（夜街跟 `nightTone`，白天恒纸底）。
    static func tone(dark: Bool) -> Tone { dark ? nightTone : .paper }

    /// 缓存键：sha256(版本 | 色调 | 坐标串 | 宽x高@倍数) 的十六进制。坐标保留 6 位小数、去重后排序。
    static func cacheKey(stops: [STRouteStop], size: CGSize, tone: Tone, scale: CGFloat) -> String {
        let coords = Set(stops.map { String(format: "%.6f,%.6f", $0.lat, $0.lon) }).sorted().joined(separator: ";")
        let raw = "\(cacheVersion)|\(tone.rawValue)|\(coords)|\(String(format: "%.1fx%.1f@%.0f", size.width, size.height, scale))"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 便捷：按 `dark` 算键（单测用）。
    static func cacheKey(stops: [STRouteStop], size: CGSize, dark: Bool, scale: CGFloat = 3) -> String {
        cacheKey(stops: stops, size: size, tone: tone(dark: dark), scale: scale)
    }

    /// 缓存目录（不存在就建）。
    static func cacheDirectory() -> URL? {
        let dir: URL
        if let override = cacheDirectoryOverride {
            dir = override
        } else {
            guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
            dir = caches.appendingPathComponent("MapSnapshots", isDirectory: true)
        }
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func cacheURL(forKey key: String) -> URL? {
        cacheDirectory()?.appendingPathComponent(key + ".png")
    }

    /// 清掉文件缓存与内存缓存（设置里以后要「清缓存」可以调；测试也用）。
    static func clearCache() {
        memory.removeAllObjects()
        if let dir = cacheDirectory() { try? FileManager.default.removeItem(at: dir) }
    }

    // MARK: - 区域（与 STMapBox 同一个投影）

    /// 交给 MKMapSnapshotter 的矩形：`STMapProjection(size:).normalizedRect` × 世界尺寸。
    static func mapRect(for stops: [STRouteStop], size: CGSize) -> MKMapRect {
        let r = STMapProjection(size: size).normalizedRect(stops.map { ($0.lat, $0.lon) })
        let world = MKMapSize.world
        return MKMapRect(x: r.minX * world.width, y: r.minY * world.height,
                         width: r.width * world.width, height: r.height * world.height)
    }

    // MARK: - 滤镜

    /// 给一张图过滤镜（纯函数，单测用一张空白图验「不崩、尺寸不变」）。失败 → nil。
    static func filtered(_ image: UIImage, tone: Tone) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let input = CIImage(cgImage: cg)
        let extent = input.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let mono = CIFilter.photoEffectMono()
        mono.inputImage = input
        guard let gray = mono.outputImage else { return nil }

        let output: CIImage?
        switch tone {
        case .paper:
            // 稍微提亮、降对比：街道细节淡下去，像稿图那层淡格子；再乘纸色（白处变 #F4F3EE，深处留着）。
            let controls = CIFilter.colorControls()
            controls.inputImage = gray
            controls.saturation = 0
            controls.brightness = 0.06
            controls.contrast = 0.85
            let paper = CIImage(color: CIColor(red: 0xF4 / 255.0, green: 0xF3 / 255.0, blue: 0xEE / 255.0))
                .cropped(to: extent)
            let multiply = CIFilter.multiplyCompositing()
            multiply.inputImage = paper
            multiply.backgroundImage = controls.outputImage
            output = multiply.outputImage
        case .night:
            // 简报原样：去色 + 压暗 + 轻微提高对比，叠一层 #0C0C0E 70%。
            let controls = CIFilter.colorControls()
            controls.inputImage = gray
            controls.saturation = 0
            controls.brightness = -0.25
            controls.contrast = 1.15
            let shade = CIImage(color: CIColor(red: 0x0C / 255.0, green: 0x0C / 255.0, blue: 0x0E / 255.0, alpha: 0.7))
                .cropped(to: extent)
            let over = CIFilter.sourceOverCompositing()
            over.inputImage = shade
            over.backgroundImage = controls.outputImage
            output = over.outputImage
        }
        guard let result = output?.cropped(to: extent),
              let rendered = ciContext.createCGImage(result, from: extent) else { return nil }
        return UIImage(cgImage: rendered, scale: image.scale, orientation: image.imageOrientation)
    }

    /// 便捷：按 `dark` 过滤镜。
    static func filtered(_ image: UIImage, dark: Bool) -> UIImage? {
        filtered(image, tone: tone(dark: dark))
    }

    // MARK: - 内部

    /// 在 sRGB（不是线性光）里混色：「#0C0C0E 70%」「乘纸色 #F4F3EE」就是稿图 / CSS 那种算法（白 × 纸色 = 正好 #F4F3EE）。
    private static let ciContext: CIContext = {
        var options: [CIContextOption: Any] = [.cacheIntermediates: false]
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB) { options[.workingColorSpace] = srgb }
        return CIContext(options: options)
    }()
    nonisolated(unsafe) private static let memory = NSCache<NSString, UIImage>()
    private static let inFlight = InFlight()

    /// 读缓存 → 没有就拍一张、过滤镜、写缓存。在后台跑。
    private static func produce(stops: [STRouteStop], size: CGSize, tone: Tone, scale: CGFloat, key: String) async -> UIImage? {
        if let url = cacheURL(forKey: key), let data = try? Data(contentsOf: url),
           let cached = UIImage(data: data, scale: scale) {
            return cached
        }
        guard await networkAvailable() else { return nil }
        guard let raw = await snapshot(stops: stops, size: size, tone: tone, scale: scale),
              let image = filtered(raw, tone: tone) else { return nil }
        if let url = cacheURL(forKey: key), let png = image.pngData() {
            try? png.write(to: url, options: .atomic)
        }
        return image
    }

    /// MKMapSnapshotter：淡化的标准图、不要兴趣点、平面；`mapRect` 与 STMapBox 同一个投影。
    private static func snapshot(stops: [STRouteStop], size: CGSize, tone: Tone, scale: CGFloat) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        options.preferredConfiguration = configuration
        options.mapRect = mapRect(for: stops, size: size)
        options.size = size
        let style: UIUserInterfaceStyle = tone == .night ? .dark : .light
        options.traitCollection = UITraitCollection(mutations: { traits in
            traits.userInterfaceStyle = style
            traits.displayScale = scale
        })
        let snapshotter = MKMapSnapshotter(options: options)
        return await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            snapshotter.start(with: DispatchQueue.global(qos: .utility)) { snapshot, _ in
                continuation.resume(returning: snapshot?.image)
            }
        }
    }

    /// 现在有没有网（NWPathMonitor 第一次回报；1 秒没回报按「有」试一次）。
    private static func networkAvailable() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            let queue = DispatchQueue(label: "personal.finance.MapSnapshotService.path")
            monitor.pathUpdateHandler = { path in
                guard once.fire() else { return }
                monitor.cancel()
                continuation.resume(returning: path.status == .satisfied)
            }
            monitor.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 1) {
                guard once.fire() else { return }
                monitor.cancel()
                continuation.resume(returning: true)
            }
        }
    }

    @MainActor
    private static func screenScale() -> CGFloat {
        let s = UITraitCollection.current.displayScale
        return s > 0 ? s : 3
    }

    /// 只放行一次的闸（续体只能 resume 一次）。
    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func fire() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if fired { return false }
            fired = true
            return true
        }
    }

    /// 同一个键同时被要两次只拍一张。
    private actor InFlight {
        private var tasks: [String: Task<UIImage?, Never>] = [:]
        func run(key: String, _ body: @escaping @Sendable () async -> UIImage?) async -> UIImage? {
            if let running = tasks[key] { return await running.value }
            let task = Task { await body() }
            tasks[key] = task
            let value = await task.value
            tasks[key] = nil
            return value
        }
    }
}
