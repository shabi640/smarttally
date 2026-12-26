//
//  ItemsScreenModel.swift
//  finance · v7 屏幕组 U3 · 22 街上的东西（目录）的数据面
//
//  全部来自 E4 的 `ItemsEngine`：「挂着的」六格 = `hungSlots`；六节 = `tiles`（32 格的状态 + 那行「怎么得」）按 23 屏的位置分组，
//  节标题 `slotSectionTitle` + 「n / m · `slotDescription`」（22 屏 `sec(g.slot, "${有了} / ${全部} · ${desc}")`）。
//  状态对设计层：挂着 `.hung` → `STItemTile.State.on`（荧光黄边）· 有了 `.have` → `.have`（实线边）· 还没有 `.lock` → `.lock`（虚线边）。
//  纯读、不写库；单测直接调（现在、语言显式传）。
//
//  「能挂到哪」与 `ItemsEngine.hang` 同一条规则（不另起口径）：拥有的 → 挂到它在 23 屏的那个位置；
//  这个月的应季件还没亮满（没拥有）→ 挂在天上（「挂着等亮」那串）；其余挂不了。
//  候选（点「挂着的」一格 → 横排选）= 能挂到这个位置的那几件；不是天上、又挂着东西的位置多一格「不挂」（`ItemsEngine.unhang`）。
//  天上不给「不挂」：取下之后 `hanging` 回到这个月那件（E4），和直接点这个月那件一样。
//

import Foundation
import SwiftData

struct ItemsScreenModel: Equatable {

    /// 「挂着的」一格。
    struct SlotCell: Identifiable, Hashable {
        var slot: StreetSlot
        /// 现在挂的那件；nil = 空着（取下了）。
        var itemID: String?
        var tile: STItemTileModel
        var id: String { slot.rawValue }
    }

    /// 目录里的一格。
    struct Cell: Identifiable, Hashable {
        var itemID: String
        var state: ItemsEngine.Tile.State
        /// 已经拥有（`ownedAt` 非 nil）。
        var owned: Bool
        /// 能挂到哪个位置（规则见文件头）；nil = 挂不了（还没有）。决定它出现在哪一格的候选里。
        var target: StreetSlot?
        var tile: STItemTileModel
        var id: String { itemID }
    }

    /// 一个位置那一节：节标题 + 4 列格子。
    struct Section: Identifiable, Hashable {
        var slot: StreetSlot
        var title: String
        /// 「2 / 6 · 一个月一件应季的，分四周点亮；亮满才进目录」
        var right: String
        var have: Int
        var total: Int
        var cells: [Cell]
        var tiles: [STItemTileModel] { cells.map(\.tile) }
        var id: String { slot.rawValue }
    }

    /// 点开一格之后横排里的一件。
    struct Candidate: Identifiable, Hashable {
        /// nil = 「不挂」（取下这个位置挂的）。
        var itemID: String?
        /// 现在就挂在这个位置。
        var hung: Bool
        var tile: STItemTileModel
        var id: String { itemID ?? "-" }
    }

    var slots: [SlotCell]
    var sections: [Section]
    /// 有了 N / 32（挂着或拥有的，含这个月挂着等亮的那件 —— E4 `collected` 同口径）。
    var have: Int
    var total: Int

    static let empty = ItemsScreenModel(slots: [], sections: [], have: 0, total: 0)

    // MARK: - 现算

    static func make(context: ModelContext, now: Date = StreetClock.now(),
                     lang: String = AppLanguage.current) -> ItemsScreenModel {
        let states = ItemsEngine.states(context: context)
        let tiles = ItemsEngine.tiles(states: states, counts: ItemsEngine.counts(context: context), now: now)
        let current = ItemsEngine.currentSeasonal(now: now)

        let slots = ItemsEngine.hungSlots(context: context, now: now).map { (s: ItemsEngine.HungSlot) -> SlotCell in
            let name = ItemsEngine.slotName(s.slot, lang: lang)
            guard let item = s.item else {
                // 空着：图标借这一组第一件，虚线边，小字「空着」
                let icon = ItemsEngine.items(in: s.slot).first?.iconName ?? "x"
                return SlotCell(slot: s.slot, itemID: nil,
                                tile: STItemTileModel(icon: icon, name: name, state: .lock, how: L("空着", "empty", lang)))
            }
            return SlotCell(slot: s.slot, itemID: item.id,
                            tile: STItemTileModel(icon: item.iconName, name: name, state: .on, how: s.label(lang: lang)))
        }

        let sections = StreetSlot.allCases.map { (slot: StreetSlot) -> Section in
            let cells = tiles.filter { $0.item.slot == slot }.map { (t: ItemsEngine.Tile) -> Cell in
                let owned = states[t.item.id]?.ownedAt != nil
                let target: StreetSlot? = owned ? t.item.slot : (t.item.id == current.id ? .sky : nil)
                return Cell(itemID: t.item.id, state: t.state, owned: owned, target: target,
                            tile: STItemTileModel(icon: t.item.iconName, name: t.item.name(lang: lang),
                                                  state: tileState(t.state), how: t.how(lang: lang)))
            }
            let count = ItemsEngine.sectionCount(slot, tiles: tiles)
            return Section(slot: slot, title: ItemsEngine.slotSectionTitle(slot, lang: lang),
                           right: "\(count.have) / \(count.total) · \(ItemsEngine.slotDescription(slot, lang: lang))",
                           have: count.have, total: count.total, cells: cells)
        }

        return ItemsScreenModel(slots: slots, sections: sections,
                                have: tiles.filter { $0.state != .lock }.count, total: ItemsEngine.catalog.count)
    }

