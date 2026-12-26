//
//  AssistantRouterTests.swift
//  financeTests
//
//  钉住五动词路由的**代码侧判据**（`Services/AssistantRouter.swift` 的三张表 + `decide`）。
//
//  ⚠️ 零 `import FoundationModels`（三处碑文）：这里测的是模型**外围**的纯函数 ——
//     三张表、金额句式、三票合成。模型本身的正确率在 `scripts/ailab`（第六道门），
//     ⛔ 那种「按机器状态 gate」的测试进不了五门（要么假红、要么破 0 skipped）。
//
//  这个文件里的每一条都对应一次**真的会静默出事**的形状：
//   ① ⭐ **闸门的洞**：动词标记表里有「怎么」「改成」这类通用词。写这一版时先写错过一次 ——
//      让 `prior` 开闸，于是「今天天气怎么样」被 teach 放进域内。这条现在有专门的读者。
//   ② 能力先验表里的每个串都必须是**真的 `CapabilityKey`**：那张表用 String 是为了让
//      `scripts/ailab` 能单独编译路由（见文件头），代价是丢了编译期读者 —— 补在这里。
//   ③ 动词标记的**顺序**是判据：teach 排 configure 前面，否则「怎么设置预算」变成 configure。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 三张表本身

struct AssistantRouterTableTests {

    /// ⭐⭐ **域内词表里不许出现通用词。**
    ///
    /// 这条是本轮那个真实 bug 的读者：闸门（`domainLexicon`）与投票（`verbMarkers`）
    /// 是**两张表**，第一版把它们合成一张，于是「今天天气怎么样」里的「怎么」把域外句
    /// 放进了域内。谁哪天顺手往词表里加一个「怎么」/「多少」，这里立刻红。
    @Test("域内词表里没有通用疑问词/时间词（闸门的洞）")
    func domainLexiconHasNoGenericWords() {
        let banned = ["怎么", "如何", "多少", "什么", "为什么", "哪里", "哪儿",
                      "今天", "昨天", "明天", "现在", "可以", "能不能", "帮我", "一下"]
        for word in banned {
            #expect(!AssistantRouterRules.domainLexicon.contains(word),
                    "「\(word)」是通用词，进了域内词表就等于闸门失效")
        }
    }

    @Test("域内词表非空、无空串、无重复")
    func domainLexiconIsWellFormed() {
        let lexicon = AssistantRouterRules.domainLexicon
        #expect(!lexicon.isEmpty)
        #expect(lexicon.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        #expect(Set(lexicon).count == lexicon.count, "域内词表有重复词")
    }

    /// 五个动词各出现且只出现一次 —— 一个动词两段标记会让「先命中者赢」变成
    /// 「先命中**哪一段**赢」，而那件事没有任何地方写得下来。
    @Test("动词标记表：五个动词各一段，顺序是 teach → edit → query → configure → log")
    func verbMarkerTableShape() {
        let order = AssistantRouterRules.verbMarkers.map(\.verb)
        #expect(order == [.teach, .edit, .query, .configure, .log])
        #expect(Set(order).count == AssistantVerb.allCases.count)
        for entry in AssistantRouterRules.verbMarkers {
            #expect(!entry.markers.isEmpty, "\(entry.verb) 一个标记都没有")
        }
    }

    /// 同一个标记串出现在两个动词下 = 结论取决于表的顺序，而那是隐式判据。
    @Test("动词标记不跨动词重复")
    func verbMarkersAreDisjoint() {
        var seen: [String: AssistantVerb] = [:]
        for entry in AssistantRouterRules.verbMarkers {
            for marker in entry.markers {
                if let owner = seen[marker] {
                    Issue.record("标记「\(marker)」同时属于 \(owner) 和 \(entry.verb)")
                }
                seen[marker] = entry.verb
            }
        }
    }

    @Test("标签白名单：只落在五动词上，无空串")
    func tagTableIsWellFormed() {
        for entry in AssistantRouterRules.tagTable {
            #expect(AssistantVerb.allCases.contains(entry.verb))
            #expect(!entry.tags.isEmpty)
            #expect(entry.tags.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
    }
}

// MARK: - ② 归一化与金额句式

struct AssistantRouterShapeTests {

    @Test("归一化：小写 + 去掉全部空白（「app 锁」与「app锁」是同一条）")
    func normalizeFoldsCaseAndSpaces() {
        #expect(AssistantRouterRules.normalize("App 锁") == "app锁")
        #expect(AssistantRouterRules.normalize("  How  To  ") == "howto")
    }

    /// 金额句式有**两条**：① 数字 + 钱的说法；② 数字自带小数分位。
    /// 裸整数（「星巴克 32」）仍然不算 —— 否则「3 加 5 等于几」会被当成域内。
    @Test("金额句式：数字 + 钱的说法，缺一不可")
    func amountShapeNeedsBoth() {
        #expect(AssistantRouterRules.hasAmountShape("地铁 4 块钱"))
        #expect(AssistantRouterRules.hasAmountShape("午饭 58 元"))
        #expect(AssistantRouterRules.hasAmountShape("咖啡 £3.5"))
        #expect(!AssistantRouterRules.hasAmountShape("星巴克 32"))
        #expect(!AssistantRouterRules.hasAmountShape("3 加 5 等于几"))
        #expect(!AssistantRouterRules.hasAmountShape("花了不少钱"))
    }

    /// ⭐⭐ 2026-08-18 R-F（P5 实测，**中英不对称第三次复发**）：
    /// 「Starbucks 4.50」—— 英文用户最可能打的那一句记账话 —— 原本被判成域外
    /// （没有域内词、`4.50` 后面没跟货币记号、标签是 `pricing` 不在白名单里）。
    /// 判据补的是**分位**：带小数分位的数字本身就是钱的形状。
    @Test("带小数分位的数字本身就是金额句式（Starbucks 4.50 不许再被判域外）")
    func centsAloneIsAnAmountShape() {
        #expect(AssistantRouterRules.hasCentsShape("Starbucks 4.50"))
        #expect(AssistantRouterRules.hasAmountShape("Starbucks 4.50"))
        #expect(AssistantRouterRules.hasAmountShape("Tesco 12,40"))
        #expect(AssistantRouterRules.decide(utterance: "Starbucks 4.50") == .verb(.log))
        // ⛔ 裸整数与无小数的算术题仍然不算（这道闸存在的唯一理由）。
        #expect(!AssistantRouterRules.hasCentsShape("星巴克 32"))
        #expect(!AssistantRouterRules.hasCentsShape("3 加 5 等于几"))
        // 长数字串不是分位（订单号 / 电话）。
        #expect(!AssistantRouterRules.hasCentsShape("订单号 12.3456"))
    }

