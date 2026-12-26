//
//  AIW12RepaymentRowTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W12 跟进：答案卡下面的还款行照稿图 174（方向标、「还了 £200 · 还剩 £300」）
//
//  先红后绿：只用改之前就有的接口（`KeeperAnswerRows.row`、`STReceiptRowModel.dir`），在没改的代码上编得过、跑得出红。
//  稿图 174（中 / 英，i18n-en-8.js）：
//    11.15 小王〔借入〕〔我欠〕还了 £200 · 还剩 £300 ……… 200.00     / Wang〔BORROWED〕〔I OWE〕repaid £200 · £300 left
//    11.23 Sam〔AA〕〔欠我〕转账收到了 ……………………… +24.00      / Sam〔AA〕〔OWED TO ME〕transfer received
//  （Sam 那行 App 照现有「备注 · 方式」的写法多印「Nando's 晚饭 ·」，总控说不动。）
//  范围：只加在还款那一行（稿图 174 那一类）；84「别人欠我」那张卡的欠条行稿图没有方向标，照旧（94「我欠别人」那张卡本来就有，另一个视图）。
//  稿图数据集：小王借我 £500、11.15 我还了 £200（还剩 £300）；Sam 欠我的 AA £24 11.23 还清了；小李欠我 £200 一分没还。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW12RepaymentRowTests {

    private func row(_ w: AIC1World, _ id: UUID, lang: String = "zh-Hans") throws -> STReceiptRowModel {
        let t = try #require(w.transaction(id))
        return KeeperAnswerRows.row(t, lang: lang, context: w.context)
    }

    /// 我还出去的那一张（11.15 还小王 £200）：方向标「我欠」（黑底），小字「还了 £200 · 还剩 £300」——「还了」是那张欠条一共还了多少、
    /// 「还剩」是逐张的未还额（`IOURow.repaid` / `remaining`，同钱庄页）。改之前：没有方向标、小字只有「还了」。
    @Test func myRepaymentSaysWhatIsLeftLikeMockup174() throws {
        let w = try AIC1World()
        let r = try row(w, MockupFixture.IDs.iouWangRepaid)
        #expect(r.dir == .iOwe, "方向标：\(String(describing: r.dir))")
        #expect(r.s == "还了 £200 · 还剩 £300", "\(r.s ?? "nil")")
        #expect(r.tag == "借入")
    }

    /// 别人还我的那一张（11.23 Sam 还 £24，那张 AA 欠条还清了）：方向标「欠我」（荧光底）；还清了 ⇒ 小字照原来「备注 · 方式」，不加「还剩」。
    @Test func repaymentToMeGetsTheOwedToMeTag() throws {
        let w = try AIC1World()
        let r = try row(w, MockupFixture.IDs.iouSamRepaid)
        #expect(r.dir == .owedToMe, "方向标：\(String(describing: r.dir))")
        #expect(r.s?.contains("还剩") == false, "\(r.s ?? "nil")")
        #expect(r.s?.hasSuffix("转账收到了") == true, "\(r.s ?? "nil")")
    }

    /// 英文稿：Wang〔BORROWED〕〔I OWE〕repaid £200 · £300 left；Sam〔AA〕〔OWED TO ME〕。
    @Test func englishRowsMatchMockup174() throws {
        let w = try AIC1World(lang: "en")
        let wang = try row(w, MockupFixture.IDs.iouWangRepaid, lang: "en")
        #expect(wang.s == "repaid £200 · £300 left", "\(wang.s ?? "nil")")
        #expect(wang.dir == .iOwe)
        #expect(STDebtDirection.iOwe.word("en") == "I OWE" && STDebtDirection.owedToMe.word("en") == "OWED TO ME")
        let sam = try row(w, MockupFixture.IDs.iouSamRepaid, lang: "en")
        #expect(sam.dir == .owedToMe)
    }

    /// 别人还了一部分（同类推，稿图没画）：方向标「欠我」，原来的小字后面接「还剩 £150」。
    @Test func partlyRepaidToMeAddsWhatIsLeft() throws {
        let w = try AIC1World()
        _ = try IOUEngine.settle(MockupFixture.IDs.iouLi, amount: 50, context: w.context, now: w.clock.now)
        let back = try #require(IOUEngine.repayments(moneyIn: true, in: w.clock.now.addingTimeInterval(-60)..<w.clock.now.addingTimeInterval(60),
                                                     context: w.context).first { $0.iouID == MockupFixture.IDs.iouLi })
        let r = try row(w, back.id)
        #expect(r.dir == .owedToMe)
        #expect(r.s?.hasSuffix(" · 还剩 £150") == true, "\(r.s ?? "nil")")
    }

    /// 我把一张欠条还清了：方向标「我欠」，小字照原来的句式（没备注就「还了」），不加「还剩」（稿图没画结清的那种）。
    @Test func aRepaymentThatSettlesKeepsTheOldWording() throws {
        let w = try AIC1World()
        let record = try IOUEngine.addIOU(.iOwe, who: "W12 阿青", amount: 50, context: w.context, now: w.clock.now)
        let iou = try #require(record.entityIDs.first)
        _ = try IOUEngine.settle(iou, amount: 50, context: w.context, now: w.clock.now)
        let paid = try #require(IOUEngine.repayments(moneyIn: false, in: w.clock.now.addingTimeInterval(-60)..<w.clock.now.addingTimeInterval(60),
                                                     context: w.context).first { $0.iouID == iou })
        let r = try row(w, paid.id)
        #expect(r.dir == .iOwe)
        #expect(r.s == "还了", "\(r.s ?? "nil")")
    }

    /// 正常用法照过：84「别人欠我」那张卡的欠条行（稿图没有方向标）照旧 —— 小李〔借出〕说月底还，没有方向标。
    @Test func iouRowsOn84StayAsTheyWere() throws {
        let w = try AIC1World()
        let r = try row(w, MockupFixture.IDs.iouLi)
        #expect(r.dir == nil)
        #expect(r.tag == "借出")
        #expect(r.s == "说月底还", "\(r.s ?? "nil")")
    }
}
