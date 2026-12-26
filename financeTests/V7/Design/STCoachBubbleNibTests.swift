//
//  STCoachBubbleNibTests.swift
//  financeTests · 引导气泡 `STCoachBubble` 加 `nib`（折叠屏第 ③ 轮，稿图 231 / 232：掌柜被请到左格看答案时，右格里的气泡 ② 不带尖角）
//
//  ① 手机上逐字节相同：把**改之前**的 `STCoachBubble`（body / bubble / arrowAlignment / arrow，抄自 `365090fb` 那一版，只改类型名）原样抄进来当 `LegacyCoachBubble`，
//     和改后的组件在默认参数（`nib` 默认 true）下各用 `ImageRenderer`（scale 2）渲一张，逐字节比 PNG（朝下 / 朝上 × 靠左 / 靠右 × 有 / 无编号 × 文档流 / 绝对定位 × 夜街 / 白天 × 中 / 英）；
//     先断言图不是空的，免得两边都是空图也「相同」。
//  ② `nib: false` = 没有尖角：和「把箭头那一层整个去掉」的 `LegacyNoArrowBubble` 逐字节相同，并且和带尖角的那张不同（尖角真的在、真的被去掉）。
//  ③ `OnboardingSayFlowBubble.showsNib(keeperPeek:)`：① 一直带；② 只有掌柜被请到左格时不带。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - Legacy：改之前的 STCoachBubble（原样抄自 365090fb；只把类型名改成 Legacy…）

private struct LegacyCoachBubble: View {
    var text: Text
    var direction: STCoachBubble.Direction = .down
    var right: Bool = false
    var number: Int?
    var flow: Bool = false
    var width: CGFloat?
    /// 只给「去掉箭头」那一版用：改前的组件没有这个口子；Legacy 原样（true）就是改前的 body。
    var drawsArrow: Bool = true

    var body: some View {
        bubble
            .frame(width: width)
            .padding(.trailing, flow ? 6 : 0)
            .stDefaultMargin(top: flow ? 22 : 0)
    }

    private var bubble: some View {
        text
            .stType(.sans(.bold, 13, lh: 1.5))
            .foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 13, leading: 15, bottom: 13, trailing: 15))
            .background(ST.Color.lime)
            .stBorder(3, ST.Color.black)
            .stHardShadow(ST.Color.black, 5)
            .overlay(alignment: arrowAlignment) {
                if drawsArrow {
                    arrow
                        .offset(x: right ? -29 : 29, y: direction == .down ? 7 : -7)
                }
            }
            .overlay(alignment: .topLeading) {
                if let number {
                    Text(verbatim: "\(number)")
                        .stType(.display(17, lh: 1))
                        .foregroundStyle(ST.Color.lime)
                        .fixedSize()
                        .frame(width: 30, height: 30)
                        .background(ST.Color.black)
                        .stBorder(2, ST.Color.lime)
                        .offset(x: -13, y: -13)
                }
            }
    }

    private var arrowAlignment: Alignment {
        switch (direction, right) {
        case (.down, false): return .bottomLeading
        case (.down, true): return .bottomTrailing
        case (.up, false): return .topLeading
        case (.up, true): return .topTrailing
        }
    }

    private var arrow: some View {
        ST.Color.lime
            .frame(width: 17, height: 17)
            .overlay(alignment: .trailing) { ST.Color.black.frame(width: 3) }
            .overlay(alignment: .bottom) { ST.Color.black.frame(height: 3) }
            .rotationEffect(.degrees(direction == .down ? 45 : -135))
            .allowsHitTesting(false)
    }
}

// MARK: - 套件

@MainActor
@Suite("STCoachBubble · nib（手机逐字节不变 / 去尖角 / 引导气泡 ② 何时不带）", .v7Serial)
struct STCoachBubbleNibTests {

    private struct Look {
        let scheme: ColorScheme
        let en: Bool
        let name: String
    }

    private let looks = [Look(scheme: .dark, en: false, name: "夜街中文"), Look(scheme: .light, en: true, name: "白天英文")]