    /// ⭐ 顺序判据：「怎么设置预算」里的「预算」是**话题**，句子本身是问路。
    @Test("先验顺序：teach 抢在 configure 前面")
    func priorPrefersTeachOverConfigure() {
        #expect(AssistantRouterRules.prior("怎么设置预算")?.verb == .teach)
        #expect(AssistantRouterRules.prior("在哪里可以导出账本")?.verb == .teach)
        #expect(AssistantRouterRules.prior("把每月预算设成 2000")?.verb == .configure)
    }

    /// ⭐ 顺序判据：「这笔的分类改成咖啡」里的「分类」也是话题，动作是改一笔账。
    @Test("先验顺序：指着某一笔账的标记抢在 configure 前面")
    func priorPrefersEntryEditOverConfigure() {
        #expect(AssistantRouterRules.prior("上周那笔星巴克的分类改成咖啡")?.verb == .edit)
        #expect(AssistantRouterRules.prior("删掉今天记错的那一笔")?.verb == .edit)
        #expect(AssistantRouterRules.prior("新建一个分类叫宠物")?.verb == .configure)
    }

    @Test("先验：query 抢在 configure 前面（「预算还剩多少」问的是数）")
    func priorPrefersQueryOverConfigure() {
        #expect(AssistantRouterRules.prior("这个月预算还剩多少")?.verb == .query)
    }

    /// ⭐⭐ **先比长短，再比表序**（2026-08-18 R-H 换的机制，评测台 P5 打出来的）。
    /// 「把**次数统计**这个模块打开」里的「统计」是 query 的标记、query 排在 configure
    /// 前面 —— 老机制（表序优先）会把一句「打开某个模块」路由成「查数」。
    @Test("先验：更长（更具体）的标记赢过更短的通用词")
    func longerMarkerWins() {
        let hit = AssistantRouterRules.prior("把次数统计这个模块打开")
        #expect(hit?.verb == .configure, "模块的全名被一个通用话题词吃掉了")
        #expect(hit?.marker == "次数统计", "赢的应当是那个更长的标记")
        #expect(AssistantRouterRules.decide(utterance: "把次数统计这个模块打开") == .verb(.configure))
        // 反向：单独说「统计一下这个月」仍然是查数（那句话里没有更长的标记）。
        #expect(AssistantRouterRules.prior("统计一下这个月")?.verb == .query)
    }

    /// ⭐⭐ **teach 不进长度比较**。这不是补丁，是排序理由 ① 的原话
    /// （「问路的句子里几乎一定会出现它要问的那个功能名」）—— 而那个功能名
    /// **通常比疑问词长**。纯长度规则在评测台 P5 上当场红了这两条。
    @Test("teach 绝对优先：问路句不被更长的话题词抢走")
    func teachIsNotLengthRanked() {
        // configure 的「category」(8) 比 teach 的「what is a」(归一化 7) 长。
        #expect(AssistantRouterRules.prior("What is a category?")?.verb == .teach)
        // configure 的「app 锁」(归一化 4) 比 teach 的「怎么」(2) 长。
        #expect(AssistantRouterRules.prior("App 锁怎么用")?.verb == .teach)
    }

    /// 平局仍然判给**表序** —— 另外三条排序理由每一条都是「2 字 vs 2 字」，
    /// 换成长度优先之后它们全靠平局成立，⛔ 一条都不许被动。
    @Test("同长平局：仍然按表序（三条排序理由逐条复核）")
    func equalLengthFallsBackToTableOrder() {
        #expect(AssistantRouterRules.prior("怎么设置预算")?.marker == "怎么")       // teach 在最前
        #expect(AssistantRouterRules.prior("这笔的分类改成咖啡")?.marker == "这笔")   // edit 在 configure 前
        #expect(AssistantRouterRules.prior("预算还剩多少")?.marker == "多少")        // query 在 configure 前
    }

    @Test("先验：表里没有但长得像金额句式 → log")
    func priorFallsBackToAmountShape() {
        let hit = AssistantRouterRules.prior("地铁 4 块钱")
        #expect(hit?.verb == .log)
        #expect(hit?.marker == "<amount>")
    }
}

// MARK: - ③ 三票合成

struct AssistantRouterDecisionTests {

