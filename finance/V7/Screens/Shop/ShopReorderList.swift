//
//  ShopReorderList.swift
//  finance · v7 U5 店 —— 36 拖着排的那张列表（29 页里就地拖、`STSheet.reorderShops` 弹层里拖，用的是同一张）
//
//  kit.css `.li.lift`（提起的行：荧光黄、黑边、斜 1.2°、黑影）+ `.li.hole`（要放的地方：虚线框，62 高）——都是设计层的
//  `STListRow(lift:)` / `STListHole`。这里只管手势和顺序：
//   · 按住拖手 0.25 秒 ⇒ 那一行从列表里拿出来、画在列表上面跟着手指走；原来的位置上先放虚线框；
//   · 手指挪的时候按「被拖那一行现在的中心」算落点（`ShopReorder.targetIndex`，对的是拖之前每一行的位置），虚线框跟着挪；
//   · 松手 ⇒ `onDrop(新顺序)`（没变就不调）。
//   · 读屏：每一行两个动作「往前挪 / 往后挪」，同样落到 `onDrop`。
//   · `preview`：36 屏的静止样子（实拍）—— 原顺序不动、提起的那一行原地提着、虚线框插在第 N 个。
//

import SwiftUI

/// 拖动用的坐标系名字（行的位置、跟手的那一行都量在这里）。
private let reorderSpace = "u5.shops.reorder"

struct ShopReorderList<Row: View, Footer: View>: View {
    let rows: [ShopsPageModel.Row]
    var preview: (lifted: UUID, hole: Int)?
    @Binding var dragging: UUID?
    let onDrop: ([UUID]) -> Void
    let row: (ShopsPageModel.Row, _ lifted: Bool, _ live: Bool) -> Row
    let footer: Footer

    @Environment(\.stEnglish) private var en
    @State private var dragDY: CGFloat = 0
    @State private var target: Int?
    /// 每一行在列表里的位置（不拖的时候一直在量；开始拖的那一刻抄一份 —— 落点按拖之前的排法算）。
    @State private var frames: [UUID: CGRect] = [:]
    @State private var startFrames: [UUID: CGRect] = [:]

    init(rows: [ShopsPageModel.Row], preview: (lifted: UUID, hole: Int)? = nil, dragging: Binding<UUID?>,
         onDrop: @escaping ([UUID]) -> Void,
         @ViewBuilder row: @escaping (ShopsPageModel.Row, _ lifted: Bool, _ live: Bool) -> Row,
         @ViewBuilder footer: () -> Footer) {
        self.rows = rows; self.preview = preview; self._dragging = dragging; self.onDrop = onDrop
        self.row = row; self.footer = footer()
    }

    private enum Item: Identifiable {
        case row(ShopsPageModel.Row, lifted: Bool)
        case hole
        var id: String {
            switch self {
            case .row(let r, _): return r.id.uuidString
            case .hole: return "hole"
            }
        }
    }

    /// 列表里排什么：平时 = 原顺序；拖动中 = 被拖的那家拿出来、落点放虚线框；静止样子 = 原顺序 + 虚线框 + 原地提着。
    private var items: [Item] {
        if let id = dragging {
            var out = rows.filter { $0.id != id }.map { Item.row($0, lifted: false) }
            out.insert(.hole, at: min(max(target ?? 0, 0), out.count))
            return out
        }
        var out = rows.map { Item.row($0, lifted: $0.id == preview?.lifted) }
        if let p = preview { out.insert(.hole, at: min(max(p.hole, 0), out.count)) }
        return out
    }

    var body: some View {
        STList {
            ForEach(items) { item in
                switch item {
                case .hole:
                    STListHole()
                case .row(let r, let lifted):
                    row(r, lifted, true)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(reorderSpace)) } action: { f in
                            if dragging == nil { frames[r.id] = f }
                        }
                        .overlay(alignment: .trailing) { grip(r.id) }
                        .accessibilityAction(named: Text(verbatim: L("往前挪一家", "Move up"))) { nudge(r.id, by: -1) }
                        .accessibilityAction(named: Text(verbatim: L("往后挪一家", "Move down"))) { nudge(r.id, by: 1) }
                }
            }
            footer
        }
        .coordinateSpace(.named(reorderSpace))
        .overlay(alignment: .topLeading) { follower }
    }

    /// 拖手那一截（行的最右边：14 的内边距 + 拖手宽 8 / 英文 22 + 一点余量）接「按住再拖」。
    private func grip(_ id: UUID) -> some View {
        Color.clear
            .frame(width: en ? 44 : 32)
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.25)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(reorderSpace)))
                    .onChanged { value in
                        guard case .second(true, let drag) = value else { return }
                        if dragging == nil { begin(id) }
                        dragDY = drag?.translation.height ?? 0
                        updateTarget()
                    }
                    .onEnded { value in
                        if case .second(true, _) = value { finish() } else { reset() }
                    })
            .accessibilityHidden(true)
    }

    /// 跟着手指走的那一行（画在列表上面，同一个坐标系）。
    @ViewBuilder private var follower: some View {
        if let id = dragging, let r = rows.first(where: { $0.id == id }), let f = startFrames[id] {
            row(r, true, false)
                .frame(width: f.width)
                .offset(x: f.minX, y: f.minY + dragDY)
                .allowsHitTesting(false)
        }
    }

    // MARK: - 拖

    private func begin(_ id: UUID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        startFrames = frames
        target = index
        dragDY = 0
        dragging = id
        Haptics.tap()
    }

    private func updateTarget() {
        guard let id = dragging, let index = rows.firstIndex(where: { $0.id == id }), let f = startFrames[id] else { return }
        let fs = rows.map { r -> (minY: CGFloat, maxY: CGFloat) in
            let g = startFrames[r.id] ?? .zero
            return (g.minY, g.maxY)
        }
        let t = ShopReorder.targetIndex(frames: fs, dragged: index, centerY: f.midY + dragDY)
        if t != target {
            withAnimation(.easeOut(duration: 0.15)) { target = t }
        }
    }

    private func finish() {
        guard let id = dragging else { reset(); return }
        let ids = rows.map(\.id)
        let original = ids.firstIndex(of: id) ?? 0
        let order = ShopReorder.move(ids, id: id, to: target ?? original)
        reset()
        guard order != ids else { return }
        Haptics.tap()
        onDrop(order)
    }

    private func reset() {
        dragging = nil
        dragDY = 0
        target = nil
        startFrames = [:]
    }

    private func nudge(_ id: UUID, by delta: Int) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        let ids = rows.map(\.id)
        let order = ShopReorder.move(ids, id: id, to: index + delta)
        guard order != ids else { return }
        onDrop(order)
    }
}