    /// 引擎三态 → 设计层三态。
    static func tileState(_ s: ItemsEngine.Tile.State) -> STItemTile.State {
        switch s {
        case .hung: return .on
        case .have: return .have
        case .lock: return .lock
        }
    }

    // MARK: - 点开一格：候选

    /// 能挂到 `slot` 的那几件（目录顺序），挂着的那件标 `hung`；不是天上、又挂着东西 ⇒ 末尾一格「不挂」。
    func candidates(for slot: StreetSlot, lang: String = AppLanguage.current) -> [Candidate] {
        let hungID = slots.first { $0.slot == slot }?.itemID
        var out: [Candidate] = []
        for cell in sections.flatMap(\.cells) {
            let isHung = cell.itemID == hungID
            guard isHung || cell.target == slot else { continue }
            var tile = cell.tile
            tile.state = isHung ? .on : .have
            out.append(Candidate(itemID: cell.itemID, hung: isHung, tile: tile))
        }
        if slot != .sky, hungID != nil {
            out.append(Candidate(itemID: nil, hung: false,
                                 tile: STItemTileModel(icon: "x", name: L("不挂", "None", lang), state: .lock,
                                                       how: L("空着", "empty", lang))))
        }
        return out
    }

    /// 横排上面那一行小字：「路灯 · 点一件挂上」。
    static func pickerCaption(_ slot: StreetSlot, lang: String = AppLanguage.current) -> String {
        let name = ItemsEngine.slotName(slot, lang: lang)
        return L("\(name) · 点一件挂上", "\(name) · tap one to put up", lang)
    }

    // MARK: - 页上的固定字

    /// 「挂着的」节的右半：「6 个位置 · 点一个换」（位置数来自 `StreetSlot`）。
    static func slotsRight(lang: String = AppLanguage.current) -> String {
        let n = StreetSlot.allCases.count
        return L("\(n) 个位置 · 点一个换", "\(n) spots · tap to swap", lang)
    }

    /// RULES 纸条（22 屏 `pnote` 原句；英文照 i18n-en-2.js，弯引号换直引号）与加粗的那个词。
    static func rules(lang: String = AppLanguage.current) -> (text: String, bold: String) {
        let n = StreetSlot.allCases.count
        return lang.hasPrefix("zh")
            ? ("位置就这 \(n) 个，不会越堆越多。天上每个月一件应季的，告示的周题完成一周亮一段，亮满才进目录；其他的靠章、封、满月攒到数。挣到过的都能换着挂。", "天上")
            : ("Just \(n) spots, so nothing piles up. The sky item changes monthly: finish the weekly task and it lights one segment; fully lit, it joins the catalog. Everything else unlocks with stamps, seals and full months. Anything you've earned can go back up any time.", "sky item")
    }

    /// 返回头左边的字：从设置（16）进来的写「设置」（稿里设置的子页都这么写，27 / 29 / 57 / 72），
    /// 其余写所在频道的名字（01 牌子 / 天上 → 「‹ 街区」，22 屏稿图）。
    static func backLabel(path: [STRoute], channel: STChannel, lang: String = AppLanguage.current) -> String {
        if let i = path.lastIndex(of: .items), i > 0, path[i - 1] == .settings {
            return L("设置", "Settings", lang)
        }
        return channel.title(english: !lang.hasPrefix("zh"))
    }

    /// ⋯ 里的「账本设置」：从设置进来的就退回去（别在栈里绕圈），否则 push 16（UI-SPEC §3.13「22 · ⋯ → 16」）。
    static func settingsGoesBack(path: [STRoute]) -> Bool {
        guard let i = path.lastIndex(of: .items), i > 0 else { return false }
        return path[i - 1] == .settings
    }
}