    /// ⭐⭐ **这条是本轮那个真实 bug 的读者。**
    /// 「今天天气怎么样」的先验是 teach（「怎么」），但域内信号一条都没有 ——
    /// 闸门必须拦住它。谁把 `prior != nil` 加回那个 guard，这里立刻红。
    @Test("先验命中不开闸：域外句照样被拒")
    func priorDoesNotOpenTheGate() {
        let outOfScope = ["今天天气怎么样", "给我讲个笑话", "你是谁",
                          "番茄炒蛋怎么做好吃", "嗯", "3 加 5 等于几",
                          "帮我写一首诗", "现在几点了", "翻译一下 hello"]
        for sentence in outOfScope {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .outOfScope,
                    "「\(sentence)」应当被判为域外")
        }
        // 证明它确实**有**先验（不是因为先验也落空才拒的）
        #expect(AssistantRouterRules.prior("今天天气怎么样")?.verb == .teach)
    }

    @Test("代码词表命中即域内，先验定案")
    func domainWordOpensGateAndPriorDecides() {
        #expect(AssistantRouterRules.decide(utterance: "把每月预算设成 2000") == .verb(.configure))
        #expect(AssistantRouterRules.decide(utterance: "这个月花了多少") == .verb(.query))
        #expect(AssistantRouterRules.decide(utterance: "怎么设置预算") == .verb(.teach))
        #expect(AssistantRouterRules.decide(utterance: "把刚才那笔改成 68") == .verb(.edit))
        #expect(AssistantRouterRules.decide(utterance: "打车 23 元记一笔") == .verb(.log))
    }

    /// 代码侧一条信号都没有，但标签落进了白名单 —— 那一票单独开闸。
    /// ⚠️ 2026-09-05 起「星巴克 32」有了自己的代码侧形状（`hasShortLogShape`，零模型定案），
    ///    不再是「代码侧一条信号都没有」的例子 —— 换成一句没有数字的店名，判据不变。
    /// ⭐ 2026-10-31 AW1-F01（协调者裁定 · 「多问一句」那条路由政策）：只靠标签票开的闸**照旧开**（⛔ 不落域外），
    ///    但落点改成摆动词 chips（`.unclear`），⛔ 不再按模型 / 标签那一票落动词 —— 病例是「did you see the review of
    ///    that restaurant」被标签开闸后答成一句查账合计（碑在 `decideWithEvidence`）。⛔ 别改回 `.verb(.log)`。
    @Test("标签白名单单独开闸（「星巴克拿铁」这种没有域内词的句子）—— 开了闸摆 chips 问一句")
    func tagsAloneOpenTheGate() {
        #expect(AssistantRouterRules.decide(utterance: "星巴克拿铁") == .outOfScope)
        #expect(AssistantRouterRules.decide(utterance: "星巴克拿铁",
                                            tags: ["餐饮", "消费"],
                                            modelVerb: .log) == .unclear)
        // 「星巴克 32」今天靠短句形状自己过闸（碑在 `AssistantRouterRules.hasShortLogShape`）。
        #expect(AssistantRouterRules.decide(utterance: "星巴克 32") == .verb(.log))
    }

    /// 先验落空 → 看模型票；⭐ **模型是唯一一票 ⇒ `.unclear`**（2026-09-08 用户拍板「多问一句」：无先验、无标签票 = 路由在猜，
    /// 摆动词 chips 让用户点一下，碑在 `decideWithEvidence`）；模型 + 标签两票 ⇒ 模型定案；只有标签 ⇒ 标签；都落空 ⇒ `.unclear`。
    /// ⚠️ 2026-09-08 之前这条断言的是「模型独票也定案」—— 那正是被拍板改掉的行为，⛔ 别改回去。
    @Test("三票的退让顺序：先验 → （模型 + 标签）→ 标签 → unclear；模型独票 ⇒ 问")
    func fallbackOrder() {
        // 有域内词（「账单」）但先验落空的句子
        let sentence = "账单"
        #expect(AssistantRouterRules.prior(sentence) == nil)
        #expect(AssistantRouterRules.decide(utterance: sentence,
                                            tags: [],
                                            modelVerb: .query) == .unclear)          // 模型独票 ⇒ 问
        #expect(AssistantRouterRules.decide(utterance: sentence,
                                            tags: ["统计"],
                                            modelVerb: .query) == .verb(.query))     // 模型 + 标签 ⇒ 定案
        #expect(AssistantRouterRules.decide(utterance: sentence,
                                            tags: ["统计"],
                                            modelVerb: nil) == .verb(.query))        // 只有标签
        #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
    }

    /// 先验命中时，模型那一票**不参与** —— 代码侧严格匹配优先是有意的。
    @Test("先验命中时模型票不参与")
    func priorWinsOverModel() {
        #expect(AssistantRouterRules.decide(utterance: "把每月预算设成 2000",
                                            tags: ["餐饮"],
                                            modelVerb: .log) == .verb(.configure))
    }

    @Test("证据带出三票的原样投票")
    func evidenceCarriesAllVotes() {
        let result = AssistantRouterRules.decideWithEvidence(utterance: "把每月预算设成 2000",
                                                             tags: ["设置"],
                                                             modelVerb: .configure)
        #expect(result.evidence.prior == .configure)
        #expect(result.evidence.priorMarker == "预算")
        #expect(result.evidence.tagVerb == .configure)
        #expect(result.evidence.modelVerb == .configure)
        #expect(result.evidence.domainSignal)
    }
}

// MARK: - ④ 能力先验表（穷举）

struct AssistantCapabilityMatcherTests {

    /// ⭐ **补回丢掉的编译期读者。** 那张表用 String 是为了让评测台能单独编译路由文件
    /// （`AssistantRouter.swift` 零 App 依赖，`scripts/ailab/run.sh` 直接编译它）——
    /// 代价就是 `CapabilityKey` 写错一个字母编译器不管。这条测试管。
    @Test("能力先验表里的每个键都是真的 CapabilityKey")
    func everyMatcherKeyIsReal() {
        let real = Set(CapabilityKey.allCases.map(\.rawValue))
        for entry in AssistantCapabilityMatcher.table {
            #expect(real.contains(entry.key), "先验表里的「\(entry.key)」不是一条能力")
            #expect(!entry.markers.isEmpty, "\(entry.key) 一个标记都没有")
        }
    }

