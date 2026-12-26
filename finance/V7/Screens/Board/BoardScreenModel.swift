//
//  BoardScreenModel.swift
//  finance · v7 屏幕组 U3 · 09 告示（CH·02 频道根页）的数据面
//
//  把 E4 的整块板 `BulletinEngine.posters(context:)`（现算的今日两张 + 守电力 + 入表的周题 / AI 题）翻成 `STPoster` 的参数；
//  页眉右边的章 = `ItemsEngine.counts` 的章数 + `ItemsEngine.stampBars` 十根小柱（09 屏源码 `stamps('1,318', 8)`）；
//  页眉小字 `BulletinEngine.headerSubtitle`；板底一行 `BulletinEngine.boardNote`（E4 回报：用 09 屏源码那段）。
//  纯读、不写库：视图每次 reload 调 `make`，单测直接调（现在 / 结账日经 `BulletinEngine.Env` 注入，语言显式传）。
//  ⛔ 不调 `BulletinEngine.recomputeProgress`（E4-NOTES ⑤-2：夹具的告示进度是稿图的数，按夹具数据重算会变）。
//

import Foundation
import SwiftData

/// 09 屏的一张海报：`STPoster` 的参数 + 撕掉要用的那一行 id。
struct BoardPosterItem: Identifiable, Hashable {
    /// 入表的题 = 那一行的 id 字符串；现算的三张 = 题库键（E4 `BulletinPoster.id`）。
    var id: String
    /// 入表的题才有；现算的三张（今日两张、守电力）nil —— 撕不掉。
    var taskID: UUID?
    var templateKey: String
    /// hd 行左：今日 / 本周 / 本月（TODAY / WEEK / MONTH）。
    var when: String
    /// hd 行右：DONE / 掌柜出题 / OPEN（`STPoster` 按 done / ai 自己画同一个字；留一份给单测与读屏）。
    var status: String
    var title: String
    /// 说明（「5 / 7 · 补收的也算 · 周日结算」）。
    var sub: String
    /// 进度条 0…100（数量的比例，屏上不印百分比）；nil = 这张没有进度条（「收摊」）。
    var pct: Double?
    /// 底行左：奖励（「奖：灯串亮第 3 段」）。
    var reward: String
    /// 底行右（「11 月 · 2 / 4」）；空 = nil，`STPoster` 就不画右半。
    var prize: String?
    var done: Bool
    var ai: Bool

    var canTear: Bool { taskID != nil }

    init(_ p: BulletinPoster, lang: String) {
        id = p.id
        taskID = p.taskID
        templateKey = p.templateKey
        when = p.whenLabel(lang: lang)
        status = p.statusLabel(lang: lang)
        title = p.title(lang: lang)
        sub = p.detail(lang: lang)
        pct = p.fraction.map { min(max($0, 0), 1) * 100 }
        reward = p.reward(lang: lang)
        let right = p.prize(lang: lang)
        prize = right.isEmpty ? nil : right
        done = p.isDone
        ai = p.isAI
    }
}

/// 09 屏整页要画的东西。
struct BoardScreenModel: Equatable {
    /// 页眉大字「告示」/ Board（UI-SPEC §12.1）。
    var title: String
    /// 页眉小字「本周还剩 N 天 · 周一换新一批」。
    var subtitle: String
    /// 页眉右边的章数（千分位逗号，「1,318」）。
    var stamps: String
    /// 十根小柱亮几根（离下一件里程碑还差多少）。
    var bars: Int
    var posters: [BoardPosterItem]
    /// 板底一行。
    var note: String

    static let empty = BoardScreenModel(title: "", subtitle: "", stamps: "", bars: 0, posters: [], note: "")

    /// 按库现算一份。`env` 给现在 / 结账日（守电力那张按它找本期计划）；`lang` 决定中英。
    static func make(context: ModelContext, env: BulletinEngine.Env = .current,
                     lang: String = AppLanguage.current) -> BoardScreenModel {
        let english = !lang.hasPrefix("zh")
        let counts = ItemsEngine.counts(context: context)
        return BoardScreenModel(
            title: STChannel.board.title(english: english),
            subtitle: BulletinEngine.headerSubtitle(now: env.now, lang: lang),
            stamps: ItemsEngine.grouped(counts.stamps),
            bars: ItemsEngine.stampBars(counts: counts),
            posters: BulletinEngine.posters(context: context, env: env).map { BoardPosterItem($0, lang: lang) },
            note: BulletinEngine.boardNote(lang: lang))
    }

    // MARK: - 撕掉的确认（长按海报 → 「撕掉」→ 这张确认；UI-SPEC §10 第 4 条「删除二次确认」）

    static func tearTitle(_ p: BoardPosterItem, lang: String = AppLanguage.current) -> String {
        // 英文一律直引号（UI-SPEC §12.1）
        L("撕掉「\(p.title)」？", "Tear off \"\(p.title)\"?", lang)
    }

    /// 「不扣章」照 UI-SPEC §3.5；「这周不会再贴回来」= E4 `refreshIfNeeded` 的规则（这一周出过就不补）。
    static func tearMessage(lang: String = AppLanguage.current) -> String {
        L("不扣章；这周不会再贴回来。", "No stamps lost; it won't come back this week.", lang)
    }
}
