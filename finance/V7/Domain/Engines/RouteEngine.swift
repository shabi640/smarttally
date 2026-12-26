//
//  RouteEngine.swift
//  finance · v7 引擎（P1-E6：位置与地图）
//
//  今天的路线（26 屏、04 日结单顶上的小地图、14 小票顶上的一站）。契约 §5.6。
//
//  口径：
//  · **站** = 那一天（`Transaction.dayKey`）有坐标、且没贴「线上」的小票，按小票时间（`date`）排；同一刻按记账时刻、再按 id。
//    坐标只来自 Apple Pay 快捷指令（用户决策 13），App 自己不定位。坐标不合法（非有限 / 越界）的不算站。
//  · **站名** = 小票的 `locationName`（快捷指令传来的地名），没有就用商户名。
//    ⚠️ 简报写「label = merchant」；稿图 26 的四站印的是「星巴克 · Soho」「Tesco」「Oxford Circus 站」「星巴克 · Holborn」——
//    第三站的商户是 TfL、印的是地名，夹具也把这几个地名存在 `locationName`（MockupBuilder）。照稿图走（E6-NOTES ③）。
//  · **线上**的另算一组（26 屏「线上 N 张」）：那一天贴了「线上」的小票。
//  · **距离** = 相邻两站的大圆距离（haversine，地球平均半径 6371.0088 km）之和，取 1 位小数；
//    每一站「走了多远」（26 屏按站清单）= 离上一站的距离，第一站 0。夹具 11.24 四站算出来是 3.1 km（单测钉着）。
//  · 引擎只读，不写库。
//

import Foundation
import SwiftData

enum RouteEngine {

    /// 地球平均半径（IUGG 平均半径 R1，km）。
    static let earthRadiusKm = 6371.0088

    // MARK: - 站

    /// 那一天的站（线下、有坐标，按时间排）。`dayKey` 格式 "2026-11-24"；认不出 → 空。
    static func stops(dayKey: String, context: ModelContext) -> [STRouteStop] {
        offlineReceipts(dayKey: dayKey, context: context).map(stop(for:))
    }

    /// 一张小票当一站（调用方保证有坐标；14 屏顶上的单站小地图用它）。没有合法坐标 → nil。
    static func stop(of tx: Transaction) -> STRouteStop? {
        guard hasValidCoordinate(tx), !tx.isOnline else { return nil }
        return stop(for: tx)
    }

    /// 那一天线下有坐标的小票（站的来源，按时间排）。
    static func offlineReceipts(dayKey: String, context: ModelContext) -> [Transaction] {
        receipts(onDay: dayKey, context: context)
            .filter { !$0.isOnline && hasValidCoordinate($0) }
    }

    /// 那一天贴了「线上」的小票（26 屏「线上 N 张」），按时间排。
    static func onlineReceipts(dayKey: String, context: ModelContext) -> [Transaction] {
        receipts(onDay: dayKey, context: context).filter(\.isOnline)
    }

    /// 「线上 N 张」的 N。
    static func onlineCount(dayKey: String, context: ModelContext) -> Int {
        onlineReceipts(dayKey: dayKey, context: context).count
    }

    // MARK: - 距离

    /// 相邻两站大圆距离之和，取 1 位小数（km）。少于两站 = 0。
    static func distanceKm(_ stops: [STRouteStop]) -> Double {
        oneDecimal(rawDistanceKm(stops))
    }

    /// 不取整的总距离（km）。
    static func rawDistanceKm(_ stops: [STRouteStop]) -> Double {
        guard stops.count > 1 else { return 0 }
        var total = 0.0
        for i in 1..<stops.count {
            total += greatCircleKm(lat1: stops[i - 1].lat, lon1: stops[i - 1].lon,
                                   lat2: stops[i].lat, lon2: stops[i].lon)
        }
        return total
    }

    /// 每一站离上一站多远（km，1 位小数）；第一站 0。与 `stops` 一一对应。
    static func legsKm(_ stops: [STRouteStop]) -> [Double] {
        stops.indices.map { i in
            guard i > 0 else { return 0 }
            return oneDecimal(greatCircleKm(lat1: stops[i - 1].lat, lon1: stops[i - 1].lon,
                                            lat2: stops[i].lat, lon2: stops[i].lon))
        }
    }

    /// 两点间大圆距离（haversine，km，不取整）。
    static func greatCircleKm(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let φ1 = lat1 * .pi / 180, φ2 = lat2 * .pi / 180
        let dφ = (lat2 - lat1) * .pi / 180
        let dλ = (lon2 - lon1) * .pi / 180
        let a = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
        return earthRadiusKm * c
    }

    // MARK: - 26 屏黑块要的一整份

    /// 26 屏黑块：几站、几公里、线上几张、出门 / 最后一站的时刻。
    struct Summary: Equatable {
        var dayKey: String
        var stops: [STRouteStop]
        /// 每一站离上一站（km，1 位小数），第一站 0。
        var legsKm: [Double]
        var distanceKm: Double
        var onlineCount: Int
        /// 第一站 / 最后一站的时刻（没有站 = nil）。
        var firstAt: Date?
        var lastAt: Date?
    }

    static func summary(dayKey: String, context: ModelContext) -> Summary {
        let s = stops(dayKey: dayKey, context: context)
        return Summary(dayKey: dayKey, stops: s, legsKm: legsKm(s), distanceKm: distanceKm(s),
                       onlineCount: onlineCount(dayKey: dayKey, context: context),
                       firstAt: s.first?.time, lastAt: s.last?.time)
    }

    // MARK: - 内部

    /// 坐标合法：两格都有、有限、纬度 −90…90、经度 −180…180。
    static func hasValidCoordinate(_ tx: Transaction) -> Bool {
        guard let lat = tx.latitude, let lon = tx.longitude else { return false }
        return isValid(lat: lat, lon: lon)
    }

    static func isValid(lat: Double, lon: Double) -> Bool {
        lat.isFinite && lon.isFinite && (-90...90).contains(lat) && (-180...180).contains(lon)
    }

    /// 那一天的全部小票（按时间排）。
    private static func receipts(onDay dayKey: String, context: ModelContext) -> [Transaction] {
        guard let start = StreetClock.date(fromDayKey: dayKey),
              let end = StreetClock.calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= start && $0.date < end })
        let rows = (try? context.fetch(descriptor)) ?? []
        return rows.sorted(by: chronological)
    }

    private static func stop(for tx: Transaction) -> STRouteStop {
        STRouteStop(receiptID: tx.id, lat: tx.latitude ?? 0, lon: tx.longitude ?? 0,
                    label: label(for: tx), isOnline: tx.isOnline, time: tx.date)
    }

    /// 站名：地名优先，没有就用商户名（见文件头）。
    static func label(for tx: Transaction) -> String {
        if let place = tx.locationName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
            return place
        }
        return tx.merchant
    }

    /// 旧 → 新（同一刻按记账时刻、再按 id，免得列表跳）。
    static func chronological(_ a: Transaction, _ b: Transaction) -> Bool {
        if a.date != b.date { return a.date < b.date }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    static func oneDecimal(_ km: Double) -> Double {
        (km * 10).rounded() / 10
    }
}