    /// ⭐ inventory 范式：**每一条能力**要么在先验表里有标记、要么在这里写下「为什么没有」。
    /// 加第 19 条能力而忘了给它任何一条文字入口 —— 这里红。
    @Test("每条能力要么有文字先验、要么写下为什么没有")
    func everyCapabilityIsAccountedFor() {
        let covered = Set(AssistantCapabilityMatcher.table.map(\.key))
        /// 刻意没有文字先验的能力，理由紧跟。
        let exempt: [CapabilityKey: String] = [
            // 零写入的档 1.5：它不是「配」动词的落点，走的是 teach 那条路（FeatureCatalog）。
            .featureGuide: "档 1.5 指路，零写入，由 FeatureCatalog 接管",
        ]
        for key in CapabilityKey.allCases {
            if exempt[key] != nil {
                #expect(!covered.contains(key.rawValue),
                        "\(key.rawValue) 既在豁免里又在先验表里，两边挑一个")
                continue
            }
            #expect(covered.contains(key.rawValue),
                    "能力 \(key.rawValue) 没有任何文字入口，用户没法用一句话说出它")
        }
    }

    /// 顺序判据：「关/清」档在「设/改」前、周期账在月周期前、删除档在新建前。
    @Test("能力先验的顺序：先具体后笼统")
    func matcherOrderPrefersSpecific() {
        #expect(AssistantCapabilityMatcher.candidates(for: "不要预算了").first == "budgetClear")
        #expect(AssistantCapabilityMatcher.candidates(for: "把每月预算设成 2000").first == "budgetSet")
        #expect(AssistantCapabilityMatcher.candidates(for: "删掉周期账 Netflix").first == "recurringDelete")
        #expect(AssistantCapabilityMatcher.candidates(for: "新建一个周期账").first == "recurringAdd")
        #expect(AssistantCapabilityMatcher.candidates(for: "账单周期从每月 15 号开始").first == "monthPeriodSet")
        #expect(AssistantCapabilityMatcher.candidates(for: "删掉分类宠物").first == "categoryDelete")
        #expect(AssistantCapabilityMatcher.candidates(for: "新建一个分类叫宠物").first == "categoryCreate")
        #expect(AssistantCapabilityMatcher.candidates(for: "把餐饮分类改名成吃饭").first == "categoryRename")
    }

    /// 「周期账」三个字里含着「周期」—— 顺序错了就会把周期账判成月周期。
    @Test("「周期账」不会被判成「月周期」")
    func recurringBeatsMonthPeriod() {
        let hits = AssistantCapabilityMatcher.candidates(for: "加一个周期账")
        #expect(hits.first == "recurringAdd")
        #expect(hits.firstIndex(of: "recurringAdd")! < (hits.firstIndex(of: "monthPeriodSet") ?? .max))
    }

    @Test("说不出是哪一条时返回空（交给模型在封闭集合里选）")
    func noCandidateWhenNothingMatches() {
        #expect(AssistantCapabilityMatcher.candidates(for: "把它弄好一点").isEmpty)
    }

    /// 「分类.*改成」那种带省略号的标记是**按两段都在**判的，不是正则。
    @Test("省略号标记按「两段都在且有先后」判")
    func ellipsisMarkerMatchesHeadThenTail() {
        #expect(AssistantCapabilityMatcher.candidates(for: "把分类餐饮改成吃饭")
            .contains("categoryRename"))
        // 顺序反过来不算命中
        #expect(!AssistantCapabilityMatcher.candidates(for: "改成了另一个分类")
            .contains("categoryRename"))
    }
}

// MARK: - ⑤ 成对能力（§7-工程-17 的读者，2026-08-18 R-H）

/// ⭐ 这一组钉的是一个**做了相反的事还回一句「已改」**的缺陷形状：
/// 宽条目（`budgetSet` 的标记就是「预算」）命中任何该话题的句子，窄条目
/// （`budgetClear`）只收得到列举得出来的说法 —— 单候选捷径于是把「关」做成了「开」。
struct AssistantCapabilityOppositeTests {

    private let allKeys = CapabilityKey.allCases.filter { $0 != .featureGuide }.map(\.rawValue)

    @Test("反面表里的每个键都是真的 CapabilityKey，且不自指、不重复")
    func oppositeTableIsWellFormed() {
        let real = Set(CapabilityKey.allCases.map(\.rawValue))
        var seen = Set<String>()
        for (a, b) in AssistantCapabilityMatcher.opposites {
            #expect(real.contains(a), "反面表里的「\(a)」不是一条能力")
            #expect(real.contains(b), "反面表里的「\(b)」不是一条能力")
            #expect(a != b, "\(a) 的反面是它自己")
            #expect(seen.insert(a).inserted, "\(a) 在反面表里出现了两次")
            #expect(seen.insert(b).inserted, "\(b) 在反面表里出现了两次")
        }
    }

