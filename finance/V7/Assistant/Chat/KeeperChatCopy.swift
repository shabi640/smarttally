//
//  KeeperChatCopy.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §4；归属：总控）
//
//  会话流里几张卡**共用**的固定字：页眉、钮、章、掌柜那几句固定的话、卡底。中文照稿图 screens.html，英文照
//  `design/v7-street/mockups/i18n-en-4.js`（UI-SPEC §12.1 的叫法：DRAFT · CONFIRM · LOGGED / EDITED / DELETED / RECEIVED ·
//  Pay / Edit / Cancel / OK · NOT DONE / FAILED / EXPIRED / WAITING）。英文一律直引号。
//  只属于某一张卡的字（确认小票的后果行、草稿卡的 AA 那句、答案卡的小标题…）在各单元自己的文案文件里；这里只放两个以上单元要用的。
//  ⚠️ 走带工具那条路时，掌柜的话是模型写的；下面「掌柜的话」那一组只在掌柜引擎那条路（规则 / 端侧 / 云端抽取）和 App 自己起的话里用。
//

import Foundation

enum KeeperChatCopy {

    // MARK: 页眉

    static func draftHead(_ lang: String) -> String { L("DRAFT · 草稿", "DRAFT", lang) }
    static func notPaidYet(_ lang: String) -> String { L("还没付款", "NOT PAID YET", lang) }
    static func confirmHead(_ lang: String) -> String { L("CONFIRM · 确认小票", "CONFIRM", lang) }
    /// 删除类确认小票页眉右边的橙字。
    static func tagDelete(_ lang: String) -> String { L("删除 · 能撤销", "DELETE · UNDOABLE", lang) }
    /// 撤销不了的（开关、主币种）页眉右边的橙字。
    static func tagIrreversible(_ lang: String) -> String { L("撤销不了", "CAN'T BE UNDONE", lang) }

    // MARK: 钮

    /// 草稿卡的大钮：店里的小票「付款 £32.00」。
    static func pay(_ amount: String, _ lang: String) -> String { L("付款 \(amount)", "Pay \(amount)", lang) }
    /// 钱庄的草稿（借出 / 借入 / 还款 / 进账）「记上 £200」。
    static func log(_ amount: String, _ lang: String) -> String { L("记上 \(amount)", "Log \(amount)", lang) }
    static func pickShopFirst(_ lang: String) -> String { L("先选一家店", "Pick a shop first", lang) }
    static func whichShop(_ lang: String) -> String { L("哪家店？", "Which shop?", lang) }
    static func edit(_ lang: String) -> String { L("改一下", "Edit", lang) }
    static func cancel(_ lang: String) -> String { L("算了", "Cancel", lang) }
    static func ok(_ lang: String) -> String { L("好", "OK", lang) }
    static func okDelete(_ lang: String) -> String { L("好 · 删掉", "OK · delete", lang) }
    static func okMove(_ count: Int, _ lang: String) -> String { L("好 · 搬 \(count) 张", "OK · move \(count)", lang) }
    static func okUndo(_ lang: String) -> String { L("好 · 撤回去", "OK · undo it", lang) }
    static func okClose(_ lang: String) -> String { L("好 · 收摊", "OK · close up", lang) }
    static func okTurnOff(_ lang: String) -> String { L("好 · 关掉", "OK · turn off", lang) }
    /// 草稿卡底下那行小字。
    static func draftNote(_ lang: String) -> String {
        L("还没记上。按「付款」才写；想换店、改时间点「改一下」。",
          "Not logged yet. Nothing is written until you tap Pay; tap Edit to change the shop or time.", lang)
    }

    /// 不是主币种的草稿卡，卡下那行小字多出来的半句（第六轮 R6W5 · RULINGS H5-121 · UI-SPEC §3.25 · 稿图 197 / 199）：
    /// 草稿上没有换币种的口子（H4-95），光让人看出币种不对还不够，得告诉人怎么办。只在不是主币种的草稿上加。
    static func wrongCurrencyNote(_ lang: String) -> String {
        L("币种不对就点「算了」，再说一次、带上币种。", "Wrong currency? Tap Cancel and say it once more with the currency.", lang)
    }

    /// 把那半句接在一句小字后面（草稿卡原来那句、一步几张卡那一句）：中文直接接，英文中间一个空格（稿图 197 的两种写法）。
    static func appendingWrongCurrency(to note: String, _ lang: String) -> String {
        note + (lang.hasPrefix("zh") ? "" : " ") + wrongCurrencyNote(lang)
    }

