//
//  LedgerKindDimensionTests.swift
//  financeTests
//
//  **R-M0 共享层的会红读者**（2026-08-18）：改动词三个新 action + 查动词两维 +
//  一条新的域内拒绝 + AI 词表与库那一列之间那处翻译。
//
//  ## 这个文件盯的四件事（每一条都对应一次真的会出错的地方）
//
//  ① **一档对两档**（`LedgerQueryKind.loan` ↔ `loanOut` / `loanRepay`）：
//     翻译只有 `LedgerKindBridge` 一处，漏一半的表现是「老王还欠我多少」少算一半。
//  ② **不认识的档位串谁都不是**：一份来自更新版本的备份带着这一版没有的档位，
//     把它归进 `.plain` 会让一次「标成普通」静默抹掉那个档位。
//  ③ **`kind` / `account` 那两道「用户真的说了吗」的闸**：anyOf 没有「不填」的偏置
//     （P7 实测 26 句里 11 句被凭空填了币种），漏掉闸门的表现是
//     **一个正常问题的答案被静默过滤掉一大半**。
//  ④ **范围咽喉照旧管着三个新 action**：`.setKind` / `.settle` / `.setAccount`
//     的失败方向与 `.recategorize` 完全相同（多改几百笔账），⛔ 不许有一条走后门。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 两个枚举之间那处翻译

struct LedgerKindBridgeTests {

    @Test("一档对两档：loan 同时认借出与回款")
    func loanCoversBothStoredKinds() {
        #expect(LedgerQueryKind.loan.matches(stored: LedgerEntryKind.loanOut.rawValue))
        #expect(LedgerQueryKind.loan.matches(stored: LedgerEntryKind.loanRepay.rawValue))
        // 写侧一律落 `loanOut`（方向由金额符号说了算）。
        #expect(LedgerQueryKind.loan.storedWriteValue == LedgerEntryKind.loanOut.rawValue)
        // 反向：两档都折回同一个 `.loan`。
        #expect(LedgerQueryKind.fromStored(LedgerEntryKind.loanOut.rawValue) == .loan)
        #expect(LedgerQueryKind.fromStored(LedgerEntryKind.loanRepay.rawValue) == .loan)
    }

    @Test("其余三档一一对应，且写侧与读侧同一个串")
    func otherKindsRoundTrip() {
        for (ai, stored) in [(LedgerQueryKind.reimbursable, LedgerEntryKind.reimbursable),
                             (.topUp, .topUp),
                             (.savingsDeposit, .savingsDeposit)] {
            #expect(ai.storedWriteValue == stored.rawValue)
            #expect(ai.matches(stored: stored.rawValue))
            #expect(LedgerQueryKind.fromStored(stored.rawValue) == ai)
            // ⚠️ 别的档不许命中（这一条挡的是「switch 里两支写了同一个 case」）。
            for other in LedgerQueryKind.allCases where other != ai {
                #expect(other.matches(stored: stored.rawValue) == false,
                        "\(other) 不该认领 \(stored.rawValue)")
            }
        }
    }

    @Test("plain 只认空值；⛔ 不认识的档位串既不是 plain 也不是任何一档")
    func unknownKindMatchesNothing() {
        #expect(LedgerQueryKind.plain.matches(stored: nil))
        #expect(LedgerQueryKind.plain.storedWriteValue == nil)
        #expect(LedgerQueryKind.fromStored(nil) == .plain)

        // ⭐ 来自更新版本的备份。失败方向刻意选的：它进不了一次批量筛选，
        //   代价只是「少动一笔」；反过来（归进 plain）就是**静默抹掉**一个真实的值。
        let future = "someFutureKind"
        #expect(LedgerQueryKind.fromStored(future) == nil)
        for kind in LedgerQueryKind.allCases {
            #expect(kind.matches(stored: future) == false,
                    "\(kind) 认领了一个它不认识的档位串")
        }
    }

    @Test("结清状态的判据只有 nil / 非 nil 两种")
    func settleStateIsJustNilOrNot() {
        #expect(LedgerQuerySettleState.outstanding.matches(settledAt: nil))
        #expect(LedgerQuerySettleState.outstanding.matches(settledAt: Date()) == false)
        #expect(LedgerQuerySettleState.settled.matches(settledAt: Date()))
        #expect(LedgerQuerySettleState.settled.matches(settledAt: nil) == false)
    }

    @Test("五档的上屏名字在六种语言下都出得来，且互不相同")
    func labelsRenderEverywhere() {
        for lang in AppLanguage.all {
            var seen = Set<String>()
            for kind in LedgerQueryKind.allCases {
                let text = LedgerKindLabel.text(kind, lang: lang)
                #expect(!text.isEmpty, "\(kind) 在 \(lang) 下没有名字")
                #expect(seen.insert(text).inserted,
                        "\(lang) 下 \(kind) 与别的档同名 —— 选择器里会出现两行一样的字")
            }
        }
    }
}