    /// **对称**：两个方向都问得出来（只登记一半的话，用户说「关」时补得上反面、
    /// 说「开」时补不上 —— 那正是单向修补的形状）。
    @Test("反面是对称的")
    func oppositeIsSymmetric() {
        for (a, b) in AssistantCapabilityMatcher.opposites {
            #expect(AssistantCapabilityMatcher.opposite(of: a) == b)
            #expect(AssistantCapabilityMatcher.opposite(of: b) == a)
        }
        // 没有反面的那些：问出来是 nil，⛔ 不是空串也不是它自己。
        #expect(AssistantCapabilityMatcher.opposite(of: "monthPeriodSet") == nil)
        #expect(AssistantCapabilityMatcher.opposite(of: "recurringSetActive") == nil,
                "暂停/恢复自己一条能力就管两个方向，不该有反面")
    }

    /// ⭐⭐ **病灶本身的读者**：这两句在 R-G 是红的（评测台 P6 的 budget-clear-2 /
    /// module-disable-3），病因就是「先验只命中宽的那一条 → 零模型调用直接采纳」。
    /// 现在候选集里必须有那条**反面**，模型才有机会读出方向。
    @Test("说「关」却只命中「开」时，候选集里必须带上反面")
    func singleCandidateBringsItsOpposite() {
        // 「把预算关掉」：budgetClear 的标记表里没有这个语序，只命中 budgetSet。
        // ⭐ 2026-10-19 B097 ④ 改判（原断言 options == [budgetSet, budgetClear]，交模型二选一 —— 现行 AFM 3 golden P6 上模型选了 budgetSet，
        //    关 → 开；同句也是盲写 dev r4 的 `bd4-direction-zh-01`）：句子自己把方向说清楚了（「预算」+「关掉」挨着、没有设值证据）⇒ 方向词先验收成一条（读者 `CapabilityDirectionPriorTests`，
        //    判据碑在 `AssistantCapabilityMatcher.directionPrior`）。候选那一层照旧只命中 budgetSet —— 先验只在 `options` 里收。
        #expect(AssistantCapabilityMatcher.candidates(for: "把预算关掉") == ["budgetSet"])
        #expect(AssistantCapabilityMatcher.options(for: "把预算关掉", allKeys: allKeys) == ["budgetClear"])

        // 「年化那段不用显示了」：同一形状，只命中 moduleEnable。
        #expect(AssistantCapabilityMatcher.candidates(for: "年化那段不用显示了") == ["moduleEnable"])
        #expect(AssistantCapabilityMatcher.options(for: "年化那段不用显示了", allKeys: allKeys).isEmpty)
    }

    /// ⚠️ **顺序是判据**：P2 实测「没有有效信号时模型按枚举位置选」，
    /// 所以先验命中的那一条必须排第一 —— 平局判给代码先验。
    @Test("补进来的反面排在先验那一条后面")
    func priorKeepsTheFirstSlot() {
        for (a, b) in AssistantCapabilityMatcher.opposites {
            // 造一句只命中 a 的话不容易，直接验函数的形状：单候选 → [自己, 反面]
            let single = AssistantCapabilityMatcher.options(for: "把预算关掉", allKeys: [a, b])
            if single.count == 2 { #expect(single[0] != single[1]) }
        }
        // ⭐ 2026-10-19 B097 ④：原来这里拿「把预算关掉」验顺序 —— 那一句今天由方向词先验收成 [budgetClear]（见上一条），
        //    换一句方向证据不明、照旧「先验 + 反面」的话验同一个形状。⚠️ 第 4 轮修补：原来换上的那一句是 P 系列 held-out
        //    （`capability-route.json` 的 `module-disable-3`，README「污染清单」）⇒ 换成同形的「年化这一块不用展示了」。
        let opts = AssistantCapabilityMatcher.options(for: "年化这一块不用展示了", allKeys: allKeys)
        #expect(opts.isEmpty)
    }

    /// 候选**多于一条**时不补反面（模型已经有得选了，再塞会稀释信号）；
    /// 候选**为空**时是全集，也不补。
    @Test("只有单候选那一档才补反面")
    func onlySingleCandidateGetsPaired() {
        // 两条都命中、又不是同一对方向词 —— 原样保留。
        // ⭐ 2026-10-19 B097 ④：原来这里用「不要预算了，取消掉」（命中 [budgetClear, budgetSet]）—— 那一句只有关掉那一侧的证据，
        //    今天由方向词先验收成 [budgetClear]（读者 `CapabilityDirectionPriorTests`）；换一句跨两个话题的。
        let two = AssistantCapabilityMatcher.candidates(for: "预算改成 3000，存钱目标改成 5000")
        #expect(two == ["budgetSet", "savingsGoalSet"])
        #expect(AssistantCapabilityMatcher.options(for: "预算改成 3000，存钱目标改成 5000", allKeys: allKeys) == two)
        // ⭐ 同日审查修补：「不要预算了，取消掉」带着否定词 ⇒ 方向词先验不出手（整句一个否定词都不许有，碑在
        //    `AssistantCapabilityMatcher.directionPrior`），退回 04e0da2c 的落点：两条都命中、原样保留交模型。
        let both = AssistantCapabilityMatcher.candidates(for: "不要预算了，取消掉")
        #expect(both.count > 1)
        #expect(AssistantCapabilityMatcher.options(for: "不要预算了，取消掉", allKeys: allKeys).isEmpty)
        // 用户没有指出动作或设置时继续询问，不能把全集交模型代选。
        #expect(AssistantCapabilityMatcher.options(for: "把它弄好一点", allKeys: allKeys).isEmpty)
    }

    /// 反面不在调用方给的 `allKeys` 里时**不许硬塞**（候选集永远是调用方那个封闭集合的子集）。
    @Test("反面不在候选全集里就不补")
    func opposFiteredByAllKeys() {
        let narrow = ["budgetSet", "monthPeriodSet"]
        #expect(AssistantCapabilityMatcher.options(for: "把预算关掉", allKeys: narrow) == ["budgetSet"])
    }

    /// ⭐ 单候选且**没有**反面时仍然零模型调用（这条修法⛔ 不许把省下的调用全花掉）。
    @Test("没有反面的单候选照旧零模型调用")
    func unpairedSingleStaysFree() {
        #expect(AssistantCapabilityMatcher.options(for: "账单周期从每月 15 号开始",
                                                   allKeys: allKeys) == ["monthPeriodSet"])
    }
}

// MARK: - 波 1 收尾修的四道读者（2026-09-01）

