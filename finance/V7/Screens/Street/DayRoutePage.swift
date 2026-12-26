//
//  DayRoutePage.swift
//  finance · v7 屏幕组 U1 —— 26 今天的路线（`STRoute.dayRoute(dayKey:)`）
//
//  稿图 26：‹ 街区 ·「今天的路线」· 分享；黑块 ROUTE · 11.24 TUE · 线下 4 站 · 3.1 km · 4 站 · 4 张小票 · 线上 0 张 ·
//  08:12 出门 · 14:03 最后一站 · 坐标只存在手机里 → 大地图（真实快照 + 虚线 + 编号站）→ 按站清单（几点、哪家、走了多远、多少钱）
//  · TOTAL → 一句说明。数字：`RouteEngine.summary`（站、每站腿长、公里、线上张数、出门 / 最后一站）+ 那几张小票。
//  不是今天的日子（14 屏小票地图点进来的）标题写「11.23 的路线」。
//

import SwiftUI
import Combine
import SwiftData
import UIKit

/// 26 屏要印的字（纯数据）。
struct DayRouteModel: Equatable {
    var dayKey: String
    var back: String
    var title: String
    var k: String
    var tag: String
    var big: String
    var side: String
    var capL: String
    var capR: String
    /// 大地图上的站（站名带时刻：「08:12 星巴克 · Soho」）。
    var mapStops: [STRouteStop]
    var head: String
    var rows: [STReceiptRowModel]
    var totalValue: String
    var note: String
    /// 分享出去的一段字。
    var shareText: String

    static func load(dayKey: String, context: ModelContext, lang: String = AppLanguage.current,
                     now: Date = StreetClock.now()) -> DayRouteModel {
        let day = StreetClock.date(fromDayKey: dayKey) ?? StreetClock.startOfDay(now)
        let summary = RouteEngine.summary(dayKey: dayKey, context: context)
        let home = StreetMoney.normalized(StreetSettings.homeCurrency)
        let receipts = PeriodEngine.spendingReceipts(from: day, to: DayCloseEngine.nextDay(after: day), context: context)
        let byID = Dictionary(uniqueKeysWithValues: PeriodEngine.allReceipts(from: day, to: DayCloseEngine.nextDay(after: day),
                                                                              context: context).map { ($0.id, $0) })
        let isToday = dayKey == DayCloseEngine.currentDayKey(at: now)
        let km = String(format: "%.1f", summary.distanceKm)
        let n = summary.stops.count

        var rows: [STReceiptRowModel] = []
        var stopTxs: [Transaction] = []
        for (i, stop) in summary.stops.enumerated() {
            guard let tx = byID[stop.receiptID] else { continue }
            stopTxs.append(tx)
            let shop = ShopNaming.displayName(canonical: tx.category, lang: lang)
            let leg = i < summary.legsKm.count ? summary.legsKm[i] : 0
            var parts = [shop]
            if let note = tx.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty { parts.append(note) }
            let legText = i == 0 ? L("0 km 出发", "start", lang) : "\(String(format: "%.1f", leg)) km"
            parts.append(legText)
            rows.append(STReceiptRowModel(id: tx.id.uuidString, tm: StreetDates.hm(tx.date), n: stop.label,
                                          s: parts.joined(separator: " · "),
                                          amount: StreetMoney.bare(tx.amount, tx.currencyCode),
                                          kind: tx.amount < 0 ? .income : .normal))
        }
        let totalsByCurrency = Dictionary(grouping: stopTxs) { StreetMoney.normalized($0.currencyCode) }
        let order = totalsByCurrency.keys.sorted { a, b in a == home ? true : (b == home ? false : a < b) }
        let total = order.isEmpty ? StreetMoney.whole(0, home)
            : order.map { code in
                StreetMoney.exact(MoneyRounding.displaySum((totalsByCurrency[code] ?? []).map(\.amount), times: 1, to: code), code)
            }.joined(separator: " · ")

        let capL: String
        if let first = summary.firstAt, let last = summary.lastAt {
            capL = L("\(StreetDates.hm(first)) 出门 · \(StreetDates.hm(last)) 最后一站",
                     "Out at \(StreetDates.hm(first)) · last stop \(StreetDates.hm(last))", lang)
        } else {
            capL = L("这天的小票都没带位置", "No receipts with a location that day", lang)
        }
        let mapStops = summary.stops.map { s in
            STRouteStop(receiptID: s.receiptID, lat: s.lat, lon: s.lon, label: "\(StreetDates.hm(s.time)) \(s.label)",
                        isOnline: s.isOnline, time: s.time)
        }
        let title = isToday ? L("今天的路线", "Today's route", lang)
                            : L("\(StreetDates.md(day)) 的路线", "Route · \(StreetDates.dayMonthEN(day))", lang)
        var share = ["\(title) · \(km) km · " + L("\(n) 站", StreetDates.plural(n, "stop"), lang)]
        share += rows.map { "\($0.tm) \($0.n) \($0.amount)" }
        return DayRouteModel(
            dayKey: dayKey,
            back: L("街区", "Street", lang),
            title: title,
            k: "ROUTE · \(StreetDates.mdWeekday(day))",
            tag: L("线下 \(n) 站", "\(n) STOPS", lang),
            big: "\(km) km",
            side: L("\(n) 站 · \(receipts.count) 张小票\n线上 \(summary.onlineCount) 张",
                    "\(StreetDates.plural(n, "stop")) · \(StreetDates.plural(receipts.count, "receipt"))\n\(summary.onlineCount) online", lang),
            capL: capL,
            capR: L("坐标只存在手机里", "Coordinates stay on this phone", lang),      // RULINGS F2-7 / 8、新稿 383eaeea：地点名会发给联网的掌柜，只有坐标不出手机
            mapStops: mapStops,
            head: L("按站 · \(StreetDates.md(day))", "BY STOP · \(StreetDates.md(day))", lang),
            rows: rows,
            totalValue: total,
            note: L("只有线下的小票上图：记的时候顺手存一下位置，坐标只存在手机里，设置里能关。线上的（网购、看片会员这类）标「线上」，不在图上。",
                    "Only in-person receipts are mapped; coordinates stay on this phone (off in Settings). Online ones aren't.",
                    lang),
            shareText: share.joined(separator: "\n"))
    }
}

