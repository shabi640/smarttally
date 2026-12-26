//
//  D3aRailTests.swift
//  financeTests · iPhone Duo 适配 D3a · 条（契约 §6.2）：`STRailTool` / `STRailToolsKey` / `STShopHead` / `STRailTabs` / `STRailToolColumn`
//
//  ① 工具的顺序与相等：`stRailOrdered`（返回、关闭在最上面，其余稳定排序）、`==` 不比 action、`reduce` 是追加。
//  ② `STShopHead` 发不发方钮：默认环境（手机）发 0 个；套了带 rail 的 `stPane` 发 1 个「关闭」，action 是这一轮新传进去的那个。
//  ③ 手机上逐像素相同：`NewShopPage.head` 手写的那段 HStack 原样抄进来（分叉点 `1b0c89ea` 的样子；主线后来只改了掌柜那句和街名预览，`head`、`STShopSign`、
//     `STSquareButton` 没动），和 `STShopHead` 在默认环境下各渲一张（宽 402 − 32、scale 2，夜街 / 白天 × 中 / 英，语言用 `ST.languageOverride` + `\.stEnglish` 两边一起切），逐字节比 PNG。
//  ④ `STRailTabs` 渲出来的尺寸：中文 48 × 272、英文 48 × 304（kit.css 1199 / 1205 行的 68 / 76 各四格；outline 在框外不算）。
//  ⑤ `STRailToolColumn` 渲出来的尺寸：每颗 44 × 44、间隔 8；id 重复也能画。
//
//  从折叠屏支线 `1.1-wip/duo`（`5612c654`）搬来的 9 条：小屏那一轮先搬了 5 条（①④⑤），店招 `STShopHead` 那 4 条（②③）折叠屏第 ③ 轮补回。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

/// 接「条」那一头收到的工具（`overlayPreferenceValue` 里写进来）。
@MainActor
private final class RailToolBox {
    var tools: [STRailTool] = []
    func capture(_ t: [STRailTool]) { tools = t }
}

@MainActor
private final class Counter {
    var n = 0
}

@MainActor
@Suite("D3a · 条（工具 / 店招 / 四格）", .serialized, .v7Serial)
struct D3aRailTests {

    // MARK: ① 顺序与相等

    private func tool(_ id: String, _ role: STRailTool.Role, icon: String = "more", label: String = "L",
                      action: @escaping () -> Void = {}) -> STRailTool {
        STRailTool(id: id, icon: icon, label: label, role: role, action: action)
    }

    @Test func orderedPutsBackThenCloseThenActionsStably() {
        let list = [tool("a", .action), tool("close", .close), tool("b", .action), tool("back", .back)]
        #expect(list.stRailOrdered.map(\.id) == ["back", "close", "a", "b"])
        // 空、单个、已经有序的
        #expect([STRailTool]().stRailOrdered.isEmpty)
        #expect([tool("x", .action)].stRailOrdered.map(\.id) == ["x"])
        #expect([tool("back", .back), tool("close", .close), tool("a", .action)].stRailOrdered.map(\.id) == ["back", "close", "a"])
        // 同一档里照发来的顺序（稳定）
        let actions = [tool("z", .action), tool("y", .action), tool("x", .action), tool("w", .action)]
        #expect(actions.stRailOrdered.map(\.id) == ["z", "y", "x", "w"])
    }

    @Test func equalityIgnoresAction() {
        let a = tool("close", .close, icon: "x", label: "Close", action: {})
        var fired = 0
        let b = tool("close", .close, icon: "x", label: "Close", action: { fired += 1 })
        #expect(a == b)
        #expect(fired == 0)
        // id / icon / label / role 任何一样不同都不等
        #expect(a != tool("other", .close, icon: "x", label: "Close"))
        #expect(a != tool("close", .close, icon: "more", label: "Close"))
        #expect(a != tool("close", .close, icon: "x", label: "Other"))
        #expect(a != tool("close", .back, icon: "x", label: "Close"))
    }

    @Test func reduceAppends() {
        var value = [tool("a", .action)]
        STRailToolsKey.reduce(value: &value, nextValue: { [tool("b", .back), tool("c", .action)] })
        #expect(value.map(\.id) == ["a", "b", "c"])
        #expect(STRailToolsKey.defaultValue.isEmpty)
    }

    // MARK: ② STShopHead 发不发方钮

    /// 渲一次，把 `overlayPreferenceValue` 收到的工具返回。
    private func emitted<V: View>(from view: V) -> [STRailTool] {
        let box = RailToolBox()
        let host = view
            .frame(width: 370)
            .overlayPreferenceValue(STRailToolsKey.self) { tools in
                let _ = box.capture(tools)
                Color.clear
            }
        let r = ImageRenderer(content: host)
        r.scale = 1
        _ = r.uiImage
        return box.tools
    }

    @Test func shopHeadEmitsNothingOnPhone() {
        let got = emitted(from: STShopHead(closeLabel: "Close", onClose: {}) { Text(verbatim: "sign") })
        #expect(got.isEmpty)
    }