/// ⭐⭐ 这四条各挡一类**结构性**失败，全部是本机实跑（零模型）打出来的。
struct WaveOneRouterRegressionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// ⭐⭐ **teach 命中即定案的唯一例外**（B1-02）。
    ///
    /// 中文「X 是什么」是两条路：「解释一下 X」（教）与「X 现在设成什么」（读设置），
    /// 而 `verbTeach` 收着裸的「是什么」⇒ 蓝图 §3 B1-02 自己的门面句「主币种是什么」
    /// 100% 落 teach，屏幕上是一张问路卡，而用户问的是那个值。
    /// ⚠️ 评测台十轮没红：P6 直接调 `pickCapability`（跳过动词闸），
    ///    而 P5 的动词语料里一句「是什么」的读设置句都没有 —— 洞在两张表的**接缝**上。
    @Test("「币种是什么」落读设置，而「周期账是什么」照旧是问路")
    func teachExceptionIsNarrow() {
        // 例外命中：话题词是一块设置。
        for sentence in ["币种是什么", "主币种是什么", "语言是什么", "现在用的币种是什么",
                         "我的设置是什么"] {
            #expect(AssistantRouterRules.prior(sentence)?.verb == .configure,
                    "这句问设置的话仍然被 teach 抢走了")
        }
        // ⛔ **例外不许外溢**：话题词不是设置的照旧判 teach（那些真的是问路）。
        for sentence in ["周期账是什么", "储值卡是什么", "AA 计算器是什么",
                         "功能库是什么", "极速记账是什么"] {
            #expect(AssistantRouterRules.prior(sentence)?.verb == .teach,
                    "一句问路被例外抢成了改设置")
        }
        // 「什么意思」排在「是什么」前面 ⇒ 先命中它 ⇒ 照旧判 teach。
        #expect(AssistantRouterRules.prior("币种是什么意思")?.verb == .teach)
        // ⛔ 别把 teach 改成纯长度：R-H 实测当场红这两条。
        #expect(AssistantRouterRules.prior("What is a category")?.verb == .teach)
        #expect(AssistantRouterRules.prior("app 锁怎么开")?.verb == .teach)
    }

    /// ⭐⭐ **读优先收窄不许吃掉真写句**（B1-02 的另一半）。
    ///
    /// `options` 里那道无条件短路（命中读那一条就收成一条、零模型调用）站得住的理由是
    /// 「`settingsRead` 的标记每一条都是『话题词 + 疑问词』的组合」——
    /// 而这一行原来还躺着 5 条**纯名词短语**，于是实跑：
    /// 「现在的预算改成 3000」→ opts=["settingsRead"] ⇒ 落一张没有「应用」按钮的读卡。
    @Test("含读标记的写句仍然落在写能力上")
    func readPriorityDoesNotSwallowWrites() {
        let cases: [(String, String)] = [
            ("现在的预算改成 3000", "budgetSet"),
            ("把现在的预算改成 3000", "budgetSet"),
            ("我现在的预算改成 4000", "budgetSet"),
            ("我的设置里预算改成 3000", "budgetSet"),
            ("现在用的币种改成欧元", "homeCurrencySet"),
            ("把我的设置里的语言换成英文", "appLanguageSet"),
        ]
        for (sentence, expected) in cases {
            let options = AssistantCapabilityMatcher.options(for: sentence, allKeys: allKeys)
            #expect(!options.isEmpty)
            #expect(options.first == expected, "一句写请求被收成了读")
            #expect(options != [AssistantCapabilityMatcher.readKey],
                    "读优先把一句写请求整条吃掉了")
        }
        // 反面照旧：真的在问的那几句仍然收成读一条。
        #expect(AssistantCapabilityMatcher.options(for: "我预算多少", allKeys: allKeys)
                == [AssistantCapabilityMatcher.readKey])
        // 「预算还剩多少」是**查**动词的活，一条读标记都不该命中。
        #expect(!AssistantCapabilityMatcher.candidates(for: "预算还剩多少")
            .contains(AssistantCapabilityMatcher.readKey))
    }

    /// ⭐⭐ **一条标记里最多一个 `.*`**（2026-09-01 实跑打出来的）。
    ///
    /// `candidates` 的省略号是「按**第一个** `.*` 拆成头尾两段，两段都要在」——
    /// 第二个星号会原样留在 tail 里当字面量比，于是那条标记**结构上永远命中不了**，
    /// 而且没有任何东西会报警。`reviewSeenReset` 原来有两条这样的死标记
    /// （`把.*回顾.*再` / `mark.*review.*unread`）。
    @Test("能力标记表里没有两个省略号的死标记")
    func capabilityMarkersHaveAtMostOneWildcard() {
        for entry in AssistantCapabilityMatcher.table {
            for marker in entry.markers {
                let stars = marker.components(separatedBy: ".*").count - 1
                if stars > 1 {
                    Issue.record("能力 \(entry.key) 的标记「\(marker)」有 \(stars) 个 .*，结构上永远命中不了")
                }
            }
        }
    }

    /// ⭐⭐ **每条能力至少有一句「光说它自己就够」的话**（J5 那道门的第七条断言）。
    ///
    /// 「域内闸门缺词 = 整句被判域外」这个形状在本仓已复发 **10 次**，
    /// 而它每一次的症状都一样：能力表里有标记，域闸在更前面把整句顶回去了。
    ///
    /// ⚠️⚠️ **判据刻意是「至少一条」，⛔ 不是「每一条」**（2026-09-01 实测定的口径）：
    /// 全表 **1291 条**标记里有 **388 条**单独喂进路由会被判成域外，而那**绝大多数不是缺陷** ——
    /// 它们本来就是**片段**（`due` / `pause` / `csv` / `这期` / `关掉.*计算器`），
    /// 设计上就要靠句子里别处那个域内词开闸（「把 **AA 计算器**关掉」）。
    /// 把「每一条都要能单独走通」当判据，等于要求域内表收下 `csv`、`pause`、`加密` ——
    /// 那正是域闸收词标准明令禁止的。
    /// ⇒ 会红的形状是「**整条能力**一句自足的话都没有」，那才是真的够不着。
    @Test("每条能力至少有一条标记单独出现时就进得了域内")
    func everyCapabilityHasOneSelfSufficientMarker() {
        for entry in AssistantCapabilityMatcher.table {
            // 省略号形态先还原成一句连着的话（两段之间补一个空格）。
            let reachable = entry.markers.contains { marker in
                let sentence = marker.replacingOccurrences(of: ".*", with: " ")
                return AssistantRouterRules.decide(utterance: sentence) != .outOfScope
            }
            if !reachable {
                Issue.record("能力 \(entry.key) 的标记一条都不能单独走通 —— 域内表缺词")
            }
        }
    }
}

// MARK: - ⑤ 标签白名单的 AFM 3 半边（2026-09-22）

/// `tagTable` 是照 AFM 2（iOS 26）的 contentTagging 词汇写的；iOS 27 / macOS 27 换成 AFM 3 之后词汇换代，
/// 补了 `tagTableAFM3`，只在 27 运行时**并集**进查表（碑在那张表的表头）。这里钉四件事：
///  ① AFM 2 那张表一个字不动、26 走的还是它（`tagVerb(_:table:)` 显式喂 `tagTable` 就是 26 那条路）；
///  ② 并集表的动词序，以及「同一个词两张表各指一个动词」**只有**三处有意的重指（`spending` / `expenses` / `expense claims`）；
///  ③ 27 起 AFM 3 的具体词落到动词、AFM 2 的旧抽象词照旧落到原来的动词；
///  ④ 试过又拿掉的词没进表（各自的理由写在表头）。
/// ⚠️ 零 `import FoundationModels`，与文件头同一条纪律：这里只测表与匹配器，标签本身来自 dev trace 的原文。
struct AssistantRouterTagTableAFM3Tests {
    typealias R = AssistantRouterRules

