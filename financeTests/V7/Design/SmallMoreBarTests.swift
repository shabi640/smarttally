//
//  SmallMoreBarTests.swift
//  下一版 · 小屏 148（设计 DA §3 T4、§4 #8，所有者已点头）：设置页底下那条「往下翻 · 店 · 钱庄 · …」一行写不下（两头被裁）⇒ 在「 · 」处折成两行、居中，
//  10 号字、行高 15，条跟着长高；一行放得下 = 原来那一个 `Text`（行高 1 = 10）一点不动（402 中文）。
//
//  钉住（UIHostingController 按 SwiftUI 量的宽量高，条里的字宽 = 条宽 − 30（左右内边距）− 6（边））：
//  ① 一行放得下（含 0.5 余量）= 10 高；
//  ② 放不下 = 每行 15 高、在「 · 」后断，两行以上；402 英文（字宽 334）、SE 英文（字宽 307）折成两行，再窄（235）三行以上（不缩字、不截）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallMoreBarTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 设置页底条折两行", .v7Serial)
struct SmallMoreBarTests {

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private func text(_ s: String, width: CGFloat) -> CGFloat {
        height(STMoreBarText(text: s).multilineTextAlignment(.center).frame(width: width), width: width)
    }

    private let zh = "往下翻 · 店 · 钱庄 · 规则 · 回执 · 备份 · 引导 · 关于 ›"
    private let en = "Scroll for more · shops · bank · rules · history · guide · about ›"

    @Test func fitsOnOneLineKeepsTheOldLineHeight() {
        let ideal = STMeasure.width(zh, STMoreBarText.oneLine)
        #expect(abs(text(zh, width: ideal + 1) - 10) < 0.01)
    }

    @Test func tooWideFoldsAtTheDotsWithLineHeight15() {
        let ideal = STMeasure.width(zh, STMoreBarText.oneLine)
        let h = text(zh, width: ideal - 20)
        #expect(abs(h - 30) < 0.01)                                         // 两行 × 15
        // 再窄（字宽 235）：三行以上，每行都是 15 的整数倍（不缩字、不截）
        let narrow = text(en, width: 235)
        #expect(narrow >= 45 - 0.01 && narrow.truncatingRemainder(dividingBy: 15) < 0.01)
    }

    @Test func englishFoldsToTwoLinesOnSE() {
        // SE（375）：页左右各 16 + 条内边距 15 + 边 3 ⇒ 字宽 375 − 32 − 36 = 307：两行
        #expect(abs(text(en, width: 307) - 30) < 0.01)
    }

    @Test func englishFoldsToTwoLinesAt402() {
        // 402：页左右各 16 + 条内边距 15 + 边 3 ⇒ 字宽 402 − 32 − 36 = 334
        #expect(abs(text(en, width: 334) - 30) < 0.01)
        // 还没折之前（极宽）一行
        #expect(abs(text(en, width: 900) - 10) < 0.01)
    }
}
