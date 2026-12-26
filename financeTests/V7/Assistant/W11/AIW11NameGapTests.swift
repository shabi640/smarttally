//
//  AIW11NameGapTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11 跟进（总控 11-15 第 2 件）：中文句子里名字后面要不要空一格
//
//  一处判据 `AssistantWriteToolsReceiptCopy.zhName`：名字以中日韩文字结尾 ⇒ 不空（「同事还的」「同事欠我」）；
//  以拉丁字母或数字结尾 ⇒ 空一格（「Sam 还的」）。英文句子不变。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11NameGapTests {
    typealias C = AssistantWriteToolsReceiptCopy

    @Test func theGapDependsOnTheLastCharacterOfTheName() {
        #expect(C.zhName("同事") == "同事")
        #expect(C.zhName("W11 阿明") == "W11 阿明")
        #expect(C.zhName("さくら") == "さくら")
        #expect(C.zhName("Sam") == "Sam ")
        #expect(C.zhName("阿明2") == "阿明2 ")
        #expect(C.zhName("José") == "José ")
        #expect(C.zhName("") == "")
    }

    @Test func theSentencesUseIt() {
        let cjk = IOUEngine.RowEffect(iouID: UUID(), who: "同事", direction: .owedToMe, currency: "GBP", original: 24,
                                      leftBefore: 0, leftAfter: 24, settledBefore: true, settledAfter: false)
        let latin = IOUEngine.RowEffect(iouID: UUID(), who: "Sam", direction: .owedToMe, currency: "GBP", original: 24,
                                        leftBefore: 0, leftAfter: 24, settledBefore: true, settledAfter: false)
        #expect(C.iouLine(cjk, "zh-Hans") == "同事欠我 £24.00 · 还剩 £0.00 → £24.00")
        #expect(C.iouLine(latin, "zh-Hans") == "Sam 欠我 £24.00 · 还剩 £0.00 → £24.00")
        #expect(C.iouReopens(cjk, delete: true, "zh-Hans") == "同事那张原来已经还清：删了这一笔就重新挂回「别人欠我」。")
        #expect(C.iouReopens(latin, delete: true, "zh-Hans") == "Sam 那张原来已经还清：删了这一笔就重新挂回「别人欠我」。")
        #expect(C.iouLine(cjk, "en") == "同事 owes me £24.00 · left £0.00 → £24.00")       // 英文照旧
    }
}