// MARK: - ② 查动词两维（词表 + 闸门 + 默认档）

struct LedgerQueryKindDimensionTests {

    @Test("档位先验：五档各认得出自己的说法")
    func kindPriorRecognisesEachKind() {
        #expect(LedgerQueryRules.kindPrior("还有多少没报销") == .reimbursable)
        #expect(LedgerQueryRules.kindPrior("老王还欠我多少") == .loan)
        #expect(LedgerQueryRules.kindPrior("今年一共充值了多少") == .topUp)
        #expect(LedgerQueryRules.kindPrior("今年一共存入了多少") == .savingsDeposit)
        #expect(LedgerQueryRules.kindPrior("这几笔不算垫付") == .plain)
        // 英文那一半（⚠️ 目标市场是英国/德国/瑞士，中英不对称已经复发过五次）。
        #expect(LedgerQueryRules.kindPrior("how much have I not claimed back") == .reimbursable)
        #expect(LedgerQueryRules.kindPrior("how much have I lent out") == .loan)
        #expect(LedgerQueryRules.kindPrior("how much did I top up") == .topUp)
    }

    @Test("⭐ 普通问句一个档位都不许被填上（anyOf 没有「不填」的偏置）")
    func plainQuestionsNeverPickUpAKind() {
        // 每一句都**一个字都没提**档位。⚠️ 负例必须多于一句：P7 实测 26 句里
        //   11 句被凭空填了币种、8 句被填了分类 —— 这一维必须有同款负例。
        let neutral = [
            "这个月花了多少",
            "上个月在 Tesco 花了多少",
            "今年一共花了多少",
            "how much did I spend this month",
            "which shop did I spend the most at",
            "餐饮花了多少",
        ]
        for text in neutral {
            #expect(LedgerQueryRules.kindPrior(text) == nil,
                    "「\(text)」被代码先验判出了一个档位")
            // 模型那一格给一个凭空的值时，闸门必须把它丢掉。
            let query = LedgerQueryRules.resolve(
                utterance: text,
                raw: ["kind": LedgerQueryKind.reimbursable.rawValue,
                      "settleState": LedgerQuerySettleState.outstanding.rawValue])
            #expect(query.kind == nil, "「\(text)」被凭空填了一个档位过滤 —— 答案会被静默砍掉一大半")
            #expect(query.settleState == nil, "「\(text)」被凭空填了一个结清状态")
        }
    }

    @Test("⭐ 「还有多少没报」= total × reimbursable × outstanding × 全部时间（零新聚合值）")
    func outstandingClaimsResolveWithoutANewAggregate() {
        let query = LedgerQueryRules.resolve(utterance: "还有多少没报", raw: [:])
        #expect(query.aggregate == .total)
        #expect(query.kind == .reimbursable)
        #expect(query.settleState == .outstanding)
        // ⭐⭐ **代码侧默认档**：`thisPeriod` 排在枚举第一位（顺序即偏置，P2 实测），
        //    ⛔ 别让模型选这一格 —— 一笔三个月前垫的钱今天照样没回来。
        #expect(query.period == .allTime, "档位落定时时段没落到「全部时间」")
    }

    @Test("时段的代码侧默认档：档位落定 ⇒ allTime，⛔ 但用户自己说的时段永远赢")
    func allTimeDefaultYieldsToAnExplicitPeriod() {
        // 用户点名了时段 → 先验赢。
        let scoped = LedgerQueryRules.resolve(utterance: "这个月充值了多少", raw: [:])
        #expect(scoped.kind == .topUp)
        #expect(scoped.period == .thisPeriod)

        let year = LedgerQueryRules.resolve(utterance: "今年一共充值了多少", raw: [:])
        #expect(year.period == .thisYear)
    }

    @Test("结清状态只对报销/借贷两档成立（代码侧再验一次）")
    func settleStateOnlyAppliesToTwoKinds() {
        #expect(LedgerQueryRules.settleStateApplies(to: .reimbursable))
        #expect(LedgerQueryRules.settleStateApplies(to: .loan))
        #expect(LedgerQueryRules.settleStateApplies(to: .topUp) == false)
        #expect(LedgerQueryRules.settleStateApplies(to: .savingsDeposit) == false)
        #expect(LedgerQueryRules.settleStateApplies(to: .plain) == false)
        #expect(LedgerQueryRules.settleStateApplies(to: nil) == false)

        // 「充值还没结清吗」不是一个问题 —— 那一维必须被丢掉。
        let query = LedgerQueryRules.resolve(
            utterance: "今年充值了多少",
            raw: ["settleState": LedgerQuerySettleState.outstanding.rawValue])
        #expect(query.kind == .topUp)
        #expect(query.settleState == nil)
    }

    @Test("⭐ 新的域内拒绝 .cardBalance：点名做不到的是哪一件，且⛔ 不抢预算那一条")
    func cardBalanceRefusalDoesNotStealBudgetQuestions() {
        for text in ["健身卡里还剩多少", "储值卡还剩多少钱",
                     "how much is left on the card", "what's the card balance"] {
            #expect(LedgerQueryRules.refusal(for: text) == .cardBalance,
                    "「\(text)」没落到 cardBalance")
        }
        // ⚠️ 预算那一族一个字都不许被抢走（「还剩多少」两边都有）。
        for text in ["预算还剩多少", "这个月还能花多少", "how much is left in my budget"] {
            #expect(LedgerQueryRules.refusal(for: text) == .budgetRemaining,
                    "「\(text)」被卡余额那一条抢走了 —— 那会把用户指去错误的一页")
        }
    }

    @Test("普通问句永远不许被这两条新拒绝顶回去")
    func normalQuestionsAreNeverRefusedByTheNewMarkers() {
        for text in ["这个月花了多少", "上个月哪家店花得最多", "今年餐饮花了多少",
                     "还有多少没报", "老王还欠我多少",
                     "how much did I spend this month", "how much have I lent out"] {
            let refusal = LedgerQueryRules.refusal(for: text)
            #expect(refusal != .cardBalance, "「\(text)」被卡余额那一条误拒了")
        }
    }

    @Test("三维过滤：档位 / 结清 / 账户各自的判据")
    func rowMatcherHonoursTheThreeNewDimensions() {
        let settled = Date(timeIntervalSince1970: 1_000_000)

        let claims = LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                      kind: .reimbursable, settleState: .outstanding)
        #expect(claims.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                               entryKind: LedgerEntryKind.reimbursable.rawValue,
                               settledAt: nil, accountName: nil))
        #expect(claims.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                               entryKind: LedgerEntryKind.reimbursable.rawValue,
                               settledAt: settled, accountName: nil) == false)
        #expect(claims.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                               entryKind: nil, settledAt: nil, accountName: nil) == false)

        // 账户是**折叠键相等**，⛔ 不是子串：「健身卡」与「健身年卡」是两张卡。
        let gym = LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                   account: "健身卡")
        #expect(gym.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                            accountName: "健身卡"))
        #expect(gym.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                            accountName: " 健身卡 "), "尾空格分裂成了两张卡")
        #expect(gym.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                            accountName: "健身年卡") == false, "子串匹配把两张卡合成了一张")
        #expect(gym.matches(merchant: "M", category: "C", currency: "GBP", amount: 1,
                            accountName: nil) == false)

        // 一维都没有 ⇒ `isUnfiltered`（改动词的范围咽喉读的就是这一格的同族判据）。
        #expect(LedgerRowMatcher(category: nil, currency: nil, merchant: nil).isUnfiltered)
        #expect(LedgerRowMatcher(category: nil, currency: nil, merchant: nil,
                                 kind: .topUp).isUnfiltered == false)
    }

    /// ⭐ R-X（结清 R-M-1）：商户维**按行的档位分岔** —— 借贷行词边界、其余行子串。
    /// 直测 matcher 本体；引擎侧的端到端读者在 `IOUTests`。
    @Test("商户维按行档位分岔：借贷行词边界、普通行子串")
    func merchantDimensionForksOnRowKind() {
        let zhang = LedgerRowMatcher(category: nil, currency: nil, merchant: "张三")

        // 借贷行：同姓不互圈（CJK 无空格 = 无词边界 = 不算前缀词）。
        #expect(zhang.matches(merchant: "张三", category: "C", currency: "GBP", amount: 1,
                              entryKind: LedgerEntryKind.loanOut.rawValue))
        #expect(zhang.matches(merchant: "张三丰", category: "C", currency: "GBP", amount: 1,
                              entryKind: LedgerEntryKind.loanOut.rawValue) == false,
                "同姓互圈：R-M-1 的病灶本体")
        // 借贷行：词边界前缀（两个方向）仍然要圈得到。
        #expect(zhang.matches(merchant: "张三 备注", category: "C", currency: "GBP", amount: 1,
                              entryKind: LedgerEntryKind.loanRepay.rawValue))
        let long = LedgerRowMatcher(category: nil, currency: nil, merchant: "张三 老家")
        #expect(long.matches(merchant: "张三", category: "C", currency: "GBP", amount: 1,
                             entryKind: LedgerEntryKind.loanOut.rawValue),
                "needle 是桶显示名（更长）时，反向词边界兜住桶里的短拼写")

        // 同一根 needle 打普通行：子串照旧 —— 「张三」圈得到「张三丰包子铺」的消费行。
        #expect(zhang.matches(merchant: "张三丰包子铺", category: "C", currency: "GBP", amount: 1,
                              entryKind: nil))
        // 普通行的既有召回一寸不退：Tesco ⊂ TESCO STORES 3421。
        let tesco = LedgerRowMatcher(category: nil, currency: nil, merchant: "Tesco")
        #expect(tesco.matches(merchant: "TESCO STORES 3421", category: "C", currency: "GBP", amount: 1,
                              entryKind: nil))
        // 借贷行的门店号照样被归一化剥掉：Tesco 圈得到借贷行「Tesco Store 3421」（词边界前缀）。
        #expect(tesco.matches(merchant: "Tesco Store 3421", category: "C", currency: "GBP", amount: 1,
                              entryKind: LedgerEntryKind.loanOut.rawValue))
        // 但借贷行的**词内**子串不再命中：「Tes」在借贷行上圈不到 Tesco。
        let tes = LedgerRowMatcher(category: nil, currency: nil, merchant: "Tes")
        #expect(tes.matches(merchant: "Tesco", category: "C", currency: "GBP", amount: 1,
                            entryKind: LedgerEntryKind.loanOut.rawValue) == false)
        #expect(tes.matches(merchant: "Tesco", category: "C", currency: "GBP", amount: 1,
                            entryKind: nil), "普通行照旧子串")
    }
}