    private func png<V: View>(_ v: V, look: Look) -> Data? {
        // 四周留 28 点空边（尖角伸出框外 7、编号方块伸出框外 13、硬影 5），宽 300。
        let view = v
            .frame(width: 262)
            .padding(28)
            .frame(width: 318)
            .background(ST.Color.page)
            .environment(\.colorScheme, look.scheme)
            .environment(\.stEnglish, look.en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.uiImage?.pngData()
    }

    private func bubbleText(_ look: Look) -> Text {
        let raw = look.en ? "Or tell the Keeper \"Starbucks 4.6\" here: it fills in shop and time." : "或者在这儿跟掌柜说一句「星巴克 4.6」——店和时间它填。"
        let word = look.en ? "tell the Keeper" : "跟掌柜说一句"
        return STRich.text(STRich.runs(raw, bold: [word]), boldFont: STType.sans(.black, 13, lh: 1.5).font)
    }

    private struct Variant {
        let name: String
        let direction: STCoachBubble.Direction
        let right: Bool
        let number: Int?
        let flow: Bool
        let width: CGFloat?
    }

    private let variants: [Variant] = [
        Variant(name: "朝下", direction: .down, right: false, number: nil, flow: false, width: nil),
        Variant(name: "朝上", direction: .up, right: false, number: nil, flow: false, width: nil),
        Variant(name: "朝下靠右", direction: .down, right: true, number: nil, flow: false, width: nil),
        Variant(name: "朝上靠右", direction: .up, right: true, number: nil, flow: false, width: nil),
        Variant(name: "朝下带编号 2", direction: .down, right: false, number: 2, flow: false, width: nil),
        Variant(name: "朝上带编号 1 文档流", direction: .up, right: false, number: 1, flow: true, width: nil),
        Variant(name: "朝下带编号 2 文档流", direction: .down, right: false, number: 2, flow: true, width: nil),
        Variant(name: "绝对定位版钉宽 230", direction: .down, right: false, number: 1, flow: false, width: 230),
    ]

    // MARK: ① 默认参数 = 改前，逐字节

    @Test("默认 nib（true）：和改前的 STCoachBubble 逐字节相同（朝向 × 靠右 × 编号 × 文档流 × 夜街/白天 × 中/英）")
    func defaultMatchesLegacy() {
        var mismatches: [String] = []
        var total = 0
        var smallest = Int.max
        for look in looks {
            ST.languageOverride = look.en
            for v in variants {
                let legacy = LegacyCoachBubble(text: bubbleText(look), direction: v.direction, right: v.right, number: v.number, flow: v.flow, width: v.width)
                let now = STCoachBubble(text: bubbleText(look), direction: v.direction, right: v.right, number: v.number, flow: v.flow, width: v.width)
                guard let a = png(legacy, look: look), let b = png(now, look: look) else {
                    mismatches.append("渲染失败：\(look.name) · \(v.name)")
                    continue
                }
                total += 1
                smallest = min(smallest, a.count, b.count)
                if a != b { mismatches.append("PNG 不逐字节相同：\(look.name) · \(v.name)") }
            }
        }
        ST.languageOverride = nil
        #expect(total == looks.count * variants.count, "该比的图一张没少")
        #expect(smallest > 2000, "图不是空的（PNG 字节数）")
        #expect(mismatches.isEmpty, "\(mismatches)")
    }

    // MARK: ② nib: false = 没有尖角

    @Test("nib: false：和「去掉箭头那一层」逐字节相同，且和带尖角的那张不同")
    func noNibEqualsNoArrow() {
        var mismatches: [String] = []
        for look in looks {
            ST.languageOverride = look.en
            for v in variants {
                let noArrow = LegacyCoachBubble(text: bubbleText(look), direction: v.direction, right: v.right, number: v.number, flow: v.flow, width: v.width,
                                                drawsArrow: false)
                let off = STCoachBubble(text: bubbleText(look), direction: v.direction, right: v.right, number: v.number, flow: v.flow, width: v.width, nib: false)
                let on = STCoachBubble(text: bubbleText(look), direction: v.direction, right: v.right, number: v.number, flow: v.flow, width: v.width, nib: true)
                guard let a = png(noArrow, look: look), let b = png(off, look: look), let c = png(on, look: look) else {
                    mismatches.append("渲染失败：\(look.name) · \(v.name)")
                    continue
                }
                if a != b { mismatches.append("nib: false 和去掉箭头的不相同：\(look.name) · \(v.name)") }
                if b == c { mismatches.append("nib: false 和带尖角的一样（尖角没被去掉）：\(look.name) · \(v.name)") }
            }
        }
        ST.languageOverride = nil
        #expect(mismatches.isEmpty, "\(mismatches)")
    }

    // MARK: ③ 引导里 ② 何时不带

    @Test func secondFlowBubbleDropsItsNibOnlyWhileTheKeeperIsPeeking() {
        #expect(OnboardingSayFlowBubble.shop.showsNib(keeperPeek: false))
        #expect(OnboardingSayFlowBubble.shop.showsNib(keeperPeek: true))            // ① 一直朝上指街
        #expect(OnboardingSayFlowBubble.keeper.showsNib(keeperPeek: false))         // 条在它下面（外屏 / 分屏，稿图 230 / 236）
        #expect(!OnboardingSayFlowBubble.keeper.showsNib(keeperPeek: true))         // 掌柜被请到左格：条不在它下面（稿图 231 / 232）
    }
}