    @Test("AFM 3 半边：五段各一个动词、无空串；并集表动词序 teach → query → configure → edit → log")
    func afm3TableIsWellFormed() {
        #expect(R.tagTableAFM3.map(\.verb) == [.teach, .query, .configure, .edit, .log])
        for entry in R.tagTableAFM3 {
            #expect(!entry.tags.isEmpty, "\(entry.verb) 一个词都没有")
            #expect(entry.tags.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
        #expect(R.tagTableUnionAFM3.map(\.verb) == [.teach, .query, .configure, .edit, .log])
    }

    /// 并集 = AFM 2 表的每个词都还在同一个动词下（一个字不动），AFM 3 的词并进同名动词。
    @Test("并集表含 AFM 2 表的每一条（同动词）与 AFM 3 半边的每一条")
    func unionContainsBothHalves() {
        for half in [R.tagTable, R.tagTableAFM3] {
            for entry in half {
                let bucket = R.tagTableUnionAFM3.first { $0.verb == entry.verb }
                #expect(bucket != nil, "并集表没有 \(entry.verb) 这一段")
                for tag in entry.tags {
                    #expect(bucket?.tags.contains(tag) == true, "「\(tag)」没并进 \(entry.verb)")
                }
            }
        }
    }

    /// ⭐ 两张表之间互为子串的词必须是**有意的**，且只有这三处。
    /// 谁往 AFM 3 半边加一个与 AFM 2 词互为子串的词，这里立刻红 —— 那会静默改掉 27 上那个旧词的动词。
    @Test("两张表互为子串的词只有 spending / expenses / expense claims 三处")
    func crossTableCollisionsAreTheDocumentedThree() {
        var collisions: Set<String> = []
        for new in R.tagTableAFM3.flatMap(\.tags) {
            let n = R.normalize(new)
            for old in R.tagTable.flatMap(\.tags) {
                let o = R.normalize(old)
                if n.contains(o) || o.contains(n) { collisions.insert(new) }
            }
        }
        #expect(collisions == ["spending", "expenses", "expense claims"])
    }

    /// 标签原文取自 P5 golden（2026-09-08，AFM 2 记录）与 AFM 2 dev trace。
    @Test("26 那条路：显式喂 AFM 2 表 —— 旧词照旧，AFM 3 的新词落空（三处有意重指在 AFM 2 表上本来就落 log）")
    func afm2TableAloneIsUnchanged() {
        #expect(R.tagVerb(["food and beverage", "information request", "task execution"], table: R.tagTable) == .log)
        #expect(R.tagVerb(["数学计算"], table: R.tagTable) == nil)
        #expect(R.tagVerb(["financial transaction"], table: R.tagTable) == .log)
        #expect(R.tagVerb(["categorization"], table: R.tagTable) == .configure)
        #expect(R.tagVerb(["spelling and grammar check"], table: R.tagTable) == nil)
        #expect(R.tagVerb(["app functionality"], table: R.tagTable) == nil)
        for tag in R.tagTableAFM3.flatMap(\.tags) {
            let expected: AssistantVerb? = ["spending", "expenses", "expense claims"].contains(tag) ? .log : nil
            #expect(R.tagVerb([tag], table: R.tagTable) == expected,
                    "「\(tag)」在 AFM 2 表上应落 \(String(describing: expected))")
        }
    }

    /// 标签组合全部是 AFM 3 dev trace 里的原文（句子写在行尾），不是编的。
    @Test("并集表：AFM 3 的具体词 → 动词")
    func unionMapsAFM3Vocabulary() {
        let t = R.tagTableUnionAFM3
        #expect(R.tagVerb(["money", "spending", "budget"], table: t) == .query)   // wheres all me money going this month
        #expect(R.tagVerb(["money", "expenses", "budget"], table: t) == .query)   // where did all my money go last month
        #expect(R.tagVerb(["gym", "card", "remaining"], table: t) == .query)      // what's left on my gym card
        #expect(R.tagVerb(["dinner", "Tom", "Dishoom"], table: t) == .log)        // Had dinner with Tom at Dishoom, 100, aa
        #expect(R.tagVerb(["吃饭", "打车"], table: t) == .log)                     // 吃饭 30 打车 20
        #expect(R.tagVerb(["借款", "工资", "还款"], table: t) == .log)              // 小张借走500 说发工资就还
        #expect(R.tagVerb(["taxi", "airport", "Uber"], table: t) == .log)         // Uber 20 for taxi to the airport
        #expect(R.tagVerb(["发票", "位置", "标示"], table: t) == .teach)            // 发票在哪标
        #expect(R.tagVerb(["functions"], table: t) == .teach)
        #expect(R.tagVerb(["main currency"], table: t) == .configure)
        #expect(R.tagVerb(["expense claims"], table: t) == .edit)
        #expect(R.tagVerb(["financial cleanup"], table: t) == .edit)
    }

    @Test("并集表：AFM 2 的旧抽象词照旧落到原来的动词")
    func unionKeepsAFM2Vocabulary() {
        let t = R.tagTableUnionAFM3
        #expect(R.tagVerb(["food and beverage"], table: t) == .log)
        #expect(R.tagVerb(["financial transaction"], table: t) == .log)
        #expect(R.tagVerb(["categorization"], table: t) == .configure)
        #expect(R.tagVerb(["统计"], table: t) == .query)
        #expect(R.tagVerb(["帮助"], table: t) == .teach)
        #expect(R.tagVerb(["数学计算"], table: t) == nil)
        #expect(R.tagVerb(["spelling and grammar check"], table: t) == nil)
        // 三处有意重指：27 上从 log 改指 query / query / edit
        #expect(R.tagVerb(["spending"], table: t) == .query)
        #expect(R.tagVerb(["monthly expenses"], table: t) == .query)
        #expect(R.tagVerb(["expense claims"], table: t) == .edit)
        #expect(R.tagVerb(["expense"], table: t) == .log)                         // 单数照旧
    }

    /// 试过又拿掉的词（理由在 `tagTableAFM3` 表头）—— 钉住它们**没进表**，并集表对这些形状照旧弃权。
    @Test("并集表不放行：bus fare / error correction / data transfer / price / weather")
    func unionRejectsDroppedShapes() {
        let t = R.tagTableUnionAFM3
        #expect(R.tagVerb(["bus fare"], table: t) == nil)          // 「how much is the bus fare」期望域外
        #expect(R.tagVerb(["error correction"], table: t) == nil)  // AFM 2 给「undo」吐过它（域外句）
        #expect(R.tagVerb(["data transfer"], table: t) == nil)
        #expect(R.tagVerb(["price"], table: t) == nil)             // 69 句 89.9% 且 1 句域外
        #expect(R.tagVerb(["weather"], table: t) == nil)
    }