struct DayRoutePage: View {
    let dayKey: String

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var model: DayRouteModel?

    init(dayKey: String) {
        self.dayKey = dayKey
    }

    var body: some View {
        STPage(full: true) {
            if let m = model {
                STBackHeader(back: m.back, title: m.title, tool: "export",
                             onBack: { router.pop() }, onTool: { StreetShare.present(text: m.shareText) })
                STBlackBlock(k: m.k, big: m.big, side: m.side, capL: STStripPart(m.capL), capR: STStripPart(m.capR)) {
                    STTag(m.tag, style: .lime)
                }
                STMapWrap {
                    StreetRouteMap(stops: m.mapStops, h: 200) { i in
                        if i < m.rows.count, let id = UUID(uuidString: m.rows[i].id) { router.push(.receipt(id)) }
                    }
                }
                STReceipt(head: m.head, headR: "STOPS", rows: m.rows, total: ("TOTAL", m.totalValue),
                          onTapRow: { row in if let id = UUID(uuidString: row.id) { router.push(.receipt(id)) } })
                STNote(m.note)
            }
        }
        .onAppear { model = DayRouteModel.load(dayKey: dayKey, context: context) }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in
            model = DayRouteModel.load(dayKey: dayKey, context: context)
        }
    }
}

/// 系统分享（26 右上的分享钮）。只分享一段字：坐标只存在手机里，图不带出去（用户自己点了分享才出去这几行）。
enum StreetShare {
    /// `source` = 点它的那颗钮在全局坐标里的框（Duo 内屏 popover 指着它；nil = 照旧，见 `STShareSource`）。
    /// 26 屏的分享钮是 `STBackHeader` 的工具钮、Duo 上会搬到条上，页面量不到它的框 ⇒ 页面这一单不传。
    @MainActor
    static func present(text: String, source: CGRect? = nil) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.keyWindow?.rootViewController ?? scene.windows.first?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        STShareSource.apply(source, to: sheet, presenter: top)
        top.present(sheet, animated: true)
    }
}