    @Test func shopHeadEmitsCloseOnRail() {
        let counter = Counter()
        let rail = STRailSpec(edge: .trailing, width: 84, toolsTop: 18)
        let got = emitted(from:
            STShopHead(closeLabel: "Close it", onClose: { counter.n += 1 }) { Text(verbatim: "sign") }
                .environment(\.stPane, .duo(kind: .main, topBar: 0, rail: rail, compactHeight: true)))
        #expect(got.count == 1)
        guard let t = got.first else { return }
        #expect(t.id == "close")
        #expect(t.role == .close)
        #expect(t.icon == "x")
        #expect(t.label == "Close it")
        // 发出去的 action 就是这一轮传进来的 onClose
        t.action()
        #expect(counter.n == 1)
    }

    /// 子视图发的在前、`stRailTools` 追加的在后（不覆盖）：外面再套一层页眉发的返回，顺序整理后返回在最上面。
    @Test func shopHeadAppendsAfterChildrenTools() {
        let rail = STRailSpec(edge: .trailing, width: 84, toolsTop: 18)
        let page = STShopHead(closeLabel: "Close", onClose: {}) { Text(verbatim: "sign") }
            .stRailTools([tool("back", .back, icon: "chevL", label: "Back")])
            .environment(\.stPane, .duo(kind: .main, topBar: 0, rail: rail, compactHeight: true))
        let got = emitted(from: page)
        #expect(got.map(\.id) == ["close", "back"])             // 子视图的在前，外层追加在后
        #expect(got.stRailOrdered.map(\.id) == ["back", "close"])
    }

    // MARK: ③ 手机上逐像素相同

    private func sign(_ en: Bool) -> STShopSign {
        STShopSign(icon: "cup", name: en ? "New shop" : "新店", small: ST.t("SHOP · 开新店", "SHOP · NEW", en))
    }

    /// `NewShopPage.head`（finance/V7/Screens/Shop/NewShopPage.swift，分叉点 `1b0c89ea` 的手写样子）逐字抄来，✕ 的 action 空着。
    private func handwritten(_ en: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            sign(en)
            Spacer(minLength: 0)
            STSquareButton(icon: "x", label: en ? "Close" : "不开了") {}
        }
        .padding(.top, 60)
    }

    private func component(_ en: Bool) -> some View {
        STShopHead(closeLabel: en ? "Close" : "不开了", onClose: {}) { sign(en) }
    }

    private func png<V: View>(_ v: V, en: Bool, scheme: ColorScheme) -> (data: Data, pixels: CGSize)? {
        let view = v
            .frame(width: ST.M.mockupWidth - 32)
            .background(ST.Color.page)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.uiImage, let data = img.pngData() else { return nil }
        return (data, CGSize(width: img.size.width * img.scale, height: img.size.height * img.scale))
    }

    @Test func shopHeadMatchesHandwrittenPixelForPixelOnPhone() {
        defer { ST.languageOverride = nil }
        var seen: [String: Data] = [:]
        for en in [false, true] {
            ST.languageOverride = en
            for scheme in [ColorScheme.dark, .light] {
                let name = "\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh")"
                guard let a = png(handwritten(en), en: en, scheme: scheme),
                      let b = png(component(en), en: en, scheme: scheme) else {
                    Issue.record("渲染失败：\(name)")
                    continue
                }
                #expect(a.pixels.width == 740, "宽应是 370 × 2：\(name)")
                #expect(a.pixels.height > 100, "高度不对（像是空图）：\(name)")
                #expect(a.pixels == b.pixels, "尺寸不同：\(name)")
                #expect(a.data == b.data, "手写的和 STShopHead 在手机上的 PNG 不逐字节相同：\(name)")
                seen[name] = a.data
            }
        }
        // 防「四张都是同一张空图」：四组两两不同（主题 / 语言都会改像素）
        #expect(seen.count == 4)
        #expect(Set(seen.values).count == 4, "四组 PNG 不该有相同的：渲出来的可能不是真画面")
    }

    // MARK: ④ / ⑤ 渲出来的尺寸

    private func size<V: View>(of v: V) -> CGSize? {
        let r = ImageRenderer(content: v)
        r.scale = 1
        return r.uiImage?.size
    }

    @Test func railTabsSizeChineseAndEnglish() {
        #expect(STRailTabs.width == 48)
        #expect(STRailTabs.cellHeight(english: false) == 68)
        #expect(STRailTabs.cellHeight(english: true) == 76)
        let zh = size(of: STRailTabs(active: .street).environment(\.stEnglish, false))
        let en = size(of: STRailTabs(active: .ledger, keeperLit: true).environment(\.stEnglish, true))
        #expect(zh == CGSize(width: 48, height: 272))
        #expect(en == CGSize(width: 48, height: 304))
    }

    @Test func railToolColumnSizeAndDuplicateIds() {
        let two = [tool("back", .back, icon: "chevL"), tool("more", .action, icon: "more")]
        #expect(size(of: STRailToolColumn(tools: two)) == CGSize(width: 44, height: 44 * 2 + 8))
        // id 重复也能画（ForEach 用下标）
        let dup = [tool("same", .action), tool("same", .action), tool("same", .action)]
        #expect(size(of: STRailToolColumn(tools: dup)) == CGSize(width: 44, height: 44 * 3 + 8 * 2))
    }
}