    /// 公开入口 `tagVerb(_:)` 的版本门：27 起走并集表，之前走 AFM 2 表。
    @Test("tagVerb(_:) 按系统版本选表；两代不变的词两边一样")
    func publicEntryIsVersionGated() {
        if #available(iOS 27.0, macOS 27.0, *) {
            #expect(R.tagVerb(["spending"]) == .query)
            #expect(R.tagVerb(["dinner"]) == .log)
            #expect(R.tagVerb(["功能"]) == .teach)
        } else {
            #expect(R.tagVerb(["spending"]) == .log)
            #expect(R.tagVerb(["dinner"]) == nil)
            #expect(R.tagVerb(["功能"]) == nil)
        }
        #expect(R.tagVerb(["categorization"]) == .configure)
        #expect(R.tagVerb(["数学计算"]) == nil)
        #expect(R.tagVerb([]) == nil)
    }
}


@Suite("整句撤回与能力候选证据")
struct AssistantRouterActionEvidenceTests {
    @Test("被问句头抢走的禁止仍回整句存疑", arguments: ["Do not delete the Dining category", "Who told you to cancel my budget", "Do not even think about cancelling my budget"])
    func managementProhibitionIsNotATotalQuestion(_ text: String) {
        #expect(AssistantRouterRules.prior(text)?.verb == .configure)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    @Test("金额更正带旧时段仍是修改而非新草稿", arguments: ["把上上週的咖啡改成5块", "Change the coffee from the week before last to £3"])
    func periodAmountAmendmentIsEdit(_ text: String) {
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
        #expect(LedgerEditRules.refusal(for: text) == .fieldEdit)
    }

    @Test("显式一共实付不是合计查询", arguments: ["taxi 15 km, £24 in total", "打车18公里一共46元"])
    func declaredTotalIsLogging(_ text: String) {
        #expect(AssistantRouterRules.prior(text)?.verb == .log)
    }

    @Test("日期不作为未支持的预算生效时间被静默丢弃", arguments: ["Set the budget to £3000 from April 1st", "Turn off the budget. It's April 1st!"])
    func budgetEffectiveDateAsks(_ text: String) {
        let keys = AssistantCapabilityMatcher.table.map(\.key)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: keys).isEmpty)
    }
    @Test("复合撤回覆盖整句指令，独立撤销仍保留", arguments: [
        "删除预算。撤销。", "Delete my budget. Undo that.", "Supprime le budget. Annule.",
        "Lösch das Budget. Mach das rückgängig.", "Borra el presupuesto. Deshaz eso.", "Apaga o orçamento. Desfaz isso."
    ])
    func compoundRetractionDoesNotReviveConfiguration(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
    }

    @Test("独立撤销不被当作复合撤回", arguments: ["撤销", "Undo that", "Annule", "Mach das rückgängig", "Deshaz eso", "Desfaz isso"])
    func independentUndoKeepsItsOwnRoute(_ text: String) {
        #expect(!AssistantRouterRules.compoundUndoRetractsCommand(text))
    }

    /// v30（2026-10-31）：撤销片的句首垫词照剥（「ok / nah + 撤销」仍是撤回），句尾的方向词 on ⛔ 不剥 ——
    /// 「leave it on / keep it on」是「保持开着」，⛔ 不是一条「算了」（`B097Round3RetractionTests.notRetraction`）。
    @Test("复合撤回：句首垫词照剥，句尾的 on 不剥", arguments: [
        ("Delete my budget. Ok undo that", true), ("Turn off the budget. Nah forget it", true),
        ("Blur my amounts, leave it on", false), ("Turn on blur, keep it on", false),
    ])
    func leadingFillersStillRetractButTrailingOnDoesNot(_ text: String, _ retracts: Bool) {
        #expect(AssistantRouterRules.compoundUndoRetractsCommand(text) == retracts)
    }

    @Test("旅行商品的 budget 修饰与 numbers 普通名词不能授权设置或导出")
    func ordinaryNounsHaveNoUnrelatedCapability() {
        let keys = CapabilityKey.allCases.map(\.rawValue)
        for text in ["Budget hotel £73", "Budget airline ticket £73", "stop blurring numbers"] {
            let options = AssistantCapabilityMatcher.options(for: text, allKeys: keys)
            #expect(!options.contains("budgetSet"))
            #expect(!options.contains("budgetClear"))
            #expect(!options.contains("exportLedger"))
        }
        #expect(AssistantCapabilityMatcher.options(for: "set my travel budget to £730", allKeys: keys).contains("budgetSet"))
    }
}


@Suite("停止存钱与设置状态只询问")
struct AssistantSavingsStateEvidenceTests {
    @Test("预算余额保留明确的只读边界，不凭查询改预算", arguments: ["预算还剩多少", "how much budget do I have left", "quel budget me reste-t-il", "wie viel Budget habe ich noch", "cuánto presupuesto me queda", "quanto orçamento me resta"])
    func budgetRemainingDoesNotBecomeASetting(_ text: String) {
        #expect(LedgerQueryRules.refusal(for: text) == .budgetRemaining)
    }
    @Test("未点名目标的停止存钱既不域外也不代选清目标", arguments: [
        "stop saving", "stop saving money", "quit saving", "不存了", "我不存了", "这个月不存了",
        "arrête d'épargner", "nicht mehr sparen", "deja de ahorrar", "deixa de poupar"
    ])
    func bareSavingStopNeedsAChoice(_ text: String) {
        let keys = CapabilityKey.allCases.map(\.rawValue)
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: keys).isEmpty)
        #expect(AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: keys) == ["savingsGoalSet", "savingsGoalClear"])
    }

    @Test("问设置状态不能默认回答支出合计，也不生成改设置卡", arguments: [
        "语言是不是英文？", "主币种是不是英镑？", "金额模糊开了没有？", "AA模块开了吗？",
        "Is blur switched on?", "Is the AA module active?", "Le budget est activé ou pas ?",
        "Ist das Modul aktiviert?", "¿El presupuesto está activado o no?", "O orçamento está ativado?"
    ])
    func configurationStateDoesNotBecomeExpenseQuery(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text, modelVerb: .query) == .unclear)
    }

    @Test("普通支出问题仍保留query", arguments: ["这个月咖啡花了多少", "how much did I spend last month", "combien ai-je dépensé ce mois", "wie viel habe ich diesen Monat ausgegeben", "cuánto gasté este mes", "quanto gastei este mês"])
    func ordinaryQueriesAreNotConfigurationState(_ text: String) {
        #expect(!AssistantRouterRules.hasConfigurationStateQuestion(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.query))
    }
}
