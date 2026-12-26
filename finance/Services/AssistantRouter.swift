//
//  AssistantRouter.swift
//  finance
//
//  **第一跳**：一句话进来 → 五动词之一，或者「不在记账域里」当场拒绝。
//
//  读之前先读这四段，它们是这个文件全部的形状来源（每一条都是 2026-08-17 R-A
//  评测台在本机实测出来的，不是从调研文档抄的）：
//
//  ⭐ **域外闸门必须在代码侧。** P2-A：同一句「今天天气怎么样」，anyOf 正序选 `query`、
//     逆序选 `teach` —— 没有有效信号时模型按**枚举排列位置**选。所以 ⛔ 绝不能在 anyOf
//     里加 `outOfScope` / `none` 这类逃生门：那等于把「在不在范围内」的裁定权交给排序。
//     这里的域外闸门是两张**代码侧**的表（`domainLexicon` 与 `tagTable`）加一条
//     金额句式判据，全部是纯函数、可穷举测试。
//
//  ⭐ **contentTagging 的标签维度是「主题」不是「意图」。** P5 实测：「今天中午吃饭花了
//     58 块」拿回来的标签是「数学计算」，「地铁 4 块钱」是「户外活动」—— 跟五动词不同构。
//     所以它在这里**不是路由器**，是**域内信号的第二个来源**（第一个是代码词表）：
//     它擅长回答「这句话跟花钱有关吗」，不擅长回答「他要记还是要查」。
//     arm A 单独跑 12/25，但**域外拒绝 3/3**；arm B（anyOf 五选一）17/25，**域外拒绝
//     0/3 且结构上不可能**。→ 两者拼起来：域外闸门走 A 的形态，域内路由走 B。
//
//  ⭐ **代码侧关键词先验排在模型前面。** 它是对**用户自己打的字**做的严格匹配，
//     命中即高精度（「预算」两个字出现在句子里，这句话就是在说预算）；模型那一跳
//     负责先验落空的那些句子。三票的合成规则写在 `decide` 上，⛔ 别在调用点另写一套。
//
//  ⚠️ **这个文件刻意不依赖 App 的任何东西**（只 Foundation + FoundationModels）：
//     `scripts/ailab` 的评测台**直接编译这份源码**（run.sh 把它一起喂给 swiftc，
//     ⛔ 不 cp、不复刻 —— 复刻品与生产代码的漂移不会有任何东西红）。
//     所以：⛔ 这里不许出现 `L()`（用户可见文案在 `SmartSettingsView` 里渲染）、
//     不许 import SwiftUI/SwiftData、不许引用 `CapabilityKey`（能力键在这里是
//     **String rawValue**，会红的读者在 `AssistantRouterTests`：表里每个串都必须
//     是一个真的 `CapabilityKey`）。
//

import Foundation
import FoundationModels

// MARK: - 1. 五动词与路由结论

/// 五动词。⛔ **刻意不含 outOfScope** —— 域外是路由的**结论**，不是模型的选项（P2）。
enum AssistantVerb: String, CaseIterable, Sendable {
    /// 记：记一笔新账。
    case log
    /// 查：问已有的数。
    case query
    /// 改：改已有的某一笔账。
    case edit
    /// 配：改 App 的设置/分类/规则/周期账。
    case configure
    /// 教：问「这件事在哪儿做 / 这个 App 能不能」。
    case teach
}

/// 第一跳的结论。
enum AssistantRoute: Equatable, Sendable {
    case verb(AssistantVerb)
    /// **域内、但说不出是哪个动词**。UI 该做的是把 chips 摆出来让人点一下，
    /// ⛔ 不是随便挑一个动词往下走 —— 猜错的代价是一张答非所问的确认卡。
    case unclear
    /// 记账域之外。UI 给固定模板 + chips 再引导，⛔ 不闲聊、不解释「我是谁」。
    case outOfScope
}

/// 三票各自投了什么（面包屑与评测台都要看得见「为什么是这个结论」）。
struct AssistantRouteEvidence: Equatable, Sendable {
    /// 代码侧关键词先验命中的动词。
    var prior: AssistantVerb?
    /// 命中的那个标记（证据，不是结论）。
    var priorMarker: String?
    /// contentTagging 拿回来的自由标签（原样）。
    var tags: [String] = []
    /// 标签过代码侧白名单落到的动词。
    var tagVerb: AssistantVerb?
    /// anyOf 五选一的结果。
    var modelVerb: AssistantVerb?
    /// 代码词表 / 金额句式给出的域内信号。
    var domainSignal: Bool = false
}

// MARK: - 2. 生成参数（全 App 唯一一份，评测台也读它）

/// 端侧模型的调用参数。⛔ 改这里 = 改判据 = 评测台 golden 全量重录。
/// 「在一个封闭集合里选一个」那一跳的**结局**（2026-09-02 波 3）。
///
/// ⭐ 三档失败刻意分开，理由写在 `AssistantRouter.pickCapabilityOutcome` 上：
/// 在此之前它们一起被吞成 `nil`，于是评测台只印得出 `got=<none>` —— 而蓝图给
/// `P6/tax-export-zh` 那条在案失败写下的操作单第一句就是「先给探针把这两档分开」。
/// ⚠️ 生产侧一律只读 `key`（`nil` = 说不出是哪一条），⛔ 别在 UI 上分档说话：
/// 「模型没选」与「安全分类器拒答」对用户是同一件事（我没看出你想做哪件事）。
enum AssistantPickOutcome: Equatable, Sendable {
    /// 选出来了，且它真的在候选集里。
    case picked(String)
    /// 模型答了，但答的**不在候选里**（代码侧那道「再验一次」挡下来的）。
    case outOfSet(String)
    /// 那一跳**抛了**（安全分类器拒答 / `guardrailViolation` / 模型不可用）。
    case failed(String)
    /// 候选集本身是空的（代码侧收窄之后一条都不剩）。
    case noCandidate

    var key: String? {
        if case .picked(let value) = self { return value }
        return nil
    }

    /// 评测台报告里那一格。⛔ 生产不读它。
    var label: String {
        switch self {
        case .picked(let value):   return value
        case .outOfSet(let value): return "<oos:\(value)>"
        case .failed(let tag):     return "<err:\(tag)>"
        case .noCandidate:         return "<none>"
        }
    }
}

enum AssistantModelOptions {
    /// 温度 0：抽取/分类任务要可复现（P1 实测同 prompt 5 次逐字节一致）。
    static let temperature: Double = 0

    /// 必设响应上限。R-A 的 P3（AFM 2、旧宽 schema）第 5 轮撑爆 4096，属于历史测量。
    /// 当前 AFM 3 P3（golden/P3.txt）5/5 EQUIVALENT；Core 为 3B / 4096，
    /// Core Advanced 为 20B / 8192；该档 T5(e) 单跳 in+out 实测最大 879 token。
    /// 这些上下文测量不改变本处 160 token 响应上限。
    static let maxResponseTokens: Int = 160

    static var standard: GenerationOptions {
        GenerationOptions(temperature: temperature, maximumResponseTokens: maxResponseTokens)
    }
}

// MARK: - 3. 判据（纯函数，零模型 —— 穷举测试钉在这一层）

/// 路由的**全部代码侧判据**。三张表 + 一条金额句式，都是纯函数。
///
/// ⚠️ 这三张表本身就是判据：改一个词，评测台 P5 的分数就变 —— 改了要重录 golden。
enum AssistantRouterRules {

    // MARK: 域内词表（闸门 ①）

    /// 「这句话在说记账这件事」的**词表**。命中即域内。
    ///
    /// ⚠️⚠️ **收词标准只有一条：这个词单独出现时，句子几乎不可能与这个 App 无关。**
    /// 所以「今天」「多少」「怎么」这类通用词⛔ 一个都不许进 —— 它们会把
    /// 「今天天气怎么样」放进来，而那正是这道闸门存在的唯一理由。
    ///
    /// ⚠️ **动词标记（`verbMarkers`）不开这道闸**：那张表里有「怎么」「改成」「多少」
    /// 这类通用词，靠它开闸等于闸门形同虚设（「今天天气**怎么**样」会被 teach 放进来）。
    /// 动词标记只投票、不开门 —— ⭐ 这是本轮设计里最容易写错的一处，⛔ 别合并这两张表。
    /// 于是「那笔」「的账」这类**账本单位词**必须在这张表里各留一份（它们既是域内信号
    /// 也是 edit 的标记），这份重复是有意的。
    /// ⭐ **中英两半（字面量）+ 四语半边（`AssistantLexiconL10n.domain`，2026-08-19 R-Q）。**
    /// ⚠️ 四语一律**追加在后**且保序去重 —— 于是「中英两半零行为改动」是结构性的，
    /// ⛔ 不是靠人眼核对出来的（碑在 `AssistantLexiconL10n.merge`）。
    static let domainLexicon: [String] =
        AssistantLexiconL10n.merge(base: domainLexiconBase, AssistantLexiconL10n.domain)

    static let domainLexiconBase: [String] = [
        // 账本本体
        "记账", "记一笔", "账本", "账单", "流水", "台账",
        "支出", "花费", "开销", "花销", "消费", "收入", "退款", "报销", "发票", "小票",
        "花了", "花掉", "付了", "买了", "充值",
        // 「问钱的话」里那几个只有账本语境才用的词（2026-08-17 评测台 dev 集补：
        // 「看看这个月的合计」「哪家店花得最多」「餐饮占比多少」三句原本被闸门误拒 ——
        // 域内被误拒比路由到错动词伤得多，它是「我明明在说记账却被顶回来」）。
        "合计", "总额", "花得", "花在", "占比",
        // 账本的**单位与指代**（「那笔」「的账」这类词单独出现时也只可能在说账）
        "一笔", "那笔", "这笔", "上一笔", "几笔", "笔账", "条账", "的账", "记错", "记成",
        // 设置面
        "预算", "币种", "货币", "汇率", "主币种", "本位币",
        "语言", "界面", "分类", "规则", "周期账", "订阅", "发薪", "月周期", "账期",
        "导出", "导入", "备份", "小组件", "widget", "app 锁", "app锁", "应用锁", "解锁", "宽限",
        // ⭐ widget 柱子粒度（2026-09-02 ④）。「小组件 / widget」早在上一行，
        //    补的是**不带「小」的两种说法** —— 实跑「主屏柱子换成按月」`domain=false`
        //    （「主屏」「柱子」两个词一个都不在这张表里），而那是一句明确在说这个功能的话。
        //    ⛔ 裸的「柱子」/「主屏」不收：前者在「这几根柱子哪根最高」里同样在（一句看图的话），
        //    后者在「把主屏调亮一点」里同样在（不是这个 App 的事）。收的是**复合词**。
        "主屏柱子", "组件柱子",
        // 页面/功能名（用户会直接叫它们）
        "极速记账", "smart ledger", "分析页", "回顾", "日历", "教程", "商户",
        "paylog",
        // ⭐ 模块（2026-08-18 R-G）。⚠️ 收的是**模块这件事本身**的说法与**模块名**，
        //    ⛔ 不收「打开」「功能」这类通用词（「打开微信」不该进这个 App 的域内）。
        //    ⚠️ 中英两半一起收 —— 这条纪律已经翻过三次车（R-C/R-D/R-F 各一次）。
        "模块", "年化", "固定支出", "aa 制", "分账", "存钱目标", "人情往来", "份子钱",
        "module", "modules", "annualised", "annualized", "fixed costs",
        // ⚠️⚠️ **模块名必须逐个进这张表**（2026-08-18 R-H 补，形状与「中英不对称」那三次
        //    复发同构）：「打开 AA 计算器」里一个域内词都没有 —— 「aa 制」归一化成
        //    `aa制`，与 `aa计算器` 对不上；句子里也没有金额。于是它**当场被判成域外**，
        //    屏幕上写着「这句话不在记账这件事里」，而那是一个 App 里真实存在的功能名。
        //    ⛔ 别指望「模块」两个字兜底：用户说的是模块的**名字**，不是「模块」这个词。
        //    ⚠️ 每转正一个模块就往这里加它的中英两个名字（⛔ 只加中文是第四次复发）。
        "aa 计算器", "次数统计", "split calculator", "tally",
        // ⚠️ **承载页的名字也要收**（2026-08-18 R-J）：模块那一段从设置页升级成了
        //    「功能库」页，而用户读到的就是这四个字 —— 他问「功能库在哪」时，
        //    句子里一个域内词都没有（「功能」是**刻意**没收的通用词，见上一段），
        //    于是当场被判成域外。这与 R-H 那次（「打开 AA 计算器」被判域外）同构。
        //    ⛔ 别指望「模块」兜底：用户说的是他在屏幕上看到的那个名字。
        "功能库", "feature library",
        // ⭐⭐ 波 5（2026-09-02）。⚠️ 这是「新功能名/新说法必须进这张表」那条纪律的
        //    第 N 次执行 —— 补之前实跑（零模型）：「次数卡只数咖啡和奶茶」`domain=false`
        //    ⇒ 屏幕上写着「这句话不在记账这件事里」，而次数卡就长在分析页上。
        //  · 「次数卡」/「tally card」—— 用户在屏幕上读到的是那张卡的标题
        //    （模块名是「次数统计」，早在上面那一组里，但**卡**他会叫「次数卡」）。
        //  · 「分析页」早在上面「页面/功能名」那一组里；「回顾」「账单」同样早在。
        //    ⇒ 导航那一族**一个新域内词都不用加**（⭐ 这正是「⛔ 别顺手加词」的样子）。
        "次数卡", "tally card",
        // ⭐ 分析那一面的**英文名**（B5-01）。⚠️ 中文那半的「分析页」早在上面
        //    「页面/功能名」那一组里，而英文半边**一条都没有** —— 这正是
        //    「中英两张表不对称」那个形状的第 N 次复发（本仓已复发七次）。
        //    ⛔ **裸的 `analysis` 不收**（那是英语里再普通不过的名词），
        //    收的是**带冠词/带 Tab 名**的词组 —— 判据逐字照 `review` 那条
        //    （同样是屏幕上的真功能名，同样只收 `monthly review` 这类词组）。
        "的分析", "看分析", "切到分析", "跳到分析",
        "the analysis", "analysis tab", "analysis page",
        // ⭐ 回顾那一面的**英文名**（B5-01）。⚠️ 中文那半的裸「回顾」从 R-C 起就在
        //    这张表里（那是**中文**里只可能指这件事的词），而英文半边**一条都没有**
        //    —— 实跑（补之前）「open the review for this month」`domain=false`。
        //    ⛔ **裸的 `review` 不收**：那正是收账批为「往来」那一族写下的先例
        //    （屏幕上的真功能名，仍然只收 `monthly review` 这类词组）。
        // ⚠️⚠️ **⛔ 裸的 `the review` 不收**（本波实跑当场撞到）：
        //    「did you see the review of that restaurant」是**域外哨兵语料里的一句**，
        //    而它逐字含着 `the review of` ⇒ 收了它整句进域内。
        //    ⇒ 收的是**带方向/带对象**的那几条（`the review for` / `open the review` /
        //    `show me the review`），⛔ 不是那个名词本身。
        //    ⚠️ `monthly review` / `weekly review` / `yearly review` 三条**早就在这张表里**
        //    （波 1 补的 review 一族）—— ⛔ 别再写一遍：`domainLexicon` 是保序去重的，
        //    重复词会被 `AssistantRouterTests` 当场判红（本波真的红过一次）。
        //    ⚠️⚠️ **2026-09-02 收账批补的三条**（`take me to` / `go to` / `switch to`）：
        //    能力表里这三条从本波第一版起就在，而域内表里没有 ⇒ 一句光秃秃的
        //    「take me to the review」**实跑 `domain=false`、整句被顶回去**，
        //    那三条标记在裸句上是**空转**的（带月份的句子才靠 `the review for` 过闸）。
        //    ⇒ 一条标记进了能力表就必须有一条能让它过域闸的路，⛔ 否则它是死词
        //    ——「域内闸门缺词 = 整句被判域外」这条纪律本仓已复发十一次。
        //    ⚠️ 三条都**带方向**，逐字满足上面那条收词标准；域外哨兵那一句
        //    「did you see the review of that restaurant」一条都不含。
        "the review for", "open the review", "show me the review", "review tab",
        "take me to the review", "go to the review", "switch to the review",
        // ⭐⭐ **W2 补的六个词，每一个都是评测台当场打出来的域内误拒**（2026-08-19）。
        //    这是「新功能名/新说法必须进这张表」那条纪律的**第六次**执行，
        //    形状与 R-H（「打开 AA 计算器」）/ R-J（「功能库在哪」）/ R-K（「糊一下金额」）逐字相同。
        //  · 「房租」/「rent」—— **最常见的那条周期账的名字**。「确认一下房租这期」与
        //    「log the rent for this month」此前**整句被判域外**（实测 A=outOfScope），
        //    屏幕上写着「这句话不在记账这件事里」，而那是这个 App 每月都要做一次的动作。
        //    ⚠️ 收的是账单的**名字**，与「模块名必须逐个进表」同一条判据。
        //  · 「到期」—— 账单页那条到期横幅上印的就是这两个字。
        //  · 「都算」/「都归」/「归到」—— 「以后 X 都算/都归到 Y」这个**规则句式**的连接词。
        //    ⛔ 别指望「规则」两个字兜底：用户嘴里的规则句**从不出现「规则」这个词**
        //    （P5 实测：「以后星巴克都算餐饮，之前的也一起改」域内词零命中）。
        //  · 「一起改」—— 「之前的也一起改」那一族（它同时服务「改」动词的批量句）。
        //    ⚠️ 六个词逐个对着**全部语料**查过：语料里没有一句 `outOfScope` 会被它们放进来。
        //    ⚠️⚠️ **但这句话只对语料成立，⛔ 不是「裸的 `rent` 干净」**（2026-09-02 收账批
        //    实跑照出来的**存量**泄漏，写在这里免得下次又被当成新洞）：这张表按子串认，
        //    而 `different` / `parent` / `current` / `apparent` 里都夹着 `rent`；
        //    德语的「mit and-eren t-eilen」归一化删空白之后同样夹着它
        //    （实跑：「ich möchte das mit anderen teilen」domain=true）。
        //    与 `Asda` 夹着 `as`、`Europa` 夹着 `euro`、`important` 夹着 `import` 是**同一个坑**。
        //    ✅ **已修（afef1026，2026-09-05 审计批）**：走的是上面说的第一条路 —— 这张表的拉丁单词改按
        //    **词边界**认（≤ 4 个字母的短词两侧都要边界，碑在 `hasDomainWord`），`rent` 不再从
        //    different / parent / current 里截出来；德语那句改后零命中（B069 核实，2026-10-13 零模型复跑）。
        //    读者：`DomainWordBoundaryTests`（parent / different / current → 域外；「rent is due」→ 域内）。
        //    （本段上面几行是收账批当时的病例记录，留作历史；这里原来写的「本批没修、单开一条」已过时。）
        "房租", "rent", "到期", "都算", "都归", "归到", "一起改",
        // ⚠️ R-I 转正的两个模块。中文名早在上面那一组里（「存钱目标」「人情往来」
        //    「份子钱」），这里补的是**英文那一半** —— 只加中文正是这条纪律
        //    第四次复发的形状（R-C/R-D/R-F/R-H 各一次）。
        "savings goal", "savings", "gifts", "favours", "favors",
        // ⭐⭐ **英文那一半是必需品，不是锦上添花**（2026-08-17 模拟器实测补）：
        // 这个 App 的目标用户是英国/德国/瑞士，界面有六种语言，而中文词表对
        // "set my monthly budget to 2000" 一个词都不认识 —— 那句话当场被判成域外，
        // 屏幕上写着「这句话不在记账这件事里」。⛔ 那是产品级 bug，不是召回问题。
        // ⚠️ Mac 评测台的语料当时全是中文，**结构上看不见这个洞** —— 语料的语言覆盖
        // 本身就是判据的一部分（intent-route.json 已补英文句）。
        "ledger", "budget", "currency", "category", "categories", "rule", "rules",
        // ⚠️ "widget" 已在上面那组里（中文那半也用得到这个词），⛔ 别再列一次 ——
        //    `AssistantRouterTableTests.domainLexiconIsWellFormed` 真的红过一次。
        "recurring", "subscription", "export", "backup",
        // ⚠️⚠️ **裸的 `import` 已于 2026-09-01 波 2 撤下**（它在这张表里从 R-C 起就在）：
        //    `important` 里正夹着它 —— 「that is important to me」此前是**域内**。
        //    这与 `Asda` 夹着 `as`、`Europa` 夹着 `euro`、`quid` 夹着 `liquid` 是**同一个坑**，
        //    只是这一条活了更久（本波给导入立能力时，写反向哨兵才把它照出来）。
        //    ⛔ 别把它加回来：收的是词组，而「import my backup」「importing」这几种
        //    真实说法一条都没丢（导入那一族的中文半边「导入 / 导进来」照旧是裸词 ——
        //    中文里没有一个常用词夹着「导入」）。
        //    ⚠️ 西语的 `importe`（金额）**不受影响**：它在 es 那半边自己有一条。
        "import my", "import the", "import that", "import backup", "importing", "imported",
        "app lock", "language", "payday", "spent", "spend", "expense", "expenses",
        "receipt", "refund", "transaction", "merchant", "tutorial", "analysis",
        // ⚠️ 2026-08-18 R-D 补：中文那半有「买了 / 付了 / 消费」，英文那半只有 spend/spent ——
        //    于是「When did I last buy coffee at Starbucks」（一句再普通不过的查账）
        //    **当场被判成域外**（评测台 P5 实测，域内误拒 1/70）。这是 R-C 那条
        //    「英文那一半是必需品」的第二次复发，形状一模一样：中英两张表不对称。
        //    ⛔ 加词的标准没有放松 —— 这五个词是上面中文那组的**直译**，
        //    不是「让分数好看」凭空加的通用词。
        "buy", "bought", "paid", "purchase", "purchased",
        // ⭐ 2026-09-05：拉丁短词改判两侧词边界之后（碑在 `hasDomainWord`），`buy` 不再
        //    盖住 buying、`paid` 不再盖住 unpaid、`blur` 不再盖住 blurring、`claimed` 的
        //    词首边界挡掉了 unclaimed —— 这四个都是真的账本说法，逐个补回。
        "buying", "unpaid", "blurring", "unclaimed",
        // 账本单位词的英文半边（对应中文那一组「一笔/那笔/的账」）——
        // ⚠️ 漏了它，「Change that entry to 68」会被判成域外（模拟器实测撞到过）。
        "entry", "entries",
        // ⭐ 显示变体两族（2026-08-18 R-K）。⚠️ 这是「新功能名必须进这张表」这条纪律的
        //    第 N 次执行（R-H 的 AA 计算器、R-J 的功能库都是同一个形状）：
        //    「不要模糊金额了」「Stop blurring the amounts」里**一个既有域内词都没有** ——
        //    「金额」这个最像账本的词此前竟然不在表里（表里有「合计/总额/花了」，
        //    偏偏漏了「金额」），于是这两句会当场被判成域外。
        //    ⛔ 别只加中文（那是第五次复发的形状）—— 中英同批加。
        //    ⚠️ 收词标准没放松：这五对全是**账本名词**或**这个 App 的功能名**，
        //    ⛔ 没有为了让分数好看凭空加通用词（「排列」「显示」这类一律不收）。
        "金额", "模糊", "紧凑", "行距", "密度",
        "amount", "blur", "compact", "density",
        // ⭐⭐ **≈ 符号与刷卡记账回执两颗开关的门面句**（2026-08-31 补，这条纪律的**第 8 次**
        //    执行，形状与 §7-工程-19（billing period）逐字相同）。两批开关都往
        //    `AssistantCapabilityMatcher` 加了标记却**一个词都没往这张表加** ——
        //    而那张表要等动词判成 `configure` 之后才查，域闸（`decideWithEvidence` 的
        //    `guard evidence.domainSignal || evidence.tagVerb != nil`）在更前面就把整句
        //    顶回去了。⛔ 别拿「能力表里有啊」当反证（两张表的分工见本表开头那段碑）。
        //    补之前实测：「关掉回执」「不要约等号了」「turn off the card-tap confirmation」
        //    「ohne Bestätigung nach dem Bezahlen」一律 `outOfScope`，屏幕上写着
        //    「这句话不在记账这件事里」—— 而它们是这两颗开关自己的门面句。
        //  · 「回执」/「刷完卡」—— 这颗开关的**功能名词**与它的时点说法。
        //    ⚠️「刷卡回执」「记账回执」⛔ **不再单列**：域内词按子串认，「回执」已经吃下它们
        //      （同「借给」不重列那条）。
        //    ⛔ **裸的「刷卡」「提醒」「确认」「横幅」一个不收**：它们是支付动作与通用词，
        //      不是这个 App 的功能名 —— 收了就是把闸门拆了。
        //  · 「约等」/「≈」—— ≈ 符号那颗开关（2026-08-31 ②）漏的同一个洞，一次补两批。
        //  · 英文那半**一律走词组**：⛔ **裸的 `confirmation` 不收** —— 实测它会把
        //    「send me a confirmation email for the hotel」「did you get the confirmation
        //    for my flight」放进域内，不满足本表「这个词单独出现时，句子几乎不可能与这个
        //    App 无关」那条收词标准（反向哨兵钉在 `AssistantLexiconRegressionTests`）。
        //    ⚠️ `receipt` 早在上面那组里（`:188` 那行），⛔ 别再列一次 ——
        //      `domainLexiconIsWellFormed` 的去重断言真的红过。
        //    ⚠️ `card tap` 与 `card-tap` 两种写法都要：`normalize` 只删空白**不删连字符**。
        "回执", "刷完卡", "约等",
        "card tap", "card-tap", "tap confirmation", "payment confirmation",
        "confirmation after", "card payment", "pay by card", "≈",
        // ⭐⭐ R-M0 三个新模块（2026-08-18）。⚠️ 这是「新模块名必须进这张表」这条纪律的
        //    第 N 次执行，形状与 R-H（「打开 AA 计算器」被判域外）逐字相同：
        //    「打开报销账」里**一个既有域内词都没有** —— 表里有「报销」（那是 R-C 就收的
        //    支出侧名词），但没有「报销账」；「打开借出借入」「打开储值卡」更是一个都没有。
        //    ⛔ 别指望「模块」两个字兜底：用户说的是模块的**名字**。
        // ⚠️ **中英同批加**（只加中文是这条纪律第六次复发的形状）。
        // ⚠️ 收词标准没放松：下面每一个都是**这个 App 的功能名**或**账本名词**，
        //    ⛔ 没有为了让分数好看凭空加通用词。
        // >>> MODULE:expenseClaims —— 功能分组索引
        "报销账", "垫付", "回款", "expense claim", "expense claims", "reimburse",
        // ⭐ R-M1 补三个英文形态。⚠️ 这是「中英不对称」那条纪律的第 N 次执行：
        //    「how much have I not **claimed back** yet」（报销这件事最普通的英文问句）
        //    里一个既有域内词都没有 —— "expense claim" 这个**词组**匹配不上它，
        //    而中文那半有「回款」兜着。⛔ 别只加中文（那是第六次复发的形状）。
        // ⚠️ 收的是 `claimed` / `claiming` / `claim back` 而**不是裸的 `claim`**：
        //    域内词按**子串**认（见上面 `isInDomain`），裸 claim 会把「disclaimer」
        //    这类词一起开闸 —— 域内信号宁可漏、不可滥。
        "claimed", "claiming", "claim back",
        // ⚠️ 2026-09-06 实跑补：`reimbursable` = reimburs + **able**，
        //    而表里那条是 `reimburse` = reimburs + **e** ⇒ 结构上不是子串，
        //    「mark them as not reimbursable, all the Uber ones」整句域外。
        //    ⛔ 别改成裸的 `reimburs`（那是把词边界纪律换成前缀匹配）。
        "reimbursable", "reimbursement",
        // <<< MODULE:expenseClaims
        // >>> MODULE:iouLedger —— 功能分组索引
        "借出借入", "借还款", "欠我", "我欠", "打欠条",
        // ⚠️ `ious` 单列（2026-09-05）：`iou` 是短词、判两侧词边界（碑在 `hasDomainWord`），
        //    「turn off IOUs」此前靠子串白拿 —— 949 句既有语料实跑翻掉的两句之一。
        "iou", "ious", "lending", "borrowing", "lent", "owes me",
        // ⭐ R-M2 补三对。判据没放松：三个都是**这本账里的动作说法**，
        //   ⛔ 不是为了让分数好看凑的通用词。
        //   ⚠️ ⛔ **裸的「借」/「还」一个都不许进**：「借书」「还有」会把一大片
        //      正常句子判成域内（同 `mentionsLoan` 那条收词标准，两处逐字同一条）。
        //   ⚠️ 中英同批加（只加中文是这条纪律第六次复发的形状）。
        "借给", "还我", "结清",
        "paid me back", "owe you", "settle up",
        // ⭐ 2026-09-08 盲写 dev（prior-steals）：借出**有没有还**的问句（「小张那五百还了没有」此前只靠短句形状过闸，
        //    而句尾的是非问不再算短句）—— 动词表不开闸，这一族要在这里有一票。⛔ 「有没有还」不进（「有没有还书」）。
        //    ⚠️ 已知代价：「书还了吗」也会开闸（落一张答非所问的查账卡）；反方向是「老王那 300 还了吗」整句被顶回去。
        //    英文半边（`sent me back` / `transferred me back`）走 `spendingActivityWords` 的数字合取，⛔ 不裸收
        //    （「he sent me back the wrong size」没有数字，闸不开）。
        "还了没", "还了吗", "还清了",
        // <<< MODULE:iouLedger
        // >>> MODULE:storedValue —— 功能分组索引
        "储值卡", "储值", "次卡", "会员卡", "充卡",
        "stored value", "stored-value", "prepaid", "top up", "topped up",
        // ⭐ R-M3 补两对（2026-08-18）。⚠️「充值」本身早就在上面那组支出侧名词里
        //    （`:121`），⛔ 别再列一次 —— `domainLexiconIsWellFormed` 真的红过一次。
        //    这两对补的是它够不到的说法：「礼品卡还剩多少」「预付卡在哪儿」里
        //    **一个既有域内词都没有**，会当场被判成域外（同 R-H「打开 AA 计算器」那次）。
        //    ⚠️ 中英同批加（只加中文是这条纪律第六次复发的形状）。
        "礼品卡", "预付卡",
        "gift card", "prepaid card",
        // ⭐ B068（2026-10-13，§7-63 的助手半边）：「课时卡 / 课时包」。R-T 之后课时卡就做在储值卡那一页
        //   （界面英文名 class pass，`ModuleRegistry` 储值卡那条的说明文案），功能目录那半 1be493dc（U12）
        //   早收了这两个词，助手的域闸一直没收 ⇒ 补词前零模型实测（`trace --no-model` @ 2cc6bc70）：
        //   「课时卡怎么记」「课时包怎么记」「课时卡在哪」「打开课时卡」「how do I track a class pass」
        //   一律 outOfScope，而「储值卡怎么记」「次卡怎么记」是 teach。
        //   ⛔ 不收裸的「课时」（「上课时」会撞）、⛔ 不收「节课」（「这节课」会撞）—— 与 U12 同一口径。
        //   ⚠️ 英文两条走**词边界**（`domainWordBoundedPhrases`，碑在那张表上）：多词条目默认按归一化子串认，
        //   「my class passed the exam」「first class passengers」会被它开闸。
        //   ⚠️ 四语半边（carte de séances / Mehrfachkarte / bono de sesiones / cartão de sessões，取自 App 自己的
        //   四语界面）同批进 `AssistantLexiconL10n.domain`，与四语的储值卡名（carte prépayée …）同一档：开闸之后
        //   问路落 teach，但功能目录的关键词只有中英 ⇒ 四语问路卡拿不到条目（与四语「carte prépayée」今天同一个落点）。
        "课时卡", "课时包",
        "class pass", "class passes",
        // <<< MODULE:storedValue
        // ⭐ R-M4 存钱真存入（spec §5.1-④ 存钱那一格：「存钱目标」「savings goal」
        //    早在表里，这里补的是**档位词**）。⚠️ 中英同批加（第六次复发的形状）。
        //    ⛔ 不收裸的「存」（「存在」「保存」会把一大片正常句子开闸）；
        //    「存入」是档位名（`LedgerKindLabel`），"put aside" 是它的英文说法。
        //    ⚠️ `aside` 单独也收（评测台 P5 dev 打出来的）：「put 300 aside」里
        //    数字把词组劈开，`putaside` 子串匹配不上 —— 而对一个记账助手说的
        //    英文句子里，`aside` 几乎只出现在 put/set X aside 这一种构造里。
        "存入", "put aside", "set aside", "aside",
        // ⭐ R-M4 档位动词一族（评测台 P5 dev：「健身卡充了 500」整句没有一个域内词，
        //   当场被判域外）。判据与「花了/买了/付了」那组逐字同族 —— 都是记账动词；
        //   英文那半（topped up / put aside / lent）已在各模块行里。
        //   ⛔ 裸「充」「存」「垫」「借」一个不收（充电/存在/床垫/借书）。
        //   ⚠️「借给」不在这里 —— iou 围栏早收了（词表无重复是有测试钉着的）。
        "充了", "存了", "垫了",
        // ⭐ R-M4 账户改名（评测台 P5 dev：「把健身卡改名成健身年卡」没有一个域内词）。
        //   收「改名成/改名为」两段构造而不是裸「改名」——后者会把「给游戏角色改名」
        //   这类闲聊开闸。`rename` 在这个 App 的聊天框里几乎只指分类/卡/商户。
        //   ⚠️ `owe me` 补的是与 `owes me` 的形态对称（查动词的 kindMarkers 两种都收，
        //   两张表不该各自漂移）。
        "改名成", "改名为", "rename", "owe me",
        // ⭐⭐ §7-工程-19（2026-08-19 R-Q 修）：**英文半边缺「账单周期」一族**。
        //    R-O 的 held-out 语料打出来的 —— 「change my billing period」里
        //    **一个域内词都没有**（中文半边有「月周期 / 账单周期 / 账期 / 发薪」，
        //    英文半边只有 `payday`），于是一句最普通的英国话被答成
        //    「That isn't about your ledger」。这是「中英两张表不对称」第 7 次复发。
        //    ⚠️ `AssistantCapabilityMatcher` 里**早就有** `billing period` —— 但那张表
        //    要等动词判成 `configure` 之后才查，而域闸在更前面就把整句顶回去了。
        //    ⛔ 别拿「表里有啊」当反证（两张表的分工见本表开头那段碑）。
        //    ⛔ **裸的 `cycle` 不收**：`bicycle` / `motorcycle` 里夹着它。
        //    ⚠️ 本轮用**新语料**验（`en-cfg-billing-*`），⛔ 没碰 R-O 那段 held-out。
        "billing period", "billing cycle", "month cycle", "pay cycle", "pay day",
        "statement period",
        // ⭐⭐ **波 1 的门面句**（2026-09-01，`docs/ai-coverage-blueprint-2026-09-01.md` §3 波1 表）。
        //    这是「新功能名 / 新说法必须进这张表」那条纪律的**第 9 次**执行 ——
        //    补之前逐句实测（本机 `AssistantRouterRules.decide`，零模型）：
        //    「你能做什么」「你刚才都替我改了什么」「把诊断记录清了」
        //    「把快捷指令链接恢复成官方的」一律 `outOfScope`，屏幕上写着
        //    「这句话不在记账这件事里」—— 而它们全是这个 App 自己的动作。
        //    ⛔ 别拿「能力表里有啊」当反证：那张表要等动词判成 `configure` 之后才查，
        //    域闸在更前面就把整句顶回去了（同 §7-工程-19 那次）。
        //
        //  · 「能做什么」一族 —— ⭐ 它问的是**这个助手**，而助手就是这个 App。
        //    ⛔ 裸的「做什么」不收（「今天做什么好」）：收的是带主语的那两种说法。
        //  · 「替我改」—— ⛔ 裸的「改」一个不收（那是所有动词共用的动词）。
        //  · 「诊断信息 / 诊断记录」—— ⛔ **裸的「诊断」不收**：它在中文里首先是医学词。
        //    英文那半收 `diagnostics`（复数形，这个 App 设置页那一行的名字）。
        //  · 「快捷指令」—— iOS 那个 App 的名字；在一个记账助手的输入框里，
        //    它只可能指极速记账那条链路（同「小组件 / widget」早就收着的判据）。
        //  · 「短评」—— 月回顾结尾那一句的功能名。⛔ 裸的「评论」不收。
        "你能做什么", "能做什么", "会做什么", "能帮我做什么", "能做哪些",
        "替我改", "改过什么", "改了什么",
        "诊断信息", "诊断记录", "快捷指令", "短评",
        "what can you do", "what can this app do", "what can you help",
        "what did you change", "what have you changed", "what you changed",
        "diagnostics", "shortcut link", "official link", "ai remark",
        // ⭐⭐ **这条纪律的第 10 次执行**（2026-09-01 波 1 收尾修）。波 1 那一批
        //    往域内表补的是「你能做什么 / 替我改 / 诊断 / 快捷指令 / 短评」，
        //    漏了**同一批交付的另外两族**，两族都是本机实跑打出来的 `outOfScope`：
        //
        //  · **读设置的「无话题词」那一档**（B1-02）。`settingsRead` 的 `required: false`
        //    刻意留出「缺话题 = 把全部读一遍」这条路，可它的门面句里一个域内词都没有 ——
        //    实跑：「我的设置」「查一下设置」「看一下设置」「设的是多少」「现在设的是」
        //    「what are my settings」「show me my settings」以及四语那四条**一律 outOfScope**。
        //    ⛔ **裸的「设置」一个不收**：它在中文里首先是通用动词（「帮我设置一个闹钟」）；
        //    ⛔ **裸的 `settings` / `the settings` 也不收**：「change the settings on my camera」
        //       会当场开闸。⇒ 收的是**带主语/动作的词组**（收词标准一寸没放松）。
        //    ⛔ **`it set to` 一个字都不许进**：「is it set to rain tomorrow」正含着它 ——
        //       那两句是**回指句**（"it" 指前一轮），本来就该走 `AssistantThread` 的跟进面。
        //    ⚠️ 「我的设置在哪」仍然落**问路卡**（teach 的「在哪」命中即定案）——
        //       那是对的：问路卡把人带到设置页。
        "我的设置", "查一下设置", "看一下设置", "看看设置", "设的是多少", "现在设的是",
        "my settings",
        //  · **再弹一次回顾的英文半边**（B1-08）。中文有「回顾」（就在上面那组页面名里）、
        //    四语有 `rétrospective` / `rückblick` / `resumen` / `retrospetiva`，
        //    **只有英文那半一个词都没有** —— 「中英两张表不对称」这个形状的第 N 次复发。
        //    实跑：「show me the review again」「mark the review as unread」
        //    「bring back the monthly review」「unread review」**一律 outOfScope**。
        //    ⛔ **裸的 `review` 不收**：「did you see the review of that restaurant」
        //       「my code review is at 3」都含着它，不满足「这个词单独出现时句子几乎
        //       不可能与这个 App 无关」那条收词标准。⇒ 收的是**词组**。
        "monthly review", "weekly review", "yearly review",
        "review again", "unread review", "review as unread",
        // ⭐⭐ **波 2 的门面句**（2026-09-01，`docs/ai-coverage-blueprint-2026-09-01.md` §3 波2 表）。
        //    这是「新功能名 / 新说法必须进这张表」那条纪律的**第 11 次**执行 ——
        //    补之前逐句实跑（本机 `AssistantRouterRules.decide`，零模型）：
        //    「把往来这一块打开」「跳过这个月的健身房」「turn off pockets」
        //    一律 `outOfScope`，屏幕上写着「这句话不在记账这件事里」。
        //
        //  · **四张概念卡里那两张多成员卡的名字**（「口袋」/「往来」，2026-09-01 P3 起
        //    它们同时是钱包页那两个区头 + 功能库页那两张卡的名字）。
        //    ⚠️ 收词标准与「功能库」那条逐字同源：**用户说的是他在屏幕上看到的那个名字**。
        //    ⚠️ 「人情往来」早就在表里，而域内词按**子串**认 ⇒ 「往来」是它的超集 ——
        //    ⛔ 但不许因此把「人情往来」删掉：那一条同时是模块名（`capModuleEnable`
        //    与本表各有各的读者），删了会让下一个人以为模块名不必进表。
        //    ⚠️ 已知代价（接受）：「把手机放口袋里」这类句子会过闸 —— 落点是一次
        //    答非所问的卡片（看得见、点一下就走），而反方向的落点是
        //    「我明明在说这个 App 的一块功能却被顶回来」。
        //    ⚠️⚠️ **卡名进表要过第二关：碰撞关**（2026-09-02 收账批补；本波当初漏了）。
        //    收词标准从来是**两条**：① 用户说的是他在屏幕上看到的那个名字；
        //    ② 这个词单独出现时句子几乎不可能与这个 App 无关。「回顾 / review」
        //    是最贴的先例 —— 它同样是屏幕上的真功能名，上面那段仍然写着
        //    ⛔ 裸的 `review` 不收，改收 `monthly review` / `review again` 这些词组。
        //    ⇒ 「往来」那一侧的**六语裸串**（`with others` / `avec les autres` /
        //    `mit anderen` / `con otros` / `com outros`）按同一把尺子换成**词组**：
        //    它们是能挂在任意动词后面的**介词短语**（share / compare / play /
        //    discuss … with others），开口比「口袋」那种名词碰撞大一个量级。
        //    实跑过的代价：「can you compare this with others」此前 domain=true
        //    且判成 `query` ⇒ 屏幕上拿一个账本数字回答一句不是账本问题的话
        //    （比「口袋」那一档的 `unclear` 摆 chips 重一档）。
        //    ⭐ 「口袋 / pockets / poches / taschen / bolsillos / bolsos」那一侧
        //    **保留**：它是名词碰撞（句型有限），代价已在上一段登记并接受。
        //    ⚠️ 收窄的代价照实记：「hide the with others part」这类中间插了词的说法会漏 ——
        //    与 `monthly review` 那一族同一条已接受的代价。
        //  · **跳过一期**（B2-05）：⛔ **裸的「跳过」一个不收**（「跳过这一步」里也在），
        //    收的是**动作 + 对象**的词组。英文那半同理（⛔ 不收裸的 `skip`）。
        //  · **报税那一族**（B2-08）：⛔ **裸的 `tax` 不收** —— `taxi` 里正夹着它
        //    （与 `Asda` 夹着 `as`、`Europa` 夹着 `euro` 是同一个坑）。收的是词组。
        //  · 导入（B2-07）与导出的域内词**早就在表里**（「导入 / 备份 / import / backup」）
        //    ⇒ 本批一个都不用补，⛔ 别顺手再列一遍（`domainLexiconIsWellFormed` 的
        //    去重断言真的红过）。
        "往来", "口袋",
        "跳过这期", "跳过这一期", "跳过这个月", "这期跳过", "这个月跳过", "这期不用记",
        "报税", "税务", "税年",
        "pockets",
        "turn on with others", "turn off with others",
        "hide with others", "show with others",
        "with others section", "with others card", "with others group",
        "skip this month", "skip this period", "skip the rent", "skip this one",
        "tax year", "tax return", "tax-relevant", "for tax",
        // ⭐⭐ **波 3 的门面句**（2026-09-02，蓝图 §3 波3 表）。这是「新说法必须进这张表」
        //    那条纪律的**第 12 次**执行 —— 补之前逐句本机实跑（零模型）：
        //    「加一句备注：和小王 AA 的」「这顿是 AA 的，标一下」
        //    「把那批没卡名的归到健身卡」「给小张随了 800 的份子」
        //    「在曼谷刷了 1200 泰铢」一律 `outOfScope`。
        //
        //  · **备注**（B3-01）—— 它是记账表单上那一格的**名字**（同「金额」那条判据）。
        //    ⛔ **英文裸的 `note` 不收**：`notebook` / `noted` / `denote` 里都夹着它，
        //    而域内表按子串认 ⇒ 收词组。
        //    ⚠️ 已知代价（接受）：「帮这个文件加个备注」会过闸 —— 落点是一张 chips 卡
        //    （看得见、点一下就走），而反方向是「我明明在给这一笔写备注却被顶回来」。
        //  · **AA / 分摊**（B2 那一族的名字早在表里的是「aa 制」「分账」，⛔ 但
        //    「这顿是 AA 的」归一化成 `这顿是aa的`，与 `aa制` 对不上）——
        //    ⛔ **裸的 `aa` 不收**（`Haagen-Dazs` / `Saab` 归一化后都夹着它），
        //    ⛔ **裸的「共享」也不收**（「共享单车」——同 `splitMarkers` 那块碑）。
        //  · **人情那一族的说法**（B3-06）：模块名「人情往来」「份子钱」早在表里，
        //    可「给小张随了 800 的份子」一个都不含 —— 与 R-H（「打开 AA 计算器」被判域外）
        //    逐字同构。⛔ 裸的「份子」不收（「其中一份子」），收的是「的份子 / 随份子 / 随礼」。
        //  · **没卡名那一维**（B3-04）：⛔ 裸的「没有」「no card」不收（通用词）。
        // ⭐ 2026-09-05 AI 接口审计批：**裸的 `aa` 从此收**（用户原话「…吃了100，aa」）——
        //    上面那句「⛔ 裸的 aa 不收（Haagen-Dazs / Saab 夹着它）」的前提是子串匹配；
        //    `hasDomainWord` 今天对拉丁短词判**两侧词边界**（碑在那个函数上），
        //    `haagen` / `saab` 里的 aa 两侧都贴着字母 ⇒ 结构上不再误中。
        //    ⚠️ 已知代价（接受）：「AA 电池 20」「AA meeting」会过闸 —— 落点是一张记账草稿卡
        //    （看得见、点一下就走），而反方向是「我明明在说这顿 AA 却被顶回来」。
        "aa",
        "备注", "均摊", "平摊", "分摊", "aa 的", "随礼", "随份子", "的份子",
        "没卡名", "没有卡名",
        "add a note", "with a note", "note on this", "a note saying",
        "split the bill", "go dutch", "we split", "splitting the bill",
        "wedding gift", "gift money", "without a card", "no card name",
        //  · **批量打共享标那一族**（B3-02 的改动词那一半）：⛔ **裸的「共享」不收**
        //    （「共享单车花了 5 块」是一句再普通不过的记账话，收了它每一次骑车都进域内），
        //    ⛔ 英文裸的 `shared` 更不收（`shared the photos`）。⇒ 收的是**动作 + 对象**。
        //    实跑（补之前）：「上个月所有 Nando's 都标成共享」`domain=false` ⇒ 整句域外，
        //    而它的**动词先验已经命中 `.edit`** —— 与 §7-工程-19 那次逐字同形
        //    （能力/动词表里有、域内表里没有，而域闸在更前面）。
        "标成共享", "标上共享", "标为共享", "取消共享", "不算共享",
        "as shared", "aren't shared", "no longer shared", "mark them shared",
        // ⭐⭐ **波 4 的门面句**（2026-09-02，蓝图 §3 波4 表）。这是「新说法必须进这张表」
        //    那条纪律的**第 13 次**执行 —— 补之前逐句本机实跑（零模型）：
        //    「这台冰箱保修到 2029 年 3 月」「the fridge is under warranty until March 2029」
        //    「只报回来 30，剩下算我自己花的」「把你刚才那步撤了」「undo what you just did」
        //    一律 `outOfScope`。
        //
        //  · **保修**（B4-04）—— 它是详情页那一行的**名字**（「保修至」，同「备注」那条判据）。
        //    ⭐ 这个词单独出现时，句子几乎不可能与这个 App 无关（收词标准第二关）：
        //    它是一个只在「买过的东西」上下文里出现的词。⛔ 英文的 `guarantee` 单收
        //    也成立（`guarantee` 在英语里另有「保证」义，但那种句子里不会同时有金额/商户
        //    —— 而落点是一张 chips 卡，看得见）。
        //  · **报销差额**（B4-05）—— 表里早就有裸的「报销」，但「只**报回来** 30」
        //    一个字都对不上（同「这顿是 AA 的」对不上 `aa制` 那次）。
        //    ⛔ 裸的「回来」不收（「他回来了」）；收的是「报回来 / 报销回来」。
        //  · **还款**（B4-06）—— 「欠」早在表里（借出借入那一族），实跑
        //    「老王把欠我的 300 还了」`domain=true` ⇒ **本批一个都不用补**。
        //    ⛔ 别顺手再列一遍（`domainLexiconIsWellFormed` 的去重断言真的红过）。
        //  · **撤销你刚才那步**（B4-07）—— ⛔ **裸的「撤销」/ `undo` 一个都不收**：
        //    它是「取消这张卡」「撤销我刚记的那一笔」「撤销你刚才那步」三件事共用的动词，
        //    而 `undo` 在任何一个 App 里都是通用词。⇒ 收的是**带宾语「你」**的词组。
        "保修", "保固", "质保",
        // ⭐⭐ **2026-09-05 AI 接口审计批**（报告的仓内副本在 `docs/ai-audit-2026-09-06/`，逐句实跑打出来的
        //    「判据表里有、域闸里没有」的死词与漏词；收词标准一寸没放松 —— 每一条都是账本名词短语或
        //    这个 App 里才会说的动作短语）：
        //  · 批量改账的中文说法：「所有账 / 全部记录 / 那些账 / 清空账本 / 账本清空」此前只在
        //    `LedgerEditRules.everythingMarkers` 里 ⇒ 「把所有账都删掉」「删掉全部记录」整句域外，
        //    全表删除那道三段式护栏根本没被走到；
        //  · 「随了」（人情：「今年给小张随了多少礼」）—— `verbMarkers` 早有，域闸没有；
        //  · 「取消分摊 / 这几笔 / 那几笔」—— 「这几笔取消分摊」整族；
        //  · 英文：`claim it back`（`claim back` 归一化后不含它）、`settled up`（表里只有 settle up）、
        //    `i just logged` / `just logged`、`flag them as` / `flag it as`（报销标）、`still owe`、
        //    `loaded onto` / `load onto` / `loaded my`（储值卡充值最常见的英文说法）、`put on the`（卡）。
        // ⭐ teach-oos 家族（2026-09-06 实跑）打出来的死词：目录 / 能力表 / teach 表里有、域闸里没有 ——
        //    「怎么切换成英文」「怎么看版本号」「换手机怎么迁移数据」「说明书在哪」「这个 app 怎么用」
        //    「借钱给别人怎么记」「你可以做什么」「能不能记奶茶喝了几次」一律整句域外。
        //    收词标准照旧：功能名 / 账本动作短语 / 对这个助手的自指。
        "切换成英文", "切换成中文", "换成英文", "换成中文", "切成英文", "切成中文",
        "版本号", "版本是", "换手机", "换了手机", "迁移数据", "说明书", "这个 app", "这个软件",
        "这个应用", "隐藏功能", "有什么功能", "有哪些功能", "借钱给", "借钱", "借了钱",
        "记次数", "数次数", "喝了几次", "买了几次", "去了几次",
        "你可以做什么", "可以做什么", "能干什么", "能干嘛", "能干啥", "帮助页",
        "switch to english", "switch to chinese", "switch the app", "app language", "the app to english",
        "version number", "which version", "app version", "new phone", "restore my data", "migrate my data",
        "this app", "the app work", "use this app", "use the app", "hidden features", "what features",
        "lend money", "borrow money", "lent to a friend", "money i lent",
        "how many times did i", "how many times have i", "count how many",
        "what can i ask", "what are you able to", "what all can you do", "help page", "help screen",
        "by hand", "manually", "cash payment", "log a cash", "the shortcut", "shortcuts app",
        "search bar", "search field", "search box", "搜索栏", "搜索框",
        "month starts", "start of the month", "when my month", "currencies", "multiple currencies",
        "lock the app", "face id", "bill that's due", "bills due", "wallet automation", "tap to pay",
        "hmrc", "spreadsheet", "csv", "split a bill", "split bills", "counter card", "the counter card",
        "how does the counter", "recurring entry", "recurring entries",
        // ⭐ configure 家族（2026-09-06 实跑）：设置面的口语说法 —— 域闸落空的那几族
        "繁体", "简体", "加个锁", "加锁", "上锁", "就锁", "号开始算", "开始算", "日开始", "这期按", "按实际",
        "柱状图", "记完账", "告诉我一声", "撤销上一步", "撤回上一步", "操作流水", "点评", "回顾横幅",
        "interface", "the lock", "lock immediately", "switch apps", "start my month", "start of my month",
        "calendar months", "calendar month", "cramped", "more room", "roomier", "hide the numbers", "hide the amounts",
        "unblur", "approximately", "approx symbol", "on the widget", "review banner", "bring back",
        "action log", "as a spreadsheet", "for hmrc", "revert your last",
        // 「一共多少 / 一共花了」：`hasAmountShape` 不再把「一共」的「一」当数字之后，「这个月一共多少钱」要靠
        //    域内词自己开闸。⛔ 裸「多少钱」不收（「iPhone 现在卖多少钱」「比特币现在多少钱」是问价，不是问账）。
        "一共多少", "一共花了",
        // ⭐ 盲写语料（blind-user 家族，六个人物）打出来的真实说法：粤语钱字与动词、英式俚语、口语句式
        "几多钱", "花咗", "买咗", "食咗", "用咗", "俾咗", "蚊", "点样", "几多",
        "tenner", "fiver", "a quid", "already logged", "already log", "did i log", "have i logged",
        // ⭐ 2026-09-07：加币硬币俚语（与 tenner / fiver 同一档，只可能在说钱）。
        "toonie", "loonie",
        "that last one", "the last one", "that one should", "one should be", "came out today", "direct debit",
        "put a note", "cutoff day", "cut-off day", "renewed", "renewal", "what can u do", "wants to know what i spent",
        "how much i spent", "what i spent", "花最多", "最多的是", "哪家花", "花在哪",
        "switch to german", "switch to french", "switch to spanish", "switch to portuguese", "back in chinese",
        "back in english", "in dollars now", "in euros now", "in pounds now", "retroactively",
        "所有账", "全部账", "所有记录", "全部记录", "所有交易", "那些账", "这些账", "几笔账",
        "清空账本", "账本清空", "随了", "取消分摊", "取消均摊", "这几笔", "那几笔",
        "claim it back", "settled up", "i just logged", "just logged", "logged it", "logged that",
        "flag them as", "flag it as", "flag these", "still owe",
        "loaded onto", "load onto", "loaded my", "put on the", "put onto",
        "报回来", "报销回来",
        "你刚才那步", "你刚才那一步", "撤销你刚才", "撤回你刚才", "你上一步撤",
        // ⭐⭐ **§7-工程-19 那条纪律的第 9 次复发**（2026-09-07 修 —— 中文那半欠的账）。
        //    B4-07 那一族的词组在**三张表里各写了一份**，而三份的条数对不上：补之前逐条数过，
        //    中文侧 **域内表 5 条 / 动词表 8 条 / 能力表 9 条** —— 多出来的那 4 条全是死词。
        //    本机实跑（`scripts/ailab/trace/run.sh --text "把你刚才改的撤了" --no-model`）：
        //    `outOfScope  gate[- tag=- prior=configure/你刚才改的撤 model=-]` ——
        //    **先验早就命中了**，是域闸在更前面把整句顶回去的（语料 `ed-zh-undo-you-2` 的在案
        //    期望是 configure/assistantUndoLast）。⇒ 把差额补齐，这一族三张表从此逐字相同。
        //    ⚠️ 收词标准一寸没放松：这 4 条**每一条都点着宾语「你」**（碑在下面 B4-07 那段与
        //    `verbMarkers` 里同一族）—— ⛔ 裸的「撤销」/「上一步」一个都没进来。反面对照本机实跑：
        //    「把你刚才拍的照片撤了」「你刚才做的菜真好吃」「把你改的作业交上去」照旧 `outOfScope`。
        "撤销你上一步", "你刚才改的撤", "把你改的撤", "你刚才做的撤",
        "warranty", "under warranty",
        "only paid back", "only reimbursed", "only got back",
        "undo what you just", "undo your last", "undo the last thing you",
        // ⚠️ **中英同批**（红线②）：`undo your change` 与上面中文那 4 条同病 —— 动词表
        //    （:1090）与能力表（:2115）里都有、域内表没有。实测补之前「undo your change」
        //    「can you undo your change」一律 `outOfScope`，屏幕上写着「这句话不在记账这件事里」。
        "revert what you just", "undo your change",
    ]

    /// 金额句式 ①：数字 + 钱的说法。「星巴克 32」这种**只有裸整数**的句子⛔ 不算 ——
    /// 那会把「3 加 5 等于几」一起放进来，而域内信号宁可漏、不可滥
    ///（漏了还有 `tagTable` 与模型两票兜着，滥了就是闸门失效）。
    static let currencyMarkers: [String] =
        AssistantLexiconL10n.merge(base: currencyMarkersBase, AssistantLexiconL10n.currency)

    static let currencyMarkersBase: [String] = [
        "元", "块", "钱", "镑", "欧", "美元", "日元", "港币", "人民币", "英镑", "欧元",
        "¥", "￥", "$", "£", "€",
        "pounds", "euros", "dollars", "quid",
        // ⭐ 2026-09-07 盲写 dev 批：单数 pound / dollar（「3 pound 60」「Sixty pound of diesel」—— 英式口语的
        //   pound 不变复数；此前只有复数 ⇒ 这两句 `--no-model` 整句域外）。拉丁词过整词边界（Poundland 不中）。
        "pound", "dollar",
        // ⭐⭐ **波 3 · B3-07 的域闸那一半**（2026-09-02）。
        //   ⚠️⚠️ 只扩 `LedgerQueryRules.currencyMentions` 是**不够的**：那张表服务的是
        //   「这一笔记的是哪支币种」，而一句「在曼谷刷了 1200 泰铢」里
        //   **一个域内词都没有**（「刷了」不是记账动词）⇒ 它在 `hasAmountShape`
        //   这一层就被判成域外，屏幕上写着「这句话不在记账这件事里」，
        //   模型那一跳根本不会发生。这与 R-H / R-J / W2 是同一个形状。
        //   ⛔ **裸的 ISO 码一个都不许进这张表**：这里按**归一化后的子串**认
        //   （拉丁词过词边界、但不分大小写），而 `try` / `all` / `cup` 是普通英文词 ——
        //   ⇒ 收的只有**符号**与**不与普通词同形的名字**。三支共用符号的（kr / $ / ¥）
        //   照旧不收（碑在 `extraCurrencyMentions` 的消歧策略 ①）。
        "泰铢", "澳元", "加元", "港元", "韩元", "新台币", "卢布", "台币", "澳币", "加币",
        "฿", "₽", "₩", "₹", "₺", "₪", "₫", "zł",
        "baht", "rupees", "krona", "kronor", "krone", "kroner", "zloty", "koruna",
        "forint", "ringgit", "rupiah", "shekel", "dirham", "rouble", "ruble",
        // ⚠️⚠️ **`rand` / `lira` 收的是带国名的词组，⛔ 裸词一个都不许回来**
        //   （2026-09-02 波 3 收账批实测打出来的，与上一段「裸 ISO 码不许进」同一条判据
        //    在**别名**那一侧的形态）：
        //    · 裸 `lira` 逐字是法语 lire 的简单将来时（il/elle **lira** 20 pages）；
        //    · 裸 `rand` 逐字是德语的 Rand（边缘，「der **Rand** war 20 cm」）。
        //   本机实跑（收窄之前）：这三句 `hasAmountShape` 全 `true` ⇒ 一句与账本无关的话
        //   拿到「有数字 + 有钱的说法」这个域内信号。⚠️ `ambiguousCurrencyCodes` 那张表
        //   管不到这里 —— 它判的是**全大写的 ISO 码**，别名这一半明写着不受它约束。
        //   代价如实记：土耳其/南非用户只写裸币名（不写 ₺ / ₩ 那类记号）时这一句落域外，
        //   与 `kr` / `peso` / `$` 一族收窄后的代价同档。
        "south african rand", "turkish lira",
    ]

    /// 金额句式 ②：**带小数位的数字本身**（`4.50` / `12,40` / `22.3`）。
    ///
    /// ⚠️⚠️ 2026-08-18 R-F（评测台 P5 实测，**中英不对称第三次复发**）：
    /// 「**Starbucks 4.50**」——英文用户最可能打的那一句记账话 —— 被判成域外。
    /// 病因和 R-C（"set my monthly budget to 2000"）、R-D（"When did I last buy…"）
    /// 一模一样：中文那半有别的东西兜着（「星巴克 32」靠 contentTagging 回来的
    /// `food and beverage` 开闸），英文那半一个都没有 —— 它既没有域内词、
    /// 也没有货币记号（`4.50` 后面什么都没跟），标签又是 `pricing`（不在白名单里）。
    ///
    /// ⭐ 判据是**分位**：一个带小数分位的数字本身就是「钱的形状」。
    ///  · 算术题与数量不带分位（「3 加 5 等于几」「买了 2 杯」）；
    ///  · 这与 `DraftAudit.moneyMentions` 的噪音闸门是**同一条判断**
    ///    （那边 `hasCents` 一为真就放行一个数字），两处终于同口径。
    /// ⛔ 别放宽到「有数字就算」：那正是这道闸存在的唯一理由。
    /// ⚠️ 已知残余代价（接受）：「3.5 加 5 等于几」这类**带小数的算术题**会过闸 ——
    ///    落点是一次答非所问的卡片（看得见、点一下就走），而反方向的落点是
    ///    「我明明在说记账却被顶回来」（P5 盯的就是那一格）。
    /// ⚠️ 2026-09-08：分位后面紧跟 `%` 的是**百分比**不是钱（「think its 9.8%」「利率 4.5%」此前开闸 ⇒
    ///    一句问养老金扣多少的话被答成一张本月合计）。
    static let centsPattern = #"\d[.,]\d{1,2}(?![\d%％])"#

    /// 金额句式 ③：**英文数词 + 钱的说法**（2026-09-07 盲写 dev 批）——「Sixty pound of diesel」「twenty quid on
    /// lunch」此前整句域外（语料 le-en-amt-words / 盲写 bd-bhm-06）。它是 `hasAmountShape` 里中文数词那条
    /// （「一百块」）的拉丁对称面：只看**最后一个**数词紧跟钱的单位（「twenty five quid」看 five quid），
    /// 两侧词边界，判在保留空白的小写串上。⚠️ 与第二跳同一张数词表（`LedgerSentenceRules.latinAmountUnits`）。
    /// 残余代价与 ¥ 那条同档：「one pound of apples」会开闸（一张答非所问的卡，看得见）。
    static let spelledMoneyPattern: String = {
        let numbers = (LedgerSentenceRules.latinAmountUnits.map(\.word) + ["hundred", "thousand"]).joined(separator: "|")
        return "(?<![a-z])(?:" + numbers + ")\\s+(?:quid|pounds?|bucks|dollars?|euros?|pence)(?![a-z])"
    }()

    /// 句子里有没有一个带小数分位的数字。
    static func hasCentsShape(_ utterance: String) -> Bool {
        utterance.icuRange(of: centsPattern, options: .regularExpression) != nil
    }

    // MARK: 动词标记（先验，闸门 ②）

    /// **先比长短，再比表序**（⚠️ 2026-08-18 R-H 改了这条机制，见 `prior`）：
    /// 命中的标记里**最长的那个**赢，一样长才按下面这张表从上往下判。理由逐条写在下面。
    ///
    /// ① `teach` 在最前：「怎么设置预算」里的「预算」是**话题**不是动作 ——
    ///    问路的句子里几乎一定会出现它要问的那个功能名，放在后面必被抢走。
    /// ② `edit` 紧随其后，且标记**全部是「指着某一笔账」的词**（那笔/刚才/记错…）：
    ///    「这笔的分类改成咖啡」里的「分类」会被 `configure` 抢走，而它明明是改一笔账。
    ///    ⛔ 别把裸的「改」「删」放进来 —— 那是所有动词共用的动词。
    /// ③ `query` 在 `configure` 前：「预算还剩多少」问的是数，不是要改预算。
    /// ④ `log` 垫底：金额句式几乎出现在每一句涉钱的话里。
    ///
    /// ⭐ **四语半边（2026-08-19 R-Q）追加在每一族的末尾**（`AssistantLexiconL10n.verb*`）——
    /// ⚠️ 族序一个字没动，族内也只往后加：`prior` 先比长短、平局才比表序，
    /// 而「追加在后」正好保住了平局时中英两半原样赢的那条行为。
    static let verbMarkers: [(verb: AssistantVerb, markers: [String])] = [
        // ⚠️ 这一族**接了两块**四语词（`verbTeach` + `verbTeachCanDo`）：
        //    「你能做什么」那一族单独成块，理由写在 `verbTeachCanDo` 上
        //    （`LexiconBlock` 一个语言字段只能给一次，⛔ 不是为了好看拆的）。
        (.teach, AssistantLexiconL10n.merge(
            base: AssistantLexiconL10n.merge(base: [
            "怎么", "咋", "如何", "怎样", "在哪", "哪里", "哪儿", "教程", "说明书",
            "什么意思", "是什么", "有没有", "支持", "能不能记", "能记", "可以记",
            "用法", "教教我", "不会用", "找不到",
            // ⭐ 2026-09-05 AI 接口审计批（teach-oos 家族实跑）：中文问路的另几种疑问形态 ——
            //    「什么是分类规则」「账期是啥」「周期账是干什么用的」「极速记账为什么要配」此前
            //    落进 configure（话题词赢）⇒ 一句问路被答成改设置的写入卡（方向危险）。
            //    ⚠️ 「是啥」与「是什么」同档进 `teachAmbiguousZh`（「币种是啥」= 读设置）。
            "什么是", "什么叫", "是啥", "啥意思", "为什么", "为啥", "干什么用", "有什么用", "是干嘛", "点样", "咁样",
            "怎么用", "怎么弄", "怎么才能",
            "how to", "how do", "how does", "where do", "where does", "where is", "where can",
            // 英文同批：「where's the budget setting」此前落 configure「budget」⇒ 改预算写入卡。
            "where's", "where are", "how can i", "why do", "why does", "why is", "why isn't",
            "what does the", "what does this", "how does this app", "how does the app",
            // ⭐ 2026-09-02 收账批：中文半边从来就有「教程」，**英文半边一个 `tutorial`
            //   都没有** —— 又一次「中英两张表不对称」。表现是「take me to the tutorial」
            //   在删掉裸的 `take me to` 之后落 `.unclear`（摆 chips），而它是一句问路：
            //   收了它之后 `FeatureCatalog.matches` 直接命中 id `tutorial`
            //   （那条目录的 keywords 里本来就有 `tutorial`）⇒ 一张问路卡 + 它自己
            //   那颗「带我去」。⚠️ teach **命中即定案**，所以这个词只能收在这里，
            //   ⛔ 别顺手也塞进导航那一族。
            "tutorial",
            // ⚠️⚠️ 2026-08-18 R-D（模拟器实测）：这里原来是裸的 `what is`，而
            //    「What is my average daily spend」「What is my biggest expense」全都被它
            //    抢成了「教」—— 屏幕上回一句「这件事我在目录里没找到」，而那是一句**查账**。
            //    ⭐ 判据是**所有格**：`what is a/an/the …` 问的是「这是什么东西」（教），
            //    `what is **my** …` 问的是他自己的数（查）。所以这里只收前者，
            //    后者进 `query` 那一族。⛔ 别把裸 `what is` 加回来。
            "what is a", "what is an", "what is the difference", "what's a", "what's an",
            // ⭐ 2026-09-08：「what is the difference」的缩合形态（`what's a / what's an` 早就成对收了，这一条漏了）——
            //    「what's the difference between a subscription and a recurring entry」此前落 configure「subscription」。
            "what's the difference",
            "can this app", "does this app", "is there a way",
            // ⭐ 波 1 · B1-03（2026-09-01）：「你能做什么」是一句**问路**（问的是
            //   「这个助手都能做哪几件事」），⇒ 归 teach —— 而 teach **命中即定案**，
            //   于是它不会被别的话题词抢走。落到哪一张卡由 `run(verb: .teach)` 判：
            //   命中 `capabilityIndex` 的先验就摆能力目录，否则照旧走 `FeatureCatalog`。
            // ⛔ 裸的「做什么」不收（「今天做什么好」）。
            "你能做什么", "能做什么", "会做什么", "能帮我做什么", "能做哪些",
            "可以做什么", "能干什么", "能干嘛", "能干啥", "有什么功能", "有哪些功能",
            "what can you do", "what can this app do", "what can you help",
            "what can i ask", "what are you able to", "what all can you do",
            // ⭐⭐ AW2-F04（2026-10-31）：「打开记账表单」是一句**要那颗按钮**的话 —— 记账表单**只由「教」这条路**
            //   摆得出来（目录条目 `manual-log` / `note` 的 `destination: .addEntryForm`，碑在 `AssistantNavigationRouter.formRequest`：
            //   它不进 `navigateTo` 的值域、⛔ 不许自己 present）。修前一票先验都没有 ⇒ 模型猜「记一笔」⇒ chips；
            //   点「问怎么用」又因为目录里没有「记账表单」这个词落「这件事我在目录里没找到」。
            //   ⚠️ 收的是**动作 + 表单的屏幕名**（「记账表单」/ entry form），⛔ 裸的「表单」/ form 不收（周期账、分类规则也各有一张表单）；
            //   ⚠️ teach 命中即定案 —— 「打开记账表单」(6) 里夹着的「记账」(2，记动词) 与「打开」(2，配动词) 都抢不走它。
            "打开记账表单", "调出记账表单", "open the entry form", "bring up the entry form",
        ], AssistantLexiconL10n.verbTeach),
            AssistantLexiconL10n.verbTeachCanDo)),
        (.edit, AssistantLexiconL10n.merge(base: [
            "那笔", "这笔", "那一笔", "这一笔", "上一笔", "刚才", "刚刚",
            "记错", "记成", "写错", "填错", "那条账", "这条账", "的账都", "的账全",
            "改回", "撤销那", "删掉那", "删除那", "重记",
            "that entry", "this entry", "last entry", "the one i just", "i just logged",
            "wrong amount", "mistyped",
            // ⭐ R-M4 三个批量 action 的动作词（评测台 P5 dev 打出来的：「都标成垫付」
            //   「跟老王的账结清了」「把健身卡改名成健身年卡」一个先验都没命中 →
            //   交给模型 → 被答成**记一笔**/域外）。三个词都是**改既有账**的说法，
            //   记账句里不出现。⚠️ 中英同批（只加中文是第六次复发的形状）。
            //   ⚠️⚠️ 改名那一对收的是「**卡**改名」/「rename the card」，⛔ 不是裸
            //   「改名成」——「把分类餐饮改名成吃饭」是 `categoryRename` 能力（配动词），
            //   裸「改名成」(3) 会比 configure 的「分类」(2) 长而把它抢成改账
            //   （P5 heldout `cfg-catrename` 当场红过一次，是本轮自己引的回归）。
            "标成", "结清了", "卡改名",
            "mark them as", "mark it as", "got reimbursed", "settled up", "rename the card",
            // ⭐ 批量动作词（2026-08-19 R-Q 补）。⚠️ **这是为了对称**：中文半边早就有
            //   「的账都」「的账全」两条批量形态，四语这次补了自己的，而英文半边
            //   一条都没有 —— 而 P5 的英文语料里恰好**一句批量的话都没有**，
            //   所以这个洞十轮都没显形。⛔ 收的是「动作 + 范围词」的组合形态，
            //   裸的 `delete` / `remove` 一个不收（那是所有动词共用的动词）。
            "delete all my", "delete all the", "remove all my", "remove all the",
            "recategorise all", "recategorize all",
            // ⭐⭐ 波 3（2026-09-02 · B3-02 / B3-03 / B3-04）。三族，每一族的失败方向都实跑过：
            //
            // ① **批量打税务标**：`.configure` 那一族收着「报税」(2) 与 `tax-relevant`(11)
            //    —— 补之前「这个月买书的都标上报税要用」确定性判成 **configure**
            //    ⇒ 落到 `exportTaxYear` 的确认卡（**导出一份文件**，方向完全不同）。
            //    ⭐ 修的是**长度**（`prior` 最长标记赢）：「标上报税」(4) > 「报税」(2)、
            //    `astax-relevant`(14) > `tax-relevant`(11)。
            //    ⛔ 别去动 configure 那一族的表序：「导出 2025 年报税要用的」仍然该归它。
            // ② **批量打共享标**：`.setKind` 的「标成」早在这一族里（2 字），
            //    但「都算 AA」「取消共享」一个先验都没有 ⇒ 整句交给五选一 anyOf。
            // ③ **没卡名那一维**：「把那批没卡名的归到健身卡」一个动词先验都没有。
            //    ⛔ 裸的「归到」不收 —— 它在「以后星巴克都归到餐饮」（一句**规则**）里也在。
            "标上报税", "标成报税", "标为报税", "标记成报税", "取消报税", "不用报税",
            "标成共享", "标上共享", "取消共享", "不算共享", "都算aa", "都是aa",
            "没卡名", "没有卡名",
            // ⛔⛔ **`for the tax return` 2026-09-06 撤走**（第二跳参数批实测）：它是一个**用途**词，
            //   在四个动词下全部成立（记 `Accountant £300 for my tax return` / 查 / 配 / 教）——
            //   红线⑤ 逐字写着「收一个词组前先问它在另一个动词下是否同样成立，成立就说明它不是判据」。
            //   实测两头：它**一条 edit 语料都没救到**（`ed-en-tax-*` 六条各走别的标记），
            //   却把 `le-en-tax-return-the`「Waterstones 60 quid, for the tax return」从 `<amount>`
            //   兜底手里抢走 ⇒ 一句**记一笔**被答成一次批量改账（`missingTargetCategory`）。
            //   ⛔ 别顺手补 `for my tax return`：那是同一个用途词的另一个变体，补它等于再犯一次。
            //   ⚠️ 中文半边的「不用报税」**刻意留着**：撤它会让 `ed-zh-tax-off`
            //   「所有 Waterstones 的账不用报税了」先验落空，当场打红
            //   `WaveThreeCoverageTests:138` 与 `WaveFourCoverageTests:379` 两条在案读者。
            //   ⇒ `ed-en-tax-return` 那一句**留红**，逐条理由在收官报告的「仍开着」里。
            "as tax-relevant", "as shared", "as split",
            // ⚠️ 缩合形态单列：`normalize` 删空白、折弯撇号，但**不动撇号本身** ——
            //    「aren't shared」归一化成 `aren'tshared`，与 `no longer shared` /
            //    `not shared` 都对不上（本机实跑：补之前那一句 `route=unclear`，
            //    一次真·批量改被摆成 chips）。
            //    ⭐ 2026-09-02 收账批：弯撇号 `’` 现在折成 `'` ⇒ 这一行同时盖住两种键入。
            "aren't shared", "aren't for tax",
            "no longer for tax", "no longer shared", "without a card name",
            // ⭐⭐ 波 4（2026-09-02 · B4-04 / B4-05 / B4-06）。三族，每一族的失败方向都实跑过：
            //
            // ① **保修**（B4-04）：补之前「这台冰箱保修到 2029 年 3 月」**整句域外**
            //    （域内表那一半同批补了「保修」）。⭐ 它只可能是在说「已经买下的那一样
            //    东西」——⛔ 而这一族收的是**动作**：裸的「保修」留给域内表，
            //    这里收「保修到 / 保修至 / warranty until」这类**带方向**的说法，
            //    免得「保修怎么登记」（一句问路）被从 teach 手里抢走。
            // ② **报销差额**（B4-05）：补之前「they only paid back 30 of that claim」
            //    的先验命中的是 `.log` 的 `paid`(4) ⇒ **一句改一笔账被答成记一笔新账**。
            //    ⭐ 修的是**长度**（`prior` 最长标记赢）：`only paid back`(12) > `paid`(4)。
            //    ⛔ 裸的「报回来」不给 `.edit`（全额回款那一句仍该走 `.settle` 的
            //    既有说法，而那一族在 `LedgerEditRules.actionMarkers` 里）。
            // ③ **门 A 还款**（B4-06）：补之前「Wang paid me back the 300 he owed」
            //    同样被 `paid`(4) 抢成 `.log`（凭空记一笔 300 的支出）；
            //    中文那句「老王把欠我的 300 还了」是 `.unclear`（摆 chips）。
            //    ⭐ `paid me back`(11) > `paid`(4)。⛔ 裸的「还了」不收
            //    （「还了一半」「还了愿」——同 `LedgerEditRules.actionMarkers` 里
            //     「⛔ 裸的『结』『还』一个都不许进」那块碑）。
            "保修到", "保修至", "保修期到", "保固到", "质保到",
            "只报回来", "只报了", "只报销回来", "才报回来",
            // ⚠️⚠️ **「把欠我的」是本机实跑补上的**：「老王把欠我的 **300** 还了」里
            //    那个数把「把欠我的还了」劈成两半，而 `prior` 是**裸子串**匹配
            //    （⛔ 不认省略号 —— 碑在下面规则句那一段）。实跑（补之前）
            //    整句 `route=unclear` ⇒ 一句门 A 被摆成 chips。
            //    ⭐ 「把欠我的」四个字只可能出现在「他**把欠我的**（钱）还了」里，
            //    ⛔ 而裸的「欠我的」不收（「老王欠我的还没还」是一句**查账**）。
            "把欠我的",
            // ⭐ 2026-09-05 AI 接口审计批：中文批量改账的锚只有「的账都 / 的账全」两条 ——
            //    「把这个月 Tesco 的都改成日用」（closure §二③ 自己的门面句）、「把麦当劳那些账全归到餐饮吧」
            //    「删掉这个月所有 Uber 的账」「清空账本」全部落空交给模型，模型对前三句答 log、对「清空账本」
            //    答 configure（能力候选空 → 51 选一 → `budgetClear`：全表删除被答成清预算）。
            //    ⚠️ 全部 ≥ 3 字，压得过 configure 的「改成」(2)；「这几笔」(3) 压过 query 的「几笔」(2)。
            "的都改", "都改成", "都归到", "全归到", "那些账", "这些账",
            "清空账本", "账本清空", "删掉所有", "删掉全部", "删了所有", "全删掉", "都删掉",
            "取消分摊", "取消aa", "取消均摊", "这几笔", "那几笔",
            "flag them as", "flag it as", "flag these", "flag my", "make all my", "make all the",
            "还我了", "还给我了", "把钱还了", "钱还我了", "钱回来了", "把欠我的还了",
            "warranty until", "under warranty until", "covered until",
            "only paid back", "only got back", "only reimbursed",
            "paid me back", "paid it back", "gave me back",
            // ⭐ 2026-09-08 盲写 dev（prior-steals）：门 A 还款的**转账说法** ——「sam sent me back the 40」此前长成短句形状，
            //    落成一张 40 的**支出**草稿（方向反了）。形状是「[转钱动词] me back」，与上一行「paid me back / gave me back」
            //    同族；中文半边是「转给我了 / 转我了 / 转回来了」—— 带完成体「了」：「老公转我五千」没有「了」，
            //    照旧走 `LedgerSentenceRules` 收入那道拒绝。⚠️ 第二跳 `LedgerEditRules.actionMarkers[.settle]` 同批补了同一组词。
            "sent me back", "transferred me back", "sent me the money", "sent me my money",
            "转给我了", "转我了", "转回来了",
            // ⭐ v28.1：「小李把上次的 100 转回给我了」—— 中间夹着「回」，上面那三条一条都不命中，修前是一张可确认的 100 支出草稿（钱进来）。
            "转回给我了", "转回给我", "转还给我了",
            // ⭐ 2026-09-06 收官轮：英文那半**没有账本名词**的整句形态
            //   （带账本名词的那一半由 `hasBatchActionShape` 收，碑在那个函数上）。
            //   五句都是「对着已经记下的那批账说话」的句式，⛔ 记账句里不出现。
            //   ⚠️ 「move them」(8) 与 configure 的「category」(8) 同长 —— 平局判表序，
            //   而 `.edit` 在 `.configure` 前面 ⇒ 「the Tesco ones are in a different
            //   category, move them to Groceries」归改账（实跑：补之前判 configure）。
            //   ⛔⛔ **「that one should be」试过、当场撤回**：加了它之后
            //   `AssistantThreadTests` 那条在案裁定「草稿卡上『that one should be 8.99』
            //   是改这张草稿的一格」当场红 —— `namesAnotherVerb` 看见一个真的改动词标记
            //   就判新话题，而草稿卡在场时那句话恰恰是**填这张卡**。⇒ 语料里
            //   `ed-en-single-amount`（"that one should be 4.50 not 45"，无卡在场时该判改账）
            //   **刻意留红**：一句罕见的裸句 vs 一条天天走的多轮裁定，方向很清楚。
            //   ⛔ 同批撤回的还有 `these ones` / `those ones`（**一句语料都没救到** ——
            //   加没救到任何句子的词，就是往 51 选一的候选集里掺水，碑在 §5.2 第 3 条）。
            "move them", "should all be",
            "aren't expense claims", "are not expense claims", "no longer expense claims",
            "not reimbursable", "no longer reimbursable",
        ], AssistantLexiconL10n.verbEdit)),
        (.query, AssistantLexiconL10n.merge(base: [
            "多少", "一共", "总共", "总额", "合计", "统计", "排行", "排名",
            "对比", "比上个月", "比上月", "占比", "几笔", "最大的一笔", "最贵",
            "花在哪", "查一下", "看一下账", "看看账",
            "how much", "how many", "total", "compare", "breakdown",
            // ⭐ 2026-09-05：趋势 / 欠款问句的锚（此前只在第二跳 `aggregateMarkers[.trend]` /
            //    `settleStateMarkers` 里 —— 位置错了一跳，「今年每个月的支出走势」先验落空后被模型判 log，
            //    再被记动词按「每个月」拒成周期账）。
            "走势", "趋势", "still owe", "who owes", "owe me",
            "几次", "多少次", "how many times",
            // ⭐ 2026-09-08 盲写 dev（prior-steals）：「钱」尾的方言问数头 —— 四川话「买菜花了好多钱」= 花了多少钱、
            //    北方口语「花了多钱」、粤语「使咗几钱」。⛔ 裸「好多」不收（「买了好多东西 200」是记一笔）；
            //    收的是「多 / 几 + 钱」这个形状。⚠️ 「多钱」逐字夹在「很多钱 / 太多钱」里 —— 那是感叹句，
            //    落成一次**只读**的合计（本机实跑「这个月花了太多钱」→ query），⛔ 不是一张反问「多少钱」的空草稿。
            "好多钱", "多钱", "几钱", "几个钱",
            // ⭐ 同批：借出**有没有还**的问句形态（门 A「还我了」那一族的问句一半）——「小张那五百还了没有」
            //    此前长成短句形状，落成一张 500 的支出草稿。⚠️ 中英同批；⛔ 「还没还」不收（「他还没还我，记一笔借出 500」是记账）。
            "还了没", "还了吗", "还清了没", "还清了吗", "有没有还",
            "paid me back yet", "pay me back yet", "has he paid me back", "has she paid me back", "have they paid me back",
            "几多", "花最多", "最多的是", "what i spent", "how much i spent", "wants to know", "did i log", "already logged",
            // ⭐ 2026-09-07 blind-dev：闸开了还得有一票先验（§7-工程-19），否则交给模型 ——
            //    「我这个月去了几回药店」模型票是 **log**（一句问次数被答成一张草稿卡），
            //    「wheres all me money going this month」模型票是空（落 chips）。
            //    每一条都是 `queryHeadWords` 里同一族的字面量（那张表开闸、这张表投票，分工照旧）。
            //    「几回」(2) 与「几次」同档；`when was i last` 与早在的 `when did i last` 同档。
            "几回", "when was i last", "did i pay", "did i go", "money go", "money going",
            "钱都去哪", "钱去哪", "钱花哪", "钱都花哪",
            // ⭐ 与 `.teach` 那条「所有格」判据的另一半（见上面那段碑）：
            //    `what is my …` / `what did i spend …` 问的是他自己账本里的数。
            "what is my", "what's my", "what did i spend", "what did i buy",
            "when did i last", "which shop", "which merchant", "which category",
        ], AssistantLexiconL10n.verbQuery)),
        (.configure, AssistantLexiconL10n.merge(base: [
            "预算", "币种", "货币", "主币种", "本位币", "汇率",
            "语言", "界面", "分类", "规则", "周期", "订阅", "发薪", "账期",
            "app 锁", "app锁", "应用锁", "宽限", "重新验证", "自动归", "以后都",
            // 模块（R-G）。⚠️ 「模块」这个词只可能是在说「开/关某个模块」——
            //    它是**话题**也是**动作对象**，而这一族本来就是「改设置」。
            "模块", "年化", "固定支出", "module",
            // ⚠️⚠️ **模块的全名要单独收一份**（2026-08-18 R-H，评测台 P5 当场打出来的）：
            //    「把**次数统计**这个模块打开」里的「统计」是 `.query` 的标记，而 query
            //    排在 configure 前面 —— 于是一句「打开某个模块」被路由成了「查数」，
            //    屏幕上回的是一堆数字而不是一张确认卡。
            //    ⭐ 修的是**机制**不是这一句：`prior` 现在**先比长短**（见那里的碑），
            //    而「次数统计」比「统计」长 —— 模块的全名是专名，它比一个通用话题词更具体。
            //    ⚠️ 每转正一个模块，如果它的名字里**含着别的动词的标记**，就往这里加一份全名。
            "次数统计", "aa 计算器", "split calculator",
            // ⚠️⚠️ **R-I 的两个模块名（存钱目标 / 人情往来）刻意没进这张表** ——
            //    收全名的判据只有一条：**这个名字里含着别的动词的标记**
            //    （「次数统计」含着 `.query` 的「统计」，「AA 计算器」含着…… 见上）。
            //    这两个名字一个都不含，而「打开 / 设成 / 关掉」本来就在下面收着。
            //    ⛔ 别为了「看起来齐整」把它们加进来：加了之后
            //    「存钱目标还差多少」会因为「存钱目标」(4) 长过 `.query` 的「多少」(2)
            //    而被判成**改设置** —— 那是一句问话。宁可少收，不可抢走问句。
            "设成", "设为", "改成", "换成", "调成", "打开", "关掉", "关闭", "开启",
            // ⚠️ 「取消」是 R-I 补的**方向词**（评测台 P5 当场打出来的）：
            //    「不要存钱目标了，取消掉」一个先验都没命中 → 交给模型 → 被答成**记一笔**。
            //    它与「关掉/关闭」是同一族（对着一个设置说「取消」= 把它关掉）。
            //    ⚠️ 它不会抢走「把那笔取消掉」：`.edit` 的「那笔」同为 2 字、且表序在前（平局判 edit）。
            "取消",
            // ⭐ B069 VR-11（2026-10-13）：**清掉存钱目标**那一族的「把」字倒装与动宾两种语序（动作 + 存钱目标）。
            //   病例 held-out `cf-zh-savings-clear-bucun`「不存了，把存钱目标去掉」：此前只命中记账的「存了」（2）
            //   ⇒ 一张没金额的存入草稿；「把存钱目标删掉」「存钱目标不要了」「remove my savings goal」一个先验都没有
            //   ⇒ chips（零模型实测 @ 2cc6bc70）。这几条都比「存了」长，按长度规则自然胜出。
            //   ⛔ 仍不收裸的「存钱目标」（上面 R-I 那段碑：「存钱目标还差多少」是问句）；
            //   ⛔ 不收「关掉 / 关闭 + 存钱目标」（那是模块开关，R-I 约定，`moduleDisable` 那一族管）。
            //   ⚠️ 修法按「倒装 + 否定」整族推广，⛔ 没有对着 held-out 那一句调（它是验收句，不是 dev 句）。
            "存钱目标去掉", "存钱目标删掉", "存钱目标删了", "存钱目标删除", "存钱目标清掉", "存钱目标清了",
            "存钱目标取消", "存钱目标不要了", "删掉存钱目标", "删除存钱目标", "清掉存钱目标", "去掉存钱目标",
            "remove my savings goal", "remove the savings goal", "delete my savings goal", "delete the savings goal",
            "clear my savings goal", "clear the savings goal", "cancel my savings goal", "cancel the savings goal",
            "get rid of my savings goal", "get rid of the savings goal", "no more savings goal",
            //   ⚠️ 英文半边只收「清除动词 + savings goal」与既有 `no savings goal` 的同族形；held-out 里那句
            //   「I don't want a savings goal any more」刻意**没有**为它单加一条（⛔ 对着 held-out 调），修后它照旧落 chips。
            // ⭐ 显示变体两族（2026-08-18 R-K，评测台 P5 当场打出来的 dev 失败）：
            //    「Blur the amounts on screen」一个先验都没命中 → 交给模型 → 被答成**教**
            //    （问路），屏幕上回一句「这件事在这儿做」而不是一张确认卡。
            //    这四对是**功能名本身**，与「模块/年化」那一组同一条收词判据。
            //    ⚠️ 中英同批加（这条纪律至今翻过五次车，每次都是只加了中文那半）。
            //    ⛔ 「显示」「排列」这类通用词不收：`.teach` 的「在哪」「怎么」会先中，
            //       而收了它们等于把「怎么显示图片」也拉进配置这一族。
            "模糊", "紧凑", "行距", "密度",
            // ⚠️ `blur` 是 4 字母短词，2026-09-05 起两侧都要词边界（碑在 `markerHit`）⇒ `blurring` /
            //    `blurred` 单列（949 句既有语料实跑翻掉的那一句「Stop blurring the amounts」）。
            "blur", "blurring", "blurred", "compact", "density",
            // ⭐ R-M4：「分类改名」(4) 必须整条收 —— R-M4 给 `.edit` 加了「改名成」(3)
            //   （卡改名走改动词），先比长短的机制会让「把餐饮分类改名成美食」被抢成
            //   改账；而分类改名是 `categoryRename` 能力（配动词）。四个字比三个字长，
            //   收整条正好把两条改名路在词表层分开（同「次数统计」那条的机制）。
            "分类改名",
            "budget", "currency", "language", "category", "rule", "rules", "recurring",
            "subscription", "payday", "app lock", "grace",
            "set my", "change my", "turn on", "turn off", "from now on",
            // ⭐ §7-工程-19 的动词那一半（2026-08-19 R-Q）：域闸放行之后还得有一票先验，
            //   否则「change my billing period」只能靠 `change my`（9 字）——
            //   那一条在「how do I change my billing period」里会被 teach 抢走（对的），
            //   但在「my billing period starts on the 25th」里一个先验都不命中。
            "billing period", "billing cycle", "pay cycle",
            // ⭐⭐ W2 两族（2026-08-19，AI 配动词能力审计 B7/B10）。中英同批。
            //
            // ① **导出/备份**：`domainLexicon` 早就收着「导出/备份/export/backup」，
            //    但域闸放行之后一票先验都没有 ⇒ 「帮我导出账本」只能交给模型那一跳。
            //    ⛔ **裸的「备份」刻意不收**：「把这份备份导进来」也含它，而那是导入
            //    （本 App 里导入不是一条能力）—— 收窄成动作形态之后它不再抢走导入那一句。
            "导出", "备份一下", "备份出来", "存一份",
            // ⚠️ ⛔ "back up" 不必再写一条：`normalize` 删空白之后它就是 "backup"。
            "export", "backup", "back up",
            // ⭐⭐ ③ **规则句的连接词**（W2，P5 dev 当场打出来的）：
            //    「以后星巴克都算餐饮，之前的也一起改」的动词先验**一票都没有** ——
            //    实测交给模型之后被答成 `.edit`（只改历史、**不写规则**：
            //    用户说的「以后」那一半被静默丢掉）。
            //    ⚠️ ⛔ 这里写不了「以后.*都算」那种省略号形态：`prior` 是**裸子串**匹配，
            //    省略号只有 `AssistantCapabilityMatcher.candidates` 认（两张表的匹配器不同）。
            //    ⇒ 收的是**连接词本身**「都算」。⛔ 刻意不收「都归」：
            //    `edit-bulk`（「把以前所有麦当劳的账**都归到**餐饮」）是一句批量改账，
            //    它今天靠 `.edit` 的「的账都」(3) 压过来 —— 那是一寸都不该赌的平局。
            "都算",
            // ② **确认到期的那一期**（这一族的失败方向是被 `.log` 抢走 ——
            //    「付了房租」里的「付了」是记账动词）。⭐ 判据取**长**：`prior` 先比长短，
            //    所以这里收的每一条都把动作与「哪一条周期账」连在一起，
            //    ⛔ 一个裸的方位词（「这期」「本期」「到期」）都不收 ——
            //    那三个词在「这期花了多少」「什么时候到期」里全是**问句**。
            // ⚠️⚠️ **这里原来还有「付了房租 / 交了房租 / 房租付了 / 房租交了」四条，
            //    W2 当轮实跑后撤掉了** —— 评测台 P5 当场把 `log-rent`（「付了房租 850 英镑」）
            //    从 `log` 抢成了 `configure`：那是一句**再普通不过的记一笔**。
            //    ⭐ 真正的分辨信号是「**这一期 / 确认**」，⛔ 不是「付了房租」——
            //    「我付了房租」既可能是「记一笔」，也可能是「确认这期账单」，
            //    而只有后半句里的「记这期」说得清是哪一个。
            //    ⭐ 这条教训值得单列：**收一个动作 + 对象的词组时，先问「这个词组
            //    在另一个动词下同样成立吗」** —— 成立就说明它不是判据。
            "确认这期", "确认这一期", "确认到期", "确认一下房租", "确认房租",
            "记这期", "记这一期", "把这期", "房租那期", "房租这期", "房租记一笔",
            "log the rent", "log this month", "confirm the rent",
            "mark it paid", "mark as paid", "due now",
            // ⭐⭐ 波 1（2026-09-01）。四族，每一族的失败方向都实测过：
            //
            // ① **读设置**（B1-02）：「我预算多少」此前 prior = `query`「多少」(2 字)，
            //    平局按表序判给 query ⇒ 一句问设置的话被答成一次**花销统计**。
            //    ⭐ 修的是**长度**（`prior` 先比长短）：「预算多少」(4) > 「多少」(2)。
            //    ⛔ 别去动 query 那一族的表序 —— 「预算还剩多少」仍然该归 query。
            // ② **流水读**（B1-07）：「你刚才都替我改了什么」里有 `.edit` 的「刚才」(2)，
            //    ⇒ 收「替我改了什么」(6) 这种整条形态压过去。
            // ③ **诊断 / 快捷指令链接**（B1-09/B1-10）：一个先验都没有，整句交给模型。
            // ④ **再弹一次回顾**（B1-08）：同上。
            "预算多少", "预算是多少", "多少预算", "存钱目标多少", "存钱目标是多少",
            "替我改了什么", "替我改过什么", "都改了什么", "你改了什么",
            "诊断", "快捷指令链接", "恢复官方", "官方链接",
            "再弹一次", "重新弹", "短评",
            "what is my budget", "what's my budget", "how much is my budget",
            "what is my savings goal", "what's my savings goal",
            "what is my main currency", "what's my main currency",
            "what did you change", "what have you changed",
            "clear the diagnostics", "official shortcut", "shortcut link",
            "show that review again", "ai remark",
            // ⭐⭐ 波 1 收尾修（2026-09-01）：域闸放行之后**还得有一票先验**
            //   （§7-工程-19 那段碑的原话）—— 上面 `domainLexiconBase` 刚补的两族
            //   如果只补域闸，会当场被别的动词抢走：
            //   · 「查一下设置」→ `.query` 的「查一下」(3)；「设的是多少」→ `.query` 的「多少」(2)
            //     ⇒ 一句问设置的话被答成一次**花销统计**（B1-02 刚修掉的那个病）。
            //     ⭐ 修的还是**长度**：「查一下设置」(5) > 「查一下」(3)、「设的是多少」(5) > 「多少」(2)。
            //     ⛔ 别去动 `.query` 那一族的表序。
            //   · 「我的设置」「看看设置」「what are my settings」「show me my settings」
            //     一票先验都没有 ⇒ 整句交给五选一 anyOf。
            //   ⚠️ 动词表**不开域闸**（碑在 `domainLexicon`），所以这里可以收得比域内表宽。
            "我的设置", "查一下设置", "看一下设置", "看看设置", "设的是多少", "现在设的是",
            "are my settings", "me my settings", "my settings",
            // ⚠️ 「预算现在是多少」单独收一条：它**不含**上面那两条（「预算多少」/
            //   「预算是多少」中间隔着「现在」），而 `.query` 的「多少」(2) 与
            //   `.configure` 的「预算」(2) 平局判给表序在前的 query ⇒ 一句问设置的话
            //   会被答成一次花销统计。6 字 > 2 字，长度那条机制正好把它拿回来。
            "预算现在是多少",
            // 再弹一次回顾的英文半边（同上，中文那半的「再弹一次」「重新弹」早在上面）。
            "review again", "unread review", "review as unread",
            "monthly review", "weekly review",
            // ⭐⭐ 波 2（2026-09-01）。四族，每一族的失败方向都实跑过：
            //
            // ① **概念卡一对**（B2-01）：⛔ **一个新标记都不用加** —— 「把往来这一块
            //    打开 / 关掉」里的「打开」「关掉」早就在这一族里（上面那一行）。
            //    ⛔ 别顺手加「口袋」「往来」：它们是**话题词**，加了会把
            //    「往来里还有多少钱没收回来」（一句查账）抢成改设置。
            // ② **跳过一期**（B2-05）：一个先验都没有 ⇒ 整句交给五选一 anyOf。
            //    ⛔ 裸的「跳过」不收（「跳过这一步」）；收的是**动作 + 对象**。
            //    ⚠️ 「跳过这个月」(5) > `.query` 的「多少」(2)，长度那条机制把它拿得回来。
            "跳过这期", "跳过这一期", "跳过这个月", "这期跳过", "这个月跳过",
            "skip this month", "skip this period", "skip the rent",
            // ③ **按实际金额确认这一期**（B2-06）。
            //    ⚠️⚠️ **⛔ 刻意不收「这个月房租」这种「时段 + 账单名」的词组** ——
            //    W2 那条用血换来的教训逐字是：「**收一个动作 + 对象的词组时，
            //    先问『这个词组在另一个动词下同样成立吗』—— 成立就说明它不是判据**」。
            //    「这个月房租花了 850」是一句再普通不过的**记一笔**，它逐字含着那个词组；
            //    收了它，一个还没建过周期账的人会得到一句「这会儿没有到期待确认的周期账」，
            //    而他要的是一张草稿卡。⇒ 收的只有**「金额与平时不一样」这半句本身**。
            //    ⚠️ 代价记在案：蓝图那句门面句「这个月房租 900 不是 850」的先验会落空
            //    （域闸照旧放行 —— 「房租」在域内表里），于是它走模型那一跳。
            //    ⭐ 那是一次**优雅降级**，不是做相反的事。
            //    ⚠️⚠️ **2026-09-02 收账批把「而不是 / 不是平时 / 不是往常 / 不是每次」
            //    与 `instead of the usual` / `not the usual` / `rather than the usual`
            //    这七条整组撤了**（本批当初收进来过，是同一段碑自己写下的收词标准的反例）：
            //    它们是**纯对比连词**，在记/改/查/教/配五个动词下**全部成立** ——
            //    ⇒ 按上面那条标准它不是判据。而 `prior` 是**最长标记赢**，
            //    「而不是」(3) 直接压过 `.log` 的「花了」(2)、`.edit` 的「这笔」(2)、
            //    `.query` 的「多少」(2)：实跑「在星巴克花了 32 而不是 23」被改判成
            //    configure，且能力候选收成唯一一条 ⇒ `pickCapability` 零模型直接采纳
            //    ⇒ 屏幕上是一张「按这个金额记这一笔房租 £32」的卡。
            //    ⭐⭐ **撤掉之后这一族六语一律没有动词先验**（zh/en 也不再有）——
            //    这恰好把上面那句「代价记在案」兑现成六语对称的一句话，
            //    ⛔ 别再往回加「带对象」的变体：`not the usual amount` /
            //    `pas le montant habituel` 在「我这次付了 32，不是平时那个数」
            //    （一句**记账**）里同样成立，仍然过不了那条标准。
            //    分辨点只留在**能力表**那一行（`recurringConfirmDueWithAmount`，
            //    收的是「房租/这个月 + 不是」这种带对象的形态），由模型判动词。
            // ④ **导入**（B2-07）：`domainLexicon` 早就收着「导入 / 备份 / import / backup」，
            //    但域闸放行之后**一票先验都没有** ⇒ 「把我那份备份导进来」只能交给模型。
            //    ⛔ **裸的 `import` 不收**：`important` 里正夹着它（同 `tax`/`taxi` 那条）。
            //    ⛔ 裸的「备份」同样不收（导出那一族早就写下这条理由）。
            "导入", "导进来", "恢复备份", "import my", "import the", "import a backup",
            "importing", "restore my backup",
            // ⑤ **报税导出**（B2-08）：「导出」早在这一族里。
            //    ⚠️⚠️ **这里原来还有「报税 / 税务 / tax year / tax return / tax-relevant」
            //    五条，2026-09-02 波 3 整组撤掉了** —— 撤的理由是 W2 自己写下的那条
            //    收词标准（就在上面 ② 那一段）：「**收一个动作 + 对象的词组时，先问
            //    『这个词组在另一个动词下同样成立吗』—— 成立就说明它不是判据**」。
            //    这五条在**记**与**改**下全部成立，本机实跑坐实（零模型）：
            //     · 「在 Waterstones 买书 60，报税要用」→ configure（「报税」2 字，
            //       而 `.log` 那边一票都不命中）⇒ 一句**记一笔**被答成一张导出卡；
            //     · 「Waterstones 60, for my tax return」→ configure（`tax return` 9 字）
            //       ⇒ 同上；
            //     · 「这个月在 Waterstones 买的都标上报税要用」靠 `.edit` 的
            //       「标上报税」(4) 才抢得回来 —— 那是一寸都不该赌的长度赛。
            //    ⭐ 撤掉之后**报税导出那一族一条都没丢**：它们句句都带着导出动词
            //    （「导出 / export / exportar / exportieren / exporter」，早在这一族里），
            //    P5 的 `cfg-tax-export` 走的就是「导出」那一条。
            //    ⛔ 别再把它们加回来：这是这条收词标准第二次在同一个词族上被验证。
            //    ⚠️ 域内表（`domainLexiconBase`）那边的「报税 / 税务 / 税年」**照旧留着** ——
            //    那是**闸门**不是投票（两张表的分工见 `domainLexicon` 的碑）。
            // ⭐⭐ 波 4（2026-09-02 · B4-07）：「把你刚才那步撤了」。
            //
            // ⚠️⚠️ **⛔ 裸的「撤销」/「撤回」/ `undo` 一个都不收** —— 那个动词在这一页上
            //    同时是三件事：「取消这张卡」（`AssistantThreadRules` 的 `.dismiss`）、
            //    「撤销我刚记的那一笔」（`logEntryKey` 那条通道）、「撤销你刚才那步」。
            //    收裸词等于让这三件事在动词闸上打架，而 `prior` 是最长标记赢 ——
            //    ⇒ 收窄靠的只能是**宾语「你」**。
            // ⚠️ 「刚才」是 `.edit` 的标记（2 字），而「你刚才那步」(5) 长过它 ——
            //    补之前实跑「把你刚才那步撤了」`prior=刚才` ⇒ 判成改账（域闸那时也没放行）。
            "你刚才那步", "你刚才那一步", "撤销你刚才", "撤回你刚才", "你上一步撤",
            // ⚠️ 「你刚才做的撤」此前**只在能力表里**（三张表 5/8/9 那笔差额的另一半）：
            //    域闸放行之后还得有一票先验，否则「你刚才做的撤了吧」会被 `.edit` 的「刚才」(2 字)
            //    抢走 —— 实测补之前 `prior=edit/刚才`，补之后 `prior=configure/你刚才做的撤`(6 字)。
            "撤销你上一步", "你刚才改的撤", "把你改的撤", "你刚才做的撤",
            "undo what you just", "undo your last", "undo the last thing you",
            "revert what you just", "undo your change",
            // ⭐⭐ 波 5（2026-09-02）。两族，每一族的失败方向都实跑过：
            //
            // ① **导航**（B5-01）：「给我看上个月的分析」补之前 `prior` 一票都不命中
            //    （「分析」不在任何一族的动词表里）⇒ 整句交给五选一 anyOf；
            //    而「打开这个月的回顾」靠 `.configure` 的「打开」(2) 只是**碰巧**赢
            //    ——「回顾」在别的动词下一票都没有，那一分是白捡的。
            //    ⭐ 收的是「**动作 + 那一面的名字**」的词组，⛔ 裸的「分析」「回顾」
            //    「账单」一个都不收：它们是**话题词**，收了会把「这个月分析一下花在哪」
            //    （一句查账）与「上个月的回顾里说我花最多的是餐饮吗」抢成一次跳转。
            //    ⚠️⚠️ **裸的「带我去」也不收** —— 那三个字是「教」那条路上目录卡里
            //    那颗按钮的名字，一句「怎么去分析页」该归 teach（问路），
            //    而 teach **命中即定案**、排在这张表最前 ⇒ 收了也抢不走，
            //    但它会让「带我去看看有什么功能」这种句子从 teach 手里被抢走。
            //    ⚠️⚠️⚠️ **裸的「给我看」/ 裸的 `take me to` 同样不收**
            //    （2026-09-02 收账批实跑打出来的 —— 本波第一版两个都漏收了）：
            //    「给我看」是 **3 个字**，而 `.query` 最强的中文标记「多少」只有 **2 个**；
            //    `prior` 是**最长赢 + 命中即定案** ⇒ 「给我看看这个月花了多少」
            //    整族查账句落 `.configure`，而它们在能力表上一条都不命中 ⇒
            //    `AssistantCapabilityMatcher.options` 走「先验全落空 → 全集」那一支，
            //    把 50 条能力（`CapabilityKey.allCases` 去掉 `featureGuide`）送进五选一。⭐ 更糟的一格是「给我看看我的预算还剩多少」：
            //    候选收成 `[budgetSet, 反面]`，一句**提问**被答成一张**改预算的写入确认卡**。
            //    ⇒ 判据只能是**带上那一面的名字**（与同族英文半边 `show me the analysis`
            //    逐格对齐）。⚠️ `prior` 是**裸子串**匹配（下面 `text.contains(needle)`），
            //    ⛔ 不认能力表那种 `给我看.*分析` 的省略号写法 —— 只能写复合字面量。
            // ② **次数卡自选分类**（B5-05）：「次数卡只数咖啡和奶茶」补之前
            //    `prior=次数统计`（configure 已有的模块全名，4 字）⇒ **落到模块开关**
            //    （一句「改这张卡数哪几类」被答成「要不要把次数统计这个模块关掉」）。
            //    ⭐ 修的是**长度**：「只数」「再数」「别数」这几条与卡名连写之后
            //    都长过「次数统计」；而它们**只可能**出现在这件事上
            //    （「数」当动词在这个 App 里只有次数卡这一处）。
            //    ⛔ 裸的「数」不收（「数字」「多少笔数」）；⛔ 英文裸的 `count` 不收
            //    （`account` 里正夹着它 —— 同 `Asda`/`as` 那族坑）。
            "带我去看", "给我看分析", "给我看回顾", "给我看账单",
            "打开分析", "打开回顾", "看这个月的分析", "看上个月的分析",
            // ⚠️ 补的是既有「分析」那一对的对称缺口：「给我看上个月的回顾」此前
            //    **只靠裸词接住**，删了裸词就断了。⛔ 不顺手补「看这个月的账单」——
            //    实跑「看看这个月的账单一共多少」会被 7 字标记从「多少」(2) 手里抢走，
            //    那正是同一个坑的反向复发；账单只留「给我看账单」+ 既有的「切到账单」。
            "看这个月的回顾", "看上个月的回顾",
            "分析页", "回顾页", "切到分析", "切到账单", "跳到分析",
            "take me to the analysis", "take me to the review",
            // ⚠️ 面名取**屏幕上的英文**（`NavigationFace.title` = Analysis / Review /
            //    **Transactions**，⛔ 不是 "Bills"）；`ledger` 作为口语别名一起收 ——
            //    实查它不出现在任何其它能力行的标记里（`exportLedger` 收的是
            //    导出/备份/export/backup/csv…）。
            "take me to the transactions", "take me to the ledger",
            "show me the analysis", "open the analysis",
            "open the review", "show me the review", "switch to the analysis",
            // ⚠️ 这三条**能力表里从本波第一版起就在，动词表里却没有** ——
            //    实跑「go to the review」过了域闸却落 `.unclear`（摆 chips），
            //    而它是一句明确的导航。⇒ 两张表在这一族上补齐成同一份
            //    （「一张判据表被两处读时必须同一个匹配器」那条通则的动词/能力面）。
            "switch to the review", "go to the analysis", "go to the review",
            // ⭐ AW2-F03（2026-10-31）：四语补账单那一面的「show me / open + 面名」时，英文半边同批对齐
            //    （审计语料 `cf-en-nav-ledger-march`「show me the transactions from March」期待的就是导航，修前先验落空）。
            "show me the transactions", "open the transactions",
            "只数", "再数", "别数", "不要数", "不用数", "要数的分类", "数哪几",
            "count only", "also count", "stop counting", "don't count",
            // ⭐⭐ widget 柱子粒度（2026-09-02 ④）。⚠️ 域闸早就收着「小组件 / widget」，
            //    但域闸放行之后**一票先验都没有** —— 实跑「小组件柱子改成按天」
            //    `prior` 一票不命中 ⇒ 整句交给五选一 anyOf（§7-工程-19 那段碑的原话）。
            //    ⛔ **裸的「柱子」/ 裸的 `bars` 一个都不收**：「这几根柱子哪根最高」
            //    是一句看图的话，而 `bars` 在英文里还有别的意思；收的是
            //    **对象（那排柱子）+ 它长在哪（小组件）** 这个词组。
            //    ⛔ 裸的「按月」「按天」更不收：「按月统计一下」是一句**查账**，
            //    而它只有 2 字 —— 收了就是拿 2 字去和 `.query` 的「多少」(2) 赌表序。
            // ⭐ configure 家族（2026-09-06 实跑）：设置面的口语动作 —— 都是先验落空、模型票走偏的那几族
            "以后", "切成英文", "切成中文", "切换成", "换成繁体", "换成简体", "繁体中文", "简体中文",
            "加个锁", "加锁", "上锁", "就锁", "号开始算", "开始算", "改回自然月", "改成自然月", "换成自然月",
            // ⚠️ 裸「自然月」不收：「按自然月算这个月花了多少」是一句查账（949 句既有语料实跑翻掉）。
            "这期按", "按实际", "柱状图", "回执", "告诉我一声", "点评", "标成没看", "标成未读", "回顾标成",
            "是什么语言", "什么语言", "界面是什么", "操作流水", "看看你的", "撤销上一步", "撤回上一步",
            "次数卡", "也数", "不数", "数一下", "糊一下", "糊掉", "模糊掉", "显示出来", "≈",
            "switch to german", "switch to french", "switch to spanish", "switch to portuguese", "switch to chinese",
            "switch to english", "back in chinese", "back in english", "the interface", "lock the app", "the lock",
            "lock immediately", "face id", "calendar months", "cramped", "more room", "roomier", "hide the numbers",
            "hide the amounts", "unblur", "approximately", "approx symbol", "on the widget", "the widget",
            "review banner", "bring back", "action log", "as a spreadsheet", "for hmrc", "revert your last",
            "with others section", "with others card", "hide with others", "show with others",
            "tally card", "card taps", "card tap", "in dollars now", "in euros now", "in pounds now",
            "retroactively",
            "小组件柱子", "组件柱子", "widget柱", "小组件的柱", "主屏柱子",
            "柱子按月", "柱子按天", "柱子改成", "柱子换成",
            "widget bars", "widget bar", "bars on the widget", "widget chart",
        ], AssistantLexiconL10n.verbConfigure)),
        (.log, AssistantLexiconL10n.merge(base: [
            "记一笔", "记账", "记下", "花了", "花掉", "付了", "买了", "充值", "消费了",
            "spent", "paid", "bought", "log a", "log an", "add an expense",
            // ⭐ 2026-09-08 盲写 dev（prior-steals）：「钱被划走了」的完成体说法 ——「方代扣了8653.2 每个月都肉疼」
            //    「insurance went out this morning 187 same as every month」此前一票先验都没有，被周期词兜底抢成一张周期账卡。
            //    ⚠️ 「扣了」带完成体：「每月 15 号自动扣 2000」没有「了」，照旧是周期账；`went out` 7 字母只判词首，
            //    「how much went out last month」由「问句压过记账」拿回去（本机实跑 → query）。
            "扣了", "went out",
            // ⭐ 2026-09-05：储值卡充值的英文说法（`loaded 50 onto my Costa card`）。
            "loaded onto", "load onto", "loaded my",
            // ⭐ R-M4 档位动词一族（与 domainLexicon 同批加的那四个 —— 它们过了域闸
            //   还得有一票先验，否则「健身卡充了 500」交给标签白名单就是掷骰子）。
            //   ⚠️ 中英同批。⚠️ `aside` 单独收的理由同 domainLexicon 那条：
            //   「put 300 aside」里数字把词组劈开。
            "充了", "存了", "垫了", "借给",
            "topped up", "put aside", "set aside", "aside", "lent",
            // ⭐ 波 3 · B3-06（2026-09-02）：人情那一族的动作词。
            //   「给小张随了 800 的份子」过了域闸还得有一票先验，否则整句交给
            //   标签白名单 —— 而那是掷骰子（同 R-M4 那四个档位动词的理由）。
            //   ⛔ 裸的「随」不收（「随便」「随时」）；⛔ 英文裸的 `gift` 不收
            //   （`gift card` 是储值卡那一族）。
            "随了", "随礼", "随份子",
            "gave a gift", "gift money", "as a wedding gift",
        ], AssistantLexiconL10n.verbLog)),
    ]

    // MARK: contentTagging 标签白名单（闸门 ③）

    /// 自由标签 → 动词。**落不进表 = 这一票弃权**（不是「域外」——域外是三票合起来判的）。
    ///
    /// ⚠️ 标签是**主题**不是意图（P5 实测），所以这张表的绝大多数条目落在 `log`：
    /// 它真正的用处是回答「这句话跟花钱有关吗」。⛔ 别指望它区分记/查/改。
    /// ⚠️ 中文输入拿回来的标签基本是中文，英文条目留着是给英文输入用的。
    static let tagTable: [(verb: AssistantVerb, tags: [String])] = [
        (.teach, [
            "教程", "帮助", "使用方法", "指南", "说明",
            "tutorial", "help", "guide", "instruction", "onboarding", "faq",
        ]),
        (.query, [
            "统计", "汇总", "报表", "数据分析", "对比",
            "statistic", "summary", "report", "analytics", "comparison",
        ]),
        (.configure, [
            "设置", "配置", "偏好", "预算", "货币设置", "语言设置", "分类管理", "自动化",
            "settings", "preference", "configuration", "budget", "automation",
            // ⚠️「以后 X 都归到 Y」拿回来的标签是 `categorization` —— 一个只有
            //    「给东西归类」这个意思的词，落不进表就等于整句被判域外（实测撞到过）。
            // ⚠️ 2026-08-19 R-Q 补 `classification`：它与上面两个**是同一个意思**
            //    （规则句「以后 X 都归到 Y」在四语上拿回来的标签就是它），
            //    此前只是没被列出来 —— 六种语言一起受益，⛔ 不是给某一门语言开的口子。
            "categorization", "labeling", "classification",
        ]),
        (.log, [
            "记账", "支出", "消费", "花费", "开销", "购买", "付款", "账单", "财务", "理财",
            "餐饮", "美食", "购物", "交通", "出行", "娱乐", "日用", "超市", "咖啡",
            "expense", "spending", "purchase", "transaction", "payment", "receipt",
            "shopping", "dining", "grocery", "transport", "finance",
            // ⚠️ contentTagging 对中文输入**也会吐英文标签**（实测「星巴克 32」→
            //    `food and beverage`）。所以英文那一半不是「给英文输入用的」而已 ——
            //    它是同一批句子的另一种可能输出，收词要跟中文那一半一样全。
            "food", "beverage", "drink", "coffee", "restaurant", "meal",
        ]),
    ]

    /// ⭐⭐ **AFM 3 半边**（2026-09-22 标定；只在 iOS 27 / macOS 27 运行时经 `tagTableUnionAFM3` 并进查表）。
    ///
    /// iOS 27 / macOS 27 的端侧模型换成 AFM 3，`.contentTagging` 的词汇整套换代：AFM 2 吐抽象主题
    /// （`financial transaction` / `financial management` / `数学计算`），AFM 3 吐句子里的具体词
    /// （「wheres all me money going this month」→ `money` / `spending` / `budget`，「diesel 62 quid bp hagley rd」→
    /// `diesel` / `price` / `BP`）。上面那张 `tagTable` 是照 AFM 2 调的，套在 AFM 3 上投中率塌了一截。
    ///
    /// **标定数据**：本机 AFM 3 **Core Advanced** 档（20B / contextSize 8192）的全量 trace
    /// （`scratchpad/afm3-2026-09-22/out/now-afm3/`，2026-09-22）取 **dev 集 21 份 1772 句**，离线重算
    /// （`impl-I4-recalc.py`，⛔ 没重跑模型）；AFM 2 对照 = 同口径 dev 1768 句（`bd-corpus-final`，2026-09-08）：
    ///   · 旧表在 AFM 3 上：投票 580 / 投对 250 / 投错 330（投中率 43.1%）；在 AFM 2 上是 435 / 304 / 131（69.9%）；
    ///   · 旧表 ∪ 这半边在 AFM 3 上：投票 693 / 投对 457 / 投错 236（65.9%），落在期望域外句上的错票 12 → 12；
    ///   · 用 trace 记录的先验 / 域内信号 / 模型票按 `decideWithEvidence` 的顺序重放整句路由（只换标签这一票）：
    ///     对 1612 → 1623、问 62 → 53、错 98 → 96，**变差 0 句**（翻过来的 11 句：9 句从「摆 chips」到对、2 句从域外拒绝到对）。
    ///   ⛔ **held-out 一句没读**（`blind-user.*` 整份 + 各语料 `split: heldout` 的句）；标定时说的「等串行 trace 验」
    ///   已在 `e9e284ed`（2026-09-23 AFM 3 适配修复批，这半边是其中的 I4）的 T3 门里验过：同模型串行实跑审计语料，
    ///   **整批四处修法合计** held-out 155 句路由 128/12/15 → 130/10/15、整句 93 → 94，过→挂 0（报告 §2）；
    ///   I4 自己那一份：held-out 标签票变 33 句（弃权→对 17、错→对 10、对→错 4、弃权→错 2），变差的 6 张票
    ///   一句路由都没动（报告 §1「I4」那一节的门）。报告 = `docs/ai-audit-2026-09-06/afm3-adapt-fix-2026-09-22.md`
    ///   （2026-10-18 补，10-19 把整批与 I4 自己的数分开写）。
    ///   ⚠️ 只标定了 Core Advanced 档；8GB 机的 AFM 3 Core（3B / 4096）吐什么词一条没测。
    ///   ⚠️ fr / de / es / pt 一条没加：dev trace 里 `lang` 只有 zh 875 / en 897 句，四语零句。
    ///
    /// **收词门槛**（每个词后面：按子串命中的 dev 句数 / 期望是这个动词的占比）：出现 ≥ 3 句、纯度 ≥ 90%、
    /// ⛔ 一句期望域外的都不能命中、语义说得通。「钱」「money」「金额」「费用」这种泛财经词映 log 会误伤查账句
    /// （`money` 90 句里 53% 记账、`金额` 44 句 50%、`费用` 22 句 77%、`cost` 30 句 73% —— 都没进）；
    /// 店名 / 人名 / 菜名 / 数字 / 时间词（`星巴克` `tesco` `火锅` `32` `昨天`）再纯也不进：那是这一句的内容，不是词表。
    ///
    /// ⭐ **为什么是并集而不是换表**：AFM 3 也还吐旧表里的词 —— 同一份 dev 上旧表在 AFM 3 下仍投了 580 票
    /// （`budget` 96 句、`payment` 71 句、`comparison` 23 句、`购买` 14 句…），换表等于让这些句子弃权。
    /// 并集按动词序查（teach → query → configure → **edit** → log：前四个是 AFM 2 表的原序，edit 是 AFM 2 表
    /// 没有的动词，插在兜底的 log 前面；两种插法在 dev 上数字相同，取离旧序最近的那种）。
    ///
    /// ⭐ **三处有意的「同一个词、两张表各指一个动词」**（`AssistantRouterTagTableAFM3Tests` 钉死只有这三处）：
    ///   · `spending`：AFM 2 表放在 log，但 AFM 2 dev 里它一次都没出现（0 / 1768）；AFM 3 下它是最高频标签
    ///     （126 句）而 115 句是查账。并集里 query 排在 log 前 ⇒ 27 上落 query。⛔ AFM 2 那一行不动（26 上它本来就没投过票）。
    ///   · `expenses`（14 句 93% 查账）同理，压过 AFM 2 的 `expense`（log）；
    ///   · `expense claims`（3 句 100% 改账）压过 `expense`。
    ///
    /// **试过又拿掉的**（同一份 dev）：`price` 69 句 89.9% 且 1 句域外；`lock` 13 句 85%（`app lock` 落在 teach 句上）；
    /// `lunch` 9 句 89%；`gift` 7 句 86%；`bus` 5 句 80% 且「how much is the bus fare」期望域外 —— 它进表整句就从拒绝翻成 query；
    /// `correction` 6 句 100% 与 `transfer` 4 句 100% 在 AFM 3 上达标，但它们是 AFM 2 旧词 `error correction`
    /// （2 句域外 + 4 句 configure）/ `data transfer`（4 edit + 1 teach）的子串 —— 并集正是为了接住旧词，所以不能收。
    /// ⚠️ 并集之后剩下的 236 张错票，大头全是 AFM 2 的旧词在 AFM 3 上换了用法：`账单` 47（30 句是改账）、`payment` 27、
    /// `budget` 16、`花费` 15、`记账` 11 —— 这些行动不了（26 还要用），要止血只能再开一道 27 专用的排除表，本批没做。
    static let tagTableAFM3: [(verb: AssistantVerb, tags: [String])] = [
        (.teach, [
            "功能",            // 11 句 91%（`功能` / `功能库` / `储值卡功能` / `恢复功能`）
            "位置",            // 7 句 100%（「发票在哪标」→ `位置`：问「在哪儿做」正是 teach 的定义）
            "能力",            // 3 句 100%
            "functions",       // 8 句 100%
            "functionality",   // 3 句 100%（AFM 2 dev 里 `app functionality` 5 句也全是 teach）
            "capabilities",    // 8 句 100%（含 `app capabilities`）
            "tools",           // 4 句 100%
        ]),
        (.query, [
            "spending",        // 126 句 91%（碑在表头：AFM 2 表里它在 log）
            "expenses",        // 14 句 93%（`expenses` / `monthly expenses` / `daily expenses` / `medical expenses`；单数 `expense` 仍是 AFM 2 的 log）
            "remaining",       // 4 句 100%（「what's left on my gym card」）
        ]),
        (.configure, [
            "界面",            // 4 句 100%
            "main currency",   // 4 句 100%
            "primary currency",// 3 句 100%
            "recurring bill",  // 3 句 100%
        ]),
        (.edit, [
            "expense claims",    // 3 句 100%（压过 AFM 2 的 `expense`）
            "financial cleanup", // 3 句 100%
        ]),
        (.log, [
            "吃饭",            // 11 句 91%
            "买菜",            // 9 句 100%
            "借款",            // 8 句 100%（「小张借走500 说发工资就还」—— 借出去也是记一笔，R-M4 档位动词那一族）
            "转账",            // 3 句 100%
            "食物",            // 6 句 100%（AFM 2 dev 里 `食物` / `食物推荐` / `食物偏好` 7 句也全是 log；⚠️ 英文 `food` 在 AFM 3 上只 38%，没有对称收）
            "午饭",            // 4 句 100%
            "机票",            // 3 句 100%
            "dinner",          // 16 句 100%
            "taxi",            // 12 句 100%
            "loan",            // 12 句 92%
            "parking",         // 3 句 100%
            "hotel",           // 3 句 100%
            "flight",          // 3 句 100%（标签原文是 `flights`，收单数以便两种都命中）
        ]),
    ]

    /// 27 运行时真正查的表：`tagTable` ∪ `tagTableAFM3`，同名动词并到一起，动词序 teach → query → configure → edit → log
    /// （为什么是这个序、为什么并集：碑在 `tagTableAFM3` 表头）。⛔ 26 运行时不读它。
    static let tagTableUnionAFM3: [(verb: AssistantVerb, tags: [String])] = {
        func merged(_ verb: AssistantVerb) -> [String] {
            (Self.tagTable.first { $0.verb == verb }?.tags ?? [])
                + (Self.tagTableAFM3.first { $0.verb == verb }?.tags ?? [])
        }
        let order: [AssistantVerb] = [.teach, .query, .configure, .edit, .log]
        return order.map { (verb: $0, tags: merged($0)) }
    }()

    // MARK: 纯函数

    /// 归一化：小写 + 去掉全部空白 + ⭐ **弯撇号折成直撇号**。中文句子里空格是可有可无的，
    /// 「app 锁」和「app锁」必须命中同一条（表里两种写法都留着是给可读性用的）。
    ///
    /// ⭐⭐ **第三条是必需品，⛔ 别当成「顺手规范化」**（2026-09-02 波 3 收账批实测）：
    /// iOS 智能标点默认把键入的 `'` 换成 `’`（U+2019），而本仓多张表里的
    /// 「缩合形态单列」条目（`aren't shared` / `aren't for tax`，碑在 `actionMarkers`
    /// 的 `.setSplit` 那一段）写的全是**直撇号** ——⇒ 不折的话那条纪律在真机键入上
    /// **整条失效**。本机实跑（折之前）：
    ///  · `these aren’t shared any more` → `.recategorize` + 一次 `missingTargetCategory` 误拒；
    ///  · `these aren’t for tax any more` → `targetTaxTag = true`（**方向判反**）。
    /// ⚠️ 这两句逐字就是 App 自己在拒绝卡上教用户说的话
    /// （`SmartSettingsView` 的 `missingTargetSplit` / `missingTargetTax`）。
    /// ⚠️ 折叠只让**同一个字符的两种写法**互通，⛔ 不放宽任何一张表的值域；
    ///    也没有任何持久化的键从它派生（全部 100+ 调用点都是内存里的子串匹配 / 词表去重）。
    static func normalize(_ raw: String) -> String {
        String(raw.lowercased().compactMap { char -> Character? in
            if char.isWhitespace { return nil }
            if char == "\u{2019}" || char == "\u{2018}" || char == "\u{02BC}" { return "'" }
            // ⭐ 2026-09-05：港台写法「帐」折成「账」—— 与撇号那一折同一条纪律（同一个字的两种写法
            //    互通、不放宽任何值域）。审计语料实跑「把上个月所有滴滴的帐都改成交通」整句域外，
            //    因为「的帐都」≠「的账都」。⛔ 别去各张表里逐条补「帐」。
            if char == "帐" { return "账" }
            return char
        })
    }

    /// 代码词表命中。
    ///
    /// ⭐⭐ **2026-09-05 起两种匹配模式**（AI 接口审计批）—— 改之前先读完：
    ///  · **中日韩词 / 多词短语**：照旧按**归一化子串**认（汉字之间没有词边界；短语够长不会误伤）；
    ///    ⚠️ 唯一例外是 `domainWordBoundedPhrases` 那几条（B068 的 `class pass`）：子串命中后再过 `markerHit` 的词边界；
    ///  · **拉丁单词**（归一化后只含 ASCII 字母 / 连字符 / 撇号，原文不含空白）：
    ///    判在**原文小写串**上，**词首必须是词边界**（前一个字符不是 ASCII 字母；数字与汉字
    ///    都算边界，口径与 `LedgerWordBoundary.latinLetters` 逐字同源）；
    ///    **≤ 4 个字母的短词再要一道词尾边界**（`latinShortWordMax`）。
    ///
    /// 为什么：域内表按子串认时，`iou` 夹在 delicious / curious / previous / serious 里，
    /// `rent` 夹在 different / parent / current 里，`tally` 夹在 totally 里，`amount` 夹在
    /// paramount 里，`lent` 夹在 silent / excellent 里 —— 本机实跑「that was delicious」
    /// 「my parent is visiting」「how different is it」全部 `domain=true`，落点是一张
    /// 答非所问的卡（模型五选一无逃生门，必挑一个动词）。这一族此前已复发 ≥ 5 次
    /// （`Asda`⊃`as`、`Europa`⊃`euro`、`important`⊃`import`、`taxi`⊃`tax`），每次都是
    /// 拿掉一个裸词换成词组 —— 词表越长这条路越走不通。
    ///
    /// 为什么长词只要词首边界（前缀匹配）：`spend` → spending / `refund` → refunded /
    /// `budget` → budgets / `transaction` → transactions 这些屈折形态此前靠子串白拿，
    /// 整词匹配会把它们全丢掉（域内误拒是最贵的失败方向）；而 ≥ 5 个字母的词**从词首**
    /// 夹进别的词里的情形（`expense`⊄`expensive`）在英语里极少。短词反过来：`rent`
    /// 的前缀形态 rental / renting 本来就不是账本词，而 `buy` → buying / `blur` →
    /// blurring / `paid` → unpaid 这几个真会丢的，逐个补进表里（`buying` / `blurring` /
    /// `unpaid` / `unclaimed`）。
    /// ⚠️ **四语（fr/de/es/pt）那一半刻意不走词边界模式**（`AssistantLexiconL10n.domain` 的
    ///    条目照旧按子串认）：德语复合词把账本词接在**词尾**（Monatsbudget / Lebensmittelausgaben），
    ///    词首边界会整族丢掉，而本轮只审中英、四语语料量不到这一族。⚠️ 反过来，四语句子里
    ///    夹着的**英文**词（「setze mein Monatsbudget」里的 budget）此前靠英文条目的子串白拿，
    ///    改判词边界后就丢了 —— 本机对全部 949 句既有语料实跑，翻掉的恰好只有这一句（三份语料
    ///    各一次）+「turn off IOUs」，前者补 de 条目 `monatsbudget`、后者补 `ious`，再跑零翻转。
    static func hasDomainWord(_ utterance: String) -> Bool {
        let text = normalize(utterance)
        let lowered = utterance.lowercased()
        // ⭐ AW3 ㉑：报销意思上的「没报 / 还没报」（碑在 `unclaimedCJKPattern`）。
        if icuHit(unclaimedCJKPattern, text, caseInsensitive: false) { return true }
        return domainLexiconNeedles.contains { needle in
            domainNeedleMatches(needle, normalizedText: text, loweredText: lowered)
        }
    }

    /// ⭐ AW3 ㉑（2026-11-01，AW4-F04）：「还有多少没报」—— 报销那一维的门面问句（`LedgerQuerySettleState.outstanding` 的碑）修前整句域外：
    ///   `domainLexicon` 有「报销 / 垫付 / 回款」与英文 unclaimed，没有口语的「没报 / 还没报」，句里又没有金额与时段。
    ///   ⇒ 「没报」只在**报销的意思上**算：句末 / 小句末，或后面紧跟 的 / 完 / 呢 / 吗 / 了。⛔ 不进 `domainLexicon`（那张表按子串比）——
    ///   「我还没报名 / 还没报警 / 没报到 / 没报道 / 没报案 / 没报告 / 没报价」照旧域外。判在 `normalize` 之后的串上（空白已删）。
    static let unclaimedCJKPattern = #"没报(?=$|[，,。．.；;：:！!？?、…~～）)」』"'”]|的|完|呢|吗|了)"#

    /// `domainLexicon` 逐条**预先归一化**（§7-104 性能）：顺序与 `domainLexicon` 一一对应、条数相等。
    /// ⭐ 判据一个字没动 —— 只是把 `domainEntryMatches` 每调一次都要现算的那几样（`normalize` 两遍、
    ///   字母计数一遍、四语键查表一遍）挪到这里算一次。漂移读者在 `AssistantThreadSplitNameCollisionTests`。
    static let domainLexiconNeedles: [DomainNeedle] = domainLexicon.map(domainNeedle)

    /// 四语半边的条目（归一化键）—— 这些走子串，碑在 `hasDomainWord`。
    static let domainL10nKeys: Set<String> = Set(AssistantLexiconL10n.domain.all.map(normalize))

    /// 短词（≤ 这个字母数）要**两侧**词边界；更长的只要词首边界。
    static let latinShortWordMax = 4

    /// 通用改动词（碑在 `prior` 尾部那段）—— ⚠️ 只列**不带话题**的那几个（归一化后的形态）。
    static let genericConfigureVerbs: Set<String> = [
        "改成", "换成", "调成", "设成", "设为", "打开", "关掉", "关闭", "开启", "取消",
        "changemy", "setmy", "turnon", "turnoff",
    ]
    /// 既是 configure 话题词又是收入词的**发薪名词**（归一化形态；碑在 `prior` 里 `<income>` 那段）。
    /// ⚠️ 只列中英：四语的 zahltag / jour de paie / día de pago / dia de pagamento **刻意不进** ——
    ///    `LedgerSentenceRules.refusal` 今天没有四语的收入半边，把它们改路由成 log 只会落成一张
    ///    2130 的支出草稿（比今天的答非所问更贵）。`announcesPay` 用 `refusal == .income` 再锁一道，
    ///    所以这张表就算多列了也翻不了方向 —— 但别指望它替四语生效。
    static let payNounConfigureMarkers: Set<String> = ["发薪", "payday"]

    /// 改账期的说法：句里有它就还是在说「账期从哪天起」，⛔ 不是在报收入。
    /// ⚠️ 中文按子串（「发薪日 25」的「日」、「改成 25 号」的「号」）；英文过 `markerHit` 的词边界。
    static let paydayConfigureShapeWords: [String] = [
        "号", "日", "开始", "起算", "改", "设", "换", "调", "定", "每月",
        "is the", "is on", "on the", "start", "starts", "set", "change", "move", "update", "every", "each",
    ]

    /// **这句是在报「发薪的钱到了」吗**（2026-09-07 盲写 dev 批）。三道闸，缺一道就退回 configure（今天的落点）：
    ///  ① 记动词那一跳会按 `.income` 拒它（否则改路由只是把一张错卡换成另一张）；
    ///  ② 没有改账期的说法（`paydayConfigureShapeWords`）；
    ///  ③ 有一个钱数，且**不是**一个 1…31 的裸整数（「payday 25」「发薪日 25」说的是日子；
    ///     `AssistantDeltaSchema.monthPeriodDays` 是 1…28，而序数 25th 在 `amountCandidates` 里仍读成 25 ⇒ 按值挡）。
    /// 本机实跑（`--no-model`）：「payday 🙌 2130 in fae the nhs」「payday! 2800 landed」「发薪 5000」「今天发薪了 8000」
    /// ⇒ log/<income> → REFUSED income；「payday is the 25th so start ma month fae then」「payday 25」「set payday to 25」
    /// 「发薪日改成 25 号」「发薪日 25」「start my month on payday」照旧 configure/monthPeriodSet。
    static func announcesPay(_ utterance: String) -> Bool {
        guard LedgerSentenceRules.refusal(for: utterance) == .income else { return false }
        guard !mentionsAny(paydayConfigureShapeWords, in: utterance) else { return false }
        let amounts = LedgerSentenceRules.amountCandidates(in: utterance)
        guard let first = amounts.first else { return false }
        if amounts.count == 1, first.token.allSatisfy(\.isNumber), let day = Int(first.token), (1...31).contains(day) {
            return false
        }
        return true
    }

    /// 范围词 / 时段词（一批账的信号）。
    static let batchScopeWords: [String] = [
        "所有", "全部", "这些", "那些", "凡是", "这个月", "上个月", "本月", "今年", "去年", "上周", "这周",
        "有史以来", "的账", "的都", "都改", "都归",
        "all my", "all the", "all of", "every", "entries", "transactions", "last month", "this month",
        "this year", "last year", "last week", "this week", "everything",
    ]
    static let futureRuleWords: [String] = ["以后", "今后", "往后", "默认", "from now on", "in future", "going forward", "in the future", "by default"]

    /// ⭐⭐ 2026-09-06 AI 接口审计批 · 收官轮：**英文批量改账的「动作 ∧ 账本名词」形状**。
    ///
    /// 病灶是一条**中英不对称**（这条纪律在本仓复发的第七次）：同一批里中文半边补了
    /// 「的都改 / 都归到 / 那些账 / 删掉所有 / 清空账本…」十几条锚，英文半边只有
    /// 「delete all my / remove all the / recategorise all」三族 —— 于是 edit 语料实跑
    /// **中文 96/105 (91.4%) 对英文 62/102 (60.8%)**，而英文那 40 条失败里 **19 条错在动词跳**
    /// （`prior` 全落空 ⇒ 交给模型 ⇒ 被答成 log / configure：一句「把这批账归到某分类」
    /// 被答成一张**改设置**的确认卡）。
    ///
    /// ⚠️ 判据是**合取**，与 `hasAmountShape`（数字 ∧ 钱的说法）、`hasSpendingActivityShape`
    /// （数字 ∧ 消费活动词）同形 —— 裸的 `move` / `put` / `file` / `mark` 与账本无关
    /// （"move to London"、"put the kettle on"、"mark my words"），⛔ 一个都不单独收：
    /// · **第一档 动作词 ∧ 账本名词**（entries / entry / transactions / ledger / 的账 / 账本）；
    /// · **第二档 清除动作 ∧ everything** —— 「delete everything」这一句里一个账本名词都没有，
    ///   而在一个记账助手里它只可能是在说这本账；落点是一张**要按确认的删除卡**，⛔ 不是静默写入。
    ///
    /// ⭐⭐ **2026-09-07 · 中文那半欠的账**（红线②第八次）：上面这两档写完之后，中文
    /// **一条都进不来** —— 第一档的 `batchActionVerbs` 23 条全是拉丁词（中文句子结构上
    /// 一条都命中不了），第二档的另一半是英文字面量 `everything`（中文句子里不会出现）
    /// ⇒ 中文唯一的入口只剩第三档那 11 个**整句相等**的串，而真实句子一律带着时段 / 商户。
    /// 本机实跑（修前，`scripts/ailab/trace/run.sh --no-model`）：
    ///   「删掉这个月所有 Uber 的账」`unclear gate[D prior=-]`（带模型：**答成一张记 Uber 交通的草稿卡**）
    ///   「删掉今年所有账」`unclear gate[D prior=-]`（带模型：**答成 configure，51 选一 decodingFailure**）
    /// ⇒ 第一档的动作词那一格改成 `batchActionVerbs ∪ batchClearVerbs`。
    /// ⚠️ **英文半边逐字不动**：`batchClearVerbs` 的英文六条（delete / remove / wipe /
    ///   erase / clear out / get rid of）**全部**已在 `batchActionVerbs` 里 ⇒ 并集只多出
    ///   中文那五个清除动词。本机对仓内 3033 条语料实跑，改前改后**只有 5 句**不同，
    ///   全是中文批量删账从 `unclear` 变 `edit`，英文零翻转。
    ///
    /// ⛔⛔ **它在 `prior` 里放兜底段**（`best == nil` 之后）：于是「how do I delete an entry」
    /// 这类问路句先被 teach 的标记接走、「how many transactions do I have」先被 query 接走，
    /// ⛔ 不会被这条抢成一次批量删除。⚠️ 域闸那一票照旧**只开闸不投票**（红线⑥）。
    ///
    /// ⛔ 裸的 `clear` 刻意不收：它 5 个字母、只判词首边界 ⇒ `clearly` 会命中
    /// （同 `iou` ⊂ delicious 那一族）。收的是 `clear out` / `clear the`。
    static let batchActionVerbs: [String] = [
        "move", "put", "file", "wipe", "clear out", "clear the", "get rid of", "erase",
        "mark", "flag", "tag", "delete", "remove", "unshare", "reclassify",
        "recategorise", "recategorize", "take off", "take all",
    ]
    /// 清除动作（⛔ 比第一档的动作词窄：只有「把东西弄没」的那几个）。
    /// ⚠️ **两个读者**：第二档的 `everything` 合取，以及 2026-09-07 起第一档的动作词那一格
    /// （`batchActionVerbs ∪ 本表`）—— 中文的清除动词只住在这里，碑在 `hasBatchActionShape`。
    /// ⛔ 往这张表里加**英文**词之前先看一眼 `batchActionVerbs` 里有没有：并集是第一档的口径，
    /// 加一个那边没有的英文词就是**悄悄放宽第一档**（今天英文六条全在那边，并集对英文零差别）。
    static let batchClearVerbs: [String] = [
        "delete", "remove", "wipe", "erase", "clear out", "get rid of",
        "删掉", "删除", "清空", "清掉", "抹掉",
    ]

    /// ⭐⭐ **裸全量整句**（2026-09-06 AI 接口审计 · 第二跳参数批）。
    ///
    /// ## 病灶：闸开了、第二跳没跟上
    /// 上面第二档正是**同一批**为「delete everything」开的闸，碑上逐字写着
    /// 「落点是一张要按确认的删除卡」。而本机实跑（`scripts/ailab/trace/run.sh --no-model`）
    /// 那一句今天落在 `all=false per=thisPeriod UNSUPPORTED=needsNarrowerScope` ——
    /// 一次**误拒**：`LedgerEditRules.everythingMarkers` 每一条都要求一个账本名词
    /// （碑在那张表上），裸的 `everything` 结构上进不去。
    ///
    /// ## ⛔⛔ 判据是**整句相等**，⛔ 不是子串 —— 这是整条改动全部的安全性
    /// 裸的 `everything` 在仓内语料里**十次有九次是被修饰的**：
    ///   ·「delete everything **from last month**」（`ed-en-del-noscope`，期望 needsNarrowerScope）
    ///   ·「remove everything **I logged at Starbucks this month**」（期望 merchant=Starbucks）
    ///   ·「delete everything **over 200 this month**」（期望 amount=>200）
    ///   ·「把上个月的娱乐**全删掉**」（期望 category=娱乐）
    /// ⇒ 任何 `contains` 写法都会把这几句一起翻成**全表删除**，而那是红线上唯一
    ///   不可接受的方向。整句 `==` 把射程钉死在下面这 **11** 个字符串上：
    ///   **本机扫过仓内 3673 条语料，整句命中 1 条**（`edit.en` 的 `ed-en-all-bare`
    ///   「delete everything」，正是要修的那一句），含子串而不整句命中的 9 条一条都碰不到。
    ///
    /// ## 中英两半（⚠️ 对称的是机制，不是词）
    /// · **英文五条** = `LedgerEditRules.actionMarkers[.delete]` 的英文五条 × `everything`。
    ///   ⛔ `erase everything` **不收**：`erase` 在本表里、却**不在**那张动作表里 ——
    ///   本机实跑「erase everything」落成 `recategorize` + `missingTargetCategory`
    ///   （「erase all my entries」「erase the whole ledger」同病）。收一条走不通的路没有意义；
    ///   那条缺口另记，⛔ 别在这里顺手往动作表里塞 `erase`（那张表按裸子串认）。
    /// · **中文六条** 收的是**把总量说出口**的那几个（全 / 全部 / 全都 × 删了 / 删掉）。
    ///   ⛔ **「都删了」「都删掉」刻意不收**：「都」是对**已经提到的那批**做分配的副词
    ///   （「(那些)都删掉」自带一个前指话题），而 `ed-zh-neg-oos`
    ///   「帮我把微信里的聊天记录都删掉」逐字就长这样 —— 收词标准同
    ///   `splitMarkers` 收「取消共享」不收裸「共享」。
    ///   ⛔ **裸的「清空」不收**：这个 App 里它同时是「清空对话」的说法
    ///   （`inventory.zh` 的「把对话清空」），一个词指两件事时按红线选拒绝。
    /// ⛔ `delete the lot` 不收：`ed-en-all-fresh`「I want to start fresh, delete the lot」
    ///   的在案期望就是 `outOfScope`。
    ///
    /// ⚠️ 只掐**句末**的句号 / 叹号 / 问号（「delete everything!」「全删了。」）：
    ///   掐尾巴只会让串更短，⛔ 结构上不可能把一句更长的话变成表里的某一条。
    static let bareWipeSentences: [String] = [
        "delete everything", "remove everything", "wipe everything",
        "clear out everything", "get rid of everything",
        "全删了", "全删掉", "全部删了", "全部删掉", "全都删了", "全都删掉",
    ]

    /// 这**整句话**除了一个清除动词和一个全量词之外一个字都没有吗（碑在 `bareWipeSentences`）。
    /// ⛔ `==` 不是 `contains`；⛔ 别改成 `markerHit`（那是子串 + 词边界，射程完全不同）。
    static func isBareWipeSentence(_ utterance: String) -> Bool {
        let text = normalize(utterance)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?。！？"))
        guard !text.isEmpty else { return false }
        return bareWipeSentences.contains { normalize($0) == text }
    }
    /// 账本名词（**这本账里的行**的说法）。⛔ 不收 `ones` / `stuff` 这类代词。
    ///
    /// ⭐⭐ **中文那半的六条全量写法**（2026-09-07）：⛔ **裸的「账」一个字都不许收** ——
    /// 「账号」「账户」「记账方式」都含它（红线③：中文没有词边界，收词只能更长更专）。
    /// 收的是**「所有 / 全部」黏在「账 / 记录」上**的那六个串，逐字就是
    /// `LedgerEditRules.everythingMarkers` 的前六条 —— 第二跳早就认下它们，第一跳只认其中一条
    /// 就是一处新的 hop1/hop2 不对称（同一句话换个说法就掉回模型）。
    /// ⚠️ **黏着本身就是判据**，本机实跑逐条坐实（改前改后整行输出一字不差）：
    ///   「把所有记账方式都删掉」（「记」把两半劈开）·「删掉所有聊天记录」「删掉全部聊天记录」
    ///   （「聊天」把两半劈开）· `ed-zh-neg-oos`「帮我把微信里的聊天记录都删掉」——
    ///   四句一条都不命中这张表。
    /// ⚠️ 救到的那一句是 `ed-zh-all-year`「删掉今年所有账」：句里没有「的账」，
    ///   而「删掉」与「所有」之间隔着「今年」⇒ 动词表里的「删掉所有」也够不着。
    ///   另外五条在仓内 3033 条语料上**零射程**（只加「所有账」跑出的差集与六条全加**完全相同**），
    ///   收它们是为了把第二跳已经逐字认下的那个块补齐，⛔ 不是掺水。
    static let ledgerNounWords: [String] = [
        "entries", "entry", "transactions", "transaction", "ledger",
        "的账", "账本", "笔账", "这几笔", "那几笔",
        // ⛔⛔ **「所有记录 / 全部记录」2026-09-07 撤走（对抗验伪当场打穿）**：
        //   「把浏览器里的**全部记录**清掉」逐字就是这一条 ⇒ 一句清浏览记录被答成
        //   删光整本账的确认卡，而**换任何假朋友护栏都救不回来**（那一句里没有任何
        //   可擦的前缀）。它俩在仓内 3033 条语料上射程为零 ⇒ 红线⑥「别加没救到任何
        //   句子的词」与红线④「静默删错一批账不可接受」同时判它出局。
        //   ⚠️ 留下的四条全是「所有 / 全部」黏在「(的)账」上 —— 与救到 `ed-zh-all-year`
        //   的那一条**同一个结构**，⛔ 不是掺水。
        "所有账", "全部账", "所有的账", "全部的账",
    ]

    /// ⛔⛔ **「的账」的两个假朋友**（红线③的反面）：`的账` 逐字夹在「我**的账号**」
    /// 「我**的账户**」里 —— 那是 App 账户 / 一张储值卡，⛔ 不是账本里的行。
    /// 本机实跑（不加这条时）：「删掉我的账号」「把我的账户删除」双双从 `unclear`
    /// 翻成 `edit` + `needsNarrowerScope`（一张「要删哪些账」的拒绝卡）。
    /// ⚠️ 它判在**每一处出现**上，⛔ 不是整句一票否决：「把我的账户里星巴克的账都删掉」
    /// 两种出现都有，那一句照旧是 `edit`（本机实跑，改前改后同）。
    /// ⚠️ 只服务 `hasBatchActionShape` 的账本名词那一格；域内词表里的「的账」不受影响
    /// （那道闸开着不投票，碑在 `decideWithEvidence`）。
    /// ⚠️⚠️ **2026-09-07 对抗验伪把它从「的账号 / 的账户」放宽成裸的两条**：
    ///   带「的」那两条只护住了「我**的账号**」，护不住「删除**所有账号**」
    ///   「清空**所有账户**余额」「抹掉所有账户」—— 那一族逐条被新收的 3 字前缀
    ///   「所有账」吃进去，落点是 `all=true` 的**全表删除**。裸擦之后实测七句全部
    ///   回到 `unclear`，而四句目标句与「把我的账户里星巴克的账都删掉」
    ///   「把健身卡账户下的所有账都删掉」**逐行输出一字不变**（它们的账本名词落在别处的「的账」上）。
    static let ledgerNounFalseFriends: [String] = ["账号", "账户"]

    /// ⛔⛔ **常规规则句让路**：`always file Pret under Dining, and also the past entries`
    /// 是一条**立规则**（`ruleUpsertWithHistory`：规则 + 连历史一起改），⛔ 不是一批账 ——
    /// 而它逐字长成「动作 ∧ 账本名词」。评测台 P5 的 held-out 当场把它打出来
    /// （`cfg-rule-history-en`：arm A 从 configure 掉成 edit）。
    ///
    /// ⚠️⚠️ **它只喂这一条判据，⛔ 没并进 `futureRuleWords`**：那张表的作用是把
    /// `best.verb == .log / .edit` 整个翻成 configure，而「I **always** spend too much at Tesco」
    /// 是一句查账 —— 并进去就是拿一条回归换另一条。这里只让新判据**不生效**，
    /// 于是句子照旧落到模型那一跳，与改之前逐字相同。
    static let standingRuleWords: [String] = futureRuleWords + [
        "always", "every time", "whenever", "each time", "每次", "但凡", "只要是",
    ]

    static func hasBatchActionShape(_ utterance: String) -> Bool {
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        func any(_ words: [String]) -> Bool {
            words.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
        }
        // ⭐ 账本名词那一格：先把「的账」的两个假朋友换掉再判（碑在 `ledgerNounFalseFriends`）。
        // ⚠️⚠️ **换成一个空格、⛔ 不是删掉**：`normalize` 已经把空白全删干净 ⇒ 归一化词表里
        //   没有一条串含空格，一个空格既不可能是某条标记的一部分，也不可能把左右两截**接**成
        //   一条命中。直接删会：「删掉所有的账号记录」抹掉「的账号」之后拼出「所有记录」，
        //   账本名词那一格假命中（本机比对两种写法逐句坐实）。
        // ⚠️ 只擦 `text`：`spaced` 只服务拉丁标记（entries / transactions），假朋友是中文的。
        func anyLedgerNoun() -> Bool {
            var scrubbed = text
            for friend in ledgerNounFalseFriends {
                scrubbed = scrubbed.replacingOccurrences(of: friend, with: " ")
            }
            return ledgerNounWords.contains { markerHit($0, normalizedText: scrubbed, spacedText: spaced) }
        }
        guard !any(standingRuleWords) else { return false }
        // ⭐ 第三档：**裸全量整句**（碑在 `bareWipeSentences`）。⚠️ 它是**中文半边唯一的入口**——
        //   本机实跑（修前）：「全删了」「全部删了」「全部删掉」「全都删了」域闸一个词都没命中
        //   ⇒ 整句 `outOfScope`；「全删掉」「全都删掉」连 `prior=edit` 都已经拿到了、
        //   照样被域闸挡在外面（`domainSignal` 才是那道闸）。而同一形状的英文
        //   「delete everything」靠下面第二档的 `everything` 早就进来了 ——
        //   同一条判据只长了英文半边，正是本仓翻过七次的形状。
        //   ⛔ 修法**不是**往域内词表里加「全删」「都删掉」：那张表按子串认，
        //   `ed-zh-neg-oos`「帮我把微信里的聊天记录都删掉」会当场从 outOfScope 翻成 edit
        //   （本机实跑：那一句今天 `prior=edit/都删掉`，全靠域闸关着才没进来）。
        if isBareWipeSentence(utterance) { return true }
        // ⭐ 第一档：动作词 ∧ 账本名词。⚠️ 动作词那一格是**并集**（2026-09-07 中文批）——
        //   中文的清除动词只住在 `batchClearVerbs` 里，而英文六条并集前后逐字相同。
        if any(batchActionVerbs + batchClearVerbs), anyLedgerNoun() { return true }
        // ⭐ 第四档：**中文结清族的形状**（2026-09-07）—— 范围词 ∧ 结清动作 ∧ 账本名词。
        //   病例 `ed-zh-settle-claims`「所有星巴克的垫付都报销回来了」：修前 `prior=None`
        //   ⇒ 交给模型 ⇒ 答成 log（凭空一张草稿卡）。第二跳的 `LedgerEditRules
        //   .actionMarkers[.settle]` 早就逐条认下「报销回来了 / 回款了 / 收到报销…」，
        //   而**路由**那一跳一条都没有 —— 又一次「能选中这一档的词，选不中这个动词」。
        //
        // ⛔⛔ **为什么是形状而不是往 `verbMarkers[.edit]` 里加词**（对抗验伪打出来的）：
        //   那张表在 `prior` 的**长度比较段**，与 `.query` 的疑问词硬碰硬，而中文疑问句
        //   几乎总要垫一个词（一共 / 总共 / 有 / 大概）—— 护栏永远补不完。实测 9 句漏网，
        //   其中「垫付的都报销回来了一共多少」「上个月的垫付都报销回来了几次」
        //   会从**答对的查数**变成**整本账的结清卡**（`ed-zh-neg-query` 那条在案哨兵
        //   逐字禁止这个方向）。
        //   ⇒ 放在**兜底段**：任何 query 标记（多少 / 一共 / 几笔 / 几次…）都先赢，
        //     问句结构上抢不走（实测那 9 句改前改后逐字相同）。
        if any(["都", "所有", "全部", "全都"]),
           any(["报销回来了", "回款了", "收到报销", "报销到账", "结清了", "两清了"]),
           any(["垫付", "的账", "笔账", "账本", "这几笔", "那几笔"]) { return true }
        // ⭐ 第五档：**指示代词 + 「都是」+ 档位词**（2026-09-07）。
        //   病例 `ed-zh-kind-noscope`「这些都是报销」：修前 `prior=None` ⇒ 模型答 log
        //   ⇒ 一句**零筛选维、必拒**的话被答成一张凭空的草稿卡。它该落到改动词的**拒绝**上。
        // ⛔⛔ 判据带**指示代词头**是全部的安全性：「打车 45 块，都是报销」没有代词头
        //   ⇒ 形状不命中 ⇒ 照旧 `log/<amount>`（记一笔，那是对的）。
        // ⛔ 同样刻意放在兜底段：「这个月还有多少都是报销的」里 `query/多少` 是真标记，
        //   兜底段根本不跑 ⇒ 照旧 query。
        // ⛔⛔ **⛔ 不许把「都是 X」写进 `LedgerEditRules.actionMarkers[.setKind]`**
        //   （对抗验伪打穿的就是那一版）：那是一张**有序、首中即定案**的表，而「都是 + 值」
        //   是描述性从句、能嵌在别的动作句里 ⇒ 会把「星巴克那些都是报销的都归到健身卡」
        //   从 `.setAccount` 抢成 `.setKind`（落地卡翻成筛选维，静默改错一批账）。
        if any(["这些", "那些", "这几笔", "那几笔", "这几条", "那几条"]),
           any(["都是", "都算"]),
           any(["报销", "垫付", "共享", "分摊", "借出", "借入", "充值", "普通"]) { return true }
        if any(batchClearVerbs),
           markerHit("everything", normalizedText: text, spacedText: spaced) { return true }
        return false
    }

    static func mentionsBatchScope(_ utterance: String) -> Bool {
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return batchScopeWords.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }
    static func mentionsFutureRule(_ utterance: String) -> Bool {
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return futureRuleWords.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }

    // MARK: 删 / 改「已经记下的那一笔」的指令形状（v28，2026-10-31）

    /// ⭐⭐ **v28（2026-10-31）：删 / 改一笔账的指令被读成一张新支出草稿**（v27 new-findings NF-v27-1，写入方向）。
    ///
    /// 病例（v27 `0a4245f1` 零模型实测）：「borra el gasto de 35 €」「apaga a despesa de 20 €」「supprime la dépense de 12 €」「delete the £35 expense」
    /// —— 先验一个真标记都没命中，金额句式 `<amount>` 兜底 ⇒ 落记账 ⇒ 一张**可确认的同额支出草稿**（用户要删，App 递上一张「再记一笔」的卡）。
    /// 盲写 dev 集 set C（`scripts/ailab/audit-corpus/delete-blind-dev-20261031.json`，写的人没读过词表 / 源码 / 语料）在 v27 上：
    /// 删账 42 句里 25 句、改账 18 句里 5 句落成可确认草稿（「Move the £18.40 Uber to Transport」「mets les 48 € du resto dans la catégorie Loisirs」
    /// 「verschieb die 16 € vom Taxi in die Kategorie Verkehr」都是一张新草稿）。
    ///
    /// ⇒ 按**结构**认（⛔ 不按句子收词）：**删 / 改动词 + 指着一笔已有账的宾语 + 句里有一个数**。
    ///  · 动词：六语两族的祈使与不定式（礼貌请求框架「can you / pouvez-vous / kannst du / puedes / podes / 帮我」后面那个）、
    ///    西葡法的代词粘连（bórralo / apaga-a / supprime-la）、德语句末不定式（「… löschen?」「bitte korrigieren」）、
    ///    句末回指（「can you update it?」「corrige isso」「tu peux modifier ?」）、中文「删掉 / 去掉 / 移除 / 改成 …」；
    ///  · 宾语：限定词 + 账本名词（the … expense / el gasto / la dépense / die Ausgabe / a despesa / 的支出 · 的记录）、
    ///    限定词 + 金额（the £35 Tesco one / les 12,50 € / die 27 € / os 9,50 —— 一个金额点名的就是那一笔）、
    ///    限定词 + 名词 + de / à / von + 金额（le café à 3,80 / o jantar de 62 €）、西葡法省略名词（el de 39,95 / lo de 15 pavos）、
    ///    宾语在前 + 代词回指（「that £23 Uber, get rid of it」「A despesa de 18 €, apaga-a」「Die 11,99 von Disney+, lösch sie」）。
    ///  · 弱动词（cancel / annule / anula：在别处是退订、取消订单；quita / tira / retire / drop：在别处是取款、扔掉）⛔ 不认「限定词 + 金额」，
    ///    取消那几个只认账本记录名词（「cancel the £9.99 subscription」照旧走订阅那条路）。
    ///  · 「放进去」类（mets / pon / põe / coloca）在记账句里同样常见（「Cena 35 €, ponlo en Ocio」= 记一笔并归类），
    ///    ⇒ 只在宾语是**限定词 + 金额**（说的是已经记下的那一笔）且点了「分类」这个词、或代词回指句首的限定金额宾语时才算。
    ///  · 「move … to savings」是存钱，⛔ 不算改账。
    ///
    /// 落点（`prior` 给 `(.edit, "<entry-command>")`，尖括号哨兵：多轮层 `namesAnotherVerb` / `namesNonPatchVerb` 对它与改前的 `<amount>` 同档，
    /// 草稿卡 / 配置卡在场时的跟进行为一字不变；Siri 交接 `LogSentenceIntent.requiresAssistant` 看到非记账先验 ⇒ 交给助手，⛔ 不再递草稿）：
    ///  · 正常指令 ⇒ 改动词那一跳（单笔层 `EntryEditRules.pointsAtOneEntry` 认单数宾语，删账那一族落 `.deleteOne`）；
    ///  · `vetoed`（碑在 `vetoedEntryCommandLanding`）⇒ 路由落 `.unclear`（问一句）—— 改动词那一跳读不懂否定，交过去就是一张删除卡（拒绝 → 写入）。
    /// 失败方向：判多 = 一句支出落改动词再被拒或问一句（零写入）；判漏 = 回到 v27 的草稿。
    enum EntryCommandKind: Equatable, Sendable { case delete, amend }
    struct EntryCommand: Equatable, Sendable {
        let kind: EntryCommandKind
        /// 被否定 / 撤回、问句、过去时陈述、删账句里又记一笔、或「我付了 … , 删掉它」这种回指刚说的那一笔的撤回 ⇒ 只问一句。
        let vetoed: Bool
        /// 宾语是一笔（单数账本名词、或一个金额点名的那一笔）。复数账本名词（gastos / expenses）留给批量那条路。
        let singular: Bool
        /// 过去时陈述或问句（「我已经删了 35 元的那笔」「35 元的那笔删了吗」「did I delete …?」）：落改动词就是一张删除卡 ⇒ 真标记先验也一样问一句。
        var statementOrQuestion = false
    }

    private static let ecE = #"(?![\p{L}\p{N}])"#
    /// 小句起点：句首或标点之后（⚠️ 小数点不算 —— 12.50 的点两边都是数字）。
    private static let ecStart = #"(?:^|(?:[,，;；:：!?。！？¿¡()"“”]|(?<!\d)\.(?!\d)|\s[-–—]\s)\s*)"#
    /// 指令前的客套 / 请求框架（礼貌请求后面跟的是不定式：pouvez-vous supprimer / puedes eliminar / podes eliminar；德语不定式在句末，见下）。
    private static let ecFiller = #"(?:please|pls|plz|ok|okay|hey|just|so|then|now|can\s+you|could\s+you|would\s+you|will\s+you|can\s+u|i\s+want\s+to|i\s+wanna|i'd\s+like\s+to|i\s+would\s+like\s+to|i\s+need\s+to|help\s+me|go\s+ahead\s+and|kindly|you\s+can|let's|lets|would\s+you\s+mind|do\s+you\s+mind|could\s+you\s+possibly|i\s+need\s+you\s+to|i\s+want\s+you\s+to|i'd\s+like\s+you\s+to|i\s+would\s+like\s+you\s+to|we\s+need\s+to|you\s+need\s+to|s'il\s+te\s+pla[iî]t|s'il\s+vous\s+pla[iî]t|stp|svp|tu\s+peux|vous\s+pouvez|peux-tu|pouvez-vous|pourriez-vous|pourrais-tu|tu\s+pourrais|vous\s+pourriez|je\s+voudrais\s+que\s+(?:tu|vous)|j'aimerais\s+que\s+(?:tu|vous)|il\s+faudrait\s+que\s+(?:tu|vous)|tu\s+veux\s+bien|vous\s+voulez\s+bien|je\s+veux|je\s+voudrais|j'aimerais|il\s+faut|merci\s+de|bitte|mal|kannst\s+du|k(?:ö|oe)nntest\s+du|k(?:ö|oe)nnten\s+sie|k(?:ö|oe)nnen\s+sie|ich\s+m(?:ö|oe)chte|ich\s+will|ich\s+w(?:ü|ue)rde\s+gerne?|w(?:ü|ue)rdest\s+du|w(?:ü|ue)rden\s+sie|por\s+favor|porfa|puedes|podr[íi]as|podr[íi]a|puede|quiero|quisiera|quer[íi]a|querr[íi]a|necesito|hay\s+que|me\s+gustar[íi]a|ay[úu]dame\s+a|vale|oye|voc[êe]\s+pode|voc[êe]\s+podia|voc[êe]\s+poderia|pode|podes|poderia|podia|consegues|consegue|conseguia|d[áa]\s+para|dava\s+para|quero|queria|preciso\s+de|preciso|gostaria\s+de|tens\s+de|olha)"#
    /// 只给句末回指那一种用：真正对着助手说的请求框架（⛔ 不收 need to / just —— 「need to update it」可能在说手机要升级）。
    private static let ecRequestFrame = #"(?:please|pls|plz|can\s+you|could\s+you|would\s+you|will\s+you|can\s+u|would\s+you\s+mind|voc[êe]\s+pode|tu\s+peux|vous\s+pouvez|peux-tu|pouvez-vous|pourriez-vous|pourrais-tu|tu\s+pourrais|vous\s+pourriez|merci\s+de|bitte|kannst\s+du|k(?:ö|oe)nntest\s+du|k(?:ö|oe)nnten\s+sie|k(?:ö|oe)nnen\s+sie|por\s+favor|puedes|podr[íi]as|podr[íi]a|pode|podes|poderia|podia)"#
    private static let ecDet = #"(?:the|that|this|my|those|these|an?|la|le|les|cette|ce|cet|ces|ma|mon|mes|une?|die|der|den|dem|das|diese[rnms]?|meine[nm]?|mein|eine[nm]?|ein|el|los|las|ese|esa|este|esta|esos|esas|aquel|aquella|mis?|lo|o|os|as|esse|essa|esses|essas|aquele|aquela|meu|minha|um|uma)"#
    /// 账本名词（单数）。⚠️ 只在「删 / 改动词 + 宾语」里认，⛔ 不是开闸词（「Gasto de 35 € en Mercadona」照旧是一笔记账）。
    private static let ecLedgerNounSingular = #"(?:expense|entry|transaction|charge|payment|purchase|item|record|receipt|one|d[ée]pense|[ée]criture|op[ée]ration|achat|paiement|pr[ée]l[èe]vement|d[ée]bit|ligne|montant|entr[ée]e|ausgabe|buchung|eintrag|zahlung|transaktion|posten|kauf|abbuchung|betrag|beleg|gasto|apunte|movimiento|cargo|pago|registro|compra|asiento|importe|recibo|transacci[óo]n|entrada|despesa|lan[çc]amento|pagamento|transa[çc][ãa]o|movimento|registo|d[ée]bito|tal[ãa]o)"#
    private static let ecLedgerNounPlural = #"(?:expenses|entries|transactions|charges|payments|purchases|items|records|receipts|ones|d[ée]penses|[ée]critures|op[ée]rations|achats|paiements|pr[ée]l[èe]vements|lignes|entr[ée]es|ausgaben|buchungen|eintr(?:ä|ae)ge|zahlungen|transaktionen|abbuchungen|betr(?:ä|ae)ge|belege|gastos|apuntes|movimientos|cargos|pagos|registros|compras|asientos|importes|recibos|transacciones|entradas|despesas|lan[çc]amentos|pagamentos|transa[çc][õo]es|movimentos|registos|d[ée]bitos)"#
    /// 「取消」那几个弱动词只认的**记录**名词（⛔ 付款 / 扣款 / 订单类：cancel the payment 可能是在停一笔周期付款）。
    private static let ecLedgerRecordNoun = #"(?:expenses?|entry|entries|transactions?|records?|items?|d[ée]penses?|[ée]critures?|op[ée]rations?|entr[ée]es?|lignes?|ausgaben?|buchung(?:en)?|eintrag|eintr(?:ä|ae)ge|gastos?|apuntes?|movimientos?|registros?|asientos?|entradas?|despesas?|lan[çc]amentos?|registos?|movimentos?)"#
    private static let ecCurrencyWord = #"(?:€|£|\$|¥|￥|eur(?:o|os)?|gbp|pounds?|quid|bucks?|pavos|pelas|balles|m(?:ä|ae)use|usd|dollars?|reais)"#
    /// 一个数（可带币种）。⚠️ 后面不许紧跟字母 / 数字：「12th」不是金额。
    private static let ecNum = #"(?:[£€$¥￥]\s?)?\d[\d.,]*(?:\s?"# + ecCurrencyWord + #")?(?![\p{L}\p{N}])"#
    /// 宾语里夹着的修饰词（⛔ 介词 / 连词 / 代词：「remove me from the expense」「remove Tom from the £35 one」不是删那一笔）。
    /// ⭐ v31：修饰词也可以是一个金额（「get rid of the duplicate £24.99 Amazon charge」—— 修前 `[^\s,.;!?]+` 认不了带小数点的 £24.99，整句落成一张可确认的 24.99 草稿）。
    private static let ecModifier = #"(?:(?:(?!(?:from|to|in|on|at|of|for|with|and|or|but|me|him|her|them|us|it|you|de|du|des|à|au|aux|von|vom|zu|zum|mit|em|no|na|para|con|en|et|und|y|e|que|qui|which|who)\s)[^\s,.;!?]+|[£€$¥￥]\s?\d[\d.,]*\d|\d[\d.,]*\d\s?(?:€|£|\$|eur|gbp))\s+)"#
    private static let ecObjLedger = #"(?:(?:"# + ecDet + #")\s+|l')?"# + ecModifier + #"{0,3}?(?:"# + ecLedgerNounSingular + "|" + ecLedgerNounPlural + ")" + ecE
    private static let ecObjRecord = #"(?:(?:"# + ecDet + #")\s+|l')"# + ecModifier + #"{0,3}?"# + ecLedgerRecordNoun + ecE
    private static let ecObjAmount = #"(?:(?:"# + ecDet + #")\s+|l')"# + ecNum
    private static let ecObjNounOfAmount = #"(?:(?:"# + ecDet + #")\s+|l')(?:[^\s,.;!?]+\s+){1,3}?(?:de|d'|à|a|au|von|vom|f(?:ü|ue)rs?|(?:ü|ue)ber|of|for|at|do|da|dos|das|del|du|des)\s*"# + ecNum
    private static let ecObjElided = #"(?:el|la|lo|los|las|o|a|os|as|celle|celui|celles|ceux)\s+(?:de\s+|d')"# + ecNum
    /// O5：限定词 + 一至四个词 + 「我记下 / 刚加的」关系从句（the coffee I logged / el café que apunté / le café que j'ai ajouté /
    /// den Kaffee, den ich eingetragen habe / o café que registei）—— 金额可以在别处（「…, it was £3.50」），从句本身就是在指一笔已有的账。
    private static let ecObjLogged = #"(?:(?:"# + ecDet + #")\s+|l')(?:[^\s,.;!?]+\s+){1,4}?(?:(?:that\s+|which\s+)?i\s+(?:just\s+|already\s+)?(?:logged|added|entered|recorded|put\s+in|saved)|que\s+(?:acabo\s+de\s+(?:apuntar|anotar|a[ñn]adir|registrar|meter|poner)|(?:apunt[ée]|anot[ée]|a[ñn]ad[íi]|registr[ée]|met[íi]|puse))|que\s+(?:je\s+viens\s+d'(?:ajouter|enregistrer|noter|saisir)|j'ai\s+(?:ajout[ée]e?|enregistr[ée]e?|not[ée]e?|saisie?|mise?))|(?:die|den|das)\s+ich\s+(?:gerade\s+|eben\s+)?(?:eingetragen|erfasst|hinzugef(?:ü|ue)gt|gebucht)|que\s+(?:acabei\s+de\s+(?:registar|registrar|anotar|adicionar|p[ôo]r|meter|lan[çc]ar)|(?:registei|registrei|anotei|adicionei|pus|lancei)))"#
    private static let ecObjAny = #"(?:"# + [ecObjLedger, ecObjAmount, ecObjNounOfAmount, ecObjElided, ecObjLogged].joined(separator: "|") + ")"
    /// 句首的限定宾语（宾语在前的那几种）。
    private static let ecObjHead = #"(?:"# + [ecObjLedger, ecObjAmount, ecObjNounOfAmount, ecObjElided, ecObjLogged].joined(separator: "|") + ")"
    private static let ecObjDefiniteAmount = #"(?:"# + [ecObjAmount, ecObjElided].joined(separator: "|") + ")"

    /// ⭐ v31：口语删词（nuke / ditch / zap / axe / trash / scrub / junk / kill / lose · raye / biffe / ôte · tacha · risca）与删词同档（held-out 句形描述：词表以外的删账动词或习语）。
    /// ⭐ AW2.1（2026-10-31）：补西语 usted 档 / 葡语 você 档的祈使（borre / elimine / suprima / descarte / tache —— 词表里原来只有 tú 档）。
    ///   修前「Suprima el gasto de 3 €」「Descarte o café de 3 €」「Elimine 3 €」都是一张**可确认的同额支出草稿**（要删的那一笔被递成「再记一笔」）；
    ///   「Elimine o café de 3 €」落 unclear（过去时那一条另有碑，`ecPtDeterminer`）。改动词那一跳读同一份：单笔层先问这里（`EntryEditRules.actionPrior`）。
    ///   这几个词都只在动词位上算（小句起点或客套之后、后面跟宾语）—— 与整张表同一个口径，⛔ 不按子串。
    ///   ⛔ 没收 quite（英语词；西语 usted 档那一句本来就被过去时那一条问一句）与 saque（葡语「saque」是取款）。
    private static let ecDeleteStrong = #"(?:delete|delte|delet|deleet|remove|erase|scrap|undo|bin|wipe|get\s+rid\s+of|nuke|ditch|zap|axe|trash|scrub|junk|kill|lose|strike|chuck|toss|dump|throw\s+(?:away|out)|cross\s+(?:out|off)|wipe\s+out|strike\s+out|raye[rz]?|biffe[rz]?|[ôo]te[rz]?|tacha[rs]?|taches|tache|descarta[rs]?|descartes|descarte|risca[rs]?|risque|deleting|removing|erasing|scrapping|wiping|binning|getting\s+rid\s+of|supprime[rz]?|supprimes|supprimiez|efface[rz]?|effaces|effaciez|enl[èe]ves?|enleviez|enlever|enlevez|l(?:ö|oe)sch(?:e|en)?|entfern(?:e|en)?|streich(?:e|en)?|borra[rs]?|borres|borre|elimina[rs]?|elimines|elimine|suprime|suprimir|suprimas|suprima|apaga[rs]?|apague|apagues|exclui[rs]?|exclua|remove[rs]?|remova|removas)"#
    /// ⭐ AW3 ㉒（2026-11-01）：补西葡的 cancela / cancele / canceles（与 anula 一族同档；西语 usted 的 cancele 与漏了重音的过去式同形 ⇒ 过去时那一条否决、问一句）。
    private static let ecDeleteCancel = #"(?:cancel|void|annule[rz]?|storniere|stornier|stornieren|anula[rs]?|anules|anule|cancela[rs]?|canceles|cancele)"#
    private static let ecDeleteWeak = #"(?:drop|retire[rz]?|quita[rs]?|quites|deshaz|deshacer|tira[rs]?|tire|tires|desfaz|desfazer|desfa[çc]a|vire[rz]?|saca[rs]?|saques)"#
    private static let ecAmend = #"(?:change|correct|fix|edit|update|amend|modify|adjust|move|mark|recategori[sz]e|reclassify|changing|correcting|fixing|editing|updating|amending|modifying|adjusting|changer|changez|changiez|modifie[rz]?|modifies|modifiiez|corrige[rz]?|corriges|corrigiez|d[ée]place[rz]?|marque[rz]?|rectifie[rz]?|[ée]dite[rz]?|(?:mets|mettez|mettre)\s+[àa]\s+jour|(?:ä|ae)nder(?:e|n)?|korrigier(?:e|en)?|verschieb(?:e|en)?|markier(?:e|en)?|bearbeite(?:n)?|berichtige(?:n)?|aktualisiere(?:n)?|cambia[rs]?|cambies|cambie|modifica[rs]?|modifiques|modifique|corregir|corrijas|mueve|mover|muevas|mueva|marca[rs]?|marques|edita[rs]?|edites|rectifica[rs]?|rectifique|actualiza[rs]?|actualice|muda[rs]?|mude|mudes|altera[rs]?|altere|alteres|corrigir|corrija|mova|movas|edite|atualiza[rs]?|atualize|actualize)"#
    private static let ecPut = #"(?:put|mets|mettez|mettre|pon|poner|mete|meter|p[õo]e|p[ôo]r|coloca[rs]?|coloque|passe[rz]?|passa[rs]?|pasa[rs]?)"#
    /// 代词粘连 / 连字符代词的祈使（西葡法）：本身就指着一样已经在那儿的东西。
    /// ⭐ AW2.1：西语 usted 档（bórrelo / elimínelo / suprímalo / descártelo / táchelo）与葡语 você 档（suprima-o / descarte-o）同档 ——
    ///   修前「El café de 3 €, bórrelo」是一张可确认的 3 € 草稿。
    private static let ecCliticDelete = #"(?:s[áa]cal[oa]s?|t[áa]chal[oa]s?|desc[áa]rtal[oa]s?|b[óo]rral[oa]s?|b[óo]rrame(?:l[oa])?|elim[íi]nal[oa]s?|elim[íi]name(?:l[oa])?|qu[íi]tal[oa]s?|qu[íi]tame(?:l[oa])?|supr[íi]mel[oa]s?|an[úu]lal[oa]s?|canc[ée]lal[oa]s?|an[úu]lel[oa]s?|canc[ée]lel[oa]s?|deshazl[oa]|b[óo]rrel[oa]s?|elim[íi]nel[oa]s?|supr[íi]mal[oa]s?|desc[áa]rtel[oa]s?|t[áa]chel[oa]s?|(?:apaga|apague|elimina|elimine|remove|remova|exclui|exclua|tira|tire|anula|anule|cancela|cancele|suprima|descarte)-(?:a|o|as|os|la|lo|las|los)|(?:supprime|efface|enl[èe]ve|retire|annule|supprimez|effacez|enlevez|retirez|annulez)-(?:la|le|les|moi))"#
    /// ⭐ AW3 ⑨（2026-10-31，AW2.1 交出来的第 4 条）：「El café de 3 €, **edítalo** / **actualízalo**」修前是一张可确认的 3 € 草稿，
    ///   对照句「cámbialo」落改动词 —— 子串预检 `ecQuickStems` 用 `edit` / `actualiz`，配不上带重音的「edít / actualíz」，整句进不了这一族。
    ///   同族一并补齐（零模型实测修前都是可确认草稿）：西语 tú「rectifícalo」、**usted 档**（cámbielo / modifíquelo / corríjalo / muévalo /
    ///   márquelo / edítelo / actualícelo / rectifíquelo，与 AW2.1 给删账补的 usted 档同一个理由）、葡语「modifica-o / modifique-o」、
    ///   法语「édite-le」「mets-le à jour」；不带代词的 usted / você / vous 祈使（Modifique / Actualice / Corrija / Mueva / Cambie / Rectifique、
    ///   Édite、Mettez à jour …）进 `ecAmend`。德 / 英没有这一类缺口（ändere ihn / bearbeite ihn / edit it / update it 修前就落改动词）。
    private static let ecCliticAmend = #"(?:c[áa]mbial[oa]s?|c[áa]mbiale|modif[íi]cal[oa]|corr[íi]gel[oa]|corr[íi]gele|mu[ée]vel[oa]|m[áa]rcal[oa]|ed[íi]tal[oa]|actual[íi]zal[oa]|rectif[íi]cal[oa]|c[áa]mbiel[oa]s?|modif[íi]quel[oa]|corr[íi]jal[oa]|mu[ée]val[oa]|m[áa]rquel[oa]|ed[íi]tel[oa]|actual[íi]cel[oa]|rectif[íi]quel[oa]|(?:muda|mude|altera|altere|corrige|corrija|move|mova|marca|marque|edita|edite|atualiza|atualize|modifica|modifique)-(?:a|o|as|os|la|lo|las|los)|(?:change|modifie|corrige|d[ée]place|marque|[ée]dite|changez|modifiez|corrigez|d[ée]placez|marquez|[ée]ditez)-(?:la|le|les|moi)|(?:mets|mettez)-(?:la|le|les)\s+[àa]\s+jour)"#
    private static let ecCliticPut = #"(?:p[óo]nl[oa]s?|m[ée]tel[oa]s?|p[áa]sal[oa]s?|(?:p[õo]e|coloca|coloque|passa|passe)-(?:a|o|as|os|la|lo|las|los|no|na)|(?:mets|mettez|passe|passez)-(?:la|le|les))"#
    /// ⭐ AW3 ⑰（2026-11-01，协调者裁定）：**西法葡祈使改动词打头 + 限定词 + 物品 + de / à + 金额**（「Edita el café de 3 €」「Modifie le café de 3 €」
    ///   「Corrige o café de 3 €」「Cambia el taxi de 12 €」）—— 修前是一张可确认的同额草稿（「Cambia …」那几句落配动词、零候选），
    ///   英文同义句「Edit the £3 coffee」落改动词（英文的金额贴在限定词后面，`ecObjAmount` 就接住了；西法葡是「物品 + de + 金额」的语序）。
    ///   动词只收 ⑨ 那几族的**祈使**（西 tú / usted、法 tu / vous、葡 tu / você；西葡另收 tú 的否定式，让「No edites el café de 3 €」走同一道否决
    ///   ⇒ 问一句，同英文「Don't edit the £3 coffee」）。⛔ 不收裸形与常见支出名词同形的动词：法 change / changez（bureau de change、frais de change）、
    ///   葡 muda / mude / mudes（a muda、mudança）。⚠️ 西语 usted 的 cambie 与漏了重音的过去式 cambié 同形 ⇒ 过去时那一条照旧否决、问一句（同 v28 的 elimine / borre）。
    private static let ecAmendImperativeRomance = #"(?:cambia|cambie|cambies|modifica|modifique|modifiques|corrige|corrija|corrijas|edita|edite|edites|actualiza|actualice|actualices|mueve|mueva|muevas|marca|marque|marques|rectifica|rectifique|rectifiques|modifie[sz]?|corrigez|[ée]dite[sz]?|d[ée]place[sz]?|marquez|rectifie[sz]?|(?:mets|mettez)\s+[àa]\s+jour|altera|altere|alteres|atualiza|atualize|atualizes|move|mova|movas)"#
    /// ⑰ 的宾语：限定词**紧跟动词**（⛔ 不收不定冠词 un / una / une / um / uma —— 「Edita un café de 3 €」不是在指一笔已有的账）+ 一至三个词 + de / à … + 金额。
    private static let ecRomanceDefiniteDet = #"(?:el|la|los|las|mi|mis|tu|tus|ese|esa|esos|esas|este|esta|estos|estas|aquel|aquella|aquellos|aquellas|le|les|mon|ma|mes|ton|ta|tes|ce|cet|cette|ces|o|a|os|as|meu|minha|meus|minhas|teu|tua|teus|tuas|esse|essa|esses|essas|estes|aquele|aquela|aqueles|aquelas)"#
    private static let ecObjRomanceNounOfAmount = #"(?:"# + ecRomanceDefiniteDet + #"\s+|l')(?:[^\s,.;!?]+\s+){1,3}?(?:de|d'|à|a|au|do|da|dos|das|del|du|des)\s*"# + ecNum
    /// ⭐ AW3.1 A（2026-11-01，协调者裁定）：**英文取消动词**的宾语 —— 限定词（the / that / this / my；⛔ 不收 a / an：「Cancel a £3 coffee」不是在指一笔已有的账，
    ///   同 ⑰ 不收不定冠词）+ **带币种的金额** + 物品（至少一个词）。「Cancel the £3 coffee」「cancel the 12 € taxi」修前是一张可确认的同额草稿，
    ///   同义的「delete the £35 expense」「Delete the £3 coffee」落改动词 —— 取消那一族（`ecDeleteCancel`）只认记录 / 账本名词宾语（v31 为「cancel the £9.99 subscription」留的口）。
    ///   英文的金额贴在限定词后面（西法葡是「物品 + de + 金额」的语序，⑰ / ㉒）。⚠️ 金额必须带币种：「Cancel the 3 o'clock meeting」「Cancel the 3 day trip」
    ///   里的数不是钱（零模型实测修前修后都落域外）。闸同 ⑰ / ㉒（`entryCommand`）：「Cancel the £9.99 Netflix subscription」「Cancel the £3000 budget」
    ///   照旧落配动词，「Cancel my Netflix subscription £9.99」形状本来就配不上。过去时与陈述照旧记账（「Cancelled the gym, £30 fee」「cancellation fee 20」：
    ///   动词不是祈使的 cancel，配不上）。⛔ 没收介词语序「Cancel the coffee for £3」与不带物品的「Cancel the £3」（不在裁定的形状里，README 已知清单）。
    ///   ⚠️ 落改动词之后照旧过删账那一族的否决：带问号的请求（「Could you cancel the £3 coffee?」）同「Can you delete the £3 coffee?」问一句；
    ///   「Cancel that £3 coffee」开头的「cancel that」本身是撤回说法（`retractionMarkersEN`），同修前的「Cancel that £35 expense」问一句。
    private static let ecObjEnglishMoneyFirst = #"(?:the|that|this|my)\s+"# + ecMoneyMarked + #"\s+[^\s,.;!?]+"#
    /// 回指宾语（宾语在前、或句末请求）：英 it / that …、德 sie / es …、西葡 eso / isso …。
    private static let ecPronoun = #"(?:it|that|this|them|those|that\s+one|this\s+one|isso|isto|aquilo|eso|esto|sie|es|ihn|das)"#
    /// 德语句末不定式（「kannst du die 3,40 … entfernen?」「die Ausgabe … bitte löschen」）。
    private static let ecGermanDeleteInf = #"(?:l(?:ö|oe)schen|entfernen|streichen|stornieren|rausnehmen|herausnehmen|wegmachen)"#
    private static let ecGermanAmendInf = #"(?:(?:ä|ae)ndern|korrigieren|anpassen|verschieben|bearbeiten|berichtigen|aktualisieren|umbuchen)"#
    /// 句里点了「分类」（「放进去」类动词那一支的闸）。
    private static let ecCategoryWord = #"(?:cat[ée]gorie|categor[íi]a|kategorie|category|rubrique)"#
    /// 存钱的落点（「move the £500 to savings」= 存钱，⛔ 不算改账）。
    private static let ecSavingsWord = #"(?:savings?|isa|pot|[ée]pargne|ahorros?|poupan[çc]a|spar\w*|livret)"#

    private static func ecPatterns(_ verb: String, _ object: String) -> String {
        ecStart + #"(?:"# + ecFiller + #"\s+){0,3}"# + ecNegOrAsk + #"(?:(?:me|nos)\s+)?"# + verb + #"(?:\s+(?:me|moi|mal|bitte|doch|por\s+favor|please|pls|just|du|sie|s'il\s+(?:te|vous)\s+pla[iî]t|stp|svp|vite|now|ahora|agora|j[áa]|maintenant|sofort|schnell|kindly)){0,2}\s+"# + object
    }
    /// 动词前的否定 / 问句头（「don't delete …」「no borres …」「ne supprime pas …」「não apagues …」「did I delete …」）——
    /// 认出来是为了**否决**（落 unclear），⛔ 不是为了当指令执行：修前这几种一律是一张可确认的同额草稿。
    private static let ecNegOrAsk = #"(?:(?:don't|dont|do\s+not|never|please\s+don't|did\s+(?:i|you|we)|no|ne|n'|n[ãa]o|nunca|jamais)\s*(?:(?:me|te|se|lo|la|le|los|las|o|a|l')\s*)*)?"#
    /// 带币种的数（强删除动词可以直接跟它：「delete £35」）。
    private static let ecMoneyMarked = #"(?:[£€$¥￥]\s?\d[\d.,]*|\d[\d.,]*\s?(?:€|£|\$|eur(?:o|os)?|gbp|pounds?|quid|bucks?))(?![\p{L}\p{N}])"#

    /// 删账那一族（拉丁五语）。
    private static let ecDeletePatterns: [String] = [
        ecPatterns(ecDeleteStrong, #"(?:"# + ecObjAny + "|" + ecMoneyMarked + ")"),
        // ⭐ v31：取消那几个也认账本名词（「annule le paiement Amazon de 19,99 €」「cancel the £12 payment」修前是一张可确认草稿）；「cancel the £9.99 subscription」照旧走订阅（subscription 不是账本名词）。
        ecPatterns(ecDeleteCancel, #"(?:"# + ecObjRecord + "|" + ecObjLedger + "|" + ecObjElided + "|" + ecObjLogged + ")"),
        ecPatterns(ecDeleteWeak, #"(?:"# + ecObjLedger + "|" + ecObjNounOfAmount + "|" + ecObjElided + "|" + ecObjLogged + ")"),
        // take … off / away · nimm … raus（可分动词，宾语夹在中间）。⚠️ 英文「take the £20 out」是取现，⛔ 不收 out；
        // 「take out / take off the … expense」那种动词在前的只认账本名词。
        ecStart + #"(?:"# + ecFiller + #"\s+){0,3}(?:take\s+"# + ecObjAny + #"(?:\s+[^\s,.;!?]+){0,4}?\s+(?:off|away)|(?:nimm|nehm(?:e|t)?)\s+"# + ecObjAny + #"(?:\s+[^\s,.;!?]+){0,4}?\s+(?:raus|heraus)|take\s+off\s+"# + ecObjAny + #"|take\s+out\s+"# + ecObjLedger + ")" + ecE,
        // 代词粘连 / 连字符代词（句中任何位置都是一个对着已有东西的祈使）
        #"(?<![\p{L}\p{N}])"# + ecCliticDelete + ecE,
        // 宾语在前 + 回指：「that £23 Uber on Friday, get rid of it」「Die 11,99 von Disney+, lösch sie bitte」
        ecStart + ecObjHead + #"[^.;!?]{0,80}?(?:,|，|\s)\s*(?:"# + ecFiller + #"\s+){0,2}(?:"# + ecDeleteStrong + "|" + ecDeleteCancel + "|" + ecDeleteWeak + #")\s+"# + ecPronoun + ecE,
        // 德语句末不定式
        ecStart + #"(?:"# + ecFiller + #"\s+){0,3}"# + ecObjHead + #"[^.;!?]{0,60}?\s(?:bitte\s+)?"# + ecGermanDeleteInf + #"(?:\s+(?:bitte|lassen))?\s*(?:[?.!]|$)"#,
        // 账本名词作主语 + 「可以去掉了」的说法（没有删除动词）：「der Eintrag kann weg」「that entry shouldn't be there」「ese apunte no va」
        // 「esse registo não fica」——⚠️ 只认点名了账本名词的句子，「no va / não fica / sobra」还要落在小句末尾（「el gasto no va a ser …」不是）。
        ecStart + #"(?:(?:"# + ecDet + #")\s+|l')(?:"# + ecModifier + #"{0,3}?"# + ecLedgerNounSingular + "|" + ecNum + #"(?:\s+[^\s,.;!?]+){0,3}?)"# + #"(?:-l[àa])?[^.;!?]{0,30}?\s(?:(?:can|should|must)\s+go(?!\s+(?:through|out|ahead|on|in|into|to|up|down|under))|needs?\s+to\s+go|needs?\s+(?:deleting|removing)|has\s+to\s+go|(?:should|must|needs?\s+to|has\s+to)\s+be\s+(?:deleted|removed|erased)|shouldn't\s+be\s+(?:there|here|in\s+there)|doesn't\s+belong|(?:peut|doit)\s+(?:partir|sauter|dispara[îi]tre|[êe]tre\s+supprim[ée]e?)|(?:kann|muss|soll|darf)\s+(?:jetzt\s+|bitte\s+)?(?:weg|raus|gel(?:ö|oe)scht\s+werden|entfernt\s+werden)|(?:puede|debe|tiene\s+que)\s+(?:irse|desaparecer|quitarse|borrarse|eliminarse)|(?:pode|deve|tem\s+de|tem\s+que)\s+(?:sair|desaparecer|ser\s+apagad[oa]|ser\s+eliminad[oa])|(?:sobra|no\s+va|n[ãa]o\s+fica|n'a\s+rien\s+(?:à|a)\s+faire\s+l[àa])\s*(?:[,.;!?]|$))"#,
        // 句末请求：「…, delete it please」「…, bitte löschen」「… tu peux le supprimer ?」
        #"(?:^|[,，;；:：!?。！？]|\s[-–—]\s)\s*(?:"# + ecRequestFrame + #"\s+){0,2}(?:l[ae]\s+|les\s+)?(?:"# + ecDeleteStrong + "|" + ecGermanDeleteInf + #")(?:\s+"# + ecPronoun + #")?(?:\s+(?:please|pls|bitte|por\s+favor|stp|svp))?\s*[?.!]*\s*$"#,
        // ⭐ AW3 ㉒：西法葡**取消动词**祈使打头 + 限定词 + 物品 + de + 金额（⑰ 的同一个形状与同一道闸，碑在 `ecCancelImperativeRomance`）。
        //   ⚠️ 必须排倒数第二：下标 = `ecRomanceImperativeCancelIndex`（不是回指型；句里点了一条能力 ⇒ 不算，见 `entryCommand`）。
        ecPatterns(ecCancelImperativeRomance, ecObjRomanceNounOfAmount),
        // ⭐ AW3.1 A：英文「cancel + 限定词 + 带币种的金额 + 物品」（碑在 `ecObjEnglishMoneyFirst`）。
        //   ⚠️ 必须排最后：下标 = `ecEnglishCancelIndex`（同一道闸，不是回指型）。
        ecPatterns("cancel", ecObjEnglishMoneyFirst),
    ]
    /// ⭐ AW3 ㉒（2026-11-01，协调者裁定）：⑰ 的形状推广到**取消动词**（「Anula el café de 3 €」「Annule le café de 3 €」「Cancela o táxi de 12 €」修前是一张可确认的同额草稿 ——
    ///   取消那一族只认记录 / 账本名词宾语，v31 为「cancel the £9.99 subscription」留的口）。动词：西 tú anula / cancela、法 annule / annulez、葡 tu anula / cancela 与 você anule / cancele，
    ///   外加 tú 的否定式 anules / canceles（「No anules …」整句被否定 ⇒ 问一句）。⚠️ 西语 usted 的 anule / cancele 与漏了重音的过去式同形 ⇒ 过去时那一条否决、问一句（同 ⑰ 的 cambie）。
    ///   闸同 ⑰：句里点了一条能力（「Cancela la suscripción de Netflix de 12 €」「Annule l'abonnement Netflix de 9,99 €」「Cancela el presupuesto de 3000 €」）⇒ 不算，照旧落今天的落点。
    private static let ecCancelImperativeRomance = #"(?:anula|anule|anules|cancela|cancele|canceles|annule|annulez)"#
    private static let ecRomanceImperativeCancelIndex = ecDeletePatterns.count - 2
    /// ⭐ AW3.1 A：英文取消那一条的下标（排最后）。
    private static let ecEnglishCancelIndex = ecDeletePatterns.count - 1
    /// 带闸的删账形状（㉒ 与 AW3.1 A）：句里点了一条能力 ⇒ 不算（`entryCommand`）；被闸挡下的句子 ⛔ 不落记账（AW3.1 B，`gatedEntryCommandBareSentence`）。
    private static let ecGatedDeleteIndexes: Set<Int> = [ecRomanceImperativeCancelIndex, ecEnglishCancelIndex]
    /// 改账那一族（拉丁五语）。
    private static let ecAmendPatterns: [String] = [
        ecPatterns(ecAmend, #"(?:"# + [ecObjLedger, ecObjAmount, ecObjElided, ecObjLogged].joined(separator: "|") + ")"),
        #"(?<![\p{L}\p{N}])"# + ecCliticAmend + ecE,
        // 「放进去」类：限定金额宾语 + 点了「分类」；或句首限定金额宾语 + 代词粘连的「放进去」（「el de 41 € … ponlo en Ropa」）
        ecPatterns(ecPut, ecObjDefiniteAmount) + #"[^.;!?]{0,50}?"# + ecCategoryWord,
        ecStart + ecObjDefiniteAmount + #"[^.;!?]{0,60}?(?<![\p{L}\p{N}])"# + ecCliticPut + ecE,
        // 宾语在前 + 回指
        ecStart + ecObjHead + #"[^.;!?]{0,80}?(?:,|，|\s)\s*(?:"# + ecFiller + #"\s+){0,2}"# + ecAmend + #"\s+"# + ecPronoun + ecE,
        // 德语句末不定式
        ecStart + #"(?:"# + ecFiller + #"\s+){0,3}"# + ecObjHead + #"[^.;!?]{0,60}?\s(?:bitte\s+)?"# + ecGermanAmendInf + #"(?:\s+(?:bitte|lassen))?\s*(?:[?.!]|$)"#,
        // 句末请求：「…, can you update it?」「… tu peux modifier ?」「… bitte anpassen」「…, corrige isso」
        #"(?:^|[,，;；:：!?。！？]|\s[-–—]\s)\s*(?:"# + ecRequestFrame + #"\s+){1,2}(?:l[ae]\s+|les\s+)?(?:"# + ecAmend + "|" + ecGermanAmendInf + #")(?:\s+"# + ecPronoun + #")?(?:\s+(?:please|pls|bitte|por\s+favor|stp|svp))?\s*[?.!]*\s*$"#,
        #"(?:^|[,，;；:：!?。！？]|\s[-–—]\s)\s*"# + ecAmend + #"\s+(?:isso|isto|eso|esto|it|that)(?:\s+(?:please|pls|por\s+favor))?\s*[?.!]*\s*$"#,
        // ⭐ AW3 ⑰：西法葡祈使改动词打头 + 限定词 + 物品 + de + 金额（碑在 `ecAmendImperativeRomance`）。⚠️ 必须排最后：
        //   下标 = `ecRomanceImperativeAmendIndex`（不是回指型；句里点了一条能力 ⇒ 不算，见 `entryCommand`）。
        ecPatterns(ecAmendImperativeRomance, ecObjRomanceNounOfAmount),
    ]
    /// ⭐ AW3 ⑰：上面那条在 `ecAmendPatterns` 里的下标。它的宾语是「限定词 + 任意一至三个词 + de + 金额」—— 比别的改账形状宽，
    ///   「Cambia el presupuesto a 3000 €」「Modifie le budget à 3000 €」「Cambia la regla de Uber de 12 €」也长这样（零模型实测：不加闸就从配动词被抢成改动词）
    ///   ⇒ 只在句里**一条能力都没点**时算（`AssistantCapabilityMatcher.markerCandidates` 为空）；点了预算 / 存钱目标 / 周期账 / 规则的照旧走配动词。
    private static let ecRomanceImperativeAmendIndex = ecAmendPatterns.count - 1   // = 8（排最后）
    /// ⭐ v31：删账的第二批形状（v31 dev 集 G 与 held-out 句形描述；修前全是同额可确认草稿）：
    ///  ① 「从清单里拿掉」：删 / 拿 / 划 + off the list · de la liste · aus der Liste · de la lista · da lista · 从列表里 —— 这张「清单」就是账本，宾语不必是账本名词
    ///    （「retire de la liste les 7,50 € du pressing」「tira da lista o Pingo Doce de 6,80 €」「strike the £8 parking charge off the list」）；
    ///  ② 「take X off」：句首祈使、宾语带限定词、off 后面是句读 / the list / please（「take the Costa coffee off, £6.80」；「take £5 off the bill」是打折 ⛔）；
    ///  ③ 德语没有限定词的宾语在前 + 句末不定式（「Lidl 6,80 € bitte aus der Liste streichen」「Rewe 23 € bitte löschen」）；
    ///  ④ 德语宾语在前 + 打发式的尾巴（「Die 12,50 vom Bäcker – weg damit」「doppelt eingetragen, die 9,99 von Netflix, kann weg」）。
    /// ③ ④ 是回指型（宾语在前、动作在后），与既有的德语句末那一条同档（`anaphoric`）。
    /// ⭐ AW2.1：① 的西语 / 葡语动词表补 usted / você 档祈使（「Apague da lista o café de 3 €」「Borre de la lista el café de 3 €」修前是可确认草稿）。
    private static let ecDeletePatternsV31: [String] = [
        #"(?<![\p{L}\p{N}])(?:take|strike|cross|knock|remove|get|scratch|delete)(?![\p{L}\p{N}])[^.;!?]{0,50}?(?<![\p{L}\p{N}])(?:off|from|out\s+of)\s+(?:the|my|this)\s+list(?![\p{L}\p{N}])"#
            + #"|(?<![\p{L}\p{N}])(?:retire[rz]?|enl[èe]ve[rz]?|sors|sortez|sortir|[ôo]te[rz]?|raye[rz]?|vire[rz]?|supprime[rz]?|efface[rz]?)(?![\p{L}\p{N}])[^.;!?]{0,50}?(?<![\p{L}\p{N}])de\s+(?:la|ma|cette)\s+liste(?![\p{L}\p{N}])"#
            + #"|(?<![\p{L}\p{N}])aus\s+(?:der|meiner|dieser)\s+liste(?![\p{L}\p{N}])[^.;!?]{0,30}?(?<![\p{L}\p{N}])(?:streichen|l(?:ö|oe)schen|entfernen|nehmen|rausnehmen|raus|tilgen)(?![\p{L}\p{N}])|(?<![\p{L}\p{N}])(?:streich(?:e|en)?|l(?:ö|oe)sch(?:e|en)?|entfern(?:e|en)?|nimm|nehm(?:e|en)?)(?![\p{L}\p{N}])[^.;!?]{0,40}?(?<![\p{L}\p{N}])aus\s+(?:der|meiner|dieser)\s+liste(?![\p{L}\p{N}])"#
            + #"|(?<![\p{L}\p{N}])(?:saca[rs]?|quita[rs]?|tacha[rs]?|tache|borra[rs]?|borre|elimina[rs]?|elimine|suprima|descarte|qu[íi]tame|s[áa]came)(?![\p{L}\p{N}])[^.;!?]{0,50}?(?<![\p{L}\p{N}])de\s+(?:la|mi|esta)\s+lista(?![\p{L}\p{N}])"#
            + #"|(?<![\p{L}\p{N}])(?:tira[rs]?|tire|retira[rs]?|retire|apaga[rs]?|apague|remove[rs]?|remova|risca[rs]?|risque|elimina[rs]?|elimine|exclua|suprima|descarte)(?![\p{L}\p{N}])[^.;!?]{0,50}?(?<![\p{L}\p{N}])(?:da|desta|fora\s+da)\s+lista(?![\p{L}\p{N}])"#
            + #"|(?:从|在)(?:列表|清单|账单|记录|账本)(?:里|中|上)?(?:把)?[^，,。；;！!？?]{0,15}?(?:删|去掉|拿掉|划掉|移除|清除|撤)"#,
        ecStart + #"(?:"# + ecFiller + #"\s+){0,3}take\s+(?:the|that|this|my)\s+(?:[^\s,.;!?]+\s+){0,4}?off(?:\s+(?:the\s+list|my\s+list|please|pls))?\s*(?:[,.;!?]|$)"#,
        ecStart + #"(?:[\p{L}\p{N}'’&+\-]+\s+){0,3}?"# + ecNum + #"(?:\s+[^\s,.;!?]+){0,3}?\s+(?:bitte\s+)?(?:aus\s+der\s+liste\s+)?(?:l(?:ö|oe)schen|entfernen|streichen|rausnehmen|herausnehmen|wegmachen|stornieren)(?:\s+bitte)?\s*[.!?]*\s*$"#,
        ecNum + #"[^.;!?]{0,40}?(?:[–—\-,:]\s*|\s)(?:weg\s+damit|raus\s+damit|kann\s+weg|muss\s+weg|darf\s+weg|soll\s+weg|kann\s+raus|muss\s+raus|bitte\s+weg|weg\s+bitte|vergiss\s+(?:es|die|den|das)|kann\s+gel(?:ö|oe)scht\s+werden|soll\s+gel(?:ö|oe)scht\s+werden|brauch(?:e)?\s+ich\s+nicht\s+mehr)\s*[.!?]*\s*$"#,
    ]
    /// ⭐ v31：德语「请把那一笔的某一格改掉」的问句 / 祈使（held-out 句形描述：以问句提出的「更正商户名」）——
    ///   kannst du / könntest du / würdest du … + 一格的名字（Händler / Laden / Name / Kategorie / Betrag / Datum …）+ ändern / korrigieren / umbenennen …；
    ///   或 ändere / korrigiere … + 那一格。句里照旧要有一个数（整族的总闸）。
    private static let ecAmendPatternsV31: [String] = [
        #"(?<![\p{L}\p{N}])(?:kannst|k(?:ö|oe)nntest|w(?:ü|ue)rdest|k(?:ö|oe)nnten|w(?:ü|ue)rden)\s+(?:du|sie)(?![\p{L}\p{N}])[^.;!?]{0,80}?(?<![\p{L}\p{N}])(?:h(?:ä|ae)ndler(?:name[n]?)?|laden|shop|gesch(?:ä|ae)ft|namen?|kategorie|betrag|datum|konto|beschreibung|notiz)(?![\p{L}\p{N}])[^.;!?]{0,40}?(?<![\p{L}\p{N}])(?:(?:ä|ae)ndern|korrigieren|umbenennen|anpassen|berichtigen|aktualisieren|umstellen|setzen)(?![\p{L}\p{N}])"#,
        #"(?:^|[,，;；:：!?。！？]\s*)(?:bitte\s+)?(?:(?:ä|ae)ndere|korrigiere|berichtige|setze)(?![\p{L}\p{N}])[^.;!?]{0,60}?(?<![\p{L}\p{N}])(?:h(?:ä|ae)ndler(?:name[n]?)?|laden|shop|gesch(?:ä|ae)ft|namen?|kategorie|betrag|datum)(?![\p{L}\p{N}])"#,
    ]
    /// 葡语独有的限定词（西语写 el / la / ese / un …）。只给过去时那一条判「不带重音的 elimine / anule 是哪一门语言」用。
    private static let ecPtDeterminer = #"(?:o|a|os|as|esse|essa|esses|essas|aquele|aquela|aqueles|aquelas|meu|minha|meus|minhas|um|uma|uns|umas)(?![\p{L}\p{N}])"#
    /// 过去时陈述（「I deleted the £35 expense」「j'ai supprimé la dépense de 12 €」「borré el gasto de 35 €」）：⛔ 不是一笔支出，也不是指令 ⇒ 只问一句。
    private static let ecPastPatterns: [String] = [
        ecStart + #"(?:(?:i|i've|i\s+have|we|we've|you|you've|already|just)\s+){1,3}(?:deleted|removed|erased|scrapped|binned|cancell?ed|changed|corrected|fixed|edited|updated|moved)\s+"# + #"(?:"# + [ecObjLedger, ecObjAmount, ecObjElided].joined(separator: "|") + ")",
        #"(?<![\p{L}\p{N}])(?:j'ai|tu\s+as|as-tu|avez-vous|vous\s+avez|on\s+a)\s+(?:d[ée]j[àa]\s+)?(?:supprim[ée]|effac[ée]|enlev[ée]|retir[ée]|annul[ée]|modifi[ée]|corrig[ée]|chang[ée]|d[ée]plac[ée])\s+"# + ecObjAny,
        #"(?<![\p{L}\p{N}])(?:hab(?:e)?|hast|hat|haben)\s+(?:ich\s+|du\s+)?"# + ecObjAny + #"[^.;!?]{0,40}?(?:gel(?:ö|oe)scht|entfernt|gestrichen|storniert|ge(?:ä|ae)ndert|korrigiert|verschoben)"# + ecE,
        // ⭐ AW2.1（2026-10-31）：不带重音的 elimine / anule 同时是西语过去式（eliminé / anulé 漏了重音）与**葡语 você 档祈使**。
        //   后面紧跟葡语限定词（o / a / esse / um …，`ecPtDeterminer`）⇒ 只可能是葡语祈使（西语过去式后面接的是 el / la / ese …）——
        //   修前「Elimine o café de 3 €」在这里被读成「我已经删了」⇒ 路由落 unclear（问一句），改动词那一跳却读成删除，两跳不一致。
        //   ⚠️ 西语的「Elimine el gasto de 3 €」「Borre el café de 3 €」照旧问一句：不带重音时它与过去式真的分不开（v28 那一档的本意）。
        #"(?<![\p{L}\p{N}])(?:borr[ée]|borraste|elimin(?:é|e(?!\s+"# + ecPtDeterminer + #"))|eliminaste|quit[ée]|quitaste|suprim[íi]|anul(?:é|e(?!\s+"# + ecPtDeterminer + #"))|cancel(?:é|e(?!\s+"# + ecPtDeterminer + #"))|cancelaste|cambi[ée]|correg[íi]|(?:he|has|hemos)\s+(?:borrado|eliminado|quitado|suprimido|anulado|cancelado|cambiado|corregido))\s+"# + ecObjAny,
        // ⚠️ 葡语过去式 excluí 必须带重音（不带重音的 exclui 是现在时 / 祈使 —— set C「exclui o gasto de 7,90 …」是一句删账指令）。
        #"(?<![\p{L}\p{N}])(?:apaguei|apagaste|eliminei|eliminaste|removi|removeste|excluí|tirei|anulei|cancelei|mudei|alterei|corrigi)\s+"# + ecObjAny,
    ]
    /// 否定 / 撤回（删账那一族看整句：「delete the £35 expense — actually no, keep it」⇒ 问一句）。
    /// ⚠️ 葡语的 no / na 是介词（em + o）⇒ 「no」只在小句起点、或紧挨着动词 / 宾语代词时算否定。
    private static let ecNegationBroad = #"(?<![\p{L}\p{N}'])(?:don't|dont|do\s+not|never|not|nope|keep|wait|leave\s+it|ne|n'|pas|jamais|garde[rz]?|attends|nicht|kein(?:e|en)?|nie|niemals|behalte|behalt|warte|nunca|jam[áa]s|tampoco|d[ée]ja(?:lo|la)?|mant[ée]n|mant[ée]m|mantenha|n[ãa]o|deixa|deixe)(?![\p{L}\p{N}])|(?:^|[,，;；:：!?¿¡]\s*)no(?![\p{L}\p{N}])|(?<![\p{L}\p{N}])no\s+(?:(?:me|te|se|lo|la|le|los|las)\s+)*(?:borres|elimines|quites|suprimas|anules|cambies|modifiques|corrijas|muevas|toques|lo|la)(?![\p{L}\p{N}])"#
    /// 否定只看动词：改账句里常带对比否定（「ponlo en Ropa, no en Hogar」「it's not Eating Out」），那不是在否定指令。
    /// ⭐ AW3 ⑰：补 actualices / rectifiques / atualizes —— ⑰ 收了这几个否定式，否决这一道必须同样认得（否则「No actualices el café de 3 €」会落改动词）。
    private static let ecNegatedAmend = #"(?<![\p{L}\p{N}'])(?:don't|dont|do\s+not|never|no\s+need\s+to|ne\s+(?:l[ae]\s+|les\s+|l')?|n'|no\s+(?:(?:me|te|lo|la|le|los|las)\s+)*|n[ãa]o\s+(?:(?:o|a|me)\s+)*)(?:"# + ecAmend + #"|cambies|modifiques|corrijas|muevas|toques|mudes|alteres|corrijas|actualices|rectifiques|atualizes)(?![\p{L}\p{N}])|(?<![\p{L}\p{N}])nicht\s+"# + ecGermanAmendInf + #"|(?<![\p{L}\p{N}])"# + ecAmend + #"(?![\p{L}\p{N}])[^.;!?]{0,60}\bnicht\s*[.!?]*\s*$"#
    /// 一句里第一人称说「我付了 / 买了」（回指型删 / 改指令遇到它 ⇒ 多半是在撤回刚说的那一笔，交改动词那一跳就会去删上一张回执）。
    private static let ecFirstPersonPayment = #"(?<![\p{L}\p{N}])(?:paid|bought|spent|pay[ée]e?s?|achet[ée]e?s?|bezahlt|gezahlt|gekauft|pagu[ée]|pagado|compr[ée]|paguei|comprei|gastei)(?![\p{L}\p{N}])|付了|花了|买了|付款了|支付了"#
    /// 删账句里又记一笔（「delete the £35 expense and log £30 instead」）：落改动词就会丢掉后半句 ⇒ 问一句。
    private static let ecLogAgain = #"(?:,|，|;|；|\band\b|\by\b|\bet\b|\bund\b|\be\b|然后|再)\s*(?:(?:please|then|also|luego|después|despues|puis|ensuite|dann|depois|y)\s+)*(?:log|add|record|enter|put\s+in|apunta|anota|a[ñn]ade|agrega|registra|ajoute|enregistre|note|trag|eintragen|regista|adiciona|acrescenta)(?![\p{L}\p{N}])"#

    // 中文那一半（⚠️ 中文没有词边界：宾语头必须是账本名词或「那笔 / 那个」这种指示，金额与宾语在同一小句里）。
    private static let zhDeleteVerb = #"(?:删掉|删除|删了|删去|去掉|抹掉|撤销|撤掉|撤回|划掉|移除|清除|清掉|作废|拿掉|去除|抹去|撤了|撤下|删)"#
    private static let zhAmendVerb = #"(?:改成|改为|改到|改一下|改下|改改|修改|更改|更正|改正|挪到|移到|移去|标成|标为|放到|归到|算到|调成|换成|调整)"#
    private static let zhLedgerHead = #"(?:支出|记录|账目|账(?![户号])|开销|消费|花费|流水|那笔|这笔|那一笔|这一笔|那条|这条|那一条|这一条|那单|这单|那项|这项|那个(?![月星礼周])|这个(?![月星礼周])|(?:刚|刚才|刚刚|之前|上次|昨天|今天|前天|上午|下午|早上|早晨|中午|晚上|今早|昨晚|前面)(?:记|录|加|添|输)(?:进去|上)?的)"#
    private static let zhClause = #"[^，,。；;！!？?]"#
    private static let zhElidedHead = #"\d"# + zhClause + #"{0,4}?的\s*"#
    private static let zhDeletePatterns: [String] = [
        // 动词在前：「删除昨天 35 块的记录」「删掉 35 元的支出」「去掉 35 块的那个」
        zhDeleteVerb + #"(?:一下)?"# + zhClause + #"{0,15}?\d"# + zhClause + #"{0,10}?"# + zhLedgerHead,
        // 宾语在前（含「把」字句）：「把 35 元的支出删掉」「瑞幸那条19.9的记录不要了」「35 元的支出删掉」
        #"(?:"# + zhLedgerHead + zhClause + #"{0,10}?\d|\d"# + zhClause + #"{0,10}?"# + zhLedgerHead + #")"# + zhClause + #"{0,8}?[，,]?\s*(?:给我|帮我)?(?:"# + zhDeleteVerb + #"|不要了|不算了|别算了)"#,
        // ⭐ v31：动词在前、宾语头在数前面（「撤掉上午记的 25 块早餐」「删掉刚记的 12 块」）—— 上面第一条要求数在宾语头前面。
        zhDeleteVerb + #"(?:一下)?"# + zhClause + #"{0,6}?"# + zhLedgerHead + zhClause + #"{0,12}?\d"#,
        // ⚠️ 这一条必须排最后（`entryCommand` 在句里有设置话题词时跳过最后一条）。
        zhElidedHead + #"(?:给我|帮我)?(?:"# + zhDeleteVerb + #"|不要了)"#,
    ]
    private static let zhAmendPatterns: [String] = [
        #"(?:修改|更改|更正)(?:一下)?"# + zhClause + #"{0,15}?\d"# + zhClause + #"{0,10}?"# + zhLedgerHead,
        #"(?:"# + zhLedgerHead + zhClause + #"{0,10}?\d|\d"# + zhClause + #"{0,10}?"# + zhLedgerHead + #")"# + zhClause + #"{0,10}?(?:给我|帮我)?"# + zhAmendVerb,
        zhElidedHead + #"(?:给我|帮我)?"# + zhAmendVerb,
    ]
    private static let zhNegated = #"(?:不要|别|不用|先别|不必|勿|甭|没|不)(?:再|给我|帮我)?(?:删|去掉|撤|移除|划掉|抹|改|动)|留着|保留|先留"#
    private static let zhQuestionTail = #"(?:吗|没|没有|了没|么)\s*[？?。.!！]*\s*$"#
    private static let zhRequestFrame = #"能|可以|帮|麻烦|请"#
    private static let zhPastStatement = #"(?:^|[，,。；;！!？?\s])我(?:已经|刚|刚刚|早就)?(?:删|删掉|删除|去掉|改)(?:过)?了"#

    /// 这一句是删 / 改一笔已有账的指令吗（碑在 `EntryCommandKind` 上面那段）。nil = 不是。
    /// 这几十条形状每句都要跑：一次编译、反复用（⚠️ 与 `icuHit` 同一个引擎、同一组选项 —— `icuHit` 走 `.icuDecimal`，模式原样交给
    /// `NSRegularExpression`，所以预编译与逐次编译的匹配结果逐字相同；只省掉每句几十次编译）。
    private static func ecCompile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }
    private static func ecHit(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        guard let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
    /// 子串预检：句里连一个删 / 改动词的词干都没有 ⇒ 一条形状都不用跑。
    /// ⚠️ AW2.1：词干要认得带重音的那一形 ——「descártalo / táchalo」（`ecCliticDelete` 里早就收着）修前在这一道就被挡掉，
    ///   整句落成一张可确认的同额草稿（`tach` / `descart` 配不上「tách / descárt」）。改动词那一族的 edítalo / actualízalo 同病，本批没动。
    ///   ⭐ AW3 ㉒：`cancel` → `canc[ée]l`（「cancélalo」的 é）。
    private static let ecQuickStems = try? NSRegularExpression(pattern: #"delet|deleet|delt|remov|eras|scrap|undo|bin|wipe|rid\s+of|nuke|ditch|zap|axe|trash|scrub|junk|kill|lose|strike|chuck|toss|dump|throw|cross|raye|biffe|[ôo]te|t[áa]ch|desc[áa]rt|risc|risq|vire|vir|saca|s[áa]ca|saque|liste|lista|list|作废|清掉|拿掉|去除|抹去|不算|canc[ée]l|void|drop|take|suppr|effac|enl[èe]v|retir|annul|l(?:ö|oe)sch|entfern|streich|storn|nimm|nehm|b[óo]rr|elim|qu[íi]t|supr|an[úu]l|desha|apag|exclu|tira|tire|desfa|chang|correct|fix|[ée]d[íi]t|updat|amend|modif|adjust|move|mark|recateg|reclass|corrig|corr[íi]g|corr[íi]j|d[ée]plac|marqu|m[áa]rq|rectif|(?:ä|ae)nder|korrig|verschieb|markier|bearbeit|berichtig|anpass|aktualis|c[áa]mbi|mu[ée]v|m[áa]rc|actual[íi][zc]|muda|mude|alter|mova|atualiz|put|mets|mett|p[óo]n|m[ée]t|p[áa]s|p[õo]e|p[ôo]r|coloc|pass|weg|raus|\bgo\b|belong|there|sobra|no\s+va|n[ãa]o\s+fica|n'a\s+rien|peut|doit|puede|debe|tiene|pode|deve|tem\s+de|tem\s+que|删|去掉|抹掉|撤|划掉|移除|清除|不要了|改|挪|移到|移去|标成|标为|放到|归到|算到|调成|换成|调整"#, options: [.caseInsensitive])
    private static let ecDeleteRegexes = ecCompile(ecDeletePatterns)
    private static let ecDeleteRegexesV31 = ecCompile(ecDeletePatternsV31)
    private static let ecAmendRegexesV31 = ecCompile(ecAmendPatternsV31)
    private static let ecAmendRegexes = ecCompile(ecAmendPatterns)
    private static let ecPastRegexes = ecCompile(ecPastPatterns)
    private static let zhDeleteRegexes = ecCompile(zhDeletePatterns)
    private static let zhAmendRegexes = ecCompile(zhAmendPatterns)
    private static let ecAnaphoricObjectRegex = ecCompile([#"(?<![\p{L}\p{N}])(?:"# + ecDeleteStrong + "|" + ecDeleteCancel + "|" + ecDeleteWeak + "|" + ecAmend + #")\s+(?:that\s+one|this\s+one|it|that|this)(?![\p{L}\p{N}])"#]).first
    private static let ecSavingsMoveRegex = ecCompile([#"\b(?:move|moved|d[ée]place|mueve|verschieb\w*|mova)\b[^.;!?]{0,40}\b(?:to|into|en|dans|in|para|nach|a)\s+(?:my\s+|mon\s+|mi\s+|meine?\s+|o\s+meu\s+|a\s+minha\s+)?"# + ecSavingsWord]).first
    private static let ecQuestionHeadRegex = ecCompile([#"^(?:did|do|does|have|has|had|was|were|is|are)\s+(?:i|you|we|it|that|this|the)\b"#]).first
    private static let zhQuestionTailRegex = ecCompile([zhQuestionTail]).first
    private static let zhRequestFrameRegex = ecCompile([zhRequestFrame]).first
    private static let zhPastStatementRegex = ecCompile([zhPastStatement]).first
    private static let zhNegatedRegex = ecCompile([zhNegated]).first
    private static let ecNegationBroadRegex = ecCompile([ecNegationBroad]).first
    private static let ecNegatedAmendRegex = ecCompile([ecNegatedAmend]).first
    private static let ecLogAgainRegex = ecCompile([ecLogAgain]).first
    private static let ecFirstPersonPaymentRegex = ecCompile([ecFirstPersonPayment]).first
    private static let ecMoneyCountRegex = ecCompile([#"(?:[£€$¥￥]\s?\d|\d[\d.,]*\s?(?:€|£|\$|eur(?:o|os)?\b|gbp\b|pounds?\b|quid\b|元|块|欧|镑))"#]).first
    private static let ecPluralRegex = ecCompile([#"(?<![\p{L}\p{N}])"# + ecLedgerNounPlural + ecE]).first
    private static let zhPluralRegex = ecCompile([#"这些|那些|这几笔|那几笔|所有|全部"#]).first

    // MARK: 手误与同音错字（v28.1，2026-10-31）
    //
    // ⭐ 独立验证：打错的删 / 改指令照旧落成可确认草稿（「pls remvoe the 9 quid one」「supprimme la dépense de 12 €」「apgaa a despesa de 20 €」
    //   「borra el gatso de 35 €」那种名词打错的早就认得；「删出 35 那比」是输入法同音错字）。⇒ 按族扶正，⛔ 不按句子收词：
    //   · 拉丁：一个词只差一步（多打 / 少打 / 打错 / 相邻两个字母打反）就是某个删 / 改动词，而它本身不是词表里认得的写法、也不是一个真词
    //     （charge / chance / quite / remote / barra …），并且它站在动词该站的位置（小句开头，或跟在 please / can you / bitte / por favor 这类词后面）；
    //   · 中文：输入法同音的几个错字（删出 / 删储 → 删除，那比 / 那必 → 那笔，这比 → 这笔，改城 / 该成 → 改成）。
    //   ⚠️ 只在 `entryCommand` 里用；扶正之后照样要过「动词 + 已有账的宾语 + 一个数」那整套结构判据。
    private static let ecTypoTargets: [String] = ["delete", "remove", "erase", "cancel", "change", "correct", "update", "supprime", "supprimer",
                                                  "efface", "effacer", "enlève", "modifie", "modifier", "corrige", "lösche", "lösch", "löschen", "entferne",
                                                  "entfernen", "ändere", "ändern", "korrigiere", "borra", "borrar", "elimina", "eliminar", "cambia", "cambiar",
                                                  "modifica", "apaga", "apagar", "exclui", "excluir", "muda", "altera"]
    private static let ecTypoStoplist: Set<String> = ["charge", "charges", "chance", "chances", "quite", "remote", "remotes", "removal", "cancer",
                                                      "barra", "borro", "phrase", "delta", "elite", "apago", "mudo", "muds", "altar", "alter", "cambio", "erases",
                                                      "range", "orange", "danger", "mudar", "borrow", "dilute", "relate", "derate"]
    private static let ecTypoSlotPrevious: Set<String> = ["please", "pls", "plz", "just", "you", "u", "can", "could", "would", "ok", "okay", "hey", "now",
                                                         "then", "so", "bitte", "mal", "du", "favor", "porfa", "puedes", "podes", "pode", "peux", "tu", "vous",
                                                         "me", "te", "ahora", "agora", "kindly", "stp", "svp", "sil", "plait", "plaît"]
    /// ⭐ v31：再补几个输入法同音错字（held-out 句形描述：中文「删」字的同音错字；山出 / 山除 / 删处 / 删初 / 闪除 → 删除，山掉 / 删调 / 删吊 → 删掉，拿笔 / 那壁 / 这壁 / 这必 → 那笔 / 这笔）。
    ///   ⛔ 「哪笔」不扶正（「哪笔？」是在问是哪一笔）。
    private static let zhTypoFixes: [(String, String)] = [("删出", "删除"), ("删储", "删除"), ("那比", "那笔"), ("那必", "那笔"), ("这比", "这笔"), ("改城", "改成"), ("该成", "改成"),
                                                          ("山出", "删除"), ("山除", "删除"), ("删处", "删除"), ("删初", "删除"), ("删厨", "删除"), ("闪除", "删除"), ("衫除", "删除"),
                                                          ("山掉", "删掉"), ("删调", "删掉"), ("删吊", "删掉"), ("拿笔", "那笔"), ("那壁", "那笔"), ("这壁", "这笔"), ("这必", "这笔")]
    private static let ecKnownVerbTokenRegex = try? NSRegularExpression(pattern: "^(?:" + [ecDeleteStrong, ecDeleteCancel, ecDeleteWeak, ecAmend, ecPut, ecGermanDeleteInf, ecGermanAmendInf,
        #"(?:deleted|deletes|removed|removes|erased|scrapped|binned|cancell?ed|cancels|changed|changes|corrected|corrects|fixed|edited|updated|updates|moved|supprim[ée]e?s?|effac[ée]e?s?|enlev[ée]e?s?|retir[ée]e?s?|annul[ée]e?s?|modifi[ée]e?s?|corrig[ée]e?s?|chang[ée]e?s?|d[ée]plac[ée]e?s?|gel(?:ö|oe)scht|entfernt|gestrichen|storniert|ge(?:ä|ae)ndert|korrigiert|verschoben|borr[ée]|borrado|elimin[ée]|eliminado|quit[ée]|quitado|suprim[íi]|suprimido|anul[ée]|anulado|cambi[ée]|cambiado|correg[íi]|corregido|apaguei|apagado|eliminei|removi|excluí|tirei|anulei|mudei|alterei|corrigi|borr[óo]|elimin[óo]|quit[óo]|suprimi[óo]|anul[óo]|cambi[óo]|corrigi[óo]|apag[óo]|apagou|eliminou|removeu|excluiu|tirou|anulou|mudou|alterou|corrigiu|supprima|effa[çc]a)"#].joined(separator: "|") + ")$", options: [.caseInsensitive])
    private static let ecTypoTokenRegex = try? NSRegularExpression(pattern: #"\p{L}+"#)

    /// 两个词之间是不是只差一步（插入 / 删除 / 替换 / 相邻对调）。
    static func editDistanceAtMostOne(_ a: [Character], _ b: [Character]) -> Bool {
        if a == b { return true }
        if abs(a.count - b.count) > 1 { return false }
        if a.count == b.count {
            let diffs = a.indices.filter { a[$0] != b[$0] }
            if diffs.count == 1 { return true }
            return diffs.count == 2 && diffs[1] == diffs[0] + 1 && a[diffs[0]] == b[diffs[1]] && a[diffs[1]] == b[diffs[0]]
        }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        var i = 0, j = 0, skipped = false
        while i < short.count && j < long.count {
            if short[i] == long[j] { i += 1; j += 1; continue }
            if skipped { return false }
            skipped = true; j += 1
        }
        return true
    }

    static func ecTypoNormalized(_ spaced: String) -> String {
        var text = spaced
        for (wrong, right) in zhTypoFixes { text = text.replacingOccurrences(of: wrong, with: right) }
        guard let regex = ecTypoTokenRegex else { return text }
        let ns = text as NSString
        var out = ""
        var last = 0
        var previous: String?
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let gap = ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let token = ns.substring(with: match.range)
            let lower = token.lowercased()
            let clauseStart = previous == nil || gap.contains { ",，;；:：!?。！？¿¡\"“(".contains($0) }
            var replacement = token
            if (clauseStart || ecTypoSlotPrevious.contains(previous ?? "")), lower.count >= 4,
               !lower.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }),
               !ecTypoStoplist.contains(lower), !ecTypoTargets.contains(lower), !ecHit(ecKnownVerbTokenRegex, lower),
               let target = ecTypoTargets.first(where: { editDistanceAtMostOne(Array(lower), Array($0)) }) {
                replacement = target
            }
            out += gap + replacement
            previous = lower
            last = NSMaxRange(match.range)
        }
        out += ns.substring(from: last)
        return out
    }

    /// 这一句是删 / 改一笔已有账的指令吗（碑在 `EntryCommandKind` 上面那段）。nil = 不是。
    static func entryCommand(_ utterance: String) -> EntryCommand? {
        // ⭐ v28.1：先把删 / 改动词的手误与中文同音错字扶正（碑在 `ecTypoNormalized`）。
        let spaced = ecTypoNormalized(LedgerSentenceRules.spacedNormalize(utterance))
        // 句里必须有一个数（这一族的病灶是 `<amount>` 兜底起草稿；没有数的「borra el gasto del Mercadona」今天落 chips，⛔ 不扩）。
        // ⚠️ 判的是十进制数字（`Character.isNumber` 对「什么」的「什」也为真 —— 它是「十」的异体）。
        guard containsDecimalDigit(spaced), ecHit(ecQuickStems, spaced) else { return nil }
        let isCJK = spaced.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        // 复数账本名词（gastos / expenses / dépenses / 这些 / 所有 …）是批量说法 ⇒ ⛔ 这一族不碰，照旧（批量那条路自有咽喉）。
        if ecHit(ecPluralRegex, spaced) || (isCJK && ecHit(zhPluralRegex, spaced)) { return nil }
        var kind: EntryCommandKind?
        var anaphoric = false
        if isCJK {
            // ⚠️ 「金额 + 的 + 动词」那一条（省掉名词：「把 20 块的改成 25 块」）只在句里没有设置话题词时算 ——「预算 3000 的改成 4000」是配置。
            let configTopic = configureTopicNouns.contains { $0.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } && spaced.contains($0) }
            func zhHit(_ regexes: [NSRegularExpression]) -> Bool {
                regexes.enumerated().contains { i, regex in (i != regexes.count - 1 || !configTopic) && ecHit(regex, spaced) }
            }
            if zhHit(zhDeleteRegexes) { kind = .delete }
            else if zhHit(zhAmendRegexes) { kind = .amend }
        }
        if kind == nil {
            if let i = ecDeleteRegexes.firstIndex(where: { ecHit($0, spaced) }),
               !ecGatedDeleteIndexes.contains(i) || AssistantCapabilityMatcher.markerCandidates(for: utterance).isEmpty {
                kind = .delete
                // 代词粘连 / 宾语在前回指 / 德语句末 / 账本名词作主语的「可以去掉了」/ 句末请求；⭐ AW3 ㉒ 的取消动词形状与 AW3.1 A 的英文那条（最后两条）不是回指型。
                anaphoric = (4..<ecRomanceImperativeCancelIndex).contains(i)
            } else if let i = ecAmendRegexes.firstIndex(where: { ecHit($0, spaced) }),
                      i != ecRomanceImperativeAmendIndex || AssistantCapabilityMatcher.markerCandidates(for: utterance).isEmpty {
                kind = .amend
                // ⭐ AW3 ⑰：西法葡「动词在前 + 物品 + 金额」那一条（`ecRomanceImperativeAmendIndex`）不是回指型。
                anaphoric = i == 1 || (3..<ecRomanceImperativeAmendIndex).contains(i)
            } else if let i = ecDeleteRegexesV31.firstIndex(where: { ecHit($0, spaced) }) {
                // ⭐ v31（碑在 `ecDeletePatternsV31`）：③ ④ 是宾语在前的回指型。
                kind = .delete
                anaphoric = i >= 2
            } else if ecAmendRegexesV31.contains(where: { ecHit($0, spaced) }) {
                kind = .amend
            }
        }
        // 「get rid of that one / scrap it / undo it」：宾语只是一个回指（that one / it），说的多半是刚提到的那一笔。
        if !anaphoric, ecHit(ecAnaphoricObjectRegex, spaced) { anaphoric = true }
        let past = ecPastRegexes.contains(where: { ecHit($0, spaced) })
            || (isCJK && ecHit(zhPastStatementRegex, spaced))
        guard let kind else {
            // 过去时陈述（「I deleted the £35 expense」）：⛔ 不是一笔支出 ⇒ 只问一句。
            return past ? EntryCommand(kind: .delete, vetoed: true, singular: true, statementOrQuestion: true) : nil
        }
        if kind == .amend, ecHit(ecSavingsMoveRegex, spaced) { return nil }
        var vetoed = past
        // 问句：英文助动词起头（did / have / was …；⛔ can / could / would 是请求）、中文句末「吗 / 没」而没有请求框架（「能帮我删掉…吗」是请求）。
        if ecHit(ecQuestionHeadRegex, spaced) { vetoed = true }
        if isCJK, ecHit(zhQuestionTailRegex, spaced), !ecHit(zhRequestFrameRegex, spaced) { vetoed = true }
        let statementOrQuestion = vetoed
        // 否定 / 撤回。
        switch kind {
        case .delete:
            if ecHit(ecNegationBroadRegex, spaced) || (isCJK && ecHit(zhNegatedRegex, spaced)) { vetoed = true }
            // 删账句里又记一笔（≥ 2 个带币种的数、或后半句另有记账动词）。
            let moneyCount = ecMoneyCountRegex?.numberOfMatches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) ?? 0
            if moneyCount >= 2 || ecHit(ecLogAgainRegex, spaced) { vetoed = true }
        case .amend:
            if ecHit(ecNegatedAmendRegex, spaced) || (isCJK && ecHit(zhNegatedRegex, spaced)) { vetoed = true }
        }
        // 「我付了 £6.50 …, scrap that」：回指的是刚说的那一笔（撤回），⛔ 交改动词那一跳会去动上一张回执。
        if anaphoric, ecHit(ecFirstPersonPaymentRegex, spaced) { vetoed = true }
        return EntryCommand(kind: kind, vetoed: vetoed, singular: true, statementOrQuestion: statementOrQuestion)
    }

    /// ⭐ AW3.1 B（2026-11-01，协调者裁定 · 带闸的形状永远不落记账）：⑰（西法葡改动词）/ ㉒（西法葡取消动词）/ A（英文 cancel）那三条带闸的形状
    ///   配上了、但句里点了一条能力（预算 / 存钱目标 / 周期账 / 规则 …：`AssistantCapabilityMatcher.markerCandidates` 非空，闸关着）、
    ///   别的删 / 改形状也没接住（`entryCommand` 为 nil）⇒ 返回**去掉金额之后的同一句**；别的情况 nil。
    ///   病例（零模型实测修前，金额形状 `<amount>` 兜底起的草稿）：「Cancela el presupuesto de 3000 €」「Cancela o orçamento de 3000 €」
    ///   「Anula la meta de ahorro de 500 €」「Annule l'objectif d'épargne de 500 €」「Anula la regla de Uber de 12 €」「Cancel the £500 savings goal」
    ///   都是一张**可确认的同额支出草稿** —— 闸把句子从改动词那条路挡了回来，底下的金额形状接着起了草稿。
    ///   先验外壳（`prior`）在底下那一层落记账 / 没有先验时换成 `<gated-command>`，落点由 `gatedCommandLanding` 定。
    ///   「Annule le budget de 3000 €」「Cambia el presupuesto a 3000 €」修前就落配置（先验不是记账）⇒ 这一条碰不到。
    static func gatedEntryCommandBareSentence(_ utterance: String) -> String? {
        let spaced = ecTypoNormalized(LedgerSentenceRules.spacedNormalize(utterance))
        guard containsDecimalDigit(spaced), ecHit(ecQuickStems, spaced), !ecHit(ecPluralRegex, spaced) else { return nil }
        let shaped = ecGatedDeleteIndexes.contains { $0 < ecDeleteRegexes.count && ecHit(ecDeleteRegexes[$0], spaced) }
            || (ecRomanceImperativeAmendIndex < ecAmendRegexes.count && ecHit(ecAmendRegexes[ecRomanceImperativeAmendIndex], spaced))
        guard shaped, !AssistantCapabilityMatcher.markerCandidates(for: utterance).isEmpty,
              entryCommand(utterance) == nil, let strip = ecGatedAmountStripRegex else { return nil }
        let bare = strip.stringByReplacingMatches(in: utterance, range: NSRange(utterance.startIndex..., in: utterance), withTemplate: "")
        return bare.icuReplacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// B 的去金额：金额连同它前面那个介词一起去掉（「Cancela el presupuesto de 3000 €」→「Cancela el presupuesto」、
    ///   「Cancel the £500 savings goal」→「Cancel the savings goal」）。
    private static let ecGatedAmountStripRegex = try? NSRegularExpression(
        pattern: #"(?:\s+(?:de|à|a|au|do|da|dos|das|del|du|des|of|for|at)|\s+d')?\s*"# + ecNum, options: [.caseInsensitive])
    /// B 的哨兵（尖括号：多轮层照旧把它当形状，同 `<amount>`）。
    static let gatedCommandMarker = "<gated-command>"

    /// ⭐ AW3.1 B：`<gated-command>` 落哪 —— 去掉金额之后的同一句只带代码侧的证据（⛔ 标签 / 模型不投：原句已经有了先验，同「先验命中即定案」）
    ///   走一遍 `decideWithEvidence`：落配置就落配置（第二跳照旧读**原句**，budgetClear / budgetSet … 由能力那一跳定）；
    ///   别的一律 `.unclear`（摆 chips 问一句）。⛔ 永远不落记账。
    static func gatedCommandLanding(_ utterance: String, names: [String] = [], runtime: RuntimeNames = .none) -> AssistantRoute {
        guard let bare = gatedEntryCommandBareSentence(utterance) else { return .unclear }
        let route = decideWithEvidence(utterance: bare, names: names, runtime: runtime).route
        if case .verb(.configure) = route { return route }
        return .unclear
    }

    /// 句里有没有十进制数字（含全角）；汉字数字与「什」这类带数值的字⛔ 不算。
    static func containsDecimalDigit(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.properties.numericType == .decimal }
    }

    /// 单笔层的单数闸（`EntryEditRules.pointsAtOneEntry` 转调）：正常的删 / 改指令、宾语是一笔。
    static func entryCommandNamesOneEntry(_ utterance: String) -> Bool {
        guard let command = entryCommand(utterance) else { return false }
        return !command.vetoed && command.singular
    }

    /// 删 / 改指令被否定、问句、过去时、又记一笔、或回指刚说的那一笔（撤回）⇒ 问一句（碑在 `EntryCommandKind` 上面那段）。
    /// ⚠️ 只管 `<entry-command>` 这一票落下的路由；别的先验（真标记）照旧。
    static func vetoedEntryCommandLanding(_ route: AssistantRoute, prior: (verb: AssistantVerb, marker: String)?,
                                          utterance: String) -> AssistantRoute {
        guard case .verb(.edit) = route, let command = entryCommand(utterance) else { return route }
        // `<entry-command>` 这一票：任何否决都问一句；别的改动词先验（「那笔」这类真标记）只在过去时 / 问句时问 ——
        // 否定与撤回那两种由配置否决（`vetoedConfigLanding` 的存疑信号）照旧管，这里⛔ 不加第二道。
        if prior?.marker == "<entry-command>" ? command.vetoed : command.statementOrQuestion { return .unclear }
        return route
    }

    // MARK: 门 A：人把欠我的钱还了 / 报销只回来一部分（v28，2026-10-31）

    /// ⭐ v28：**门 A 的线索**（欠 / 我先垫的 / 只还了一部分）。在场时这句话说的是「一个人把欠我的钱还了」或「报销只回来一部分」——
    /// 门 A / 报销差额，⛔ 不是商户退款，也⛔ 不是一笔新支出。
    /// 病例：b0677606 起 `<refund-fact>` 先验（`refundFactUsesLogBoundary`，refundWords 收着 rembours / devolveu）把
    /// `WaveFourCoverageTests` 的门面句「Paul m'a remboursé les 300 qu'il me devait」「O Paulo devolveu-me os 300 que me devia」
    /// 「ils m'ont seulement remboursé 30」送进记账那一跳拒退款（v27 new-findings NF-v27-4）；set C 里「Jake finally sent me the £40 he owed me」
    /// 「老李只还了我100，剩下的还欠着」是**可确认的 40 / 100 支出草稿**。
    ///  · 欠：owe(s/d) · me devait / me doit · schuldete / geschuldet · me debía / me debe · me devia / me deve · 欠；
    ///  · 我先垫的：fronted · avancé(s) · ausgelegt / vorgestreckt · adelanté · adiantei · 垫；
    ///  · 只还了一部分（⚠️ 同句有退款线索时⛔ 不算 —— 「Amazon only refunded £30 for the order」是商户的部分退款）：
    ///    only / so far / the rest · seulement / ne … que / pour l'instant / le reste · nur / erst / der Rest · solo / de momento / el resto ·
    ///    só / apenas / até agora / o resto · 只 / 才 / 剩下。
    /// ⛔ 亲属称呼**不是**线索：「Mi primo me ha devuelto los 150 € de la bici vieja que le compré」是一个人退了买他东西的钱（v27 在案退款拒绝）。
    static func doorARepaymentCue(_ utterance: String) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        if ecHit(doorAOwedRegex, spaced) { return true }
        guard ecHit(doorAPartialRegex, spaced) else { return false }
        // 商户的部分退款（「Amazon only refunded £30 for the order」「Zara m'a seulement remboursé 30 € pour le pull」）⛔ 不是门 A：
        // 退款线索表（`LedgerSentenceRules.refundContextCue`，⛔ 不抄第二份）先遮掉退款动词本身再判 —— 那张表的最后一条就是 refund / rembours …，
        // 不遮的话「ils m'ont seulement remboursé 30」（报销差额，`WaveFourCoverageTests` 的门面句）永远进不来；另认「for / pour / por / für … + 一样东西」。
        let masked = spaced.icuReplacingOccurrences(of: doorARefundVerbPattern, with: " ", options: [.regularExpression, .caseInsensitive])
        return !LedgerSentenceRules.refundContextCue(masked) && !ecHit(doorAForItemRegex, spaced)
    }
    private static let doorARefundVerbPattern = #"退款|退费|退给|返还|\brefund\w*|\brembours\w*|\br[ée]cup[ée]r\w*|\berstattet|\bzur(?:ü|ue)ck(?:ü|ue)berwiesen|\breembols\w*"#
    private static let doorAForItemRegex = ecCompile([#"(?<![\p{L}\p{N}])(?:for|pour|por|f(?:ü|ue)r|pelo|pela|pelos|pelas)\s+(?:the|my|a|an|le|la|les|l'|un|une|mon|ma|mes|el|los|las|mi|mis|un|una|den|die|das|dem|meinen|meine|mein|o|os|as|meu|minha)\s*\p{L}"#]).first
    private static let doorAOwedRegex = ecCompile([#"(?<![\p{L}\p{N}])(?:owe[sd]?|owing|fronted|lent\s+(?:him|her|them)|me\s+(?:devai[st]|devaient|doi[st]|doivent)|m'a\s+d[ûu]|avanc[ée]e?s?|pr[êe]t[ée]e?s?|schuldete[nt]?|schuldet|geschuldet|ausgelegt|vorgestreckt|geliehen|ausgeliehen|geborgt|me\s+deb[íi]a[n]?|me\s+deben?|adelant[ée]|adelantado|prest[ée]|me\s+devia[m]?|me\s+deve[m]?|devia-me|deve-me|adiantei|adiantado|emprestei)(?![\p{L}\p{N}])|欠|垫|借给?(?:他|她|他们)"#]).first
    // ⚠️ 葡语的 só 必须带重音（裸 so 是英语）；中文「才」只认「才还 / 才给 …」（「刚才」里也有它）。
    private static let doorAPartialRegex = ecCompile([#"(?<![\p{L}\p{N}])(?:so\s+far|the\s+rest|still\s+owes?|pour\s+l'instant|le\s+reste|der\s+rest|den\s+rest|el\s+resto|de\s+momento|por\s+ahora|o\s+resto|at[ée]\s+agora|por\s+enquanto)(?![\p{L}\p{N}])|(?<![\p{L}\p{N}])(?:only|seulement|juste|nur|erst|solo|s[óo]lo|só|apenas)\s+(?:\S+\s+){0,2}?(?:paid|gave|sent|returned|refunded|reimbursed|got|me|m'a|m'ont|rembours\w*|rendu|zur(?:ü|ue)ck\w*|erstattet|hat|haben|devolv\w*|reembols\w*|pag\w*|[£€$¥]|\d)|m'(?:a|ont)\s+(?:rendu|rembours[ée])\s+que(?![\p{L}\p{N}])|只(?:还|给|转|报|退)|才(?:还|给|转|报)|剩下"#]).first

    /// ⭐ v28：**门 A 的形状**（先验那一票）：「把钱还 / 转 / 给**我**」的动词 + 句里一个数 + 门 A 线索（`doorARepaymentCue`）。
    /// 补的是没有改动词真标记的那几种说法（sent me the £40 he owed me · me pagou os 38 € que me devia · hat mir erst 50 € zurücküberwiesen · 只还了我 100）；
    /// 有真标记的（paid me back / me ha devuelto / zurückgezahlt / 还我了）照旧由标记落 edit；
    /// m'a remboursé 要带线索才落 edit —— 不带线索时（「Paul m'a remboursé 20 €」）v27 的退款接手照旧把它送去拒退款。
    /// ⚠️「Tim hat mir erst 50 € zurückgegeben」**不在**射程里：退款线索表把 zurückgegeben 当「把东西退回去」读（商户退款同形），
    ///   线索不成立 ⇒ 照旧拒退款（零写入）。人名与店名分不开（NF14 禁名单），⛔ 别为它单独遮掉这个词。
    static func doorARepaymentShape(_ utterance: String) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        guard containsDecimalDigit(spaced) else { return false }
        if doorARepaymentCue(utterance), ecHit(doorARepaidRegex, spaced) { return true }
        // ⭐ v31（碑在 `doorADirectedCueV31Regex`）：只认方向清楚的线索（对方欠我 / 我借给对方 / 对方那一份），动词另认一批「还 / 结 / 转回来」。
        // 「…sent me his half of the electricity bill to pay」：钱是拿去付一笔还没付的账的（to pay / para pagar / pour payer / zu bezahlen），⛔ 不是还以前的钱。
        if ecHit(doorAPurposeV31Regex, spaced) { return false }
        if ecHit(doorADirectedCueV31Regex, spaced) || doorANameCueV31Regex?.firstMatch(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)) != nil {
            return ecHit(doorARepaidRegex, spaced) || ecHit(doorARepaidV31Regex, spaced)
                || doorANameRepaidV31Regex?.firstMatch(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)) != nil
        }
        // 方向不定的借贷名词（el préstamo / a dívida / the loan）只配「…还给我 / me ha pagado」那一张方向清楚的动词表。
        return ecHit(doorALoanNounV31Regex, spaced) && ecHit(doorARepaidRegex, spaced)
    }
    /// ⭐ v31：**门 A 的第二批线索 —— 方向清楚的那几种**（v31 dev 集 G：「Lena hat ihren Kredit bei mir abbezahlt, 35 €」「Mi compañero de piso me ha pasado su parte de la luz, 35 €」
    /// 「Antoine a enfin réglé sa dette de 25 €」「Inès a envoyé sa part du cadeau, 40 €」「O Tiago acertou comigo os 30 € do jantar」「小林欠我的 88 块车费今天清了」修前同额可确认）：
    ///  · 我借给 / 垫给对方：lent + 人名 / my X · loaned him · (he|she|Name) borrowed · fronted · adelanté · presté · prêté · emprestei · adiantei · vorgestreckt · ausgelegt · 借给…的 · X 借的；
    ///  · 对方欠我：欠我 · 借我的 · (he|she|Name) owes / owed · Kredit / Schulden bei mir；
    ///  · 对方那一份 / 那笔债：his / her / their share · debt · sa dette / sa part · seinen / ihren Anteil · seine Schulden · su deuda / su parte · a parte dele / dela · 他那份；
    ///  · 跟我结清：settled / squared up with me · acertou comigo · hat mit mir abgerechnet。
    /// ⛔ 方向不定的（I owe / I borrowed / 我欠 / 我借的 / the loan）不进这张表 —— 配上「还了 / 清了」那种不带「我」的动词会把我还别人的钱读成别人还我。
    private static let doorADirectedCueV31Regex = ecCompile([#"(?<![\p{L}\p{N}])(?:lent\s+(?:my\s+\p{L}+|him|her|them)|loaned\s+(?:him|her|them)|(?:he|she|they)\s+(?:had\s+)?borrowed|borrowed\s+(?:from|off)\s+me|fronted|(?:he|she|they)\s+(?:still\s+)?(?:owes?|owed)|owe[sd]?\s+me|(?:his|her|their)\s+(?:share|part|half|portion|bit|cut|debt|tab)|(?:settled|squared|sorted|evened)\s+(?:up\s+)?with\s+me|sa\s+dette|ses\s+dettes|sa\s+part|leur\s+part|qu['’](?:il|elle)\s+me\s+devait|pr[êe]t[ée]e?s?|seinen\s+anteil|ihren\s+anteil|seine\s+schulden|ihre\s+schulden|(?:kredit|schulden|darlehen)\s+bei\s+mir|mit\s+mir\s+abgerechnet|vorgestreckt|ausgelegt|su\s+deuda|sus\s+deudas|su\s+parte|lo\s+que\s+me\s+deb[íi]a|adelant[ée]|prest[ée]|a\s+parte\s+d(?:ele|ela)|a\s+sua\s+parte|o\s+que\s+me\s+devia|(?:acert(?:ou|aram)|fez\s+(?:as\s+)?contas)\s+comigo|emprestei|adiantei)(?![\p{L}\p{N}])|欠我|借我的|借了我的|借给[^，,。；;！!？?]{1,8}?的|(?:"# + LedgerSentenceRules.thirdPartyActorTailCJK + #")[^，,。；;！!？?]{0,6}?借的|(?:他|她|他们|她们)(?:的)?那份"#]).first
    /// ⭐ v31：门 A 的第二批动词（不带「我」也算 —— 只和上面那张方向清楚的线索表配对）：repaid / paid back / settled up / squared up / got … back ·
    ///   a réglé / soldé / remboursé / envoyé / viré · hat … abbezahlt / beglichen / bezahlt / überwiesen · me ha pasado / saldó / liquidó / me hizo un bizum ·
    ///   acertou / liquidou / mandou(-me) / transferiu(-me) · 还清 / 清了 / 结清 / 打回来 / 转回。⛔ 第一人称主语（I sent / I paid）不算。
    private static let doorARepaidV31Regex = ecCompile([#"(?<![\p{L}\p{N}])(?<!\bi\s)(?<!\bwe\s)(?:repaid|paid\s+(?:it\s+|that\s+|the\s+\S+\s+|part\s+of\s+\S+\s+)?back|paid\s+off|paid\s+up|settled\s+up|squared\s+up|cleared|(?:he|she|they)\s+(?:(?:has|have|had|just|finally|already)\s+)*(?:sent|paid|gave|transferred|wired|venmoed)|got\s+(?:the\s+|my\s+)?(?:[£€$]\s?\d[\d.,]*\s+)?(?:\S+\s+){0,2}?back|(?:a|ont)\s+(?:enfin\s+|d[ée]j[àa]\s+|aussi\s+|bien\s+)?(?:r[ée]gl[ée]|sold[ée]|rembours[ée]|pay[ée]|envoy[ée]|vir[ée]|vers[ée]|rendu|transf[ée]r[ée])|(?:hat|haben)\b[^.;!?]{0,40}?(?:abbezahlt|abgezahlt|zur(?:ü|ue)ckbezahlt|zur(?:ü|ue)ckgezahlt|beglichen|bezahlt|getilgt|(?:ü|ue)berwiesen|geschickt|abgerechnet)|me\s+(?:ha[n]?\s+)?(?:pasado|pas[óo]|saldado|liquidado|enviado|envi[óo]|hecho\s+un\s+bizum|hizo\s+un\s+bizum)|(?:sald[óo]|liquid[óo]|pag[óo])\s+(?:su|sus)|(?:acert(?:ou|aram)|liquidou|saldou|enviou|pagou|mandou|transferiu|devolveu)(?:-me)?|me\s+(?:enviou|liquidou|mandou|transferiu))(?![\p{L}\p{N}])|还清|清了|结清|打回来|打回|转回|还了|还我|转我|转给我|打给我|给我了"#]).first
    /// 人名那一半（「lent Danny」「Priyanka borrowed」「Ollie owes」）要看大小写，⚠️ 单独编译、⛔ 不开 caseInsensitive（ICU 的大小写不敏感会让 `\p{Lu}` 也匹配小写，
    ///   「we borrowed」就混进来了 —— 本机实测）；句首的 We / You / I ⛔。
    private static let doorANameCueV31Regex = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])(?:lent|loaned)\s+(?!(?:Him|Her|Them|Me|My|The|A|An|It)(?![\p{L}\p{N}]))[A-Z][\p{Ll}]+|(?<![\p{L}\p{N}])(?!(?:We|You|I|It|This|That)(?![\p{L}\p{N}]))[A-Z][\p{Ll}]+\s+(?:had\s+|still\s+)?(?:borrowed|owes|owed)(?![\p{L}\p{N}])"#)
    /// 人名作主语的转钱动词（「Tom sent his share」「Anna paid her half」）—— 同样看大小写、单独编译；⛔ I / We / You。
    private static let doorANameRepaidV31Regex = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])(?!(?:I|We|You|It|This|That)(?![\p{L}\p{N}]))[A-Z][\p{Ll}]+\s+(?:(?:has|had|just|finally|already)\s+)*(?:sent|paid|gave|transferred|wired|venmoed)(?![\p{L}\p{N}])"#)
    /// 钱是拿去付一笔还没付的账（目的从句）。
    private static let doorAPurposeV31Regex = ecCompile([#"(?<![\p{L}\p{N}])(?:to\s+pay(?:\s+(?:it|for|the))?|para\s+pagar|pra\s+pagar|pour\s+payer|um\s+[^.;!?]{0,30}?zu\s+(?:be)?zahlen|zum\s+bezahlen)(?![\p{L}\p{N}])|拿去交|用来交|用来付|去交"#]).first
    /// 方向不定的借贷名词（只配 `doorARepaidRegex` 那张「…给我 / me ha pagado」的动词表）。
    private static let doorALoanNounV31Regex = ecCompile([#"(?<![\p{L}\p{N}])(?:el\s+pr[ée]stamo|la\s+deuda|o\s+empr[ée]stimo|a\s+d[íi]vida|the\s+loan|the\s+debt|la\s+dette|die\s+schulden|das\s+darlehen)(?![\p{L}\p{N}])"#]).first
    private static let doorARepaidRegex = ecCompile([#"(?<![\p{L}\p{N}])(?:(?:paid|sent|gave|transferred|wired|returned|refunded|venmoed)\s+(?:me|us)|m'(?:a|ont)\s+(?:enfin\s+|d[ée]j[àa]\s+|seulement\s+)?(?:rembours[ée]e?s?|rendu|vir[ée]|vers[ée]|donn[ée]|pay[ée]|renvoy[ée])|(?:hat|haben)\s+mir\b[^.;!?]{0,40}?(?:zur(?:ü|ue)ck\w+|(?:ü|ue)berwiesen|gegeben|bezahlt|geschickt)|me\s+(?:ha[n]?\s+)?(?:devuelto|devolvi[óo]|devolvieron|pag[óo]|pagado|pagaron|transferido|transfiri[óo]|dio|dado|mand[óo]|reembols[óo])|(?:devolveu|devolveram|pagou|pagaram|transferiu|deu|mandou|reembolsou)-me|me\s+(?:devolveu|devolveram|pagou|pagaram|transferiu|deu|mandou|reembolsou))(?![\p{L}\p{N}])|还了(?:给)?我|还(?:给)?我了|转了(?:给)?我|转(?:给)?我了|给了我|给我了"#]).first

    // MARK: 先验抢错动词的几条结构判据（2026-09-08 盲写 dev · prior-steals）

    /// `verbMarkers[.configure]` 里的**裸话题词**（归一化形态）：它们是名词，只点名一块设置、不断言动作。
    /// 一句话里 configure 的命中**全是**这张表里的词时，才允许 `prior` 里那三条结构规则改判。
    /// ⚠️ 四语半边的裸名词（`abonnement` / `Dauerauftrag` …）不在这里 ⇒ 四语照旧，明写为覆盖缺口。
    static let configureTopicNouns: Set<String> = [
        "预算", "币种", "货币", "主币种", "本位币", "汇率", "语言", "界面", "分类", "规则", "周期", "订阅", "发薪", "账期",
        "宽限", "模块", "年化", "固定支出", "app锁", "应用锁",
        "budget", "currency", "language", "category", "rule", "rules", "recurring", "subscription", "payday",
        "applock", "grace", "billingperiod", "billingcycle", "paycycle", "module",
    ]
    /// **账本侧**的话题词：它们的值同时是账本的一个维度（预算 ↔ 超没超、分类 ↔ 按分类、订阅 ↔ 花在订阅上多少），
    /// 所以一句围绕它们的**问句**几乎一定在问账本；其余话题词（app 锁 / 账期 / 语言 / 币种 …）的问句是读设置。
    static let ledgerFacingTopicNouns: Set<String> = ["预算", "budget", "分类", "category", "订阅", "subscription", "固定支出", "recurring"]
    /// 取**钱数**的话题词：「预算 3000 可以吗」是带语气词的设值，问句形状不许把它翻成查。
    static let amountTopicNouns: Set<String> = ["预算", "budget"]

    /// 规则⓪的位置形状（碑在调用点）：归一化串上 话题词 < 记账动词 < 第一个钱数，且话题词后面没有直接跟一个数。
    static func topicPrecedesLogVerbAndAmount(_ utterance: String, topic: String, logNeedle: String) -> Bool {
        let text = normalize(utterance)
        guard let t = text.range(of: topic), let v = text.range(of: logNeedle, range: t.upperBound..<text.endIndex) else { return false }
        guard let firstAmount = LedgerSentenceRules.amountTokens(in: utterance).first,
              let a = text.range(of: normalize(firstAmount), range: v.upperBound..<text.endIndex) else { return false }
        _ = a
        // 话题词（含贴身的设值动词）紧跟着一个数 ⇒ 那是设值（「预算 3000」「budget to 2000」「把预算调到 3000」）。
        if LedgerQueryRules.numberRightAfter(utterance, markers: [topic, topic + "到", topic + "是", topic + "改成", topic + "调到",
                                                                     topic + " to", topic + " at", topic + " of"]) != nil { return false }
        return true
    }
    /// 查动词那一族的标记命中了吗（「how much / 多少 / 几笔 …」——显式的问数）。
    static func hasQueryMarker(_ utterance: String) -> Bool {
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        guard let query = verbMarkers.first(where: { $0.verb == .query }) else { return false }
        return query.markers.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }
    /// 既是设置话题（账期起始 = 发薪日）也是**收入事件**的词。
    static let incomeEventTopicNouns: Set<String> = ["发薪", "payday"]

    static func onlyTopicNounsHit(_ hits: [(verb: AssistantVerb, needle: String)]) -> Bool {
        let configureHits = hits.filter { $0.verb == .configure }
        return !configureHits.isEmpty && configureHits.allSatisfy { configureTopicNouns.contains($0.needle) }
    }

    /// 问句形状：查动词的标记 ∪ 是非问 ∪ 特指问 / 看一眼的说法 ∪ 「按分类」这种分组框架。
    /// ⚠️ 只在裸话题词那条规则与限额那条里读（「what」「哪个」这类词单独进任何投票表都太宽）。
    static let questionShapeWords: [String] = [
        "哪个", "哪些", "哪几", "哪一", "哪张", "哪家", "什么时候", "啥时候", "多久", "谁",
        "看一下", "看看", "帮我看", "给我看", "查一下", "查查", "按分类", "按类别",
        "which", "when", "what", "who", "show me", "let me see", "check my", "by category", "per category",
    ]
    static func hasQuestionShape(_ utterance: String) -> Bool {
        if hasPolarQuestionShape(utterance) || hasQueryMarker(utterance) { return true }
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return questionShapeWords.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }

    /// **是非问**：中文句尾「吗 / 么 / 没 / 没有」（「什么 / 怎么 / 这么 / 那么 / 多么」的「么」不算）、「是不是 / 有没有」；
    /// 英文**句首助动词**（did / do / does / have / has / am / is / are / was / were）—— 英文的是非问就是把助动词提到句首。
    /// ⛔ `had` 不进（「had lunch 12」是记一笔）；⛔ `can you / could you` 不进（「can you add 30 for lunch」是请求）。
    static let polarQuestionWords: [String] = ["是不是", "有没有"]
    static let polarQuestionFinals: [String] = ["没有", "了没", "吗", "没", "么"]
    static let polarQuestionHeadPattern = #"^(did|do|does|have|has|am|is|are|was|were)\s+\S"#
    static func hasPolarQuestionShape(_ utterance: String) -> Bool {
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        if polarQuestionWords.contains(where: { markerHit($0, normalizedText: text, spacedText: spaced) }) { return true }
        if spaced.icuRange(of: polarQuestionHeadPattern, options: .regularExpression) != nil { return true }
        // 句尾语气词：先剥掉标点 / 表情 / 空白。
        var tail = Substring(utterance)
        while let last = tail.last,
              last.isWhitespace || last.isPunctuation || last.isSymbol
                || last.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) {
            tail = tail.dropLast()
        }
        for final in polarQuestionFinals where tail.hasSuffix(final) {
            if final == "么", ["什么", "怎么", "这么", "那么", "多么"].contains(where: { tail.hasSuffix($0) }) { continue }
            return true
        }
        return false
    }

    /// 预算的**状态**框架：「超预算了」「am I over budget」是在问处境，⛔ 不是在设值 —— 有没有问句形状都判查。
    static let budgetStateFrames: [String] = [
        "超预算", "超支", "预算内", "没超", "over budget", "under budget", "within budget", "on budget", "overspent",
    ]
    static func hasBudgetStateFrame(_ utterance: String) -> Bool { mentionsAny(budgetStateFrames, in: utterance) }

    /// 句里有一个**钱数**吗：走 `LedgerSentenceRules.amountCandidates`（量词 / 日期 / 百分比在那里就被剪掉），
    /// 再剪掉序数（「payday is the 25th」是在说日子）。
    static func hasMoneyAmount(_ utterance: String) -> Bool {
        for candidate in LedgerSentenceRules.amountCandidates(in: utterance) {
            let ordinal = NSRegularExpression.escapedPattern(for: candidate.token) + #"\s*(st|nd|rd|th)\b"#
            if utterance.icuRange(of: ordinal, options: [.regularExpression, .caseInsensitive]) != nil { continue }
            return true
        }
        return false
    }

    /// 话题词站在**目标位**上吗：「归订阅」「算订阅」「到订阅」/ `to|into|under|as (the|my) subscription(s)`。
    static func topicInTargetPosition(_ utterance: String, topic: String) -> Bool {
        let text = normalize(utterance)
        if ["归", "算", "到", "进", "为", "成"].contains(where: { text.contains($0 + topic) }) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        let pattern = #"\b(to|into|under|as)\s+(the\s+|my\s+)?"# + NSRegularExpression.escapedPattern(for: topic) + #"s?\b"#
        return spaced.icuRange(of: pattern, options: .regularExpression) != nil
    }

    /// 报销差额那一族（`verbMarkers[.edit]` 里 B4-05 的那几条，归一化形态）：它们是**改一个数**的说法 ——
    /// 只在后面真的跟着一个数时才投票（碑在 `prior`）。
    static let shortfallMarkers: Set<String> = [
        "只报回来", "只报了", "只报销回来", "才报回来", "onlypaidback", "onlygotback", "onlyreimbursed",
    ]
    static func numberFollows(_ marker: String, in utterance: String) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        guard let found = spaced.range(of: LedgerSentenceRules.spacedNormalize(marker)) else { return true }
        return !LedgerSentenceRules.amountCandidates(in: String(spaced[found.upperBound...])).isEmpty
    }

    /// **纠错形状**：恰好两个钱数，且其中一个紧挨着一个否定 / 纠正词（「3.60 no 360」「4.50 not 45」「not 45, 4.50」
    /// 「36 不对 是 3.6」「36, meant 3.6」）。⚠️ 否定词必须**紧挨着数**：「3 coffees no sugar 9.60」不算。
    static let correctionPatterns: [String] = [
        #"\d[\d.,]*\s*(?:no|not|nae|nope|wasn't|wasnt|isn't|isnt|->|→|不是|不对|错了|应该是|而不是|才对)[\s,，]*(?:it's|its|it was|but|是|应该是|而是)?\s*\d"#,
        #"(?:^|[\s,，。])(?:no|not|不是)\s*\d[\d.,]*[\s,，]*(?:but|it's|its|it was|是|而是|应该是)?\s*\d"#,
        #"\d[\d.,]*[\s,，]*(?:meant|should be|shoulda been|should've been|shouldve been|其实是|实际是|应该是)\s*\d"#,
    ]
    /// ⛔ 「这个月房租 3200 不是 3000」「the rent this month is 950 not 900」不算：那是**这一期账单按实际金额确认**
    ///    （`recurringConfirmDueWithAmount`），碑在 `verbMarkers[.configure]` 波 2 ③ —— 那一族刻意没有先验、走模型，这里不抢。
    static let thisPeriodBillFrames: [String] = ["这个月", "本月", "这期", "这一期", "this month", "this period", "this month's"]
    static func hasCorrectionShape(_ utterance: String) -> Bool {
        guard LedgerSentenceRules.amountCandidates(in: utterance).count == 2 else { return false }
        guard !mentionsAny(thisPeriodBillFrames, in: utterance) else { return false }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return correctionPatterns.contains { spaced.icuRange(of: $0, options: .regularExpression) != nil }
    }

    /// **限额说法** + 钱数 = 设预算（「一个月只准我花三千块」「keep me under 500 a month」「不能超过 3000」）。
    /// ⛔ 问句不算（「did I stay under 500 this month」是查）。两个读者：`prior` 的 `<budget-limit>` 与能力表 `budgetSet`。
    /// ⛔⛔ 2026-09-08 对抗验伪收窄：只留「**花钱是宾语**」的说法。通用限量词（以内 / 不能超过 / 别超过 / 控制在 /
    /// 封顶 / no more than / stay under / keep it under / cap at / only spend …）在别的对象下同样成立（「体重不能超过 60」
    /// 「stay under 2 hours」），红线⑤当场判它不是判据。
    static let budgetLimitFrames: [String] = [
        "只准我花", "只准花", "只能花", "最多花", "最多只能花", "花超了", "超了提醒我", "超了喊我", "超了告诉我",
        "only let me spend", "only allowed to spend", "limit my spending", "spending limit", "spending cap",
        "cap my spending", "don't let me spend", "dont let me spend", "only let me spend",
    ]
    /// 限额句必须点一个**周期**（一个月只准我花 / keep me under 500 **a month**）—— 没周期的「只能花 50」是在说眼前这一笔。
    static let budgetLimitPeriodWords: [String] = [
        "一个月", "每月", "每个月", "这个月", "一周", "每周", "每星期", "一年", "每年",
        "a month", "per month", "monthly", "this month", "each month", "every month", "a week", "per week", "weekly", "a year",
    ]
    static func hasBudgetLimitShape(_ utterance: String) -> Bool {
        guard mentionsAny(budgetLimitFrames, in: utterance), hasMoneyAmount(utterance), !hasQuestionShape(utterance) else { return false }
        guard mentionsAny(budgetLimitPeriodWords, in: utterance) else { return false }
        // 消费活动词在场 ⇒ 这是一笔账不是限额（「只能花 50 打车」）。
        // ⛔ 不拿 `hasShortLogShape` 当让路条件：「一个月只准我花三千块」自己就是短句形状（恰好一个钱数），
        //    拿它让路等于把这条判据整个关掉（落地实测：四种写法全落 log/<amount>）。
        if hasSpendingActivityShape(utterance) { return false }
        return true
    }

    /// 周期词只是**背景**吗：① 对比 / 吐槽框架（「每个月都这样 / 都肉疼」「same as every month」「like always」）；
    /// ② 这一笔**已经划走**（「扣了」「went out」「got taken」）。两种都是在说今天这一笔，⛔ 不是在立周期账。
    /// 两个读者：`prior` 的 `<recurring>`（两处）与 `LedgerSentenceRules.refusal` 的 `.recurringEntry`。
    static let recurrenceBackgroundFrames: [String] = [
        "都这样", "都是这样", "都这么", "都一样", "都肉疼", "都心疼", "都要命", "跟每", "和每", "像每", "一如既往", "老样子",
        "same as every", "same as each", "same as always", "same as usual", "like every", "like each", "like always",
        "as every month", "as usual", "as always", "every month it", "each month it",
        "扣了", "扣款了", "划扣了", "被扣", "扣走",
        "went out", "came out", "gone out", "got taken", "was taken", "been taken", "came off", "was debited", "got debited",
        "just paid", "just went",
    ]
    static func recurrenceIsBackground(_ utterance: String) -> Bool { mentionsAny(recurrenceBackgroundFrames, in: utterance) }

    /// 一个词表条目是不是「拉丁单词」（走词边界模式）。
    static func isLatinSingleWord(_ entry: String) -> Bool {
        guard !entry.contains(where: \.isWhitespace) else { return false }
        let n = normalize(entry)
        guard !n.isEmpty, n.contains(where: \.isLetter) else { return false }
        return n.allSatisfy { ($0.isLetter && $0.isASCII) || $0 == "-" || $0 == "'" }
    }

    /// 一个词表条目在这句话里命中了吗（两种模式的分派，碑在 `hasDomainWord`）。
    /// ⚠️ 现算版：签名不变，逐字等于「先 `domainNeedle` 再 `domainNeedleMatches`」。
    ///   扫整张表的地方请读预先算好的那几张静态表（`domainLexiconNeedles` /
    ///   `AssistantThreadRules.domainNeedlesWithinNames`），⛔ 别在循环里调它。
    static func domainEntryMatches(_ entry: String, normalizedText: String, loweredText: String) -> Bool {
        domainNeedleMatches(domainNeedle(entry), normalizedText: normalizedText, loweredText: loweredText)
    }

    /// 一条词表条目**预先归一化**之后的样子（§7-104 性能）。三格逐字就是 `domainEntryMatches`
    /// 原来每调一次都要现算的那三样 —— ⛔ 别往这里加任何新判断。
    struct DomainNeedle: Equatable, Sendable {
        /// `normalize(entry)`。空串 = 这一条永远命不中（判据原文的 `guard !needle.isEmpty`）。
        let needle: String
        /// 走拉丁单词的词边界模式吗（`isLatinSingleWord(entry) && !domainL10nKeys.contains(needle)`）；
        /// 否则按归一化子串认。
        let wordMode: Bool
        /// 词边界模式下要不要再要一道词尾边界（≤ `latinShortWordMax` 个字母的短词）。
        let needsTail: Bool
    }

    /// 把一条词表条目预先归一化（顺序、条数与入参一一对应，空串条目照样占一格）。
    static func domainNeedle(_ entry: String) -> DomainNeedle {
        let needle = normalize(entry)
        return DomainNeedle(needle: needle,
                            wordMode: !needle.isEmpty && isLatinSingleWord(entry)
                                && !domainL10nKeys.contains(needle),
                            needsTail: needle.filter(\.isLetter).count <= latinShortWordMax)
    }

    /// ⭐ B068（2026-10-13）：**多词条目里要按词边界认的那几条**（归一化键 → 原样条目）。
    /// 域内表默认把多词条目按**归一化子串**认（碑在 `hasDomainWord`）—— 空白一删，`class pass` 就是
    /// `classpass`，正好夹在「my class passed the exam」「how many first class passengers fit on a plane」里
    /// （补词前零模型实测这两句是 outOfScope，⛔ 补完不许翻成域内）。
    /// ⇒ 这几条在子串命中**之后再过一道** `markerHit`（保留空白的小写串上判词首边界；末词 ≤ 4 个字母时
    /// 再判词尾边界 —— `pass` 恰好 4 个字母，所以复数单列一条 `class passes`）。
    /// ⚠️ 已知代价：`class passes` 的末词 6 个字母，按 `markerHit` 口径不判词尾 ——「the class passes the test」
    ///   这种动词用法会开闸（落点是动词那一跳，零写入）；记账助手的输入框里几乎碰不到。
    /// ⛔ 只给这张表里的条目加闸，其余多词条目一个字不动（它们靠子串白拿的屈折形态十轮语料绿着）。
    ///   §7-104 的预归一化表与它的漂移读者也不受影响：多查的那一次只发生在子串**已经**命中、且键在这张表里时。
    static let domainWordBoundedPhrases: [String: String] = Dictionary(
        uniqueKeysWithValues: ["class pass", "class passes"].map { (normalize($0), $0) })

    /// 一条**预先归一化过**的条目在这句话里命中了吗（两种模式的分派，碑在 `hasDomainWord`）。
    static func domainNeedleMatches(_ entry: DomainNeedle, normalizedText: String, loweredText: String) -> Bool {
        let needle = entry.needle
        guard !needle.isEmpty else { return false }
        guard entry.wordMode else {
            guard normalizedText.contains(needle) else { return false }
            // B068：词边界多词条目（表与碑在 `domainWordBoundedPhrases`）。
            guard let phrase = domainWordBoundedPhrases[needle] else { return true }
            return markerHit(phrase, normalizedText: normalizedText,
                             spacedText: LedgerSentenceRules.spacedNormalize(loweredText))
        }
        var cursor = loweredText.startIndex
        while let found = loweredText.range(of: needle, range: cursor..<loweredText.endIndex) {
            let headOK: Bool = {
                guard found.lowerBound > loweredText.startIndex else { return true }
                let prev = loweredText[loweredText.index(before: found.lowerBound)]
                return !(prev.isLetter && prev.isASCII)
            }()
            let tailOK: Bool = {
                guard entry.needsTail, found.upperBound < loweredText.endIndex else { return true }
                let next = loweredText[found.upperBound]
                return !(next.isLetter && next.isASCII)
            }()
            if headOK && tailOK { return true }
            cursor = loweredText.index(after: found.lowerBound)
        }
        return false
    }

    /// 金额句式：**两条任一成立**（① 数字 + 钱的说法；② 数字自带小数分位）。
    /// 两条各自的碑写在 `currencyMarkers` / `centsPattern` 上。
    /// ⭐⭐ **字母型的钱记号要过词边界**（2026-08-19 R-Q 补，评测台当场打出来的）。
    ///
    /// 病例是德语的 `de-oos-europe`：「wie viele Länder hat **Europa** 2024」——
    /// 归一化删空白之后 `europa2024` 里夹着 `euro`，于是一句关于欧洲的闲聊拿到了
    /// 「有数字 + 有钱的说法」＝ 域内信号。这与 `Asda` 夹着 `as`、`laptop upgrade`
    /// 夹着 `top up` 是**同一个坑**，只是这次落在了域闸上。
    ///
    /// ⭐ 顺带修掉一个**中英两半早就有、一直没人发现**的同族缺陷：
    /// `quid` 夹在 `liquid` 里 —— 「3 liquid ounces」此前也是域内。
    ///
    /// ⚠️ 判据只对**纯拉丁字母**的记号生效：`£` / `€` / `¥` / `$` 与「元 / 块 / 镑」
    /// 一律照旧按子串（符号两侧本来就是数字，要词边界等于把 `32$` 整条否掉）。
    /// ⚠️ 词边界判在**原文**上（`normalize` 删空白之后根本没有边界可言）——
    /// 复用 `LedgerSentenceRules.occursAsWord`，⛔ 别在这里另抄一份。
    static func currencyMarkerHit(_ utterance: String, _ marker: String) -> Bool {
        let needle = normalize(marker)
        guard !needle.isEmpty else { return false }
        if needle.allSatisfy({ $0.isLetter && $0.isASCII }) {
            return LedgerSentenceRules.occursAsWord(marker, in: utterance)
        }
        return normalize(utterance).contains(needle)
    }

    // MARK: 域闸的第四、第五条（2026-09-05 AI 接口审计批）

    /// **消费活动词**：与数字**合取**才开闸（⛔ 单独不开）。审计语料实跑：期望域内的句子里
    /// zh 11.3% / en 14.7% 代码闸全落空、只剩 contentTagging 一票（同一句两趟标签不同 ⇒
    /// 「有时认得出、有时认不出」）。共同形状是「数字 + 消费活动」而没有钱的单位：
    /// 「上了一节私教课 200」「昨天吃饭 30，打车 20」「Filled up the car, 65」「Taxi 23 for work」。
    /// 红线 §2-4 禁止把「吃了 / lunch」这类词收进域内表 —— **单独出现**时它们确实与账本无关；
    /// 但 `hasAmountShape` 本身就是一条合取判据（数字 ∧ 钱的说法），这里再立一条同形的：
    /// **数字 ∧ 消费活动词**。只开闸、不投票（红线 §2-6）。
    /// 失败方向：「给我讲 3 个笑话」没有活动词 ⇒ 不开；「吃了 3 个包子」开闸后落一张没金额的
    /// 草稿卡（3 个 是量词，`nonMoneySuffixes` 挡掉）—— 多点一下取消那一侧。
    static let spendingActivityWords: [String] = [
        // zh（子串）
        "吃饭", "吃了", "吃的", "喝了", "喝的", "打车", "坐车", "坐地铁", "坐公交", "打的", "加油",
        "买菜", "买了", "买的", "点了", "外卖", "看电影", "理发", "剪头", "停车", "门票", "机票",
        "火车票", "高铁", "住宿", "酒店", "民宿", "水电", "话费", "挂号", "看病", "买药", "健身",
        "私教", "上课", "课时", "学费", "礼物", "红包", "请客", "聚餐", "下午茶", "奶茶", "咖啡",
        "早饭", "午饭", "晚饭", "早餐", "午餐", "晚餐", "宵夜", "夜宵", "零食", "超市", "网购",
        "淘宝", "京东", "拼多多", "滴滴", "美团", "饿了么", "打车费", "车费", "油费",
        "水果", "买烟", "买酒",
        // en（词边界）
        "lunch", "dinner", "breakfast", "brunch", "coffee", "latte", "tea", "drinks", "beer", "pub",
        "takeaway", "takeout", "groceries", "grocery", "taxi", "uber", "cab", "bus", "train", "tube",
        "fuel", "petrol", "diesel", "parking", "tickets", "ticket", "cinema", "movie", "haircut", "gym",
        "session", "topped", "top-up", "topup", "loaded",
        "netflix", "spotify", "amazon", "shopping", "clothes", "shoes", "pharmacy", "doctor", "dentist",
        "hotel", "flight", "flights", "hostel", "booked", "ordered", "filled up", "car wash", "laundry",
        "gift", "present", "tip", "snacks", "supermarket", "delivery", "membership",
        "takeaways", "deisel", "petrol", "奶茶", "食饭", "饮茶", "的士", "外买", "叫了个",
        // ⭐ 2026-09-08 盲写 dev（prior-steals）：账单名 ——「insurance went out this morning 187 same as every month」
        //    此前整句域外（域内表只收了「房租 / rent」这一条账单名）。⚠️ 与「房租」不同，它进的是**合取**这一格：
        //    裸的「保险到期了」「my insurance renewal」没有数字，闸照旧不开。中英同批。
        "insurance", "保险",
        // ⭐ 同批：门 A 还款的转账说法（「tom transferred me back the 60」此前整句域外）—— 同样只在**数字 ∧ 词组**时开闸：
        //    「he sent me back the wrong size」没有数字，闸不开。中文半边（「转我了 / 转给我了」）靠金额 / 短句形状过闸，不进表。
        "sent me back", "transferred me back",
    ]

    /// 问句头（「how much」「多少」「几多」）+ 消费活动词 同样开闸：「how much have i blown on takeaways
    /// this month」「how much deisel this quarter」「这个月奶茶喝了几多钱」—— 没有数字、没有域内词，
    /// 此前整句域外。
    /// ⚠️ **两个读者**：上面那条「问句头 ∧ 消费活动词」与下面 `hasAggregateQuestionShape` 的
    ///    「问句头 ∧ 时段词」—— 同一张表、同一个匹配器（`markerHit`）。
    /// ⭐ 2026-09-07 blind-dev（六人盲写 156 句）补的三族，每一条都救到了一句盲写：
    ///  · **次数头**「几次 / 几回」：「滴滴这月打了几次」「我这个月去了几回药店」（`how many` 早在）；
    ///  · **付没付 / 去没去**「did i pay / did i go」：「did i pay the leccy this month」
    ///    「hw many times did i go to timmies this month」（打错的 `hw many` 谁都救不了，`did i go` 救得了）；
    ///    ⚠️ 中文半边的对应说法「有没有去 / 有没有付」**收不了**：「有没有」是 teach 的标记（「有没有导出功能」），
    ///    收进来只会让闸开了、动词跳仍落 teach —— 缺口另记，⛔ 别在这里硬塞。
    ///  · **钱去哪了**「money go / money going」+「钱都去哪 / 钱去哪 / 钱花哪 / 钱都花哪」：
    ///    「where did all my money go last month」「wheres all me money going this month」。
    ///    ⚠️ `money go` 尾词 2 字母 ⇒ 两侧词边界（`money goes` 不命中，那是第三人称的闲聊）。
    static let queryHeadWords: [String] = [
        "多少", "几多", "几笔", "几次", "几回", "how much", "how many", "what did i spend", "what i spent",
        "did i pay", "did i go", "money go", "money going",
        "钱都去哪", "钱去哪", "钱花哪", "钱都花哪",
    ]
    /// 问价不是问账（「how much is the bus fare」「一杯咖啡多少钱」）—— 活动词 + 问句头那条闸不开。
    /// ⭐ 2026-09-07：问**岁数 / 温度**同样不是问账 ——「他今年多少岁」「今天多少度」里
    ///    「多少」与「今年 / 今天」都在，`hasAggregateQuestionShape` 靠这两条把它们挡在外面
    ///    （域外哨兵实测：补之前两句都会过闸，各落一张「今年 / 今天总支出」的答非所问卡）。
    static let priceQuestionHeads: [String] = ["how much is a", "how much is the", "how much does a", "how much does the",
                                               "how much are", "what does a", "多少钱一", "一杯多少", "一份多少", "什么价", "多贵",
                                               "多少岁", "多少度"]
    static func hasSpendingActivityShape(_ utterance: String) -> Bool {
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        let hasDigit = utterance.contains(where: { $0.isNumber && $0.isASCII })
        let hasQueryHead = queryHeadWords.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
            && !priceQuestionHeads.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
        guard hasDigit || hasQueryHead else { return false }
        return spendingActivityWords.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }

    /// ⭐⭐ **聚合问句头 ∧ 时段词** 开闸（2026-09-07 blind-dev 盲写集）。⛔ 问句头**单独不开**。
    ///
    /// ## 病灶
    /// blind-dev 期望 query 的 26 句里 12 句 `domainSignal=false`（零模型实跑 12 句全被顶回去；带模型 11 句被
    /// 顶回去、「比上月超了多少」靠 contentTagging 那一票侥幸过闸），而其中 6 句 `prior` **早已命中 query**：
    /// 「上个月出差烧了多少」prior=query/多少、「滴滴这月打了几次」prior=query/几次、「比上月超了多少」prior=query/比上月、
    /// 「when did i last do the car wash」prior=query/when did i last、「how much have i gied greggs this month」
    /// prior=query/how much、「how many times wis i in tesco express last week」prior=query/how many times
    /// （既有 dev 语料同族：`qe-total-minimal`「how much this month」`inv-en-039`「how much in EUR this month」）。
    /// 共同形状：**一个问数的头 + 一个账本读得出的时段**，句里没有域内词、没有数字、没有消费活动词
    /// （出差 / 打了 / greggs / leccy / timmies 都不在 `spendingActivityWords` 里 —— ⛔ 也不该往那张表里追：
    /// 它按活动 / 商户逐个收，永远追不上盲写的商户名与方言动词）。
    ///
    /// ## 为什么是合取、为什么另一半是「时段」
    /// 「多少 / how much」单独出现时与账本无关的句子太多（「15 乘 4 等于多少」「how much does the moon weigh」
    /// 「how many people live in London」—— 三句都是域外哨兵，`prior` 全命中 query，闸门必须照旧关着；
    /// 碑在 `domainLexicon`：**`verbMarkers` 不开闸**）。把「多少」钉到账本上的，是**「这个月 / 上周 / 去年」**
    /// 这一维：一句「问一个数、还圈了一段时间」的话，在一个记账助手里几乎只可能是在问这段时间的账。
    /// ⭐ 时段那一半**直接调查动词第二跳自己的 `LedgerQueryRules.periodPrior`**（⛔ 不另抄一份时段表）：
    ///    闸开的条件与第二跳能读出时段的条件是同一条判据 —— 闸开了，第二跳就一定读得出那段时间。
    /// ⚠️ `priceQuestionHeads` 照旧生效（「how much is the bus fare this month」「今天多少度」不开）。
    ///
    /// ## 失败方向
    /// 「how many people came this year」这类域外话会过闸，落一张「今年总支出」的答非所问卡 —— 多点一下就走；
    /// 反方向是「我明明在问这个月的账却被顶回去」。域外哨兵 94 句逐句实测零翻转（见交付里的 selfCheck）。
    /// 只开闸、不投票（红线 §2-6）：动词仍由 `prior` / 模型判。
    static func hasAggregateQuestionShape(_ utterance: String) -> Bool {
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        guard queryHeadWords.contains(where: { markerHit($0, normalizedText: text, spacedText: spaced) }),
              !priceQuestionHeads.contains(where: { markerHit($0, normalizedText: text, spacedText: spaced) })
        else { return false }
        return LedgerQueryRules.periodPrior(utterance) != nil
    }

    /// ⭐⭐ **最近一笔问句**：「上次 / 上回 … 是什么时候 / 哪天」「when did i last / when was i last …」
    /// （2026-09-07 blind-dev）。问的是**最近一笔的日期**，句子结构上没有时段（它问的就是那个日期）、
    /// 没有数字、多半也没有域内词：「我上回去伊藤是啥子时候」「when did i last do the car wash」
    /// 「上次去星巴克是哪天」`qz-last-when-natian`「when was I last at Starbucks」`qe-last-at` 此前整句域外。
    ///
    /// 判据是合取：**第二跳自己的 `lastOccurrence` 标记**（`LedgerQueryRules.aggregatePrior`，⛔ 不另抄
    /// 一份「上次」表）∧ **一个问时间 / 问数的词**（什么时候 / 哪天 / 几号 / when，或 `queryHeadWords`
    /// 里的问句头 ——「the last time I went to Nando's, how much was it」`qe-last-went` 走后一半）。
    /// ⛔ 裸的「上次」/ `last time` 不开：「上次说的那件事」「last time it rained」。
    /// ⚠️ 它还是 `prior` 里 `<last-when>` 那一票的判据（碑在那里）：中文的「是什么时候 / 是啥子时候」
    ///    里夹着 teach 的「是什么 / 是啥」，闸开了动词跳也得跟上。
    /// ⭐ 2026-09-08 对抗验伪收窄：只认**疑问形态**。裸 `when` / 裸「什么时候」会让「什么时候能报销」
    /// 「30 quid when I was at the pub」也命中 `<last-when>`（一句记账被定案成查最近一笔）。
    /// 中文认句尾的「是什么时候 / 是哪天 / 是几号（+的|呢|啊|来着）」，英文认「when did i / when was i / when was the last」。
    static let lastOccurrenceWhenWords: [String] = [
        "是什么时候", "是啥时候", "是啥子时候", "是哪天", "是哪一天", "是几号",
        "when did i", "when was i", "when was the last", "when's the last", "when is the last", "when was my last",
    ]
    static func hasLastOccurrenceShape(_ utterance: String) -> Bool {
        guard LedgerQueryRules.aggregatePrior(utterance) == .lastOccurrence else { return false }
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return (lastOccurrenceWhenWords + queryHeadWords).contains {
            markerHit($0, normalizedText: text, spacedText: spaced)
        }
    }

    /// **用户自己的名字**（库里真实存在的卡名 / 分类名）：一句话点了名就在说这个账本
    /// （「健身卡还剩多少」「把上个月的娱乐全删掉」「what's left on my gym card」此前整句域外 ——
    /// 卡名与分类名是运行时数据，静态词表结构上看不见）。
    /// ⚠️ 判据：名字 ≥ 2 个汉字或 ≥ 4 个字母（「Tea」「食」太短），拉丁名过整词边界
    ///    （`Health`⊄healthy）。失败方向：「my health is fine」开闸后落一张 chips 卡 ——
    ///    看得见、点一下就走；反方向是「我明明点了自己的卡 / 分类却被顶回去」。
    static func mentionsRuntimeName(_ utterance: String, names: [String]) -> Bool {
        guard !names.isEmpty else { return false }
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        for name in names {
            for (isHead, candidate) in [(false, name)] + runtimeNameHeads(name).map({ (true, $0) }) {
                let n = normalize(candidate)
                let letters = n.filter(\.isLetter).count
                let isLatin = isLatinMarker(candidate)
                // 头词的中文门槛比整名高一档（≥ 3 字）：「健身卡」的头「健身」两个字是普通词、会夹在
                // 「健身房」「健身操」里（中文没有词边界，红线 §3）；拉丁头词照旧过整词边界、≥ 4 个字母。
                // ⛔ 拉丁头词门槛提到 ≥ 5（对抗验伪）：4 个字母会让「gift」「rent」这类通用词当头词开闸。
                guard (isLatin && letters >= (isHead ? 5 : 4)) || (!isLatin && n.count >= (isHead ? 3 : 2)) else { continue }
                if isLatin {
                    if LedgerSentenceRules.occursAsWord(candidate, in: spaced, boundary: .latinLetters) { return true }
                } else if text.contains(n) {
                    return true
                }
            }
        }
        return false
    }

    /// ⭐ 名字的**头词**（2026-09-07）：「Presto card」的用户只说「presto」（「presto」「topped up my presto 20 bucks」），
    /// 「Oyster card」说「oyster」。判据是去掉一个**通用尾巴**（card / 卡）之后剩下的那一段，
    /// 长度门槛：拉丁 ≥ 4 个字母（「Gym card」的 gym 不够长、不进）、中文 ≥ 3 字（「健身卡」的「健身」不进，
    /// 理由在 `mentionsRuntimeName` 里）。
    /// ⛔ 只剥这两个尾巴 —— 它们是储值卡名的构词法（碑在 `kindMarkers[.topUp]`），不是一张同义词表。
    static let runtimeNameGenericTails: [String] = [" card", "卡"]
    static func runtimeNameHeads(_ name: String) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        return runtimeNameGenericTails.compactMap { tail in
            guard lowered.hasSuffix(tail), trimmed.count > tail.count else { return nil }
            let head = String(trimmed.dropLast(tail.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return head.isEmpty ? nil : head
        }
    }

    /// `hasAmountShape` 里中文数词后面那一串钱字（碑在 `LedgerSentenceRules.cjkMoneyUnitsAll`）。
    /// ⚠️ 「刀」不进域闸：「砍一刀 / 一刀切」是习语，而带数码的「1200刀」早由短句形状开闸（本机实跑）。
    static let cjkMoneyAlternation: String = LedgerSentenceRules.cjkMoneyUnitsAll
        .filter { !$0.contains("¥") && !$0.contains("￥") && $0 != "刀" }
        .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")

    static func hasAmountShape(_ utterance: String) -> Bool {
        // ⚠️ 分位那一条判在**原文**上：`normalize` 只删空白、不动小数点，
        //    但正则里的 `(?!\d)` 需要原样的边界，写在原文上更直白。
        if hasCentsShape(utterance) { return true }
        // ⚠️ 2026-09-06：`Character.isNumber` 对「一 / 两 / 十 / 百」为真 ⇒ 「设一个存钱目标」「今年想攒下
        //    一万，存钱目标定一下」里的「一」+「钱」被当成钱的形状，先验落成 log（一句改设置被答成
        //    记一笔）。数字要么是 ASCII 数码，要么是**中文数词紧跟着钱字**（「一百块」「两千元」）。
        let text = normalize(utterance)
        let hasDigit = text.contains { $0.isNumber && $0.isASCII }
        // ⭐ 2026-09-07：钱字那一半改从 `LedgerSentenceRules.cjkMoneyUnitsAll` 生成（一份表）——「五十港元」
        //    「食饭五十蚊」此前整句域外；¥ / ￥ 贴着数词的写法没人这么打，滤掉。
        let hasCJKMoney = text.icuRange(of: "[一二两三四五六七八九十百千万零几]+(?:" + cjkMoneyAlternation + ")",
                                    options: .regularExpression) != nil
        let hasSpelledMoney = LedgerSentenceRules.spacedNormalize(utterance)
            .icuRange(of: spelledMoneyPattern, options: .regularExpression) != nil
        guard hasDigit || hasCJKMoney || hasSpelledMoney else { return false }
        if hasCJKMoney || hasSpelledMoney { return true }
        return currencyMarkers.contains { currencyMarkerHit(utterance, $0) }
    }

    // MARK: 周期与运行时名字的结构判据（2026-09-06 AI 接口审计批 · configure 家族实跑）

    /// **周期词**：「每月 1 号房租 2000」「rent is £1200 on the 1st of every month」「top up my Oyster
    /// card by £40 every Monday」—— 有周期词的句子是在建 / 改周期账，⛔ 不是记一笔（此前先验落空 ⇒
    /// 模型票 log ⇒ 记动词再按「每月」拒成 `recurringEntry`：用户看到的是一次拒绝而不是一张周期账卡）。
    /// ⚠️ 只收**说周期**的词，⛔ 不收当形容词 / 时长用的（「每天一杯咖啡 30」是记一笔 —— 周期账没有「每天」这一档；
    ///    「did the weekly shop」「monthly travelcard £150」是买了一次东西）。审计语料实跑翻掉过这几句。
    static let recurrenceWords: [String] = [
        "每月", "每个月", "每周", "每星期", "每年", "每季度", "月月", "每月初", "每月底",
        "every month", "each month", "per month", "a month", "every week", "each week", "per week",
        "every year", "each year", "per year", "every quarter",
        "every monday", "every tuesday", "every wednesday", "every thursday", "every friday",
        "every saturday", "every sunday", "of every month", "of each month",
        "/mo", "/month", "/yr", "/year", "/wk", "/week", "p/m", "pcm",
    ]
    static func mentionsRecurrence(_ utterance: String) -> Bool {
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return recurrenceWords.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }

    /// 库里真实存在的名字（运行时数据），分三格 —— 每一格在结构判据里的用法不同。
    struct RuntimeNames: Sendable {
        var categories: [String] = []
        var accounts: [String] = []
        var templates: [String] = []
        init(categories: [String] = [], accounts: [String] = [], templates: [String] = []) {
            self.categories = categories; self.accounts = accounts; self.templates = templates
        }
        var all: [String] { categories + accounts + templates }
        static let none = RuntimeNames()
    }

    /// 周期账的管理动词（与模板名合取 ⇒ configure）。
    static let templateManagementWords: [String] = [
        "停掉", "停了", "暂停", "先停", "跳过", "删掉", "删了", "删除", "确认", "记这期", "交了", "扣款日",
        "改到", "改成", "不是", "按实际", "这期", "这个月", "到期", "该交",
        "pause", "skip", "delete", "remove", "confirm", "mark it", "paid the", "is due", "due,", "log it",
        "change the", "update the", "is now", "not the usual", "this month is", "stop the",
        // ⭐ 2026-09-07 blind-dev 批：**「不要这条了」的口语**（与模板名合取才算，⛔ 单独不开闸）。
        //   实跑（补之前）：「cancel my spotify」`unclear gate[D prior=-]`（Spotify 就在模板名单里，
        //   而这张表里一个 cancel 都没有 ⇒ `<template>` 规则空转、整句交给模型 ⇒ 模型答 teach）；
        //   「房租不用记了」「猫粮不订了」同病。⚠️ 中英同批（红线②）。
        //   ⛔ 裸的 `stopped` / `ended` 不收：「netflix stopped working」不是管周期账（`stop` 4 字母、
        //   `markerHit` 判词尾边界 ⇒ 结构上盖不住 stopped）。
        //   ⛔⛔ 2026-09-08 对抗验伪：裸 `cancel` / `stop` / 「取消」**不收** —— 只收**带对象**的形态。裸 `cancel`（6 字母，
        //   `markerHit` 只判词首）盖住 `cancellation`：「van insurance cancellation fee 80」若 van insurance 在模板名单里
        //   ⇒ 一句记账被推成一张暂停 / 删除卡；「把房租的账都取消共享」也会被 `<template>` 劫走（另有 actionPrior 让路）。
        "取消订阅", "取消这条", "取消掉", "不续", "不订", "不用记", "别再记", "不用再记", "不用提醒", "别提醒",
        "cancel the", "cancel my", "cancel it", "cancelled my", "cancelled the", "stop the", "stop my", "stop logging",
        "stop reminding", "don't remind", "dont remind",
    ]
    /// 分类的管理动词（与分类名合取、且没有账本单位词 ⇒ configure）。
    static let categoryManagementWords: [String] = [
        "改名", "合并", "并到", "删掉", "删除", "去掉", "新建", "加一个", "加个",
        "rename", "merge", "delete", "remove", "get rid of", "create", "add a",
    ]
    /// **卡**的管理动词（与**卡名**合取 ⇒ edit）。⚠️⚠️ 方向与上面两张表**相反**，理由是结构性的：
    /// 分类与周期账各自是一个**设置对象**（`CapabilityKey` 里有 `categoryCreate` / `categoryRename` /
    /// `categoryDelete`、`recurringAdd` / `recurringUpdate` / `recurringDelete` …），所以「名字 + 管理动词」
    /// 在它们那里落 configure；而**卡不是设置对象** —— `CapabilityKey` 里一条 account* 能力都没有，
    /// 卡名只是每一行账上的一格字符串。于是「只点了卡名 + 管理动词」在 configure 那一侧
    /// **没有任何落点**，它只可能是 `LedgerEditRequest.setAccount`（把一批账的卡名那一维改掉）。
    ///
    /// ⛔⛔ **删除那一族（删掉 / 删除 / 去掉 / delete / remove / get rid of）一个都不收**，与上面那张表
    /// 刻意不对称 —— 正因为卡不是设置对象，「删掉健身卡」在用户嘴里多半是「把这张卡从卡名单里去掉」，
    /// 而落进改动词会被 `LedgerEditRules.actionMarkers` 读成 `.delete`。本机实跑（把删除族加进这张表的
    /// 诊断版，`--no-model`）：「删掉健身卡」→ `bulk{delete per=thisPeriod acc=健身卡}`，
    /// 「delete the Gym card」/「remove the Oyster card」/「get rid of the Gym card」逐句同形 ——
    /// 一句管卡片的话会删掉那张卡**这个月的全部账**。红线④：误拒可以接受，⛔ 静默删错一批账不可以。
    /// ⇒ 那一族照旧交给模型 / 摆 chips（今天实跑 `route=unclear`），与改之前逐字相同。
    ///
    /// ⚠️ 收词照着**第二跳**那两张表（`LedgerEditRules.accountTargetMarkers` / `renameTargetMarkers`）的
    /// **合并**与**改名**两族抄：第一跳放行的说法要与第二跳切得出落地卡的说法对得上，少收就是
    /// 「路由进来了却当场 `missingTargetAccount` 拒绝」。⛔ 那两张表里的「归到 / 算到 / 移到 / 放到 /
    /// onto / put on」一族**不收** —— 它在分类下同样成立（「以后星巴克都归到餐饮」是一句规则），
    /// 红线⑤当场判它不是判据。⛔ 也只落下那两张表里裸的「并进」：中文没有词边界，而「齐头并进」
    /// 逐字含着它，且它一条语料都没救到。
    /// ⚠️ 中文取**带方向**的三字形态（合并到 / 合并进）；英文 `merge`(5) / `rename`(6) 都长过
    /// `latinShortWordMax`(4) ⇒ 只要词首边界，`merged` / `renamed` / 分离语序的 `rename X to Y`
    /// 一并盖住（⛔ `merging` / `renaming` 断在第 5 个字母上、不含它们，但一条语料都没救到 ⇒ 不加，
    /// 与 `categoryManagementWords` 也只收 `merge` / `rename` 同口径）。
    static let accountManagementWords: [String] = [
        "合并到", "合并进", "改名成", "改名为", "改名叫", "重命名成", "重命名为",
        "merge", "rename",
    ]
    static let ledgerUnitWords: [String] = [
        "笔", "的账", "那些", "这些", "所有", "全部", "这个月", "上个月", "今年", "去年",
        "entries", "entry", "transactions", "transaction", "all my", "last month", "this month", "everything",
    ]

    static func mentionsAny(_ words: [String], in utterance: String) -> Bool {
        let text = normalize(utterance); let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return words.contains { markerHit($0, normalizedText: text, spacedText: spaced) }
    }
    static func mentionsName(from names: [String], in utterance: String) -> Bool {
        mentionsRuntimeName(utterance, names: names)
    }

    // MARK: 口语的三个形状（2026-09-07 blind-dev 批：批量改分类 / 停订阅 / 裸删除）

    /// ⭐⭐ **口语批量改分类的形状**：「指示量词 + 系动词/归类词 + 分类名」——
    /// `hasBatchActionShape`（动作 ∧ 账本名词）的口语姊妹：句里**没有动作词**，
    /// 「那些 / 那几笔 / all the X stuff / all them X ones」是账本行的指代，「是 / 算 / 归 / is / are」
    /// 是分配，分类名是落点。三者**合取**（⛔ 一个都不单独开闸：「那些人都是好人」「all the kids
    /// are at school」两样都有、独缺分类名 ⇒ 不命中）。
    ///
    /// 病例（blind-dev 2026-09-07，本机 `--no-model` 实跑，补之前）：
    ///   「药店那些全部算到看病那一类头去」`outOfScope`（一个域内词都没有）；
    ///   「saas那些全归订阅」`configure/订阅`（话题词抢走一句批量改账 ⇒ 落 `recurringAdd`，
    ///     一张凭空的**新建周期账**卡）；
    ///   「all the ubereats stuff this month is food btw」「ken what, all the greggs stuff is just food」
    ///   「all them shell ones this month are for the tax man」一律 `outOfScope`（带模型：前两句被
    ///     标签票判成 log ⇒ 一张没金额的草稿卡）。
    ///
    /// ⭐ 判据的三格，每一格都对着**已有的表**：
    ///  · 指示量词：中文 `colloquialBatchDeicticsCJK`（与 `LedgerEditRules.deicticPhrases` 同一族）；
    ///    英文是「限定词 + 1–3 个词 + stuff/ones/entries/transactions」的**结构**（⛔ 裸的 `stuff` / `ones`
    ///    仍然不收 —— 碑在 `ledgerNounWords`），外加裸的 these/those（对称中文的裸「这些 / 那些」）；
    ///  · 分配词必须**紧挨着**落点（中文按归一化子串 `precededByMarker`，英文按词边界正则）——
    ///    与第二跳 `LedgerEditRules.targetCategoryPrior` 同一条口径，于是**第一跳放行的句子第二跳
    ///    切得出目标**（不会「路由进来了却当场 `missingTargetCategory`」）；
    ///  · 落点：**运行时分类名**（用户自己的名字）∪ `LedgerEditRules.colloquialCategoryAliases`
    ///    （口语类目 → 种子分类名，只在那个种子名真在运行时名单里时成立）∪ 报税说法
    ///    （`LedgerSentenceRules.taxMarkers` + `taxman`）。
    /// ⛔ 规则句让路：句里有「以后 / from now on / always …」（`standingRuleWords`）一律不命中 ——
    ///    「以后京东那些都算购物」是 `ruleUpsert`，与 `hasBatchActionShape` 同一道闸。
    /// ⚠️ 它同时开域闸（`decideWithEvidence`），碑与 `hasBatchActionShape` 相同：三格合取的射程
    ///    够窄。本机 `--no-model` 实跑：`teach-oos.{zh,en}` 341 句（期望域外 / unclear 的 104 句在内）
    ///    route / 域闸 / 先验 / 第二跳逐行零变化；其余 20 份语料 1822 句只有 12 句路由变化、全部翻向期望。
    static let colloquialBatchDeicticsCJK: [String] = [
        "那些", "这些", "那几笔", "这几笔", "那几条", "这几条", "那批", "这批",
    ]
    /// 中文的分配词（⚠️ 只在**紧挨着落点**时算数，裸的「是」「算」「归」离开了落点一个字都不算）。
    static let colloquialAssignWordsCJK: [String] = [
        "全都是", "都是", "全是", "就是", "都算", "全算", "都归", "全归", "算到", "归到", "算", "是", "归",
    ]
    /// 英文的系动词 + 可有可无的垫词（`is all` / `are just` / `is basically`）。
    static let colloquialCopulaPattern = #"(?:^|[^a-z'])(?:is|are|were)(?:\s+(?:all|just|really|basically|actually|now|mostly|only))?\s+"#
    /// 英文的指示量词结构（判在 `spacedNormalize` 串上）。
    static let colloquialBatchDeicticPattern =
        #"(?:^|[^a-z])(?:all\s+(?:the|them|my|of\s+the|of\s+my|those|these)|the|them|those|these|my)\s+(?:[a-z0-9'&+.-]+\s+){1,3}(?:stuff|ones|entries|transactions)(?:[^a-z]|$)|(?:^|[^a-z])(?:these|those)(?:[^a-z]|$)"#

    /// 落点候选（归一化前的原样串）：运行时分类名 + 能落到运行时名的口语别名 + 报税说法。
    static func colloquialBatchTails(categories: [String]) -> [String] {
        var tails: [String] = categories
        for (alias, seed) in LedgerEditRules.colloquialCategoryAliases {
            // seed 为 nil = 只认它是个类目词、不替用户挑落点（`food`）；有 seed 的只在那个种子名真在名单里时算。
            if let seed { guard categories.contains(where: { normalize($0) == normalize(seed) }) else { continue } }
            tails.append(alias)
        }
        tails.append(contentsOf: LedgerSentenceRules.taxMarkers)
        // 报税说法要以**整个词组**紧挨着系动词（「are **for the tax man**」）—— `taxman` 单字对不上 `for the`。
        tails.append(contentsOf: ["报税", "for the tax man", "for the taxman"])
        return tails
    }

    static func hasColloquialBatchShape(_ utterance: String, categories: [String]) -> Bool {
        guard !mentionsAny(standingRuleWords, in: utterance) else { return false }
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        let hasCJKDeictic = colloquialBatchDeicticsCJK.contains { text.contains($0) }
        let hasLatinDeictic = spaced.icuRange(of: colloquialBatchDeicticPattern, options: .regularExpression) != nil
        guard hasCJKDeictic || hasLatinDeictic else { return false }
        for tail in colloquialBatchTails(categories: categories) {
            let needle = normalize(tail)
            guard !needle.isEmpty, text.contains(needle) else { continue }
            if isLatinMarker(tail) {
                // 英文落点：系动词（+ 垫词）紧挨着它，两侧词边界。
                let escaped = NSRegularExpression.escapedPattern(for: LedgerSentenceRules.spacedNormalize(tail))
                let pattern = colloquialCopulaPattern + escaped + #"(?:[^a-z]|$)"#
                if spaced.icuRange(of: pattern, options: .regularExpression) != nil { return true }
            } else if LedgerEditRules.precededByMarker(text, needle, markers: colloquialAssignWordsCJK) {
                return true
            }
        }
        return false
    }

    /// configure 先验的这个标记该不该给口语批量形状让路：**只有**当它本身就是一个分类名
    /// （「订阅」/ `subscription` 既是话题词又是种子分类名）或一个分配连接词（「都算 / 都归」）时。
    /// ⛔ 「预算 / 改成 / 打开 …」这些真设置词一个都不让（「那些都是预算内的」照旧走配）。
    static func colloquialBatchOverridesConfigureMarker(_ marker: String, categories: [String]) -> Bool {
        let m = normalize(marker)
        guard !m.isEmpty, !m.hasPrefix("<") else { return false }
        if ["都算", "全算", "都归", "全归", "算到", "归到"].contains(m) { return true }
        return categories.contains { let c = normalize($0); return c == m || c == m + "s" }
    }

    /// ⭐ **停订阅的形状**：停用动词 ∧ 订阅对象的说法（月费 / 会员 / the X one / membership …）。
    /// 服务的是**模板名单里没有**的那个名字（「figma那个月费停了 不续了」「stop the sky sports one
    /// ive cancelled it」「cancelled my gym membership」）—— 名单里有的走 `<template>` 规则。
    /// ⛔ 两格单独都不开闸：「车停了」「stop the car」「cancel my meeting」「我不续签了」照旧域外。
    /// 落点：`configure` ⇒ 能力表 `recurringSetActive`（同批补的「带对象」标记）⇒ delta 那一跳
    /// 的模板格由 `AssistantDeltaSchema.codePriors` 验「名字真在原话里」，不在就整格摘掉
    /// ⇒ 一句「还差一格」的零写入拒绝（`CapabilityError.missingValue`），而不是暂停错一条（碑在那里）。
    /// ⚠️ 拉丁词按**整词**认（`occursAsWord`，两侧词边界）：`markerHit` 对 ≥5 字母的词只判词首 ⇒ `cancel`
    ///    会盖住 `cancellation`（「van insurance cancellation fee 80」是一句记账）—— 本机实跑打出来的。
    ///    ⛔ `stopped` 不收：「my netflix subscription stopped working」不是管周期账。
    static let subscriptionStopWords: [String] = [
        "停了", "停掉", "暂停", "先停", "不续", "不订", "退订", "取消了", "不用记了", "别再记", "不用再记",
        "stop", "cancel", "cancelled", "canceled", "unsubscribe", "unsubscribed", "pause",
    ]
    static let subscriptionObjectWords: [String] = [
        "月费", "年费", "会费", "会员", "订阅", "续费", "包月", "包年",
        "subscription", "subscriptions", "membership", "direct debit", "standing order", "monthly",
    ]
    static let subscriptionObjectPattern = #"(?:^|[^a-z])the\s+(?:[a-z0-9'&+.-]+\s+){1,3}one(?:[^a-z]|$)"#
    static func hasSubscriptionStopShape(_ utterance: String) -> Bool {
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        let saysStop = subscriptionStopWords.contains { word in
            isLatinMarker(word)
                ? LedgerSentenceRules.occursAsWord(word, in: spaced, boundary: .latinLetters)
                : text.contains(normalize(word))
        }
        guard saysStop else { return false }
        if subscriptionObjectWords.contains(where: { markerHit($0, normalizedText: text, spacedText: spaced) }) { return true }
        return spaced.icuRange(of: subscriptionObjectPattern, options: .regularExpression) != nil
    }

    /// ⭐ **裸删除整句**（碑与 `bareWipeSentences` 同一条：⛔ `==` 不是 `contains`）。
    /// 「删了」「delete the last one」「delete that last one, wrong car」—— 一句只有删除动词 +
    /// 一个（或没有）单数指代的话，在记账助手里只可能指**刚记的那一笔**；落点由单笔层
    /// `EntryEditRules` 造 `.justLogged`（没有回执 ⇒ `.noReceipt` 追问「删哪一笔」，有 ⇒ 确认卡）。
    /// ⛔ 「删了微信」「delete the photo」「delete my account」不在集合里 ⇒ 照旧域外。
    /// ⛔ `scrap that` / `scrap it` / `drop it` 刻意不收：它们是 `AssistantThreadRules.dismissPhrases`
    ///    （卡在场时 =「算了」），两张表按整句相等各认各的，⛔ 别让同一句话在两层指两件事。
    /// ⚠️ 先掐掉**第一个分句之后**的尾巴（「, wrong car」「，记错了」）与句首/句尾垫词
    ///    （please / 吧）再比 —— 掐尾巴只会让串更短，结构上不可能把别的句子变成表里的一条。
    static let bareDeleteSentences: [String] = [
        "删了", "删掉", "删除", "删", "删了它", "删掉它", "删除它", "把它删了", "把它删掉",
        "删了这个", "删掉这个", "删了那个", "删掉那个", "这个删了", "那个删了", "这个删掉", "那个删掉",
        "删了这笔", "删掉这笔", "删了那笔", "删掉那笔", "删掉最后一笔", "删了最后一笔", "最后一笔删了",
        "把最后一笔删了", "把最后一笔删掉", "删掉最后那笔", "删了最后那笔",
        "delete", "delete it", "delete that", "delete this", "delete that one", "delete this one",
        "delete the last one", "delete that last one", "delete the last", "delete last one",
        "delete the previous one", "remove it", "remove that", "remove this", "remove that one",
        "remove the last one", "remove that last one", "get rid of it", "get rid of that",
        "get rid of the last one",
        // 拼音打快 / 漏字母的形态（blind-dev `bd-yyz-18`「delet the last one」）：整句相等的集合里放几条
        //   错字零代价。⛔ `bin …` / `trash …` 不收：第二跳的删除动作表里没有它们，路由进来只会落成
        //   一次答非所问的 `missingTargetCategory`。
        "delet it", "delet that", "delet the last one", "delet that last one",
    ]
    static let bareDeleteLeadingFillers: [String] = [
        "please", "pls", "plz", "ok", "okay", "just", "hey", "yeah", "yes", "no", "nah", "can you", "could you",
        "请", "帮我", "麻烦", "那就", "就", "直接", "给我",
    ]
    static let bareDeleteTrailingFillers: [String] = [
        "please", "pls", "plz", "thanks", "thank you", "thx", "ta", "cheers", "then", "now", "for me", "mate", "pal",
        "吧", "呗", "啦", "哦", "呀", "一下", "好了", "好吗", "行吗",
    ]
    static func isBareDeleteSentence(_ utterance: String) -> Bool {
        var spaced = LedgerSentenceRules.spacedNormalize(utterance)
        // 只留第一个分句（「delete that last one, wrong car」「删了，记错了」）。
        if let cut = spaced.firstIndex(where: { ",，;；—".contains($0) }) { spaced = String(spaced[..<cut]) }
        spaced = spaced.trimmingCharacters(in: CharacterSet(charactersIn: " .!?。！？~"))
        let keys = Set(bareDeleteSentences.map(normalize))
        var frontier: [String] = [spaced]
        var seen: Set<String> = [spaced]
        for _ in 0..<3 {
            var next: [String] = []
            for current in frontier {
                let key = normalize(current)
                if !key.isEmpty, keys.contains(key) { return true }
                for filler in bareDeleteLeadingFillers {
                    let f = LedgerSentenceRules.spacedNormalize(filler)
                    if current.hasPrefix(f + " ") || (!isLatinMarker(filler) && current.hasPrefix(f)) {
                        let stripped = String(current.dropFirst(f.count)).trimmingCharacters(in: .whitespaces)
                        if !stripped.isEmpty, seen.insert(stripped).inserted { next.append(stripped) }
                    }
                }
                for filler in bareDeleteTrailingFillers {
                    let f = LedgerSentenceRules.spacedNormalize(filler)
                    if current.hasSuffix(" " + f) || (!isLatinMarker(filler) && current.hasSuffix(f)) {
                        let stripped = String(current.dropLast(f.count)).trimmingCharacters(in: .whitespaces)
                        if !stripped.isEmpty, seen.insert(stripped).inserted { next.append(stripped) }
                    }
                }
            }
            if next.isEmpty { break }
            frontier = next
        }
        return frontier.contains { keys.contains(normalize($0)) }
    }

    // MARK: 金额句式 ③：记账短句形状（2026-09-05 AI 接口审计批）

    /// 「星巴克 32」「午饭 25」「lunch 12」「Tesco 23」——**恰好一个金额 token + 一小段
    /// 非数字内容**，且句子里没有算术 / 疑问 / 系动词 / 编号头。
    ///
    /// ⚠️⚠️ 为什么现在收（读完再动）：这一族是记账助手最短、最常打的那一句，而它此前
    /// **只靠 contentTagging 那一票**过闸（`hasAmountShape` 刻意不收裸整数，理由是
    /// 「3 加 5 等于几」）。本机实跑（2026-09-05，标签票在场）：「午饭 25」「lunch 12」
    /// 「Haagen-Dazs 45」一律 `outOfScope`；标签票弃权时（`--no-tags`，真机上
    /// contentTagging 实例不就绪就是这个形态）连「星巴克 32」「Tesco 23」「coffee 3」
    /// 都被顶回去 —— 屏幕上写着「这句话不在记账这件事里」。这是本仓自己写下的
    /// **最贵的失败方向**（域内误拒）。
    ///
    /// ⭐ 判据仍然**全在代码侧**、且比裸整数窄得多（⛔ 不是把 `hasAmountShape` 放宽）：
    ///  ① `LedgerSentenceRules.amountTokens` 认出**恰好一个**金额 token（量词 / 日期 /
    ///     时间 / 百分比 / 编号那一族在那张表里就被剪掉 ——「8 点开会」「第 3 章」「50%」
    ///     「wait 5 minutes」一个 token 都没有；「3 加 5 等于几」有两个）；
    ///  ② 去掉那个 token 之后还剩 ≥ 2 个非空白非标点字符（「32」自己不是一句话）；
    ///  ③ 整句 ≤ `shortLogMaxLength` 个字符（闲聊里带数字的句子几乎都更长）；
    ///  ④ 没有 `shortLogBlockers` 里的词：算术 / 疑问词 / 系动词 / `at` / 编号头 / 计量词。
    /// ⚠️ 已知代价（接受）：「iPhone 17」「bus 25」这类**编号头没收全**的句子会过闸，
    ///    落点是一张草稿卡（商户 iPhone · 金额 17，看得见、点一下就走）；反方向的落点是
    ///    用户最常打的那一句被整句顶回去。⛔ 别为了补编号头把它做成一张长表 —— 失败方向
    ///    已经算过，短表够用。
    /// ⚠️ `hasAmountShape` 本身**一个字没动**（`AssistantRouterTests` 仍断言
    ///    「星巴克 32」不是金额句式）—— 这一条是另一道门，只在 `prior` 与域闸上并联。
    static let shortLogMaxLength = 30
    /// 纯拉丁句子的字符预算（碑在 `withinShortLogBudget`）。
    static let shortLogMaxLatinLength = 24

    static let shortLogBlockers: [String] = [
        // 算术
        "加", "减", "乘", "除", "等于", "plus", "minus", "times", "divided", "equals",
        // 疑问
        "几", "多少", "吗", "？", "?", "how", "what", "when", "why", "which", "who", "where",
        // 系动词 / 时间介词（「I am 30」「meeting at 10」「call me at 5」）
        "is", "am", "are", "was", "were", "pm", "o'clock",
        // 编号头（短表，碑在上面）
        "room", "table", "gate", "bus", "platform", "chapter", "page", "floor", "flight",
        "seat", "iphone", "ios", "android", "version", "pin", "code", "level", "episode",
        "season", "unit", "lesson", "line", "route", "no.", "#", "第", "版本", "房间", "桌", "登机口",
        // 计量（量词表没收的那几个）+ 集数 / 年龄
        "公里", "千米", "米", "公斤", "度", "分钟", "km", "cm", "mm", "miles", "degrees", "mins",
        "集", "今年", "years old", "year old", "born",
        // 计量名词在数字**前面**的写法（「today's steps 10000」是「走了 10000 步」的镜像）——
        // 量词表只挡得住跟在数字后面的那一半。
        "steps", "步数", "卡路里", "calories", "reps", "bpm", "words",
        // 闹钟 / 提醒 / 排行 / 进账（「set an alarm for 7」「top 5 merchants」「兼职工资到账 1200」）
        "alarm", "reminder", "timer", "top", "bottom", "best", "worst",
        "工资", "到账", "收入", "salary", "income", "got paid", "received", "payslip",
        "ounces", "oz", "litres", "liters", "grams", "liquid",
        // 只有一个通用改动词 + 一个数（「改成 900」「make it 1500」）：那是对上一张卡的跟进，
        //    没有挂起时不该被当成一句新记账（P10 审计语料 receipt-amend 实跑翻掉的两段）。
        "改成", "换成", "调成", "设成", "设为", "make it", "set it", "change it", "should be",
        "change the", "change my", "set the", "set my", "make the",
        // ⭐ 2026-09-07：不定冠词形（「set a savings goal of 500」——纯拉丁句改按词数算预算之后，
        //    这一句进了短句形状、被判成记一笔 500）。⚠️ 中文这一半**没有对称条目**：「设个预算 500」先命中
        //    configure 的「预算」；「设个存钱目标 500」漏的是另一道门（`currencyMarkers` 的「钱」⊂「存钱」，
        //    `hasAmountShape` 直接放行），拦截词管不到它 —— 缺口如实记在这里。
        "set a", "set an",
        // ⭐ 范围词（本机 949 句既有语料实跑打出来的：「上个月 100 以上的都归到日用」是一句
        //    **改账**，它的动词「归到」不在动词表里，短句形状会先一步把它判成记一笔）——
        //    带范围词的句子从来不是「记一笔」的短句。
        "都", "以上", "以下", "超过", "all", "every", "above", "below", "over", "under",
        "more than", "less than",
        // ⭐ 2026-09-07：中文半边缺了「大于 / 小于」（英文的 more than / less than 早就在）——
        //    多金额形状立起来之后「小于 100 大于 500」（查账的范围句）会被当成两笔花销。
        "大于", "小于",
        // ⭐ AW3 ⑳（2026-11-01，AW4-F03）：**计数 / 编号名词的复数与四语写法**。「il lira 20 pages」（法语「他会读 20 页」）修前过了短句形状
        //   ⇒ 一张 £20、商户「il lira」的可确认草稿 —— 拦截词按整词比，表里只收了单数 page。只收「数 + 名词」只读得成计数 / 编号的那几个
        //   （页 / 章 / 站台 / 登机口 / 版本 / 代码 / 关卡 / 集 / 楼层（étage）与上面那几个计量词的单复数和四语写法，外加协调者点名的意大利语 pagine）。
        //   ⛔ 不收复数或译文本身就能是一笔花销的：flights / seats / lessons / rooms / tables / buses / lines / units / seasons / floors / pins 与
        //   vol / Flug / vuelo / voo · place / Platz / asiento · cours / clase / aula · chambre / Zimmer / habitación / quarto · mesa / Tisch · autobús ·
        //   ligne / línea / linha · unidad · temporada / saison · piso / planta / andar · porte / puerta / portão · quai —— 单数那几个挡的是编号读法
        //   （room 12 / flight 120），复数和这些译文没有编号读法，「flights 300」「lessons 60」「chambre 80 €」是真支出。
        //   ⛔ 也不收德语 Grad（英语 grad = 毕业：「grad dinner 30」）、法语 pas（否定词）、葡语 anos（欧葡里「bolo / festa / prenda de anos」是生日，
        //   一笔真支出 —— 葡语的年龄句改在 `hasShortLogShape` 里按形状挡），以及英文单数 step / degree / word（「step class 8」「degree fees 9250」
        //   「Word licence 7」是真支出；表里原有的是复数）。
        "pages", "pagine", "página", "páginas", "seite", "seiten",
        "chapters", "chapitre", "chapitres", "kapitel", "capítulo", "capítulos",
        "platforms", "gleis", "andén", "andenes", "gates",
        "versions", "versión", "versiones", "versão", "versões",
        "codes", "código", "códigos",
        "levels", "niveau", "niveaux", "stufe", "nivel", "niveles", "nível", "níveis",
        "episodes", "épisode", "épisodes", "folge", "folgen", "episodio", "episodios", "episódio", "episódios",
        "étage", "étages", "etage", "etagen",
        "mots", "wörter", "worte", "palabras", "palavras",
        "schritte", "pasos", "passos",
        "rep", "répétitions", "wiederholungen", "repeticiones", "repetições",
        "calorie", "kalorien", "calorías", "calorias",
        "mile", "milles", "meilen", "millas", "milhas",
        "degrés", "grados", "graus",
        "minutes", "minuten", "minutos",
        "ounce", "onces", "unzen", "onzas", "onças",
        "litre", "liter", "litro", "litros",
        "gram", "gramme", "grammes", "gramm", "gramo", "gramos", "gramas",
        "ans", "jahre", "años",
    ]

    static func hasShortLogShape(_ utterance: String) -> Bool {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, withinShortLogBudget(trimmed) else { return false }
        let tokens = LedgerSentenceRules.amountTokens(in: trimmed)
        guard tokens.count == 1, let token = tokens.first else { return false }
        // 序数（the 5th / 3rd）不是钱：量词表按「词」认，接在数字后面的 st/nd/rd/th 只能在这里挡。
        if trimmed.icuRange(of: token + #"\s*(st|nd|rd|th)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return false
        }
        // 四位年份（「Europa 2024」「iOS 2026」）不是钱；「我 30 了 / 他 25 岁」是年龄。
        if token.count == 4, let year = Int(token), (1900...2100).contains(year) { return false }
        if trimmed.icuRange(of: #"^(我|你|他|她|它|我们|他们)\s*\d+(\.\d+)?\s*(了|岁|啦|咯)?$"#, options: .regularExpression) != nil {
            return false
        }
        // ⭐ AW3 ⑳：葡语的年龄句（「tenho 30 anos」「faço 30 anos amanhã」）—— anos ⛔ 不进拦截词（欧葡「bolo / festa / prenda de anos」是生日，
        //   一笔真支出），只按「ter / fazer + 数 + anos」这个形状挡（西 años / 法 ans / 德 Jahre 在拦截词表里）。
        if trimmed.icuRange(of: #"(?i)^(?:eu\s+|ele\s+|ela\s+)?(?:tenho|tens|tem|temos|têm|faço|faz|fazes|fazemos|fazem)\s+\d+\s+anos(?![\p{L}])"#,
                            options: .regularExpression) != nil {
            return false
        }
        // ⭐ AW4 ㉔（2026-11-01，AW5-F02 葡语那一半）：葡语的「保修 N 年」同样按形状挡（碑在 `portugueseWarrantyYearsShape`）。
        if portugueseWarrantyYearsShape(trimmed) { return false }
        let rest = trimmed.replacingOccurrences(of: token, with: " ")
        guard hasNonNumericContent(rest) else { return false }
        // ⭐ 2026-09-08：句尾的是非问（「小张那五百还了没有」「房租交了没」）不是记一笔 —— 那是在问。碑在 `hasPolarQuestionShape`。
        if hasPolarQuestionShape(trimmed) { return false }
        return !shortLogBlocked(trimmed)
    }

    /// ⭐ AW4 ㉔（2026-11-01，AW5-F02 葡语那一半）：**葡语保修名词 + 「数 + ano(s)」** ⇒ 不是记账短句。
    ///
    /// 病例：保修拒绝卡修前教的裸短语「garantia de 3 anos」照着打一遍，被短句形状读成一张金额 3、主币种的
    /// 可确认记账草稿（零模型 trace，037bd532 那棵树编的二进制；part 3c 真机 W4-10.04 同一个落点）。
    /// 法 / 德 / 西的同一句靠拦截词里的单位词挡住（ans / jahre / años ⇒ 零模型落 chips）；
    /// 葡语的 anos ⛔ 进不了拦截词（欧葡「bolo / festa / prenda de anos」是生日，一笔真支出 —— AW3 ⑳），
    /// ⇒ 与上面那条葡语年龄句同一个做法：按形状挡，只在**同一句里还有保修名词**时才算
    /// （名词整条转调 `AssistantLexiconL10n.eWarrantyLoose` 的 pt 那一族，⛔ 不在这里另抄一份词）。落点与法 / 德 / 西相同（chips）。
    /// ⛔ 为什么不把保修名词直接放进拦截词：那会连「garantia estendida 49」（不带币种的保修购买）一起挡成 chips，
    ///   而法 / 德 / 西的同一句（extension de garantie 49 / Garantieverlängerung 49 / garantía extendida 49）照旧记账 ——
    ///   零模型 trace 实测（拦截词那一版编的二进制：「garantia estendida 49」从记账变成 chips），修法从拦截词收窄成这条形状。
    ///   带币种的保修购买（「garantia estendida 49 €」）本来就走
    ///   `hasAmountShape` 的 `<amount>` 先验（排在短句形状前面），两种修法都碰不到它。
    /// ⚠️ pt 的 `garantia` 与西语不带重音的写法同形：西语那一句的单位是 años（已在拦截词里），这里只认 ano / anos。
    static func portugueseWarrantyYearsShape(_ trimmed: String) -> Bool {
        let lowered = trimmed.lowercased()
        guard AssistantLexiconL10n.eWarrantyLoose.pt.contains(where: {
            LedgerSentenceRules.occursAsWord($0, in: lowered, boundary: .latinLetters)
        }) else { return false }
        return lowered.icuRange(of: #"(?<!\d)\d{1,3}\s*anos?(?![\p{L}])"#, options: .regularExpression) != nil
    }

    /// ③ 的长度预算按**书写系统**各算各的（2026-09-07 盲写批）：含汉字的句子 ≤ `shortLogMaxLength`（24 → 30：语音口述的
    /// 中文句子常在 25–30 字，全部 dev 语料实跑 +1 翻向期望、0 翻离、域外哨兵 0 漏）；
    /// ⛔⛔ 纯拉丁句子**仍按字符数**（`shortLogMaxLatinLength` = 24）—— 对抗验伪：改按词数之前得先给
    /// `AssistantLexiconL10n` 补四语拦截词（ist / sind / est / sont / es / son / é / são / más de / mais de…），否则
    /// 「mein Jahresbudget ist 5000」「apaga os lançamentos acima de 50」会从 configure / edit 变成一张支出草稿。
    static func withinShortLogBudget(_ trimmed: String) -> Bool {
        let hasCJK = trimmed.contains { ch in
            ch.unicodeScalars.first.map { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) } ?? false
        }
        return trimmed.count <= (hasCJK ? shortLogMaxLength : shortLogMaxLatinLength)
    }

    /// ② 「去掉金额之后还剩内容」：≥ 2 个非空白非标点非符号字符，**或者一个 emoji**（2026-09-07）——
    /// 「🍜32」「🍜 25」里的 emoji 就是商户 / 分类（`Character.isSymbol` 对 emoji 为真，此前被当成没有内容）。
    /// 判据是首个标量 `isEmoji` 且非 ASCII：数码与 `#` `*` 是 ASCII、不算；`£` `$` 不是 emoji。
    static func hasNonNumericContent(_ rest: String) -> Bool {
        var count = 0
        for ch in rest {
            if ch.isWhitespace || ch.isPunctuation { continue }
            if ch.unicodeScalars.first.map({ $0.properties.isEmoji && !$0.isASCII }) == true { return true }
            if ch.isSymbol { continue }
            count += 1
            if count >= 2 { return true }
        }
        return false
    }

    /// ④ 拦截词（两种形状共用；碑在 `shortLogBlockers`）。`multi` = 多金额形状：跳过 `multiAmountExemptBlockers`。
    /// ⭐ 介词 + 数 的时间 / 序号形（「meeting at 10」「moved to 4」「from 9 to 5」）按**形**挡，⛔ 不再挡裸的 `at`：
    ///    「12 at pret」「last Friday at Nando's 24」里的 `at` 后面是地点，那正是英文记账最常见的说法。
    ///    ⚠️ 对抗验伪补的护栏：「gave 20 to 3 people」—— to + 数 + 人 / kids / friends 不是时间，不挡。
    static func shortLogBlocked(_ trimmed: String, multi: Bool = false) -> Bool {
        let lowered = trimmed.lowercased()
        for blocker in shortLogBlockers + (multi ? multiAmountBlockers : []) {
            if multi, multiAmountExemptBlockers.contains(blocker) { continue }
            let latin = blocker.first?.isASCII == true && blocker.first?.isLetter == true
            if latin {
                if LedgerSentenceRules.occursAsWord(blocker, in: lowered, boundary: .latinLetters) { return true }
            } else if lowered.contains(blocker) {
                return true
            }
        }
        return lowered.icuRange(of: #"\b(at|to)\s*\d+(?!\s*(?:people|persons|kids|friends|mates|guys|人|个|位))"#,
                             options: .regularExpression) != nil
    }

    /// 多金额形状**专属**的拦截词。⛔⛔ 对抗验伪补齐：两个数之间的**否定**（更正句）· **区间与并列连接词**
    /// （「entries between 100 and 500」「100 到 500 之间的账」是受支持的金额区间查询，⛔ 不许被劫成「一句两笔」）·
    /// **四语系动词与算术词**（「cuánto es 3 más 5」「quanto é 3 mais 5」是金库语料的域外哨兵，golden/P5 钉着）。
    static let multiAmountBlockers: [String] = [
        "不是", "not",
        "between", "and", "or", "到", "至", "之间", "或者", "entre", "et", "und", "y", "e", "ou", "o", "bis", "jusqu",
        "es", "é", "está", "são", "son", "ist", "sind", "est", "sont", "más", "mais", "plus", "font", "mal", "durch",
        "乘", "加", "减", "除", "等于", "times", "divided", "minus", "equals",
    ]

    /// 多金额形状里**不算**拦截词的：「都」在「水费86电费213 都是我付的」里是 both（英文的 both 本来就不在表里）；
    /// 它进表是为了挡单金额短句里的批量改账（「100 以上的都归到日用」—— 那句另有「以上」挡着）。
    static let multiAmountExemptBlockers: Set<String> = ["都"]

    /// ⭐ **多金额形状**（2026-09-07 盲写批）：一句里 ≥ 2 个金额 token（四位年份不算）+ 去掉金额还剩内容 + 没有拦截词
    /// ⇒ 域内。落点是第二跳的 `.multipleAmounts`「一次只记一笔」—— 比「不在记账这件事里」诚实得多
    /// （「水费86电费213 都是我付的」「早上打车42 中午饭58」此前整句域外）。
    /// ⛔⛔ **只开闸、不进 `prior`**（对抗验伪）：进了 prior 就是定案压过模型票 ——「entries between 100 and 500」
    /// 带模型本来落 query（金额区间），定案成 log 就劫走了一条受支持的查询。
    static func hasMultiAmountShape(_ utterance: String) -> Bool {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, withinShortLogBudget(trimmed) else { return false }
        let tokens = LedgerSentenceRules.amountTokens(in: trimmed)
        let money = tokens.filter { !($0.count == 4 && Int($0).map { (1900...2100).contains($0) } == true) }
        guard money.count >= 2 else { return false }
        var rest = trimmed
        for token in tokens { rest = rest.replacingOccurrences(of: token, with: " ") }
        guard hasNonNumericContent(rest) else { return false }
        return !shortLogBlocked(trimmed, multi: true)
    }

    /// ⭐⭐ **一张表里的一条标记在这句话里命中了吗**（2026-09-05 AI 接口审计批，动词表与能力表共用）。
    ///
    /// 两种模式（碑与 `hasDomainWord` 同源）：
    ///  · **含中日韩字的标记**：照旧按**归一化子串**认；
    ///  · **拉丁标记**（去掉空白后只剩 ASCII 字母 / 撇号 / 连字符；可以是多词短语）：判在**保留空白的
    ///    小写串**上（`LedgerSentenceRules.spacedNormalize`），**词首必须是词边界**；标记**最后一个词
    ///    ≤ 4 个字母时再要一道词尾边界**。
    ///
    /// 为什么（审计语料实跑打出来的两族）：
    ///  ① 四语标记跨语言泄漏进英文：法语 `change la` 归一化删空白后是 `changela`，正是
    ///    「change last month's Tesco entries…」的真子串 ⇒ 一句英文批量改账被判成**配设置**；同族
    ///    `active`⊂inactive、`muda`(pt)⊂Bermuda、`comment`(fr) 把「any comment on my spending」判成 teach；
    ///  ② 英文自己的：`lent`⊂「Lidl entries」判成记账、`total`⊂totally。
    /// 屈折形态的取舍与域内表同一条：长词只要词首（`spend` 盖住 spending），短词两侧都要
    /// （`log a` 不再盖住 `log an` —— 表里已单列）。
    static func markerHit(_ marker: String, normalizedText: String, spacedText: String) -> Bool {
        if normalize(marker) == "budget", budgetIsOnlyTravelModifier(normalizedText) { return false }
        let needle = normalize(marker)
        guard !needle.isEmpty else { return false }
        guard isLatinMarker(marker) else { return normalizedText.contains(needle) }
        let spacedNeedle = LedgerSentenceRules.spacedNormalize(marker)
        let lastWordLetters = spacedNeedle.split(separator: " ").last.map { $0.filter(\.isLetter).count } ?? 0
        let needsTail = lastWordLetters <= latinShortWordMax
        var cursor = spacedText.startIndex
        while let found = spacedText.range(of: spacedNeedle, range: cursor..<spacedText.endIndex) {
            let headOK: Bool = {
                guard found.lowerBound > spacedText.startIndex else { return true }
                let prev = spacedText[spacedText.index(before: found.lowerBound)]
                return !(prev.isLetter && prev.isASCII)
            }()
            let tailOK: Bool = {
                guard needsTail, found.upperBound < spacedText.endIndex else { return true }
                let next = spacedText[found.upperBound]
                return !(next.isLetter && next.isASCII)
            }()
            if headOK && tailOK { return true }
            cursor = spacedText.index(after: found.lowerBound)
        }
        return false
    }

    /// 英文 budget 修饰旅行商品时不是 App 的预算设置；仍有另一次 budget 出现则保留原意。
    static func budgetIsOnlyTravelModifier(_ text: String) -> Bool {
        let compact = normalize(text)
        var remainder = compact
        for noun in ["airlines", "airline", "hotels", "hotel", "flights", "flight", "hostels", "hostel", "accommodation"] {
            remainder = remainder.replacingOccurrences(of: "budget" + noun, with: "")
        }
        return compact.contains("budget") && !remainder.contains("budget")
    }

    /// 「拉丁标记」= 去掉空白后只剩 ASCII 字母 / 撇号 / 连字符（可含多词）。
    static func isLatinMarker(_ marker: String) -> Bool {
        let n = normalize(marker)
        guard !n.isEmpty, n.contains(where: \.isLetter) else { return false }
        return n.allSatisfy { ($0.isLetter && $0.isASCII) || $0 == "-" || $0 == "'" }
    }

    /// 代码侧关键词先验。返回命中的动词与**命中的那个标记**（证据）。
    ///
    /// ⭐⭐ **teach 绝对优先；其余四族先比长短、平局再比表序**
    /// （2026-08-18 R-H 换的机制，病例见 `.configure` 那段碑）。
    ///
    /// 原来是「表里从上往下，先命中的赢」，代价是一个**更具体**的标记会被排在前面的
    /// **更通用**的标记吃掉：「把**次数统计**这个模块打开」——「统计」是 `.query` 的标记、
    /// query 排在 configure 前面，于是一句「打开某个模块」被路由成了「查数」。
    ///
    /// ⚠️⚠️ **teach 那一族必须保持绝对优先，⛔ 不进长度比较** —— 这不是补丁，
    /// 这正是排序理由 ① 的原话（「问路的句子里几乎一定会出现它要问的那个功能名」）。
    /// 本轮有实证：纯长度规则跑一遍 P5，**当场红两条**（都是问路句被话题词抢走）——
    ///   · `en-teach-what`「What is a category」：teach `what is a`（归一化 7 字）
    ///     短于 configure `category`（8 字）→ 被判成「改设置」；
    ///   · `teach-lock`（held-out）：teach「怎么」（2 字）短于 configure「app 锁」（4 字）。
    /// 也就是说 ① 的适用范围恰恰是「话题词比疑问词长」那一档 —— 而那是常态。
    ///
    /// 其余四族换成长度优先之后，另外三条排序理由**全部靠平局成立**，一条都没被动：
    ///   ②「这笔的**分类**改成咖啡」：edit「这笔」= configure「分类」→ 平局 → edit ✓
    ///   ③「**预算**还剩多少」：query「多少」= configure「预算」→ 平局 → query ✓
    ///   ④ log 垫底：它的标记与别族不重叠，靠的从来不是位置
    /// ⚠️ 平局判给**表序**而不是字典序：表序是有理由的（上面三条），字典序没有。
    /// ⚠️ 长度按**归一化之后**的字符数算（`normalize` 去掉空白），
    ///    否则「app 锁」会因为多一个空格而凭空变长一档。
    /// teach 那一族里**歧义**的裸疑问词（中文没有所有格，分不开「解释 X」与「X 设成什么」）。
    ///
    /// ⚠️ 只有这几个词允许被 `settingsRead` 的能力先验夺走，其余 teach 标记一律照旧定案。
    /// ⛔ 「什么意思」⛔ 不在这里：它在 `verbMarkers` 里排在「是什么」**前面**，
    ///    「币种是什么意思」先命中它 ⇒ 照旧判 teach（那句话真的是在问「这词啥意思」）。
    /// ⚠️ 收的是 `normalize` 之后的形态（`prior` 拿 `needle` 来查这张表）。
    static let teachAmbiguousZh: Set<String> = ["是什么", "是啥"]

    /// ⭐ B069 VR-11（2026-10-13）：归一化串里**每一处**「存了」都紧跟在否定词后面吗
    /// （不 / 别 / 没，中间可隔一个 再 / 想 / 要 / 用：「不存了」「别再存了」「这个月不想存了」）。
    /// 是 ⇒ 记账那一族的「存了」不投票 —— 那句话说的是**不存**，⛔ 不是存入一笔（病例 held-out
    /// `cf-zh-savings-clear-bucun`「不存了，把存钱目标去掉」此前 prior=log/存了 ⇒ 一张没金额的存入草稿）。
    /// ⚠️ 只看**前面**的否定：`LedgerSentenceRules` 的同小句否定窗口两侧都看，而「这个月存了不少 500」里
    ///    「不」在「存了」**后面** —— 拿两侧窗口会把一笔真存入的记账票拿掉。
    /// ⚠️ 「每一处」：「上个月存了 500，这个月不存了」还有一处正面的「存了」，照旧投记账票。
    /// ⚠️ 只管「存了」这一个标记：「充了 / 垫了」没有这个病例，⛔ 别顺手推广。
    static func savedIsNegatedEverywhere(_ text: String) -> Bool {
        let all = text.components(separatedBy: "存了").count - 1
        guard all > 0, let regex = try? NSRegularExpression(pattern: "[不别没][再想要用]?存了") else { return false }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) == all
    }

    /// ⭐ B069 VR-11：配动词表里「清掉存钱目标」那一族的标记（归一化后：含「存钱目标 / savingsgoal」**且**含一个清除动作）。
    /// 结构判、⛔ 不另抄一份名单（名单在 `verbMarkers` 的 configure 那一族，碑在那一行）。
    /// 读者：`prior` —— 这一族在**问句形状**里不投票（「存钱目标删掉之后还能恢复吗」是一句问话，⛔ 不是一张清目标的卡；
    /// 修前它落 chips，修后照旧落 chips）。⚠️ 「存钱目标多少 / 存钱目标是多少」不含清除动作，不受影响。
    static func isSavingsGoalClearMarker(_ needle: String) -> Bool {
        guard needle.contains("存钱目标") || needle.contains("savingsgoal") else { return false }
        return ["去掉", "删掉", "删了", "删除", "清掉", "清了", "取消", "不要了",
                "remove", "delete", "clear", "cancel", "getridof", "nomore"]
            .contains { needle.contains($0) }
    }

    /// ⭐ B069 VR-11 第二稿（2026-10-13，第三轮盲写 dev 打出来的）：「存钱目标」与清除动作**隔着几个字**的形状 ——
    /// 「这个存钱目标我直接删了」「哎呀这个存钱目标我不用了」「stop the savings goal」。第一稿只收连写的字面量
    /// （「存钱目标删掉 / 删掉存钱目标」…），盲写 dev 上点名存钱目标的 5 句只对 1 句（证据
    /// `docs/validation/release-followup-2026-10-11/assistant-fixes-r2/ai/blind-dev/`）。
    /// 判据是**结构**（按族推广，⛔ 不是给那几句各加一个词）：
    ///  · 中文：同一小句里「存钱目标」后面隔 ≤ 4 个字跟着清除动作（删掉 / 删了 / 删除 / 去掉 / 取消 / 清掉 / 清了 /
    ///    不要了 / 不用了），或清除动作后面隔「这个 / 那个 / 我的」跟着「存钱目标」；
    ///  · 英文：清除动词（remove / delete / clear / cancel / stop / scrap / ditch / bin / get rid of）+ 至多一个限定词 +
    ///    savings goal，后面不是 reminder / notification / alert（「stop my savings goal reminders」不是清目标）。
    /// ⚠️ 只在 `prior` 的**兜底段**读：任何真标记都先赢（「存钱目标怎么删」照旧 teach），所以它只会把今天
    ///    「一个先验都没有 ⇒ chips」的句子接到配动词。⛔ 问句不算（「存钱目标删掉之后还能恢复吗」）。
    /// ⛔ 不收「不想要 / don't want」：held-out 那句英文「I don't want a savings goal any more」就是这个形状，⛔ 对着它调。
    /// ⛔ 不收没点名存钱目标的句子（「把那个目标给删了」「攒钱的事我放弃了」）：可能只是这个月不存，⛔ 不替用户猜。
    static let savingsGoalClearShapes: [String] = [
        #"存钱目标[^，,。！？!?；;]{0,4}?(?:删掉|删了|删除|去掉|取消|清掉|清了|不要了|不用了)"#,
        #"(?:删掉|删除|清掉|去掉|取消)(?:这个|那个|我的)?存钱目标"#,
        #"\b(?:remove|delete|clear|cancel|stop|scrap|ditch|bin|get rid of)\s+(?:(?:my|the|that|this|our)\s+)?savings goals?\b(?!\s*(?:reminder|notification|alert))"#,
    ]

    /// ⭐ N-A2（2026-10-14，assistant-fixes-r3）：清掉存钱目标那一族的**否决**形状 —— 清除动作被**否定**
    /// （别删 / 不用删 / 先不删 / 不要把它删掉 / don't scrap / no need to delete）或被**正反问**（要不要删 / 能不能删 /
    /// 该不该删 / 删不删 / 是否删除 / should I delete / can I delete）⇒ 这句话说的是**不删**或**在问要不要删**，
    /// ⛔ 不是一张清目标的卡。修前「存钱目标别删了」「存钱目标要不要删掉」「别删掉我的存钱目标」「don't scrap my savings goal」
    /// 零模型落 configure / `<savings-goal-clear>`（结构形状），「别删掉存钱目标」「don't delete my savings goal」落 configure /
    /// 表里的字面量 —— 同一族的两条来路，两处读者同一份判据（`savingsGoalClearIsVetoed`）。
    ///  · 中文：否定字（不 / 别 / 没 / 甭 / 莫）+ 至多两个情态或副词（用 / 要 / 必 / 想 / 能 / 会 / 该 / 需要 / 可以 / 打算 /
    ///    准备 / 急着 / 再 / 先 …）+ 可选「给我 / 帮我 / 替我」+ 可选「把 + 存钱目标 / 它 / 这个」+ 清除动作。
    ///    正反问的后半截恰好就是这个形状（「要不要删」⊃「不要删」、「能不能删」⊃「不能删」、「删不删」⊃「不删」），⛔ 不另列；
    ///    「是否删除」单列一条。
    ///    ⚠️ 「不要了 / 不用了」**本身就是清除说法**（「存钱目标不要了」「这个存钱目标我不用了」）：否定字后面跟的不是清除动作
    ///    ⇒ 不否决；「不存了 / 别存了 / 我不想再存了」同理（那是清目标的理由，碑在 `savedIsNegatedEverywhere`）。
    ///  · 英文（跑在 `spacedNormalize` 上，弯撇号已折直）：否定（don't / do not / never / no need to / won't / can't …）+ 至多两个
    ///    填充词（please / really / just / want to / need to …）+ 清除动词；或句中任何位置的 should / shall / must / can / could /
    ///    may / ought to + I / we（「can I delete my savings goal」是问能不能，⛔ 不收 `can you / could you` —— 那是请求，
    ///    同 `hasPolarQuestionShape` 的碑）；或 whether。
    /// ⚠️ **只在同一个小句里**算（`LedgerSentenceRules.clauses`）且那个小句要点名存钱目标：「别删账，删掉存钱目标」前半句的「别删」
    ///    否的是账，⛔ 不连坐后半句的清目标。
    /// ⚠️ 失败方向：否决只会把一张清目标的卡退回 chips（多问一句），⛔ 不会写任何东西 —— 所以收得宽一点无妨：
    ///    「能不能帮我把存钱目标删了」这种客气的请求也落 chips（已知射程边界，证据 README）。
    /// ⭐ 2026-10-14 第四稿（N-A7，r3 审查）：① 副词补「太 / 很 / 是很 / 不太」（「存钱目标我不太想删掉」「存钱目标不是很想删掉」修前零模型
    ///    configure）；② 「把 + 宾语」从封闭名单（我的 / 这个 / 那个 + 存钱目标 / 它）放宽成**小句内有界通配**「把」+ 至多 8 个字
    ///    （「别把我那个存钱目标删了」「不要把我设的存钱目标删掉」）—— 小句由 `LedgerSentenceRules.clauses` 切好、本来就不含句读，
    ///    `[^，。！？]` 是给读者看的护栏；③ 以问号收尾的点名小句另算一条（`questionMarkedClauses`，碑在 `savingsGoalClearIsVetoed`）。
    /// ⭐ 2026-10-14 第五稿（r4 审查 minor）：「把 + 宾语」去掉 8 字上限，**小句内不限长**（「别把我好不容易定的存钱目标删了」宾语 11 字、
    ///    「不要把我上个月刚刚设好的那个存钱目标删掉」宾语 15 字第四稿照旧 configure）。8 没有依据；不限长也误否不了肯定句 ——
    ///    「把」必须**紧跟**否定字（+ 至多两个副词 / 给我…），「别犹豫了把…删掉」「不用想了把…删了吧」「别忘了把…删掉」「不想再拖了把…删了」
    ///    里否定字（+ 至多两个副词）之后紧跟的是名单外的字（犹 / 了 / 忘 / 拖），形状在那里就断了；「没事，把…删了吧」的否定在逗号前的另一小句（第四稿肯定句哨兵 24 句 + 本稿这 5 句同类，
    ///    零模型 0 句被否决，`SavingsGoalClearFamilyTests.affirmativeClearStillConfigures`）。
    ///    ⚠️ 宾语一长，句子里别的票（「刚刚 / 那笔」「3000」）就多了 —— 被否决之后它们接走路由那一侧的落点由 `vetoedClearLanding` 收口。
    static let savingsGoalClearVetoShapesCJK: [String] = [
        #"(?:不|别|没|甭|莫)(?:需要|可以|打算|准备|急着|着急|必要|是很|不太|用|要|必|想|能|会|该|再|先|敢|太|很){0,2}(?:给我|帮我|替我)?(?:把[^，。！？]*?)?(?:删|去掉|取消|清掉|清除|清空|清了)"#,
        #"是否(?:要|需要)?(?:删|去掉|取消|清掉|清除|清空)"#,
    ]
    static let savingsGoalClearVetoShapesLatin: [String] = [
        #"\b(?:don't|dont|do not|does not|doesn't|did not|didn't|never|not|no need to|won't|will not|wouldn't|would not|shouldn't|should not|can't|cannot|can not)\s+(?:(?:please|ever|really|actually|just|even|want to|wanna|need to|have to|bother to|bother|go and|try to)\s+){0,2}(?:remove|delete|clear|cancel|stop|scrap|ditch|bin|get rid of|wipe|drop)\b"#,
        #"\b(?:should|shall|must|can|could|may|ought to)\s+(?:i|we)\b"#,
        #"\bwhether\b"#,
    ]

    /// 同一个小句里「点名存钱目标 ∧ 否决形状」（判据碑在 `savingsGoalClearVetoShapesCJK`）。
    /// 读者：`hasSavingsGoalClearShape`（结构形状那一路）、`prior` 里的 `savingsGoalClearSilenced`（表里字面量那一路）与
    /// `AssistantCapabilityMatcher.candidates` / `options`（第二跳候选的字面量那一路、全集兜底与反面补位，第四稿 N-A7 接上）。
    /// ⭐ 第四稿（N-A7）：点名存钱目标的小句**以问号收尾**（「存钱目标删掉？」「delete my savings goal?」）同样否决 ——
    ///    那是一句问话。⚠️ 只看点名存钱目标的那个小句（「删掉存钱目标，可以吗？」由 `hasQuestionShape` 的「吗」接，不归这里）；
    ///    ⛔ 不改 `hasQuestionShape / hasPolarQuestionShape`（它们先剥标点，全仓别的话题都读它们，射程不在本族）。
    /// ⭐ 第五稿（r4 审查 minor）：问号那一条收窄成 `questionVetoesClear` —— 小句里要**有清除动作**、而且**不是请求框架**。
    ///    同稿再多两个读者：路由收口 `vetoedClearLanding`（被否决的句子⛔ 落 edit，log / configure 只认真标记）与快捷指令通道
    ///    `LogSentenceIntent.requiresAssistant`（被否决的存钱目标句交给助手，⛔ 读成一笔新支出）。
    static func savingsGoalClearIsVetoed(_ utterance: String) -> Bool {
        if questionMarkedClauses(utterance).contains(where: questionVetoesClear) { return true }
        return LedgerSentenceRules.clauses(in: utterance).contains { clause in
            let compact = normalize(clause)
            if compact.contains("存钱目标"),
               savingsGoalClearVetoShapesCJK.contains(where: { compact.icuRange(of: $0, options: .regularExpression) != nil }) {
                return true
            }
            let spaced = LedgerSentenceRules.spacedNormalize(clause)
            return spaced.icuRange(of: #"\bsavings goals?\b"#, options: .regularExpression) != nil
                && savingsGoalClearVetoShapesLatin.contains { spaced.icuRange(of: $0, options: .regularExpression) != nil }
        }
    }

    /// 这个小句点名存钱目标了吗（中文「存钱目标」/ 英文整词 `savings goal(s)`，口径同 `savingsGoalClearIsVetoed`）。
    static func namesSavingsGoal(_ clause: String) -> Bool {
        normalize(clause).contains("存钱目标")
            || LedgerSentenceRules.spacedNormalize(clause).icuRange(of: #"\bsavings goals?\b"#, options: .regularExpression) != nil
    }

    /// ⭐ 第五稿（r4 审查 minor）：问号收尾的小句里的**清除动作**（中文跑在 `normalize` 上，英文跑在 `spacedNormalize` 上）。
    /// 字取自同一族已有的三份名单：否决形状的动词槽（删 / 去掉 / 取消 / 清掉 / 清除 / 清空 / 清了 · remove … wipe / drop）、
    /// 结构形状的「不要了 / 不用了」、表里的「不要存钱目标 / no (more) savings goal」—— ⛔ 不另立新词。
    /// 没有清除动作的问号小句（「存钱目标？」「我的存钱目标呢？」「存钱目标改成 5000？」「savings goal?」）⛔ 不否决：
    /// 第四稿把它们也否决了，候选被拿空之后 `options` 给空 ⇒ chips 上点「改设置」落一句问话（死路）；06066c5b 交全集 / 二选一。
    static let savingsGoalClearActionCJK = #"删|去掉|取消|清掉|清除|清空|清了|不要了|不用了|不要存钱目标"#
    static let savingsGoalClearActionLatin =
        #"\b(?:remove|delete|clear|cancel|stop|scrap|ditch|bin|get rid of|wipe|drop)\b|\bno (?:more )?savings goals?\b"#
    /// ⭐ 第五稿（r4 审查 minor）：**请求框架** —— 问号收尾、但说的是「请你删」（can you / could you / 可以吗 / 能…吗）⇒ ⛔ 不否决，
    /// 照 06066c5b 落配动词（确认卡兜底）。按族收同一形态：英文 can / could / would / will + you / u；
    /// 中文「可以 / 能」…（同一小句里）…「吗 / 嘛 / 么」（「删掉存钱目标可以吗？」「能帮我删掉存钱目标吗？」「可以帮我把存钱目标删了吗？」）。
    /// ⚠️ 只给问号那一条让路：「能不能删掉存钱目标」「can I delete my savings goal」照旧由否决形状接（正反问 / 问许可，⛔ 不是请求）。
    /// ⚠️ 名单外的请求（「please delete my savings goal?」）照旧否决 ⇒ chips（多问一句，README 已知射程边界）。
    static let requestFrameCJK = #"(?:可以|能)[^，。！？]*?[吗嘛么]"#
    static let requestFrameLatin = #"\b(?:can|could|would|will)\s+(?:you|u)\b"#

    /// 问号收尾的这个小句算不算否决：点名存钱目标 ∧ 含清除动作 ∧ ⛔ 不是请求框架（三张名单的碑在上面）。
    static func questionVetoesClear(_ clause: String) -> Bool {
        guard namesSavingsGoal(clause) else { return false }
        let compact = normalize(clause)
        let spaced = LedgerSentenceRules.spacedNormalize(clause)
        let clears = compact.icuRange(of: savingsGoalClearActionCJK, options: .regularExpression) != nil
            || spaced.icuRange(of: savingsGoalClearActionLatin, options: .regularExpression) != nil
        guard clears else { return false }
        let requests = compact.icuRange(of: requestFrameCJK, options: .regularExpression) != nil
            || spaced.icuRange(of: requestFrameLatin, options: .regularExpression) != nil
        return !requests
    }

    /// ⭐ N-A7（第四稿）：被问号（? / ？）**直接收尾**的小句。⚠️ 切句口径就是 `LedgerSentenceRules.clauses`（⛔ 不另写一份）：
    /// 问号前面那一截切出来的**最后一个**小句，就是被这个问号收尾的那一句；问号前面紧挨着别的句读（「删掉存钱目标，？」「??」）⇒ 不算。
    static func questionMarkedClauses(_ utterance: String) -> [String] {
        utterance.indices.compactMap { index -> String? in
            guard utterance[index] == "?" || utterance[index] == "？" else { return nil }
            let before = String(utterance[..<index]).trimmingCharacters(in: .whitespaces)
            guard let last = before.last, !LedgerSentenceRules.clauseBreakers.contains(last), last != "." else { return nil }
            return LedgerSentenceRules.clauses(in: before).last
        }
    }

    static func hasSavingsGoalClearShape(_ utterance: String) -> Bool {
        guard !hasQuestionShape(utterance), !hasPolarQuestionShape(utterance) else { return false }
        // ⭐ N-A2：清除动作被否定 / 被正反问 ⇒ 不是清目标（碑在 `savingsGoalClearVetoShapesCJK`）。
        guard !savingsGoalClearIsVetoed(utterance) else { return false }
        let compact = normalize(utterance)
        let lowered = utterance.lowercased()
        return savingsGoalClearShapes.contains { pattern in
            let hay = pattern.contains(#"\b"#) ? lowered : compact
            return hay.icuRange(of: pattern, options: .regularExpression) != nil
        }
    }

    // MARK: 配置域的否决（B097 ⑧，2026-10-19 assistant-1；N-A7 第三项 / N-A2 推广；同日审查修补改成句法判据）

    /// ⭐⭐ **否定形的配置 / 改账指令⛔ 不落成正向命令**（推广 r7 那条只管存钱目标的否决，到整个配置域与改动词）。
    ///
    /// 病例（04e0da2c 零模型实跑，证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/`）：
    /// 「别取消预算」「不要取消预算」→ configure，候选 [budgetClear, budgetSet] 交模型二选一；「别关掉存钱目标」→ [moduleDisable] + 反面；
    /// 「don't turn off blur」→ [amountBlurDisable, amountBlurEnable]；「不要删掉 Tesco 那条规则」→ [ruleDelete, …] —— 被否定的那条能力
    /// 照样摆在候选里，模型一挑中就是一张「关掉 / 删掉」的确认卡。r7 的 `savingsGoalClearIsVetoed` 只管存钱目标这一个话题。
    ///
    /// ⚠️⚠️ **同日审查修补（第三稿）：⛔ 不再靠一张指令动词白名单。** 第一 / 二稿的判据是「否定词 + 至多两个情态 + 可选『把 + 宾语』+
    ///    **指令动词表里的一个词**」，而那张表比设值证据表（提高 / 涨到 / raise / lower / augmente / erhöhen …）和能力标记表都窄 ——
    ///    审查的独立反例面与自写句（零模型）：「Don't raise my budget to 3000」「不要把预算提高到 3000」「预算别涨到 3000」
    ///    「N'augmente pas le budget à 3000 €」「Bitte das Budget nicht auf 3000 erhöhen」第二稿落 `[budgetSet] prior`（④ 把它们定成了设值）；
    ///    「Don't switch the language to Spanish」「Die Hauptwährung nicht auf Euro ändern」「主币种别动」「Never switch my currency to dollars」
    ///    「Don't rename Dining to Food」「不要导入那个文件」改前改后都是零模型正向命令；改动词上「Don't move my Tesco entries to Groceries」
    ///    「不要把星巴克那几笔标成报销」带模型落成批量写卡（第二稿 NF-2 的单测只覆盖删 / 改）。
    /// ⇒ 判据改成**每门语言自己的否定句法 + 被否定的那一格里有一个动作**（`configVetoes`）：
    ///  · **中文**：否定词（`configNegationCJK`）+ 至多三个情态 / 副词 / 指示词 + 可选「把 / 将 + 宾语」+ 一个动作。动作 = 动作词表
    ///    （`configActionVerbsCJK`）里的词，或者**任何一个不在排除表里的字**（「主币种别动」「别撤销」「别新建分类」—— ⛔ 不必先进白名单）。
    ///    「把」字句的否定管到小句末尾（动词在宾语后面）。⛔ 不算的：后面紧跟能力话题本身（「不要预算了」「不用预算」= 不要这个东西，
    ///    那是方向）、了 / 的 / 是 / 过 / 然 …（「不要了」「不是」「不过」「不然」）、忘 / 担心 / 客气 / 关系（「别忘了」「没关系」）。
    ///  · **英文**：否定（don't / never / not / won't / can't …）+ 至多四个填充词 + 一个动词（`configActionVerbsEN`；表外的词只要后面
    ///    三个词内压着一条能力标记也算）。⛔ 不算的：forget / worry / mind / hesitate，want / need / like + 名词（「I don't want a budget anymore」）。
    ///  · ⭐ **审查修补第二遍（同日自查）：「想要 / 需要」与动作之间夹着一个人**（六语）——「I don't want you to change the currency」
    ///    「je ne veux pas que tu changes la devise」「ich will nicht, dass du die Währung änderst」「no quiero que cambies la moneda」
    ///    「não quero que mudes a moeda」「我不想你改主币种」「我不要你把预算改成 3000」第三稿漏判，零模型落单候选的正向命令卡。
    ///    ⇒ 英文 want / need + 一两个词的人或东西（`configWantObjectsEN`）+ to + **动作动词表里的词**；四语 `wantThat`（want 后面「que + 人 +
    ///    动词」，动词要在 `action` 表里）；德语逗号后的 dass 小句并回上一句再判（`configVetoes`）；中文想要 / 需要类否定后面跳过一个人
    ///    （`configWantObjectsCJK`）再走同一套判据。「I don't want it to lock immediately」（to 后面不是动作动词 = 要更长的宽限）、「不用你管」照旧不算。
    ///  · **四语**（`AssistantLexiconL10n.cConfigVetoSyntax`）：法语 ne … pas / plus / jamais 夹着的那个动词与「ne pas + 不定式」（**任何**动词）；
    ///    德语同一小句里有 nicht / nie / niemals 且有一个动作动词或一条能力标记（动词在否定前后都行：「Erhöh das Budget nicht」
    ///    「das Budget nicht auf 3000 erhöhen」）；西语 nunca / jamás / tampoco + 任何动词、no + 西语形态的动词；葡语 não / nunca / jamais
    ///    + 任何动词。四语同样排除忘 / 担心 / 知道与「想要 / 需要 + 名词」。
    ///  · **各语言通用的排除**：否定词本身落在一条命中的能力标记 / 改账方向话题词里（「不要预算」「不设预算」「不要模糊」「别提醒」「别数」
    ///    「don't count」「don't remind」「no difumines」「不算垫付」—— 表里认得的方向说法）⇒ 那是方向，⛔ 不是否决；
    ///    「记 / 等 / 看」（log / wait / see）被否定永远读成方向（「这期房租别记了」= 跳过、「别等一分钟了」= 宽限 0）。
    ///    ⚠️ 第二稿把显示 / 模糊 / 锁 / 数 / 提醒（show / hide / blur / lock / count / remind）**一律**当相反方向放行、交模型二选一 ——
    ///    表里不认得的说法（「不要把金额糊掉」「Please don't blur my amounts」「don't lock the app」）今天落 chips（多问一句）。
    /// 三个读者（判据只有这一份）：
    ///  ① **第一跳**（`vetoedConfigLanding`）：句子落配 / 改动词、有否决、而**没有一个没被否定的指令**（`configHasAffirmativeCommand`）⇒
    ///     `.unclear`（chips，问一句）。「别关掉预算，改成 3000」里「改成」没被否定 ⇒ 照旧配动词。
    ///  ② **第二跳**（用户在 chips 上点「改设置」之后；`vetoedCapabilityKeys` → `AssistantCapabilityMatcher.candidates` / `options`）：
    ///     · 被否定的是**关 / 删 / 取消**一类 ⇒ 只拿掉标记**压在那个动词上**的能力（「别取消预算」拿掉 budgetClear、留 budgetSet；
    ///       「别删掉存钱目标」只拿掉 savingsGoalClear —— r5 `vetoedClearDropsOnlyTheClearOption` 那条「全集减一条」照旧）；
    ///     · 被否定的是**别的动作**（改 / 设 / 涨 / 换 / 动 / 导入 / raise / switch / rename …）**而且整句被否决** ⇒ 那一小句里命中的能力
    ///       全部拿掉（「Don't raise my budget to 3000」拿掉 budgetSet、「主币种别动」拿掉 homeCurrencySet）—— ⛔ 不让第二跳零模型地
    ///       落回那张被否定的设值卡；句里另有没被否定的指令时只拿压在动词上的（⛔ 别把那条指令要用的能力一起拿掉）；
    ///     · 整句被否决 ⇒ ⛔ 不补反面；拿空 ⇒ 全集减被否决的那几条（同 r7「全集减 savingsGoalClear」，⛔ 不给死路）。
    ///  ③ **方向词先验**（`AssistantCapabilityMatcher.directionPrior`）：整句被否决 ⇒ nil；它自己还要求整句一个否定词都没有（碑在那里）。
    /// ⚠️ 失败方向：判多 = 一句真指令落 chips（多问一句）、第二跳少几条候选；判漏 = 04e0da2c 的落点。⛔ 不会凭它写任何东西。
    /// ⚠️ 射程边界（README 记着）：用户在 chips 上自己点「改账」之后，改动词那一跳照旧按动词读（同 r5 `vetoedClearLanding`）；
    ///    记动词上的否定（「不要记 30」）不在这里（new-findings NF-2 写了归属）。
    struct ConfigVeto {
        /// 否决那一段（否定词起、**到小句末尾** —— 被否定的不一定是紧挨着的那个词：「Ni se te ocurra cambiar el idioma」「别把预算提高到 3000」），
        /// 落在 `normalize(utterance)` 上。判「句里还有没有一个没被否定的指令」时，落在这一段里的动词都算被否定的。
        let span: Range<String.Index>
        /// 被否定的动作（第二跳按它判哪些标记「压在动词上」）。
        let verbs: [Range<String.Index>]
        /// 这一段所在的小句（整句被否决、动作不是关 / 删时，第二跳把小句里命中的能力一起拿掉）。
        let clause: Range<String.Index>
        /// 被否定的是不是关 / 删 / 取消一类。
        let clears: Bool
        /// 否定词本身（「别 / don't / nicht / ne … pas」的那一截）—— 「否定词落在一条命中的能力标记里 ⇒ 方向」那条豁免按它判
        /// （⚠️ 德语那一段从小句开头算起，`span` 的头一个字不一定是否定词：「Budget nicht löschen」）。
        let negation: Range<String.Index>
    }

    /// 中文否定词（长的在前）。⚠️ 「特别 / 区别 / 分别 / 告别 / 个别 / 类别 / 级别 / 性别 / 识别 / 差别」里的「别」不是否定。
    static let configNegationCJK = #"(?<![特区分告离派识类级个差性辨鉴])(?:可千万别|千万别|千万不要|千万不能|可别|不要|不用|不必|无需|用不着|不准|不许|不能|不可以|不想|不需要|没必要|别|甭|莫|勿|没|不)"#
    /// 否定词与动作之间可以夹的情态 / 副词 / 指示词（至多三个，长的在前）。
    static let configNegationFillersCJK: [String] = [
        "需要", "可以", "打算", "准备", "急着", "着急", "必要", "是很", "不太", "给我", "帮我", "替我", "随便", "轻易", "擅自",
        "自动", "自己", "老是", "总是", "一直", "直接", "马上", "立刻", "现在", "今天", "这次", "以后", "随意", "这个", "那个",
        "这些", "那些", "我的", "太", "很", "用", "要", "必", "想", "能", "会", "该", "再", "先", "敢", "去", "乱", "又", "就",
        "都", "也", "还", "这", "那",
    ].sorted { $0.count > $1.count }
    /// 否定词（+ 情态）后面紧跟这些 ⇒ 否定的不是一个动作（「不要了」「不是」「不过」「不然」「别忘了」「没关系」「不客气」「别人」「不超过」…）；
    /// 「不算 / 别算 / 别当成」是改账「改回反面那一档」的说法（「这几笔不算垫付了」「别算 AA 了」），同样⛔ 不当否决；
    /// 「别让 / 别叫 + 某人 / 某事」是使役（「把金额糊掉，别让旁边的人看见」—— P6 那一句；「别让它自动续费」是在要一件事），⛔ 不当否决。
    static let configNegationNonActionsCJK: [String] = [
        // 单字动作词开头的复合词（「不开心」「不关心」「不建议」「不加班」—— 不是被否定的开 / 关 / 建 / 加）。
        "开心", "开玩笑", "开会", "开车", "开门", "开学", "开工", "开业", "开放", "开销", "开支", "开户", "开头", "开店", "开价", "开口",
        "开发", "开展", "开水", "开药", "开票", "开刀", "开饭", "开张", "开除", "开庭", "开窗", "开灯", "开机", "开关", "关心", "关注",
        "关于", "关键", "关联", "停车", "加油", "建议", "标准", "动物", "动静", "切记",
        "好意思", "关系", "客气", "担心", "着急", "犹豫", "知道", "确定", "清楚", "记得", "明白", "一定", "一样", "问题", "在乎",
        "介意", "舍得", "划算", "便宜", "当成", "当作", "经常", "怎么", "属于", "了", "的", "是", "算", "当", "让", "叫", "常", "属", "按", "照", "过", "然", "如", "少", "错", "同", "限", "管", "断", "仅", "止", "够",
        "久", "光", "但", "论", "得", "已", "妨", "忘", "怕", "懂", "行", "对", "有", "事", "人", "处", "超", "多", "高", "低",
        "贵", "大", "小", "长", "短", "快", "慢", "值", "急", "好",
    ].sorted { $0.count > $1.count }
    /// **永远读成方向**的几个动词：记（「这期房租别记了」= 跳过这一期；记动词上的否定不归这里，new-findings NF-2）、等（「别等一分钟了」=
    /// 宽限 0）、看 / 看见 / 看到（「别人别看到」是感知，不是对 App 的指令）。比它更长的动作词（「记成」⊃「记」）照旧是动作。
    /// ⚠️ 审查修补：显示 / 模糊 / 糊 / 遮 / 藏 / 锁 / 数 / 提醒 **不再一律放行** —— 被否定时只在表里认得这个说法（否定词落在一条命中的能力标记里：
    ///    「不要模糊」「别糊」「别提醒」「不要锁」「别数」）时才读成方向；表里没有的（「不要把金额糊掉」「别遮了」）落 chips（多问一句）。
    static let configContentVerbsCJK: [String] = ["看见", "看到", "记", "等", "看"].sorted { $0.count > $1.count }
    /// 「想要 / 需要 / 用 / 没有」那一类否定：后面要是一个**认得出的动作**（或「把」字句）才算否决（碑在 `cjkVetoes`）。
    static let configWantNegationsCJK: Set<String> = ["不要", "不用", "不需要", "不想", "没", "没有", "没必要", "用不着", "无需", "不必"]
    /// ⭐ 审查修补第二遍：「我不想**你**改主币种」「我不要**你**把预算改成 3000」—— 想要 / 需要类否定与动作之间夹着的那个人（长的在前）。
    ///    跳过它之后照旧走同一套判据（后面是认得出的动作或「把」字句才算否决；「不用你管」「不需要你提醒」照旧不算）。
    static let configWantObjectsCJK: [String] = ["你们", "您", "你", "他们", "她们", "他", "她", "它", "系统", "人家", "app", "助手"]
        .sorted { $0.count > $1.count }
    /// 「看不清 / 删不掉 / 打不开」这种可能补语：前一个字是动词、后一个字是补语 ⇒ 那个「不」不是祈使的否定。⚠️ 补语表⛔ 不收「动」（「预算不动」）。
    static let configPotentialVerbsCJK: Set<Character> = Set("看听找用删改关开打搞弄记算拿买吃说做写读搜查点划退转付收取存搬移挪装卸登连刷扫输放停跑走赶来回进出")
    static let configPotentialComplementsCJK: Set<Character> = Set("清见到懂了掉起下上出过开完好着住成会通")
    /// 中文动作词（长的在前）：定位「把」字句的动词、取出被否定的那个动词。⚠️ 表外的字照样算动作（碑见上）。
    static let configActionVerbsCJK: [String] = [
        "取消", "关掉", "关闭", "关了", "关上", "删掉", "删除", "删了", "去掉", "清掉", "清除", "清空", "清了", "打开", "开启", "启用",
        "停用", "停掉", "停了", "暂停", "重置", "重设", "设成", "设为", "设置", "设到", "设定", "改成", "改为", "改到", "改名", "调成",
        "调到", "调为", "调高", "调低", "调整", "换成", "换到", "换掉", "切换", "提高", "降低", "涨到", "加到", "减到", "增加", "减少",
        "加上", "添加", "新建", "创建", "导入", "导出", "撤销", "撤回", "撤掉", "撤了", "标成", "标为", "标记", "归到", "归为", "归入",
        "算成", "算作", "算到", "记成", "记为", "移到", "挪到", "搬到", "合并", "拆分", "修改", "更改", "变更", "恢复", "还原",
        "重命名", "上调", "下调", "动", "碰", "改", "设", "调", "换", "删", "关", "开", "清", "停", "撤", "加", "减", "建", "导", "标",
        "归", "移", "挪", "升", "降", "涨", "切",
    ].sorted { $0.count > $1.count }
    /// 关 / 删 / 取消一类（中文）。
    static let configClearVerbsCJK: Set<String> = [
        "取消", "关掉", "关闭", "关了", "关上", "关", "删掉", "删除", "删了", "删", "去掉", "清掉", "清除", "清空", "清了", "清",
        "停用", "停掉", "停了", "暂停", "停", "撤掉", "撤了", "撤",
    ]
    /// 「是否要删 / 是否取消」（问要不要做）—— 与否定同一个落点。
    static let configWhetherShapeCJK = #"是否(?:要|需要)?(取消|关掉|关闭|删|去掉|清掉|清除|清空|打开|开启|启用|设|改|调|换|停|重置)"#

    /// 英文否定（跑在 `spacedNormalize` 上）。
    static let configNegationEN = #"\b(?:don't|dont|do not|does not|doesn't|did not|didn't|never|no need to|won't|will not|wouldn't|would not|shouldn't|should not|can't|cannot|can not|let's not|lets not|not)\b"#
    /// 否定与动词之间可以夹的词（至多四个）。`want / need / have / going` 只在后面紧跟 `to` 时算填充（否则是「不要 + 名词」，碑见上）。
    static let configFillersEN: Set<String> = [
        "please", "ever", "really", "actually", "just", "even", "you", "u", "i", "we", "they", "it", "to", "be", "go", "and",
        "bother", "try", "again", "yet", "now", "accidentally", "also", "still", "wanna", "gonna", "dare", "simply", "suddenly",
    ]
    static let configToFillersEN: Set<String> = ["want", "need", "have", "going", "trying", "try"]
    /// ⭐ 第 7 轮修补（同族自查，与法语「ne désactive **surtout** pas」同一件事）：否定与动词之间夹着的**强调状语短语**（「Do not under any circumstances
    ///    delete the budget」「Don't for any reason change the currency」）—— 整个短语跳过（不占 `configFillersEN` 的四个名额）。封闭的一张：只收「否定极性」的强调说法。
    static let configEmphaticAdverbialsEN: [[String]] = [
        ["under", "any", "circumstances"], ["in", "any", "circumstances"], ["in", "any", "case"], ["at", "any", "point"], ["at", "any", "time"],
        ["for", "any", "reason"], ["by", "any", "chance"], ["at", "all"], ["whatever", "you", "do"], ["no", "matter", "what"],
    ]
    /// 英文动作动词（整词，带 -s / -ed / -ing 等后缀；不规则过去式单列）。
    static let configActionVerbsEN = #"^(?:turn|switch|shut|set|reset|change|raise|lower|increase|decrease|bump|put|make|move|mark|file|rename|import|export|undo|revert|add|create|delete|remove|cancel|clear|stop|disable|enable|activate|deactivate|get|wipe|drop|scrap|ditch|kill|touch|mess|alter|adjust|modify|update|edit|apply|convert|recategori[sz]e|categori[sz]e|tag|label|assign|reassign|merge|split|pause|resume|skip|confirm|use|swap|replace|double|halve|cut|reduce|lift|bring|take|restore|erase|purge|archive|mute|close|open|limit|cap|transfer|shift|bin|axe|zero|start|end)(?:s|es|ed|d|ing|ting|ping|ped|ted)?$|^(?:made|got|gotten|took|taken|brought|done)$"#
    /// 关 / 删 / 取消一类（英文）；turn / switch / shut 要后面三个词内有 off 才算。
    static let configClearVerbsEN = #"^(?:delete|remove|cancel|clear|stop|disable|deactivate|wipe|drop|scrap|ditch|kill|erase|purge|mute|pause|cut|bin|axe|get)(?:s|es|ed|d|ing|ting|ping|ped|ted)?$|^(?:got|gotten)$"#
    /// 永远读成方向的动词（英文；碑在 `configContentVerbsCJK`）：log / record / note（记动词上的否定不归这里）、wait（「don't wait」= 宽限 0）、
    /// see / look。⚠️ show / hide / blur / lock / count / remind 被否定时只在表里认得这个说法（「don't count」「don't remind」）时才读成方向。
    static let configContentVerbsEN = #"^(?:log|record|note|wait|see|look)(?:s|es|ed|d|ing|ged|ging)?$"#
    /// 否定的不是动作（英文）。
    static let configNonActionsEN: Set<String> = ["forget", "hesitate", "worry", "mind", "panic", "know", "care", "matter", "rush", "sure", "let"]
    /// 「不想要 / 不需要 + 名词」（英文）：后面不跟 `to` 时是方向。
    static let configWantEN: Set<String> = ["want", "need", "like", "wanna"]
    /// ⭐ 审查修补第二遍：「I don't want **you** to change the currency」「I don't need **the app** to rename Dining」—— want / need 与 to 之间夹着的
    /// 那个人 / 东西（至多两个词）。被否定的是 to 后面的动作，⛔ 只认动作动词表里的词（「I don't want it to lock immediately」是要更长的宽限 =
    /// 方向，照旧交模型）。
    static let configWantObjectsEN: Set<String> = [
        "you", "u", "it", "them", "him", "her", "anyone", "anybody", "someone", "somebody", "the", "this", "app", "system", "assistant", "claude",
    ]

    /// 指令动词（判「句里还有没有一个**没被否定**的指令」用；中英；四语用 `cConfigVetoSyntax` 的 `action`）。
    /// ⚠️ 这一张比否决那几张**宽**：立规则 / 归类的说法（都算 / 归到 / 标成 / file … under / mark … as）也算一个「没被否定的指令」——
    ///    「以后星巴克都算餐饮，之前的也不用改」里被否定的只是「改」，那句话的主指令「都算」照旧成立（⛔ 别落成一句被否决的话）。
    ///    ⚠️ 只收两个字以上的中文词（单字「动 / 改 / 加」夹在名词里太多，收了会把一句被否决的话误判成「另有指令」）。
    static let configCommandVerbsCJK = #"(?:取消|关掉|关闭|关了|关上|删掉|删除|删了|去掉|清掉|清除|清空|打开|开启|启用|设成|设为|设置|改成|改为|改到|调成|调到|调为|换成|换到|停掉|停用|暂停|重置|重设|都算|算成|算作|算在|归到|归为|都归|归入|自动归|记成|记为|标成|标为|提高|降低|涨到|加到|减到|调高|调低|导入|导出|撤销|新建|添加|创建|改名|重命名|切换|糊掉|模糊掉|隐藏|遮住|藏起来|显示出来|锁上|跳过)"#
    static let configCommandVerbsLatin = #"\b(?:turn off|turn on|switch off|switch on|shut off|disable|enable|activate|deactivate|remove|delete|cancel|clear|reset|change|set|stop|get rid of|wipe|drop|scrap|ditch|make it|raise|lower|increase|decrease|bump|file|put|mark|treat|move|count|track|rename|import|export|undo|add|create|switch|apply|update|edit|modify|adjust|blur|unblur|hide|unhide|mask|lock|unlock|remind|skip|pause)\b"#

    /// 改动词那边**本身带着否定**的方向说法的话题词（档位「不算垫付 / not reimbursable / aren't expense claims」、共享「不 AA / 不再共享」、
    /// 报税「不用报税 / not for tax」—— 改账里「改回反面那一档」的正经说法，读者 `LedgerQueryRules.kindMarkers` / `LedgerSentenceRules.markerPolarity`）。
    /// 否定词落在它们里面、或者否定（+ 情态）后面紧跟着它们 ⇒ 那是方向，⛔ 不是否决（同能力标记那一条）。
    static let editPolarityMarkers: [String] = {
        var out: [String] = []
        for entry in LedgerQueryRules.kindMarkers { out += entry.markers }
        out += LedgerSentenceRules.splitMarkers + LedgerSentenceRules.splitWordMarkers + LedgerSentenceRules.splitLatinWordMarkers
        out += LedgerSentenceRules.taxMarkers + LedgerSentenceRules.taxWordMarkers
        var seen = Set<String>()
        return out.map(normalize).filter { !$0.isEmpty && seen.insert($0).inserted }
    }()

    /// 能力标记与改账方向话题词在 `text` 里的每一处命中（读者 `configVetoes` 的两条豁免）。
    static func vetoExemptionHits(in text: String) -> [(key: String, range: Range<String.Index>)] {
        var out = AssistantCapabilityMatcher.markerOccurrences(in: text)
        for needle in editPolarityMarkers {
            var cursor = text.startIndex
            while cursor < text.endIndex, let hit = text.range(of: needle, range: cursor..<text.endIndex) {
                out.append(("<edit-polarity>", hit))
                cursor = text.index(after: hit.lowerBound)
            }
        }
        return out
    }

    /// 否决的几段（判据与碑见上），已剔除「否定词落在一条命中的能力标记 / 改账方向话题词里」的那几段。
    static func configVetoes(_ utterance: String) -> [ConfigVeto] {
        let text = normalize(utterance)
        guard !text.isEmpty else { return [] }
        let markerHits = vetoExemptionHits(in: text)
        var found: [ConfigVeto] = []
        var cursor = text.startIndex
        // ⭐ 审查修补第二遍：德语「Ich will nicht, dass du die Währung änderst」—— 被否定的动作在逗号后面的 dass 小句里 ⇒ 把以 dass 开头的小句
        //    并回上一句再判（并回的那一段在 `text` 里恰好隔着一个分隔符时才并；别的语言不动）。
        var pieces: [(clause: String, range: Range<String.Index>)] = []
        for clause in LedgerSentenceRules.clauses(in: utterance) {
            let compact = normalize(clause)
            guard !compact.isEmpty, let clauseRange = text.range(of: compact, range: cursor..<text.endIndex) else { continue }
            cursor = clauseRange.upperBound
            if let last = pieces.last, LedgerSentenceRules.spacedNormalize(clause).hasPrefix("dass "),
               text.distance(from: last.range.upperBound, to: clauseRange.lowerBound) == 1 {
                let separator = String(text[last.range.upperBound])
                pieces[pieces.count - 1] = (last.clause + separator + " " + clause, last.range.lowerBound..<clauseRange.upperBound)
                continue
            }
            pieces.append((clause, clauseRange))
        }
        for (clause, clauseRange) in pieces {
            found += cjkVetoes(in: text, clause: clauseRange, markerHits: markerHits)
            found += latinVetoes(clause, in: text, clause: clauseRange, markerHits: markerHits)
        }
        // ⛔ 不算：否定词落在一条命中的能力标记 / 改账方向话题词里（「不要预算」「不设预算」「别数」「don't count」「no difumines」
        //   「不算垫付」「not reimbursable」—— 表里的方向标记）。
        // ⛔ 也不算：被否定的是「立刻锁」本身（`negatesImmediateLock`）—— 那是宽限的方向（碑见下）。
        let lockDirection = negatesImmediateLock(utterance)
        return found.filter { veto in
            if markerHits.contains(where: { $0.range.contains(veto.negation.lowerBound) }) { return false }
            if lockDirection, veto.verbs.contains(where: { lockVerbStem(String(text[$0])) })
                || String(text[veto.negation.lowerBound...]).icuRange(of: "^" + negatedImmediateLockPatternCJK, options: .regularExpression) != nil {
                return false
            }
            return true
        }
    }

    /// ⭐ 审查修补第二遍（带模型那条链量出来的回归，同日）：**被否定的是「立刻锁」本身 ⇒ 那是宽限的方向，⛔ 不是否决**。
    /// 病例：第三稿起「宽限时间改长一点，别一离开就锁」「别一离开就锁，宽限长一点」「别一走开就锁，给我五分钟」「don't lock immediately,
    /// wait a minute」被句法否决判成 chips —— 04e0da2c 与第二稿都是 configure、模型给 300 / 60（审查 ⑤ 那一族带模型实跑答对的句子；
    /// dev `a1-p4-en-19` PASS → FAIL）。⇒ 句里有「否定 + 立刻锁 / 一离开就锁 / lock immediately / the moment I leave / nicht gleich sperren /
    /// no bloquees enseguida / não bloqueies logo / ne verrouille pas tout de suite」这个形状时，压在「锁」上的那一段否决不算（交模型读宽限多长；
    /// 宽限先验那一格整句有否定照旧不出手 —— `AssistantDeltaSchema.immediateGracePrior`）。
    /// ⚠️ 只认「否定紧贴着立刻锁的形状」：「don't lock the app」「不要锁」（没有立刻 / 一离开）照旧是否决（chips）—— 那是关 App 锁还是别的，问一句。
    static let negatedImmediateLockPatternCJK =
        #"(?:别|不要|不用|不必|没必要|不想|甭|千万别)(?:再|总是|老是)?(?:(?:一|只要)?(?:离开|走开|切出去|切走|退出|切到后台|切后台|锁屏)(?:app|应用|软件)?(?:了)?(?:就|后就|以后就|之后就)(?:要|会|得)?(?:立刻|立即|马上)?|(?:立刻|立即|马上|即刻)(?:就|就要|要)?)(?:锁|上锁|锁上|锁住|锁定)"#
    static let negatedImmediateLockPatternLatin =
        #"\b(?:don't|dont|do not|never|not|no need to|stop)\s+(?:\w+\s+){0,2}?lock(?:s|ed|ing)?\s+(?:it\s+|the app\s+|up\s+|everything\s+)?(?:immediately|instantly|right away|straight away|straightaway|at once|the moment|the second|the instant|as soon as)\b|\bne\s+(?:le\s+|la\s+|l'\s*)?verrouill\w*\s+pas\s+(?:tout de suite|immédiatement|immediatement|aussitôt|aussitot|directement|dès que|des que)\b|\b(?:nicht|nie)\s+(?:so\s+)?(?:sofort|gleich|direkt|umgehend)\s+(?:\w+\s+)?(?:sperren|gesperrt|sperrt|sperr)\b|\b(?:sperr|sperre|sperren|sperrt)\b(?:\s+[\w-]+){0,3}?\s+nicht\s+(?:sofort|gleich|direkt|umgehend)\b|\bno\s+(?:la\s+|lo\s+|me\s+)?bloque\w*\s+(?:la app\s+)?(?:enseguida|en seguida|inmediatamente|al instante|de inmediato|en cuanto|nada más|nada mas)\b|\b(?:não|nao)\s+(?:a\s+|o\s+|me\s+)?bloque\w*\s+(?:a app\s+)?(?:logo|imediatamente|na hora|de imediato|assim que)\b"#

    static func negatesImmediateLock(_ utterance: String) -> Bool {
        let folded = LedgerQueryRules.hantFolded(utterance)
        if normalize(folded).icuRange(of: negatedImmediateLockPatternCJK, options: .regularExpression) != nil { return true }
        return LedgerSentenceRules.spacedNormalize(folded)
            .icuRange(of: negatedImmediateLockPatternLatin, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// 被否定的那个动词是不是「锁」（六语词干）。
    static func lockVerbStem(_ verb: String) -> Bool {
        verb.contains("锁") || verb.icuRange(of: #"^(?:lock|verrouill|sperr|bloque|bloquei|tranc)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// 中文那一半（落在 `text` 的 `clause` 那一段上）。
    static func cjkVetoes(in text: String, clause: Range<String.Index>,
                          markerHits: [(key: String, range: Range<String.Index>)]) -> [ConfigVeto] {
        var out: [ConfigVeto] = []
        let sub = String(text[clause])
        let base = text.distance(from: text.startIndex, to: clause.lowerBound)
        func index(_ offset: Int) -> String.Index { text.index(text.startIndex, offsetBy: base + offset) }
        let chars = Array(sub)
        func hasPrefix(_ word: String, at i: Int) -> Bool {
            let w = Array(word)
            guard i + w.count <= chars.count else { return false }
            return Array(chars[i..<(i + w.count)]) == w
        }
        func firstPrefix(_ words: [String], at i: Int) -> String? { words.first { hasPrefix($0, at: i) } }
        if let regex = try? NSRegularExpression(pattern: configWhetherShapeCJK) {
            for m in regex.matches(in: sub, range: NSRange(sub.startIndex..., in: sub)) {
                guard let span = Range(m.range, in: sub), let verb = Range(m.range(at: 1), in: sub) else { continue }
                let s = sub.distance(from: sub.startIndex, to: span.lowerBound), e = sub.distance(from: sub.startIndex, to: span.upperBound)
                let vs = sub.distance(from: sub.startIndex, to: verb.lowerBound), ve = sub.distance(from: sub.startIndex, to: verb.upperBound)
                out.append(ConfigVeto(span: index(s)..<index(e), verbs: [index(vs)..<index(ve)], clause: clause,
                                      clears: configClearVerbsCJK.contains(String(sub[verb])), negation: index(s)..<index(s + 2)))
            }
        }
        guard let regex = try? NSRegularExpression(pattern: configNegationCJK) else { return out }
        for m in regex.matches(in: sub, range: NSRange(sub.startIndex..., in: sub)) {
            guard let negRange = Range(m.range, in: sub) else { continue }
            let negation = String(sub[negRange])
            let negStart = sub.distance(from: sub.startIndex, to: negRange.lowerBound)
            // 「看不清 / 删不掉 / 打不开 / 改不了」：动词 + 不 + 可能补语 ⇒ 不是祈使的否定。
            if negation == "不", negStart > 0, negStart + 1 < chars.count,
               configPotentialVerbsCJK.contains(chars[negStart - 1]), configPotentialComplementsCJK.contains(chars[negStart + 1]) { continue }
            var i = sub.distance(from: sub.startIndex, to: negRange.upperBound)
            var consumed = 0
            while consumed < 3, let filler = firstPrefix(configNegationFillersCJK, at: i) {
                // 动作词比填充词长（「去掉」⊃「去」）⇒ 那是动作，⛔ 别吞。
                if let v = firstPrefix(configActionVerbsCJK, at: i), v.count > filler.count { break }
                i += filler.count
                consumed += 1
            }
            // 「不想你改」「不要你把预算改成 3000」：想要 / 需要类否定 + 一个人 ⇒ 跳过那个人（再吃至多一个情态：「不想你再改」）。
            if configWantNegationsCJK.contains(negation), let who = firstPrefix(configWantObjectsCJK, at: i) {
                i += who.count
                if let filler = firstPrefix(configNegationFillersCJK, at: i),
                   (firstPrefix(configActionVerbsCJK, at: i)?.count ?? 0) <= filler.count { i += filler.count }
            }
            guard i < chars.count else { continue }   // 否定（+ 情态）就到小句末尾（「我不想要」「预算不要」）⇒ 没有被否定的动作
            if firstPrefix(configNegationNonActionsCJK, at: i) != nil { continue }
            let action = firstPrefix(configActionVerbsCJK, at: i)
            if let c = firstPrefix(configContentVerbsCJK, at: i), (action?.count ?? 0) <= c.count { continue }
            var verb: (start: Int, end: Int)
            if chars[i] == "把" || chars[i] == "将" {
                // 「把」字句：动词在宾语后面 —— 取小句里**最后一个**动作词。
                var last: (Int, Int)?
                var j = i + 1
                var content = false
                while j < chars.count {
                    let a = firstPrefix(configActionVerbsCJK, at: j)
                    if let c = firstPrefix(configContentVerbsCJK, at: j), (a?.count ?? 0) <= c.count {
                        content = true; last = nil; j += c.count; continue
                    }
                    if let a { last = (j, j + a.count); content = false; j += a.count; continue }
                    j += 1
                }
                if content { continue }   // 「别把金额模糊了」：被否定的是内容动词 ⇒ 方向，⛔ 不是否决
                verb = last ?? (i + 1, chars.count)
            } else if let action {
                verb = (i, i + action.count)
            } else if let de = chars[i...].prefix(4).firstIndex(of: "的"), de > i {
                continue   // 「不常用的分类删掉」「不重要的那几笔」：否定修饰的是一个名词（的字结构），⛔ 不是被否定的动作
            } else if markerHits.contains(where: { text.distance(from: text.startIndex, to: $0.range.lowerBound) == base + i }) {
                continue   // 后面紧跟能力话题 / 改账方向话题词本身（「不要预算了」「不用预算」「不 AA 了」）⇒ 那是方向
            } else if configWantNegationsCJK.contains(negation) {
                continue   // 「这一类我不要了」「不用指纹了」「还没到」：不要这个东西 / 一件事没发生，⛔ 不是被否定的动作
            } else {
                verb = (i, i + 1)
            }
            let verbWord = String(chars[verb.start..<verb.end])
            out.append(ConfigVeto(span: index(negStart)..<index(chars.count), verbs: [index(verb.start)..<index(verb.end)], clause: clause,
                                  clears: configClearVerbsCJK.contains(verbWord),
                                  negation: index(negStart)..<index(negStart + negation.count)))
        }
        return out
    }

    /// 拉丁那一半：英文 + 四语（`AssistantLexiconL10n.cConfigVetoSyntax`），跑在小句的 `spacedNormalize` 上，命中的位置折回 `text`。
    static func latinVetoes(_ clause: String, in text: String, clause clauseRange: Range<String.Index>,
                            markerHits: [(key: String, range: Range<String.Index>)]) -> [ConfigVeto] {
        let spaced = LedgerSentenceRules.spacedNormalize(clause)
        guard spaced.contains(where: { $0.isLetter && $0.isASCII || "àâäéèêëîïôöùûüÿçœáíóúñãõ".contains($0) }) else { return [] }
        let spacedChars = Array(spaced)
        // 小句里第 k 个（保留空白的）字 ⇒ `text` 里的位置（空白在 `normalize` 里被删掉）。
        var compactOffset: [Int] = []
        var n = 0
        for ch in spacedChars { compactOffset.append(n); if ch != " " { n += 1 } }
        compactOffset.append(n)
        let base = text.distance(from: text.startIndex, to: clauseRange.lowerBound)
        func textIndex(spacedOffset k: Int) -> String.Index {
            text.index(text.startIndex, offsetBy: min(base + compactOffset[min(k, compactOffset.count - 1)], text.count))
        }
        func offset(_ i: String.Index) -> Int { spaced.distance(from: spaced.startIndex, to: i) }
        func matches(_ pattern: String, _ s: String) -> Bool {
            s.icuRange(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        // 句子里的词（带位置），去掉首尾标点。
        var words: [(word: String, start: Int, end: Int)] = []
        if let wr = try? NSRegularExpression(pattern: #"[\p{L}'’\-]+"#) {
            for m in wr.matches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
                guard let r = Range(m.range, in: spaced) else { continue }
                words.append((String(spaced[r]), offset(r.lowerBound), offset(r.upperBound)))
            }
        }
        func wordIndex(atOrAfter k: Int) -> Int? { words.firstIndex { $0.start >= k } }
        func markerStarts(fromWord w: Int, within count: Int) -> Bool {
            guard w < words.count else { return false }
            let last = min(words.count - 1, w + count - 1)
            let lo = textIndex(spacedOffset: words[w].start), hi = textIndex(spacedOffset: words[last].end)
            guard lo < hi else { return false }
            return markerHits.contains { lo <= $0.range.lowerBound && $0.range.lowerBound < hi }
        }
        var out: [ConfigVeto] = []
        // ⚠️ 被否定的那一段一律管到**小句末尾**（「Ni se te ocurra cambiar el idioma」被否定的是后面的 cambiar；「Don't raise my budget lower
        //    it to 2000」不带逗号时整句落 chips —— 判多 = 多问一句）。`verb` 照旧是被否定的那个词（第二跳「压在动词上」按它判）。
        func add(negStart: Int, spanEnd _: Int, verb: (Int, Int), clears: Bool, negation: (Int, Int)) {
            let s = textIndex(spacedOffset: negStart), e = textIndex(spacedOffset: spacedChars.count)
            let vs = textIndex(spacedOffset: verb.0), ve = textIndex(spacedOffset: verb.1)
            let ns = textIndex(spacedOffset: negation.0), ne = textIndex(spacedOffset: negation.1)
            guard s < e else { return }
            out.append(ConfigVeto(span: s..<e, verbs: vs < ve ? [vs..<ve] : [s..<e], clause: clauseRange, clears: clears,
                                  negation: ns < ne ? ns..<ne : s..<e))
        }
        // —— 英文
        if let regex = try? NSRegularExpression(pattern: configNegationEN, options: [.caseInsensitive]) {
            for m in regex.matches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
                guard let r = Range(m.range, in: spaced), var w = wordIndex(atOrAfter: offset(r.upperBound)) else { continue }
                var skipped = 0
                var viaWantObject = false
                while w < words.count, skipped < 4 {
                    let word = words[w].word
                    let next = w + 1 < words.count ? words[w + 1].word : ""
                    if let phrase = configEmphaticAdverbialsEN.first(where: { p in
                        w + p.count <= words.count && (0..<p.count).allSatisfy { words[w + $0].word == p[$0] }
                    }) { w += phrase.count; continue }
                    if configFillersEN.contains(word) || (configToFillersEN.contains(word) && next == "to") { w += 1; skipped += 1; continue }
                    // 「don't want you to change」「don't need the app to rename」：want / need + 一两个词的人 / 东西 + to ⇒ 跳到 to 后面。
                    if configWantEN.contains(word) || configToFillersEN.contains(word), w + 2 < words.count,
                       let to = ((w + 2)...min(w + 3, words.count - 1)).first(where: { words[$0].word == "to" }),
                       words[(w + 1)..<to].allSatisfy({ configWantObjectsEN.contains($0.word) }) {
                        skipped += to + 1 - w; w = to + 1; viaWantObject = true; continue
                    }
                    break
                }
                guard w < words.count else { continue }
                let verbWord = words[w].word
                let next = w + 1 < words.count ? words[w + 1].word : ""
                if viaWantObject, !matches(configActionVerbsEN, verbWord) { continue }
                if configNonActionsEN.contains(verbWord) { continue }
                if configWantEN.contains(verbWord), next != "to" { continue }
                if matches(configContentVerbsEN, verbWord) { continue }
                // 后面紧跟改账方向话题词（「are not expense claims」「不再共享」「not for tax」）⇒ 那是方向。
                let verbAt = textIndex(spacedOffset: words[w].start)
                if markerHits.contains(where: { $0.key == "<edit-polarity>" && $0.range.lowerBound == verbAt }) { continue }
                let known = matches(configActionVerbsEN, verbWord)
                guard known || markerStarts(fromWord: w, within: 4) else { continue }
                var clears = matches(configClearVerbsEN, verbWord)
                if ["turn", "turns", "turned", "turning", "switch", "switches", "switched", "switching", "shut", "shuts", "shutting"].contains(verbWord),
                   words[(w + 1)..<min(words.count, w + 4)].contains(where: { $0.word == "off" }) { clears = true }
                add(negStart: offset(r.lowerBound), spanEnd: words[w].end, verb: (words[w].start, words[w].end), clears: clears,
                    negation: (offset(r.lowerBound), offset(r.upperBound)))
            }
        }
        // —— 四语
        for syntax in AssistantLexiconL10n.cConfigVetoSyntax {
            guard let regex = try? NSRegularExpression(pattern: syntax.negation, options: [.caseInsensitive]) else { continue }
            for m in regex.matches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
                guard let r = Range(m.range, in: spaced) else { continue }
                switch syntax.shape {
                case .clause:
                    // 德语：同一小句里有 nicht / nie，动词在否定前后都行 —— 找小句里的动作动词；没有动作动词时一条能力标记也算。
                    func anywhere(_ alternation: String) -> Bool { matches(#"\b(?:"# + alternation + #")\b"#, spaced) }
                    if anywhere(syntax.nonAction) { continue }
                    // 「900 und nicht 850」：nicht 后面紧跟一个数 = 纠正一个值（对比），⛔ 不是被否定的动作。
                    if String(spaced[r.upperBound...]).icuRange(of: #"^\s*[€£$]?\s*\d"#, options: .regularExpression) != nil { continue }
                    let actions = words.filter { matches("^(?:" + syntax.action + ")$", $0.word) }
                    if actions.isEmpty {
                        if anywhere(syntax.content) || anywhere(syntax.want) { continue }
                        guard !markerHits.filter({ clauseRange.contains($0.range.lowerBound) }).isEmpty else { continue }
                        add(negStart: 0, spanEnd: spacedChars.count, verb: (offset(r.lowerBound), offset(r.upperBound)), clears: false,
                            negation: (offset(r.lowerBound), offset(r.upperBound)))
                    } else {
                        let v = actions[0]
                        add(negStart: 0, spanEnd: spacedChars.count, verb: (v.start, v.end), clears: anywhere(syntax.clear),
                            negation: (offset(r.lowerBound), offset(r.upperBound)))
                    }
                case .circumfix, .preVerbal:
                    var verbRange: Range<String.Index>?
                    for g in 1..<m.numberOfRanges { if let vr = Range(m.range(at: g), in: spaced) { verbRange = vr; break } }
                    guard let vr = verbRange else { continue }
                    let verbWord = String(spaced[vr])
                    if matches("^(?:" + syntax.nonAction + ")$", verbWord) { continue }
                    if matches("^(?:" + syntax.content + ")$", verbWord) { continue }
                    if matches("^(?:" + syntax.want + ")$", verbWord) {
                        // 「想要 / 需要」后面跟名词 ⇒ 方向；跟不定式 ⇒ 被否定的是那个不定式（第 1 组）；
                        // 跟「que + 人 + 动词」（审查修补第二遍：「je ne veux pas que tu changes」「no quiero que cambies」）⇒ 被否定的是那个动词，
                        // ⛔ 只认动作表里的词（`wantThat`）。
                        let rest = NSRange(vr.upperBound..<spaced.endIndex, in: spaced)
                        func firstGroup(_ pattern: String) -> Range<String.Index>? {
                            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines]),
                                  let im = regex.firstMatch(in: spaced, options: [.anchored], range: rest),
                                  im.numberOfRanges > 1 else { return nil }
                            return Range(im.range(at: 1), in: spaced)
                        }
                        var inf = firstGroup(syntax.infinitive)
                        if inf == nil, let that = firstGroup(syntax.wantThat),
                           matches("^(?:" + syntax.action + ")$", String(spaced[that])) { inf = that }
                        guard let inf else { continue }
                        let infWord = String(spaced[inf])
                        if matches("^(?:" + syntax.content + ")$", infWord) { continue }
                        add(negStart: offset(r.lowerBound), spanEnd: offset(inf.upperBound), verb: (offset(inf.lowerBound), offset(inf.upperBound)),
                            clears: matches("^(?:" + syntax.clear + ")$", infWord), negation: (offset(r.lowerBound), offset(vr.lowerBound)))
                        continue
                    }
                    let negationWord = String(spaced[r]).split(separator: " ").first.map(String.init) ?? ""
                    if syntax.shape == .preVerbal, syntax.ambiguousNegations.contains(negationWord),
                       !matches("^(?:" + syntax.action + ")$", verbWord), !matches(syntax.verbShape, verbWord) { continue }
                    let known = matches("^(?:" + syntax.action + ")$", verbWord)
                    if syntax.shape == .preVerbal, !known {
                        // 表外的词：同一小句里要压着一条能力标记或一个动作动词（「nunca toques el presupuesto」）。
                        let after = textIndex(spacedOffset: offset(vr.lowerBound))
                        guard markerHits.contains(where: { clauseRange.contains($0.range.lowerBound) && $0.range.lowerBound >= after })
                                || words.contains(where: { $0.start > offset(vr.upperBound) && matches("^(?:" + syntax.action + ")$", $0.word) })
                        else { continue }
                    }
                    let spanEnd = syntax.shape == .circumfix ? offset(r.upperBound) : offset(vr.upperBound)
                    // 否定词那一截：动词前的否定（es / pt）或「ne / n'」（fr，后半截 pas 不算 —— 豁免只看否定落没落在一条标记里）。
                    let negationEnd = min(offset(vr.lowerBound), offset(r.lowerBound) + (negationWord.isEmpty ? 1 : negationWord.count))
                    add(negStart: offset(r.lowerBound), spanEnd: max(spanEnd, offset(vr.upperBound)), verb: (offset(vr.lowerBound), offset(vr.upperBound)),
                        clears: matches("^(?:" + syntax.clear + ")$", verbWord), negation: (offset(r.lowerBound), max(negationEnd, offset(r.lowerBound) + 1)))
                }
            }
        }
        return out
    }

    /// 否决的几段（整段区间；第一跳与模板族那一路读它）。
    static func configVetoRanges(_ utterance: String) -> [Range<String.Index>] {
        configVetoes(utterance).map(\.span)
    }

    /// ⭐ 第 8 轮修补（审查第七轮 major A）：一片话里出现了**哪几门语言的功能词** —— 四语 action 词干的门控（`configHasAffirmativeCommand`）与
    ///    德语「大写 = 专名」那条的门控（`pieceNamesProperNoun`）读它。英文半边在这里，四语半边 `AssistantLexiconL10n.cClauseLanguageMarkers`。
    ///    收的只是**封闭类**（冠词 / 代词 / 介词 / 连词 / 系动词 / 缩合形态）；英文半边⛔ 收与 fr / de / es / pt 同形的词
    ///    （a / an / in / on / me / no / do / so / as / am / im / was / will / also / her / or / to / um —— 那些词出现在一句四语话里不说明它是英文）。
    static let clauseLanguageMarkersEN: Set<String> = [
        "the", "my", "your", "our", "their", "his", "its", "it", "it's", "i", "i'm", "i've", "i'll", "i'd", "you", "you're", "you've",
        "we", "we're", "they", "they're", "he", "she", "him", "them", "is", "isn't", "are", "aren't", "wasn't", "were", "weren't",
        "be", "been", "being", "have", "has", "had", "don't", "dont", "doesn't", "didn't", "won't", "can't", "cannot", "would", "should",
        "could", "can", "not", "of", "with", "for", "from", "at", "by", "about", "and", "but", "if", "than", "because", "that", "that's",
        "this", "these", "those", "what", "which", "who", "how", "why", "when", "there", "just", "really", "very", "too", "only",
        "any", "some", "please",
    ]
    /// 四语那一半按语言摊开（整词；法语的省音 l' / d' / j' … 按词首认）。
    private static let clauseLanguageMarkerSets: [(lang: AssistantLexiconLanguage, words: Set<String>, elided: [String])] =
        AssistantLexiconLanguage.allCases.map { lang in
            let words = AssistantLexiconL10n.cClauseLanguageMarkers.words(lang)
            return (lang, Set(words.filter { !$0.hasSuffix("'") }), words.filter { $0.hasSuffix("'") })
        }

    /// 一片话的语言证据：出现了功能词的那几门语言（"en" / "fr" / "de" / "es" / "pt"）；一个都没有 ⇒ 空集（说不出是哪门语言）。
    /// ⚠️ 共用的功能词（de / que / la / le / en / se / te / tu / o / das / da / es / nos …）同时算几门语言 —— 「说不出来」时一律宽，⛔ 不去猜。
    static func clauseLanguageEvidence(_ piece: String) -> Set<String> {
        let words = LedgerSentenceRules.spacedNormalize(piece)
            .split(whereSeparator: { !($0.isLetter || $0 == "'" || $0 == "-") }).map(String.init)
        var out = Set<String>()
        for word in words {
            if clauseLanguageMarkersEN.contains(word) { out.insert("en") }
            for entry in clauseLanguageMarkerSets where !out.contains(entry.lang.rawValue) {
                if entry.words.contains(word) || entry.elided.contains(where: { word.count > $0.count && word.hasPrefix($0) }) {
                    out.insert(entry.lang.rawValue)
                }
            }
        }
        return out
    }

    /// 四语 action 词干在这一片里算不算数：这一片带着那门语言的功能词，或者一门语言的功能词都没有（说不出 ⇒ 照旧，同改前）。
    static func foreignStemsAdmitted(_ lang: AssistantLexiconLanguage, evidence: Set<String>) -> Bool {
        evidence.isEmpty || evidence.contains(lang.rawValue)
    }

    /// 句里还有没有一个**没被否定**的指令动词（中英 + 四语），⛔ 与否决那几段重叠的不算。
    /// ⭐ 第 8 轮修补（审查第七轮 major A：四语 `action` 的开放词干 `\w*` 不分语言地跑在每一句上 —— important / tired / quite / subscriptions /
    ///    definitely / pushed / a couple of 命中 fr-es-pt import\w* / pt tir\w* / es quit\w* / es sub\w* / pt defin\w* / pt pus\w* / fr coup\w*，
    ///    「Don't clear my budget, it's important.」的后半句被当成另一条指令、否决失效；「Turn off the budget. Just kidding, I'm quite happy with it.」
    ///    的 quite 被当成改口、撤回失效）：**四语的词干只在同一门语言的小句里算**（`clauseLanguageEvidence` / `foreignStemsAdmitted`，按小句判）。
    ///    英文动词表与中文动词表照旧跑整句（它们没有开放词干）。⚠️ 同一门语言里的同形词（法语的 important、西语的 importe / fijo / limpieza）
    ///    门控挡不住 —— 那一族由「另有一条指令要落到东西上」接（`configHasAnchoredAffirmativeCommand` / `retractionPieceCarriesNewCommand`）。
    /// ⭐⭐ 第 9 轮修补（最终审查第八轮 blocker：门控只在「认出一条指令 ⇒ 取消否决 / 撤回」的读者上是安全的方向）：`gatingForeignStems: false` = 第 7 轮的口径
    ///    （四语词干跑整句、⛔ 看语言证据），只给「认出被撤回的那条指令」那一步用（`isRetractableCommandPiece`，两种读法见 `retractionVetoesWholeSentence`）——
    ///    那一步认漏 = 撤回判定根本不启动、被撤回的那条照样执行（「Push all my Uber trips into Transport. Just kidding.」「Ändere alle Marks and Spencer
    ///    Ausgaben in Lebensmittel. Kleiner Scherz.」：指令片里的 push 只被四语词干接住、德语句里带着店名的英文功能词 and，第 8 轮第一跳放行，带模型出卡）。
    ///    其余读者（「另有一条指令」「改口」「片里有内容」「否定片只含否定」）认出一条指令都是**取消**否决 / 撤回，照旧门控（判少 = 多问一句）。
    static func configHasAffirmativeCommand(_ utterance: String, excluding vetoes: [Range<String.Index>],
                                            gatingForeignStems: Bool = true) -> Bool {
        let text = normalize(utterance)
        if let regex = try? NSRegularExpression(pattern: configCommandVerbsCJK) {
            for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let r = Range(m.range, in: text) else { continue }
                if !vetoes.contains(where: { $0.overlaps(r) }) { return true }
            }
        }
        // 回到 `text` 上看它是不是落在某一段否决里（拉丁动词在否决那一段之内 ⇒ 它就是被否定的那一个）。
        func outsideVetoes(_ hitText: Substring) -> Bool {
            let needle = normalize(String(hitText))
            guard !needle.isEmpty else { return false }
            var cursor = text.startIndex
            var allInside = true
            var seen = false
            while let hit = text.range(of: needle, range: cursor..<text.endIndex) {
                seen = true
                if !vetoes.contains(where: { $0.overlaps(hit) }) { allInside = false }
                cursor = hit.upperBound
            }
            return seen && !allInside
        }
        func hits(_ pattern: String, in spaced: String, englishVerbsOnly: Bool = false) -> Bool {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
            for m in regex.matches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
                guard let r = Range(m.range, in: spaced) else { continue }
                if englishVerbsOnly, !icuHit(configActionVerbsEN, String(spaced[r])) { continue }
                if outsideVetoes(spaced[r]) { return true }
            }
            return false
        }
        if hits(configCommandVerbsLatin, in: LedgerSentenceRules.spacedNormalize(utterance)) { return true }
        guard gatingForeignStems else {
            // ⭐ 第 9 轮修补：不门控 = 第 7 轮原样（四语词干跑整句，碑见上）。
            let spaced = LedgerSentenceRules.spacedNormalize(utterance)
            return AssistantLexiconL10n.cConfigVetoSyntax.contains { hits(#"\b(?:"# + $0.action + #")\b"#, in: spaced) }
        }
        for clause in LedgerSentenceRules.clauses(in: utterance) {
            let evidence = clauseLanguageEvidence(clause)
            let spaced = LedgerSentenceRules.spacedNormalize(clause)
            for syntax in AssistantLexiconL10n.cConfigVetoSyntax {
                // 不是这门语言的小句：词干命中的那个词本身是一个英文动作动词（reduce / alter / convert / transfer —— 英文动词表没收、
                // 四语词干碰巧接住的那几个）才算，⛔ 同形词（important / tired / quite / lights …）不算。
                let admitted = foreignStemsAdmitted(syntax.lang, evidence: evidence)
                if hits(#"\b(?:"# + syntax.action + #")\b"#, in: spaced, englishVerbsOnly: !admitted) { return true }
            }
        }
        return false
    }

    /// ⭐ 第 8 轮修补（审查第七轮 major A）：「另有一条没被否定的指令」还要**落到东西上** —— 同一门语言里的同形词（「Ne mets pas mon budget à 3000,
    ///    c'est important」的 important = fr import\w*）门控挡不住，只认动词就会把一句评论当成第二条指令、否决失效。
    ///    口径：每个小句里**没被否决的那一截**（否决从否定词起管到小句末尾 ⇒ 是小句的前缀；德语那一格整句都在否决里）里有一个没被否定的指令，
    ///    而且这一截落到了东西上（`commandPieceIsAnchored`：一条能力 / 一个话题 / 一个值 / 库里的名字；改账那一路（`editRoute`）再加账本里的范围）。
    ///    真有第二条指令（「Don't turn off the budget, set it to 3000」「别关预算，改成 3000」「Ne supprime pas le budget, mets-le à 3000」，
    ///    改账的「Don't delete my Tesco entries, delete the Lidl ones」）照旧不算整句被否决。
    /// ⚠️ 失败方向：判多 = 一条没点到能力 / 话题 / 值的真指令（「Don't delete the budget, lower the limit」）落 chips（多问一句）；⛔ 不会凭它写任何东西。
    static func configHasAnchoredAffirmativeCommand(_ utterance: String, excluding vetoes: [Range<String.Index>],
                                                    names: [String] = [], editRoute: Bool = false) -> Bool {
        guard configHasAffirmativeCommand(utterance, excluding: vetoes) else { return false }
        let text = normalize(utterance)
        var cursor = text.startIndex
        for clause in LedgerSentenceRules.clauses(in: utterance) {
            let compact = normalize(clause)
            guard !compact.isEmpty, let range = text.range(of: compact, range: cursor..<text.endIndex) else { continue }
            cursor = range.upperBound
            let cut = vetoes.compactMap { veto -> String.Index? in
                if range.contains(veto.lowerBound) { return veto.lowerBound }
                if veto.lowerBound <= range.lowerBound, veto.upperBound > range.lowerBound { return range.lowerBound }
                return nil
            }.min()
            let freeCount = cut.map { text.distance(from: range.lowerBound, to: $0) } ?? compact.count
            guard freeCount > 0 else { continue }
            let free = rawPrefix(of: clause, normalizedCount: freeCount)
            if configHasAffirmativeCommand(free, excluding: []), commandIsAnchored(free, context: utterance, names: names, editRoute: editRoute) {
                return true
            }
        }
        return false
    }

    /// 这一截里的指令落没落到东西上：自己带着（`commandPieceIsAnchored`），或者它的宾语**指回去**（`commandRefersBack`：代词宾语 /
    /// 中文省掉宾语）而上下文（整句 / 指令那几片）带着 ——「Je n'ai plus besoin du budget, désactive-le」「上周星巴克那几笔不用改分类，直接删掉」
    /// 「Lock immediately — actually, set it to five minutes」的第二条指令落在前面点过的那个东西上。
    static func commandIsAnchored(_ free: String, context: String, names: [String] = [], editRoute: Bool = false) -> Bool {
        if commandPieceIsAnchored(free, names: names, commandText: context, editRoute: editRoute) { return true }
        return commandRefersBack(free) && commandPieceIsAnchored(context, names: names, commandText: context, editRoute: editRoute)
    }

    /// 宾语指回前文的代词：英文 it / them / this / that、德语 ihn（隔空格）；法 / 葡的连字符后置代词（désactive-le / mets-la / apaga-o / tira-as），⛔ 不收 se / me / te。
    /// ⚠️ 法西葡的 le / la / lo / o / a 只认**连字符**那一种：隔空格的 a / la / o 是冠词或介词（「add a category for pets」「es importante a fin de mes」
    ///    「c'est important la semaine prochaine」）—— 本轮子片段量具量出来的，收了就把同形词那一族放回去。
    static let commandObjectPronounPattern = #"^(?:\s+(?:it|them|this|that|ihn)|-(?:le|la|les|lui|lo|los|las|o|os|a|as|no|na|nos|nas))(?![\p{L}'])"#

    /// ⭐ 第 8 轮修补（审查第七轮 major A 的反向护栏）：一条指令的宾语**指回去** —— 指令动词后面紧跟一个代词宾语（「désactive-le」「lower it」「set it to
    ///    five minutes」「lösch es」），或者中文省掉宾语（这一截只剩指令动词与虚字、至多两个别的汉字：「直接删掉」「都删了吧」）。
    ///    ⚠️ 同形词那一族一个都不沾：「c'est important」「es importante」「é importante」的 important(e) 后面不是代词宾语；四语开放词干的同形词只在拉丁那半。
    static func commandRefersBack(_ free: String) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(free)
        let evidence = clauseLanguageEvidence(free)
        var patterns: [(pattern: String, englishVerbsOnly: Bool)] = [(configCommandVerbsLatin, false)]
        for syntax in AssistantLexiconL10n.cConfigVetoSyntax {
            patterns.append((#"\b(?:"# + syntax.action + #")\b"#, !foreignStemsAdmitted(syntax.lang, evidence: evidence)))
        }
        for (pattern, englishVerbsOnly) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for m in regex.matches(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
                guard let r = Range(m.range, in: spaced) else { continue }
                if englishVerbsOnly, !icuHit(configActionVerbsEN, String(spaced[r])) { continue }
                if icuHit(commandObjectPronounPattern, String(spaced[r.upperBound...])) { return true }
            }
        }
        // 中文：只剩指令动词与虚字（`negationPieceFunctionCharsCJK`），别的汉字至多两个、没有拉丁字母。
        let compact = normalize(free)
        guard !compact.contains(where: { $0.isLetter && $0.isASCII }),
              let regex = try? NSRegularExpression(pattern: configCommandVerbsCJK),
              regex.firstMatch(in: compact, range: NSRange(compact.startIndex..., in: compact)) != nil else { return false }
        let stripped = regex.stringByReplacingMatches(in: compact, range: NSRange(compact.startIndex..., in: compact), withTemplate: "")
        let residue = stripped.filter { ch in
            ch.unicodeScalars.contains(where: { $0.properties.isIdeographic }) && !negationPieceFunctionCharsCJK.contains(ch)
        }
        return residue.count <= 2
    }

    /// 原话里**归一化之后**前 `normalizedCount` 个字对应的那一截（`normalize` 只删空白、逐字折小写 ⇒ 数非空白字就行）。
    static func rawPrefix(of raw: String, normalizedCount: Int) -> String {
        var seen = 0
        var out = ""
        for ch in raw {
            if seen >= normalizedCount { break }
            out.append(ch)
            if !ch.isWhitespace { seen += 1 }
        }
        return out
    }

    /// ⭐ 第 8 轮修补（审查第七轮 major A）：一条没被否定的指令**落到了东西上** —— 点着一条能力（`boundedCapabilityKeys`）、一个话题（拉丁词的
    ///    词尾也要过边界：`mentionedTopics(strictLatinEnds:)`，「important」⛔ 算 import 那个话题）、带一个值（金额，⛔ 日期钟点：`retractionPieceHasValue`），
    ///    点到库里的名字（`mentionsRuntimeName`，第一跳传）、英文的「the X ones」（只会是账本里的那几笔；英文小句里没有四语同形词）；**改账那一路**
    ///    （`editRoute`：第一跳落在改动词上）另认改账的范围（时段词 / 账本行的指代 / 句中的专名 —— 口径同 `retractionPieceHasContent` 那几条，改账的
    ///    「话题」就是账本里的东西）。配置那一路⛔ 认这几条：「Ne supprime pas le budget, c'est important la semaine prochaine」的时段词、
    ///    「…, c'est important pour Paul」的专名都不是一条设置。「it's important」「I'm quite happy with it」「c'est important」「I pushed the wrong thing」
    ///    一样都不沾 ⇒ ⛔ 算第二条指令 / 改口。
    static func commandPieceIsAnchored(_ piece: String, names: [String] = [], commandText: String = "", editRoute: Bool = false) -> Bool {
        if !boundedCapabilityKeys(piece).isEmpty || !mentionedTopics(piece, strictLatinEnds: true).isEmpty { return true }
        if retractionPieceHasValue(piece) || mentionsRuntimeName(piece, names: names) { return true }
        if icuHit(#"\b(?:all\s+)?(?:the|my|those|these)\s+\S+\s+ones\b|\ball\s+\S+\s+ones\b"#, LedgerSentenceRules.spacedNormalize(piece)) { return true }
        guard editRoute else { return false }
        if LedgerQueryRules.mentionsPeriodWord(piece) || mentionsAny(ledgerUnitWords, in: piece) { return true }
        return pieceNamesProperNoun(piece, commandText: commandText)
    }

    // MARK: ⑧ 第 9 轮收敛：封闭信号优先

    /// 配置或改账句出现否定、禁止、撤回、玩笑、反悔或问号信号就整句询问。
    /// 信号表同时读取六语，不判断语言、不猜动词词干，也不寻找第二条肯定指令。
    /// 带信号的双指令句会多问一句，这是主会话接受的安全代价。
    /// 零信号句继续走原来的保守守卫；读者 `B097Round9DoubtSignalTests`。
    enum DoubtSignal: String, Sendable { case negation, prohibition, retraction, joke, regret, question }

    /// 反悔的封闭说法；不按位置或是否另有内容作豁免。
    static let regretMarkerPatterns: [String] = [
        #"\b(?:my bad|my mistake|my fault|wrong button|wrong key)\b"#,
        #"\b(?:mon erreur|ma faute|mauvais bouton|mauvaise touche)\b"#,
        #"\b(?:mein fehler|meine schuld|falsche taste|falscher knopf|ein versehen)\b"#,
        #"\b(?:mi error|culpa m[ií]a|bot[oó]n equivocado|tecla equivocada)\b"#,
        #"\b(?:meu erro|culpa minha|bot[ãa]o errado|tecla errada)\b"#,
    ]
    static let regretMarkerPatternCJK = #"我的错|说错了|口误|按错了|点错了"#

    /// 与历史撤回表相同的短语，开放后缀改成明列的词形。此表只读信号，不读取指令。
    static let closedRetractionSignalPatterns: [String] = [
        #"\b(?:just\s+|only\s+)?(?:kidding|joking|jesting)\b|\bj/?k\b|\bpsych\b|\bjoke\b|\btake\s+(?:it|that|this|those words|everything)\s+back\b|\b(?:scrap|scratch|cancel|ignore|disregard|strike)\s+(?:that|this|all that|what i (?:just\s+)?said)\b|\bsaid\s+no\s*(?:one|body)\s+ever\b|\bapril[\s-]+fool(?:s|'s|s')?(?![\p{L}])(?:\s+day\b)?|\bnvm\b|\b(?:just\s+)?(?:messing|mucking)\s+(?:with\s+you|about|around)\b|\bpulling\s+your\s+leg\b|\bwinding\s+you\s+up\b|\bhaving\s+you\s+on\b"#,
        #"\b(?:je\s+)?(?:rigol(?:e|es|ez|ons|ent|ais|ait|aient|ant|é|ée|és|ées|er)|plaisant(?:e|es|ez|ons|ent|ais|ait|aient|ant|é|ée|és|ées|er)|blagu(?:e|es|ez|ons|ent|ais|ait|aient|ant|é|ée|és|ées|er)|déconn(?:e|es|ez|ons|ent|ais|ait|aient|ant|é|ée|és|ées|er)|deconn(?:e|es|ez|ons|ent|ais|ait|aient|ant|e|ee|es|ees|er))\b|\bc'(?:est|était|etait)\s+(?:une\s+)?blague\b|\bpour\s+rire\b|\bje\s+(?:retire|reprends)\s+(?:ce\s+que\s+j'ai\s+dit|mes\s+paroles|tout\s+ça|tout\s+ca)\b|\bpoisson\s+d'avril\b|\bje\s+(?:te|vous)\s+(?:fais\s+marcher|taquine|charrie|fais\s+une\s+blague)\b|\b(?:je\s+)?(?:te|vous)\s+(?:mets|mettais)\s+en\s+bo[iî]te\b|\bannul(?:e|ez)\s+ce\s+que\s+(?:je\s+viens\s+de\s+(?:dire|demander)|j'ai\s+(?:dit|demandé|demande))\b"#,
        #"\b(?:ich\s+)?(?:mach(?:e|st|t|te)?|reiß(?:e|t)?|reiss(?:e|t)?|treib(?:e|t)?)\s+(?:(?:doch|nur|bloß|bloss|ja|halt|eben|mal|grad|gerade)\s+)*(?:witze|scherze|spaß|spass|späße|spaesse|quatsch)\b|\b(?:witz(?:e|en|chen|le|eln|elt)?|gewitzelt|scherz(?:e|en|t|te|ten|chen)?|gescherzt|spaß|spass|quatsch)\b|\bnehm(?:e|en|t|st)\s+(?:das|es|alles)\s+(?:wieder\s+)?(?:zurück|zurueck)\b|\bapril,?\s+april\b|\baprilscherz\b|\bstreich(?:e|t)?\s+(?:das|es|alles)(?:\s+(?:wieder|lieber|bitte))?\b|\bvergiss\s*,?\s*was\s+ich\s+(?:gerade\s+|eben\s+|vorhin\s+)?gesagt\s+(?:habe|hab)\b|\b(?:ich\s+)?nehm(?:e|t)?\s+(?:dich|euch|sie)\s+(?:(?:doch|nur|bloß|bloss|ja|halt|eben|mal|grad|gerade)\s+)*(?:auf\s+den\s+arm|hoch)\b|\bauf\s+den\s+arm\s+(?:genommen|nehmen)\b|\bhoch(?:genommen|nehmen|zunehmen)\b|\b(?:ich\s+)?ver(?:ä|ae|a)pp(?:le|el|ele|elst|elt|eln|elte|elten)\b"#,
        #"\b(?:broma|bromas|bromeo|bromeando|bromita|coña|cona|cachondeo|vacilando|mentira|inocentada)\b|\bretiro\s+lo\s+(?:dicho|que\s+dije)\b|\binocente\b|\bte\s+(?:estoy\s+)?tom(?:o|ando)\s+el\s+pelo\b"#,
        #"\b(?:brinc(?:o|a|as|am|amos|ando|adeira|adeiras|ar|ou|ava|avas|avam)|goz(?:o|a|as|am|amos|ando|ar|ou|ava|avas|avam)|piada|mentira)\b|\bretiro\s+o\s+que\s+(?:eu\s+)?disse\b|\bdia\s+das\s+mentiras\b"#,
    ]

    /// 别的排除只作用于“特别/分别/类别”里的别；其余否定不按前字、动作或方向豁免。
    static let closedNegationSignalCJK = #"(?<![特区分告离派识类级个差性辨鉴])别|可千万别|千万别|千万不要|千万不能|可别|不要|不用|不必|无需|用不着|不准|不许|不能|不可以|不想|不需要|没必要|甭|莫|勿|没|不"#

    /// 六语否定词直接同时读取；不按动作、方向、数值对比或语种豁免。
    static func hasClosedNegationSignal(_ utterance: String) -> Bool {
        if icuHit(closedNegationSignalCJK, normalize(utterance), caseInsensitive: false) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return ([configNegationEN, AssistantCapabilityMatcher.negationLatinEN] + AssistantLexiconL10n.cNegationWords.map(\.pattern))
            .contains { icuHit($0, spaced) }
    }

    /// 禁止信号只看短语本身，不要求相邻的动作，也不判断后面是否另有指令。
    static let closedProhibitionSignalCJK = #"禁止|严禁|避免|防止|拒绝|反对|休想|想都别想|你敢|等我说了再|我说了才算|除非我(?:说|同意|开口|点头)"#
    static let closedProhibitionSignalPatterns: [String] = [
        #"\b(?:avoid|refrain from|hands off|under no circumstances|forbid|forbids|forbidden|forbidding|no-go|lay off|keep your hands off|stay away from|off the table|out of the question|over my dead body|not a chance|not on your life)\b|\b(?:terrible|bad|awful|stupid|horrible|dumb|silly)\s+idea\b"#,
        #"\b(?:pas question|hors de question|interdit|interdite|interdits|interdites|évite|evite|évitez|evitez|jamais de la vie|sauf si je te le dis)\b|\b(?:mauvaise|très mauvaise|tres mauvaise|sale)\s+idée\b"#,
        #"\b(?:auf keinen fall|keinesfalls|kommt nicht in frage|verboten|finger weg|wehe|unter keinen umständen|unter keinen umstaenden|nie im leben|tabu)\b|\b(?:schlechte|blöde|bloede|dumme|miese)\s+idee\b"#,
        #"\b(?:mala idea|p[ée]sima idea|ni hablar|de ninguna manera|ni se te ocurra|prohibido|nada de|evita|evite|impensable)\b"#,
        #"\b(?:m[áa] ideia|p[ée]ssima ideia|nem pensar|de jeito nenhum|proibido|nada de|evita|evite|fora de quest[ãa]o)\b"#,
    ]

    static func hasClosedProhibitionSignal(_ utterance: String) -> Bool {
        if icuHit(closedProhibitionSignalCJK, normalize(utterance), caseInsensitive: false)
            || prohibitionIdiomPatternsCJK.contains(where: { icuHit($0, normalize(utterance), caseInsensitive: false) }) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        // 旧英文闭式习语（refuse/object to、only if I say so、mustn't 等）同样直接扫全句。
        // 唯一开放 forbid 词干由上方明列词形替代；不把动作识别当作通行证。
        let closedIdioms = prohibitionIdiomPatternsEN.filter { !$0.contains("\\w*") }
        return (closedProhibitionSignalPatterns + closedIdioms).contains { icuHit($0, spaced) }
    }

    /// 历史闭表的 ^/$ 只描述一片独立短语；收敛入口把这些外层位置约束移除，
    /// 同时保留词边界，防止把单词中的子串当成信号。仅接收下方列明的闭表。
    static func containsClosedSignal(_ patterns: [String], in text: String, latin: Bool) -> Bool {
        patterns.contains { pattern in
            var phrase = pattern.replacingOccurrences(of: "$|", with: "|")
                .replacingOccurrences(of: "|^", with: "|")
            if phrase.hasPrefix("^") { phrase.removeFirst() }
            if phrase.hasSuffix("$") { phrase.removeLast() }
            if latin { phrase = #"(?<![\p{L}\p{N}_])(?:"# + phrase + #")(?![\p{L}\p{N}_])"# }
            return icuHit(phrase, text, caseInsensitive: latin)
        }
    }

    static func declaredExpenseTotal(_ text: String) -> Bool {
        let totals = ["一共", "总共", "合计", "in total", "au total", "insgesamt", "en total", "no total", "ao todo"]
        let asks = ["多少", "几笔", "查", "查看", "看看", "how much", "how many", "show", "tell me", "combien", "montre", "wie viel", "zeig", "cuánto", "cuanto", "muéstrame", "muestrame", "quanto", "mostra"]
        return totals.contains { LedgerSentenceRules.occursAsWord($0, in: text) }
            && !asks.contains { LedgerSentenceRules.occursAsWord($0, in: text) }
            && !hasPolarQuestionShape(text) && !text.contains("?") && !text.contains("？")
            && LedgerSentenceRules.amountCandidates(in: text).count == 1 && hasSpendingActivityShape(text)
    }

    static func amountAmendmentInPeriod(_ text: String) -> Bool {
        // 账期起始日的明确设置目标不是旧流水金额；与日期路由共用同一目标证明。
        if LedgerSentenceRules.monthPeriodOwnsDateTarget(text) || LedgerSentenceRules.monthPeriodChangeIsExpensePurpose(text) { return false }
        guard !LedgerSentenceRules.quotesUnitPrice(text) else { return false }
        let changes = ["改成", "改为", "调成", "金额改", "change", "correct", "fix", "corrige", "ändern", "aendern", "cambia", "corrige", "altera"]
        func amends(_ s: String) -> Bool {
            let (_, said, _) = LedgerSentenceRules.dayPrior(s)
            guard said || LedgerQueryRules.mentionsPeriodWord(s) || LedgerQueryRules.mentionsUnsupportedPeriod(s) else { return false }
            let amounts = LedgerSentenceRules.amountCandidates(in: s)
            guard !amounts.isEmpty else { return false }
            // ⭐ AW4 ㉘（2026-11-01，golden 预跑 P8 `e-amount-between` 的回退）：这一小句里**每一个**金额都是金额区间 / 门槛的端点
            //   （判据整条转调 `LedgerQueryRules.amountBounds`：「20 到 50 之间」「100 以上」「超过 100」「between 20 and 50」「over 100」…）
            //   ⇒ 金额在这里是**筛选条件**、改成的新值不是一个数 ⇒ ⛔ 不是改金额 ——「这个月 20 到 50 之间的都改成餐饮」是一次带金额区间的
            //   批量改分类（r8 是 PASS；这道规则把它拒成 `fieldEdit`）。区间之外还多出一个数的照旧算改金额
            //   （「把上个月超过 100 的都改成 50」「上个月 50 以上的都改成 50」）。
            //   ⚠️ 两种收窄都编出来量过：「改动词后面必须跟着一个数」那一版放不过英 / 法的同族（「change everything between 20 and 50
            //   this month to Dining」里两个数都在 change 后面），还会把「上个月那几笔 50 块的都改成餐饮」（金额是普通筛选、不是区间）
            //   一起放过去 ⇒ 取这一版。西 / 葡的「entre 20 y / e 50」`amountBounds` 读不出，照旧落 `fieldEdit`（区间读法的既有缺口）。
            let bounds = LedgerQueryRules.amountBounds(s)
            let endpoints = (bounds.above == nil ? 0 : 1) + (bounds.below == nil ? 0 : 1)
            if endpoints > 0, amounts.count <= endpoints { return false }
            return changes.contains { LedgerSentenceRules.occursAsWord($0, in: s) }
        }
        // v30（2026-10-31）：时段、金额、改动词落在同一小句里才算；分在几句时，另一句不许是一句查询 ——
        //   「改成 35，然后这个月花了多少」的「这个月」属于查询那一句（草稿卡上它原是 `fresh`，`AiAuditThreadAmendShortcutTests`），
        //   ⛔ 不是改旧账的时段。「上个月那几笔，都改成 50」这种分句但无查询的照旧算。
        let pieces = LedgerSentenceRules.clauses(in: text)
        if pieces.contains(where: amends) { return true }
        return amends(text) && !pieces.contains(where: { hasQuestionShape($0) })
    }

    static func refundFactUsesLogBoundary(_ text: String) -> Bool {
        guard LedgerSentenceRules.incomingRefundShape(text) else { return false }
        let loanWords = ["借", "欠", "loan", "lent", "lend", "owe", "owed", "prêt", "prete", "emprunt", "darlehen", "geliehen", "préstamo", "prestamo", "prestado", "empréstimo", "emprestimo", "emprestado"]
        guard !loanWords.contains(where: { LedgerSentenceRules.occursAsWord($0, in: text) }) else { return false }
        // ⭐ v28：门 A 的线索（四语的「欠」、我先垫的、只还了一部分）⇒ 不是商户退款，让改动词标记接手（碑在 `doorARepaymentCue`）。
        //   修前 `WaveFourCoverageTests` 的「Paul m'a remboursé les 300 qu'il me devait」「O Paulo devolveu-me os 300 que me devia」
        //   「ils m'ont seulement remboursé 30」在这里被送进记账那一跳拒退款（b0677606 起，NF-v27-4）。
        guard !doorARepaymentCue(text) else { return false }
        let refundWords = ["退款", "退费", "退给", "返还", "refund", "shop", "store", "merchant", "rembours", "récupér", "erstattet", "zurücküberwiesen", "zurueckueberwiesen", "reembols", "devolvió", "devolveu", "recuperei", "recuperé"]
        return refundWords.contains { marker in
            LedgerSentenceRules.occursAsWord(marker, in: text) || LedgerSentenceRules.spacedNormalize(text).contains(marker)
        }
    }

    /// ⭐ v27（2026-10-31）：钱回来的句子被**改动词 / 配置标记抢走**、或一个先验都没有时，送回记账那一跳去拒退款
    /// （四道闸与碑在 `LedgerSentenceRules.moneyBackFactNeedsLogRoute`：改路由永远落在一次退款拒绝上，⛔ 不会凭它多起一张草稿）。
    /// ⚠️ 只在 `decideWithEvidence` 里、先验**不是**记 / 查 / 教时接手（`prior(_:)` 与它调的 `refundFactUsesLogBoundary` 一个字没动）——
    ///    `prior(_:)` 另有三个读者（Siri 交接 `LogSentenceIntent.requiresAssistant`、多轮层 `namesAnotherVerb` / `namesNonPatchVerb`），
    ///    它们对 `<…>` 哨兵与真标记分档；改在这里，那三处对这批句子的输入与 v26 逐字节相同。已经落记账的句子（`<amount>` 等）⛔ 不改证据。
    /// 多一道：句里有多轮层的改值动词（`AssistantThreadRules.amendVerbs`：改成 / should be / instead / cámbialo a …）⇒ 不接手，照 v26 落。
    static func moneyBackRescuesLogRoute(_ utterance: String) -> Bool {
        guard !AssistantThreadRules.hits(utterance, AssistantThreadRules.amendVerbs) else { return false }
        // ⭐ v28：门 A 的线索在场（欠 / 我先垫的 / 只还了一部分）⇒ 是一个人还钱，照旧落改动词（碑在 `doorARepaymentCue`）。
        guard !doorARepaymentCue(utterance) else { return false }
        return LedgerSentenceRules.moneyBackFactNeedsLogRoute(utterance)
    }

    static func unscopedSavingsStop(_ text: String) -> Bool {
        AssistantThreadRules.matchesPhrase(text, in: ["stop saving", "stop saving money", "quit saving", "不存了", "先不存了", "我不存了", "这个月不存了", "别再存了"] + AssistantLexiconL10n.tUnscopedSavingsStop.all)
    }

    /// 设置信号的是非问不能通过query默认合计逃过整句问句守卫。
    static func hasConfigurationStateQuestion(_ text: String) -> Bool {
        guard hasPolarQuestionShape(text) || text.contains("?") || text.contains("？") else { return false }
        let targets = ["预算", "主币种", "语言", "金额模糊", "aa模块", "aa功能", "budget", "home currency", "app language", "blur", "aa module", "aa feature",
                       "devise principale", "langue de l'app", "floutage", "modul", "hauptwährung", "hauptwaehrung", "app-sprache", "presupuesto", "moneda principal", "idioma", "orçamento", "orcamento", "moeda principal", "idioma", "módulo aa", "module aa"]
        guard targets.contains(where: { LedgerSentenceRules.occursAsWord($0, in: text) }) else { return false }
        let states = ["开着", "关着", "开了", "开启", "启用", "关闭", "是不是", "enabled", "disabled", "switched on", "switched off", "turned on", "turned off", "still on", "still off", "still", "or not", "activé", "active", "désactivé", "desactive", "aktiviert", "eingeschaltet", "ausgeschaltet", "activado", "desactivado", "ativado", "desativado"]
        return states.contains { LedgerSentenceRules.occursAsWord($0, in: text) }
    }

    /// 任一封闭信号同时扫全句，不看片段位置、方向、语言证据或第二条指令。
    /// ⭐ AW3 ⑮：中文句末的**请求 / 征询尾巴**（封闭表，碑在 `configDoubtSignal`）。只认句末那一截（后面只许再跟语气词与标点）。
    static let zhRequestQuestionTailPattern = #"(?:行吗|行不行|行不|好吗|好不好|可以吗|可不可以|成吗|成不成|中不中|妥吗|能行吗)[呢呀啊嘛吧]*[。！!…~～]*$"#

    static func configDoubtSignal(_ utterance: String) -> DoubtSignal? {
        if compoundUndoRetractsCommand(utterance) { return .retraction }
        if hasClosedNegationSignal(utterance) { return .negation }
        if hasClosedProhibitionSignal(utterance)
            || containsClosedSignal(keepAsIsPatternsCJK, in: normalize(utterance), latin: false)
            || containsClosedSignal(keepAsIsPatternsEN + AssistantLexiconL10n.cKeepAsIsIdioms.map(\.pattern),
                                    in: LedgerSentenceRules.spacedNormalize(utterance), latin: true) { return .prohibition }
        if utterance.contains("?") || utterance.contains("？") { return .question }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        let compact = normalize(utterance)
        // ⭐ AW3 ⑮（2026-10-31，S-74 余项 · 用户规矩「带问句信号的配置 / 改账句整句摆 chips」）：中文的问句尾巴不写问号也是在问 ——
        //   「把预算关了，行吗」修前被问句形状抢成查询（`<topic-question>`，只读、拒成 mixedActions），英文「Turn off the budget, ok?」靠问号早就摆 chips。
        //   封闭的请求 / 征询尾巴（`zhRequestQuestionTailPattern`），锚在句末；别的语言这类尾巴都带问号（ok? / d'accord ? / okay? / ¿vale? / pode ser?），
        //   问号那一条已经接住；不带问号的「…, ok」「…, vale」是应声，⛔ 不当问句。
        if icuHit(zhRequestQuestionTailPattern, compact, caseInsensitive: false) { return .question }
        if regretMarkerPatterns.contains(where: { icuHit($0, spaced) })
            || icuHit(regretMarkerPatternCJK, compact, caseInsensitive: false) { return .regret }
        if closedRetractionSignalPatterns.contains(where: { icuHit($0, spaced) })
            || retractionStemPatternsCJK.contains(where: { icuHit($0, compact, caseInsensitive: false) })
            || containsClosedSignal([jokingMarkersEN] + AssistantLexiconL10n.cJokingMarkers.map(\.pattern), in: spaced, latin: true)
            || containsClosedSignal([jokingMarkersCJK], in: compact, latin: false) { return .joke }
        let latinSignals = [retractionMarkersEN, retractionLeadsEN, deferralMarkersEN, rejectionIdiomsEN]
            + (AssistantLexiconL10n.cRetractionMarkers + AssistantLexiconL10n.cRetractionLeads
               + AssistantLexiconL10n.cDeferralMarkers + AssistantLexiconL10n.cRejectionIdioms).map(\.pattern)
        let cjkSignals = [retractionMarkersCJK, retractionLeadsCJK, deferralMarkersCJK, rejectionIdiomsCJK]
        if containsClosedSignal(latinSignals, in: spaced, latin: true)
            || containsClosedSignal(cjkSignals, in: compact, latin: false) { return .retraction }
        return nil
    }

    /// 同一句里先发指令再说撤销，是撤回尚未执行的指令。独立“撤销”仍由原来的流水通道处理。
    static func compoundUndoRetractsCommand(_ utterance: String) -> Bool {
        let pieces = retractionPieces(utterance)
        guard pieces.count > 1 else { return false }
        let replies = AssistantThreadRules.undoPhrases + AssistantThreadRules.dismissPhrases
            + ["annule", "annulez", "deshaz", "anula", "anule", "desfaz", "desfaz isso"]
        // ⚠️ 撤销 / 算了那一片的句尾只剥标点与 please / then 这类尾缀（句首照旧剥 ok / nah …）：句尾的填槽垫词 on 照常剥，
        //   「leave it on」就成了「leave it」（v30 2026-10-31，`B097Round3RetractionTests.notRetraction`）。
        for (index, piece) in pieces.enumerated()
        where AssistantThreadRules.matchesPhrase(piece.text, in: replies, trailingFillersStay: true) {
            if pieces.enumerated().contains(where: { otherIndex, other in
                otherIndex != index && isRetractableCommandPiece(other.text, question: other.question,
                                                                 gatingForeignStems: false)
            }) { return true }
        }
        return false
    }

    /// 第一跳：这句话说的是「别做那件事 / 先别做」⇒ 整句被否决（判据碑在 `ConfigVeto` 上面与 `configDoubtSignal`）。
    /// - Parameter names: 库里真实存在的分类名 / 卡名 / 模板名（第 5 轮修补：撤回片里点到它们 = 带了新内容，⛔ 不是存疑；第一跳传，第二跳不传）。
    /// ⭐ 第 8 轮修补（审查第七轮 major A）：「另有一条指令」要落到东西上（`configHasAnchoredAffirmativeCommand`）。
    /// ⭐⭐⭐ 第 9 轮修补（主会话第 9 轮收敛裁定）：先看**存疑信号**（`configDoubtSignal`）—— 有就整句被否决，「另一条指令」那一套⛔ 参与；
    ///    零信号的句子才走下面第 8 轮那一路（逐字照旧：禁止说法 / 句法否决 / 撤回词都是信号、到不了这里，零信号时那一路还能判出来的只剩「指令之后一截没登记、
    ///    又不带内容的话」那一档存疑，认指令片按两种读法取并集，碑在 `retractionVetoesWholeSentence`）。⇒ 落点相对第 7 轮、第 8 轮都只会多问、⛔ 少问。
    /// - Parameter editRoute: 第一跳落在改动词上（`vetoedConfigLanding` 传）—— 「落到东西上」另认账本里的范围（碑在 `commandPieceIsAnchored`）。
    static func configCommandIsVetoed(_ utterance: String, names: [String] = [], editRoute: Bool = false) -> Bool {
        if configDoubtSignal(utterance) != nil { return true }
        if prohibitionVetoesWholeSentence(utterance, names: names, editRoute: editRoute)
            || retractionVetoesWholeSentence(utterance, names: names, editRoute: editRoute) { return true }
        let vetoes = configVetoRanges(utterance)
        guard !vetoes.isEmpty else { return false }
        return !configHasAnchoredAffirmativeCommand(utterance, excluding: vetoes, names: names, editRoute: editRoute)
    }

    /// ⭐ 第三轮审查修补（2026-10-20；审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-veto1` 组）：**不带否定词的禁止说法**也是一次否决 ——
    ///    「No switching the language to Spanish, please」「Avoid changing my home currency to dollars」「Nobody asked you to change the language to
    ///    French」「I said no to changing the currency to USD」「你敢把语言改成英文试试」「我可没让你把语言改成英文」「禁止修改主币种」「休想改我的主币种」
    ///    「Pas question de changer la devise」「Ich will die Währung auf keinen Fall ändern」「Nada de mudar a moeda」—— 04e0da2c 起零模型落**单候选的
    ///    正向命令**（目标值说了的那几句直接是一张「语言 → Español / 主币种 → USD」的确认卡）。句法判据（`ConfigVeto`）认的是否定词 + 动作，
    ///    这一族的否定在**惯用语**里（避免 / 禁止 / 休想 / 你敢…试试 / 没让你 / pas question de / auf keinen Fall / nada de …，
    ///    中英 `prohibitionIdiomPatternsCJK` / `…EN`，四语 `AssistantLexiconL10n.cProhibitionIdioms`）。
    /// 判据（小句粒度）：有一个小句命中禁止说法、而**别的小句里没有一个没被禁止的指令**（`configHasAffirmativeCommand`）⇒ 整句被否决。
    /// 中文那条的两处收窄：「不得不」是「只好」⛔ 不是禁止；禁止词与动词之间⛔ 隔着「把 / 将」（「为了避免超支把预算改成 3000」是一条指令，
    /// 「避免超支」只是目的）—— 宾语标记只认紧跟在禁止词（或「你 / 您」）后面的那一个（「禁止你把预算改了」照旧算）。
    /// ⚠️ 失败方向：判多 = 一句真指令落 chips（多问一句）、第二跳⛔ 交模型；⛔ 不会凭它写任何东西。
    static let prohibitionIdiomPatternsCJK: [String] = [
        #"(?:禁止|严禁|不许|不准|不得(?!不)|休想|甭想|想都别想|避免|防止|拒绝|反对)(?:再)?(?:给我|帮我)?(?:你|您)?(?:把|将)?[^，。！？；,.!?把将]{0,8}?(?:修改|更改|改|动|删除|删|取消|关掉|关闭|关|打开|开启|开|换|切换|设|调|导入|导出|重命名|新建|添加)"#,
        #"你敢[^，。！？；,.!?]{0,12}?试试"#,
        #"(?:没|没有|并没|并没有|可没|可没有)(?:人)?(?:让|叫|要|请)你[^，。！？；,.!?]{0,8}?(?:修改|更改|改|动|删|取消|关|开|换|设|调|导)"#,
        #"(?:没|没有|并没|并没有|可没)(?:说|讲)(?:过)?(?:要)?[^，。！？；,.!?]{0,6}?(?:修改|更改|改|动|删|取消|关|开|换|设|调|导)"#,
        #"(?:改|动|删|碰|取消|关掉?|开|换|设|调|停)不得"#,
        // ⭐ 第 4 轮修补（审查 major ⑧）：反问 / 断然拒绝的惯用语（「谁让你取消预算的」「取消预算是不可能的」）。
        #"谁(?:让|叫|允许|准|说)你"#,
        #"(?:取消|关|删|改|换|设|开|动|停|调)[^，。！？；,.!?]{0,8}?(?:是)?(?:不可能|不行)(?:的)?(?:吧|啊)?$"#,
        #"除非我(?:说|同意|开口|点头)|等我说了再|我说了才算"#,
        // 「X 这个主意太糟了」「是个馊主意」= 反对 X（审查带模型 `m5`「取消预算这个主意太糟了」第二稿零模型定 budgetClear、0da8ff16 交模型仍挑 budgetClear）
        #"主意(?:太|真|很|实在|有点)?(?:糟|烂|差|蠢|馊)|(?:坏|馊|烂|蠢|糟糕的)主意"#,
    ]
    static let prohibitionIdiomPatternsEN: [String] = [
        #"\b(?:avoid|refrain from|quit|no)\s+(?:changing|switching|renaming|deleting|removing|cancelling|canceling|turning|resetting|touching|importing|exporting|editing|modifying|raising|lowering|setting|messing|moving|marking|adding|creating)\b"#,
        #"\bstop\s+(?:changing|messing with|touching|editing|modifying|fiddling with)\b"#,   // 「stop + V-ing」只收「别改」那几个动词（「stop blurring」= 关模糊，是指令）
        #"\bhands off\b"#,
        #"\b(?:nobody|no one|no-one)\s+(?:asked|told|wanted)\s+you\s+to\b"#,
        #"\bi\s+(?:said|told you)\s+no\s+to\b"#,
        #"\bi\s+(?:never|didn't|did not|didnt)\s+(?:ask|asked|tell|told|want|wanted)\s+you\s+to\b"#,
        #"\b(?:is|was|sounds like|would be|seems like)\s+(?:a\s+|such a\s+)?(?:terrible|bad|awful|stupid|horrible|dumb|silly)\s+idea\b"#,
        #"\bunder no circumstances\b"#,
        #"\bi\s+(?:refuse|object)\s+to\b"#,
        #"\b(?:don't|dont|do not)\s+you\s+dare\b"#,
        #"\bforbid\w*\b"#,
        // ⭐ 第 4 轮修补（审查 major ⑧）：反问 / 不容商量 / 「得我说了才算」（「Who told you to cancel my budget」「Cancelling my budget is off the
        //   table」「Lay off my budget」「You're not allowed to touch the blur setting」「Cancel my budget only if I say so」「Do not even think about it」）。
        #"\b(?:who|whoever)\s+(?:told|asked|said|allowed)\s+you\s+(?:to|that you could|you could)\b"#,
        #"\boff the table\b|\bout of the question\b|\bnot happening\b|\bover my dead body\b|\bnot a chance\b|\bnot on your life\b"#,
        #"\blay off\b|\bkeep your hands off\b|\bstay away from\b"#,
        #"\b(?:not|never)\s+(?:allowed|permitted)\s+to\b|\b(?:mustn't|must not|may not)\b"#,
        #"\b(?:only|just)\s+(?:if|when)\s+i\s+(?:say|tell you)\s+so\b|\b(?:unless|until)\s+i\s+(?:say|tell you)\s+so\b"#,
        #"\b(?:don't|dont|do not)\s+(?:you\s+)?even\s+think\s+about\b"#,
    ]

    /// NF29 的否决入口也使用统一 ICU shim；原 NSString 路径保留 native decimal 数字语义。
    static func icuHit(_ pattern: String, _ text: String, caseInsensitive: Bool = true) -> Bool {
        let options: String.CompareOptions = caseInsensitive ? [.regularExpression, .caseInsensitive] : [.regularExpression]
        return text.icuRange(of: pattern, options: options, numbers: .icuDecimal) != nil
    }

    static func mentionsProhibitionIdiom(_ clause: String) -> Bool {
        let compact = normalize(clause)
        if prohibitionIdiomPatternsCJK.contains(where: { icuHit($0, compact, caseInsensitive: false) }) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(clause)
        if prohibitionIdiomPatternsEN.contains(where: { icuHit($0, spaced) }) { return true }
        return AssistantLexiconL10n.cProhibitionIdioms.contains { icuHit($0.pattern, spaced) }
    }

    /// 「保持原样」类（NF-17：「keep the currency as it is」「leave my budget alone」「主币种保持原样」「Laisse le budget tel quel」—— 第二轮
    ///    零模型落 `[homeCurrencySet]` 单候选 / 预算二选一交模型）：说的是「别动它」，与禁止说法同落点。⚠️ 这一类常和一条真指令同处一个小句
    ///    （「Set my budget to 3000 and keep the currency as it is」）⇒ 只在**那个小句里没有别的指令**（`configHasAffirmativeCommand`）时才算。
    static let keepAsIsPatternsCJK: [String] = [
        #"(?:保持|维持)(?:原样|不变|现状)"#,
        // ⭐ 第 4 轮修补：盲写 dev r4「锁屏宽限就保持现在这样」「模糊就这样吧，维持现状」「预算保持原样，不用改」。
        #"(?:就)?(?:保持|维持)(?:现在|目前)?(?:这样|那样|这个样子)|就这样(?:吧|好了|挺好)$|照旧就行|不用(?:改|动)了?$"#,
    ]
    static let keepAsIsPatternsEN: [String] = [
        #"\bleave\s+(?:my|the|our)\s+(?:[\w']+\s+){0,2}alone\b"#,
        #"\bkeep\s+(?:my|the|our)\s+(?:[\w']+\s+){0,2}(?:as it is|as is|the way it is|unchanged)\b"#,
        // ⭐ 第 4 轮修补：复数与「leave … as it is」（盲写 dev r4「Leave the budget exactly as it is」「Keep the rules the way they are」）。
        #"\b(?:keep|leave)\s+(?:my|the|our)\s+(?:[\w']+\s+){0,3}(?:exactly\s+|just\s+)?(?:as it is|as is|the way it is|the way they are|as they are|unchanged|untouched)\b"#,
    ]

    static let prohibitionLeadClausePattern = #"^(?:wehe|你敢|休想|想都别想|don't you dare|dont you dare|ni se te ocurra|nem penses nisso)$"#

    /// 剪掉「保持原样」那一截（读者 `prohibitionVetoesWholeSentence`）：英文 keep / leave … as it is、中文保持 / 维持原样、四语 laisse … tel quel 等。
    static func strippingKeepAsIs(_ clause: String) -> String {
        var spaced = LedgerSentenceRules.spacedNormalize(clause)
        for pattern in keepAsIsPatternsEN + AssistantLexiconL10n.cKeepAsIsIdioms.map(\.pattern) {
            spaced = spaced.icuReplacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive],
                                                     numbers: .icuDecimal)
        }
        for pattern in keepAsIsPatternsCJK {
            spaced = spaced.icuReplacingOccurrences(of: pattern, with: " ", options: .regularExpression,
                                                     numbers: .icuDecimal)
        }
        return spaced
    }

    static func mentionsKeepAsIs(_ clause: String) -> Bool {
        let compact = normalize(clause)
        if keepAsIsPatternsCJK.contains(where: { icuHit($0, compact, caseInsensitive: false) }) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(clause)
        if keepAsIsPatternsEN.contains(where: { icuHit($0, spaced) }) { return true }
        return AssistantLexiconL10n.cKeepAsIsIdioms.contains { icuHit($0.pattern, spaced) }
    }

    /// ⭐ 第 5 轮修补 ④：**动名词 / 不定式作主语 + 系动词**的评价句（「Changing my currency is a no-go」「Switching the language would be silly」
    ///    「Supprimer le budget serait une erreur」「Die Währung zu ändern ist tabu」「Cambiar la moneda es impensable」「Mudar a moeda está fora de questão」）——
    ///    主语是一个动作、谓语是系动词：说的是对这件事的评价，⛔ 不是让我去做（祈使句不会以动名词 / 不定式 + 系动词出现）。读者 `prohibitionVetoesWholeSentence`
    ///    （与禁止说法同落点：别的小句里有一条没被禁止的指令 ⇒ 不算）。⚠️ 判多 = 一句「Turning on the blur would be great」这样的委婉请求也落 chips（多问一句）。
    static let actionEvaluationPatterns: [String] = [
        #"^(?:(?:so|just|also|honestly|really)\s+)?[a-z]{3,}ing\s+(?:[^\s,.;!?]+\s+){0,5}?(?:is|was|'s|would be|will be|sounds|seems|feels|isn't|is not|wouldn't be|ain't)\b"#,
        #"^(?:[a-zàâçéèêëîïôûùüÿœ]+(?:er|ir|re))\s+(?:[^\s,.;!?]+\s+){0,5}?(?:c'est|est|serait|ce serait|n'est|ce n'est)\b"#,
        #"\bzu\s+[a-zäöüß]+(?:en|ern|eln)\s+(?:ist|wäre|waere|bleibt|kommt)\b"#,
        #"^(?:[a-záéíóúñ]+(?:ar|er|ir))\s+(?:[^\s,.;!?]+\s+){0,5}?(?:es|sería|seria|no es|está|esta)\b"#,
        #"^(?:[a-záàâãéêíóôõúç]+(?:ar|er|ir))\s+(?:[^\s,.;!?]+\s+){0,5}?(?:é|seria|não é|nao e|está|esta|fica)\b"#,
    ]

    static func evaluatesAnAction(_ clause: String) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(clause).trimmingCharacters(in: .whitespacesAndNewlines)
        return actionEvaluationPatterns.contains { icuHit($0, spaced) }
    }

    /// 有一个小句命中禁止说法、别的小句里没有一个没被禁止的指令（碑见上）。
    /// ⭐ 第 8 轮修补（审查第七轮 major A）：「别的小句里的指令」同样要落到东西上（`commandPieceIsAnchored`）——
    ///    「Pas question de changer la devise, c'est important」的 important 是 fr import\w* 的同形词，⛔ 算一条没被禁止的指令。
    static func prohibitionVetoesWholeSentence(_ utterance: String, names: [String] = [], editRoute: Bool = false) -> Bool {
        // ⭐ 第 4 轮修补：「保持原样」的说法常常被逗号隔开（「Lass die Regeln, wie sie sind」「Leave the budget, exactly as it is」）—— 按小句切就
        //    两半都不像；整句先看一遍：整句是「保持原样」、剪掉那一截之后一条没被否定的指令都没有 ⇒ 被否决。
        if mentionsKeepAsIs(utterance), !configHasAffirmativeCommand(strippingKeepAsIs(utterance), excluding: []) { return true }
        var prohibited = false
        for clause in LedgerSentenceRules.clauses(in: utterance) {
            // ⭐ 第 4 轮修补：管着**下一个小句**的禁止引子单独成一句（「Wehe, du löschst das Budget」「你敢，删了预算试试」）⇒ 整句被否决。
            if icuHit(prohibitionLeadClausePattern, LedgerSentenceRules.spacedNormalize(clause).trimmingCharacters(in: .whitespaces)) { return true }
            if mentionsProhibitionIdiom(clause) { prohibited = true; continue }
            // ⭐ 第 5 轮修补 ④：动名词 / 不定式作主语的评价句（「Changing my currency is a no-go」）说的是对这件事的评价，⛔ 不是祈使。
            if evaluatesAnAction(clause) { prohibited = true; continue }
            // 「保持原样」那一截自己的宾语（「Keep the lock timing as it is」的 lock）⛔ 不算一条没被否定的指令 —— 剪掉那一截再看（第 4 轮修补）。
            if mentionsKeepAsIs(clause), !configHasAffirmativeCommand(strippingKeepAsIs(clause), excluding: []) { prohibited = true; continue }
            // 另一个小句是一条没被禁止的指令（⭐ 第 8 轮：要落到东西上），或者是在问（「我没说要改，只是问问预算多少」）⇒ 不算整句被否决。
            if configHasAffirmativeCommand(clause, excluding: []) && commandIsAnchored(clause, context: utterance, names: names, editRoute: editRoute)
                || hasQuestionShape(clause) { return false }
        }
        return prohibited
    }

    /// ⭐ 第三轮审查修补（2026-10-20；审查带模型 `m5`）：**说完一条指令又当场撤回**（「取消预算，算了，还是留着吧」「Turn off the budget.
    ///    On second thought, leave it on」「Turn off the budget, wait, keep it」「Cancel my budget — actually, keep it」「把金额糊掉，算了，还是显示吧」）
    ///    也是一次否决。第二稿方向先验零模型定 budgetClear；`0da8ff16` 先验不出手了，但交给模型它照样挑被撤回的那一条（m5 的 7 句撤回句带模型：
    ///    4 句 budgetClear、2 句 budgetSet、1 句 amountBlurDisable —— 与 04e0da2c 逐句同落点）⇒ 一张「关闭预算」的卡。撤回的意思是「这件事先别做」，
    ///    落点与否决同：第一跳 chips、第二跳⛔ 交模型。
    /// 判据（封闭白名单、整片锚定）：按小句切（另把破折号 / 省略号当分隔）；第一条带指令的小句**之后的每一片**都必须是撤回片 ——
    ///    ① 撤回词本身（算了 / 不用了 / 当我没说 · never mind / forget it / scratch that · laisse tomber · vergiss es / doch nicht · olvídalo / mejor no ·
    ///    esquece / afinal não …，中英 `retractionMarkersCJK` / `…EN`，四语 `AssistantLexiconL10n.cRetractionMarkers`）；
    ///    ② 转折引子（等等 / wait / actually / on second thought …，`retractionLeads*`）；③ 「留着 / 别动」（还是留着吧 · keep it / leave it on ·
    ///    garde-le · behalt es · mantenlo · mantém，`retractionKeepsCJK` / `…EN`、`AssistantLexiconL10n.cRetractionKeeps`）—— **光杆「keep it on」
    ///    ⛔ 不算**（「Turn on blur, keep it on」是一条指令），要前面有撤回词或转折引子（中文的「还是 / 算了还是」本身就是转折）。
    ///    至少一片是撤回词，或者引子 + 留着同时在 ⇒ 撤回。任何一片说了别的（「算了，把存钱目标也取消」「存钱目标留着」）⇒ 不算。
    /// ⚠️ 失败方向：判多 = 一句真指令落 chips（多问一句）；⛔ 不会凭它写任何东西。
    static let retractionMarkersCJK = #"^(?:那|哎|唉)?(?:算了(?:吧)?)?(?:还是)?(?:算了|算啦|不用了|不要了|不弄了|不改了|不关了|不删了|不取消了|不设了|当我没说|没事了|先不了|先不要了|不了|坏主意|馊主意|这主意不好|这个主意不好|不是个好主意)(?:吧|啦|哈|哈哈)?$"#
    static let retractionLeadsCJK = #"^(?:等等|等一下|等下|等会|呃|哦不|不对|啊不|哎不对)$"#
    static let retractionKeepsCJK = #"^(?:算了)?(?:还是|就|先|我还是|我先)(?:留着|保留|开着|显示|放着|别动|不动|别关|别删|别取消|维持原样|保持原样|保持不变|不变)(?:吧|了|它|着吧|着)?$"#
    /// ⭐ 第 7 轮修补（审查第六轮 major ⑧ 同族）：「ignore me / don't mind me / pay no attention (to me)」也是撤回（四语半边在 `AssistantLexiconL10n.cRetractionMarkers`）。
    static let retractionMarkersEN = #"^(?:(?:actually|wait|no|nah|hmm|oh)\s*,?\s*)?(?:never ?mind|forget it|forget that|scratch that|cancel that|ignore that|don't bother|disregard that|actually no|actually don't|no wait|nah|bad idea|terrible idea|not a good idea|that's a bad idea|thats a bad idea|ignore me|don't mind me|dont mind me|pay no attention(?: to (?:me|that))?)(?:\s+(?:then|please))?$"#
    static let retractionLeadsEN = #"^(?:wait|no wait|hold on|hang on|hmm|actually|on second thoughts?|nah|no|oh no)$"#
    /// ⭐ 第 6 轮修补（审查第五轮 major ⑧ ⑵）：「留着」可以带一个**时限**（keep it until Christmas / leave it till Monday / keep it on till Friday /
    ///    keep it for this month）—— 原来整片锚定在 for now 为止，带时限的「留到 X」被当成「有内容」的一片，跟在开玩笑后面就把整句判回了指令。
    static let retractionKeepExtentEN = #"(?:\s+(?:until|till|til|'til|through|for|over)\s+[^,.;!?]+)?"#
    static let retractionKeepsEN = #"^(?:(?:wait|no wait|hold on|hang on|hmm|actually|on second thoughts?|nah|no)\s*,?\s+)?(?:keep|leave)\s+(?:it|them|that|this)(?:\s+(?:on|off|visible|alone|as is|as it is|there|for now|the way it is))?"# + retractionKeepExtentEN + "$"
    /// 「它就这样 / 照旧开着」的英文：it stays on / it remains as it is / they stay put（可带时限）—— 也是「留着」（第 6 轮修补：「Kidding, it stays on till December」）。
    static let retractionStaysEN = #"^(?:(?:wait|no wait|hold on|hang on|hmm|actually|on second thoughts?|nah|no)\s*,?\s+)?(?:(?:it|that|this|they|it's|its|it is|they're|the\s+\S+)\s+)?(?:stays?|staying|remains?|remaining)(?:\s+(?:on|off|visible|as is|as it is|the same|unchanged|put|there|where it is|in place))?"# + retractionKeepExtentEN + "$"
    static let retractionKeepLeadEN = #"^(?:wait|no wait|hold on|hang on|hmm|actually|on second thoughts?|nah|no)\b"#

    /// 撤回片的几类（碑见上；第 4 轮修补加了 `negation` 与 `neutral`；第 5 轮修补加了 `doubt`）。
    private enum RetractionPiece { case marker, negation, lead, keep(withLead: Bool), neutral, doubt }

    /// ⭐⭐ 第 5 轮修补（审查 major ⑧ 再审：第 4 轮把「认不出类、又不带内容」的尾片默认当填充 ⇒ 撤回 / 开玩笑仍靠整片锚定的封闭表，改一个字就漏 ——
    ///    「把主币种换成欧元，当我没说」认得、「…当我没讲」认不得；「Switch my currency to euros. Just a joke.」认得、「… Joke!」认不得；
    ///    「LOL no」多一个没登记的语气词就不算「只含否定」；审查自写 47 句带模型 22 句仍落正向命令卡，4 句零模型就是单候选直接出卡）：
    ///  ① 指令片之后**没登记、又不带新内容**的一片 ⇒ **存疑**（`.doubt`），与撤回同落点（第一跳 chips、第二跳⛔ 交模型，单候选也⛔ 直接出卡）；
    ///     `.neutral` 只认 `neutralPiecePattern`（+ CJK）那张小表（应答 / 客气话 / 不带意思的语气词），⛔ 不再是兜底。
    ///     另一张小表 `agreeingTailPatterns`：顺着指令说的理由 / 范围（「don't need it」「not needed anymore」「别删别的」）—— 也只当填充
    ///     （读者：N-A2 反向哨兵与第 4 轮反向护栏）。表外的理由 / 评论（「it's stressing me out」「我在地铁上」）一律存疑 —— 判多 = 多问一句。
    ///  ② 「否定词 + 没登记的语气词」（「LOL no」）不是「只含否定」的那一片 ⇒ 落到 ① 的兜底，同样存疑；只剩一个转折引子（「…, actually」「…, wait」）也存疑。
    ///  ③ 开玩笑 / 撤回改按**词干**认（`retractionStemPatterns` / `…CJK`，⛔ 不锚定整片）：一片里有词干、**剪掉词干那一截之后**不带新内容、没点另一个话题
    ///     ⇒ 撤回。先剪再看，因为词干里的动词本身像一条指令（「scrap that」的 scrap、「je retire ce que j'ai dit」的 retire、「retiro o que disse」）；
    ///     指令句尾没用标点隔开的词干那一截另切一片（「关掉预算逗你呢」「Turn off the budget just kidding」）。
    ///  ④ 整句只有一片的两种「不是命令」：并列连词 + 人称代词起头的后半句另切一片（「Touch my budget and you're fired」「Rühr das Budget an und du fliegst」
    ///     ⇒ 后半片落 ① 存疑）；动名词 / 不定式作主语 + 系动词的**评价句**（「Changing my currency is a no-go」—— 说的是对这件事的评价，⛔ 不是祈使，
    ///     `actionEvaluationPatterns`，读者 `prohibitionVetoesWholeSentence`）。
    /// ⚠️ 失败方向：判多 = 一句真指令落 chips（多问一句，用户点了才有卡）；⛔ 不会凭它写任何东西。
    static let retractionStemPatterns: [String] = [
        // en
        // ⭐ 第 6 轮修补（审查第五轮 major ⑧ ⑷）：愚人节（April Fools / April fool's day）与 nvm（= never mind）进词干 ——「Turn off the budget. Happy April Fools' Day!」
        //   「Delete my budget. April Fools!」三棵树交模型、模型挑 budgetClear；「Cancel my budget. Nvm, keep it for this month.」交模型。
        #"\b(?:just\s+|only\s+)?(?:kidding|joking|jesting)\b|\bj/?k\b|\bpsych\b|\bjoke\b|\btake\s+(?:it|that|this|those words|everything)\s+back\b|\b(?:scrap|scratch|cancel|ignore|disregard|strike)\s+(?:that|this|all that|what i (?:just\s+)?said)\b|\bsaid\s+no\s*(?:one|body)\s+ever\b|\bapril[\s-]+fool(?:s|'s|s')?(?![\p{L}])(?:\s+day\b)?|\bnvm\b|\b(?:just\s+)?(?:messing|mucking)\s+(?:with\s+you|about|around)\b|\bpulling\s+your\s+leg\b|\bwinding\s+you\s+up\b|\bhaving\s+you\s+on\b"#,
        // fr（poisson d'avril = 愚人节）
        // ⭐ 第 7 轮修补（审查第六轮 major ⑧）：「je te fais marcher / je te taquine / je te charrie」（逗你的）。
        // ⭐ 第 8 轮修补（审查第七轮 major B：「Supprime le budget. Je te mets en boîte.」的 mets 是一个指令动词、整片被当成新指令；「Supprime le budget.
        //   Annule ce que je viens de dire.」交模型）：「(je) te / vous mets en boîte」（逗你 / 捉弄你，boîte 可不带音符）与「annule ce que je viens de dire / j'ai dit」。
        #"\b(?:je\s+)?(?:rigol\w*|plaisant\w*|blagu\w*|déconn\w*|deconn\w*)\b|\bc'(?:est|était|etait)\s+(?:une\s+)?blague\b|\bpour\s+rire\b|\bje\s+(?:retire|reprends)\s+(?:ce\s+que\s+j'ai\s+dit|mes\s+paroles|tout\s+ça|tout\s+ca)\b|\bpoisson\s+d'avril\b|\bje\s+(?:te|vous)\s+(?:fais\s+marcher|taquine|charrie|fais\s+une\s+blague)\b|\b(?:je\s+)?(?:te|vous)\s+(?:mets|mettais)\s+en\s+bo[iî]te\b|\bannul(?:e|ez)\s+ce\s+que\s+(?:je\s+viens\s+de\s+(?:dire|demander)|j'ai\s+(?:dit|demandé|demande))\b"#,
        // de（April, April / Aprilscherz = 愚人节）
        // ⭐ 第 7 轮修补（审查第六轮 major ⑧：「Ich mache nur Witze」「Mach nur Scherze」「(nur Witze)」「Streich das」三棵树都交模型、模型挑被撤回的 budgetClear）：
        //   Witz / Scherz 认复数与动词变位（Witze / Witzen / witzeln · Scherze / scherzen / scherzt / gescherzt）—— 后缀是封闭的一张，⛔ 不写 `\w*`：
        //   witzig（好笑）/ Witzbold / Witzfigur / Scherzartikel / scherzhaft / Scherzkeks 是别的词（读者里有护栏）；
        //   「streich das / streich es」= scratch that（只在一片的末尾：「Streich das Budget」是一条指令）、「vergiss, was ich gesagt habe」。
        //   「Witze / Scherze / Spaß / Quatsch + machen / reißen / treiben」整个短语一起剪（「ich mache nur Witze」剪掉 Witze 之后剩下的 mache 像一条指令）。
        // ⭐ 第 8 轮修补（审查第七轮 major B）：「jemanden auf den Arm nehmen / hochnehmen / veräppeln」（逗你 / 捉弄你）——「Ich nehme dich nur auf den Arm」
        //   「Ich nehm dich hoch」「Ich veräpple dich」交模型、模型执行被撤回的那一条。整个短语一起剪（剪掉之后剩下的 nehme 像一条指令）。
        #"\b(?:ich\s+)?(?:mach(?:e|st|t|te)?|reiß(?:e|t)?|reiss(?:e|t)?|treib(?:e|t)?)\s+(?:(?:doch|nur|bloß|bloss|ja|halt|eben|mal|grad|gerade)\s+)*(?:witze|scherze|spaß|spass|späße|spaesse|quatsch)\b|\b(?:witz(?:e|en|chen|le|eln|elt)?|gewitzelt|scherz(?:e|en|t|te|ten|chen)?|gescherzt|spaß|spass|quatsch)\b|\bnehm\w*\s+(?:das|es|alles)\s+(?:wieder\s+)?(?:zurück|zurueck)\b|\bapril,?\s+april\b|\baprilscherz\b|\bstreich(?:e|t)?\s+(?:das|es|alles)(?:\s+(?:wieder|lieber|bitte))?(?=[\s.!?…]*$)|\bvergiss\s*,?\s*was\s+ich\s+(?:gerade\s+|eben\s+|vorhin\s+)?gesagt\s+(?:habe|hab)\b|\b(?:ich\s+)?nehm(?:e|t)?\s+(?:dich|euch|sie)\s+(?:(?:doch|nur|bloß|bloss|ja|halt|eben|mal|grad|gerade)\s+)*(?:auf\s+den\s+arm|hoch)\b|\bauf\s+den\s+arm\s+(?:genommen|nehmen)\b|\bhoch(?:genommen|nehmen|zunehmen)\b|\b(?:ich\s+)?ver(?:ä|ae|a)pp(?:le|el|ele|elst|elt|eln|elte|elten)\b"#,
        // es（inocentada / ¡inocente! = 愚人节的西语说法，12 月 28 日）
        #"\b(?:broma|bromas|bromeo|bromeando|bromita|coña|cona|cachondeo|vacilando|mentira|inocentada)\b|\bretiro\s+lo\s+(?:dicho|que\s+dije)\b|^¡?inocente!?$|\bte\s+(?:estoy\s+)?tom(?:o|ando)\s+el\s+pelo\b"#,
        // pt（dia das mentiras = 4 月 1 日）
        #"\b(?:brinc\w*|goz\w*|piada|mentira)\b|\bretiro\s+o\s+que\s+(?:eu\s+)?disse\b|\bdia\s+das\s+mentiras\b"#,
    ]
    static let retractionStemPatternsCJK: [String] = [
        #"开玩笑|开个玩笑|玩笑话|逗你|骗你|唬你|闹着玩|说着玩|说说而已|说笑的|收回|反悔|当我没说|当我没讲|算我没说|不作数|不算数|愚人节"#,
    ]
    /// 顺着指令说的理由 / 范围（只当填充，⛔ 不算撤回、⛔ 不算存疑；碑见上 ①）。
    static let agreeingTailPatterns: [String] = [
        #"^(?:i\s+)?(?:don't|dont|do not)\s+(?:need|use|want)\s+(?:it|them|that|this)(?:\s+any\s*more)?$|^(?:(?:it's|its|it is)\s+)?not\s+needed(?:\s+any\s*more)?$|^no\s+longer\s+needed$"#,
        // 「否则 / 不然」引出的后果从句是在给指令讲理由（「预算改成3000，不然又超了」，第二轮反向护栏）—— 连词本身就是结构标记（六语）。
        #"^(?:or else|otherwise|sinon|sonst|ansonsten|si no|de lo contrario|senão|senao|caso contrário|caso contrario)\b"#,
    ]
    static let privacyPurposePieceEN = #"^so\s+(?:that\s+)?(?:(?:nobody|no one|no-one|noone)\s+(?:can|could|will)\s+(?:see|read)|(?:people|others|they|strangers|anyone|everyone|colleagues|my colleagues)\s+(?:can't|cannot|can not|won't|couldn't)\s+(?:see|read))(?:\s+(?:them|it|my screen|anything))?$"#
    static let agreeingTailPatternsCJK: [String] = [
        #"^(?:别|不要|不用)(?:删|动|改|碰)(?:别的|其他的?|其它的?)$"#,
        #"^(?:不然|否则|要不然)"#,
    ]

    /// ⭐⭐ 第 4 轮修补（审查 major ⑧：撤回 / 禁止的封闭词表一换说法就漏 ——「Cancel my budget. Actually, no.」「删除预算，不对，留着」
    ///    「把语言换成英文，算了，不换了」「Supprime le budget, enfin non」「Budget deaktivieren, nee doch nicht」「Turn the blur off, ha, only joking」
    ///    「把预算关了吧——开玩笑的，别当真」「Budget aus – Quatsch, war nur Spaß」第三轮零模型都没认出来，交模型后模型照样挑被撤回的那一条）：
    ///    判据改成**结构为主**：指令之后的一片**只含否定、不带新指令**（`AssistantCapabilityMatcher.mentionsNegation` 为真、
    ///    没有一条没被否定的指令、否定后面不是一个数（「500, not 600」是纠正一个值）、也没点另一个话题（「把模糊打开，预算别动」「Turn off the budget,
    ///    not the blur」是另一件事 —— 那是半句禁止，NF-26））⇒ 算撤回（`negation`）。逗号两侧的「actually / no」各成一片，前者是引子、后者是否定片，
    ///    并起来就是撤回。词表只补结构认不出、又不带否定词的几族（封闭表，六语）：开玩笑（`jokingMarkers*`、四语 `AssistantLexiconL10n.cJokingMarkers`，
    ///    也认贴在指令句尾的那一截：「Delete my budget jk」「取消预算开玩笑的」）、暂缓（再想想 / let me think，`deferralMarkers*`、四语 `cDeferralMarkers`）、
    ///    反问拒绝（做梦 / 想得美 / are you mad / over my dead body，`rejectionIdioms*`、四语 `cRejectionIdioms`）。
    ///    句子里分不出类、又不带内容（没有指令、没点话题、没有数、不是 on / off 一类方向词）的那一片只当填充（「on reflection」「sorry」「ha」），
    ///    ⛔ 单独不算撤回；带内容的那一片（「sorry, I meant the budget」「哦不，关掉」是改口、「我后悔了，开回来」是反悔）⇒ 照旧⛔ 不算。
    ///    第一条指令也认**反问的那一片**：「Changing the language? Absolutely not.」「取消预算？做梦」—— 带问号、点着一条能力的那一片后面跟着拒绝。
    /// ⚠️ 失败方向：判多 = 一句真指令落 chips（多问一句，第二跳⛔ 交模型、摆同话题的能力 chips，用户点了才有卡）；⛔ 不会凭它写任何东西。
    static let jokingMarkersCJK = #"^(?:我|这)?(?:是|只是)?(?:跟你)?(?:开玩笑(?:的|呢|啦|哒|而已)?|开个玩笑|骗你的|骗你呢|逗你(?:玩)?的|逗你玩呢|闹着玩的?|说着玩的?|别当真|当真你就输了)(?:啦|哈|哈哈|吧)?$"#
    static let jokingMarkersEN = #"^(?:(?:ha|haha|lmao)\s*,?\s*)?(?:(?:just|only|i'm|im|i am)\s+)?(?:kidding|joking|jesting)(?:\s+(?:around|haha))?$|^(?:(?:ha|haha)\s+)?(?:jk|j/k|psych)$|^(?:just a joke|it was a joke|that was a joke|it's a joke|its a joke)$"#
    static let deferralMarkersCJK = #"^(?:嗯|那|算了)?(?:我)?(?:再)?(?:想想|想一想|考虑考虑|考虑一下|琢磨一下)(?:吧|再说)?$|^(?:以后|回头|晚点|改天|下次)再说(?:吧)?$|^先这样(?:吧)?$"#
    static let deferralMarkersEN = #"^(?:let me think(?: about it)?|i'll think about it|ill think about it|i need to think(?: about it)?|maybe later|not now|later|let me sleep on it|hold that thought)$"#
    static let rejectionIdiomsCJK = #"^(?:你)?(?:做梦|想得美|没门(?:儿)?|门都没有|休想|你疯了(?:吗|吧)?|疯了吧|开什么玩笑)(?:吧|吗|呢)?$"#
    static let rejectionIdiomsEN = #"^(?:are you (?:mad|crazy|insane|serious|nuts|kidding me|joking|out of your mind)|over my dead body|you wish|in your dreams|dream on|not a chance|no chance|no way|not happening|not on your life|absolutely not|hell no|nope)$"#
    /// 不带内容的语气片 / 应答 / 客气话（只当填充，⛔ 单独不算撤回）。⭐ 第 5 轮修补：这张表是 `.neutral` 的**唯一**来源（表外 ⇒ 存疑，碑见上）；
    ///    笑声（ha / haha / lmao / 哈哈）与「on reflection / thinking about it」挪出去（指令后面跟一声笑 = 可能在开玩笑、跟一句「想了想」= 在犹豫 ⇒ 存疑）；
    ///    sorry 与「嗯」挪出去（子片段量具：只有 held-out 句命中，`review-fix-r5/contam/`）；补应答 / 客气话（thanks / please / 谢谢 / 好吗 …）。
    static let neutralPiecePattern = #"^(?:hmm+|hm|um+|uh|erm|oh|ah|eh|well|so|ok|okay|right|alright|yes|yeah|yep|sure|honestly|seriously|please|pls|plz|thanks|thank you|thank you so much|thanks a lot|cheers|ty|thx|can you|could you|would you|will you|bah|ben|bon|bof|enfin|merci|s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp|ach|naja|tja|bitte|danke|danke schön|danke schoen|bueno|vale|pues|gracias|por favor|olha|bem|pronto|obrigado|obrigada)$"#
    /// ⭐ 第 7 轮修补（审查第六轮 minor：「Kidding, come on!」「Jk, carry on.」「Kidding, game on」「lol jk, moving on」—— 口头语被当成改口 / 新指令（move 是改账动词），
    ///    取消了否决）：一片整个就是一句口头语（come on / carry on / move on / go on / game on / bring it on / right on / and so on / anyway …，可带 ok / so / let's）
    ///    ⇒ 只当填充（`.neutral`），⛔ 不是指令、⛔ 不是方向。hold on / hang on 在 `retractionLeadsEN`（是引子）。
    static let discourseIdiomPiecePatternEN = #"^(?:(?:ok|okay|right|so|anyway|anyways|alright|now|and)\s*,?\s*)?(?:let's\s+|lets\s+|let\s+us\s+)?(?:come on|c'mon|cmon|carry on|carrying on|move on|moving on|go on|game on|bring it on|right on|spot on|so on|and so on|anyway|anyways)(?:\s+(?:then|now|please|mate|lol|haha))?$"#
    static let neutralPiecePatternCJK = #"^(?:唉|哎|呃|哦|啊|嘿|诶|好吧|好的|好|行|谢谢|谢啦|多谢|麻烦了|麻烦你了|拜托了|辛苦了|好吗|好不好|行吗|行不行|可以吗)$"#
    /// 方向词本身（「Blur on — no wait, off」「模糊打开，哦不，关掉」的最后一片是改口后的方向 = 有内容）。
    static let directionPiecePattern = #"^(?:(?:turn(?:ed)?|switch(?:ed)?|put|leave|keep)\s+)?(?:it\s+|them\s+)?(?:on|off|back on|back off|up|down)(?:\s+(?:please|then|instead))?$|^(?:an|aus|ein|activé|activée|désactivé|désactivée|activado|activada|desactivado|desactivada|ligado|ligada|desligado|desligada)$"#
    static let directionPiecePatternCJK = #"^(?:是)?(?:打开|关掉|关上|开着|关着|开回来|关回去|开|关)(?:吧|了)?$"#

    private static func retractionPiece(_ piece: String, commandTopic: Set<String>, commandText: String, names: [String] = [],
                                        commandThreadTopics: Set<String> = []) -> RetractionPiece? {
        let compact = normalize(piece)
        let spaced = LedgerSentenceRules.spacedNormalize(piece).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        func hit(_ pattern: String, _ text: String) -> Bool { icuHit(pattern, text) }
        // ⭐ 第 5 轮修补 ③：词干（不锚定）—— 剪掉词干那一截之后不带新内容（没有新指令 / 数 / 方向 / 另一个话题；只提到指令自己的话题不算，
        //   「Kidding about the budget」）⇒ 撤回。
        if let rest = strippingRetractionStems(piece) {
            let restSpaced = LedgerSentenceRules.spacedNormalize(rest)
            let newContent = configHasAffirmativeCommand(rest, excluding: configVetoRanges(rest))
                || !LedgerSentenceRules.amountTokens(in: rest).isEmpty
                || icuHit(directionPiecePattern, restSpaced.trimmingCharacters(in: .whitespaces))
                || !boundedCapabilityKeys(rest).isSubset(of: commandTopic)
                || !mentionedTopics(rest).subtracting(commandThreadTopics).isEmpty
                || mentionsRuntimeName(rest, names: names)
            if !newContent { return .marker }
        }
        if hit(retractionMarkersCJK, compact) || hit(retractionMarkersEN, spaced) { return .marker }
        if AssistantLexiconL10n.cRetractionMarkers.contains(where: { hit($0.pattern, spaced) }) { return .marker }
        // 第 4 轮修补：开玩笑 / 暂缓 / 反问拒绝（六语）。
        if hit(jokingMarkersCJK, compact) || hit(jokingMarkersEN, spaced) || hit(deferralMarkersCJK, compact) || hit(deferralMarkersEN, spaced)
            || hit(rejectionIdiomsCJK, compact) || hit(rejectionIdiomsEN, spaced) { return .marker }
        if (AssistantLexiconL10n.cJokingMarkers + AssistantLexiconL10n.cDeferralMarkers + AssistantLexiconL10n.cRejectionIdioms)
            .contains(where: { hit($0.pattern, spaced) }) { return .marker }
        // 第 4 轮修补：只含否定、不带新指令的一片（碑见上）—— 排在引子前面：「Actually, no.」的 no、「不对」本身就是撤回，⛔ 不只是引子。
        if AssistantCapabilityMatcher.mentionsNegation(piece), !configHasAffirmativeCommand(piece, excluding: configVetoRanges(piece)),
           !negationCorrectsAValue(spaced), !namesAnotherTopic(piece, commandTopic: commandTopic),
           negationPieceIsBare(compact: compact, spaced: spaced, commandText: commandText) {
            return .negation
        }
        if hit(retractionLeadsCJK, compact) || hit(retractionLeadsEN, spaced) { return .lead }
        if AssistantLexiconL10n.cRetractionLeads.contains(where: { hit($0.pattern, spaced) }) { return .lead }
        if hit(retractionKeepsCJK, compact) { return .keep(withLead: true) }   // 中文那一条要求「还是 / 就 / 先」开头 —— 自带转折
        if hit(retractionKeepsEN, spaced) || hit(retractionStaysEN, spaced) { return .keep(withLead: hit(retractionKeepLeadEN, spaced)) }
        if let keep = AssistantLexiconL10n.cRetractionKeeps.first(where: { hit($0.pattern, spaced) }) {
            return .keep(withLead: hit(keep.lead, spaced))
        }
        // 第 4 轮修补：光杆「留着 / keep it」与「保持原样」类也是「留着」那一片（要前面已经有撤回 / 否定 / 引子才算数，见调用方）。
        if hit(retractionBareKeepsCJK, compact) || hit(retractionBareKeepsEN, spaced) || mentionsKeepAsIs(piece) { return .keep(withLead: false) }
        if hit(neutralPiecePattern, spaced) || hit(neutralPiecePatternCJK, compact) || hit(discourseIdiomPiecePatternEN, spaced) { return .neutral }
        if agreeingTailPatterns.contains(where: { hit($0, spaced) }) || agreeingTailPatternsCJK.contains(where: { hit($0, compact) }) { return .neutral }
        // 「别让 … 看见 / so nobody can see」这种目的从句说的就是要遮（P6「把金额糊掉，别让旁边的人看见」）—— 顺着指令，只当填充。
        if hit(AssistantCapabilityMatcher.privacyPurposeClauseCJK, compact) || hit(privacyPurposePieceEN, spaced) { return .neutral }
        // 分不出类的那一片：带内容 ⇒ ⛔ 不算撤回（调用方返回 false）；⭐ 第 5 轮修补 ①：不带内容 ⇒ **存疑**（⛔ 不再当填充）。
        //   点到库里的一个名字（分类 / 卡 / 周期账模板：「上周那几笔记成了交通，实际是**购物**」）也是内容。
        if mentionsRuntimeName(piece, names: names) { return nil }
        //   提到**另一个话题**（话题表六语）也是内容 —— 那是半句禁止 / 另一件事，⛔ 不是存疑。
        if !mentionedTopics(piece).subtracting(commandThreadTopics).isEmpty { return nil }
        return retractionPieceHasContent(piece, compact: compact, spaced: spaced, commandText: commandText) ? nil : .doubt
    }

    /// 剪掉一片里所有的撤回 / 开玩笑词干（第 5 轮修补 ③）；一个词干都没有 ⇒ nil。
    static func strippingRetractionStems(_ piece: String) -> String? {
        var spaced = LedgerSentenceRules.spacedNormalize(piece)
        var hitAny = false
        for pattern in retractionStemPatterns where icuHit(pattern, spaced) {
            hitAny = true
            spaced = spaced.icuReplacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive],
                                                     numbers: .icuDecimal)
        }
        for pattern in retractionStemPatternsCJK where icuHit(pattern, spaced, caseInsensitive: false) {
            hitAny = true
            spaced = spaced.icuReplacingOccurrences(of: pattern, with: " ", options: .regularExpression,
                                                     numbers: .icuDecimal)
        }
        return hitAny ? spaced : nil
    }

    /// 否定片「只含否定」的操作口径（第 4 轮修补）：剪掉否定词、语气 / 引子 / 代词这类虚词、以及指令那几片里出现过的动词（「把语言换成英文，不换了」的换），
    /// 剩下的不超过一个汉字、没有拉丁实词 ⇒ 这一片就是「不 / 别 / no / don't / nicht …」本身。剩下的有实词（「打开分析页就行，不用**选月份**」
    /// 「Active juste le verrouillage, ne **touche** pas au **délai**」「Turn off the budget, **not needed anymore**」）⇒ 那是在说另一件事 / 说理由，⛔ 不算撤回。
    static let negationPieceFunctionWordsLatin: Set<String> = [
        // en
        "no", "not", "don't", "dont", "do", "does", "did", "never", "nope", "nah", "actually", "wait", "maybe", "perhaps", "probably", "really",
        "then", "now", "please", "just", "oh", "ah", "hmm", "so", "well", "or", "and", "but", "it", "that", "this", "them", "again", "at", "all",
        "absolutely", "definitely", "honestly", "sorry", "rather", "thanks", "you", "i", "i'd", "i'll", "id", "ill", "we", "let's", "lets",
        "on", "second", "thought", "thoughts", "reflection", "ok", "okay", "yeah", "better", "after", "mind", "way", "dare", "ha", "haha",
        // fr
        "non", "ne", "n'", "pas", "plus", "jamais", "enfin", "finalement", "bon", "attends", "attendez", "en", "fait", "surtout", "vraiment",
        "peut-être", "peut-etre", "plutôt", "plutot", "alors", "bah", "ben", "merci", "ça", "ca", "le", "la", "les", "l'", "fais", "y",
        // de
        "nein", "nee", "nicht", "doch", "lieber", "ach", "warte", "halt", "also", "nie", "niemals", "eigentlich", "vielleicht", "besser",
        "dann", "mal", "das", "es", "bitte", "danke", "ja", "na",
        // es
        "que", "mejor", "bueno", "espera", "nunca", "jamás", "jamas", "pues", "vale", "quizás", "quizas", "quizá", "quiza", "tal", "vez",
        "ya", "lo", "eso", "mira",
        // pt
        "não", "nao", "afinal", "olha", "bem", "melhor", "se", "calhar", "talvez", "isso", "já", "ja", "pronto",
    ]
    static let negationPieceFunctionCharsCJK: Set<Character> = Set("不别没甭莫勿了吧啦呢的啊呀哦嗯唉哎哈算还是先就再也都我你它这那个可真又对行要用必需好可以成呗嘛哟")

    static func negationPieceIsBare(compact: String, spaced: String, commandText: String) -> Bool {
        let commandCompact = normalize(commandText)
        let commandWords = Set(LedgerSentenceRules.spacedNormalize(commandText).split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init))
        // 中文：剩下的汉字（不在虚字表、不在指令那几片里）至多一个。⚠️「别的 / 别人 / 别处 / 别家」里的「别」⛔ 不是否定 ——
        //   「删掉存钱目标，别删别的」是在限定范围（另一件事），先把它们换成两个实字再数（N-A2 反向哨兵那一句，`SavingsGoalClearFamilyTests`）。
        let scoped = compact.icuReplacingOccurrences(of: #"别(?:的|人|处|家|样)"#, with: "其他", options: .regularExpression)
        let cjkResidue = scoped.filter { ch in
            ch.unicodeScalars.contains(where: { $0.properties.isIdeographic })
                && !negationPieceFunctionCharsCJK.contains(ch) && !commandCompact.contains(ch)
        }
        if cjkResidue.count > 1 { return false }
        // 拉丁：一个实词都不剩（与指令片里的词同词干的算同一个动词）。
        let words = spaced.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
            .filter { !$0.unicodeScalars.contains(where: { $0.properties.isIdeographic }) }   // 汉字那一半上面已经数过
        for word in words where !negationPieceFunctionWordsLatin.contains(word) {
            if commandWords.contains(word) { continue }
            if word.count >= 4, commandWords.contains(where: { $0.count >= 4 && $0.prefix(4) == word.prefix(4) }) { continue }
            return false
        }
        return true
    }

    static let retractionBareKeepsCJK = #"^(?:留着|保留|开着|放着|别动|不动|维持原样|保持原样|保持不变|就这样|照旧)(?:吧|了|它|着吧|着)?$"#
    static let retractionBareKeepsEN = #"^(?:keep|leave)\s+(?:it|them|that|this)(?:\s+(?:on|off|visible|alone|as is|as it is|there|for now|the way it is|the way they are|as they are))?"# + retractionKeepExtentEN + "$"

    /// 「500, not 600」「900 und nicht 850」：否定词后面紧跟一个数 = 纠正一个值，⛔ 不是撤回。
    static func negationCorrectsAValue(_ spaced: String) -> Bool {
        icuHit(#"\b(?:not|no|non|nicht|não|nao)\s+[£$€¥]?\s*\d"#, spaced) || icuHit(#"(?:不是|不)\s*[£$€¥￥]?\s*\d"#, spaced, caseInsensitive: false)
    }

    /// 这一片点着的能力话题与指令那几片的话题（各自连同反面）一个都不重叠 ⇒ 说的是另一件事。指令那几片一个话题都没点 ⇒ 不判「另一件事」（从保守）。
    static func namesAnotherTopic(_ piece: String, commandTopic: Set<String>) -> Bool {
        guard !commandTopic.isEmpty else { return false }
        let keys = boundedCapabilityKeys(piece)
        guard !keys.isEmpty else { return false }
        return keys.isDisjoint(with: commandTopic)
    }

    /// 这一片点着的能力（拉丁字母的标记要过词边界：词首不贴着字母，≤ 4 个字母的短词词尾也不贴着；中文标记照旧按子串）——
    /// 撤回片的「有没有内容 / 是不是另一个话题」两处用（第 5 轮修补）。
    static func boundedCapabilityKeys(_ piece: String) -> Set<String> {
        let lower = Array(piece.lowercased())
        var chars: [Character] = [], startOK: [Bool] = [], endOK: [Bool] = []
        for (i, raw) in lower.enumerated() where !raw.isWhitespace {
            let ch: Character = (raw == "\u{2019}" || raw == "\u{2018}" || raw == "\u{02BC}") ? "'" : (raw == "帐" ? "账" : raw)
            let prev: Character = i > 0 ? lower[i - 1] : " ", next: Character = i + 1 < lower.count ? lower[i + 1] : " "
            chars.append(ch)
            startOK.append(!(prev.isLetter && prev.isASCII))
            endOK.append(!(next.isLetter && next.isASCII))
        }
        let text = String(chars)
        guard text.count == chars.count else { return Set(AssistantCapabilityMatcher.markerOccurrences(in: normalize(piece)).map(\.key)) }
        var out = Set<String>()
        for hit in AssistantCapabilityMatcher.markerOccurrences(in: text) {
            let lo = text.distance(from: text.startIndex, to: hit.range.lowerBound)
            let hi = text.distance(from: text.startIndex, to: hit.range.upperBound)
            guard lo < hi else { continue }
            let latin = text[hit.range].allSatisfy { $0.isASCII && ($0.isLetter || $0 == "'" || $0 == "-") }
            // 口径同能力表本身的拉丁单词命中（`markerHit` 那条碑）：词首必须是词边界；≤ 4 个字母的短词再要一道词尾边界（「regel」⊂「regeln」照旧算）。
            if !latin || (startOK[lo] && (hi - lo > 4 || endOK[hi - 1])) { out.insert(hit.key) }
        }
        return out
    }

    /// 这一片提到的话题（多轮那张六语话题表 `AssistantThreadRules.topics` + 点着的能力所属的话题；拉丁词过词边界，口径同 `boundedCapabilityKeys`）——
    /// 第 5 轮修补：指令之后的一片提到**另一个话题**（「把预算关掉，存钱目标留着」「Turn off the budget, never mind the savings goal」）= 在说另一件事，
    /// ⛔ 不是存疑；只提到指令自己的话题（「Kidding about the budget」）不算新内容。
    /// - Parameter strictLatinEnds: ⭐ 第 8 轮修补（审查第七轮 major A）：长的拉丁标记词尾也要过边界（只容英文的屈折词尾 s / es / ed / d / ing / er / ers）——
    ///   「another command 要落到话题上」那一处用（`commandPieceIsAnchored`）：默认口径下「important」夹着 import 那个话题、「c'est important」被当成落到了话题上。
    static func mentionedTopics(_ piece: String, strictLatinEnds: Bool = false) -> Set<String> {
        var out = Set(boundedCapabilityKeys(piece).compactMap { AssistantThreadRules.topic(forCapability: $0) })
        let compact = normalize(piece)
        let spaced = LedgerSentenceRules.spacedNormalize(piece)
        for entry in AssistantThreadRules.topics {
            for marker in entry.markers {
                let needle = normalize(marker)
                guard !needle.isEmpty else { continue }
                if isLatinMarker(marker) {
                    let letters = needle.filter(\.isLetter).count
                    let tail = letters <= 4 ? #"(?![a-zà-öø-ÿ])"# : (strictLatinEnds ? #"(?:s|es|ed|d|ing|er|ers)?(?![a-zà-öø-ÿ])"# : "")
                    if icuHit(#"(?<![a-zà-öø-ÿ])"# + NSRegularExpression.escapedPattern(for: LedgerSentenceRules.spacedNormalize(marker)) + tail, spaced) {
                        out.insert(entry.topic); break
                    }
                } else if compact.contains(needle) {
                    out.insert(entry.topic); break
                }
            }
        }
        return out
    }

    static func capabilityTopic(_ text: String) -> Set<String> {
        var out = Set<String>()
        for key in AssistantCapabilityMatcher.markerOccurrences(in: normalize(text)).map(\.key) {
            out.insert(key)
            if let other = AssistantCapabilityMatcher.opposite(of: key) { out.insert(other) }
        }
        return out
    }

    private static func retractionPieceHasContent(_ piece: String, compact: String, spaced: String, commandText: String = "") -> Bool {
        if configHasAffirmativeCommand(piece, excluding: []) { return true }
        // ⭐ 第 5 轮修补：拉丁标记要过词边界（「obviously」里夹着 iou ⇒ 第 4 轮把「Kidding, obviously」的 obviously 当成一片有内容的话，整句不算撤回）。
        if !boundedCapabilityKeys(piece).isEmpty { return true }
        if !LedgerSentenceRules.amountTokens(in: piece).isEmpty { return true }
        if icuHit(directionPiecePattern, spaced) || icuHit(directionPiecePatternCJK, compact, caseInsensitive: false) { return true }
        // ⭐ 第 5 轮修补：方向词不只是整片（「I want them back on」「想想还是恢复吧」是改口后的新方向 = 有内容，⛔ 不是存疑；
        //   盲写 dev r4 `bd4-direction-en-11` / `bd4-direction-zh-14`）—— 句尾的 on / off、中文的恢复 / 打开 / 关掉 一类方向动词。
        if pieceEndsWithSwitchDirection(piece, spaced: spaced)
            || icuHit(#"恢复|打开|开回来|开着|重新开|开启|关掉|关上|关回去|关闭"#, compact, caseInsensitive: false) { return true }
        // ⭐ 第 5 轮修补：改账那一档的范围也是内容（「tag them as reimbursable, all the Deliveroo ones」的后半片在说是哪几笔 —— ⛔ 不是存疑）：
        //   时段词、账本行的指代（所有 / 那些 / entries / all my / everything …，`ledgerUnitWords`）、「the X ones」、句中大写的专名（店名 / 人名）。
        if LedgerQueryRules.mentionsPeriodWord(piece) || mentionsAny(ledgerUnitWords, in: piece) { return true }
        if icuHit(#"\b(?:all\s+)?(?:the|my|those|these)\s+\S+\s+ones\b|\ball\s+\S+\s+ones\b"#, spaced) { return true }
        return pieceNamesProperNoun(piece, commandText: commandText)
    }

    /// 句中（⛔ 句首）一个大写起头的拉丁词 = 专名（店名 / 人名）—— 改账那一档的范围（第 5 轮修补，原在 `retractionPieceHasContent` 里）。
    /// ⭐ 第 8 轮修补（审查第七轮 major B：「Lösch das Budget. Mein Fehler.」「… Nur ein Test.」「… War ein Versehen.」「Stell die Währung auf Dollar.
    ///    Mein Fehler.」—— 德语名词一律大写，Fehler / Test / Versehen 被当成专名 = 有内容的一片，存疑兜底整个失效，交模型后模型照样执行被撤回的那一条）：
    ///    **德语片⛔ 走「大写 = 专名」**（这一片或指令那几片带着德语独有的功能词 / 德语的指令动词词干，`speaksGerman`）——
    ///    只认库里的名字（调用方另查 `mentionsRuntimeName`）与「bei / beim + 名字」这种店名形状（`LedgerSentenceRules.latinMerchantPrior`，同一套店名闸）。
    /// ⚠️ 失败方向：德语一片里一个不在库里、也不跟在 bei / beim 后面的真店名（「… Nur Lidl.」）落存疑（多问一句）；⛔ 不会凭它写任何东西。
    static func pieceNamesProperNoun(_ piece: String, commandText: String = "") -> Bool {
        let words = piece.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" })
        let capitalized = words.dropFirst().contains(where: { w in
            guard let first = w.first, first.isUppercase, first.isASCII else { return false }
            return !["I", "I'm", "I've", "I'd", "I'll", "I’m", "I’ve", "I’d", "I’ll"].contains(String(w)) && w.count > 1
                && !w.allSatisfy({ $0.isUppercase })   // 全大写的是缩写 / 语气（LOL / OK），⛔ 不当专名
        })
        guard capitalized else { return false }
        if speaksGerman(piece) || speaksGerman(commandText) {
            return LedgerSentenceRules.latinMerchantPrior(piece, categories: [], amountTokens: []) != nil
        }
        return true
    }

    /// 德语独有的功能词（`AssistantLexiconL10n.cClauseLanguageMarkers` 的德语格减掉 fr / es / pt 三格里也有的：das / des / es / da / du 不算；
    /// 再减掉英文口语里不带撇号的 im（= I'm））。
    private static let germanOnlyMarkers: Set<String> = {
        let others = Set(AssistantLexiconL10n.cClauseLanguageMarkers.fr + AssistantLexiconL10n.cClauseLanguageMarkers.es
                         + AssistantLexiconL10n.cClauseLanguageMarkers.pt + ["im"])
        return Set(AssistantLexiconL10n.cClauseLanguageMarkers.de.filter { !others.contains($0) })
    }()

    /// 这一片是德语：带着德语独有的功能词（mein / nur / ein / war / ich / die …），或者有一个德语的指令动词词干（lösch / stell / schalt …，
    /// `AssistantLexiconL10n.cConfigVetoSyntax` 德语那一格）而这一片没有别的语言的证据跟它打架（英文 / 法 / 西功能词一个都没有）。
    static func speaksGerman(_ piece: String) -> Bool {
        guard !piece.isEmpty else { return false }
        let spaced = LedgerSentenceRules.spacedNormalize(piece)
        let words = spaced.split(whereSeparator: { !($0.isLetter || $0 == "'" || $0 == "-") }).map(String.init)
        if words.contains(where: { germanOnlyMarkers.contains($0) }) { return true }
        guard let german = AssistantLexiconL10n.cConfigVetoSyntax.first(where: { $0.lang == .de }) else { return false }
        let evidence = clauseLanguageEvidence(piece)
        guard evidence.isSubset(of: ["de", "pt"]) else { return false }   // 「das」两门语言都算：德语句子里常常只有它
        return words.contains { icuHit("^(?:" + german.action + ")$", $0) }
    }

    /// 片首就是否定祈使（第 5 轮修补，读者 `isRetractableCommandPiece`）。
    static let pieceStartNegativeImperative = #"^(?:please\s+|just\s+)?(?:don't|dont|do not|never)\b|^(?:请|千万)?(?:别|不要|不用|甭|勿)|^(?:ne|n')\s*[a-zàâçéèêëîïôûùüÿœ'-]+\s+(?:pas|jamais|plus)\b|^no\s+[a-záéíóúñ]+(?:es|as|éis|áis)\b|^(?:não|nao)\s+"#

    /// 指令那一片：没被否定的指令动词（`configHasAffirmativeCommand`），或者「点着一条能力 + 一个动作动词、没有否定」（「Kill the budget」—— 动作表宽于
    /// 指令表），或者带问号、点着一条能力的反问片（「Changing the language?」「取消预算？」）。⚠️ 光杆话题（「预算，不要了」= 不要这个东西，是方向）⛔ 不算。
    /// ⭐ 第 9 轮修补：`gatingForeignStems` 透传给 `configHasAffirmativeCommand`（`false` = 四语词干⛔ 看语言证据，第 7 轮的口径）；两种读法怎么合用见
    ///    `retractionVetoesWholeSentence`。
    private static func isRetractableCommandPiece(_ piece: String, question: Bool, gatingForeignStems: Bool = true) -> Bool {
        // ⭐ 第 5 轮修补：带否定词的一片⛔ 算不上「一条要撤回的肯定指令」（「don't lock immediately, wait a minute」的前半片是宽限的方向，
        //   第 4 轮把它的 lock 当成了指令 —— 存疑兜底之后，后半片就把整句判成了撤回）。被否定的指令走否决那一路（`configVetoes`）。
        //   判「带否定」只看两样（⛔ 不用整句否定词表 —— 英文的 no 会撞上葡语的 no = em + o：「Mexe no orçamento e tu vais ver」）：
        //   这一片里有一段否决（`configVetoRanges`），或者片首就是否定祈使（don't / never / 别 / 不要 / ne … pas / no + 虚拟式 / não）。
        if !question, !configVetoRanges(piece).isEmpty
            || icuHit(pieceStartNegativeImperative, LedgerSentenceRules.spacedNormalize(piece).trimmingCharacters(in: .whitespaces)) {
            return false
        }
        if configHasAffirmativeCommand(piece, excluding: [], gatingForeignStems: gatingForeignStems) { return true }
        let compact = normalize(piece)
        let mentionsCapability = !AssistantCapabilityMatcher.markerOccurrences(in: compact).isEmpty
        guard mentionsCapability else { return false }
        if question { return true }
        guard !AssistantCapabilityMatcher.mentionsNegation(piece) else { return false }
        let words = LedgerSentenceRules.spacedNormalize(piece).split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        // ⭐ 第 5 轮修补：主语起头的陈述片（「I've moved to the States」）⛔ 不是一条指令 —— 动作表收了过去式，没有这道闸，陈述后面的一句评论
        //   会被当成「指令之后的存疑片」。只管下面这条「动作表」的宽路；`configHasAffirmativeCommand` 那条照旧（「I'll turn off the budget」）。
        if let head = words.first, ["i", "i've", "i'm", "i'd", "we", "we've", "we're", "he", "she", "they", "it", "it's", "that's", "everything", "everything's"].contains(head) {
            return false
        }
        if words.contains(where: { icuHit(configActionVerbsEN, $0) }) { return true }
        // 话题 + 光杆方向词也是一条指令（「Budget aus」「budget off」「预算关」）。
        if words.contains(where: { ["on", "off", "aus", "an", "ein", "activé", "désactivé", "activado", "desactivado", "ligado", "desligado"].contains($0) })
            || compact.icuRange(of: #"(?:关|开)(?:掉|了|上|着|吧)?$"#, options: .regularExpression) != nil {
            return true
        }
        if AssistantLexiconL10n.cConfigVetoSyntax.contains(where: { syntax in words.contains { icuHit("^(?:" + syntax.action + ")$", $0) } }) {
            return true
        }
        return configActionVerbsCJK.contains(where: { $0.count >= 2 && compact.contains($0) })
    }

    /// ⭐ 第 5 轮修补 ④：并列连词 + **第二人称**起头的后半句另切一片（「Touch my budget and you're fired」「Rühr das Budget an und du fliegst」
    ///    「Touche au budget et t'es viré」—— 冲着助手说的后果 = 威胁）⇒ 后半片带新内容照旧不算撤回，不带就落存疑。
    ///    ⛔ 不切第一人称（「… and I'll set a new one later」是我自己的打算）。
    static let pronounClauseSplitPattern = #"\s+(?:and\s+(?=(?:you|you're|you'll|you've)\b)|et\s+(?=(?:tu|t')\b)|und\s+(?=du\b)|y\s+(?=(?:tú|tu|te)\b)|e\s+(?=(?:tu|te)\b))"#

    static func splittingAtPronounClause(_ part: String) -> [String] {
        let ns = part as NSString
        guard let regex = try? NSRegularExpression(pattern: pronounClauseSplitPattern, options: [.caseInsensitive]) else { return [part] }
        var out: [String] = [], cursor = 0
        for m in regex.matches(in: part, range: NSRange(location: 0, length: ns.length)) {
            let head = ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)).trimmingCharacters(in: .whitespaces)
            if !head.isEmpty { out.append(head) }
            cursor = m.range.location + m.range.length
        }
        let tail = ns.substring(from: cursor).trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { out.append(tail) }
        return out.isEmpty ? [part] : out
    }

    /// 切片：小句（`LedgerSentenceRules.clauses`）再按破折号 / 省略号切；记下每一片是不是以问号收尾；
    /// 最后一片尾巴上贴着开玩笑的那一截（「Delete my budget jk」「取消预算开玩笑的」）另切成一片。
    /// ⭐ 第 6 轮修补（审查第五轮 major ⑧ ⑶）：**括号 / 方括号 / 花括号 / 星号**包着的一截 ——「Turn off the budget (jk)」「Switch my currency to euros *kidding*」
    ///    「Delete my savings goal [joking]」原来整句是一片（词干前面不是空白、句尾那一截也切不下来），三棵树都没认出撤回，「*kidding*」那句零模型就是单候选直接出卡。
    ///    ⇒ 包着的那一截本身就是撤回（有词干，或者整截是撤回词 / 引子 / 只含否定，`bracketedAsideIsRetraction`）⇒ 换成破折号、另成一片；否则只去掉括号本身、照旧同一片
    ///    （「Turn off the budget (the monthly one)」「Switch the currency to euros (EUR)」是在补充说明，⛔ 切出来会落存疑；「Cancel my budget lol」本来就⛔ 算撤回）。
    static let bracketedAsidePattern = #"[(\[{（【]\s*([^()\[\]{}（）【】]*?)\s*[)\]}）】]|\*+\s*([^*]+?)\s*\*+"#

    /// 包着的那一截本身就是撤回：有词干（`strippingRetractionStems`），或者整截就是一个撤回词 / 引子 / 开玩笑 / 暂缓 / 反问拒绝（六语封闭表，整片锚定），
    /// 或者只含否定（「(not really)」「（算了）」「(doch nicht)」）。
    static func bracketedAsideIsRetraction(_ inner: String) -> Bool {
        if strippingRetractionStems(inner) != nil { return true }
        let compact = normalize(inner)
        let spaced = LedgerSentenceRules.spacedNormalize(inner).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !spaced.isEmpty else { return false }
        if icuHit(retractionMarkersCJK, compact) || icuHit(retractionMarkersEN, spaced) || icuHit(retractionLeadsCJK, compact) || icuHit(retractionLeadsEN, spaced)
            || icuHit(jokingMarkersCJK, compact) || icuHit(jokingMarkersEN, spaced) || icuHit(deferralMarkersCJK, compact) || icuHit(deferralMarkersEN, spaced)
            || icuHit(rejectionIdiomsCJK, compact) || icuHit(rejectionIdiomsEN, spaced) { return true }
        if (AssistantLexiconL10n.cRetractionMarkers + AssistantLexiconL10n.cRetractionLeads + AssistantLexiconL10n.cJokingMarkers
            + AssistantLexiconL10n.cDeferralMarkers + AssistantLexiconL10n.cRejectionIdioms).contains(where: { icuHit($0.pattern, spaced) }) { return true }
        return AssistantCapabilityMatcher.mentionsNegation(inner) && !configHasAffirmativeCommand(inner, excluding: configVetoRanges(inner))
            && negationPieceIsBare(compact: compact, spaced: spaced, commandText: "")
    }

    static func separatingBracketedAsides(_ utterance: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: bracketedAsidePattern) else { return utterance }
        let ns = utterance as NSString
        var out = "", cursor = 0
        for m in regex.matches(in: utterance, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            let innerRange = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
            let inner = innerRange.location != NSNotFound ? ns.substring(with: innerRange) : ""
            // ⭐ 第 7 轮修补：以问号收尾的一截（「(ok?)」「(should I?)」「(or should I keep pounds?)」「（行吗？）」）也另成一片 —— 读者把它当存疑（`bracketedQuestionAsides`）。
            out += (bracketedAsideIsRetraction(inner) || bracketedAsideIsQuestion(inner)) ? " — \(inner) — " : " \(inner) "
            cursor = m.range.location + m.range.length
        }
        out += ns.substring(from: cursor)
        return out
    }

    /// ⭐ 第 7 轮修补（审查第六轮 minor：第 6 轮的括号处理对「不算撤回」的括号只去括号，问号片于是并回指令片 ——「Switch my currency to euros (or should I
    ///    keep pounds?)」「… (should I?)」「(are you sure?)」「(ok?)」「(right?)」「把主币种换成欧元（行吗？）」零模型单候选直接出卡，「Turn the budget off
    ///    (should I?)」「Blur my amounts (should I?)」交模型 —— 第 5 轮它们都是 chips）：**以问号收尾的括号片**是用户在犹豫 / 反问这条指令本身 ⇒ 另成一片、
    ///    当**存疑**（与第 5 轮的落点相同：第一跳 chips、第二跳⛔ 交模型）。⚠️ 失败方向：判多 = 一句真指令多问一句；⛔ 不会凭它写任何东西。
    static func bracketedAsideIsQuestion(_ inner: String) -> Bool {
        let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasSuffix("?") || trimmed.hasSuffix("？")
    }

    /// 这句话里以问号收尾的括号片（归一化、去掉问号），给 `retractionVetoesWholeSentence` 认存疑片用。
    /// ⭐ 第 8 轮修补（审查第七轮 minor D）：括号里只有问号（「(?)」「(??)」「（？）」）⇒ key 是**空串**、照样留着（第 7 轮丢掉了它，整句不算存疑）——
    ///    读者按空串认「括号里只有问号」那一档（碑在 `retractionVetoesWholeSentence`）。
    static func bracketedQuestionAsides(_ utterance: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: bracketedAsidePattern) else { return [] }
        let ns = utterance as NSString
        return regex.matches(in: utterance, range: NSRange(location: 0, length: ns.length)).compactMap { m -> String? in
            let innerRange = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
            guard innerRange.location != NSNotFound else { return nil }
            let inner = ns.substring(with: innerRange)
            guard bracketedAsideIsQuestion(inner) else { return nil }
            return normalize(inner.replacingOccurrences(of: "?", with: "").replacingOccurrences(of: "？", with: ""))
        }
    }

    static func retractionPieces(_ utterance: String) -> [(text: String, question: Bool)] {
        var out: [(text: String, question: Bool)] = []
        var segment = ""
        func flush(question: Bool) {
            let clauses = LedgerSentenceRules.clauses(in: segment)
            for (ci, clause) in clauses.enumerated() {
                let parts = clause.components(separatedBy: CharacterSet(charactersIn: "—–…"))
                    .map { $0.replacingOccurrences(of: "...", with: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-"))) }
                    .filter { !$0.isEmpty }
                    .flatMap(splittingAtPronounClause)
                for (pi, p) in parts.enumerated() {
                    out.append((p, question && ci == clauses.count - 1 && pi == parts.count - 1))
                }
            }
            segment = ""
        }
        for ch in separatingBracketedAsides(utterance) {
            if ch == "?" || ch == "？" { flush(question: true) } else { segment.append(ch) }
        }
        flush(question: false)
        if let last = out.last, out.count >= 1 {
            let spaced = LedgerSentenceRules.spacedNormalize(last.text)
            // ⭐ 第 5 轮修补 ③：贴在指令句尾的那一截按**词干**切（⛔ 不再是整截锚定的几种写法 ——「关掉预算逗你呢」「… just kidding lol」）。
            let tailEN = #"^(.*\S)\s+((?:(?:just|only|i'm|im|i am|it's|its|it was|that was|that's|thats|ha|haha|lol)\s+)*(?:kidding|joking|jk|j/k|psych|a joke|joke|je rigole|je plaisante|je déconne|je deconne|c'est une blague|(?:war\s+)?nur\s+(?:ein\s+)?(?:spaß|spass|witz|scherz)|(?:es|era)\s+(?:una\s+)?broma|de broma|(?:estou|tou|tava|estava)\s+a\s+(?:brincar|gozar)|(?:é|era)\s+brincadeira)\b.*)$"#
            let tailCJK = #"^(.+?)((?:我|是|就是|只是|跟你|和你)?(?:开玩笑|开个玩笑|逗你|骗你|唬你|闹着玩|说着玩|说说而已|当我没说|当我没讲).*)$"#
            let compact = normalize(last.text)
            for (pattern, text) in [(tailEN, spaced), (tailCJK, compact)] {
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                      let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                      let head = Range(m.range(at: 1), in: text), let tail = Range(m.range(at: 2), in: text) else { continue }
                out[out.count - 1] = (String(text[head]), last.question)
                out.append((String(text[tail]), false))
                break
            }
        }
        return out
    }

    /// 说完一条指令又当场撤回（碑见上）。
    /// ⭐⭐ 第 9 轮修补（最终审查第八轮 blocker 的修法：认「被撤回的那条指令」这一步回到第 7 轮口径 —— 认多只会多否决）：「哪一片是那条指令」按**两种读法**
    ///    各认一次 —— 门控的（= 第 8 轮）与不门控的（`gatingForeignStems: false`，= 第 7 轮）—— **任一种读法判成撤回 / 存疑就算**（`retractionVetoes(from:…)`，
    ///    判据原样）。⚠️ 第一跳的主路第 9 轮已换成普适存疑兜底（`configDoubtSignal`：撤回词 / 开玩笑 / 引子 / 只含否定都是信号，⛔ 不再要先认出指令片）——
    ///    审查点名的那一族（「Push all my Uber trips into Transport. Just kidding.」「Ändere alle Marks and Spencer Ausgaben in Lebensmittel. Kleiner Scherz.」
    ///    「Mueve all my Uber trips a Transporte. Es broma.」）由信号那一头接。这里的两种读法只管两处：**零信号**的「指令之后一截没登记、又不带内容的话」那一档存疑
    ///    （`.doubt`：「Ändere alle Just Eat Ausgaben in Restaurant. War nur ein Test.」—— 第 8 轮认不出指令片而放行），与记账那一路（`vetoedConfigCommandOwnsAllAmounts`）
    ///    —— 两种读法取并集 ⇒ 相对第 7 轮与第 8 轮都只会多问。
    ///    ⛔ 只换成不门控的那一种：一片同形词评论排在真指令前面（「It's important. Delete my budget, I'm tired.」的 important = import\w*）时，
    ///    不门控的读法把它当成指令片、真指令成了「信号之前的内容」，后面那截存疑尾巴就不再落 chips（第 8 轮落 chips）。撤回信号之后那几片照旧由第 8 轮的读者判。
    ///    ⚠️ 失败方向：判多 = 一句混说的真指令带一截没内容的尾巴落 chips（多问一句）；⛔ 不会凭它写任何东西。读者 `B097Round9RetractedCommandTests`。
    static func retractionVetoesWholeSentence(_ utterance: String, names: [String] = [], editRoute: Bool = false) -> Bool {
        let pieces = retractionPieces(utterance)
        // ⭐ 第 7 轮修补：以问号收尾的括号片 = 存疑（碑在 `bracketedAsideIsQuestion`）。括号里的逗号会把它再切几片 —— 问号片是最后那一片，按后缀认。
        let questionAsides = bracketedQuestionAsides(utterance)
        // ⭐ 第 8 轮修补（审查第七轮 minor D）：括号里**只有问号**（「Turn off the budget (?)」「Switch my currency to euros (??)」「把存钱目标删了（？）」）——
        //   第 7 轮按「去掉问号之后的那一截」做 key，key 是空串就被丢掉了，问号又贴在指令片上、后面没有片 ⇒ 整句不算存疑，单候选的那句直接出卡。
        //   括号里只有问号 = 用户对这条指令本身打了个问号 ⇒ 同样是存疑（与「(should I?)」同落点）。
        let bareQuestionAside = questionAsides.contains("")
        let gatedFirst = pieces.firstIndex(where: { isRetractableCommandPiece($0.text, question: $0.question) })
        let looseFirst = pieces.firstIndex(where: { isRetractableCommandPiece($0.text, question: $0.question, gatingForeignStems: false) })
        return Set([gatedFirst, looseFirst].compactMap { $0 }).sorted().contains { first in
            retractionVetoes(from: first, pieces: pieces, questionAsides: questionAsides, bareQuestionAside: bareQuestionAside,
                             names: names, editRoute: editRoute)
        }
    }

    /// 从第 `first` 片（那条指令）往后判撤回 / 存疑 —— `retractionVetoesWholeSentence` 两种读法共用，判据原样（第 8 轮）。
    private static func retractionVetoes(from first: Int, pieces: [(text: String, question: Bool)], questionAsides: [String],
                                         bareQuestionAside: Bool, names: [String], editRoute: Bool) -> Bool {
        guard first + 1 < pieces.count || bareQuestionAside else { return false }
        let commandTopic = pieces[...first].reduce(into: Set<String>()) { $0.formUnion(capabilityTopic($1.text)) }
        let commandText = pieces[...first].map(\.text).joined(separator: " ")
        let commandThreadTopics = mentionedTopics(commandText)
        // ⭐⭐ 第 6 轮修补（审查第五轮 major ⑧ ⑴：第 5 轮只要后面有一片「有内容」就立刻判「不算撤回」，哪怕前面已经明说了撤回 ——
        //   「Turn off the budget. Never mind, leave it until January.」「Lösch das Budget. Ach, vergiss es, nächsten Monat vielleicht」「Turn off my budget —
        //   Kidding! Love You!」的最后一片只有时段词 / 大写词，就把整句判回了指令，交模型后模型挑被撤回的 budgetClear；`f0ca9fe3` 上它们是 chips）：
        //   一旦出现了**撤回信号**（撤回词 / 词干 / 否定片 / 引子 / 带引子的留着），之后的一片只有带**一条没被否定的指令**或者**一个值**（金额 / 方向词）
        //   才算改口（`retractionPieceCarriesNewCommand`）；只带时段词 / 大写词 / 库里的名字 / 另一个话题的一片 ⇒ 当存疑，⛔ 不取消否决。
        //   最后一个撤回信号之前的内容一并被撤回（「Turn off the budget, from next month. Kidding!」）；最后一个信号之后又说了新指令 ⇒ 照旧不算撤回
        //   （「Turn off the budget. Never mind, delete the savings goal instead」）。整句没有撤回信号时口径同第 5 轮：有内容的一片 ⇒ 不算撤回
        //   （「Turn the rules off — sorry, I meant the budget」：sorry 只是存疑片、⛔ 不是撤回信号，后面点了另一个话题 = 改口）。
        var sawMarker = false, sawLead = false, sawDoubt = bareQuestionAside
        var signalSeen = false, newCommandSinceSignal = false, contentBeforeSignal = false
        for piece in pieces[(first + 1)...] {
            if piece.question, !questionAsides.isEmpty {
                let key = normalize(piece.text)
                if !key.isEmpty, questionAsides.contains(where: { $0.hasSuffix(key) }) { sawDoubt = true; continue }
            }
            switch retractionPiece(piece.text, commandTopic: commandTopic, commandText: commandText, names: names,
                                   commandThreadTopics: commandThreadTopics) {
            case .marker?, .negation?: sawMarker = true; signalSeen = true; newCommandSinceSignal = false
            case .lead?: sawLead = true; signalSeen = true; newCommandSinceSignal = false
            case .keep(let withLead)?: if withLead { sawLead = true; signalSeen = true; newCommandSinceSignal = false }
            case .neutral?: continue
            case .doubt?: sawDoubt = true
            case nil:
                if !signalSeen { contentBeforeSignal = true; continue }
                if retractionPieceCarriesNewCommand(piece.text, names: names, commandText: commandText, editRoute: editRoute),
                   !retractionPieceRevertsToBefore(piece.text, commandTopic: commandTopic, commandThreadTopics: commandThreadTopics) {
                    newCommandSinceSignal = true
                } else {
                    sawDoubt = true
                }
            }
        }
        if newCommandSinceSignal { return false }
        if contentBeforeSignal && !signalSeen { return false }
        // 引子 + 留着 = 撤回；⭐ 第 5 轮修补：只剩一个引子（「…, actually」「…，等等」）= 在犹豫 ⇒ 存疑（同落点）。光杆「留着」（没有引子）照旧不算。
        return sawMarker || sawDoubt || sawLead
    }

    /// ⭐ 第 6 轮修补（审查第五轮 major ⑧ ⑴）：撤回信号之后的一片**算不算改口**——一条没被否定的指令（`configHasAffirmativeCommand`）、一个值（金额，
    ///    ⛔ 不含日期 / 钟点：till the 25th / until 2027 / bis 15. / 15 号，`retractionPieceHasValue`）、或者方向词（整片是 on / off / 打开 / 关掉 …、句尾的 on / off、
    ///    中文的恢复 / 打开 / 关掉一类方向动词；⛔ 不含「开着」—— 那是留着）。只带时段词 / 大写词 / 库里的名字 / 另一个话题的一片⛔ 算（审查原话：
    ///    「只有时段词或大写词的片落到留着 / 存疑，不再算新指令」）。
    /// ⭐ 第 8 轮修补（审查第七轮 major A：「Turn off the budget. Just kidding, I'm quite happy with it.」的 quite 撞上 es quit\w*、被当成改口）：
    ///    一条没被否定的指令还要**落到东西上**才算改口（`commandPieceIsAnchored`：能力 / 话题 / 值 / 库里的名字 / 账本里的范围）——
    ///    「Never mind, delete the savings goal instead」「Kidding, set it to 500 instead」、改账那一路的「Actually no, delete the Lidl ones」照旧是改口。
    static func retractionPieceCarriesNewCommand(_ piece: String, names: [String] = [], commandText: String = "", editRoute: Bool = false) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(piece).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let compact = normalize(piece)
        if configHasAffirmativeCommand(piece, excluding: configVetoRanges(piece)),
           commandIsAnchored(piece, context: commandText, names: names, editRoute: editRoute) { return true }
        if retractionPieceHasValue(piece) { return true }
        if icuHit(directionPiecePattern, spaced) || icuHit(directionPiecePatternCJK, compact, caseInsensitive: false) { return true }
        if pieceEndsWithSwitchDirection(piece, spaced: spaced)
            || icuHit(#"恢复|打开|开回来|重新开|开启|关掉|关上|关回去|关闭"#, compact, caseInsensitive: false) { return true }
        return false
    }

    /// ⭐ 第 7 轮修补（审查第六轮 minor：「Turn off the budget. Kidding, come on!」「… Jk, carry on.」「… Kidding, game on」「… lol jk, moving on」——
    ///    片尾的 on 是口头语，第 6 轮的「片尾 on / off = 方向词」把它们当成改口、取消了否决，交模型后模型挑被撤回的那一条）：
    ///    片尾的 on / off 只在**前面贴着一个能开关的东西**时才是方向 —— 代词宾语（it / them / that / this / everything / all / both / one / ones）、back、
    ///    开关动词本身（turn / switch / put / flip / toggle / set / leave / keep），或者这一片点着一条能力 / 一个话题（「budget back on」「blur off」）。
    ///    come / carry / game / moving / hold / go / right / so / later / spot on 的前一个词都不在这张封闭表里 ⇒ ⛔ 算方向（读者有护栏：「I want them back on」
    ///    「put it back on」「turn the budget back on」照旧是方向）。⚠️ 「bring it on」是口头语（it 在表里）⇒ 单独排除。
    static let pieceTailSwitchDirectionPattern = #"(?<![\p{L}'])(?:it|them|that|this|those|these|everything|all|both|one|ones|back|turn|turned|switch|switched|put|flip|flipped|toggle|toggled|set|leave|keep|kept)\s+(?:back\s+)?(?:on|off)(?:\s+(?:again|please|instead|now|then))?\s*$"#
    static let pieceTailOnOffPattern = #"\b(?:back\s+)?(?:on|off)(?:\s+(?:again|please|instead|now|then))?\s*$"#

    static func pieceEndsWithSwitchDirection(_ piece: String, spaced: String) -> Bool {
        guard icuHit(pieceTailOnOffPattern, spaced) else { return false }
        if icuHit(#"\bbring\s+it\s+on\b"#, spaced) { return false }
        if icuHit(pieceTailSwitchDirectionPattern, spaced) { return true }
        return !boundedCapabilityKeys(piece).isEmpty || !mentionedTopics(piece).isEmpty
    }

    /// ⭐ 第 6 轮修补（收尾自查，本单元自写探针带模型实跑）：撤回信号之后说「**改回去 / 恢复**」—— 「把预算关了，开玩笑的，开回来吧」「Turn off the budget.
    ///    Kidding, turn it back on.」「Turn off the budget. Kidding, put it back.」—— 方向词 / 指令动词按审查口径算改口 ⇒ 取消否决、交模型，模型（三棵树同落点）
    ///    在中文那句挑的是被撤回的 budgetClear。撤回之后的「回到原样」说的就是「留着」⇒ 只要这一片带**改回去的标记**（back / again / restore · 回来 / 回去 / 恢复 /
    ///    改回 · remets / de nouveau / à nouveau · wieder / zurück · vuelve a / de nuevo · volta a / de novo）、⛔ 不带一个值、⛔ 没点另一个话题 ⇒ 当存疑，不取消否决。
    ///    点了另一个话题（「Actually no, turn the rules back on」）或者带值（「Kidding, put it back to 300」）照旧算改口。
    ///    ⚠️ 只管**撤回信号之后**的那一片：「刚才让你把预算关了，我后悔了，开回来」（盲写 dev r4 `bd4-direction-zh-13`）「I regret switching the budget off earlier,
    ///    put it back on」那一类前面没有撤回信号（「我后悔了」不是撤回词），照旧是一条「开回来」的指令。
    static let retractionRevertMarkers = #"\b(?:back|again|restore|restored)\b|\b(?:remets?|remettez|de nouveau|à nouveau|a nouveau|wieder|zurück|zurueck|vuelve a|vuelvan a|volver a|de nuevo|volta a|voltar a|de novo)\b|回来|回去|恢复|改回|换回|调回|开回|关回"#

    static func retractionPieceRevertsToBefore(_ piece: String, commandTopic: Set<String>, commandThreadTopics: Set<String>) -> Bool {
        let spaced = LedgerSentenceRules.spacedNormalize(piece)
        guard icuHit(retractionRevertMarkers, spaced) else { return false }
        if retractionPieceHasValue(piece) { return false }
        if namesAnotherTopic(piece, commandTopic: commandTopic) { return false }
        // 能力标记按子串再看一遍（「rules」里的 rule 过不了 `boundedCapabilityKeys` 的短词词尾边界）—— 点到指令之外的能力 = 另一件事，照旧算改口。
        if !capabilityTopic(piece).isSubset(of: commandTopic) { return false }
        if !mentionedTopics(piece).subtracting(commandThreadTopics).isEmpty { return false }
        return true
    }

    /// 撤回信号之后的一片带不带**值**（金额）：先剪掉日期 / 钟点（时限介词 + 数、序数、钟点、号 / 日 / 点 / 月 / 年），剩下的再看有没有金额。
    /// ⚠️ 光杆的四位数（「jk, 2000 instead」）⛔ 当年份剪 —— 预算 / 目标的值常常就是 1500 / 2000 这样的数；带时限介词的（until 2027）由第一条剪。
    static let retractionPieceDatePatterns: [String] = [
        #"\b(?:until|till|til|'til|by|from|on|in|before|after|since|through|for)\s+(?:the\s+)?[0-9]{1,4}(?:st|nd|rd|th)?\b"#,
        #"\b[0-9]{1,2}(?:st|nd|rd|th|er|e|ème|eme|º|ª)\b|\b[0-9]{1,2}\s*(?:am|pm|h)\b|\b[0-9]{1,2}:[0-9]{2}\b"#,
        #"\b(?:jusqu'(?:à|au|aux|a)|avant|après|apres|depuis|dès|des|le)\s+(?:le\s+)?[0-9]{1,4}\b"#,
        #"\b(?:bis|ab|vor|nach|seit|am|zum)\s+(?:zum\s+)?[0-9]{1,4}\.?"#,
        #"\b(?:hasta|desde|antes del?|después del?|despues del?|el)\s+(?:el\s+)?(?:d[ií]a\s+)?[0-9]{1,4}\b"#,
        #"\b(?:até|ate|desde|antes de|depois de|no|dia|ao)\s+(?:dia\s+)?[0-9]{1,4}\b"#,
        #"[0-9一二两三四五六七八九十]+\s*(?:号|日|点|月|年|周|天)"#,
    ]

    static func retractionPieceHasValue(_ piece: String) -> Bool {
        var spaced = LedgerSentenceRules.spacedNormalize(piece)
        for pattern in retractionPieceDatePatterns {
            spaced = spaced.icuReplacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive],
                                                     numbers: .icuDecimal)
        }
        return !LedgerSentenceRules.amountTokens(in: spaced).isEmpty
    }

    /// 第二跳：被否决的能力（口径碑在 `ConfigVeto` 上面的「② 第二跳」）。
    /// 压在动词上 = 标记的一次命中与被否定的那个动词重叠（不带 `.*` 的整条；带 `.*` 的看头尾两截 ——「存钱目标别删了，改成 3000」里
    /// `存钱目标.*改成` 中间夹着「别删了」，⛔ 不因此拿掉）。
    static func vetoedCapabilityKeys(_ utterance: String) -> Set<String> {
        let vetoes = configVetoes(utterance)
        guard !vetoes.isEmpty else { return [] }
        let text = normalize(utterance)
        let verbs = vetoes.flatMap(\.verbs)
        // ⭐ 第 8 轮修补（审查第七轮 major A）：「整句被否决」与第一跳同一个口径（另有一条指令要落到东西上，`configHasAnchoredAffirmativeCommand`）。
        let whole = !configHasAnchoredAffirmativeCommand(utterance, excluding: vetoes.map(\.span))
        var out = Set<String>()
        for entry in AssistantCapabilityMatcher.table where !out.contains(entry.key) {
            if entry.markers.contains(where: { markerPressesOnVerb(normalize($0), text: text, verbs: verbs) }) {
                out.insert(entry.key)
            }
        }
        if whole {
            let clauses = vetoes.filter { !$0.clears }.map(\.clause)
            if !clauses.isEmpty {
                for hit in AssistantCapabilityMatcher.markerOccurrences(in: text)
                where clauses.contains(where: { $0.overlaps(hit.range) }) {
                    out.insert(hit.key)
                }
            }
        }
        return out
    }

    /// 这条标记（已 `normalize`）在 `text` 里有没有一处命中压在 `verbs` 的某一段上（口径见 `vetoedCapabilityKeys`）。
    static func markerPressesOnVerb(_ needle: String, text: String, verbs: [Range<String.Index>]) -> Bool {
        guard !needle.isEmpty else { return false }
        func pressesOnVerb(_ range: Range<String.Index>) -> Bool { verbs.contains { $0.overlaps(range) } }
        guard let star = needle.range(of: ".*") else {
            var cursor = text.startIndex
            while let hit = text.range(of: needle, range: cursor..<text.endIndex) {
                if pressesOnVerb(hit) { return true }
                cursor = hit.upperBound
            }
            return false
        }
        let head = String(needle[needle.startIndex..<star.lowerBound])
        let tail = String(needle[star.upperBound...])
        guard !head.isEmpty, !tail.isEmpty else { return false }
        var cursor = text.startIndex
        while let headHit = text.range(of: head, range: cursor..<text.endIndex) {
            if let tailHit = text.range(of: tail, range: headHit.upperBound..<text.endIndex),
               pressesOnVerb(headHit) || pressesOnVerb(tailHit) {
                return true
            }
            cursor = headHit.upperBound
        }
        return false
    }

    /// 这个词在 `text`（`normalize` 之后的原话）里有没有一处**不起在**否决那几段里（模板族那一路用，碑在 `templateCandidates`）。
    static func hitOutsideVetoes(_ word: String, text: String, vetoes: [Range<String.Index>]) -> Bool {
        let needle = normalize(word)
        guard !needle.isEmpty else { return false }
        var cursor = text.startIndex
        while let hit = text.range(of: needle, range: cursor..<text.endIndex) {
            if !vetoes.contains(where: { $0.contains(hit.lowerBound) }) { return true }
            cursor = hit.upperBound
        }
        return false
    }

    /// ⭐ B097 ⑧ 第一跳收口（碑在 `ConfigVeto` 上面）：落配 / 改动词、而这句话只是在说「别做那件事」⇒ `.unclear`（chips，问一句）。
    /// ⭐ 同日推广到**改动词**（new-findings NF-2）：「别删掉上个月星巴克的账」「don't delete my Tesco entries from last month」
    ///    04e0da2c 零模型落 `edit/<batch-action>` 一张批量删除；审查修补后同一份句法判据也认「Don't move my Tesco entries to Groceries」
    ///    「不要把星巴克那几笔标成报销」（第二稿的动词表没有 move / mark / 标成）。句里另有一个没被否定的指令
    ///    （「上周星巴克那几笔不用改分类，直接删掉」）照旧改动词。
    /// ⚠️ 只管配 / 改两档：记动词上的否定（「不要记 30」）不在这里（new-findings NF-2 写了归属）。
    /// ⭐ 第三轮审查修补（2026-10-20；审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-espt` 组 与带模型 `m4`）：**记动词**上也收一档 —— 西葡的预算句带着金额
    ///    （「Não aumentes o orçamento para 3000 €」「Não mudes o orçamento para 3000 €」「No subas el presupuesto a 3000 €」）第一跳的先验是
    ///    `log/<amount>`，04e0da2c 起就落一张**同额的支出草稿**（店名「Não aumentes o orçamento」、金额 3000）—— 一句被否定的设置指令变成一笔账。
    ///    ⇒ 句子是一次被否决的配置指令、而且**句里每一个带金额的小句本身都是被否决的配置小句**（`vetoedConfigCommandOwnsAllAmounts`）⇒ `.unclear`。
    ///    「Não gastes mais do orçamento, café 3 €」的 3 € 在另一个小句里（那是一笔咖啡）⇒ 照旧记账。⚠️ 失败方向：判多 = 一笔账多问一句；⛔ 不会凭它写任何东西。
    ///    肯定句「Sube el presupuesto a 3000 €」同样落 log 是第一跳四语词表的事（new-findings NF-25，⛔ 不在这里补）。
    static func vetoedConfigLanding(_ route: AssistantRoute, utterance: String, names: [String] = []) -> AssistantRoute {
        guard case .verb(let verb) = route else { return route }
        if verb == .log,
           LedgerSentenceRules.logRequestIsWithdrawn(utterance)
            || LedgerSentenceRules.nonTransactionAmountNeedsClarification(utterance)
            // ⭐ v29 进账安全网（碑在 `LedgerSentenceRules.moneyInCuePatterns`）：只把 log 换成 unclear，`prior(_:)` 不动。
            || LedgerSentenceRules.moneyInNeedsClarification(utterance) { return .unclear }
        if verb == .configure || verb == .edit {
            return configCommandIsVetoed(utterance, names: names, editRoute: verb == .edit) ? .unclear : route
        }
        if verb == .log, vetoedConfigCommandOwnsAllAmounts(utterance) { return .unclear }
        return route
    }

    /// 句里每一个带金额的小句都是被否决的配置小句（被否决、而且点着一条能力）—— 碑在 `vetoedConfigLanding`。
    static func vetoedConfigCommandOwnsAllAmounts(_ utterance: String) -> Bool {
        // ⭐ 第 4 轮修补（审查 major ⑧「被撤回 / 禁止的指令不得落正向命令卡」）：整句被**撤回 / 禁止**（不靠否定词句法，`vetoedCapabilityKeys`
        //   因此是空的）、而每一个带金额的小句都点着一条能力（「Aumenta o orçamento para 3000 €, é brincadeira」—— 西葡预算动词第一跳落 log，NF-25）
        //   ⇒ 那个数是被撤回的那条设置自己的值 ⇒ `.unclear`。「Café 3 €, é brincadeira」没有一条指令片 ⇒ 不算撤回，照旧记账。
        if configDoubtSignal(utterance) != nil || prohibitionVetoesWholeSentence(utterance) || retractionVetoesWholeSentence(utterance) {
            let withAmount = LedgerSentenceRules.clauses(in: utterance).filter { !LedgerSentenceRules.amountTokens(in: $0).isEmpty }
            if !withAmount.isEmpty,
               withAmount.allSatisfy({ !AssistantCapabilityMatcher.markerOccurrences(in: normalize($0)).isEmpty }) {
                return true
            }
        }
        guard configCommandIsVetoed(utterance), !vetoedCapabilityKeys(utterance).isEmpty else { return false }
        let withAmount = LedgerSentenceRules.clauses(in: utterance).filter { !LedgerSentenceRules.amountTokens(in: $0).isEmpty }
        guard !withAmount.isEmpty else { return false }
        return withAmount.allSatisfy { configCommandIsVetoed($0) && !vetoedCapabilityKeys($0).isEmpty }
    }

    /// 新建目标的动作和对象共同证明这是既有目标额设置，不是存入或消费。
    /// 只识别受支持的 savingsGoalSet；名字与有效日期不因此变成新增配置字段。
    static func hasSavingsGoalSetCommandShape(_ utterance: String) -> Bool {
        let text = LedgerSentenceRules.spacedNormalize(utterance)
        let patterns = [
            #"\bcreate\s+(?:(?:a|the|my)\s+)?savings?\s+goal\b"#,
            #"\bcriar\s+(?:(?:a|uma|minha)\s+)?meta\b"#,
        ]
        return hasMoneyAmount(utterance) && patterns.contains { icuHit($0, text) }
    }

    /// 现有设置只存一个全局目标额，不能用它冒充用户请求的有名称目标。
    static func namesUnsupportedSavingsGoal(_ utterance: String) -> Bool {
        guard hasSavingsGoalSetCommandShape(utterance) else { return false }
        return LedgerSentenceRules.clauses(in: LedgerSentenceRules.spacedNormalize(utterance)).contains { clause in
            icuHit(#"\b(?:savings?\s+goal|meta)\b(?:.*?\b(?:called|named)\b|\s+[«“\"'])"#, clause)
        }
    }

    /// 先验。⭐ AW3.1 B：外面包一层 —— 带闸的删 / 改形状被闸挡下、底下那一层又落记账（或没有先验）⇒ `(.configure, "<gated-command>")`
    ///   （碑在 `gatedEntryCommandBareSentence`）。`decideWithEvidence` 把它落成去掉金额那一句的路（配置或问一句）；Siri 那条通道
    ///   （`LogSentenceIntent.requiresAssistant`）读到非记账先验就交给助手，⛔ 不再自己起一张可确认的草稿。
    static func prior(_ utterance: String) -> (verb: AssistantVerb, marker: String)? {
        let hit = priorBelowGatedCommand(utterance)
        if hit == nil || hit?.verb == .log, gatedEntryCommandBareSentence(utterance) != nil {
            return (.configure, gatedCommandMarker)
        }
        return hit
    }

    private static func priorBelowGatedCommand(_ utterance: String) -> (verb: AssistantVerb, marker: String)? {
        // 否定的管理命令有时被问句头抢成查询；仍须进入同一个整句存疑守卫。
        if configDoubtSignal(utterance) != nil,
           !AssistantCapabilityMatcher.markerCandidates(for: utterance).isEmpty,
           configHasAffirmativeCommand(utterance, excluding: [], gatingForeignStems: false) { return (.configure, "<doubtful-management-command>") }
        if LedgerSentenceRules.monthPeriodChangeIsExpensePurpose(utterance) { return (.log, "<expense-setting-purpose>") }
        if LedgerSentenceRules.monthPeriodOwnsDateTarget(utterance) { return (.configure, "<month-period-target>") }
        if amountAmendmentInPeriod(utterance) { return (.edit, "<period-amount-amendment>") }
        if refundFactUsesLogBoundary(utterance) { return (.log, "<refund-fact>") }
        if hasConfigurationStateQuestion(utterance) { return (.configure, "<configuration-state-question>") }
        if LedgerSentenceRules.dateEditRequest(utterance) { return (.edit, "<date-edit>") }
        if let refusal = LedgerQueryRules.unavailableDimensionQuestion(utterance) {
            return (.query, refusal.rawValue)
        }
        let text = normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        var best: (verb: AssistantVerb, marker: String, length: Int)?
        // ⭐ 2026-09-05：先把全部命中收齐（两条新规则要看「同时命中了什么」）：
        //  · teach 命中即定案的**第二个例外**：别的动词有一个**更长**的标记把这个 teach 标记
        //    整个包在里面（「这个月钱都花在哪些分类了」：query 的「花在哪」⊃ teach 的「在哪」）——
        //    那一句不是在问路，是在问数；
        //  · **问句压过记账动词**：query 与 log 同时命中时一律 query（「how much have I put aside
        //    this year」：`put aside`(8) 按长度压过 `how much`(7) ⇒ 一句问数被答成一张没金额的
        //    草稿卡反问「多少钱」）。一句带「多少 / how much」的话几乎不可能是在记一笔。
        var queryHit: (marker: String, length: Int)?
        var hits: [(verb: AssistantVerb, needle: String)] = []
        // B069 VR-11：问句形状只在「清掉存钱目标」那一族命中时才算（`isSavingsGoalClearMarker` 的碑）。
        // ⭐ N-A2（2026-10-14）：同一族再加**否定 / 正反问**否决（碑在 `savingsGoalClearVetoShapesCJK`）——
        //   「别删掉存钱目标」「别把存钱目标删了」「don't delete my savings goal」修前命中表里的字面量（删掉存钱目标 /
        //   存钱目标删了 / delete my savings goal）⇒ configure。族里另收 R-I 的方向词「取消」，但只在句子点名存钱目标时
        //   （「千万别取消存钱目标」「存钱目标不取消了」修前落 configure / 取消 ⇒ 第二跳候选首位 savingsGoalClear）；
        //   别的话题上的「别取消 …」不在本族射程（README 已知射程边界）。
        var questionShaped: Bool?
        var clearVetoed: Bool?
        func savingsGoalClearSilenced(_ verb: AssistantVerb, _ needle: String) -> Bool {
            guard verb == .configure,
                  Self.isSavingsGoalClearMarker(needle) || (needle == "取消" && text.contains("存钱目标")) else { return false }
            if questionShaped == nil { questionShaped = hasQuestionShape(utterance) }
            if questionShaped == true { return true }
            if clearVetoed == nil { clearVetoed = Self.savingsGoalClearIsVetoed(utterance) }
            return clearVetoed == true
        }
        for entry in verbMarkers {
            for marker in entry.markers where markerHit(marker, normalizedText: text, spacedText: spaced) {
                let needle = normalize(marker)
                // B069 VR-11：被否定的「存了」不算命中（与下面投票那一圈同一条，碑在 `savedIsNegatedEverywhere`）；
                //   问句里的「清掉存钱目标」同样不算（碑在 `isSavingsGoalClearMarker`）。
                if entry.verb == .log, needle == "存了", Self.savedIsNegatedEverywhere(text) { continue }
                if savingsGoalClearSilenced(entry.verb, needle) { continue }
                hits.append((entry.verb, needle))
                if entry.verb == .query, queryHit == nil || needle.count > queryHit!.length {
                    queryHit = (marker, needle.count)
                }
            }
        }
        for entry in verbMarkers {
            for marker in entry.markers {
                let needle = normalize(marker)
                guard markerHit(marker, normalizedText: text, spacedText: spaced) else { continue }
                // ⭐ 2026-09-08 盲写 dev（prior-steals）：报销差额那一族（「只报了 / only paid back …」）是**改一个数**的说法 ——
                //    后面没有跟着一个数时它只是解释（「掏了八十六块五，医保只报了一点点」），不是一次改账；
                //    让它不投票，句子照旧落到金额句式。碑在 `shortfallMarkers`。
                if entry.verb == .edit, Self.shortfallMarkers.contains(needle), !Self.numberFollows(marker, in: utterance) { continue }
                // ⭐ B069 VR-11：「不存了 / 别再存了」里的「存了」说的是**不存**，⛔ 不投记账票（碑在 `savedIsNegatedEverywhere`）；
                //   问句里的「清掉存钱目标」也不投（碑在 `isSavingsGoalClearMarker`）。
                if entry.verb == .log, needle == "存了", Self.savedIsNegatedEverywhere(text) { continue }
                if savingsGoalClearSilenced(entry.verb, needle) { continue }
                if entry.verb == .teach,
                   hits.contains(where: { $0.verb != .teach && $0.needle.count > needle.count && $0.needle.contains(needle) }) {
                    continue   // 被更长的别族标记吞并（碑在上面）
                }
                // ⭐ teach 命中即定案（理由见上面那段碑）。
                if entry.verb == .teach {
                    // ⭐⭐ **命中即定案的唯一例外**（2026-09-01 波 1 收尾修，B1-02）。
                    //
                    // 中文「X 是什么」是**两条路**：「解释一下 X」（教）与「X 现在设成什么」
                    // （读设置），而这一族收着裸的「是什么」⇒ 蓝图 §3 B1-02 自己的门面句
                    // 「主币种是什么」100% 落 teach，屏幕上出来一张
                    // 「设置 → 记账方式 →「主要币种」」的问路卡，而用户问的是**那个值**。
                    // 本机实跑（零模型）：「币种是什么」「主币种是什么」「语言是什么」
                    // 「现在用的币种是什么」四句 `route=teach prior=teach/是什么`。
                    //
                    // ⚠️ 评测台十轮没红，因为洞在**两张表的接缝**上：P6 直接调
                    //   `pickCapability`（跳过动词闸）所以 `read-currency` 一直是绿的，
                    //   而 P5 的动词语料里一句「是什么」的读设置句都没有。
                    // ⭐ 英文半边靠**所有格**分开（`what is a` vs `what is my`，碑在
                    //   `verbTeach` 上）；中文没有所有格 ⇒ 判据只能是「**话题词是不是
                    //   一块设置**」，而那正是 `AssistantCapabilityMatcher` 的
                    //   `settingsRead` 行（每条标记都是「话题词 + 疑问词」）——
                    //   ⛔ 别在这里另写一份「这是不是在问设置」。
                    // ⛔ 别把 teach 改成「纯长度」：R-H 实测当场红两条问路句（碑在上面）。
                    // ⛔ 别删/收窄裸的「是什么」：「周期账是什么」「储值卡是什么」的话题词
                    //   都是 configure 的标记，删了它们会被答成一张改设置的确认卡
                    //   （排序理由①的原话）。实跑对照：「周期账是什么」的
                    //   `candidates.first` 是 `recurringAdd` ⇒ 照旧判 teach ✓；
                    //   「币种是什么意思」先命中排在前面的「什么意思」⇒ 照旧判 teach ✓。
                    if Self.teachAmbiguousZh.contains(needle),
                       AssistantCapabilityMatcher.candidates(for: utterance).first
                        == AssistantCapabilityMatcher.readKey {
                        return (.configure, "<settingsRead>")
                    }
                    // ⭐ 2026-09-07 blind-dev：同一对歧义词的**第三条路** ——「上次去星巴克是什么时候」
                    //   「我上回去伊藤是啥子时候」里「是什么 / 是啥」是「是什么时候」的前半截，问的是
                    //   **最近一笔的日期**（查），不是问路也不是读设置。实跑（补之前）：两句 prior=teach/是什么、
                    //   teach/是啥 ⇒ 闸开了也落一张「目录里没找到」的问路卡。
                    //   判据是结构（`hasLastOccurrenceShape`：第二跳的「上次」标记 ∧ 问时间的词），
                    //   ⛔ 不是往 query 表里塞裸的「是什么时候」—— 那三个字在「账期是什么时候」（读设置）
                    //   下同样成立（红线⑤）。⚠️ 只对这两个歧义词让路：「怎么」「在哪」照旧命中即定案。
                    if Self.teachAmbiguousZh.contains(needle), hasLastOccurrenceShape(utterance) {
                        return (.query, "<last-when>")
                    }
                    return (entry.verb, marker)
                }
                // ⚠️ **严格大于**才替换 —— 于是同长时留下的永远是先遇到的那个，
                //    而遍历顺序就是表序（外层按 `verbMarkers`、内层按每族的标记顺序）。
                guard best == nil || needle.count > best!.length else { continue }
                best = (entry.verb, marker, needle.count)
            }
        }
        // ⭐ v28：删 / 改「已经记下的那一笔」的指令（碑在 `entryCommand`）—— 只接记账 / 配置 / 空先验（`<amount>` 兜底就是 NF-v27-1 的病灶）；
        //   问句（query 标记）、教（上面已定案）、改动词真标记照旧。否定 / 问句 / 撤回在 `decideWithEvidence` 落 unclear（`vetoedEntryCommandLanding`）。
        if queryHit == nil, best == nil || best!.verb == .log || best!.verb == .configure, entryCommand(utterance) != nil {
            return (.edit, "<entry-command>")
        }
        // ⭐ v28：门 A（人把欠我的钱还了 / 报销只回来一部分）里没有改动词真标记的那几种说法（碑在 `doorARepaymentShape`）。
        if queryHit == nil, best == nil || best!.verb == .log || best!.verb == .configure, doorARepaymentShape(utterance) {
            return (.edit, "<repayment>")
        }
        // 教学与查询仍由原标记优先；目标额只接过记账或金额兜底这一侧。
        if hasSavingsGoalSetCommandShape(utterance), queryHit == nil,
           best == nil || best?.verb == .log || best?.verb == .configure {
            return (.configure, "<savings-goal-set>")
        }
        if declaredExpenseTotal(utterance), hits.allSatisfy({ $0.verb == .log || $0.verb == .query }) {
            return (.log, "<declared-expense-total>")
        }
        if let best {
            if best.verb == .log, let queryHit { return (.query, queryHit.marker) }   // 问句压过记账
            // ⭐ 2026-09-08：**是非问压过记账**（上一行的另一半）：句尾「吗 / 么 / 没 / 没有」、「是不是 / 有没有」、
            //    英文句首助动词（did / have / has / am / is / are / do / does / was / were）——「房租付了吗」
            //    「have I paid the rent」此前先验 log/付了、log/paid ⇒ 一张草稿卡。碑在 `hasPolarQuestionShape`。
            if best.verb == .log, hasPolarQuestionShape(utterance) { return (.query, "<polar-question>") }
            // 「以后 / from now on …」= 立规则（configure），⛔ 不管它长成批量句（「以后星巴克都改成餐饮」
            //    里 edit 的「都改成」(3) 会压过 configure 的「改成」(2)）。
            if best.verb == .edit || best.verb == .log, mentionsFutureRule(utterance) {
                return (.configure, "<future-rule>")   // 「以后默认用欧元记账」也是一句改设置
            }
            // ⭐ 2026-09-08：周期词在**对比 / 吐槽框架**里、或这一笔**已经划走**时不是在立周期账
            //    （「方代扣了8653.2 每个月都肉疼」「rent went out today 1200 same as every month」）—— 碑在 `recurrenceIsBackground`。
            if best.verb == .log || (best.verb == .edit && !mentionsAny(ledgerUnitWords, in: utterance)),
               mentionsRecurrence(utterance), !recurrenceIsBackground(utterance) {
                return (.configure, "<recurring>")   // 「网课订阅 每月 30 帮我记成固定的」
            }
            // ⭐ 2026-09-08 盲写 dev（prior-steals）：**裸话题词**（预算 / 分类 / 订阅 / budget / category / subscription /
            //    billing period …）是名词不是动作 —— 它只在句子里**没有别的形状**时才算改设置。碑在 `configureTopicNouns`。
            if best.verb == .configure, Self.onlyTopicNounsHit(hits) {
                let topic = normalize(best.marker)
                let amountTopic = Self.amountTopicNouns.contains(topic)
                let money = Self.hasMoneyAmount(utterance)
                // ⓪ 话题词只是修饰、句里另有**记账动词 + 钱数**（「预算内买了双鞋 300」「发薪日那天花了 200」）⇒ 记一笔
                //    （此前「预算」(2) 与「买了」(2) 平局按表序判给 configure ⇒ 一句记账被摆成「预算改成 300」的写入卡）。
                //    ⛔⛔ 2026-09-08 对抗验伪加**位置形状**：只在「话题词 < 记账动词 < 钱数」（定语式）时改判 log。
                //    钱数出现在记账动词**之前**的（「把预算调到 3000 因为买了车」「raise my budget to 3000, I spent too much」）
                //    是设值 + 一句解释，实测 15 句这一形状全部被前一版判成一张 3000 的支出草稿 —— 一律照旧 configure。
                //    再加一道：话题词（及其贴身动词）后面直接跟着一个数（「预算 3000」「budget to 2000」）也不动。
                if money, let logHit = hits.first(where: { $0.verb == .log }),
                   Self.topicPrecedesLogVerbAndAmount(utterance, topic: topic, logNeedle: logHit.needle) {
                    return (.log, logHit.needle)
                }
                // ① 问句形状 ⇒ 查：「这个月超预算了吗」「am I over budget」「上个月按分类看一下」
                //    「how much did I spend on subscriptions」（此前 `subscription`(12) 按长度压过 `how much`(7)）。
                //    ⚠️ 只有**账本侧**的话题词（预算 / 分类 / 订阅）认所有问句形状；设置侧的（app 锁 / 账期 / 语言 …）
                //    只认查动词的标记（how much / 多少）——「is app lock on?」「when does my billing period start」是读设置，
                //    照旧归 configure（`settingsRead` 那一行去接）。
                //    ⚠️ 读设置那一族先让路（「which currency is it in」是 `settingsRead`，⛔ 别在这里另写一份判据）；
                //    ⚠️ 带着一个钱数的预算句（「预算 3000 可以吗」）不算 —— 那是带语气词的设值。
                let asksAboutLedger = Self.ledgerFacingTopicNouns.contains(topic)
                    ? (hasQuestionShape(utterance) && !(amountTopic && money))
                    : Self.hasQueryMarker(utterance)
                if Self.hasBudgetStateFrame(utterance) || asksAboutLedger {
                    if AssistantCapabilityMatcher.candidates(for: utterance).first == AssistantCapabilityMatcher.readKey {
                        return (.configure, "<settingsRead>")
                    }
                    return (.query, "<topic-question>")
                }
                // ② 「发薪 / payday」既是设置话题也是**收入事件** —— 跟着一个钱数（不是「25 号 / the 25th」）时是在报收入
                //    ⇒ 记动词那一跳（`LedgerSentenceRules.refusal` 的 `.income` 礼貌拒掉），⛔ 不是一张改账期的卡
                //    （「payday 🙌 2130 in fae the nhs」此前落 `monthPeriodSet`，账期起始日被填成 21）。
                if Self.incomeEventTopicNouns.contains(topic), Self.hasMoneyAmount(utterance) {
                    return (.log, "<income-event>")
                }
                // ③ 范围词 + 话题词在**目标位**（「saas那些全归订阅」「put all the software ones under subscriptions」）
                //    ⇒ 一批账改分类，⛔ 不是建一条订阅。「以后…」照旧是规则。
                if Self.topicInTargetPosition(utterance, topic: topic), mentionsBatchScope(utterance), !mentionsFutureRule(utterance) {
                    return (.edit, "<topic-batch>")
                }
            }
            // ⭐ 发薪 / payday 既是 configure 的话题词（账期起始日）又是收入拒绝档的词（2026-09-07 盲写 dev 批）：
            //    「payday 🙌 2130 in fae the nhs」「发薪 5000」本机实跑 prior=configure/payday|发薪 ⇒ 落 `monthPeriodSet`
            //    （带模型时 delta monthPeriodDay=21 —— 从 2130 里掰出来的一个用户没说过的数），而记动词那一跳的
            //    `.income` 拒绝根本轮不到。判据是**形状**：话题词是发薪 ∧ 句里有一个不像日子的钱数 ∧ 没有改账期的说法
            //    ⇒ 这句在说「钱到了」，交给记动词让它按 `.income` 拒（三道闸逐条写在 `announcesPay` 上）。
            if best.verb == .configure, payNounConfigureMarkers.contains(normalize(best.marker)),
               announcesPay(utterance) {
                return (.log, "<income>")
            }
            // ⭐ 通用改动词（改成 / 换成 / 打开 / 关掉 …）本身分不出「改设置」还是「改一批账」还是
            //    「记一笔」—— 它们在 configure 表里只为兜住「预算改成 2000」这类**带话题词**的句子。
            //    两条结构判据（2026-09-05 审计语料实跑打出来的）：
            //    · 句里有**范围词 / 时段词**（所有 / 全部 / 这些 / 上个月 / all my / every …）⇒ 那是一批账
            //      （「上个月所有 Tesco 改成日用」是 P8 的门面句，正门进来此前被判成改设置）；
            //      ⚠️ 例外：「以后 / from now on」= 立规则，仍归 configure；
            //    · 句里有「数字 ∧ 消费活动词」⇒ 那是记一笔（「打开美团点了个外卖 35」）。
            if best.verb == .configure, genericConfigureVerbs.contains(normalize(best.marker)) {
                if hasSpendingActivityShape(utterance) { return (.log, "<activity>") }
                if mentionsBatchScope(utterance), !mentionsFutureRule(utterance),
                   AssistantDeltaSchema.navigationFacePrior(utterance) == nil {   // 「打开这个月的回顾」是换页
                    return (.edit, "<batch-scope>")
                }
            }
            return (best.verb, best.marker)
        }
        // 有周期词的句子先于金额句式：「每月 1 号房租 2000」是一条周期账，不是记一笔。
        // ⭐ 2026-09-08 盲写 dev（prior-steals）：**纠错形状**「否定 + 第二个数」——「that last one wis 3.60 no 360」
        //    「36 不对，是 3.6」只出现在改一笔金额的句子里；此前两个数落成 `<amount>` ⇒ `multipleAmounts` 误拒。
        //    ⚠️ 它是**形状哨兵**（尖括号）：`AssistantThreadRules.namesAnotherVerb` 不把它当新话题 —— 草稿卡上
        //    「that one should be 4.50 not 45」照旧是填这张卡（§7.5 那条裁定一字不动）。碑在 `hasCorrectionShape`。
        if hasCorrectionShape(utterance) { return (.edit, "<correction>") }
        // ⭐ 同批：**限额形状**（「只准我花 / 只能花 / 不能超过 / limit me to / keep me under … + 钱数」）= 设预算
        //    （「一个月只准我花三千块」此前落成一张 3000 的支出草稿）。排在周期词兜底前面：「每个月只能花 3000」是预算不是周期账。
        if hasBudgetLimitShape(utterance) { return (.configure, "<budget-limit>") }
        if mentionsRecurrence(utterance), !recurrenceIsBackground(utterance) { return (.configure, "<recurring>") }
        // ⭐ B069 VR-11 第二稿：「存钱目标」与清除动作隔着几个字（碑在 `hasSavingsGoalClearShape`）。只在兜底段看 ——
        //    一个真标记都没命中时才轮到它（「存钱目标怎么删」照旧 teach、连写的「存钱目标删掉」照旧走表）。
        if hasSavingsGoalClearShape(utterance) { return (.configure, "<savings-goal-clear>") }
        // ⭐ 2026-09-06：英文批量改账的「动作 ∧ 账本名词」形状（碑在 `hasBatchActionShape`）。
        //    ⚠️ 排在 `hasAmountShape` 之前 ——「把这批账改成 X」这类句子里常常也有一个数
        //    （"move the 4.50 Starbucks entry into Coffee"），而它说的是**已经记下的那一笔**。
        if hasBatchActionShape(utterance) { return (.edit, "<batch-action>") }
        // ⭐ 2026-09-07 blind-dev 批：裸删除整句（碑在 `bareDeleteSentences`）。同在兜底段：任何真标记
        //    （teach 的「怎么」、query 的「多少」、edit 的「那笔」）都先赢 ——「怎么删掉一笔账」照旧 teach。
        if isBareDeleteSentence(utterance) { return (.edit, "<bare-delete>") }
        // ⭐ 2026-09-07：「上次去星巴克是哪天」「上次买咖啡是哪天」—— 表里一条都不命中（「哪天」谁的标记都不是），
        //    而它长得就是一句问最近一笔的话（实跑补之前：闸开了也落 `unclear`，摆 chips）。
        //    ⚠️ 排在 `hasAmountShape` / `hasShortLogShape` 之前：「上次充 200 是哪天」问的是日期 ——
        //    实跑补之前 prior=log/<short-log>，一句问日期被答成一张 200 的草稿卡。
        if hasLastOccurrenceShape(utterance) { return (.query, "<last-when>") }
        // 表里没有，但句子长得像「星巴克 32 元」——那是记一笔。
        if hasAmountShape(utterance) { return (.log, "<amount>") }
        // ⭐ 2026-09-07 blind-dev 批：停订阅的形状（名单外的名字，碑在 `hasSubscriptionStopShape`）。
        //    ⚠️ 排在金额句式**之后**：「cancelled my gym membership, 40 quid fee」里有钱的形状 ⇒ 那是记一笔
        //    （草稿卡，看得见）；没有钱的「stop the sky sports one ive cancelled it」才落到这里。
        //    ⚠️ 也在兜底段：「how do i cancel a subscription」先被 teach 的「how do」接走。
        if hasSubscriptionStopShape(utterance) { return (.configure, "<subscription-stop>") }
        // ⭐ 记账短句形状（2026-09-05）：「星巴克 32」「lunch 12」—— 同样是记一笔，
        //    而且零模型（此前这一句要等模型五选一）。碑在 `hasShortLogShape`。
        if hasShortLogShape(utterance) { return (.log, "<short-log>") }
        // 只给原有先验未接住的完整付款事实兜底；否认、归属与金额守卫和记账读取共用。
        if LedgerSentenceRules.completedPaymentRouteIsProved(utterance) { return (.log, "<completed-payment>") }
        return nil
    }

    /// 标签 → 动词。
    ///
    /// ⭐ 2026-09-22 起分两代：iOS 27 / macOS 27（AFM 3）查 `tagTableUnionAFM3`，之前的系统（AFM 2）查 `tagTable` ——
    ///    26 那条路走的表与匹配器都与改前相同（匹配器原样搬进了带 `table:` 参数的重载，没改一行判据）。
    ///    ⛔ 别按模型档位 / 能力探测分支：两代词汇跟着系统版本走，`#available` 就是那道门；
    ///    评测台的 trace 二进制虽然钉 `-target macos26.0`，跑在 macOS 27 上同样落 27 那半（`#available` 是运行时判定）。
    static func tagVerb(_ tags: [String]) -> AssistantVerb? {
        if #available(iOS 27.0, macOS 27.0, *) { return tagVerb(tags, table: tagTableUnionAFM3) }
        return tagVerb(tags, table: tagTable)
    }

    /// 查表本体（两代共用同一个匹配器 —— 一张判据表被两处读时必须同一个匹配器）：
    /// 归一化子串、按表序第一个命中的动词赢。
    static func tagVerb(_ tags: [String], table: [(verb: AssistantVerb, tags: [String])]) -> AssistantVerb? {
        let lowered = tags.map(normalize)
        for entry in table {
            for tag in entry.tags {
                let needle = normalize(tag)
                if lowered.contains(where: { $0.contains(needle) }) { return entry.verb }
            }
        }
        return nil
    }

    /// ⭐ **三票合成 —— 全 App 唯一一处路由裁定。**
    ///
    /// - Parameters:
    ///   - utterance: 用户原话。
    ///   - tags: contentTagging 拿回来的自由标签（拿不到就传 `[]`，那一票弃权）。
    ///   - modelVerb: anyOf 五选一的结果（拿不到就传 nil）。
    ///
    /// 判定顺序（⛔ 别在调用点重排）：
    ///   1. **域内吗**：`domainLexicon` ∪ 金额句式 ∪ `tagTable`，三者全落空 = 域外，当场拒绝。
    ///      ⭐ 三条**全部在代码侧**：模型的 anyOf 那一票只在域内参与，⛔ 从不参与
    ///      「在不在域内」。⚠️ **`verbMarkers` 不在这三条里** —— 那张表里有「怎么」
    ///      这类通用词，让它开闸就等于没有闸（见 `domainLexicon` 的碑）。
    ///   2. **先验命中吗**：命中即定案（对用户自己打的字做严格匹配，精度最高）。
    ///   3. 交给 anyOf 那一跳（域内路由 68% 基线，还能继续调）。
    ///   4. 模型都拿不到 → 退回标签那一票 → 还落空就 `.unclear`（**摆 chips，不猜**）。
    static func decide(utterance: String,
                       tags: [String] = [],
                       modelVerb: AssistantVerb? = nil,
                       names: [String] = [],
                       runtime: RuntimeNames = .none) -> AssistantRoute {
        decideWithEvidence(utterance: utterance, tags: tags, modelVerb: modelVerb, names: names, runtime: runtime).route
    }

    /// 同 `decide`，另外把三票的原样投票带出来（面包屑 / 评测台用）。
    /// - Parameter names: 库里真实存在的卡名与分类名（运行时数据；碑在 `mentionsRuntimeName`）。
    ///   调用方现读（`SmartSettingsView` 从 `TransactionManager` 取），评测台由语料供给。
    /// - Parameter runtime: 分三格的运行时名字（分类 / 卡 / 周期账模板）。`names` 那个扁平参数照旧只喂域闸；
    ///   两条结构判据（模板名 + 管理动词 ⇒ configure；分类名 + 管理动词且无账本单位词 ⇒ configure）要分格。
    static func decideWithEvidence(utterance: String,
                                   tags: [String] = [],
                                   modelVerb: AssistantVerb? = nil,
                                   names: [String] = [],
                                   runtime: RuntimeNames = .none)
        -> (route: AssistantRoute, evidence: AssistantRouteEvidence) {
        var evidence = AssistantRouteEvidence()
        evidence.tags = tags
        evidence.modelVerb = modelVerb

        if unscopedSavingsStop(utterance) {
            evidence.domainSignal = true
            evidence.prior = .configure
            evidence.priorMarker = "<unscoped-savings-stop>"
            return (.unclear, evidence)
        }
        var hit = prior(utterance)
        // ⭐ v28：删 / 改那一笔的指令（`<entry-command>`）、门 A 形状（`<repayment>`）是这一句自己说出口的动作 ——
        //   下面两条接手（钱回来送回记账、运行时名字 + 管理动词改判配置）都不碰它们：
        //   「delete the £35 Dining expense」修前落 `configure/<category>`（第二跳 51 选一里就有删分类那一条）。
        //   ⭐ AW3.1 B：`<gated-command>`（带闸的删 / 改形状被闸挡下）同档 —— 落点只由 `gatedCommandLanding` 定。
        let ownsAction = hit?.marker == "<entry-command>" || hit?.marker == "<repayment>" || hit?.marker == gatedCommandMarker
        // ⭐ v27：钱回来的句子被改动词 / 配置标记抢走（或没有先验）⇒ 送回记账那一跳拒退款（碑在 `moneyBackRescuesLogRoute`）。
        if !ownsAction, hit == nil || hit?.verb == .edit || hit?.verb == .configure, moneyBackRescuesLogRoute(utterance) {
            hit = (.log, "<refund-fact>")
        }
        // ⭐ 2026-09-06 configure 家族实跑（原型 51%）：周期账与分类的管理句几乎全靠模型票，而模型对
        //   「房租先停掉」「pause the rent」「删掉娱乐」「把餐饮改名成吃喝」一律答 log / edit。
        //   判据是**运行时名字 + 管理动词**（结构），⛔ 不是给每个模板名各写一条标记。
        if !ownsAction, hit == nil || hit?.verb == .log || hit?.verb == .edit {
            // ⛔ 2026-09-08 对抗验伪：这一句在说**改共享 / 改报税标**时让路（「把房租的账都取消共享」）—— 与 `<account>`
            //    规则里 `actionPrior != .delete` 那道闸同形。
            let editAction = LedgerEditRules.actionPrior(utterance)
            if mentionsName(from: runtime.templates, in: utterance),
               mentionsAny(templateManagementWords, in: utterance),
               editAction != .setSplit, editAction != .setTaxTag {
                hit = (.configure, "<template>")
            } else if mentionsName(from: runtime.categories, in: utterance),
                      mentionsAny(categoryManagementWords, in: utterance),
                      !mentionsAny(ledgerUnitWords, in: utterance),
                      // ⭐ B097（2026-10-19 assistant-1，new-findings NF-3）：句里有时段词（读得出的或读不出的）⇒ 说的是**那一段的账**，
                      //   ⛔ 不是分类本身 —— 分类没有时段。病例（04e0da2c 零模型）：「把上上周的餐饮都删掉」「把上周的餐饮都删掉」
                      //   「delete the Dining from last week」落 `configure/<category>`、第二跳 51 条全集交模型（删分类那一条就在里面）；
                      //   `ledgerUnitWords` 里本来就收着「这个月 / 上个月 / 今年 / 去年 / this month / last month」，这一行把同一个口径补全到
                      //   查询那一份时段判据（`LedgerQueryRules.mentionsPeriodWord` / `mentionsUnsupportedPeriod`）。
                      //   落回原先验（批量动作那一票 ⇒ 改动词）：读得出的时段照常起批量卡，读不出的落 B095 ② / B097 ② 那两格拒绝。
                      !LedgerQueryRules.mentionsPeriodWord(utterance),
                      !LedgerQueryRules.mentionsUnsupportedPeriod(utterance) {
                hit = (.configure, "<category>")
            } else if hit == nil,
                      mentionsName(from: runtime.accounts, in: utterance),
                      mentionsAny(accountManagementWords, in: utterance),
                      !mentionsName(from: runtime.categories, in: utterance),
                      // ⛔⛔ **两道护栏都是对抗验伪打出来的，缺一条这条规则就会删错账**：
                      // ④ **第二跳会读成删除的句子一票否决**。这条规则的闸是**析取**
                      //   （句里有 merge/合并到 就放行），而第二跳读的是**另一张表**
                      //   `LedgerEditRules.actionMarkers`，`.delete` 排在那张表**第一位**
                      //   ⇒ 一句同时带「合并」与删除词的话，第一跳放行、第二跳读成删除。
                      //   实测最狠的一条：「merge the Gym card into my Amex **but don't delete
                      //   anything**」—— 用户明写「什么都别删」，不加这道闸会确定性递上一张
                      //   **不可撤销**的批量删除卡，而且删的是**落地卡**不是源卡。
                      //   ⛔ 直接复用第二跳那张表本身，⛔ 别在路由里另抄一份删除词表
                      //   （两张表不同族，正是上一版栽跟头的根）。
                      LedgerEditRules.actionPrior(utterance) != .delete,
                      // ⑤ **落地卡必须真切得出**：把第一跳的放行条件与第二跳的切割能力对齐 ——
                      //   切不出落地卡的（「把地铁卡和健身卡一起收费了」这一族）照旧退回 chips，
                      //   ⛔ 别让它进来之后当场 `missingTargetAccount`。
                      LedgerEditRules.targetAccountPrior(utterance) != nil {
                // ⭐⭐ 2026-09-07：**卡名 + 卡管理动词 ⇒ edit** —— 第三条运行时名字的结构规则，
                //   方向与上面两条**相反**（为什么反：碑在 `accountManagementWords`）。
                //   病灶（2026-09-05 带模型实跑产物 `traces/hop4/edit.{zh,en}.jsonl`）：
                //   「把地铁卡合并到健身卡」「merge the Oyster card into the Gym card」两句 `prior=None`
                //   ⇒ 交给模型 ⇒ 模型两句都答 configure ⇒ 落 `categoryRename`，delta 分别是
                //   {categoryName:「交通」, newCategoryName:「地铁卡合并到健身卡」} 与
                //   {Transport, "Oyster card into the Gym card"} —— 一句**挪卡**被答成
                //   **把一个真分类改名成半句话**（而分类改名是连着账一起重写的）。
                //
                //   ⚠️⚠️ **动作词本身不是判据**（红线⑤自己判掉的）：「合并到 / 改名成」在分类下同样成立
                //   （「把餐饮合并到吃喝」是 `categoryRename`）。判据是**这句话里点到的运行时名字全是卡名**；
                //   动作词只负责把这句陈述与同样点了卡名的「健身卡还剩多少」（query）、
                //   「健身卡充了 500」（log）分开。
                //
                //   ⭐ 三道闸，每一道都实测过去掉它的代价（`--no-model`，语料词表
                //   accounts=[健身卡, 地铁卡] / [Gym card, Oyster card]）：
                //    ① 排在两条 configure 规则**后面**、走同一条 `else if` 链。两条规则读的是**互不相干的
                //      两张名单**（categories / accounts），只可能在「一个名字同时是分类名与卡名」时相撞，
                //      而那时先命中的旧规则赢 ⇒ 这一条对今天走 `<category>` / `<template>` 的句子
                //      **一句都碰不到**（实跑：「把餐饮合并到吃喝」「把娱乐合并到购物」「rename Dining to
                //      Food」「merge the Oyster card into Transport」照旧 configure）。
                //    ② `!mentionsName(runtime.categories)` —— 与上一条的 `!mentionsAny(ledgerUnitWords)`
                //      同构（「别抢对面那一族的句子」）。去掉它之后实跑：「把地铁卡的账合并到交通」
                //      从 chips 翻成 `bulk{setAccount acc=地铁卡→交通}` ——「交通」是分类名，
                //      却被当成一张要落地的卡。
                //    ③ `hit == nil` —— 上面两条要**推翻** log / edit 的先验，这一条不需要：先验已经是 edit
                //      就说明路由已经对了，再盖一次只会把证据串换掉。去掉它之后实跑：
                //      「把地铁卡改名成通勤卡」的 `priorMarker` 从 `卡改名` 变成 `<account>`、
                //      「把地铁卡的账都改名成通勤卡」从 `的账都` 变成 `<account>`（路由没变、证据白换一次）；
                //      而 log 那半（「健身卡充了 500」prior=log/充了、「topped up the Oyster card with 40」
                //      prior=log/topped up）本来就是记一笔，⛔ 一条卡的规则不许去抢。
                //
                //   ⭐ 实跑结论（全 18 份审计语料 2116 句，`--no-model` 逐句比对 domainSignal/prior/route）：
                //   **4 条路由翻面、全部翻向期望、0 条翻离**；`ed-zh-acct-merge`、`ed-en-acct-merge`
                //   （heldout）、`ed-en-acct-rename`、`inv-en-067` 四条 FAIL→PASS，`configure.{zh,en}`
                //   判分一格没动。
                hit = (.edit, "<account>")
            }
        }
        // ⭐ 2026-09-07 blind-dev 批：**口语批量改分类**（碑在 `hasColloquialBatchShape`）。
        //   判据要运行时分类名，所以住在这里而不是 `prior`。两种起点各自的理由：
        //   · `hit == nil`：「京东那些是购物」「all the greggs stuff is just food」此前 `unclear` / 域外
        //     （带模型时标签票把后者判成 log ⇒ 一张没金额的草稿卡 —— 先验落定之后模型票不再参与）；
        //   · `.configure` 且标记**本身是分类名 / 分配连接词**：「saas那些全归订阅」`prior=configure/订阅`
        //     ⇒ 落 `recurringAdd`；「美团那些都算餐饮」`prior=configure/都算`… 那两个词在这个句子里
        //     是落点与分配词，不是设置话题（判据在 `colloquialBatchOverridesConfigureMarker`）。
        //   ⛔ teach / query / edit / log 一律不碰（teach 命中即定案；问句压过一切；edit 已经对了；
        //     「那些都是餐饮 45」带着钱的形状是记一笔 —— 草稿卡看得见，而一次批量改分类是写一批）。
        if hit == nil
            || (hit?.verb == .configure
                && colloquialBatchOverridesConfigureMarker(hit?.marker ?? "", categories: runtime.categories)),
           hasColloquialBatchShape(utterance, categories: runtime.categories) {
            hit = (.edit, "<slang-batch>")
        }
        evidence.prior = hit?.verb
        evidence.priorMarker = hit?.marker
        evidence.tagVerb = tagVerb(tags)
        // 闭合的月周期设置目标 + 明确日号可开域；不把任意先验/裸“周期”当域证据。
        let monthDateSetting = LedgerSentenceRules.monthPeriodOwnsDateTarget(utterance)
            && !LedgerSentenceRules.absoluteDateRanges(in: utterance).isEmpty
        evidence.domainSignal = monthDateSetting || hasConfigurationStateQuestion(utterance) || hasDomainWord(utterance) || hasAmountShape(utterance)
            || hit?.marker == "<completed-payment>"   // 该标记仅由完整付款/角色/金额共证生成
            // v28：删 / 改那一笔的指令（动词 + 已有账的宾语 + 一个数共证）、门 A 形状（还钱动词 + 我 + 数 + 欠 / 只还了一部分）同样只由共证生成 ——
            //   「lo de la gasolina no fueron 60 sino 66, corrígelo」「o gasóleo não foi 50, foi 55, corrige isso」修前整句域外。
            || hit?.marker == "<entry-command>" || hit?.marker == "<repayment>"
            || hit?.marker == gatedCommandMarker        // AW3.1 B：带闸的形状（动词 + 限定词 + 物品 + 金额）× 点了一条能力，同样只由共证生成
            || hasShortLogShape(utterance)              // 2026-09-05，碑在那个函数上
            || hasMultiAmountShape(utterance)           // 2026-09-07，≥ 2 个金额 ⇒ 落 multipleAmounts
            || hasSpendingActivityShape(utterance)      // 2026-09-05，数字 ∧ 消费活动词
            || hasBatchActionShape(utterance)           // 2026-09-06，动作 ∧ 账本名词
            || hasColloquialBatchShape(utterance, categories: runtime.categories)   // 2026-09-07，指示量词 ∧ 分配词 ∧ 分类名
            || hasSubscriptionStopShape(utterance)      // 2026-09-07，停用动词 ∧ 订阅对象
            || isBareDeleteSentence(utterance)          // 2026-09-07，裸删除整句（== 不是 contains）
            || hasAggregateQuestionShape(utterance)     // 2026-09-07，聚合问句头 ∧ 时段词
            || hasLastOccurrenceShape(utterance)        // 2026-09-07，上次…什么时候 / when did i last
            || hasCorrectionShape(utterance)            // 2026-09-08，「否定 + 第二个数」的纠错形状（哨兵能命中，闸就得开 —— 「it's 23 not 32」此前 prior=<correction> 却整句域外）
            || mentionsRuntimeName(utterance, names: names + runtime.all)   // 用户自己的卡名 / 分类名 / 模板名

        // ⚠️ 闸门只认 `domainSignal` 与 `tagVerb`。⛔ **别把 `evidence.prior != nil`
        //    加进这个 guard** —— `verbMarkers` 里的「怎么」会让「今天天气怎么样」过闸。
        guard evidence.domainSignal || evidence.tagVerb != nil else {
            return (.outOfScope, evidence)
        }
        // ⭐⭐ AW1-F01（2026-10-31，协调者裁定 · 「多问一句，不猜」那条路由政策）：闸门**只靠标签那一票**打开 ——
        //   词表（`hasDomainWord`）、金额形状、运行时名字…… `domainSignal` 那一串一条都没有，也没有先验 ⇒ 摆动词 chips 问一句，
        //   ⛔ 不按模型 / 标签那一票落动词。病例（part 1 A-21，AFM 3 真机）：「did you see the review of that restaurant」
        //   的标签（`restaurant`…）把闸门打开、模型票选 query ⇒ 查账引擎答了一句「10 月 · 合计 £268.00」（一个自信的错答）；
        //   「帮我设置一个闹钟」「change the settings on my camera」同一个闸门。
        //   ⚠️ 只管这一档：句里有任何词表证据 / 先验的句子一个字不变（标签票照旧能在那里投）；`--no-tags` 的零模型 trace 结构上看不见它。
        if !evidence.domainSignal, evidence.prior == nil {
            return (.unclear, evidence)
        }
        if let prior = evidence.prior {
            // ⭐ AW3.1 B：带闸的删 / 改形状被闸挡下（`<gated-command>`）⇒ 去掉金额之后那一句的路（碑在 `gatedCommandLanding`）。
            if hit?.marker == gatedCommandMarker {
                return (gatedCommandLanding(utterance, names: names, runtime: runtime), evidence)
            }
            return (vetoedEntryCommandLanding(
                        vetoedConfigLanding(vetoedClearLanding(.verb(prior), prior: hit, utterance: utterance),
                                            utterance: utterance, names: names + runtime.all),
                        prior: hit, utterance: utterance), evidence)
        }
        // ⭐⭐ **模型是唯一一票时 ⇒ 摆动词 chips 问一句，⛔ 不硬判**（2026-09-08 用户拍板「多问一句」）。
        //    先在已录 trace 上离线模拟过四种「问」的策略（⛔ 没重跑模型）：
        //    · 「先验与模型不一致就问」在 held-out 上**零收益**（分歧的 165 句里先验对了 152 句 —— 分歧时该信先验）；
        //    · 「模型独票就问」是唯一有效的一条：held-out 错路由 20 → 15、多问 11 句；全量 错 162 → 120、多问 114 句。
        //    判据是**证据**而不是置信度：句里没有任何代码侧证据（无先验、无标签票），路由就是在猜 ⇒ 让用户点一下。
        //    `evidence.modelVerb` 留着给 UI 把模型的猜测排在 chips 第一颗（一下就能确认）。
        //    ⚠️ 与 `--no-model` 探针一致：那条路本来就落 `.unclear`。评测台 P5 的 golden 随之重录（写在 fix-ask.md）。
        if let modelVerb, evidence.tagVerb == nil {
            _ = modelVerb
            return (.unclear, evidence)
        }
        if let modelVerb {
            return (vetoedConfigLanding(vetoedClearLanding(.verb(modelVerb), prior: nil, utterance: utterance),
                                        utterance: utterance, names: names + runtime.all), evidence)
        }
        if let tagVerb = evidence.tagVerb {
            return (vetoedConfigLanding(vetoedClearLanding(.verb(tagVerb), prior: nil, utterance: utterance),
                                        utterance: utterance, names: names + runtime.all), evidence)
        }
        return (.unclear, evidence)
    }

    /// ⭐ 第五稿（自查落点打出来的；第四稿起就有，本稿「把」字宾语不限长之后射程更大）：清目标被**否决**的句子 —— 拒绝⛔ 变成写入。
    /// 清目标那几个标记被否决压掉之后，句子里剩下的票接走了路由，而接手的那一跳读不懂否定：
    ///  · **edit 一律不接**：「刚刚 / 刚才 / 那笔」这类 edit 标记胜出之后，edit 那一跳的 `LedgerEditRules.actionPrior` 把**被否掉的删**
    ///    读成删除动作、「存钱目标」读成存钱那一类账 ⇒ 一张**批量删除**卡（零模型：「别删掉存钱目标，刚才那笔改成 30」第四稿
    ///    `bulk{delete per=thisPeriod kind=savingsDeposit}`；「不要把我上个月刚刚设好的那个存钱目标删掉」本稿去掉 8 字上限后、加这道之前
    ///    `per=lastPeriod`；「别删掉刚刚设的存钱目标」06066c5b 起就是 `per=thisPeriod`）；
    ///  · **log / configure 只认先验的真标记**（用户说出口的「今天存了 200」「记一笔午饭 30」「改成 3000」，读设置的 `<settingsRead>` 同档）：
    ///    形状哨兵（`<amount>` / `<short-log>` …）、运行时名字规则（`<category>` / `<template>`）、模型 / 标签票都不算 ——
    ///    「别把 3000 的存钱目标删了」本稿去掉 8 字上限后、加这道之前零模型落 `log/<amount>`（一张 3000 的记账草稿），
    ///    「存钱目标 3000 删掉？」第四稿起、「存钱目标 3000 别删了」06066c5b 起同样落 `log/<amount>`；
    ///  · 只读的 query / teach 照旧。
    /// ⇒ 落 `.unclear`（chips，问一句）。没点名存钱目标的句子一步就放行（`namesSavingsGoal`，否决的必要条件）。
    /// ⚠️ 只管路由这一跳（`evidence.prior` 照旧记那一票，面包屑看得见是谁投的）；用户在 chips 上自己点「改账 / 记一笔」之后那一跳
    ///    照旧按那个动词读（README 已知射程边界）。
    static func vetoedClearLanding(_ route: AssistantRoute, prior: (verb: AssistantVerb, marker: String)?,
                                   utterance: String) -> AssistantRoute {
        guard case .verb(let verb) = route, verb == .edit || verb == .log || verb == .configure else { return route }
        if verb != .edit, let prior, prior.verb == verb,
           !prior.marker.hasPrefix("<") || prior.marker == "<settingsRead>" {
            return route
        }
        guard namesSavingsGoal(utterance), savingsGoalClearIsVetoed(utterance) else { return route }
        return .unclear
    }
}

// MARK: - 4. 能力先验（配动词的第二级：这句话在说哪一条能力）

/// 「配」动词落到**哪一条能力**上的代码侧先验。
///
/// ⚠️ 这里的能力键是 **String rawValue** 而不是 `CapabilityKey` —— 本文件要能被
/// `scripts/ailab` 单独编译（见文件头）。⛔ 于是丢了一个编译期读者，补法是
/// `AssistantRouterTests` 里那条穷举：表里出现的每个串都必须是一个真的 `CapabilityKey`，
/// 且每条会被文字触发的能力都要么有标记、要么在测试里写下「为什么没有」。
enum AssistantCapabilityMatcher {

    /// **有序**表，从上往下先命中的赢。顺序理由：
    /// · 「关/清」档排在「设/改」档前面 —— 「不要预算了」里也有「预算」；
    /// · 周期账排在月周期前面 —— 「周期账」三个字里含着「周期」；
    /// · 删除档排在新建/编辑档前面 —— 「删掉分类」里也有「分类」。
    /// ⚠️ 每一族都要有**中英两半**：中文那半是母语用户打的字，英文那半是这个 App 的
    /// 目标市场（英国/德国/瑞士）打的字。只写中文的后果见 `domainLexicon` 里那段碑。
    static let table: [(key: String, markers: [String])] = [
        // ⭐⭐ —— 波 1 的三条「读」（2026-09-01）。**必须排在全表最前**，理由与
        //    「关/清档排在设/改档前面」逐字同构：下面每一族的**宽**条目都是话题词
        //    （`budgetSet` 的标记就是「预算」两个字），而一句「我预算多少」两条都命中 ——
        //    读那一条排在后面就永远轮不到，于是**一句问话被答成一张改设置的确认卡**
        //    （蓝图 §1 结构性事实②逐字记的那个病例）。
        //  ⚠️ 三条的收词标准比兄弟条目**紧一档**：每一条都要**同时**带着
        //    「话题词」与「疑问词」——⛔ 一个裸的疑问词都不收（裸的「多少」在
        //    「预算还剩多少」里也在，而那是**查**动词的活）。
        ("capabilityIndex", AssistantLexiconL10n.merge(base: [
            "你能做什么", "能做什么", "会做什么", "能帮我做什么", "能做哪些",
            "你会做什么", "都能干什么", "能干什么",
            // 2026-09-05 审计：「你可以做什么 / 能干嘛 / 有什么功能」一族（域闸 + teach 表同批）
            "可以做什么", "能干嘛", "能干啥", "有什么功能", "有哪些功能",
            "what can you do", "what can this app do", "what can you help",
            "what can i ask", "what are you able to", "what all can you do",
            "what features do you have"], AssistantLexiconL10n.capCapabilityIndex)),
        // ⚠️ 排在 `settingsRead` 之前：「你都替我改了什么」里没有话题词，
        //    但读设置那一族收着「设置」一族的组合词 —— 两条不重叠，顺序在这里只是
        //    「更具体的先命中」的惯例延续。
        ("assistantLogRead", AssistantLexiconL10n.merge(base: [
            "替我改了什么", "替我改过什么", "都改了什么", "你改了什么", "你都改了什么",
            "改过什么", "改动记录", "操作流水", "你做过什么", "刚才改了什么",
            "what did you change", "what have you changed", "what you changed",
            "changes you made", "action log"], AssistantLexiconL10n.capAssistantLogRead)),
        // ⚠️⚠️ **`settingsRead` 必须排在 `budgetClear` / `budgetSet` 之前**（见上面那段碑）。
        //    ⛔ 别为了「关档在前」的老约定把它挪到 budgetClear 后面：那条约定说的是
        //    同一族里「窄的在宽的前面」，而这一条与预算那一族根本不是同一族 ——
        //    它是**读**，而它们是**写**。
        // ⚠️⚠️ **收词标准比兄弟条目紧一档的那条，2026-09-01 收尾修真的兑现了**：
        //   上面写着「每一条都要同时带着话题词与疑问词，⛔ 一个裸的疑问词都不收」，
        //   而这一行原来还躺着 5 条**纯名词短语**（「现在的预算」「预算现在是」
        //   「现在用的币种」「我的设置」「现在设的是」）+ 四语那 4 条同形的。
        //   它们既不带疑问词也不带读动词 ⇒ 被下面那道**读优先收窄**（`options`）
        //   一网打尽，本机实跑（零模型）：
        //     ·「现在的预算改成 3000」→ opts=["settingsRead"] ⇒ count==1 ⇒ 零模型
        //       确定性落读卡，一张**没有「应用」按钮**的卡，用户明说的写请求被静默丢掉；
        //     ·「现在用的币种改成欧元」同上。
        //   ⇒ 逐条换成带疑问/读动作的整条形态。⚠️ 删之前逐条核过覆盖：
        //     ·「现在的预算是多少」已含 `预算是多少` ⇒ 直接删；
        //     ·「预算现在是多少」**不含** `预算多少`（中间隔着「现在」）⇒ ⛔ 不能删，改成整条；
        //     ·「现在用的币种是什么」已含 `币种是什么`（语料 `read-currency` 就是这一句）⇒ 删；
        //     ·「现在设的是多少」已含 `设的是多少` ⇒ 删；
        //     ·「我的设置」→「我的设置是」+「看看我的设置」+「看看设置」（写句
        //       「把我的设置里的语言换成英文」于是不再命中）。
        ("settingsRead", AssistantLexiconL10n.merge(base: [
            "预算多少", "预算是多少", "多少预算", "预算现在是多少",
            "存钱目标多少", "存钱目标是多少",
            "币种是什么", "主币种是什么", "币种是哪",
            // ⭐ 2026-09-06：「是啥」是「是什么」的口语形态（`teachAmbiguousZh` 已经同档收了它）——
            //   这张表不跟上的话，「币种是啥」的候选首选不是读设置，那条歧义例外就空转。
            "币种是啥", "主币种是啥", "预算是啥", "语言是啥", "账期是啥", "月周期是啥",
            "语言是什么", "月周期是几号", "账单周期是几号", "宽限多久",
            "我的设置是", "看看我的设置", "看看设置", "查一下设置", "看一下设置",
            "设的是多少",
            "what is my budget", "what's my budget", "how much is my budget",
            "what is my savings goal", "what's my savings goal",
            "what is my main currency", "what's my main currency",
            // 2026-09-05 审计：英文读设置此前只收所有格（「what is the main currency」落成改币种写入卡）
            "what is the main currency", "what's the main currency", "what is the currency",
            "which currency is", "what language is", "which language is", "what is the budget",
            "what's the budget", "what is the month cycle", "when does my month start",
            "what are my settings", "show me my settings",
            "what is it set to", "what's it set to"], AssistantLexiconL10n.capSettingsRead)),

        // ⭐⭐ —— 波 4 的自指那一条（2026-09-02 · B4-07）。
        //
        // ⚠️ **位置**：紧跟在三条「读」后面 —— 三条读必须**连着**排在全表最前
        //   （上面那块碑），而这一条与它们同族（都是「对着助手自己说的话」），
        //   与下面每一族的话题词零重叠 ⇒ 排在这里既不破坏那条纪律、也不与谁抢。
        // ⚠️⚠️ **收词标准与那三条同样紧一档**：每一条都必须点名**「你」（助手）** ——
        //   ⛔ 一个裸的「撤销」/ `undo` 都不收。理由与动词表那一段逐字相同：
        //   那个动词在这一页上同时是三件事（取消这张卡 / 撤销我刚记的那一笔 /
        //   撤销你刚才那步），而只有宾语分得开它们。
        //   ⭐ 反面对照有测试钉着：「撤销刚才那笔」「undo that entry」一个标记都不命中。
        ("assistantUndoLast", AssistantLexiconL10n.merge(base: [
            "你刚才那步", "你刚才那一步", "撤销你刚才", "撤回你刚才", "你上一步撤",
            "撤销你上一步", "你刚才改的撤", "把你改的撤", "你刚才做的撤",
            "undo what you just", "undo your last", "undo the last thing you",
            "revert what you just", "undo your change"],
            AssistantLexiconL10n.capAssistantUndoLast)),

        // ⭐⭐ —— 波 5 的导航那一条（2026-09-02 · B5-01 / B5-04）。
        //
        // ⚠️ **位置**：紧跟在自指那一条后面、所有话题族之前 —— 它收的是
        //   「**动作 + 那一面的名字**」的词组，与下面每一族的话题词零重叠。
        // ⚠️⚠️ **收词标准与自指那一条同样紧一档**：每一条都必须带着**那一面的名字**
        //   （分析 / 回顾 / 账单）——⛔ 一个裸的「打开」/「带我去」/ `open` 都不收。
        //   理由与动词表那一段逐字相同：那几个动作词在这一页上同时是三件事
        //   （打开一个模块 / 打开一份备份 / 带我去某一面），只有宾语分得开它们。
        // ⚠️ **⛔ 裸的「分析」「回顾」「账单」也不收**（那是反方向的错）：它们是
        //   话题词，收了会把「这个月分析一下花在哪」抢成一次跳转。
        // ⭐ 反面对照有测试钉着：「这个月花了多少」「打开储值卡」一个标记都不命中。
        ("navigateTo", AssistantLexiconL10n.merge(base: [
            "带我去看", "给我看.*分析", "给我看.*回顾", "给我看.*账单",
            "打开分析", "打开.*的分析", "打开回顾", "打开.*的回顾",
            // ⭐ AW2-F05（2026-10-31）：账单那一面与分析 / 回顾两面对齐 ——「打开那个月的账单」修前能力那一跳
            //    一条候选都没有（`cands=` 空 ⇒ 全集交给模型 ⇒ 实跑落 chips）。⚠️ 动词那一跳靠 `.configure` 的「打开」。
            "打开账单", "打开.*的账单",
            "看.*的分析", "看.*的回顾", "分析页", "回顾页",
            "切到分析", "切到账单", "切到回顾", "跳到分析", "跳到账单",
            // ⚠️⚠️ **⛔ 别写回裸的 `take me to`**（2026-09-02 收账批实跑）：那一行紧挨着
            //    上面那块碑自己写的「一个裸的『打开』/『带我去』/ `open` 都不收」，
            //    而本波第一版收的就是它。后果是**确定性**的而不是概率性的：
            //    「take me to the tutorial」「take me to the categories page」在能力那一跳
            //    只剩 `navigateTo` 一条候选 ⇒ `options.count == 1` ⇒ 零模型直接采纳
            //    （`pickCapabilityOutcome` 那道 `guard options.count > 1`），而
            //    `navigationFace` 的值域是编译期封闭的三档、anyOf **没有「不填」的偏置**
            //    ⇒ 一句问路被答成一张「带我去看 · 分析」的导航卡。
            "take me to the analysis", "take me to the review",
            "take me to the transactions", "take me to the ledger",
            "show me the analysis", "show me the review",
            "open the analysis", "open the review", "switch to the analysis",
            "switch to the review", "go to the analysis", "go to the review",
            // ⭐ AW2-F03（同动词表那一条）：账单那一面的 show me / open，与四语同批。
            "show me the transactions", "open the transactions"],
            AssistantLexiconL10n.capNavigateTo)),

        // ⭐⭐ —— 波 5 的次数卡三条（2026-09-02 · B5-05）。
        //
        // ⚠️⚠️ **三条的顺序是判据**：`Set` 与 `Remove` 都带着一个限定词
        //   （「只」/「别」），而 `Add` 那一族的「再数」「也数」与它们词根不同 ——
        //   ⭐ 但 `prior` 是**最长标记赢**，所以真正分开它们的是**每一条都带着方向词**，
        //   ⛔ 不是表序。表序在这里只服务一件事：同分时先中的那一条。
        // ⚠️ **⛔ 裸的「次数卡」不收**（那是话题词，会把「次数卡是干嘛的」这句问路抢走）——
        //   每一条都必须带着**方向**。
        // ⚠️ 三条**互为反面**只在 add ↔ remove 之间成立（`counterpart` 互指）：
        //   `Set` 的反面不是这三条里的任何一条（它是「回到之前那份名单」，
        //   而那正是撤销那条路，碑在 `AssistantActionLog.undoSpec` 的波 5 那一支）。
        ("tallyCountedRemove", AssistantLexiconL10n.merge(base: [
            "别数", "不要数", "不用数", "不数", "去掉.*不数",
            "stop counting", "don't count", "do not count", "no longer count",
            "remove.*from the tally", "take.*off the tally"],
            AssistantLexiconL10n.capTallyCountedRemove)),
        ("tallyCountedAdd", AssistantLexiconL10n.merge(base: [
            "再数", "也数", "再加上.*数", "顺便数", "多数一个",
            "also count", "count.*as well", "count.*too", "add.*to the tally"],
            AssistantLexiconL10n.capTallyCountedAdd)),
        ("tallyCountedSet", AssistantLexiconL10n.merge(base: [
            "只数", "就数", "数哪几", "要数的分类", "次数卡.*只",
            "count only", "only count", "just count", "categories to count"],
            AssistantLexiconL10n.capTallyCountedSet)),

        // —— 预算：关 → 设
        ("budgetClear", AssistantLexiconL10n.merge(base: ["不要预算", "取消预算", "关掉预算", "关闭预算", "预算取消",
                         "别用预算", "去掉预算", "预算关了", "不设预算",
                         "turn off.*budget", "no budget", "remove.*budget", "budget off"], AssistantLexiconL10n.capBudgetClear)),
        ("budgetSet", AssistantLexiconL10n.merge(base: ["预算", "budget"], AssistantLexiconL10n.capBudgetSet)),

        // —— 存钱目标（模块「存钱目标」的那个**设置值**，2026-08-18 R-I）
        //
        // ⚠️⚠️ **这一族与下面的模块开关同名，这是有意的，也是这一段最要读懂的地方。**
        //   模块叫「存钱目标」，它点亮的那一行设置也叫「存钱目标」——
        //   而模块名的铁律正是「复用它点亮的那个东西已有的名字」（订正⑲）。
        //   于是中文里「关掉存钱目标」天然有两种读法：关掉那一段界面 / 把目标值清掉。
        //   ⭐ **约定（与年化/AA/次数统计三个模块一致）：「打开/关掉 + 模块名」归模块开关**，
        //     要清掉目标值说的是「不要存钱目标了 / 取消存钱目标」。
        //   ⚠️ 这条约定写死在**标记的分工**里：模块那一族收「打开/关掉 + 名字」的组合，
        //     这一族的宽条目只收裸的「存钱目标」。于是「打开存钱目标」会同时命中两条 ——
        //     两条候选一起送进模型，让它读方向词（`options`），⛔ 而不是靠表序硬判。
        //   ⚠️ 顺序：**模块那一族排在前面**（见下），所以「打开存钱目标」的首选是
        //     `moduleEnable`（P2：无信号时模型按候选位置选）。
        ("savingsGoalClear", AssistantLexiconL10n.merge(base: ["不要存钱目标", "取消存钱目标", "存钱目标取消", "去掉存钱目标",
                              "不存了", "存钱目标不要了", "别存了",
                              // ⭐ B069 VR-11（2026-10-13）：与动词表 configure 那一族同批补的倒装 / 动宾两种语序
                              //   （碑在 `verbMarkers` 的「存钱目标去掉」那一行）。
                              "存钱目标去掉", "存钱目标删掉", "存钱目标删了", "存钱目标删除", "存钱目标清掉", "存钱目标清了",
                              "删掉存钱目标", "删除存钱目标", "清掉存钱目标",
                              "no savings goal", "remove.*savings goal",
                              "cancel.*savings goal", "clear.*savings goal",
                              "delete.*savings goal", "get rid of.*savings goal", "no more savings goal"],
                              AssistantLexiconL10n.capSavingsGoalClear)),

        // —— 模块开关（2026-08-18 R-G）
        //
        // ⚠️ **必须排在周期账那一族之前**：模块「固定支出年化」的名字里含着「固定支出」，
        //    而那正是 `recurringAdd` 的一个标记 —— 排在后面的话，「打开固定支出年化」
        //    会先被判成「加一个周期账」。⛔ 也别为此把 `recurringAdd` 的「固定支出」删掉：
        //    「加一个固定支出：房租每月 800」是一句再正常不过的周期账。
        //    两条都留、靠顺序分胜负，这正是这张表**有序**的用处。
        // ⚠️ 标记里⛔ **不放裸的「固定支出」**（那是周期账的），只放「年化」「模块」
        //    这类只可能在说模块的词。
        // ⚠️ **动宾倒装的那一半不能少**（评测台 P6 当场打出来的）：中文里「关掉 X」与
        //    「把 X 关掉」一样常见，只写前者的话「把年化那个模块关掉」会落到 `moduleEnable`
        //    —— 而那是**做了相反的事**。兄弟条目（`budgetClear` 的「预算关了」）早就
        //    两种语序都收，这里当时只是抄漏了。
        // ⚠️ 「关」那一族收的是**动宾两种语序**（「关掉 X」与「把 X 关掉」）——
        //    只写前者的教训是评测台 P6 当场打出来的（模块那条）。
        // ⚠️ 2026-08-18 R-H 补进两个新转正模块的名字（计算器 / 次数统计）。
        //    ⛔ 顺带别慌：单候选时会把**反面**一起送进候选集（`opposites`），
        //    所以这张表漏一种语序的代价从「做了相反的事」降级成「让模型多读一次方向词」。
        ("moduleDisable", AssistantLexiconL10n.merge(base: ["关掉模块", "关闭模块", "不要这个模块", "关掉.*模块", "关闭.*模块",
                           "关掉年化", "关闭年化", "不要年化", "关掉.*年化", "关闭.*年化",
                           "模块关掉", "模块关了", "模块关闭", "年化关掉", "年化关了",
                           "模块.*关掉", "模块.*关了", "模块.*关闭",
                           "年化.*关掉", "年化.*关了", "年化.*关闭",
                           "关掉.*计算器", "关闭.*计算器", "不要.*计算器",
                           "计算器.*关掉", "计算器.*关了", "计算器.*关闭", "计算器.*不用",
                           "关掉.*次数统计", "关闭.*次数统计",
                           "次数统计.*关掉", "次数统计.*关了", "次数统计.*关闭",
                           // ⚠️ R-I 转正的两个模块（存钱目标 / 人情往来）。
                           //    「关掉 + 模块名」归这一条，理由见上面 savingsGoal 那段碑。
                           "关掉存钱目标", "关闭存钱目标", "存钱目标.*关掉", "存钱目标.*关闭",
                           "关掉.*人情往来", "关闭.*人情往来", "不要人情往来",
                           "人情往来.*关掉", "人情往来.*关了", "人情往来.*关闭",
                           "turn off.*module", "disable.*module", "hide.*module",
                           "turn off.*annualis", "turn off.*annualiz",
                           "turn off.*calculator", "turn off.*tally",
                           "turn off.*savings goal", "hide.*savings goal",
                           "turn off.*gift", "hide.*gift", "turn off.*favour",
                           // ⭐ R-M0 三件。⚠️ **两种语序都收**（「关掉 X」与「把 X 关掉」）
                           //    —— 只写前者的教训是评测台 P6 当场打出来的（模块那条）。
                           // >>> MODULE:expenseClaims —— 功能分组索引
                           "关掉报销", "关闭报销", "不要报销账", "关掉.*报销账", "关闭.*报销账",
                           "报销账.*关掉", "报销账.*关了", "报销账.*关闭", "报销.*不用显示",
                           "turn off.*expense claim", "hide.*expense claim", "turn off.*claims",
                           // ⭐ R-M1 补：另一种英文说法（`reimbursement` 那一族）与
                           //    「报销那段不用显示了」这种**倒装**语序（R-K 实测：
                           //    只写「关掉 X」会漏掉一半真实说法）。
                           "turn off.*reimburs", "hide.*reimburs", "hide.*claims",
                           // <<< MODULE:expenseClaims
                           // >>> MODULE:iouLedger —— 功能分组索引
                           "关掉借出借入", "关闭借出借入", "不要借出借入",
                           "借出借入.*关掉", "借出借入.*关了", "借出借入.*关闭",
                           "turn off.*iou", "turn off.*ious", "hide.*iou",
                           "turn off.*lending", "hide.*lending",
                           // <<< MODULE:iouLedger
                           // >>> MODULE:storedValue —— 功能分组索引
                           "关掉储值卡", "关闭储值卡", "不要储值卡",
                           "储值卡.*关掉", "储值卡.*关了", "储值卡.*关闭", "储值卡.*不用显示",
                           "turn off.*stored", "hide.*stored", "turn off.*prepaid",
                           // ⭐⭐ R-M3 补的这两组是**方向纪律**，不是召回（2026-08-18）：
                           //   下面 `moduleEnable` 收了裸的「次卡」「会员卡」两个宽条目，
                           //   而这张表**从上往下先命中的赢** —— 缺了这两组的话，
                           //   一句「关掉次卡」在 disable 这一族里一个标记都不命中，
                           //   却会被 enable 的宽条目接走，于是**关变成开**。
                           //   ⚠️ 这正是 R-K 评测台打出来的那条（共享词干 + 方向读不出来，
                           //   「关掉模糊」0/4 全被答成开）在词表侧的同构形态。
                           //   ⚠️ **两种语序都收**（「关掉 X」与「把 X 关掉」）。
                           "关掉.*次卡", "关闭.*次卡", "不要次卡",
                           "次卡.*关掉", "次卡.*关了", "次卡.*关闭",
                           "关掉.*会员卡", "关闭.*会员卡", "不要会员卡",
                           "会员卡.*关掉", "会员卡.*关了", "会员卡.*关闭",
                           "turn off.*gift card", "hide.*gift card",
                           // ⭐ B068（2026-10-13）：课时卡 / class pass 与下面 `moduleEnable` 的宽条目**成对**加
                           //   （R-M3 的方向纪律：只加开那半，「关掉课时卡」会被开的宽条目接走）。两种语序都收。
                           //   ⚠️「课时包」不是模块名，只进域内表、⛔ 不进开关表。
                           "关掉.*课时卡", "关闭.*课时卡", "不要课时卡",
                           "课时卡.*关掉", "课时卡.*关了", "课时卡.*关闭",
                           "turn off.*class pass", "hide.*class pass"], AssistantLexiconL10n.capModuleDisable)),
                           // <<< MODULE:storedValue
        ("moduleEnable", AssistantLexiconL10n.merge(base: ["模块", "年化", "计算器", "次数统计",
                          // ⚠️ 存钱目标只收「打开/开启/显示 + 名字」的**组合** ——
                          //    裸的「存钱目标」归 `savingsGoalSet`（那是设置值那一族的宽条目）。
                          "打开存钱目标", "开启存钱目标", "显示存钱目标", "存钱目标模块",
                          // 人情往来没有同名的设置值，宽条目安全。
                          "人情往来", "份子钱", "随礼",
                          "module", "annualis", "annualiz", "tally", "split calculator",
                          "savings goal module", "turn on.*savings goal", "show.*savings goal",
                          "gifts & favours", "gifts and favours", "gift ledger",
                          // ⭐ R-M0 三件的宽条目。⚠️ **三个名字都不与任何设置值同名**
                          //    （不像「存钱目标」那样身兼模块与设置值两职），所以宽条目安全 ——
                          //    ⛔ 别照存钱目标那条收窄成「打开 + 名字」的组合。
                          // >>> MODULE:expenseClaims —— 功能分组索引
                          // ⚠️⚠️ **裸的「报销」必须在这里**：派工语料里那一句就是
                          //    「打开报销」（不带「账」）—— 只收「报销账」时它一个条目
                          //    都命中不了，于是候选集为空、模型只能去挑一个别的能力。
                          // ⭐ 宽条目在这里**安全**（与「存钱目标」那条相反）：报销**不与
                          //    任何设置值同名**，而且这张表只在动词已经判成 `configure`
                          //    之后才查 —— 「还有多少没报销」走的是查动词，根本到不了这里。
                          "报销", "报销账", "垫付模块",
                          "expense claim", "expense claims", "reimbursement module",
                          // <<< MODULE:expenseClaims
                          // >>> MODULE:iouLedger —— 功能分组索引
                          "借出借入", "借还款", "打欠条",
                          "iou", "ious", "lending", "borrowing",
                          // <<< MODULE:iouLedger
                          // >>> MODULE:storedValue —— 功能分组索引
                          "储值卡", "次卡", "会员卡",
                          // ⭐ R-M3：`gift card` 的**对面**已经在 disable 那一族里
                          //   （`turn off.*gift card` / `hide.*gift card`）——
                          //   成对能力的两半必须同批加，只加一半就是「一个方向答得上、
                          //   另一个方向落到全集里掷骰子」。
                          // ⚠️ 中文侧**刻意只留三个名字**（储值卡 / 次卡 / 会员卡）：
                          //   两族逐条对得上，⛔ 别单边给「礼品卡」开一个宽条目。
                          "stored value", "stored-value", "prepaid card", "gift card",
                          // ⭐ B068（2026-10-13）：课时卡做在储值卡那一页（R-T），对面在 `moduleDisable` 里同批加。
                          //   开闸之后没有这一条的话，「打开课时卡」落进 51 选 1 的模型猜（「打开礼品卡」今天就是这样）。
                          "课时卡", "class pass"], AssistantLexiconL10n.capModuleEnable)),
                          // <<< MODULE:storedValue

        // —— 功能库那四张概念卡（2026-09-01 波 2 · B2-01）
        //
        // ⚠️⚠️ **必须排在模块那一族之后**（⛔ 不是之前）：这一族收着「往来」「口袋」，
        //    而「人情往来」逐字含着「往来」—— 排在模块前面的话，
        //    「打开人情往来」（一句**模块**开关）的候选首位会变成概念卡，
        //    而 P2 实测「无有效信号时模型按候选位置选」⇒ 一句已经绿了十轮的话被改判。
        //    ⭐ 排在后面之后，那句话的候选仍是 `[moduleEnable, conceptCardEnable]`
        //    （两条都命中），首位是模块 —— 行为一个字没变。
        // ⚠️ `conceptCardDisable` 排在 `conceptCardEnable` 之前（同金额模糊 / ≈ /
        //    刷卡回执 / 短评那四对的约定）：「关掉往来这一块」既含话题词也含方向词，
        //    宽的那条在前会先命中它。
        // ⛔ **裸的「这一块」「这一组」不收**：那两个词在「这一块钱怎么算的」里同样在。
        //    收的是**卡名**，或者**方向词 + 这一块**的组合。
        ("conceptCardDisable", AssistantLexiconL10n.merge(base: [
            "关掉口袋", "关闭口袋", "不要口袋", "口袋.*关掉", "口袋.*关闭",
            "关掉往来", "关闭往来", "不要往来", "往来.*关掉", "往来.*关闭",
            // ⚠️ 「把「口袋」这一块关掉」里那两个直角引号 `normalize` 不删（同上）——
            //    上面两条省略号形态已经吃下它（`往来` … `关掉`），这里补的是
            //    「不要 …」那一种语序。
            "口袋.*不要了", "往来.*不要了",
            "关掉这一块", "关闭这一块", "这一块.*关掉", "这一块.*关闭",
            "关掉这一组", "关闭这一组", "这一组.*关掉",
            "turn off.*pockets", "hide.*pockets",
            "turn off.*with others", "hide.*with others",
            "turn off this group", "turn off.*group"],
            AssistantLexiconL10n.capConceptCardDisable)),
        // ⚠️⚠️ **卡名与「这一块」之间要留省略号**（本波实跑打出来的）：蓝图那句门面句
        //    逐字是「把**「往来」**这一块打开」——那两个直角引号 `normalize` **不删**
        //    （它只删空白），于是连写的 `往来这一块` 一条都命中不了，
        //    实跑 `prior=[]`（全部 45 条能力一起送进模型选一个）。
        //    ⛔ 别改成裸的「往来」「口袋」：那会让「打开人情往来」（一句**模块**开关）
        //    多出一条候选，而它是十轮绿的既有语料。
        ("conceptCardEnable", AssistantLexiconL10n.merge(base: [
            "口袋.*这一块", "口袋.*那一块", "口袋.*这一组", "口袋.*这块",
            "往来.*这一块", "往来.*那一块", "往来.*这一组", "往来.*这块",
            "打开口袋", "开启口袋", "打开往来", "开启往来",
            "pockets", "with others", "turn on this group"],
            AssistantLexiconL10n.capConceptCardEnable)),

        // 存钱目标的**设置值**。⚠️⚠️ **这一族刻意不收裸的「存钱目标」** ——
        // 它是全表唯一一条「宽条目要收窄」的，理由是模块与设置**同名**（订正⑲ 要求的）：
        //   「打开存钱目标」如果两条都命中，候选就是 `[moduleEnable, savingsGoalSet]`，
        //   而模型看到的是两个**裸标识符** —— `savingsGoalSet` 里明晃晃写着 savingsGoal，
        //   它必然选那个（R-I 评测台实测：确实选了）。
        // ⛔ 给候选加英文说明这条路已经试过两次，都是回归（碑文在 `capabilityPrompt` 上）。
        // ⭐ 所以判据落在**动作词**上：说「设/改/定成多少」才是改这个值，
        //   光说「打开/关掉存钱目标」一律归模块开关（与年化/AA/次数统计三个模块同一条约定）。
        // ⚠️ 代价记在案：没收进来的说法（「存钱目标 2000」这种裸的）会落到「先验全落空」，
        //   于是模型在**全集**里选一个 —— 那是一次优雅降级，不是做相反的事。
        ("savingsGoalSet", AssistantLexiconL10n.merge(base: ["存钱目标设", "存钱目标改", "存钱目标定", "存钱目标是",
                            "设.*存钱目标", "改.*存钱目标", "定.*存钱目标",
                            "存钱目标.*设成", "存钱目标.*改成",
                            "savings goal to", "savings goal is", "saving goal to",
                            "set.*savings goal", "change.*savings goal",
                            "set.*saving goal"], AssistantLexiconL10n.capSavingsGoalSet)),

        // —— 跳过这一期 / 按实际金额确认这一期（2026-09-01 波 2 · B2-05 / B2-06）
        //
        // ⚠️⚠️ **两条都必须排在 `recurringConfirmDue` 之前**：那一条收着「到期」「这期」
        //    「这个月房租」这类**宽**条目，而这两条的每一句都逐字含着它们 ——
        //    排在后面就永远轮不到（同「删除档排在新建档前面」那条约定的同族）。
        // ⚠️ 跳过那一条的收词标准：⛔ **裸的「跳过」不收**（「跳过这一步」里也在），
        //    每一条都带着「这一期 / 这个月」那个对象。
        // ⚠️⚠️ **反向语序（「宾语 + 跳过」）也要收**（2026-09-02 收账批补）：
        //    连写的「这个月跳过」抓不到「这个月的房租跳过」—— 中间隔着宾语，
        //    与 `recurringDelete` 那几条 `.*` 的理由逐字相同。不补的代价实跑过：
        //    这一句一条都命中不了 skip，而 `recurringConfirmDue` 的宽条目
        //    「这个月的房租」逐字命中 ⇒ 候选收成唯一一条 ⇒ 零模型直接采纳，
        //    一句「跳过这一期」被办成「按票面记这一笔」（方向相反）。
        //    ⛔ 裸的「跳过」仍然一个不收（「跳过这一步 / 把这一集跳过」照旧不命中）。
        ("recurringSkipDue", AssistantLexiconL10n.merge(base: [
            "跳过这期", "跳过这一期", "跳过这个月", "跳过本期", "这期跳过", "这个月跳过",
            "跳过.*这期", "跳过.*这一期", "这期不用记", "这期别记", "这个月不用记",
            "这个月.*跳过", "这期.*跳过", "这一期.*跳过", "本期.*跳过", "房租.*跳过",
            "skip this month", "skip this period", "skip this one", "skip the rent",
            "skip.*this month", "skip.*period", "don't log this month",
            "dont log this month"],
            AssistantLexiconL10n.capRecurringSkipDue)),
        // ⚠️⚠️ 收词标准比兄弟条目**紧一档**，而且判据只有一条：**句子里说了「不是平时
        //    那个数」**。⛔ 一个裸的「这个月房租」都不收 —— 那句话没说数，
        //    归 `recurringConfirmDue`（那一条按票面记），而这一条要的是一个数。
        //    ⭐ 于是「说了数」与「没说数」落在**两条不同的能力**上，
        //    而不是同一条能力的一格 —— 枚举偏置在「没说数」那一侧结构上不存在
        //    （整段翻案论证写在 `CapabilityKey.recurringConfirmDueWithAmount` 上）。
        //    ⚠️⚠️ **2026-09-02 收账批把裸的对比连词整组撤了**（「而不是 / 不是平时 /
        //    不是往常 / 不是每次」+ `instead of the usual` / `not the usual` /
        //    `rather than the usual`）：它们在五个动词下全部成立 ⇒ 按上面那条标准
        //    不是判据。留下的每一条都**带着对象**（「这个月 / 这期 / 本期 / 房租」
        //    + 「不是」），四语半边同批照同一条标准收窄。
        //    ⭐ 门面句一条没丢：「这个月房租 900 不是 850」命中 `这个月.*不是`、
        //    英文那句命中 `this month.*not` / `rent.*not`（实跑核过）。
        ("recurringConfirmDueWithAmount", AssistantLexiconL10n.merge(base: [
            "这个月.*不是", "这期.*不是", "这一期.*不是", "本期.*不是", "房租.*不是",
            "this month.*not", "rent.*not"],
            AssistantLexiconL10n.capRecurringConfirmDueWithAmount)),

        // —— 确认到期的那一期（2026-08-19 W2，AI 配动词能力审计 B10）
        //
        // ⚠️⚠️ **必须排在周期账那一族之前**：它的每一个标记里都含着「周期账/订阅/房租」
        //    这类词，而 `recurringAdd` 的宽条目就是「周期账」「订阅」——
        //    排在后面的话「确认一下房租那期」会先被 `recurringAdd` 收走
        //    （= 建一条新的房租周期账，而用户要的是记这个月那一笔）。
        // ⚠️ 收词标准比兄弟条目**紧**一档：这一族的每一条都要同时带
        //    「确认/记/交/付了」这类**完成动作**词 —— 光说「房租」的句子归 `recurringAdd`
        //    （「房租每月 800」是一句再正常不过的新建）。
        // ⛔ 裸的「确认」不收：它是全 App 每张确认卡上的那个词，收了之后
        //    「确认一下我的预算」会落到这里来。
        ("recurringConfirmDue", AssistantLexiconL10n.merge(base: [
            "到期", "这期", "这一期", "本期", "这个月的房租", "这个月房租",
            "确认.*周期账", "确认.*订阅", "确认.*房租", "确认.*账单",
            "记.*这期", "记.*这一期", "记一下房租", "把房租记", "房租.*记一笔",
            "交了房租", "付了房租", "房租交了", "房租付了",
            "due", "this month.*rent", "log.*rent", "paid the rent",
            "confirm.*recurring", "confirm.*subscription", "log.*due",
            "mark.*paid"], AssistantLexiconL10n.capRecurringConfirmDue)),

        // —— 周期账（必须排在「月周期」之前）
        // ⚠️ 那几条带 `.*` 的是「两段都在且有先后」的写法（见 `candidates`）——
        //    「删掉 Spotify 那个周期账」中间隔着商户名，连写的标记抓不到它。
        ("recurringDelete", AssistantLexiconL10n.merge(base: ["删掉周期账", "删除周期账", "删掉订阅", "删除订阅", "不要这个订阅",
                             "删掉.*周期账", "删除.*周期账", "删掉.*订阅", "删除.*订阅",
                             "delete.*recurring", "delete.*subscription",
                             "remove.*recurring", "remove.*subscription"], AssistantLexiconL10n.capRecurringDelete)),
        ("recurringSetActive", AssistantLexiconL10n.merge(base: ["暂停", "停掉", "恢复周期账", "恢复订阅", "重新启用",
                                "pause", "resume",
                                // ⭐ 2026-09-07 blind-dev 批：**名单外的名字**（「figma那个月费停了 不续了」
                                //   「stop the sky sports one ive cancelled it」）过了 `<subscription-stop>` 那道闸之后
                                //   静态表一条都不命中 ⇒ 51 选一。收的每一条都**带着订阅对象**（月费 / 订阅 / the X one /
                                //   cancelled my …），⛔ 裸的「停了」「取消了」`cancel` 一个不收 ——「把预算停了」「把存钱目标
                                //   取消了」会多出一条候选把 `budgetClear` / `savingsGoalClear` 从成对候选里挤掉。
                                "月费停", "年费停", "不续", "不订了", "退订", "订阅停", "停了订阅", "不用提醒", "别提醒",
                                "不用再记", "别再记",
                                "stop the.*one", "cancel the.*one", "cancelled the.*one", "canceled the.*one",
                                "ive cancelled", "i've cancelled", "cancelled my", "cancelled it", "stop logging",
                                "stop reminding", "don't remind", "dont remind"],
                                AssistantLexiconL10n.capRecurringSetActive)),
        ("recurringUpdate", AssistantLexiconL10n.merge(base: ["改周期账", "修改周期账", "周期账改", "订阅改", "改一下订阅",
                             "change.*subscription", "update.*recurring"], AssistantLexiconL10n.capRecurringUpdate)),
        ("recurringAdd", AssistantLexiconL10n.merge(base: ["周期账", "订阅", "每月固定", "固定支出", "房租每月", "自动记一笔",
                          "recurring", "subscription"], AssistantLexiconL10n.capRecurringAdd)),

        // —— 月周期
        ("monthPeriodSet", AssistantLexiconL10n.merge(base: ["月周期", "账单周期", "发薪", "工资日", "自然月", "账期",
                            "周期从", "周期改", "每月几号开始",
                            "month cycle", "billing period", "payday", "cycle start"], AssistantLexiconL10n.capMonthPeriodSet)),

        // —— 币种 / 语言
        ("homeCurrencySet", AssistantLexiconL10n.merge(base: ["币种", "货币", "主币种", "本位币", "默认用", "以后用什么记",
                             "main currency", "currency"], AssistantLexiconL10n.capHomeCurrencySet)),
        ("appLanguageSet", AssistantLexiconL10n.merge(base: ["语言", "界面改成", "换成英文", "换成中文", "english", "中文界面",
                            "language"], AssistantLexiconL10n.capAppLanguageSet)),

        // —— 分类三件套（删 → 改名 → 新建）
        ("categoryDelete", AssistantLexiconL10n.merge(base: ["删掉分类", "删除分类", "去掉分类", "不要这个分类", "分类删了",
                            "删掉.*分类", "删除.*分类",
                            "delete.*category", "remove.*category"], AssistantLexiconL10n.capCategoryDelete)),
        ("categoryRename", AssistantLexiconL10n.merge(base: ["分类改名", "重命名分类", "合并分类", "分类合并", "改分类名",
                            "分类名改", "改名", "合并到", "把分类.*改成",
                            "rename", "merge.*category", "merge.*into"], AssistantLexiconL10n.capCategoryRename)),
        ("categoryCreate", AssistantLexiconL10n.merge(base: ["新建分类", "新增分类", "加个分类", "加一个分类", "多一个分类",
                            "建个分类", "创建分类", "分类",
                            "new category", "add a category", "create a category", "category"], AssistantLexiconL10n.capCategoryCreate)),

        // —— 规则
        ("ruleDelete", AssistantLexiconL10n.merge(base: ["删掉规则", "删除规则", "取消规则", "不要规则", "去掉规则",
                        "删掉.*规则", "删除.*规则",
                        "delete.*rule", "remove.*rule"], AssistantLexiconL10n.capRuleDelete)),
        // ⭐ 规则 + 历史（2026-08-19 W2，AI 配动词能力审计 B5）。**必须排在 `ruleUpsert` 之前**：
        //   它的每一句都同时含着规则那一族的词，排在后面就永远轮不到。
        //
        // ⚠️⚠️ **收词标准：句子里得**明说**「过去那些也要动」**，⛔ 一个模糊词都不收。
        //   失败方向在这一条上是**不对称**的：漏了这一条 = 只写规则、历史没动，
        //   而确认卡上一个字都不会提历史 ⇒ 用户当场看得见（可见的少做）；
        //   误命中这一条 = 静默改写 N 笔历史账 ⇒ 也在卡上（`historyWillFollow` 点名
        //   条数与商户），但那是一次他没要求的改动。**两边都在卡上**，
        //   所以判据取严不取宽 —— 说清楚了才做。
        // ⛔ 裸的「历史」不收（「历史记录在哪」是问路，走「教」动词）。
        // ⛔ 裸的「之前」不收（「之前那笔星巴克多少钱」是查账）。⭐ 判据是**成对**出现：
        //   「之前 + 也/一起/都改」——单独一个方位词一律不算。
        ("ruleUpsertWithHistory", AssistantLexiconL10n.merge(base: [
            "之前的也", "以前的也", "之前的一起", "以前的一起", "之前那些也", "以前那些也",
            "之前.*一起改", "以前.*一起改", "之前.*也改", "以前.*也改",
            "过去的也", "过去.*一起改", "历史.*一起改", "历史的也一起",
            "老账也", "旧的也一起", "已经记过的也",
            "also.*past", "also.*previous", "also.*existing entries",
            "past entries too", "previous ones too", "old ones too",
            "retroactive", "retroactively", "and fix the old",
            "apply.*to past", "apply.*to existing"], AssistantLexiconL10n.capRuleUpsertWithHistory)),
        // ⭐⭐ **「以后.*都算」这一族是 W2 的评测台当场打出来的一个既有洞**（P6 dev 失败）：
        //   中文最自然的规则句是「以后**星巴克**都算餐饮」—— 商户名把「以后」和「都算」
        //   劈成了两段，而这张表里原有的 `以后都` / `都归到` / `自动算成` **一条都不连着**。
        //   实测结果：`prior=[]`（先验全落空）→ 候选变成 27 条全集 → **一条都没答上来**
        //   （`got=<none>`）。⚠️ 也就是说这条能力最门面的那句中文，此前是靠模型在全集里
        //   撞运气 —— 而它是「以后 X 都算 Y」，本仓 chip 上印的就是这句话的形状。
        //   ⭐ 修法是**省略号形态**（「两段都在且有先后」），⛔ 不是往表里塞一个裸的「以后」
        //   （那两个字在「以后别提醒我了」里同样在）。
        //   ⚠️ 英文那半**本来就连着**（`always file` / `from now on` 是词组，不被商户名劈开），
        //   所以这一批只补中文 —— ⛔ 这不是「又一次中英不对称」，是同一条判据在两种语序下
        //   的不同落点，`en-rule-add` 一直是绿的。
        ("ruleUpsert", AssistantLexiconL10n.merge(base: ["规则", "自动归", "以后都", "都归到", "自动分到", "自动算成",
                        "以后.*都算", "以后.*都归", "以后.*都记", "以后.*算成", "以后.*归到",
                        "今后.*都算", "今后.*都归",
                        "rule", "always file", "from now on"], AssistantLexiconL10n.capRuleUpsert)),

        // —— 显示变体两族（2026-08-18 R-K）
        // ⚠️⚠️ **必须排在 App 锁之前**：「隐私」这个词两族都沾（App 锁的标记里有「隐私」），
        //    而说「隐私」+「金额/数字」的人要的是模糊那一族。⭐ 中英两半同时加
        //    （README 第 3 条：同一个形状栽过三次，全都是中英表不对称）。
        // ⚠️ `amountBlurDisable` 排在 `amountBlurEnable` 之前：⛔ 别把顺序倒过来 ——
        //    「不要模糊了」既含「模糊」也含「不要」，宽的那条在前会先命中它
        //    （同 `recurringDelete` 必须排在 `recurringAdd` 之前的那条约定）。
        ("amountBlurDisable", AssistantLexiconL10n.merge(base: ["不模糊", "不要模糊", "取消模糊", "关掉模糊", "关闭模糊",
                           "别糊", "不用糊", "看清金额", "显示金额", "金额显示出来",
                           "unblur", "stop blur", "show.*amount", "turn off.*blur"], AssistantLexiconL10n.capAmountBlurDisable)),
        ("amountBlurEnable", AssistantLexiconL10n.merge(base: ["模糊", "糊掉", "遮住金额", "藏起来", "别人看到", "偷看",
                          "公共场合", "隐藏金额",
                          "blur", "hide.*amount", "shoulder", "prying"], AssistantLexiconL10n.capAmountBlurEnable)),
        ("rowDensitySet", AssistantLexiconL10n.merge(base: ["紧凑", "密一点", "行距", "行高", "一屏", "多看几笔",
                           "松一点", "宽松", "默认排列", "密度",
                           "compact", "density", "denser", "tighter", "roomier",
                           "more.*screen", "fit more"], AssistantLexiconL10n.capRowDensitySet)),

        // —— widget 柱子粒度（2026-09-02 ④）。**一条能力管两档**（同 `rowDensitySet`），
        //    所以这一行的标记里**方向词与话题词都收**，方向由那一格参数读、⛔ 不由行序读。
        // ⚠️ 这张表认省略号（`.*`），动词表不认（两张表的匹配器不同，碑在 `prior` 上）——
        //    所以「小组件上那排柱子按月」这种中间隔着字的说法在这里收得住，
        //    在动词表那边靠「小组件柱子」之外的复合字面量另接。
        // ⛔ 裸的「柱子」/ `bars` 不收（理由与动词表那一段逐字相同）。
        ("widgetBarsSet", AssistantLexiconL10n.merge(base: [
            "小组件.*柱", "组件.*柱", "widget.*柱", "主屏.*柱", "桌面.*柱",
            "柱子.*按月", "柱子.*按天", "柱子.*每天", "柱子.*每月",
            "widget.*bar", "bar.*widget", "widget.*chart", "home screen.*bar",
        ], AssistantLexiconL10n.capWidgetBarsSet)),

        // —— ≈ 符号显示（2026-08-31 ②）。
        // ⚠️ `approxSymbolDisable` 排在 `approxSymbolEnable` 之前（同金额模糊那条约定）：
        //    「把约等号去掉」既含话题词也含方向词，宽的那条在前会先命中它。
        // ⚠️ 「≈」这个符号本身进表是安全的：用户消息里出现它，几乎只可能在说这个
        //    App 的折算标记（同 `csv`/`json` 那条「短串但语境封闭」的判据 ——
        //    这张表只在动词已判成 configure 之后才查）。
        ("approxSymbolDisable", AssistantLexiconL10n.merge(base: ["去掉 ≈", "不要 ≈", "关掉 ≈", "不显示 ≈",
                           "去掉约等", "不要约等", "别带约等",
                           "hide the ≈", "without the ≈", "remove the ≈",
                           "no ≈", "drop the ≈"], AssistantLexiconL10n.capApproxSymbolDisable)),
        ("approxSymbolEnable", AssistantLexiconL10n.merge(base: ["≈", "约等号", "约等于", "近似号",
                           "approx sign", "approximately equal",
                           "≈ sign"], AssistantLexiconL10n.capApproxSymbolEnable)),

        // —— 刷卡记账回执（2026-08-31 真机轮拍板）。
        // ⚠️ `walletReceiptDisable` 排在 `walletReceiptEnable` 之前（同上面两对的约定）：
        //    「别再弹刷卡回执了」既含话题词也含方向词，宽的那条在前会先命中它。
        // ⛔ **裸的「刷卡」不收**：那两个字在「刷卡买了杯咖啡」里同样在，而那句是「记」
        //    动词的门面句 —— 这张表虽然只在动词已判成 configure 之后才查，但
        //    「刷卡记一笔 200」这类句子照样会被路由先判错动词再落到这里。
        //    收的是「回执」「横幅」这两个只可能在说这件事的词。
        // ⚠️⚠️ **这张表不开域闸** —— 门面句能不能进来由 `domainLexiconBase` 里那一组
        //    （「回执」「刷完卡」/ `card tap` / `payment confirmation` …）说了算。
        //    本批第一版**只加了这里、没加那张表**，实测「关掉回执」「turn off the
        //    card-tap confirmation」一律 `outOfScope`（碑在那一组）。⛔ 别只改一处。
        // ⚠️ 下面这几个标记**够不到门面句**，它们只在多轮跟进或「句子里另有域内词」时
        //    才轮得到（`安静点记` / `刷卡提醒` / `silent.*log` / `quietly` /
        //    `tell me when.*logged`）：整句只有通用词，硬把它们收进域内表就是把闸门拆了。
        //    ⛔ 别为了让它们变绿去放宽 `domainLexicon` 的收词标准 —— 留着是给
        //    「刷卡记账时安静点记」这类**已经开了闸**的句子用的。
        //    ⚠️ `silent.*log` 今天看着能过闸纯属巧合：`lent`（iou 那组）夹在 `silently`
        //    里 —— 那是 `Asda`/`as` 那个坑的另一面，⛔ 不是在场证明。
        ("walletReceiptDisable", AssistantLexiconL10n.merge(base: [
            "不要回执", "不用回执", "关掉回执", "关闭回执", "别弹回执", "不弹回执",
            "刷卡别提醒", "刷完卡别", "记账别弹", "安静点记",
            "no receipt", "hide.*receipt", "stop.*receipt", "turn off.*receipt",
            "no confirmation", "turn off.*confirmation", "stop.*confirmation",
            "silent.*log", "quietly"], AssistantLexiconL10n.capWalletReceiptDisable)),
        ("walletReceiptEnable", AssistantLexiconL10n.merge(base: [
            "回执", "刷卡回执", "刷卡提醒", "记账横幅", "刷完卡告诉我",
            "receipt", "tap receipt", "card-tap confirmation", "tell me when.*logged"],
            AssistantLexiconL10n.capWalletReceiptEnable)),

        // —— 回顾 AI 短评（2026-09-01 B1-06，用户拍板放开）。
        // ⚠️ `reviewRemarkDisable` 排在 `reviewRemarkEnable` 之前（同金额模糊 / ≈ /
        //    刷卡回执三对的约定）：「不要短评了」既含话题词也含方向词，
        //    宽的那条在前会先命中它。
        // ⛔ 裸的「回顾」不收：那两个字在「上个月回顾在哪」里也在，而那是问路。
        //    收的是「短评」——这个词在本 App 里只指月回顾结尾那一句。
        ("reviewRemarkDisable", AssistantLexiconL10n.merge(base: [
            "不要短评", "不用短评", "关掉短评", "关闭短评", "别写短评", "不写短评",
            "短评不要了", "回顾别写", "去掉短评",
            // ⚠️ 省略号形态是**必需品**（本轮实测打出来的）：门面句「回顾里别写 **AI** 短评了」
            //    里 `AI` 把「别写」和「短评」劈成了两段，上面那几条连写的标记一条都抓不到 ——
            //    实测落到 `reviewRemarkEnable`（宽条目），也就是**做了相反的事**。
            //    ⛔ 别指望 `opposites` 兜底：那只是让模型多读一次方向词，不是判据。
            "别写.*短评", "不写.*短评", "不要.*短评", "不用.*短评",
            "关掉.*短评", "关闭.*短评", "去掉.*短评", "短评.*关掉",
            "no remark", "turn off.*remark", "stop.*remark", "hide.*remark",
            "no ai remark"], AssistantLexiconL10n.capReviewRemarkDisable)),
        ("reviewRemarkEnable", AssistantLexiconL10n.merge(base: [
            "短评", "ai 短评", "一句话点评", "回顾里写一句", "写句短评",
            "ai remark", "remark in reviews", "add a remark",
            "closing line"], AssistantLexiconL10n.capReviewRemarkEnable)),

        // —— 再弹一次回顾（2026-09-01 B1-08）。
        // ⚠️ 每一条都**带着回顾那个名词**：⛔ 裸的「再来一次」「重新弹」一个不收
        //    （那两句在这个 App 里可以指任何一张卡）。
        // ⚠️⚠️ **一条标记里最多一个 `.*`**（2026-09-01 收尾修，实跑打出来的）：
        //   `candidates` 的省略号是「按**第一个** `.*` 拆成头尾两段，两段都要在」——
        //   第二个星号会原样留在 tail 里当字面量比，于是那条标记**结构上永远命中不了**。
        //   这一族原来有两条这样的死标记（`把.*回顾.*再` / `mark.*review.*unread`）：
        //   实跑「mark the review as unread」`candidates` 返回**空数组** ⇒ 全部能力
        //   一起送进模型选一个。⇒ 两条都换成单星形态；`AssistantRouterTests`
        //   里有一条穷举把「一条标记最多一个 `.*`」钉成不变量。
        ("reviewSeenReset", AssistantLexiconL10n.merge(base: [
            "回顾再弹", "回顾再看", "再看一次回顾", "重新弹.*回顾", "回顾.*再弹",
            "回顾.*重新弹", "回顾.*再来一次", "回顾标成没看", "回顾未读",
            "回顾.*标成没看", "周报再弹", "周报.*重新",
            "review again", "show.*review again", "unread.*review",
            "review.*unread", "review as unread", "bring back.*review"],
            AssistantLexiconL10n.capReviewSeenReset)),

        // —— 恢复官方快捷指令链接 / 清诊断（2026-09-01 B1-09 / B1-10）。
        // ⚠️ 两条**都排在 App 锁之前**（同导出那一族的理由）：App 锁那一族收着
        //    「加密」「上锁」，而说「恢复链接 / 清诊断」的人要的不是锁。
        ("shortcutLinkReset", AssistantLexiconL10n.merge(base: [
            "恢复官方", "官方链接", "换回官方", "恢复.*链接", "重置.*链接",
            "快捷指令链接", "链接恢复", "链接重置",
            "official link", "official shortcut", "restore.*link", "reset.*shortcut",
            "default shortcut"], AssistantLexiconL10n.capShortcutLinkReset)),
        ("diagnosticsClear", AssistantLexiconL10n.merge(base: [
            "清诊断", "清除诊断", "清掉诊断", "清空诊断", "诊断清", "诊断记录清",
            "清.*诊断", "删掉诊断", "诊断.*清掉", "诊断.*清了",
            "clear.*diagnostic", "reset.*diagnostic", "wipe.*diagnostic"],
            AssistantLexiconL10n.capDiagnosticsClear)),

        // —— 导入备份 / 报税导出（2026-09-01 波 2 · B2-07 / B2-08）
        //
        // ⚠️⚠️ **导入必须排在导出之前**：导出那一族收着 `backup`（宽条目），
        //    而「import my backup」逐字含着它 —— 排在后面的话，一句**导入**
        //    会被答成一张「导出账本」的确认卡，也就是**做了相反的事**。
        //    ⭐ 这正是路由词表此前**刻意收窄避开导入**的那条约定
        //    （导出那一族的碑：「⛔ 裸的『备份』不收…收窄成动作形态之后
        //    它不再抢走导入那一句」）—— 本波把导入放开，那条收窄照旧留着，
        //    两条合起来才是完整的分工。
        // ⛔ **裸的 `import` 不收**：`important` 里正夹着它（同 `tax`/`taxi`、
        //    `Asda`/`as`、`Europa`/`euro` 那三条）。收的是词组。
        ("importLedger", AssistantLexiconL10n.merge(base: [
            "导入", "导进来", "导进去", "恢复备份", "备份.*导入", "备份.*导进",
            "把备份.*导", "换手机.*导", "迁移过来", "还原备份",
            "import my", "import the", "import that", "import a backup",
            "import backup", "importing", "restore my backup", "restore.*backup",
            "bring.*backup"],
            AssistantLexiconL10n.capImportLedger)),
        // ⚠️ **必须排在导出之前**：导出那一族的宽条目就是「导出」两个字，
        //    而这一条的每一句几乎都含着它。
        // ⛔ **裸的 `tax` 不收**（`taxi`）；中文侧「税」是单字，收的是「报税」「税务」。
        ("exportTaxYear", AssistantLexiconL10n.merge(base: [
            "报税", "税务", "税年", "税务标记", "报税要用", "报税用的",
            "税.*导出", "导出.*税",
            "tax year", "tax return", "tax-relevant", "for tax", "taxes",
            "export.*tax", "tax.*export"],
            AssistantLexiconL10n.capExportTaxYear)),

        // —— 导出账本（2026-08-19 W2，AI 配动词能力审计 B7）
        //
        // ⚠️ **必须排在 App 锁之前**：App 锁那一族收着「加密」「上锁」，而
        //    「把账本导出来存一份，别人看不到」这类句子两族都沾 —— 说「导出/备份」
        //    的人要的是一份文件。
        // ⛔ **裸的「备份」不收**（理由同动词表那一条：「把备份导进来」是导入）。
        // ⚠️ `csv` / `json` 收进来是**格式词兼话题词**：说得出格式的人一定在说导出，
        //    而这两个串短到 3–4 个字符 —— 它们在这张表里安全，因为这张表只在动词
        //    已经判成 `configure` 之后才查（同「报销」那条宽条目的判据）。
        ("exportLedger", AssistantLexiconL10n.merge(base: [
            "导出", "备份一下", "备份出来", "存一份", "导出账本", "账本导出",
            "换手机", "换机", "存到文件", "发给我自己",
            "csv", "json", "表格", "excel", "export to numbers", "open in numbers", "numbers spreadsheet",
            "export", "backup", "save a copy",
            "spreadsheet", "new phone"], AssistantLexiconL10n.capExportLedger)),

        // —— App 锁三件套
        ("appLockDisable", AssistantLexiconL10n.merge(base: ["关掉锁", "关闭锁", "不要锁", "取消锁", "关掉 app 锁", "关掉app锁",
                            "锁关掉", "锁关闭",
                            "turn off.*lock", "disable.*lock"], AssistantLexiconL10n.capAppLockDisable)),
        ("appLockGrace", AssistantLexiconL10n.merge(base: ["宽限", "重新验证", "多久锁", "马上锁", "立刻锁", "立即锁",
                          "切出去就锁", "马上就锁", "立刻就锁",
                          "grace", "ask again", "lock immediately"], AssistantLexiconL10n.capAppLockGrace)),
        ("appLockEnable", AssistantLexiconL10n.merge(base: ["开启锁", "打开锁", "加密", "上锁", "app 锁", "app锁", "应用锁",
                           "app lock", "lock the app"], AssistantLexiconL10n.capAppLockEnable)),
    ]

    // MARK: 成对能力（开 ↔ 关 / 建 ↔ 删）

    /// **互为反面的能力对**。⭐ 这张表是「单候选捷径会把方向做反」那个 bug 的修法
    /// （§7-工程-17，2026-08-18 轮 R-H 修）。
    ///
    /// 病灶长这样：上面那张表里，每一族的**宽**条目（`budgetSet` 的标记就是「预算」
    /// 两个字、`moduleEnable` 的标记就是「模块」两个字）会命中该话题的**任何**句子，
    /// 而**窄**条目（`budgetClear` / `moduleDisable`）只收得到列举得出来的那几种说法。
    /// 于是「把预算关掉」「年化那段不用显示了」这类句子只命中宽的那一条 ——
    /// 而 `pickCapability` 的单候选捷径**零模型调用直接采纳**，
    /// 用户说「关」，确认卡上写「开」。⭐ 这是本仓最贵的一种缺陷形状：
    /// 不是答非所问，是**做了相反的事还回一句「已改」**。
    ///
    /// ⛔ 修法**不是**给窄条目补一条只对那句话有效的标记（那是对着 held-out 调分）。
    /// 修法是：**单候选时把它的反面一起送进候选集**，让模型在「开 / 关」两个选项之间
    /// 读方向词 —— 那正是模型擅长而关键词表不擅长的事。
    ///
    /// 收表标准（⚠️ ⛔ 别为了让某句话变绿往里加）：**两条能力对同一个东西做相反的事，
    /// 且其中一条的标记是个方向无关的话题词**。今天恰好十二对：
    /// **九对开/关**（预算、存钱目标、模块、App 锁、金额模糊、≈ 符号、刷卡记账回执、
    /// 回顾 AI 短评、**功能库概念卡**）+ **三对建/删**（分类、规则、周期账）。
    /// ⚠️ 波 1 的其余六条**都没有反面**（`counterpart` 为 nil）：三条读零写入、
    /// 而「再弹一次回顾 / 恢复官方链接 / 清诊断」的反面在 App 里根本不存在
    /// （逐条理由写在各自那条能力上）—— ⛔ 别为了「看起来齐整」给它们编一条。
    /// ⚠️ 波 2 的其余四条同样没有反面：「跳过这一期 / 按实际金额确认这一期」的反面
    /// 是把到期日拨回去（不是一条能力），「导入 / 报税导出」压根没有相反方向。
    /// ⚠️ 往下面那张表加一对就得**同步改这个数与括号里的点名** —— 这块碑已经漏结过两轮
    /// （R-I 的存钱目标、R-K 的金额模糊），只把数字改对挡不住第三次。同一份口径还写在
    /// `CapabilityRegistryTests.counterpartsAreDeclaredAndSymmetric`
    /// （那边按序数点名：金额模糊 = 第五对开/关、≈ 符号 = 第六对、刷卡记账回执 = 第七对）。
    /// ⚠️ `recurringSetActive`（暂停/恢复）与**行密度**（`rowDensitySet`，默认/紧凑两档）
    /// **不在表里**：它们各自一条能力就管两个方向，没有「反面是另一条」这回事。
    ///
    /// ⚠️⚠️ 这里是 **String 侧的镜像**，权威声明在 `CapabilityRegistry` 的
    /// `Capability.counterpart`（本文件不许 import App —— 见文件头那段碑）。
    /// 两张表由 `CapabilityRegistryTests.counterpartTablesAgree` 逐条对拍，漂了就红 ——
    /// 同 `AssistantDeltaSchema.moduleKeys` ↔ `ModuleRegistry.aiValueDomain` 那对读者。
    static let opposites: [(String, String)] = [
        ("budgetSet", "budgetClear"),
        ("savingsGoalSet", "savingsGoalClear"),
        ("moduleEnable", "moduleDisable"),
        ("appLockEnable", "appLockDisable"),
        ("categoryCreate", "categoryDelete"),
        ("ruleUpsert", "ruleDelete"),
        ("recurringAdd", "recurringDelete"),
        // 显示变体②（R-K）。行密度为什么不在表里，见上面那块碑的排除项那一条。
        ("amountBlurEnable", "amountBlurDisable"),
        // ≈ 符号显示（2026-08-31 ②，同金额模糊那对的形状）。
        ("approxSymbolEnable", "approxSymbolDisable"),
        // 刷卡记账回执（2026-08-31，同上）。
        ("walletReceiptEnable", "walletReceiptDisable"),
        // 回顾 AI 短评（2026-09-01 B1-06，形状逐字照上面三对）。
        ("reviewRemarkEnable", "reviewRemarkDisable"),
        // ⭐ 功能库概念卡（2026-09-01 波 2 · B2-01）：**第九对**开/关。
        //    ⚠️ 它满足收表标准的两条：两条能力对同一张卡做相反的事，
        //    且 `conceptCardEnable` 的标记里有方向无关的话题词（「pockets」「往来这一块」）。
        ("conceptCardEnable", "conceptCardDisable"),
        // ⚠️⚠️ **次数卡那三条（波 5 · B5-05）⛔ 一条都不进这张表 —— 本波实测改判。**
        //
        // 这张表的收表标准写在上面那块碑上，逐字是：一族里的**宽**条目
        // （`budgetSet` 的标记就是「预算」两个字）会命中该话题的**任何**句子，
        // 而**窄**条目只收得到列举得出来的那几种说法 ⇒ 单候选捷径会把「关」做成「开」。
        // ⭐ **次数卡这三条里没有宽条目**：每一条的标记都自带方向词
        //   （只数 / 再数 / 别数 · count only / also count / stop counting ·
        //    compte seulement / compte aussi / arrête de compter），
        //   于是单候选捷径在这一族上**本来就是对的**。
        // ⚠️⚠️ **而硬凑一对是有代价的，本波实测到了**：把 add ↔ remove 登记成一对之后，
        //   「次数卡别数奶茶了」的候选从**一条**（零模型、确定性）变成两条，
        //   而模型在 P6 上把它答成了 `tallyCountedAdd` —— **一次方向读反**
        //   （波 3 整批修的正是这一族错）。撤掉这一对之后它回到零模型调用。
        // ⇒ 通则：**只有那一族里存在「方向无关的话题词」时才登记 `opposites`**；
        //   三条都带方向词的族登记它 = 把一次确定性命中换成一次掷骰子。
    ]

    /// 「读一项设置」那条能力的键。⚠️ 这里是 **String 侧的镜像**（本文件不许 import App ——
    /// 见文件头那段碑），权威声明是 `CapabilityKey.settingsRead`；
    /// `AssistantRouterTests` 那条穷举会验它是一个真的 `CapabilityKey`。
    static let readKey = "settingsRead"

    /// ⭐⭐ **报税导出 ↔ 整本导出的代码侧分岔**（2026-09-02 波 3，还波 2 那笔在案的账）。
    ///
    /// ## 病例（波 2 收账批实跑坐实，留在案上的两条失败）
    /// 「把 2025 年报税要用的导出来」与葡语的「exportar os dados fiscais」——
    /// 代码先验**是对的**（候选 `[exportTaxYear, exportLedger]`，顺序也对），
    /// 红的是**模型那一跳**：两条候选里它一条都选不出来（`got=<none>`，连跑两轮同样结果）。
    /// ⭐ 英文那一句（held-out）是绿的 ⇒ 值域 / 顺序 / 说明句都成立，问题只在那一跳。
    ///
    /// ## 修法 = **在先验层把候选收成一条**（⛔ 不是调 prompt、⛔ 不是改语料）
    /// 这与波 1 那条「读优先收窄」**逐字同一个形状、同一条理由**：两条候选一起送进模型时，
    /// 模型看到的是两个裸 rawValue，而这个仓库对这一族的既有答案是
    /// 「**那一格根本不该只交给模型**」（P9 的碑）。
    ///
    /// ## 判据为什么站得住
    /// 这两条同时命中**只有一种成因**：句子里既有「导出」（`exportLedger` 的宽条目）
    /// 又有一个**税务词组**（`exportTaxYear` 的标记全是词组，⛔ 裸的 `tax` 一个都没收）。
    /// 一句同时说了这两件事的话，只可能是在导出税务那一份 —— 整本账的导出没有理由提税。
    ///
    /// ## 失败方向
    /// 收窄错了 = 摆一张「导出 2025 年税务标记」的确认卡（**卡上点名了年份与笔数**，
    /// 用户一眼看得见、取消再说一句）；不收窄 = 一句清清楚楚的话落成
    /// 「我没看出你想做哪件事」（zh/pt），或者在词表修好之前**确定性地导出整本账**（更宽）。
    static let taxExportKey = "exportTaxYear"
    static let exportKey = "exportLedger"

    // MARK: 方向词先验（B097 ④，2026-10-19 assistant-1；审查修补三轮，第三轮起改成「整句白名单」）

    /// ⭐⭐ **句子自己把方向说清楚了 ⇒ 不再把反面摆进候选让模型二选一**（P6 在案失败三条的修法）。
    ///
    /// 病例（现行 AFM 3 golden `scripts/ailab/golden/P6.txt` 的三条 FAIL，宿主 Core Advanced 档）：
    ///  · 「把预算关掉」：标记表里没有「预算关掉」这个语序 ⇒ 候选只命中宽条目 budgetSet ⇒ 补反面 [budgetSet, budgetClear] ⇒ 模型选 budgetSet
    ///    （**关 → 开**，`opposites` 那块碑说的本仓最贵的一种形状）。⚠️ 那一句是 held-out，⛔ 没对着它调；
    ///  · 「把金额糊掉，别让旁边的人看见」：先验 [amountBlurEnable]（对的）⇒ 补反面 ⇒ 模型选 amountBlurDisable（后半句的「别」把它带反了）；
    ///  · 「以后星巴克都算餐饮，之前的也一起改」：先验 [ruleUpsertWithHistory, ruleUpsert]（对的那条排第一）⇒ 模型选 ruleUpsert。
    ///
    /// ⚠️⚠️ **第三轮审查修补（2026-10-20）：判据改成「整句白名单」，⛔ 不再是「证据词 + 闸」**。前两稿都是「一侧的证据词 + 一串闸
    /// （整句无否定 / 无撤销 / 无条件 / 无零值 …）」，审查带模型与零模型实跑证明这条路天生漏族 —— 每补一张闸词表，下一族说法照旧从缝里过去，
    /// 而它是**零模型定案**，会推翻模型本来答对的那一格（审查证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/model/reports/rev3-m1.md` / `rev3-m4.md` / `rev3-m5.md`、零模型 34 句）：
    ///  · 金额模糊「开」（第二稿：小句开头的祈使形状）：「Blur my amounts was turned on by mistake」「Blur amounts by mistake」
    ///    「Blur my amounts has been on all day and I hate it」（带模型：改前模型都选 amountBlurDisable，第二稿零模型定成 amountBlurEnable）、
    ///    「Blur my amounts keeps turning itself on」「Hide the amounts setting is stuck」「把金额糊掉了，手滑」—— 小句开头像祈使，整句在抱怨 / 报错；
    ///  · 预算「关」：禁止 / 避免（「禁止删除预算」「严禁关掉预算」「避免关掉预算」「休想取消预算」「Supprimer le budget est interdit」
    ///    「Das Budget löschen ist verboten」）、拒绝 / 反对（「我拒绝取消预算」「我反对关掉预算」「取消预算这个主意太糟了」）、改主意
    ///    （「取消预算，算了，还是留着吧」「Cancel my budget — actually, keep it」「Turn off the budget. On second thought, leave it on」）、
    ///    动作的宾语不是预算本身（「预算里删掉餐饮」「预算关掉提醒」「Turn off budget alerts」「取消餐饮的预算」「Turn off the budget for dining」）——
    ///    第二稿一律零模型定成 budgetClear。
    /// ⇒ **只在整句（一个小句，锚定 ^…$）恰好是白名单里的一条祈使句时才零模型定案**，别的一律交模型（04e0da2c 的落点：先验 + 反面二选一）：
    ///  ① 预算关掉：「（请 / 帮我）把（我的）（月）预算（给我）关掉 / 取消 / 删掉 / 去掉（吧）」「关掉 / 取消（我的）（月）预算（吧）」
    ///     「(please) turn off / cancel / delete / get rid of (my) (monthly) budget (please)」，四语同形（`AssistantLexiconL10n.cBudgetClearSentences`）；
    ///  ② 预算设值：「（把）（月）预算设成 / 改成 / 调到 + 一个**非零**的数（+ 钱的单位）」「set / change / raise my budget to + 数」，四语同形
    ///     （`cBudgetSetSentences`）—— 「改成 0 / 不限 / nothing / à zéro」不在白名单里（两侧都说得通），自然交模型；
    ///  ③ 金额模糊「开」：「（把）（我的）金额（都）（给我）糊掉 / 隐藏 / 遮住（吧）」「隐藏金额」「(please) blur / hide (the|my|all) amounts
    ///     (please)」，四语同形（`cBlurOnSentences`）；**唯一容许的第二个小句**是「别让 … 看见 / 免得被看见」这种目的从句（整句锚定，
    ///     `privacyPurposeClauseCJK`）—— 它说的就是要遮；英文的「so nobody can see」写在同一条白名单的尾巴上；「关」那一侧一律交模型；
    ///  ④ 规则连历史：恰好两个小句，第一个小句命中规则（`ruleUpsert` 的标记），第二个小句**整句**就是「之前 / 以前的也一起改」
    ///     「and fix the old ones too」「et aussi les anciennes」这类明说要动历史的话（`ruleHistoryClausesCJK` / `…Latin`，四语 `cRuleHistoryClauses`）。
    /// 白名单之外的东西（禁止 / 避免 / 拒绝 / 改主意 / 手滑 / 抱怨 / 提醒 / 某一类的预算 / 现状描述 …）一个都不必列：它们让锚定落空，句子回到模型。
    /// 另外几道闸照旧（只会让先验更少出手，判多 = 交模型）：问句形状、整句被否决、整句有否定词、撤销 / 条件说法，以及第三轮新加的
    /// 改主意 / 拒绝 / 禁止 / 手滑 / 抱怨 / 现状说法（`mentionsHesitationOrObjection`，规则那一条的第一个小句是开放词，靠它兜）。
    /// ⚠️ 只在候选**全部落在那一对里**时才生效（「把预算关掉，顺便把模糊打开」两对都在 ⇒ 不碰）。
    /// ⚠️ 失败方向：白名单漏 = 交模型二选一（04e0da2c 的落点）；白名单错 = 一张零模型定的方向卡（卡上点名了动作，取消即可）——
    ///    所以白名单只收「动词 + 宾语就是那个设置本身」的整句，⛔ 不收任何开放词。
    static let cjkPolitePrefix = #"(?:请你?|麻烦你?|帮我|帮忙|给我)?"#
    static let cjkBudgetOwner = #"(?:我的|这个|现在的)?(?:每月的?|每个月的?|一个月的?|月度的?|本月的?|月)?"#
    static let cjkBudgetClearVerbs = #"(?:关掉|关闭一下|关闭|关一下|关上|取消一下|取消掉|取消|删一下|删掉|删除|去掉|撤掉|撤销|清掉|清空|清除|停掉|停用|拿掉)"#
    /// 「了」结尾的关 / 删（「预算关了」不带「把 / 给我」时可能是在报告现状 ⇒ 只在把字句、「给我 / 帮我」或句末「吧」里收）。
    static let cjkBudgetClearLeVerbs = #"(?:关了|删了|撤了|停了|清了|取消了|去了)"#
    static let cjkSentenceParticle = #"(?:吧|啊|呀)?"#
    /// ⭐ AW3 ⑭（2026-10-31，S-52 余项）：「先 / 暂时 / 暂且」—— 撤 / 关之前的「先这样」副词。「预算**先撤了**」修前候选只命中宽条目 budgetSet、
    ///   补反面交模型二选一；「先」在这里只说「暂时」，⛔ 不改方向，而且有了它「…撤了 / 关了」就不是报告现状（「预算先撤了」不会是一句陈述）。
    static let cjkForNow = #"(?:先|暂时|暂且)"#
    static let budgetClearSentencesCJK: [String] = [
        "^" + cjkPolitePrefix + "(?:先)?(?:把|将)" + cjkBudgetOwner + "预算" + cjkForNow + "?(?:给我|帮我)?(?:" + cjkBudgetClearVerbs + "|" + cjkBudgetClearLeVerbs + ")" + cjkSentenceParticle + "$",
        "^" + cjkPolitePrefix + cjkBudgetOwner + "预算(?:给我|帮我)(?:" + cjkBudgetClearVerbs + "|" + cjkBudgetClearLeVerbs + ")" + cjkSentenceParticle + "$",
        "^" + cjkPolitePrefix + cjkBudgetOwner + "预算" + cjkForNow + "?" + cjkBudgetClearVerbs + cjkSentenceParticle + "$",
        "^" + cjkPolitePrefix + cjkBudgetOwner + "预算" + cjkBudgetClearLeVerbs + "吧$",
        // ⭐ AW3 ⑭：「预算先撤了 / 预算暂时关了」—— 带「先」的「了」字句（碑在 `cjkForNow`）。
        "^" + cjkPolitePrefix + cjkBudgetOwner + "预算" + cjkForNow + cjkBudgetClearLeVerbs + cjkSentenceParticle + "$",
        "^" + cjkPolitePrefix + cjkBudgetClearVerbs + cjkBudgetOwner + "(?:的)?预算" + cjkSentenceParticle + "$",
    ]
    /// 一个**非零**的数（阿拉伯数码 / 中文数词，⛔ 0 / 零起头的都不收）+ 可选的钱的单位。
    static let cjkPositiveAmount = #"(?:[£$€¥￥]\s*)?(?:[1-9][0-9]{0,2}(?:,[0-9]{3})+(?:\.[0-9]+)?|[1-9][0-9]*(?:\.[0-9]+)?|[一二两三四五六七八九十][一二两三四五六七八九十百千万零]*)(?:k|千|万)?(?:块钱|块|元|镑|英镑|欧元|欧|刀|美元|美金|港币|日元|人民币)?"#
    static let budgetSetSentencesCJK: [String] = [
        "^" + cjkPolitePrefix + "(?:把|将)?" + cjkBudgetOwner + "预算(?:给我|帮我)?(?:设成|设为|设到|设置成|设置为|改成|改为|改到|调成|调到|调为|定成|定为|定在|提高到|提到|涨到|加到|降到|降低到|减到|调高到|调低到)" + cjkPositiveAmount + cjkSentenceParticle + "$",
        // 「预算 → 1500」「预算：1500」：话题 + **分隔符** + 一个非零的数（+ 每月）就是整句（同英文那条，推导自 audit dev `cf-en-emoji`「budget → 1000 💸」；
        //   ⛔ 两侧都说得通的「改成 0 / 不限」不在这里：数必须非零）。⚠️ 第 4 轮修补：分隔符**必须有** —— 第三轮那条把它写成可选，
        //   收进了「话题 + 数」直接相连的写法，而那一写法只有 held-out 句子支持（只量不调，README「污染清单」）。
        "^" + cjkBudgetOwner + "预算(?:→|->|=|:|：)" + cjkPositiveAmount + "$",
        // 「把预算改一下」「调整一下预算」：要改、没说改成多少 ⇒ budgetSet（落「改成多少？」那一问，碑在 `SmartSettingsView.resolveConfigure`）。
        "^" + cjkPolitePrefix + "(?:把|将)?" + cjkBudgetOwner + "预算(?:给我|帮我)?(?:改一下|调一下|改改|调调|调整一下|调整|修改一下|修改)" + cjkSentenceParticle + "$",
        "^" + cjkPolitePrefix + "(?:调整一下|调整|修改一下|修改|改一下|调一下)" + cjkBudgetOwner + "(?:的)?预算" + cjkSentenceParticle + "$",
    ]
    /// 句首客气话（「can you / could you」是请求、⛔ 不是是非问 —— 同 `polarQuestionHeadPattern` 那条；句末带问号的整句先被问句闸挡掉）。
    static let enPolitePrefix = #"(?:(?:please|pls|plz|just|ok|okay|hey)\s+)?(?:(?:can|could|would|will)\s+you\s+(?:please\s+)?)?"#
    static let enPoliteTail = #"(?:\s+(?:please|pls|plz|now|for me|thanks|thank you))?"#
    static let enBudget = #"(?:(?:my|the|our)\s+)?(?:monthly\s+)?budget"#
    /// ⭐ AW3 ⑭：「for now」类时间尾巴（同 `cjkForNow`：只说「暂时」，⛔ 不改方向）。只进关预算那一族。
    ///   ⚠️「for the moment」⛔ 不收：整句先被存疑信号接走（`configDoubtSignal` 返回 `.retraction`，修前修后都摆 chips），收进来也是死条目。
    static let enForNowTail = #"(?:\s+(?:for\s+now|for\s+the\s+time\s+being))?"#
    static let budgetClearSentencesEN: [String] = [
        "^" + enPolitePrefix + #"(?:turn|switch|shut)\s+off\s+"# + enBudget + enForNowTail + enPoliteTail + "$",
        "^" + enPolitePrefix + #"(?:turn|switch|shut)\s+"# + enBudget + #"\s+off"# + enForNowTail + enPoliteTail + "$",
        "^" + enPolitePrefix + #"(?:cancel|delete|remove|clear|disable|deactivate|scrap|ditch|drop|kill|get rid of)\s+"# + enBudget + enForNowTail + enPoliteTail + "$",
    ]
    static let enPositiveAmount = #"[£$€]?\s*(?:[1-9][0-9]{0,2}(?:,[0-9]{3})+|[1-9][0-9]*)(?:\.[0-9]+)?\s*(?:k|grand|pounds?|quid|euros?|dollars?|bucks|£|€)?"#
    static let budgetSetSentencesEN: [String] = [
        "^" + enPolitePrefix + #"(?:set|change|raise|lower|increase|decrease|bump|put|make|update)\s+(?:my|the|our)\s+(?:monthly\s+)?budget\s+(?:up\s+|down\s+)?(?:to|at)\s+"# + enPositiveAmount + #"(?:\s+(?:a|per)\s+month)?"# + enPoliteTail + "$",
        // 「budget → 1000」「monthly budget: 900」：话题 + 一个非零的数就是整句。
        #"^(?:(?:my|the)\s+)?(?:monthly\s+)?budget\s*(?:→|->|=|:)\s*"# + enPositiveAmount + #"(?:\s+(?:a|per)\s+month)?$"#,
        // 「change / adjust / update my budget」：要改、没说改成多少 ⇒ budgetSet（落「改成多少？」那一问）。
        "^" + enPolitePrefix + #"(?:change|adjust|update|edit|modify|tweak)\s+"# + enBudget + enPoliteTail + "$",
    ]
    static let cjkBlurAmounts = #"(?:我的|所有的?|全部的?|账上的|屏幕上的?|页面上的?)?(?:金额|数字|余额|数额)"#
    static let blurOnSentencesCJK: [String] = [
        "^" + cjkPolitePrefix + "(?:把|将)?" + cjkBlurAmounts + "(?:都|全|全部)?(?:给我|帮我)?(?:糊掉|糊上|糊一下|糊起来|模糊掉|模糊一下|模糊处理|模糊起来|模糊|遮住|遮一下|挡住|挡一下|藏起来|藏一下|藏住|隐藏起来|隐藏|盖住)" + cjkSentenceParticle + "$",
        "^" + cjkPolitePrefix + "(?:糊掉|模糊掉|模糊一下|模糊处理|模糊|遮住|遮一下|挡住|藏起来|隐藏|盖住)(?:一下)?" + cjkBlurAmounts + cjkSentenceParticle + "$",
    ]
    /// 第二个小句**整句**就是「免得被看见」的目的从句（金额模糊「开」唯一容许的第二个小句）。
    static let privacyPurposeClauseCJK = #"^(?:(?:别|不要|不想|不能|不)让[^，。！？；,.!?]{0,10}?看(?:见|到|清)(?:了|吧)?|(?:免得|以免|省得)[^，。！？；,.!?]{0,10}?看(?:见|到|清)(?:了)?|(?:别人|旁人|其他人|人家|旁边的人)(?:别|不要|不能|不会)看(?:见|到|清)(?:了)?)$"#
    static let enBlurAmounts = #"(?:(?:the|my|all|all the|all my|our|those|these)\s+)?(?:amounts?|numbers?|figures?|balances?|totals?|money|spending|values?|prices?|digits?)"#
    /// 「so nobody can see」这种目的尾巴（只收**否定的看见**：nobody / no one 能看见、people / others 看不见）。
    static let enPrivacyPurposeTail = #"(?:\s+so\s+(?:that\s+)?(?:(?:nobody|no one|no-one|noone)\s+(?:can|could|will)\s+(?:see|read)|(?:people|others|they|strangers|anyone|everyone|colleagues|my colleagues)\s+(?:can't|cannot|can not|won't|couldn't)\s+(?:see|read))(?:\s+(?:them|it|my screen|anything))?)?"#
    static let blurOnSentencesEN: [String] = [
        "^" + enPolitePrefix + #"(?:blur|hide|mask|obscure|conceal|cover up)\s+(?:out\s+|up\s+)?"# + enBlurAmounts + enPoliteTail + enPrivacyPurposeTail + "$",
    ]
    /// 规则连历史：第二个小句**整句**就是明说要动历史的话。
    static let ruleHistoryClausesCJK: [String] = [
        #"^(?:把|连)?(?:之前|以前|过去|历史|已经记过)(?:的|那些|的那些)?(?:账|记录|那些账)?(?:也|都)(?:一起|一并|全部|都)?(?:改|改掉|改了|改一下|改过来|算进去|算上|归过去|归进去)(?:吧|了|掉)?$"#,
        #"^(?:把|连)?(?:之前|以前|过去|历史)(?:的|那些|的那些)?(?:账|记录)?(?:也)?一起(?:改|改掉|改了|改过来)(?:吧|了)?$"#,
    ]
    static let ruleHistoryClausesLatin: [String] = [
        #"^(?:and\s+)?(?:also\s+)?(?:fix|change|update|move|recategori[sz]e|re-?file|do)\s+(?:all\s+)?(?:the\s+|my\s+)?(?:old|past|previous|existing|earlier)\s+(?:ones|entries|transactions|records)(?:\s+(?:too|as well|also))?(?:\s+please)?$"#,
        #"^(?:and\s+)?(?:also\s+)?apply\s+(?:it|this|that)\s+to\s+(?:all\s+)?(?:the\s+|my\s+)?(?:old|past|previous|existing|earlier)\s+(?:ones|entries|transactions|records)(?:\s+(?:too|as well))?$"#,
        #"^(?:and\s+)?(?:the\s+)?(?:old|past|previous|existing)\s+(?:ones|entries)\s+(?:too|as well)$"#,
        #"^(?:and\s+)?(?:do it\s+)?retroactively$"#,
    ]
    static let historyVetoPatternCJK = #"(?:之前|以前|过去|历史|老账|旧的|已经记过)[^，。！？；,.!?]{0,6}?(?:不用|不要|别|不必|就算了|不动|别动|保持|不改)|(?:不用|不要|别|不必)(?:改|动)[^，。！？；,.!?]{0,4}?(?:之前|以前|过去|历史|老账|旧的)"#
    static let historyVetoPatternLatin = #"\b(?:not|don't|dont|do not|leave|without|except)\b[^.,;!?]{0,20}?\b(?:past|previous|old|existing|earlier)\b|\b(?:past|previous|old|existing|earlier)\s+(?:ones|entries)\b[^.,;!?]{0,12}?\b(?:alone|as they are|untouched|unchanged)\b"#

    /// 整句的**否定词**（中英；四语在 `AssistantLexiconL10n.cNegationWords`）。读者：`directionPrior` 与 `AssistantDeltaSchema.immediateGracePrior`
    /// 的「整句一个否定词都不许有」那道闸（审查修补）。
    static let negationCJK = #"[不别没甭莫勿]"#
    static let negationLatinEN = #"\b(?:don't|dont|do not|does not|doesn't|did not|didn't|never|not|no|nope|won't|wont|cannot|can't|cant|without|nor|isn't|aren't|wasn't|weren't|shouldn't|wouldn't|couldn't|haven't|hasn't|hadn't|nobody|nothing|none)\b"#
    /// 目的从句「别让 … 看见 / 免得被看见 / 别人别看到 / so nobody can see」里的否定说的是**要遮**（P6「把金额糊掉，别让旁边的人看见」）⇒ 先剪掉再查否定词。
    static let privacyPurposeCJK = #"(?:别|不要|不想|不能|不)让[^，。！？；,.!?]{0,10}?看(?:见|到|清)|(?:免得|以免|省得)[^，。！？；,.!?]{0,10}?看(?:见|到|清)|(?:别人|旁人|其他人|人家|旁边的人)[^，。！？；,.!?]{0,4}?(?:别|不要|不能|不会)看(?:见|到|清)"#
    static let privacyPurposeLatin = #"\bso\s+(?:that\s+)?(?:people|others|they|nobody|no one|no-one|anyone|everyone|strangers)\b[^.,;!?]{0,25}?\b(?:see|sees|seeing|read|reads|look|looks)\b"#
    /// 撤销 / 恢复 / 条件（整句交模型：「把预算关掉的那一步撤销」是要把预算恢复；「如果超了就把预算关掉」是条件，App 不做条件开关）。
    static let reversalOrConditionCJK = #"撤销|撤回|恢复|还原|如果|要是|假如|万一|的话|等到|到时候"#
    static let reversalOrConditionLatin = #"\b(?:undo|revert\w*|restor\w*|bring back|put back|turn back on|re-?enabl\w*|re-?activat\w*|if|unless|when|whenever|once|rétabli\w*|retabli\w*|si|quand|lorsque|rückgängig|rueckgaengig|wiederherstell\w*|wieder her|wenn|falls|sobald|deshac\w*|deshaz|restaur\w*|cuando|desfaz\w*|desfaç\w*|repor|repõe|quando|caso)\b"#
    /// ⭐ 第三轮审查修补：**改主意 / 拒绝 / 反对 / 禁止 / 避免 / 手滑 / 抱怨 / 现状**说法（中英；四语在 `AssistantLexiconL10n.cHesitationWords`）——
    /// 命中就整句交模型（读者 `directionPrior` 与 `AssistantDeltaSchema.immediateGracePrior`）。⚠️ 它只是**多一道让先验少出手**的闸：
    /// 白名单本身已经把这些句子挡在外面（锚定落空），这一道兜的是规则连历史那条的第一个小句（开放词）。宁宽勿窄（判多 = 交模型）。
    static let hesitationCJK = #"算了|还是|保留|留着|先留|再说|再想想|考虑一下|拒绝|反对|禁止|严禁|不许|不准|避免|防止|休想|想都别想|不可能|手滑|误开|误点|误触|误按|不小心|搞错|弄错|错了|(?<!麻)烦|讨厌|为什么|为啥|怎么|老是|总是|一直|每次|现在|目前|卡住|主意|夸张|有必要"#
    static let hesitationLatinEN = #"\b(?:actually|on second thoughts?|second thoughts|changed my mind|change of mind|wait|keep it|keep them|leave it|leave them|never ?mind|forget it|refus\w*|object\w*|forbid\w*|prohibit\w*|avoid\w*|refrain\w*|prevent\w*|out of the question|no way|over my dead body|mistak\w*|accident\w*|by error|in error|hate|hates|annoy\w*|why|stuck|keeps|again|currently|right now|every time|still|idea|instead|rather)\b"#

    static func regexHit(_ pattern: String, _ text: String, caseInsensitive: Bool = true) -> Bool {
        text.icuRange(of: pattern, options: caseInsensitive ? [.regularExpression, .caseInsensitive] : .regularExpression) != nil
    }

    /// 整句里有没有一个否定词（六语；碑见上）。
    static func mentionsNegation(_ utterance: String) -> Bool {
        let compact = AssistantRouterRules.normalize(utterance)
            .icuReplacingOccurrences(of: privacyPurposeCJK, with: "", options: .regularExpression)
        if regexHit(negationCJK, compact, caseInsensitive: false) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
            .icuReplacingOccurrences(of: privacyPurposeLatin, with: " ", options: [.regularExpression, .caseInsensitive])
        if regexHit(negationLatinEN, spaced) { return true }
        return AssistantLexiconL10n.cNegationWords.contains { regexHit($0.pattern, spaced) }
    }

    static func mentionsReversalOrCondition(_ utterance: String) -> Bool {
        regexHit(reversalOrConditionCJK, AssistantRouterRules.normalize(utterance), caseInsensitive: false)
            || regexHit(reversalOrConditionLatin, LedgerSentenceRules.spacedNormalize(utterance))
    }

    /// 改主意 / 拒绝 / 禁止 / 手滑 / 抱怨 / 现状说法（六语；碑见上）。
    static func mentionsHesitationOrObjection(_ utterance: String) -> Bool {
        if regexHit(hesitationCJK, AssistantRouterRules.normalize(utterance), caseInsensitive: false) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        if regexHit(hesitationLatinEN, spaced) { return true }
        return AssistantLexiconL10n.cHesitationWords.contains { regexHit($0.pattern, spaced) }
    }

    /// 整句的那一个小句（白名单要锚定的就是它）。`allowPurposeClause`：第二个小句**整句**是「免得被看见」的目的从句时剪掉它（只给金额模糊「开」用）。
    /// 两个以上小句 ⇒ nil（⛔ 不猜哪一句是主指令）。
    static func singleClause(_ utterance: String, allowPurposeClause: Bool = false) -> (compact: String, spaced: String)? {
        var clauses = LedgerSentenceRules.clauses(in: utterance)
        if allowPurposeClause, clauses.count == 2,
           regexHit(privacyPurposeClauseCJK, AssistantRouterRules.normalize(clauses[1]), caseInsensitive: false) {
            clauses.removeLast()
        }
        guard clauses.count == 1 else { return nil }
        // 表情不算词（「budget → 1000 💸」「预算 → 1500 💰」）。
        let clause = String(String.UnicodeScalarView(clauses[0].unicodeScalars.filter {
            !($0.properties.isEmojiPresentation || $0.properties.generalCategory == .otherSymbol)
        }))
        let spaced = LedgerSentenceRules.spacedNormalize(clause).trimmingCharacters(in: .whitespaces)
        return (AssistantRouterRules.normalize(clause), spaced)
    }

    /// 那一个小句是不是整句命中一条白名单（中文串跑 `compact`，拉丁串跑 `spaced`；四语表跑 `spaced`）。
    static func wholeClauseMatches(_ clause: (compact: String, spaced: String), cjk: [String], latin: [String],
                                   l10n: [(lang: AssistantLexiconLanguage, pattern: String)]) -> Bool {
        cjk.contains { regexHit($0, clause.compact, caseInsensitive: false) }
            || latin.contains { regexHit($0, clause.spaced) }
            || l10n.contains { regexHit($0.pattern, clause.spaced) }
    }

    /// 预算那一对：整句是关掉 ⇒ budgetClear；整句是设成一个非零的数 ⇒ budgetSet；别的 ⇒ nil（碑见上）。
    static func wholeSentenceBudgetDirection(_ utterance: String) -> String? {
        guard let clause = singleClause(utterance) else { return nil }
        let clear = wholeClauseMatches(clause, cjk: budgetClearSentencesCJK, latin: budgetClearSentencesEN,
                                       l10n: AssistantLexiconL10n.cBudgetClearSentences)
        let set = wholeClauseMatches(clause, cjk: budgetSetSentencesCJK, latin: budgetSetSentencesEN,
                                     l10n: AssistantLexiconL10n.cBudgetSetSentences + AssistantLexiconL10n.cBudgetChangeSentences)
        if clear, !set { return "budgetClear" }
        if set, !clear { return "budgetSet" }
        return nil
    }

    /// 金额模糊「开」：整句（可带一个目的从句）就是「遮住 / 隐藏 + 金额」的祈使句。
    static func wholeSentenceBlurOn(_ utterance: String) -> Bool {
        guard let clause = singleClause(utterance, allowPurposeClause: true) else { return false }
        return wholeClauseMatches(clause, cjk: blurOnSentencesCJK, latin: blurOnSentencesEN,
                                  l10n: AssistantLexiconL10n.cBlurOnSentences)
    }

    /// 规则连历史：恰好两个小句，第一个命中规则的标记，第二个**整句**就是明说要动历史的话。
    static func wholeSentenceRuleWithHistory(_ utterance: String) -> Bool {
        let clauses = LedgerSentenceRules.clauses(in: utterance)
        guard clauses.count == 2 else { return false }
        let rule = candidates(for: clauses[0])
        guard rule.contains("ruleUpsert") || rule.contains("ruleUpsertWithHistory") else { return false }
        let history = (compact: AssistantRouterRules.normalize(clauses[1]),
                       spaced: LedgerSentenceRules.spacedNormalize(clauses[1]).trimmingCharacters(in: .whitespaces))
        return wholeClauseMatches(history, cjk: ruleHistoryClausesCJK, latin: ruleHistoryClausesLatin,
                                  l10n: AssistantLexiconL10n.cRuleHistoryClauses)
    }

    static func historyIsVetoed(_ utterance: String) -> Bool {
        let compact = AssistantRouterRules.normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return regexHit(historyVetoPatternCJK, compact) || regexHit(historyVetoPatternLatin, spaced)
            || AssistantLexiconL10n.cHistoryVetoPatterns.contains { regexHit($0.pattern, spaced) }
    }

    /// 方向词先验（判据与碑见上）。返回 nil = 不定案，照旧走「先验 + 反面交模型」。
    static func directionPrior(_ utterance: String, narrowed: [String], allKeys: [String]) -> [String]? {
        guard !narrowed.isEmpty else { return nil }
        if AssistantRouterRules.hasQuestionShape(utterance) || AssistantRouterRules.hasPolarQuestionShape(utterance)
            || utterance.contains("?") || utterance.contains("？") { return nil }
        if AssistantRouterRules.configCommandIsVetoed(utterance) { return nil }
        // 句首一个不带内容的语气小句（「算了，把预算关掉吧」「没关系，…」「OK, turn off the budget」）摘掉再看 —— 问句闸与否决闸
        // 照旧看整句（上面两行），白名单与下面三道闸看剩下的那一截（碑在 `leadingInterjectionPatterns`）。
        let core = droppingLeadingInterjection(utterance)
        if mentionsNegation(core) || mentionsReversalOrCondition(core) || mentionsHesitationOrObjection(core) { return nil }
        let keys = Set(narrowed)
        if keys.isSubset(of: ["budgetSet", "budgetClear"]) {
            guard let decided = wholeSentenceBudgetDirection(core), allKeys.contains(decided) else { return nil }
            return [decided]
        }
        if keys.isSubset(of: ["amountBlurEnable", "amountBlurDisable"]) {
            guard wholeSentenceBlurOn(core), allKeys.contains("amountBlurEnable") else { return nil }
            return ["amountBlurEnable"]
        }
        if keys.contains("ruleUpsertWithHistory"), keys.isSubset(of: ["ruleUpsertWithHistory", "ruleUpsert"]),
           !historyIsVetoed(core), wholeSentenceRuleWithHistory(core), allKeys.contains("ruleUpsertWithHistory") {
            return ["ruleUpsertWithHistory"]
        }
        return nil
    }

    /// ⭐ 第三轮审查修补（2026-10-20，带模型量出来的白名单漏）：句首一个**不带内容的语气小句**（整片锚定的封闭表）不算第二个小句。
    ///    dev「算了，把预算关掉吧」「没关系，把预算关掉吧」第二轮由先验定 budgetClear；第三轮整句白名单把它们当两个小句交回模型，
    ///    模型两句都挑了 budgetSet（`review-fix-r3/model/` r3-veto 三树）。⛔ 只摘**句首**那一片：句尾的「算了」是撤回（`retractionVetoesWholeSentence`，
    ///    已在否决闸里落 chips）；摘掉之后剩下的那一截照旧要过否定 / 撤销 / 犹豫三道闸与整句白名单。
    static let leadingInterjectionPatterns: [String] = [
        #"^(?:那|那就|好吧|好的|好|行吧|行|算了|算了吧|没关系|没事|哦|唉|哎)$"#,
        #"^(?:ok|okay|alright|all right|fine|whatever|right|so|well|anyway|never ?mind|no problem|no worries)$"#,
    ]

    static func droppingLeadingInterjection(_ utterance: String) -> String {
        let clauses = LedgerSentenceRules.clauses(in: utterance)
        guard clauses.count >= 2 else { return utterance }
        let compact = AssistantRouterRules.normalize(clauses[0])
        let spaced = LedgerSentenceRules.spacedNormalize(clauses[0]).trimmingCharacters(in: .whitespaces)
        let isInterjection = AssistantRouterRules.icuHit(leadingInterjectionPatterns[0], compact, caseInsensitive: false)
            || AssistantRouterRules.icuHit(leadingInterjectionPatterns[1], spaced)
            || AssistantLexiconL10n.cLeadingInterjections.contains { AssistantRouterRules.icuHit($0.pattern, spaced) }
        return isInterjection ? clauses.dropFirst().joined(separator: "，") : utterance
    }

    /// 能力表每一条标记的归一化形态（带 `.*` 的拆成头尾两截）。读者 `markerOccurrences`。
    static let normalizedMarkers: [(key: String, head: String, tail: String?)] = table.flatMap { entry in
        entry.markers.compactMap { marker -> (key: String, head: String, tail: String?)? in
            let needle = AssistantRouterRules.normalize(marker)
            guard !needle.isEmpty else { return nil }
            guard let star = needle.range(of: ".*") else { return (entry.key, needle, nil) }
            let head = String(needle[needle.startIndex..<star.lowerBound]), tail = String(needle[star.upperBound...])
            guard !head.isEmpty, !tail.isEmpty else { return nil }
            return (entry.key, head, tail)
        }
    }

    /// 能力表每一条标记在 `text`（`normalize` 之后）里的每一处命中（带 `.*` 的：头尾两截各算一处，尾要在头后面）。
    /// 读者：`AssistantRouterRules.configVetoes`（否定词落在标记里 ⇒ 方向不是否决；「不要 + 话题」）与 `vetoedCapabilityKeys`
    /// （整句被否决时小句里的能力）。口径与 `candidates` 的命中逐字同一个（归一化子串）。
    static func markerOccurrences(in text: String) -> [(key: String, range: Range<String.Index>)] {
        var out: [(key: String, range: Range<String.Index>)] = []
        guard !text.isEmpty else { return out }
        for m in normalizedMarkers {
            if ["budgetSet", "budgetClear"].contains(m.key), AssistantRouterRules.budgetIsOnlyTravelModifier(text) { continue }
            var cursor = text.startIndex
            while cursor < text.endIndex, let hit = text.range(of: m.head, range: cursor..<text.endIndex) {
                if let tail = m.tail {
                    if let t = text.range(of: tail, range: hit.upperBound..<text.endIndex) {
                        out.append((m.key, hit))
                        out.append((m.key, t))
                    }
                } else {
                    out.append((m.key, hit))
                }
                cursor = text.index(after: hit.lowerBound)
            }
        }
        return out
    }

    /// 这条能力的反面（**对称**：两个方向都问得出来）。没有反面 → nil。
    static func opposite(of key: String) -> String? {
        for pair in opposites {
            if pair.0 == key { return pair.1 }
            if pair.1 == key { return pair.0 }
        }
        return nil
    }

    /// ⭐ **最终送进模型的候选集** —— 全 App 唯一一处收窄判据（`pickCapability` 与
    /// 评测台 P6 都读它，⛔ 别在调用点另算一遍「零模型调用」）。
    ///
    /// 三档：
    /// ① 先验命中多条 → 就是那几条；
    /// ② 先验命中**一条**且它有反面 → **两条**（先验那条排第一）。
    ///    ⚠️ 顺序是判据的一部分：P2 实测「没有有效信号时模型按枚举位置选」，
    ///    把先验那条放第一位 = 无信号时平局判给代码先验（它是对用户自己打的字做的
    ///    严格匹配，精度最高）。⛔ 别按字典序排。
    /// ③ 先验全落空 → 全集。
    ///
    /// - Returns: `count == 1` 时调用方**零模型调用**（这一格本身是评测台要报的数）。
    /// ⭐ 2026-09-06（configure 家族实跑 51%）：周期账的管理句几乎全靠模型 51 选一，而模型对
    ///   「change the rent to 1300」选 categoryCreate、对「删掉房租」直接 decodingFailure。判据是
    ///   **模板名（运行时）+ 管理动词族** ⇒ 候选收成一条（零模型）；有周期词而没有别的候选 ⇒ recurringAdd。
    static let templateVerbFamilies: [(key: String, words: [String])] = [
        ("recurringSkipDue", ["跳过", "这期不用", "这期不记", "不记这期", "这次不记", "这次不用",
                              "skip", "don't log", "do not log", "not this time", "not this month"]),
        ("recurringSetActive", ["暂停", "停掉", "先停", "停了", "停一下", "恢复", "重新启用", "再开",
                                // ⭐ 2026-09-07 blind-dev 批（与 `templateManagementWords` 同批）：「以后不用提醒我交房租了」
                                //   `prior=configure/以后` 过了闸却 `cands= opts=51 ⇒ decodingFailure`；「房租不用记了」
                                //   「stop netflix」「netflix is cancelled, stop logging it」同病。⚠️ 表序：这一族排在
                                //   `recurringDelete`（收「取消 / cancel」）之前，「cancel」照旧归删除那一族。
                                "不用提醒", "别提醒", "不用记", "不用再记", "别再记", "不续", "不订", "退订",
                                "pause", "on hold", "stop the", "stop", "stop logging", "stop reminding", "don't remind",
                                "dont remind", "unsubscribe", "resume", "reactivate", "turn back on", "unpause"]),
        ("recurringDelete", ["删掉", "删了", "删除", "去掉", "不要了", "取消",
                             "delete", "remove", "get rid of", "cancel"]),
        ("recurringUpdate", ["改成", "改到", "改为", "调成", "改名", "扣款日", "每月几号", "换成",
                             "change", "update", "move the", "rename", "now costs", "went up to", "is now"]),
        ("recurringConfirmDue", ["确认", "记这期", "记一下", "交了", "付了", "记了", "到期", "该交",
                                 "confirm", "paid the", "paid", "log it", "log the", "mark it", "mark as paid", "is due", "due,", "'s due"]),
    ]
    /// - Parameter ignoringVetoes: 只给 `vetoedTopicChoices` 用（「这句话在说哪条周期账的哪件事」—— 被否定的那件事也算话题）。
    static func templateCandidates(for utterance: String, runtime: AssistantRouterRules.RuntimeNames,
                                   ignoringVetoes: Bool = false) -> [String] {
        guard AssistantRouterRules.mentionsName(from: runtime.templates, in: utterance) else { return [] }
        // ⭐ B097 ⑧（2026-10-19）：那一族的词**全部**落在否决里（「别删掉房租」「don't pause the rent」）⇒ 这一族不算（碑在
        //   `AssistantRouterRules.ConfigVeto`）。⚠️ 族里本身带否定的说法（不用提醒 / 别再记 / don't remind）不是否决 ——
        //   「不用 + 名词 / 不认得的动作」是方向、「记」永远读成方向、「don't remind」是表里的方向标记，`configVetoRanges` 不切它们。
        let vetoes = ignoringVetoes ? [] : AssistantRouterRules.configVetoRanges(utterance)
        let vetoText = AssistantRouterRules.normalize(utterance)
        for family in templateVerbFamilies where AssistantRouterRules.mentionsAny(family.words, in: utterance) {
            if !vetoes.isEmpty,
               !family.words.contains(where: { AssistantRouterRules.hitOutsideVetoes($0, text: vetoText, vetoes: vetoes) }) {
                continue
            }
            if family.key == "recurringConfirmDue",
               !LedgerSentenceRules.amountTokens(in: utterance).isEmpty {
                return ["recurringConfirmDueWithAmount"]   // 「这期按实际 2100 记」「rent this month is 1250」
            }
            return [family.key]
        }
        return []
    }

    /// ⭐⭐ **B097 ⑧ 第三轮审查修补（2026-10-20）：第二跳被否决拿空时摆给用户点的「同一话题」的能力**（⛔ 不交模型）。
    ///
    /// 场景：第一跳把一句被否决的话落成 `.unclear`（五颗动词 chips），用户点了「改设置」⇒ 同一句话钉住 `.configure` 重发 ⇒
    /// `options` 给空（整句被否决 / 否决把候选拿空，碑在 `options` 开头）⇒ `SmartSettingsView.resolveConfigure` 拿这里的结果摆一排**能力** chips，
    /// 用户点哪颗就钉住哪条能力重发（确认卡照旧要按「应用」）。审查列的两个出口里这是后一个（「只摆同一话题的能力 chips，让用户点」）；
    /// 前一个（落 `.noCandidate` 问一句）就是这里给空时的落点（`.unclear(hint: nil)`）。
    /// 话题 = 句里**原始命中**的能力（`markerCandidates` / `templateCandidates(ignoringVetoes:)`，⛔ 不过否决 —— 被否定的那件事也是这个话题）
    /// + 各自的反面（`opposites`），按表序、**没被否决的排前面**，至多四颗；目录 / 流水 / 撤销 / 功能指南不摆（它们不是「改哪个设置」）。
    /// ⚠️ 失败方向：话题认漏 = 一排里少一颗（用户可以重说）；认多 = 多一颗不相干的 chip（点了才会有卡）—— ⛔ 两种都不会凭它写任何东西。
    static func vetoedTopicChoices(for utterance: String, allKeys: [String],
                                   runtime: AssistantRouterRules.RuntimeNames = .none) -> [String] {
        guard !allKeys.isEmpty, options(for: utterance, allKeys: allKeys, runtime: runtime).isEmpty else { return [] }
        if AssistantRouterRules.namesUnsupportedSavingsGoal(utterance) { return [] }
        if AssistantRouterRules.unscopedSavingsStop(utterance) { return ["savingsGoalSet", "savingsGoalClear"].filter(allKeys.contains) }
        var vetoed = AssistantRouterRules.vetoedCapabilityKeys(utterance)
        if AssistantRouterRules.savingsGoalClearIsVetoed(utterance) { vetoed.insert("savingsGoalClear") }
        var topic: [String] = []
        for key in templateCandidates(for: utterance, runtime: runtime, ignoringVetoes: true) + markerCandidates(for: utterance) {
            for candidate in [key] + (opposite(of: key).map { [$0] } ?? [])
            where allKeys.contains(candidate) && !topicChoiceExcluded.contains(candidate) && !topic.contains(candidate) {
                topic.append(candidate)
            }
        }
        // 能力表一条都没命中（「存钱目标我不太想删掉」：标记要「删掉存钱目标」挨着）⇒ 退一步读多轮那张六语话题表
        //   （`AssistantThreadRules.topicPrior`，判据只有一份），话题下的能力 ≤ 3 条才摆（显示 / 周期账那种大话题摆出来是一面墙）。
        if topic.isEmpty, let named = AssistantThreadRules.topicPrior(utterance) {
            let family = allKeys.filter { AssistantThreadRules.topic(forCapability: $0) == named && !topicChoiceExcluded.contains($0) }
            if family.count <= 3 { topic = family }
        }
        let ordered = topic.filter { !vetoed.contains($0) } + topic.filter { vetoed.contains($0) }
        return Array(ordered.prefix(4))
    }

    /// 不当「改哪个设置」摆出来的能力：能力目录 / 操作流水 / 撤销上一步 / 功能指南（它们不是一个设置）。
    static let topicChoiceExcluded: Set<String> = ["capabilityIndex", "assistantLogRead", "assistantUndoLast", "featureGuide"]

    static func options(for utterance: String, allKeys: [String],
                        runtime: AssistantRouterRules.RuntimeNames = .none) -> [String] {
        // ⭐⭐ B097 ⑧ 第三轮审查修补（2026-10-20）：**整句被否决 ⇒ 第二跳⛔ 不交模型**（空 ⇒ `.noCandidate`；调用方摆同一话题的能力 chips，
        //   判据与病例在 `vetoedTopicChoices`）。这一档只在第一跳之外的入口走得到：用户在 `.unclear` 那一排 chips 上点了「改设置」
        //   （`SmartSettingsView.unclearVerbStrip` → 同一句话钉住 `.configure` 重发）。第二稿这里交的是「全集减被否决的那几条」，
        //   审查拿生产的 `pickCapabilityOutcome` 实跑（AFM 3）：「Don't raise my budget to 3000」等七句六语第二跳落 budgetClear、
        //   「Don't rename Dining to Food」落 categoryDelete、「不要导入那个文件」落 exportLedger、「Don't switch the language to Spanish」落
        //   homeCurrencySet、「主币种别动」落 walletReceiptEnable —— 模型替用户挑了一张反方向或别的话题的卡。
        if AssistantRouterRules.unscopedSavingsStop(utterance) { return [] }
        if !LedgerSentenceRules.absoluteDateRanges(in: utterance).isEmpty,
           markerCandidates(for: utterance).contains(where: { ["budgetSet", "budgetClear"].contains($0) }),
           !AssistantRouterRules.mentionsRecurrence(utterance) { return [] }
        if AssistantRouterRules.configCommandIsVetoed(utterance) { return [] }
        if AssistantRouterRules.namesUnsupportedSavingsGoal(utterance) { return [] }
        if AssistantRouterRules.hasSavingsGoalSetCommandShape(utterance),
           allKeys.contains("savingsGoalSet") { return ["savingsGoalSet"] }
        let fromTemplate = templateCandidates(for: utterance, runtime: runtime).filter { allKeys.contains($0) }
        if !fromTemplate.isEmpty { return fromTemplate }
        let narrowed = candidates(for: utterance).filter { allKeys.contains($0) }
        // ⭐⭐ 「这期按实际 2100 记」「rent this month is 1250」：确认到期那一族**带着一个金额**时是
        //   「按实际金额确认」那一条（`recurringConfirmDueWithAmount`）—— 静态表分不出这两条
        //   （它们的标记几乎全重叠），而金额在不在句子里是代码读得准的。
        if narrowed == ["recurringConfirmDue"], allKeys.contains("recurringConfirmDueWithAmount"),
           !LedgerSentenceRules.amountTokens(in: utterance).isEmpty {
            return ["recurringConfirmDueWithAmount"]
        }
        // 模板身份明确而管理说法未命中时，只能在已有周期账动作中询问；不能生成无关设置或新模板。
        // ⚠️ 只在静态表**一条都没命中**时（v30 2026-10-31，主会话定为必修）：排在 `narrowed` 前面时，「这期房租按实际 2100 记」
        //   那条确定的单候选被换成六条交模型挑（其中有 `recurringDelete`）——模型独自挑动作，正是 ROOT-A2-01 要堵的方向。
        if narrowed.isEmpty, AssistantRouterRules.mentionsName(from: runtime.templates, in: utterance) {
            let family = ["recurringUpdate", "recurringConfirmDueWithAmount", "recurringConfirmDue",
                          "recurringSkipDue", "recurringSetActive", "recurringDelete"]
            return family.filter { allKeys.contains($0) }
        }
        // 「每月 1 号房租 2000」「gym membership 35 per month can you set that up」：句子里有周期词、
        //   而静态表**一条都没命中** ⇒ 那是新建一条周期账（零模型定案）。
        //   ⚠️⚠️ ⛔ **只在候选为空时兜底**：「账单周期从每月 15 号开始」里也有「每月」，可它命中的是
        //   `monthPeriodSet`（账期起始日，不是周期账）—— 拿周期词去挤掉一个已经命中的能力，就是把
        //   一句改账期答成一张建周期账的卡（`AssistantRouterTests.unpairedSingleStaysFree` 当场红）。
        //   ⚠️ 这里**直接返回**、⛔ 不补反面（`recurringDelete`）：句子里明摆着一个新金额与周期，
        //   而把「删掉」摆进候选让模型二选一，猜错的方向是删掉用户的周期账。
        if narrowed.isEmpty, AssistantRouterRules.mentionsRecurrence(utterance),
           allKeys.contains("recurringAdd") {
            return ["recurringAdd"]
        }
        // ⭐ 2026-09-08：限额形状（「一个月只准我花三千块」）静态表落空时兜到 `budgetSet`。⛔ 只在候选为空时（同上一条的碑）；
        //    ⛔ 别把这一族写进 budgetSet 的能力表（对抗验伪：那会挤掉「宽限 / widget / 月周期」三句已命中的能力）。
        if narrowed.isEmpty, allKeys.contains("budgetSet"), AssistantRouterRules.hasBudgetLimitShape(utterance) {
            return ["budgetSet"]
        }
        // ⭐ N-A7（2026-10-14，assistant-fixes-r4）：清目标被否决的句子（「别删掉存钱目标」「delete my savings goal?」）候选被
        //   `candidates` 拿空之后，全集里照样有 savingsGoalClear，句子里又明写着清除动作。
        //   ⚠️ 第五稿（r4 审查 minor）在这里交「全集减 savingsGoalClear」给模型（为了⛔ 不给死路：第四稿给空、`.noCandidate` 之后屏幕上只有一句问话）；
        //   ⭐⭐ B097 ⑧ 第三轮审查修补（2026-10-20）推翻「全集减」：被否决的那几条拿掉之后剩下的全集让模型挑，模型会替用户挑一张**别的话题**的卡
        //   （碑在本函数开头）。⇒ 否决把候选拿空时给**空**，⛔ 死路由调用方补上：`vetoedTopicChoices` 摆同一话题的能力 chips
        //   （「别删掉存钱目标」⇒ 设存钱目标 / 清存钱目标两颗，r4 担心丢掉的 savingsGoalSet 就在里面），用户点哪颗就钉住哪条能力。
        // ⭐ B097 ⑧：被否决的能力（碑在 `AssistantRouterRules.vetoedCapabilityKeys`）—— 反面补位⛔ 不把它们摆回去。
        let vetoed = AssistantRouterRules.vetoedCapabilityKeys(utterance)
        guard !narrowed.isEmpty else {
            return []
        }
        // ⭐⭐ **读优先**（2026-09-01 波 1 · B1-02）：命中了「读」那一族 ⇒ 收成一条，
        //   写那一族的**宽条目**一律让位。
        //
        // ## 为什么必须在代码侧收，⛔ 不能交给模型
        //
        // 「我预算多少」同时命中 `settingsRead`（标记「预算多少」）与 `budgetSet`
        // （宽条目就是「预算」两个字，而它是前者的子串 —— 子串匹配下这**避不开**）。
        // 两条候选一起送进模型时，模型看到的是两个**裸 rawValue**，而句子里明晃晃写着
        // 「预算」⇒ 它必然选 `budgetSet`（2026-09-01 评测台 P6 实测：读那一族 **7/7 全错**，
        // 六种语言无一例外）。这与 R-I 那次「打开存钱目标 → 候选 [moduleEnable,
        // savingsGoalSet] → 模型选后者」是**同一个形状**，而那一次的修法也正是这一条：
        // **在先验层把候选收成一条**，⛔ 不是给候选加英文说明（那条路试过两次都是回归，
        // 碑在 `AssistantRouter.capabilityPrompt` 上）。
        //
        // ## 判据为什么站得住
        //
        // `settingsRead` 的标记**每一条都是「话题词 + 疑问词」的组合**（⛔ 一个裸的疑问词
        // 都不收）—— 命中它 = 这句话在**问**，而不是在改。反面对照有测试钉着：
        // 「把每月预算改成 3000」一个 read 标记都不命中（照旧落 `budgetSet`），
        // 「预算还剩多少」也不命中（那是查动词的活）。
        //
        // ## 失败方向是安全的
        //
        // 猜成读 = 印一遍现值（**零写入**，用户再说一句就好）；猜成写 = 把一次提问
        // 答成一张确认卡。前者看得见、后者正是本条护栏要修的东西。
        if let read = narrowed.first(where: { $0 == readKey }) { return [read] }
        // ⭐⭐ 报税导出优先（2026-09-02 波 3）——整段理由在 `taxExportKey` 上。
        if narrowed.contains(taxExportKey), narrowed.contains(exportKey),
           allKeys.contains(taxExportKey) {
            return [taxExportKey]
        }
        // ⭐ B097 ④：句子自己把方向说清楚了 ⇒ 收成一条（零模型；判据、病例与「证据不明就不填」的几条在 `directionPrior`）。
        if let decided = directionPrior(utterance, narrowed: narrowed, allKeys: allKeys) { return decided }
        guard narrowed.count == 1 else { return narrowed }
        guard let other = opposite(of: narrowed[0]),
              allKeys.contains(other) else { return narrowed }
        // ⭐ N-A7（2026-10-14）：反面恰好是清目标、而句子把清目标否决了（「存钱目标别删了，改成 3000」）⇒ ⛔ 不补反面
        //   （候选一条 savingsGoalSet，零模型）—— 用户刚说了别删，把清目标摆回去让模型二选一是白给一次掷骰子。
        if other == "savingsGoalClear", AssistantRouterRules.savingsGoalClearIsVetoed(utterance) { return narrowed }
        // ⭐ B097 ⑧：反面恰好被否决了（「别关掉预算，改成 3000」⇒ 只剩 budgetSet，⛔ 不把 budgetClear 补回来让模型掷骰子）。
        //   （整句被否决的那一档 —— 第二稿在这里「⛔ 不补反面」—— 第三轮起在本函数开头就给空了。）
        if vetoed.contains(other) { return narrowed }
        return [narrowed[0], other]
    }

    /// 命中的能力（可能多条，按表序）。**空数组 = 代码侧说不出是哪一条**，
    /// 由调用方交给模型在**封闭集合**里选一个（⛔ 仍然不是自由生成）。
    static func candidates(for utterance: String) -> [String] {
        var out = markerCandidates(for: utterance)
        // ⭐ N-A7（2026-10-14，assistant-fixes-r4；r3 审查）：表里**字面量**那一路同样过否决（判据只有一份，碑在
        //   `AssistantRouterRules.savingsGoalClearVetoShapesCJK`）——「别删掉存钱目标」「don't delete my savings goal」「delete my savings goal?」
        //   命中字面量（删掉存钱目标 / delete.*savings goal）⇒ 第三稿这里照旧把 savingsGoalClear 摆进候选：第一跳虽已落 chips，
        //   用户在 chips 上点「改设置」（`SmartSettingsView.run` 与路由共用一处）时第二跳照旧拿 [savingsGoalClear, savingsGoalSet]
        //   交模型二选一（落点实测 `docs/validation/release-followup-2026-10-11/assistant-fixes-r4/ai/pickcap/`）。⚠️ 拿掉之后候选可能为空 ⇒ `options` 给空、
        //   由调用方摆同一话题的 chips（B097 ⑧ 第三轮审查修补；第五稿这里是「全集减清目标」交模型，第四稿给空而没有 chips）；只剩一条 savingsGoalSet 时
        //   `options` 也⛔ 不把清目标当反面补回去（两道都在 `options`，同一份否决判据）。
        if out.contains("savingsGoalClear"), AssistantRouterRules.savingsGoalClearIsVetoed(utterance) {
            out.removeAll { $0 == "savingsGoalClear" }
        }
        // ⭐ B097 ⑧（2026-10-19；同日审查修补改成句法判据）：推广到整个配置域 —— 被否决的能力拿掉（判据与碑在
        //   `AssistantRouterRules.ConfigVeto` / `vetoedCapabilityKeys`）。「别取消预算」拿掉 budgetClear、留 budgetSet；
        //   「don't turn off blur」拿掉 amountBlurDisable；整句被否决的「Don't raise my budget to 3000」拿掉 budgetSet。
        //   拿空之后 `options` 给空（第三轮审查修补：⛔ 不再交「全集减被否决的那几条」，碑在 `options` 开头）。
        let vetoed = AssistantRouterRules.vetoedCapabilityKeys(utterance)
        if !vetoed.isEmpty { out.removeAll { vetoed.contains($0) } }
        // ⭐ B097 ④：「之前的不用改 / not the old ones」⇒ 连历史一起改那一条拿掉（只立规则、⛔ 不碰历史账；碑在 `directionPrior`）。
        if out.contains("ruleUpsertWithHistory"), historyIsVetoed(utterance) {
            out.removeAll { $0 == "ruleUpsertWithHistory" }
        }
        return out
    }

    /// 能力表的**原始命中**（按表序；含「存钱目标 + 清除动作」的结构形状），⛔ 还没过否决与「之前的不改」——
    /// `candidates` 在它上面再拿掉被否决的那几条；`vetoedTopicChoices` 拿它当「这句话在说哪个话题」（⛔ 不过否决：被否定的那件事也是那个话题）。
    static func markerCandidates(for utterance: String) -> [String] {
        let text = AssistantRouterRules.normalize(utterance)
        var out: [String] = []
        // ⭐ AW3-F05：句里点到的功能库 / 模块界面名（碑在 `featureNames`）。一个都没有时下面的匹配与修前逐字同一个。
        let names = featureNameOccurrences(in: utterance, normalizedText: text)
        for entry in table {
            if ["budgetSet", "budgetClear"].contains(entry.key), AssistantRouterRules.budgetIsOnlyTravelModifier(utterance) { continue }
            // ⭐ AW3-F05：整个落在**别族**界面名里的那一处命中，对这条能力不算数（「最长的说法赢」，碑在 `featureNames`）。
            let foreign = names.filter { !$0.name.owners.contains(entry.key) }.map(\.range)
            func counts(_ r: Range<String.Index>) -> Bool {
                !foreign.contains { $0.lowerBound <= r.lowerBound && r.upperBound <= $0.upperBound }
            }
            // ⚠️ `.*` 那几条不是正则，是**字面量里的省略号写法**，这里按「拆成两段都要在」判 ——
            // 简单、可穷举、不引入一个只有作者读得懂的正则表。
            let hit = entry.markers.contains { marker in
                let parts = marker.components(separatedBy: ".*")
                if parts.count == 2, parts.contains(where: { AssistantRouterRules.normalize($0) == "aa" }) {
                    // AA 是短标识；保留原话空白并验 Unicode 词边界，不能命中 Aachen / BAAS。
                    let pattern = parts.map {
                        #"(?<![\p{L}\p{N}])"#
                            + NSRegularExpression.escapedPattern(for: LedgerSentenceRules.spacedNormalize($0))
                            + #"(?![\p{L}\p{N}])"#
                    }.joined(separator: ".*?")
                    return utterance.icuRange(of: pattern, options: [.regularExpression, .caseInsensitive],
                                              numbers: .icuDecimal) != nil
                }
                let needle = AssistantRouterRules.normalize(marker)
                // 没有别族界面名在场 ⇒ 修前那两行原样（零行为改动是结构性的）。
                guard !foreign.isEmpty else {
                    guard let range = needle.range(of: ".*") else { return text.contains(needle) }
                    let head = String(needle[needle.startIndex..<range.lowerBound])
                    let tail = String(needle[range.upperBound...])
                    guard let headRange = text.range(of: head) else { return false }
                    return text[headRange.upperBound...].contains(tail)
                }
                guard let range = needle.range(of: ".*") else {
                    return LedgerEditRules.allRanges(of: needle, in: text).contains(where: counts)
                }
                let head = String(needle[needle.startIndex..<range.lowerBound])
                let tail = String(needle[range.upperBound...])
                let tails = LedgerEditRules.allRanges(of: tail, in: text).filter(counts)
                return LedgerEditRules.allRanges(of: head, in: text).filter(counts).contains { h in
                    tails.contains { $0.lowerBound >= h.upperBound }
                }
            }
            if hit, !out.contains(entry.key) { out.append(entry.key) }
        }
        // ⭐ AW3-F05 ②：泛指的「这一块 / 这一组 / this group」（概念卡那一对里**不带卡名**的标记）跟着句里点名的模块走 ——
        //   「把固定支出年化这一块关掉」「把人情往来这一块关掉」里的「这一块」指的是那个模块，⛔ 不是功能库的一张卡。
        //   只在：模块开关那一对已经命中 ∧ 句里有一个（没被更长的名字盖住的）模块名 ∧ 一个卡名都没点 ⇒ 概念卡那一对让路。
        //   ⚠️ 失败方向：卡那一对多半更宽（「往来」一关是四个模块），让路 = 只动用户点名的那一个模块。
        if out.contains(where: moduleSwitchKeys.contains), out.contains(where: conceptCardKeys.contains),
           names.contains(where: { $0.name.owners.isSuperset(of: moduleSwitchKeys) && isEffective($0, among: names) }),
           !names.contains(where: { $0.name.owners == conceptCardKeys && isEffective($0, among: names) }) {
            out.removeAll { conceptCardKeys.contains($0) }
        }
        // ⭐ B069 VR-11 第二稿：「存钱目标」与清除动作隔着几个字的结构形状（判据只有一份，碑在
        //   `AssistantRouterRules.hasSavingsGoalClearShape`）。表里是字面量、认不出中间隔字的说法 ⇒ 在这里补成候选首位
        //   （与表里那几条字面量命中时的位置相同：`savingsGoalClear` 在表里排在 `savingsGoalSet` 前面）。
        if !out.contains("savingsGoalClear"), AssistantRouterRules.hasSavingsGoalClearShape(utterance) {
            out.insert("savingsGoalClear", at: 0)
        }
        if !out.contains("savingsGoalSet"), AssistantRouterRules.hasSavingsGoalSetCommandShape(utterance) {
            out.append("savingsGoalSet")
        }
        return out
    }

    // MARK: AW3-F05 / F04 · 功能库与模块的界面名（「最长的说法赢」）

    /// 一个界面名：它属于哪一族能力（`owners`），是不是功能库里的一张卡（`card`，卡键）。
    struct FeatureName: Sendable {
        let name: String
        let owners: Set<String>
        let card: String?
    }

    static let moduleSwitchKeys: Set<String> = ["moduleEnable", "moduleDisable"]
    static let conceptCardKeys: Set<String> = ["conceptCardEnable", "conceptCardDisable"]

    /// ⭐⭐ **AW3-F05（2026-10-31，协调者裁定）：功能库与八个模块在界面上的名字（六语）。**
    ///
    /// 逐字取自 `ModuleRegistry` / `ConceptCardRegistry` 的 `title`（这个文件够不着 App 那一层，这里是替身名单；
    /// `AW3FixesTests` 里那条对拍把它与真表逐语逐条比 —— 改了界面名而没改这里，那条会红）。
    ///
    /// ## 它挡的那件事：一个名字里夹着**别的能力**的标记
    ///  · 「把**固定支出**年化这一块关掉」—— 模块名「固定支出年化」里逐字夹着 `recurringAdd` 的标记「固定支出」，
    ///    候选里于是多出一条「新建周期账」，AFM 3 在四条候选里挑中了它（W2-12：「还差一格：金额。」）；
    ///  · 「把人情**往来**关掉」同族 —— 模块名「人情往来」里夹着卡名「往来」，`往来.*关掉` 把概念卡那一条拉进候选。
    /// ⇒ 判据与币种表 `LedgerQueryRules.currencyShadowingSayings` 同一个思路 —— **最长的说法赢**：一处标记命中（带 `.*` 的按头、尾两截各算）
    ///    **整个**落在一个界面名的某一次出现里、而那个名字不属于这条能力那一族 ⇒ 那一处对这条能力不算数（`markerCandidates`）。
    ///    ⛔ 不删「固定支出」这个标记：「加一个固定支出：房租每月 800」是一句正常的周期账（碑在模块那一族上）。
    /// ⭐ 六语逐个名字查过这一类（名字单独出现 + 开 / 关 / 隐藏句式，零模型探针，AW3 证据 README）：真撞上的只有中文这两处；
    ///    英 / 法 / 德 / 西 / 葡的名字里一条别族标记都没夹着（德西葡的「固定支出年化」、英文的「Counter」本来就一条标记都不命中 ——
    ///    那是另一类缺口，记在 README，本批没动）。
    ///
    /// ## 归属（`owners`）
    ///  · 八个模块的名字 ⇒ 模块开关那一对；「存钱目标」同时是存钱目标那两条设置的名字（R-I 约定）⇒ 再加那两条；
    ///  · 功能库的「口袋 / 往来」⇒ 概念卡那一对；
    ///  · 「次数统计 / 固定支出年化」是**单成员卡**（`ConceptCardRegistry.mirroring`：卡就是那个模块）⇒ 归模块那一对 ——
    ///    协调者裁定：说出这个名字的开关句落**模块开关**那张卡。`card` 仍记着卡键，给概念卡那一格的先验用（`conceptCardNamePrior`）。
    /// ⚠️ 失败方向：名字表漏一个 = 那个名字照旧不遮挡（= 修前）；多一个 = 夹在它里面的别族标记少算一次（候选少一条）。
    static let featureNames: [FeatureName] = {
        let module = moduleSwitchKeys
        let savings = moduleSwitchKeys.union(["savingsGoalSet", "savingsGoalClear"])
        let card = conceptCardKeys
        func names(_ owners: Set<String>, card: String? = nil, _ six: [String]) -> [FeatureName] {
            six.map { FeatureName(name: $0, owners: owners, card: card) }
        }
        return names(module, card: "annualised", ["固定支出年化", "Annualised fixed costs", "Charges fixes annualisées",
                                                  "Fixkosten pro Jahr", "Gastos fijos anualizados", "Despesas fixas anualizadas"])
            + names(module, ["AA 计算器", "Split calculator", "Calculateur de partage", "Rechnungsteiler",
                             "Calculadora de reparto", "Calculadora de divisão"])
            + names(savings, ["存钱目标", "Savings goal", "Objectif d’épargne", "Sparziel", "Objetivo de ahorro",
                              "Objetivo de poupança"])
            + names(module, ["人情往来", "Gifts & favours", "Cadeaux et coups de main", "Geschenke & Gefallen",
                             "Regalos y favores", "Presentes e favores"])
            + names(module, card: "counter", ["次数统计", "Counter", "Compteur", "Zähler", "Recuento", "Contagem"])
            + names(module, ["报销账", "Expense claims", "Notes de frais", "Spesenabrechnung", "Gastos a reembolsar",
                             "Despesas a reembolsar"])
            + names(module, ["借出借入", "Lending & borrowing", "Prêts et emprunts", "Geliehen & verliehen",
                             "Préstamos", "Empréstimos"])
            + names(module, ["储值卡", "Stored-value card", "Carte prépayée", "Guthabenkarte", "Tarjeta prepago",
                             "Cartão pré-pago"])
            + names(card, card: "pocket", ["口袋", "Pockets", "Poches", "Taschen", "Bolsillos", "Bolsos"])
            + names(card, card: "dealings", ["往来", "With others", "Avec les autres", "Mit anderen", "Con otros",
                                             "Com outros"])
    }()

    /// 每个界面名在原话里的每一次出现（`normalize` 之后的区间）。拉丁名字还得在保留空白的原话里**整词**出现过
    /// （`occursAsWord`）—— ⛔ 不然 `counter` 会从 `encounter` 里冒出来。
    static func featureNameOccurrences(in utterance: String,
                                       normalizedText text: String) -> [(range: Range<String.Index>, name: FeatureName)] {
        var out: [(range: Range<String.Index>, name: FeatureName)] = []
        for feature in featureNames {
            let needle = AssistantRouterRules.normalize(feature.name)
            guard !needle.isEmpty, text.contains(needle) else { continue }
            if AssistantRouterRules.isLatinMarker(feature.name),
               !LedgerSentenceRules.occursAsWord(feature.name, in: utterance) { continue }
            for range in LedgerEditRules.allRanges(of: needle, in: text) {
                out.append((range: range, name: feature))
            }
        }
        return out
    }

    /// 这一次出现是不是**它自己**的说法：没被一个更长的、别族的名字整个盖住（「人情往来」里的「往来」不是卡名）。
    static func isEffective(_ occurrence: (range: Range<String.Index>, name: FeatureName),
                            among all: [(range: Range<String.Index>, name: FeatureName)]) -> Bool {
        !all.contains { other in
            other.name.owners != occurrence.name.owners
                && other.range.lowerBound <= occurrence.range.lowerBound
                && occurrence.range.upperBound <= other.range.upperBound
                && other.range != occurrence.range
        }
    }

    /// ⭐⭐ **AW3-F04（2026-10-31，协调者裁定）：概念卡那一格的代码先验** —— 句里**恰好点名一张**功能库的卡（六语卡名，
    /// 即 `featureNames` 里带 `card` 的那几条；「往来」夹在「人情往来」里不算）⇒ 就是那张卡，⛔ 不交模型。
    /// 点名零张或两张以上 ⇒ nil（照旧信模型那一格）。
    /// 病例（AW3-F04，W2-10 fr / es / pt）：「désactiver avec les autres」「desactivar con otros」「desativar com outros」能力选对了
    /// （`capConceptCardDisable` 逐字收着这三句），模型却在卡那一格填了一张本来就关着的卡 ⇒ 预览前后相同 ⇒ 一句假的「已经是这样了」。
    static func conceptCardNamePrior(_ utterance: String) -> String? {
        let text = AssistantRouterRules.normalize(utterance)
        let occurrences = featureNameOccurrences(in: utterance, normalizedText: text)
        let named = Set(occurrences.filter { $0.name.card != nil && isEffective($0, among: occurrences) }
            .compactMap(\.name.card))
        return named.count == 1 ? named.first : nil
    }

    // MARK: AW3-F03 · 报税导出：代码一锤定音（这一轮⛔ 不调模型）

    /// 报税导出那一句里年份那一格的代码答案。
    enum DecisiveTaxExport: Equatable, Sendable {
        /// 句里明写了一年（四位数）。
        case year(Int)
        /// 一个年份 / 时段说法都没有 ⇒ 最近那一年（税务标记页的同一个默认，`TaxTagged.activeYear`）；一年都没有 ⇒ `nothingTaxTagged`。
        case latestTagged
    }

    /// ⭐⭐ **AW3-F03（2026-10-31，协调者裁定：在代码里绕开，⛔ 不改 prompt）**：报税导出的六语**封闭整句表**（中英两半在这里，
    /// 四语在 `AssistantLexiconL10n.cTaxExportSentences`）。整句（一个小句，句尾可以带一句「请 / please / por favor」）恰好是
    /// 「把（某年的）报税那批账导出来」⇒ 能力（`exportTaxYear`）与年份都由代码定 ⇒ 这一轮**一次模型都不调**（`decisiveTaxExport`）。
    ///
    /// 病例（AW3-F03，W2-7 pt / W2-8 fr）：「exportar os dados fiscais」「exporter les documents fiscaux」—— 路由与能力早就由代码先验定了
    /// （`exportar` / `exporter` 的配置先验、`taxExportKey` 的收窄），可抽年份那一跳被端侧护栏拦下（`LanguageModelError` ⇒ 「模型的安全策略拦下了这句话」），
    /// 法语那一句连路由的标签那一跳也被拦了一次（那一跳的错本来就吞掉，先验照旧赢）。⇒ 代码答得出的东西不交模型，护栏拦不到一次没发生的调用。
    /// ⚠️ 收口：整句锚定（⛔ 不是子串）—— 问句、否定、改主意、带别的时段（「去年 / last year」）都让锚定落空，句子回到原来那条路（会调模型）；
    ///    另外再要求零模型的路由与能力判据给出同一个答案（`decisiveTaxExport` 里那两道对账），代码定的永远是它们本来就会定的那一条。
    static let taxExportSentencesCJK: [String] = [
        #"^(?:请|帮我|麻烦你?|帮忙)?(?:把|将)?(?:我的)?(?:([12][0-9]{3})年度?的?)?(?:所有的?|全部的?)?(?:报税要用的|报税用的|报税的|标了报税的|税务标记的|税务相关的)(?:账|账目|记录|数据|东西)?(?:都|全部|全都)?(?:导出来|导出|导一下|导出一下)(?:吧)?$"#,
        #"^(?:请|帮我|麻烦你?|帮忙)?导出(?:我的)?(?:([12][0-9]{3})年度?的?)?(?:所有的?|全部的?)?(?:报税要用的|报税用的|报税的|税务标记的?|税务)(?:账|账目|记录|数据|东西)?(?:吧)?$"#,
    ]
    static let taxExportSentencesEN: [String] = [
        #"^(?:please\s+)?export\s+(?:all\s+)?(?:of\s+)?(?:my\s+|the\s+)?(?:([12][0-9]{3})\s+)?tax(?:-relevant|-tagged| relevant| tagged)?\s+(?:data|entries|records|stuff|transactions|expenses|spending)(?:\s+(?:for|from|of)\s+(?:the\s+)?(?:tax\s+year\s+)?([12][0-9]{3}))?(?:\s+please)?$"#,
    ]
    /// 句尾那一小句只是客套（「…，请」「…, please」「…, por favor」）时剪掉再判（整句表只锚定主句）。
    static let taxExportPoliteTrailers: Set<String> = [
        "请", "谢谢", "麻烦了", "please", "thanks", "thank you", "s'il vous plaît", "s'il vous plait", "svp", "stp", "merci",
        "bitte", "danke", "por favor", "gracias", "obrigado", "obrigada",
    ]

    /// 整句是报税导出、年份也由代码读得出 ⇒ 年份那一格的答案；否则 nil（照旧走路由 → 能力 → 抽取那条路）。
    /// - Parameter runtime: 与路由那一跳同一份运行时名字（对账用）。
    static func decisiveTaxExport(_ utterance: String,
                                  runtime: AssistantRouterRules.RuntimeNames = .none) -> DecisiveTaxExport? {
        if utterance.contains("?") || utterance.contains("？")
            || AssistantRouterRules.hasQuestionShape(utterance) || AssistantRouterRules.hasPolarQuestionShape(utterance) {
            return nil
        }
        if mentionsNegation(utterance) || mentionsReversalOrCondition(utterance) || mentionsHesitationOrObjection(utterance)
            || AssistantRouterRules.configCommandIsVetoed(utterance) { return nil }
        var clauses = LedgerSentenceRules.clauses(in: utterance)
        if clauses.count == 2,
           taxExportPoliteTrailers.contains(LedgerSentenceRules.spacedNormalize(clauses[1]).trimmingCharacters(in: .whitespaces)) {
            clauses.removeLast()
        }
        guard clauses.count == 1 else { return nil }
        let compact = AssistantRouterRules.normalize(clauses[0])
        let spaced = LedgerSentenceRules.spacedNormalize(clauses[0]).trimmingCharacters(in: .whitespaces)
        guard let said = wholeSentenceYear(taxExportSentencesCJK, compact)
                ?? wholeSentenceYear(taxExportSentencesEN, spaced)
                ?? wholeSentenceYear(AssistantLexiconL10n.cTaxExportSentences.map(\.pattern), spaced) else { return nil }
        // 两道对账：零模型的能力判据与路由判据必须给出同一个答案（代码只替它们本来就会定的那一条省掉模型）。
        guard options(for: utterance, allKeys: table.map(\.key)) == [taxExportKey],
              AssistantRouterRules.decideWithEvidence(utterance: utterance, runtime: runtime).route == .verb(.configure)
        else { return nil }
        return said.year.map(DecisiveTaxExport.year) ?? .latestTagged
    }

    /// 整句命中表里的一条：句里明写的那一年（没写 ⇒ nil）。
    struct SaidTaxYear: Equatable, Sendable { let year: Int? }

    /// 整句命中表里一条 ⇒ 那一条读出的年份（可能没写）；一条都没命中 ⇒ nil。
    static func wholeSentenceYear(_ patterns: [String], _ text: String) -> SaidTaxYear? {
        let ns = text as NSString
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { continue }
            var year: Int?
            for group in 1..<max(match.numberOfRanges, 1) where match.range(at: group).location != NSNotFound {
                year = Int(ns.substring(with: match.range(at: group)))
                if year != nil { break }
            }
            return SaidTaxYear(year: year)
        }
        return nil
    }
}

// MARK: - 5. 模型那两跳（真正调 FoundationModels 的部分）

/// 第一跳的执行体。**每次调用都开全新 session**（「保留历史第 5 轮就 `exceededContextWindowSize`」是 R-A P3
/// 在 AFM 2 + 旧宽 schema 上的历史测量；归档的 AFM 2 golden（2026-09-06 录，`scripts/ailab/golden-afm2-2026-09/P3.txt`）
/// 与现行 AFM 3 golden（2026-09-22 录，`scripts/ailab/golden/P3.txt`）的 P3 都是 5/5 EQUIVALENT、保留历史那一臂
/// 不报错 ⇒ 无状态是**更简单的等价做法**，⛔ 不再是「唯一可行姿势」；`AssistantThread` 文件头 ① 同此结论
/// （它只记现行 AFM 3 那一份；本机 macOS 27 重跑不了 AFM 2，见 `docs/developer-knowledge.md`「模型与识别」第 2 条），
/// 2026-10-18 订正）。
enum AssistantRouter {

    /// 一次路由。⚠️ 两跳模型调用是**并发无关的两次独立请求**，⛔ 别塞进同一个 session
    /// （那就是 P3 arm B；「第 5 轮撑爆窗口」是 R-A 在 AFM 2 + 旧宽 schema 上的历史测量，归档的 AFM 2 golden 与
    /// 现行 AFM 3 golden 上 arm B 都不报错、5/5 等价 —— 不塞进同一个 session 的理由今天是「两跳互不相干、无状态更简单」）。
    ///
    /// - Parameter taggingEnabled: contentTagging 实例可用吗（订正⑮：它是**另一个**
    ///   `SystemLanguageModel` 实例，可用性与 `.default` 可能独立 —— 调用方查
    ///   `AIReadiness.contentTagging` 传进来）。不可用时那一票弃权，
    ///   **闸门不塌**：代码词表与金额句式仍然在。
    /// - Parameter names: 库里真实存在的卡名与分类名（2026-09-05，碑在
    ///   `AssistantRouterRules.mentionsRuntimeName`）。
    static func route(_ utterance: String,
                      taggingEnabled: Bool = true,
                      names: [String] = [],
                      runtime: AssistantRouterRules.RuntimeNames = .none) async
        -> (route: AssistantRoute, evidence: AssistantRouteEvidence) {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (.outOfScope, AssistantRouteEvidence())
        }

        let tags = taggingEnabled ? await freeTags(trimmed) : []
        let modelVerb = await pickVerb(trimmed)
        return AssistantRouterRules.decideWithEvidence(utterance: trimmed,
                                                       tags: tags,
                                                       modelVerb: modelVerb,
                                                       names: names,
                                                       runtime: runtime)
    }

    /// 「配」动词的第二级：这句话落在哪一条能力上。
    ///
    /// 候选集怎么收窄**全部**在 `AssistantCapabilityMatcher.options`（含成对能力那一档）——
    /// 这里只负责「候选剩一条就直接用（零模型调用），多于一条就让模型在**封闭集合**里选」。
    /// ⛔ 候选集合永远是封闭的，⛔ 永远没有「都不是」这个选项（P2：逃生门 = 交出裁定权）。
    static func pickCapability(_ utterance: String,
                               allKeys: [String],
                               runtime: AssistantRouterRules.RuntimeNames = .none) async -> String? {
        await pickCapabilityOutcome(utterance, allKeys: allKeys, runtime: runtime).key
    }

    /// 同上，另外把**那一跳为什么没给出答案**带出来（2026-09-02 波 3）。
    ///
    /// ⭐⭐ 它存在的唯一理由写在蓝图那张「留在案上的失败」表里：
    /// `P6/tax-export-zh` 与 `tax-export-pt` 两条的操作单逐字是
    /// 「**先给探针把「模型不选」与「安全分类器拒答」两档分开，再谈修法**」——
    /// 而在此之前 `pickOne` 把两种失败一起吞成 `nil`，评测台只印得出 `got=<none>`，
    /// 于是**成因坐实不了**。⇒ 判据留在生产里一份，评测台读它。
    /// ⚠️ 生产的落点一个字没改：调用方拿到的仍然是 `String?`（上面那一行）。
    static func pickCapabilityOutcome(_ utterance: String,
                                      allKeys: [String],
                                      runtime: AssistantRouterRules.RuntimeNames = .none) async -> AssistantPickOutcome {
        let options = AssistantCapabilityMatcher.options(for: utterance, allKeys: allKeys, runtime: runtime)
        guard options.count > 1 else {
            return options.first.map { .picked($0) } ?? .noCandidate
        }
        return await pickOne(utterance: utterance,
                             options: options,
                             property: "capability",
                             propertyDescription: "Which single setting of the expense-tracking app the user is asking to change.",
                             prompt: capabilityPrompt(utterance: utterance, options: options))
    }

    // MARK: 两跳的实现

    /// contentTagging 自由标签。⚠️ 用的是 `SystemLanguageModel(useCase: .contentTagging)`，
    /// **另一个实例**——可用性单独查（订正⑮）。
    private static func freeTags(_ utterance: String) async -> [String] {
        let model = SystemLanguageModel(useCase: .contentTagging)
        guard case .available = model.availability else { return [] }
        do {
            let root = DynamicGenerationSchema(
                name: "tagging",
                description: nil,
                properties: [
                    .init(name: "topics",
                          description: "One to three short topic tags describing what the message is about.",
                          schema: DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: String.self),
                                                          minimumElements: 1, maximumElements: 3),
                          isOptional: false)
                ])
            let schema = try GenerationSchema(root: root, dependencies: [])
            let session = LanguageModelSession(model: model)
            let response = try await session.respond(to: utterance,
                                                     schema: schema,
                                                     options: AssistantModelOptions.standard)
            return (try? response.content.value([String].self, forProperty: "topics")) ?? []
        } catch {
            // 标签拿不到 = 这一票弃权。⛔ 不是错误路径：闸门不靠它单独成立。
            return []
        }
    }

    /// anyOf 五选一。⛔ 无逃生门。
    private static func pickVerb(_ utterance: String) async -> AssistantVerb? {
        let options = AssistantVerb.allCases.map(\.rawValue)
        let outcome = await pickOne(utterance: utterance,
                                    options: options,
                                    property: "verb",
                                    propertyDescription: "Which capability of the expense-tracking app this message is asking for.",
                                    prompt: verbPrompt(utterance: utterance))
        return outcome.key.flatMap(AssistantVerb.init(rawValue:))
    }

    /// 「在一个封闭集合里选一个」的共用实现（动词那跳与能力那跳同一份）。
    private static func pickOne(utterance: String,
                                options: [String],
                                property: String,
                                propertyDescription: String,
                                prompt: String) async -> AssistantPickOutcome {
        do {
            let root = DynamicGenerationSchema(
                name: property,
                description: nil,
                properties: [
                    .init(name: property,
                          description: propertyDescription,
                          schema: DynamicGenerationSchema(name: property,
                                                          description: nil,
                                                          anyOf: options),
                          isOptional: false)
                ])
            let schema = try GenerationSchema(root: root, dependencies: [])
            let session = LanguageModelSession()
            let response = try await session.respond(to: prompt,
                                                     schema: schema,
                                                     options: AssistantModelOptions.standard)
            let picked = try response.content.value(String.self, forProperty: property)
            // 代码侧再验一次：模型只可能吐候选里的串，但「只可能」不是判据。
            return options.contains(picked) ? .picked(picked) : .outOfSet(picked)
        } catch {
            // ⭐ 波 3：**这一档单独留着** —— 它是「安全分类器拒答 / guardrailViolation /
            //   模型不可用」那一族，与上面那一档（模型答了、答的不在候选里）
            //   成因完全不同，而在此之前两者一起被吞成 nil（碑在 `pickCapabilityOutcome`）。
            return .failed(Self.errorTag(error))
        }
    }

    /// 一个**短**错误标签（⛔ 不进 UI，只给评测台与面包屑）。
    ///
    /// ⚠️⚠️ **⛔ 不许改成转调 `FMErrorMapping`**：那个文件不在
    /// `scripts/ailab/run.sh` 的 `PRODUCTION_SOURCES` 里（它要 App 的话术层），
    /// 而这个文件必须能被评测台单独编译（碑在文件头）。
    /// 已知族只返回稳定 case 名；兜底只取类型名，不读取可能带用户原话的 description。
    static func errorTag(_ error: Error) -> String {
        if #available(iOS 27.0, macOS 27.0, *) {
            if let model = error as? LanguageModelError {
                switch model {
                case .contextSizeExceeded: return "contextSizeExceeded"
                case .rateLimited: return "rateLimited"
                case .guardrailViolation: return "guardrailViolation"
                case .refusal: return "refusal"
                case .unsupportedCapability: return "unsupportedCapability"
                case .unsupportedTranscriptContent: return "unsupportedTranscriptContent"
                case .unsupportedGenerationGuide: return "unsupportedGenerationGuide"
                case .unsupportedLanguageOrLocale: return "unsupportedLanguageOrLocale"
                case .timeout: return "timeout"
                @unknown default: break
                }
            }
            if let session = error as? LanguageModelSession.Error {
                switch session {
                case .concurrentRequests: return "concurrentRequests"
                case .transcriptMutationWhileResponding: return "transcriptMutationWhileResponding"
                @unknown default: break
                }
            }
            if let system = error as? SystemLanguageModel.Error {
                switch system {
                case .assetsUnavailable: return "assetsUnavailable"
                @unknown default: break
                }
            }
            if error is GeneratedContent.ParsingError { return "ParsingError" }
        }
        if let legacy = error as? LanguageModelSession.GenerationError {
            switch legacy {
            case .exceededContextWindowSize: return "exceededContextWindowSize"
            case .assetsUnavailable: return "assetsUnavailable"
            case .guardrailViolation: return "guardrailViolation"
            case .refusal: return "refusal"
            case .unsupportedGuide: return "unsupportedGuide"
            case .unsupportedLanguageOrLocale: return "unsupportedLanguageOrLocale"
            case .decodingFailure: return "decodingFailure"
            case .rateLimited: return "rateLimited"
            case .concurrentRequests: return "concurrentRequests"
            @unknown default: break
            }
        }
        return String(String(reflecting: type(of: error)).prefix(40))
    }

    // MARK: prompt（⚠️ 改一个字 = 评测台 golden 全量重录）

    static func verbPrompt(utterance: String) -> String {
        """
        Classify the user's message for a personal expense-tracking app.
        log = record a new spending entry. query = ask about existing numbers.
        edit = change an existing entry. configure = change app settings, categories or rules.
        teach = ask how to use a feature.

        User message: \(utterance)
        """
    }

    /// ⚠️⚠️ **别给候选加英文说明 —— 试过，是回归**（2026-08-18 轮 R-I 实测，两次）。
    ///
    /// 动机很像样：这里摞的是**裸 rawValue**，模型只能按标识符的字面相似度选，
    /// 而「打开存钱目标」的候选是 `[moduleEnable, savingsGoalSet]` —— 后者串里
    /// 明晃晃写着 `savingsGoal`，模型无从知道「存钱目标」同时是一个**模块名**。
    /// 于是试了「`key = 一句英文说明`」（说明取自 `AssistantDeltaSchema.taskDescription`）：
    ///   · 第一版（说明里列出五个模块名，带括号与 `&`）：P6 **53/54 → 49/54**；
    ///   · 第二版（缩短、去掉 `&`、改成冒号列举）：P6 **→ 45/54**。
    /// ⭐ 两版的失败形状都不是「选错」，是 **`got=<none>`** —— 模型那一跳**直接报错**，
    ///   而且**只发生在 `[moduleEnable, moduleDisable]` 这种两条说明近乎一字之差的候选上**。
    ///   （猜测：两个几乎相同的长描述把受约束解码推进了一个出不来的状态。⚠️ 这是观测，
    ///   不是机理 —— 但代价已经量到了，机理不必先搞清楚。）
    /// ⛔ **别再试**。那句「打开存钱目标」改由**先验表**解决：
    ///   `savingsGoalSet` 的标记不收裸的「存钱目标」，只收带动作词的说法，
    ///   于是那一句只命中 `moduleEnable`（见 `AssistantCapabilityMatcher.table` 那段碑）。
    static func capabilityPrompt(utterance: String, options: [String]) -> String {
        """
        The user wants to change one setting of a personal expense-tracking app.
        Pick the single setting their message is about.

        \(options.joined(separator: "\n"))

        User message: \(utterance)
        """
    }
}
