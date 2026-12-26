//
//  AIN5PhraseGateTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 N5 追加：规则层放手（RULINGS F7-28）
//
//  ① 判据 `KeeperIOUPhrases.needsTools`：该放手的说法（稿图 90 / 93 / 95 的原句、中英）认、现有规则能办的句子不认（逐句钉回归）；
//  ② 会话编排：联网 = 不过掌柜引擎（不发抽取那一跳）、直接走工具循环；没联网 =「这句要联网才答得了」+「让掌柜联网」、端侧一跳都不调；
//  ③ 现有规则句没联网照旧办成（草稿卡）；
//  ④ 90 屏每一句例句（中英）点下去落在哪 —— 没联网走规则 / 端侧替身、联网走脚本化的假上游，逐句断言不是「连不上」「没认出来」那种死路。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIN5PhraseGateTests {

    // MARK: ① 判据

    static let handOver = [
        // 稿图 90 / 93 / 95 的原句
        "AA，小李付的，我欠他 24", "Nando’s 四个人 AA，小李付的，我欠他 24", "小李付的，我欠他 24", "先还小王 100", "欠小李的 24 也还了",
        "小李的也还了", "还清小王 £300", "还清小李 £24",
        "Split, Li paid, I owe 24", "Nando's split four ways, Li paid, I owe him 24", "Pay Wang back 100",
        "Pay back the 24 I owe Li too", "Pay off Wang £300", "Pay off Li £24",
        // 94 那两颗追问贴纸的英文（新稿 i18n-en-7「还清小王 #」；第三轮 S5 改了贴纸、判据跟着认，上面 pay off 的说法照样认）
        "Pay Wang £300 in full", "Pay Li £24 in full",
        // 换个说法
        "那顿饭是小李先垫的，我那份帮我记上", "小王那张先还一部分吧", "还小王 100", "四个人平分，阿明买的单，我欠他 30",
    ]

    static let keepOnRules = [
        "Nando's 96 四个人 AA", "Nando’s 96 四个人 AA，我付的", "借给小李 200", "问小王借了 500", "还了 200", "小李还了",
        "还了小王 200", "还给小王 200", "小李还了我 200", "我欠小王 300", "星巴克 32", "星巴克付了 32", "谁还欠我钱", "我还欠谁钱",
        "还有多少没报", "电力还剩多少", "撤销", "帮我收摊", "这个月咖啡喝了多少",
        "Nando's 96 split four ways", "Nando's 96 split four ways, I paid", "Lent Li 200", "Borrowed 500 from Wang",
        "Li paid me back 200", "paid Wang back 200", "Who owes me", "Who do I owe", "Starbucks 32",
    ]

    @Test(arguments: handOver)
    func handsOver(_ said: String) {
        #expect(KeeperIOUPhrases.needsTools(said), "应放手：\(said)")
    }

    @Test(arguments: keepOnRules)
    func keepsOnRules(_ said: String) {
        #expect(KeeperIOUPhrases.needsTools(said) == false, "应照旧走掌柜引擎：\(said)")
    }

    // MARK: ② 会话编排

    static func toolsText(_ text: String) -> ScriptedAssistantTransport.Step {
        .reply(AssistantCloudResponse(content: [["type": "text", "text": .string(text)]], stopReason: .endTurn,
                                      usage: AssistantUsage(inputTokens: 300, cacheReadTokens: 900, outputTokens: 20)))
    }

    @Test func onlineGoesStraightToTheToolLoop() async throws {
        let w = try F5World(consent: .granted, steps: [Self.toolsText("好。")])
        let turn = await w.say("AA，小李付的，我欠他 24")
        #expect(w.transport.requests.map(\.route) == [.tools])          // 不发抽取那一跳
        #expect(w.device.calls.isEmpty)
        #expect(turn.draftCard == nil)                                  // 规则没摆「问他借了 £24」的借入卡
        #expect(turn.say?.text == "好。")
    }

    @Test func offlineSaysItNeedsTheKeeperOnline() async throws {
        for said in ["AA，小李付的，我欠他 24", "先还小王 100", "Pay Wang back 100", "Pay Wang £300 in full"] {
            let w = try F5World(consent: .declined, deviceReady: true, steps: [])
            let before = w.digest
            let turn = await w.say(said)
            #expect(turn.needsCloudBlock != nil, "\(said)")
            #expect(turn.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"), "\(said)")
            #expect(turn.draftCard == nil, "\(said)")
            #expect(w.device.calls.isEmpty, "端侧一跳都不调：\(said)")
            #expect(w.transport.requests.isEmpty)
            #expect(w.digest == before)
        }
    }

    // MARK: ③ 现有规则句没联网照旧

    @Test func existingRuleSentencesStillDraftOffline() async throws {
        let expected: [(String, ReceiptEntry)] = [("Nando's 96 四个人 AA", .spend), ("借给小李 200", .lent), ("问小王借了 500", .borrowed),
                                                 ("还了 200", .repaid), ("小李还了我 200", .gotBack)]
        for (said, entry) in expected {
            let w = try F5World(consent: .declined, deviceReady: true, steps: [])
            let turn = await w.say(said)
            #expect(turn.needsCloudBlock == nil, "\(said)")
            #expect(turn.draftCard?.draft.entry == entry, "\(said)")
        }
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        #expect(await w.say("Nando's 96 四个人 AA").draftCard?.draft.aa?.people == 4)
    }

    // MARK: ④ 90 屏的例句（中英）点下去落在哪

    /// 一句话落在哪：没联网（规则 + 端侧替身）摆了什么、联网（假上游回一句话）走了哪几跳。
    static func landing(_ said: String, lang: String) async throws -> (offline: [String], online: [AssistantCloudRequest.Route]) {
        let off = try F5World(lang: lang, consent: .declined, deviceReady: true, steps: [])
        let offTurn = await off.say(said)
        // 第四轮 W14（RULINGS H4-104）：联网时不再先发抽取 —— 脚本里原来第一步的抽取回话（教）去掉了，第一发就是工具循环。
        let on = try F5World(lang: lang, consent: .granted, steps: [Self.toolsText("ok")])
        _ = await on.say(said)
        return (offTurn.blockNames + [offTurn.say?.text ?? ""], on.transport.requests.map(\.route))
    }

    @Test(arguments: ["zh-Hans", "en"])
    func everyEmptyStateExampleLandsSomewhere(_ lang: String) async throws {
        let needsCloud = AssistantConsentCopy.needsCloud(lang)
        var report: [String] = []
        for row in KeeperFormat.exampleRows(lang: lang) {
            for said in row.items {
                let r = try await Self.landing(said, lang: lang)
                report.append("[\(lang)] \(row.label) | \(said) | 没联网：\(r.offline.joined(separator: ", ")) | 联网：\(r.online.map { String(describing: $0) }.joined(separator: ","))")
                // 没联网：要么摆出东西 / 一句话，要么照实说要联网 —— 不能什么都没有。
                #expect(!(r.offline.count == 1 && r.offline[0].isEmpty), "没联网时一个字都没回：\(said)")
                // 联网：至少发出一跳（规则直接办成的不发，也算走通）。
                if KeeperIOUPhrases.needsTools(said) {
                    #expect(r.online == [.tools], "放手的句子联网应直接走工具循环：\(said)")
                    // 题 529 A：其中「别人替你付」的那几句没联网答「在钱庄 · 借还记一张欠条…」，不说要联网
                    let expected = KeeperIOUPhrases.paidByOther(said) ? KeeperCopy.paidByOther(lang) : needsCloud
                    #expect(r.offline.contains(expected), "放手的句子没联网应说要联网（别人替你付的答记欠条）：\(said)")
                }
            }
        }
        #expect(report.count == KeeperFormat.exampleRows(lang: lang).flatMap(\.items).count)
    }
}