    /// 一步摆出几张要按的卡时，只印在这一步最后一张底下的那一句（第六轮 R6C · 稿图 200 / 201 · UI-SPEC §3.18 / §3.25）。
    /// 不提哪颗钮、不带张数 ⇒ 按掉一张之后不用改字；每张卡自己那行小字（`draftNote`）这时不印。
    static func stepNote(_ lang: String) -> String {
        L("几张卡各按各的：按了哪张才写哪张，没按的不写。", "Each card is on its own: only the one you press is written.", lang)
    }

    /// 同上；`withCurrency` = 这一步的卡里有别的币种的草稿卡（摆着的、已经了结的都算）⇒ 后面接 `wrongCurrencyNote`（R6W5）。
    static func stepNote(_ lang: String, withCurrency: Bool) -> String {
        let note = stepNote(lang)
        return withCurrency ? appendingWrongCurrency(to: note, lang) : note
    }

    // MARK: 章（回执卡上斜盖的那个小章）

    static func stampLogged(_ lang: String) -> String { L("已 记", "LOGGED", lang) }
    static func stampEdited(_ lang: String) -> String { L("已 改", "EDITED", lang) }
    static func stampDeleted(_ lang: String) -> String { L("已 删", "DELETED", lang) }
    static func stampReceived(_ lang: String) -> String { L("已 收", "RECEIVED", lang) }
    /// 还了别人的钱（稿图 95，N5；英文 PAID，UI-SPEC §12）。
    static func stampRepaid(_ lang: String) -> String { L("已 还", "PAID", lang) }
    static func stampNotDone(_ lang: String) -> String { L("没 办", "NOT DONE", lang) }
    static func stampFailed(_ lang: String) -> String { L("没办成", "FAILED", lang) }
    static func stampExpired(_ lang: String) -> String { L("过 期", "EXPIRED", lang) }
    static func stampWaiting(_ lang: String) -> String { L("等 着", "WAITING", lang) }

    // MARK: 回执卡的小字

    static func youTappedCancel(_ lang: String) -> String { L("你按了「算了」", "you tapped Cancel", lang) }
    static func changedAfterPreview(_ lang: String) -> String { L("小票在预览之后变了 · 没有自动重试", "changed after the preview · no retry", lang) }
    static func satUntouched(minutes: Int, _ lang: String) -> String {
        L("摆了 \(minutes) 分钟没按 · 什么都没改", "sat \(minutes) minutes untouched · nothing changed", lang)
    }
    static func sheetOpenNotInterrupting(_ lang: String) -> String { L("你正开着一张弹层 · 没有打断你", "you have a sheet open · not interrupting", lang) }
    static func alreadyTookYou(_ lang: String) -> String { L("已带你去过 · 点这儿再去一次", "already took you there · tap to go again", lang) }

    // MARK: 掌柜的话（固定的那几句）

    /// 你按了「算了」。不重提、不追问原因。
    static func declined(_ lang: String) -> String { L("好，没动。", "OK, nothing changed.", lang) }
    /// 卡摆了 4 分钟没按。说完就停。
    static func nudge(_ lang: String) -> String { L("摆好了，你看一眼再按。", "It's ready. Have a look, then tap.", lang) }
    /// 你手上有活（开着弹层、进店页填到一半），没带你走。
    static func busy(_ lang: String) -> String {
        L("先把手上这张处理完，我再带你去。", "Finish the one you have open first, then I'll take you.", lang)
    }
    /// 预览过期了。
    static func expired(_ lang: String) -> String {
        L("那张确认小票过期了，要的话再说一遍。", "That one expired. Say it again if you want it.", lang)
    }
    static func thinking(_ lang: String) -> String { L("掌柜在翻账本", "Keeper is checking the books", lang) }

    // MARK: 卡底

    static func expandMore(_ count: Int, _ lang: String) -> String { L("展开 · 还有 \(count) 张", "Expand · \(count) more", lang) }
    static func expandTo(_ count: Int, _ lang: String) -> String { L("展开到 \(count) 张", "Expand to \(count)", lang) }
    static func collapse(keep count: Int, _ lang: String) -> String { L("收起 · 只留 \(count) 行", "Collapse · keep \(count)", lang) }
    static func seeAll(_ count: Int, _ lang: String) -> String { L("看全部 \(count) 张 ›", "See all \(count) ›", lang) }
    static func openStatement(_ lang: String) -> String { L("打开月结单 ›", "Open statement ›", lang) }
    static func openTrend(_ lang: String) -> String { L("打开趋势 ›", "Open trends ›", lang) }
    static func openDay(_ lang: String) -> String { L("打开那天 ›", "Open that day ›", lang) }
    static func readFullNote(_ lang: String) -> String { L("看完整说明 ›", "Read the full note ›", lang) }
}
