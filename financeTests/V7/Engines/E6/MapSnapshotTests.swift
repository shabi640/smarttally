//
//  MapSnapshotTests.swift
//  financeTests · v7 引擎 E6：地图快照 —— 不联网：只测缓存键、区域与 STMapBox 同一个投影、滤镜不崩（空白图过两种色调）、
//  缓存命中直接读、没有站给 nil。
//

import Testing
import Foundation
import MapKit
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct MapSnapshotTests {

    private func stop(_ lat: Double, _ lon: Double, online: Bool = false) -> STRouteStop {
        STRouteStop(receiptID: UUID(), lat: lat, lon: lon, label: "x", isOnline: online, time: .now)
    }

    @Test func cacheKeyIsStableAndSeparatesWhatMatters() {
        let a = stop(51.5137, -0.1337), b = stop(51.5170, -0.1500)
        let size = CGSize(width: 338, height: 150)
        let key = MapSnapshotService.cacheKey(stops: [a, b], size: size, tone: .paper, scale: 3)
        #expect(key.count == 64)
        #expect(key.allSatisfy { $0.isHexDigit })
        // 同一组站换个顺序 = 同一张图
        #expect(MapSnapshotService.cacheKey(stops: [b, a], size: size, tone: .paper, scale: 3) == key)
        // 尺寸 / 倍数 / 色调 / 坐标任一变了就是另一张
        #expect(MapSnapshotService.cacheKey(stops: [a, b], size: CGSize(width: 338, height: 200), tone: .paper, scale: 3) != key)
        #expect(MapSnapshotService.cacheKey(stops: [a, b], size: size, tone: .paper, scale: 2) != key)
        #expect(MapSnapshotService.cacheKey(stops: [a, b], size: size, tone: .night, scale: 3) != key)
        #expect(MapSnapshotService.cacheKey(stops: [a], size: size, tone: .paper, scale: 3) != key)
        // 默认夜街也出纸底（稿图 26 两种主题同一张纸色图）→ dark 与否同一个键；切到简报的夜街配方就分开
        #expect(MapSnapshotService.tone(dark: true) == .paper)
        #expect(MapSnapshotService.cacheKey(stops: [a, b], size: size, dark: true) == MapSnapshotService.cacheKey(stops: [a, b], size: size, dark: false))
        let saved = MapSnapshotService.nightTone
        MapSnapshotService.nightTone = .night
        defer { MapSnapshotService.nightTone = saved }
        #expect(MapSnapshotService.cacheKey(stops: [a, b], size: size, dark: true) != MapSnapshotService.cacheKey(stops: [a, b], size: size, dark: false))
    }

    @Test func mapRectIsTheSameRectangleSTMapBoxProjects() {
        let stops = [stop(51.5137, -0.1337), stop(51.5170, -0.1500), stop(51.5152, -0.1418), stop(51.51855, -0.1238)]
        let size = CGSize(width: 338, height: 200)
        let rect = MapSnapshotService.mapRect(for: stops, size: size)
        let norm = STMapProjection(size: size).normalizedRect(stops.map { ($0.lat, $0.lon) })
        let world = MKMapSize.world
        #expect(abs(rect.origin.x - norm.minX * world.width) < 1e-6)
        #expect(abs(rect.origin.y - norm.minY * world.height) < 1e-6)
        #expect(abs(rect.size.width - norm.width * world.width) < 1e-6)
        #expect(abs(rect.size.height - norm.height * world.height) < 1e-6)
        // 和框一样的宽高比（STMapBox 按框等比铺开，图不会被裁）
        #expect(abs(rect.size.width / rect.size.height - size.width / size.height) < 1e-9)
        // 每一站都落在矩形里
        for s in stops {
            #expect(rect.contains(MKMapPoint(CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon))))
        }
        // 单站也有面积
        let single = MapSnapshotService.mapRect(for: [stops[0]], size: CGSize(width: 338, height: 64))
        #expect(single.size.width > 0)
        #expect(single.size.height > 0)
    }

    @Test func filtersSurviveABlankImageAndKeepTheSize() throws {
        let blank = E6Test.solidImage(.white, size: CGSize(width: 40, height: 20), scale: 2)
        let paper = try #require(MapSnapshotService.filtered(blank, tone: .paper))
        let night = try #require(MapSnapshotService.filtered(blank, tone: .night))
        for out in [paper, night] {
            #expect(out.size == blank.size)
            #expect(out.scale == blank.scale)
        }
        // 纸底是浅的、夜街配方是深的
        let light = try #require(E6Test.centerLuminance(paper))
        let dark = try #require(E6Test.centerLuminance(night))
        #expect(light > 0.8)
        #expect(dark < 0.45)
        // 全黑的图也不崩
        #expect(MapSnapshotService.filtered(E6Test.solidImage(.black), dark: false) != nil)
    }

    @Test func noStopsNoImage() async {
        #expect(await MapSnapshotService.image(for: [], size: CGSize(width: 338, height: 150), dark: false) == nil)
        #expect(await MapSnapshotService.image(for: [stop(51.5, -0.1)], size: .zero, dark: false) == nil)
        #expect(await MapSnapshotService.image(for: [stop(200, -0.1)], size: CGSize(width: 338, height: 150), dark: false) == nil)
    }

    @Test func cacheHitIsServedWithoutTouchingTheNetwork() async throws {
        let dir = E6Test.tempDirectory("mapcache")
        MapSnapshotService.cacheDirectoryOverride = dir
        defer {
            MapSnapshotService.clearCache()
            MapSnapshotService.cacheDirectoryOverride = nil
            try? FileManager.default.removeItem(at: dir)
        }
        let stops = [stop(51.5137, -0.1337), stop(51.5170, -0.1500)]
        let size = CGSize(width: 338, height: 150)
        let key = MapSnapshotService.cacheKey(stops: stops, size: size, dark: false, scale: 2)
        let url = try #require(MapSnapshotService.cacheURL(forKey: key))
        #expect(url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL)
        let cached = E6Test.solidImage(.gray, size: size, scale: 2)
        try #require(cached.pngData()).write(to: url)
        let image = try #require(await MapSnapshotService.image(for: stops, size: size, dark: false, scale: 2))
        #expect(image.size == size)
        #expect(image.scale == 2)
    }
}