// MARK: - ③ 改动词三个新 action

struct LedgerEditKindActionTests {

    @Test("动作先验：三档各认得出自己的说法，⛔ 且不被 recategorize 抢走")
    func actionPriorRecognisesTheThreeNewActions() {
        #expect(LedgerEditRules.actionPrior("把这个月带报销的都标成垫付") == .setKind)
        #expect(LedgerEditRules.actionPrior("这几笔不算垫付了") == .setKind)
        #expect(LedgerEditRules.actionPrior("跟老王的账结清了") == .settle)
        #expect(LedgerEditRules.actionPrior("星巴克那笔报销回来了") == .settle)
        #expect(LedgerEditRules.actionPrior("把健身卡改名成健身年卡") == .setAccount)
        // ⚠️ 老行为一个字不许变。
        #expect(LedgerEditRules.actionPrior("上个月所有 Tesco 改成日用") == .recategorize)
        #expect(LedgerEditRules.actionPrior("删掉所有账") == .delete)
    }

    @Test("⭐ `.setKind` 说不出改成哪一档 ⇒ 一次明确拒绝（⛔ 不给它安一个落点）")
    func setKindWithoutATargetIsRefused() {
        var request = LedgerEditRequest(action: .setKind, merchant: "Tesco")
        #expect(LedgerEditRules.unsupported(request) == .missingTargetKind)
        request.targetKind = .reimbursable
        #expect(LedgerEditRules.unsupported(request) == nil)
    }

    @Test("⭐ `.setAccount`：改成什么 / 清空 二选一，都没有就拒绝")
    func setAccountNeedsALandingOrAnExplicitClear() {
        var request = LedgerEditRequest(action: .setAccount, merchant: "Tesco")
        #expect(LedgerEditRules.unsupported(request) == .missingTargetAccount)
        request.targetAccount = "健身年卡"
        #expect(LedgerEditRules.unsupported(request) == nil)
        request.targetAccount = nil
        request.clearsAccount = true
        #expect(LedgerEditRules.unsupported(request) == nil, "「清空」是一个明确的动作")
    }

    @Test("⭐⭐ 范围咽喉照旧管着三个新 action（说不出改哪些 ⇒ 当场拒绝）")
    func theScopeThroatStillGuardsTheNewActions() {
        // 零筛选维度 + 没说「所有账」⇒ 拒绝。⚠️ 这一条挡的是「把这段时间的账全改了」。
        for request in [LedgerEditRequest(action: .setKind, targetKind: .reimbursable),
                        LedgerEditRequest(action: .settle),
                        LedgerEditRequest(action: .setAccount, targetAccount: "健身年卡")] {
            #expect(LedgerEditRules.unsupported(request) == .needsNarrowerScope,
                    "\(request.action) 绕过了范围咽喉")
        }
        // ⭐⭐ **目标值不算范围**：说「把账都标成垫付」不等于说清楚了改哪些。
        let targetOnly = LedgerEditRequest(action: .setKind, targetKind: .reimbursable)
        #expect(targetOnly.hasScope == false)
        // 而筛选档位算范围（「把那些垫付都结清」）。
        let filtered = LedgerEditRequest(action: .settle, kind: .reimbursable)
        #expect(filtered.hasScope)
        #expect(LedgerEditRules.unsupported(filtered) == nil)
    }

    @Test("「改金额」照旧落 fieldEdit —— 三个新 action 没有把那条口子放开")
    func fieldEditIsStillRefused() {
        // 2026-10-31 v30：「时段 + 金额 + 改成」在同一小句里 = 改旧账的金额（assistant-2 `b0677606` `amountAmendmentInPeriod`，
        //   读者 `AssistantRouterTests.periodAmountAmendmentIsEdit`）⇒ 这一句当场落 fieldEdit（比原来靠目标分类落空被拒更准）。
        #expect(LedgerEditRules.refusal(for: "把上个月的账都改成 50") == .fieldEdit,
                "时段 + 金额 + 改成：改金额要逐笔改")
        for text in ["把那笔金额改成 68", "改商户名", "改日期", "改币种", "改备注"] {
            #expect(LedgerEditRules.refusal(for: text) == .fieldEdit,
                    "「\(text)」不再被 fieldEdit 拦下了 —— 那条边界被放开了")
        }
        // ⚠️ 而三个新 action 的门面句**一句都不许**被 fieldEdit 顶回去。
        for text in ["把这个月带报销的都标成垫付", "跟老王的账结清了",
                     "把健身卡改名成健身年卡", "这几笔不属于这张卡"] {
            #expect(LedgerEditRules.refusal(for: text) == nil,
                    "「\(text)」被 fieldEdit 误拒了")
        }
    }

    @Test("⭐ kind 那一格身兼两职，分工由 action 说了算")
    func kindIsEitherAFilterOrATargetButNeverBoth() {
        // `.setKind`：它是**目标值**。
        let marking = LedgerEditRules.resolve(utterance: "把 Tesco 这些都标成垫付", raw: [:])
        #expect(marking.action == .setKind)
        #expect(marking.targetKind == .reimbursable)
        #expect(marking.kind == nil, "目标值同时当成了筛选维度 —— 那会筛出一批已经是垫付的账")

        // 其余动作：它是**筛选维度**。
        let settling = LedgerEditRules.resolve(utterance: "Tesco 那些垫付结清了", raw: [:])
        #expect(settling.action == .settle)
        #expect(settling.kind == .reimbursable)
        #expect(settling.targetKind == nil)
    }

    @Test("改名：切出来的那个名字 + 「清空」两档互斥")
    func renameAndClearAreMutuallyExclusive() {
        let renamed = LedgerEditRules.resolve(utterance: "把健身卡改名成健身年卡", raw: [:])
        #expect(renamed.action == .setAccount)
        #expect(renamed.targetAccount == "健身年卡")
        #expect(renamed.clearsAccount == false)

        let cleared = LedgerEditRules.resolve(utterance: "这几笔不属于健身卡", raw: [:])
        #expect(cleared.action == .setAccount)
        #expect(cleared.targetAccount == nil)
        #expect(cleared.clearsAccount)
    }

    /// ⭐ R-M4：`.settle` / `.setAccount` 没说时段 ⇒ **全部时间**（代码侧默认）。
    /// 反面是两种静默错：结清默认本期会漏掉三个月前借出的那笔；
    /// 改名默认本期会把一张卡劈成两个名字（分类改名的先例就是全表）。
    @Test("settle / setAccount 的默认时段是全部时间；说了时段照旧听用户的")
    func settleAndSetAccountDefaultToAllTime() {
        #expect(LedgerEditRules.resolve(utterance: "跟老王的账结清了", raw: [:])
                    .period == .allTime)
        #expect(LedgerEditRules.resolve(utterance: "把健身卡改名成健身年卡", raw: [:])
                    .period == .allTime)
        // 用户自己说了时段 → 听他的（先验永远压过默认）。
        #expect(LedgerEditRules.resolve(utterance: "这个月跟老王的账结清了", raw: [:])
                    .period == .thisPeriod)
        // ⚠️ 模型那一格在这两档下**不参与**：anyOf 的位置偏置不该决定改多少账。
        #expect(LedgerEditRules.resolve(utterance: "跟老王的账结清了",
                                        raw: ["period": "thisPeriod"]).period == .allTime)
        // 其余动作照旧默认本期（老行为一个字不变）。
        #expect(LedgerEditRules.resolve(utterance: "所有星巴克改成餐饮",
                                        raw: [:], categories: ["餐饮"]).period == .thisPeriod)
    }

    /// ⭐ R-M4：肯定式「改回普通」三种说法（此前只有否定式，
    /// 「把垫付都标成普通」会被读成「标成垫付」—— 方向反了）。
    @Test("「标成普通」落 .plain 目标，⛔ 不被「垫付」抢成 reimbursable")
    func markingAsOrdinaryLandsOnPlain() {
        let request = LedgerEditRules.resolve(utterance: "把这个月所有星巴克的垫付都标成普通",
                                              raw: [:])
        #expect(request.action == .setKind)
        #expect(request.targetKind == .plain, "「标成普通」被「垫付」抢走了 —— 方向反了")
        #expect(LedgerQueryRules.kindPrior("都改成普通") == .plain)
    }

    @Test("⭐ 账户那一格必须过「原话里真的出现过」的闸")
    func accountFilterNeedsToBeMentioned() {
        // 模型凭空给一个卡名 → 丢掉（否则答案被静默收窄）。
        let spurious = LedgerEditRules.resolve(
            utterance: "把 Tesco 这些改成日用",
            raw: ["account": "健身卡"], categories: ["日用"], accounts: ["健身卡"])
        #expect(spurious.account == nil, "凭空的账户过滤活下来了")

        // 用户真的说了 → 收下。
        let real = LedgerEditRules.resolve(
            utterance: "健身卡那些账都改成运动",
            raw: ["account": "健身卡"], categories: ["运动"], accounts: ["健身卡"])
        #expect(real.account == "健身卡")
    }

    @Test("四个新动作全部可撤销，只有 delete 不是")
    func reversibilityIsDeclaredOnce() {
        #expect(TransactionManager.isReversible(.recategorize))
        #expect(TransactionManager.isReversible(.setKind))
        #expect(TransactionManager.isReversible(.settle))
        #expect(TransactionManager.isReversible(.setAccount))
        #expect(TransactionManager.isReversible(.delete) == false)
    }

    /// ⭐ 顺序即偏置，而这里的方向是**安全**：唯一不可撤销的那一档排在最后。
    @Test("action 词表的顺序：delete 垫底")
    func deleteSitsLastInTheVocabulary() {
        #expect(LedgerEditSchema.actionOptions.first == LedgerEditAction.recategorize.rawValue)
        #expect(LedgerEditSchema.actionOptions.last == LedgerEditAction.delete.rawValue)
        #expect(LedgerEditSchema.actionOptions.count == LedgerEditAction.allCases.count)
    }
}
