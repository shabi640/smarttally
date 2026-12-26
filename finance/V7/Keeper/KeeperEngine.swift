//
//  KeeperEngine.swift
//  finance · v7 掌柜（P1-E7，契约 §4）
//
//  掌柜条上的一句话 → `KeeperOutcome`。⭐ 掌柜什么都能干（用户决策 3）：记 / 问 / 改 / 删 / 设电力 / 设额度 /
//  贴贴纸 / 欠条 / 报销 / 进账 / 答「先问我」账单，全走这一条。
//
//  一句话怎么走（简报规则 1–7）：
//   0. 空句 → 一句提示。模型不可用（`AIReadiness`）时规则照走（fix10）：走到要调模型的那一跳才 → `.unavailable`
//      （UI 把掌柜条置灰「掌柜不在，点店面进店」）。
//   0½. （R2 修轮）问钱庄 —— 欠条 / 报销 / 金库 / 进账（「阿明还欠我多少」「还有多少没报」「金库有多少」「这个月进账多少」）
//      → `KeeperBankRules` 纯规则认、`KeeperBankAnswers` 按 E3 的钱庄读口答，⛔ 不进模型、不进 `LedgerQueryEngine`
//      （它按 `countsTowardSpending` 过滤，往来族全是 false，T-NOTES ⑤-5）；接着上一个钱庄答案的「上个月呢」「阿明呢」也在这一步。
//      只认问句：「工资 3200」「还了 200」这种记一笔照旧往下走。
//   1. 先看是不是在接上一句的话（`AssistantThread` 的草稿挂起 + 本引擎自己的几种追问挂起：几个人分 / 还给谁 /
//      哪家店 / 多少钱 / 记还是问；都是 5 分钟保质期，同 `AssistantThread.ttl`）。
//   2. 再过 v7 的代码侧判据（`KeeperRules`：电力、额度、先问我账单、进账、借入 / 还钱、给已有小票贴纸、保修、规则、
//      问账的追问）—— 1.0 的路由认不得这些词（探针实测见 `KeeperRules` 文件头）。
//   3. 都没命中 → 1.0 的路由（`AssistantRouterRules` 三票合成）→ 五动词分派：
//      记 → `.draft`（⛔ 不落库，付款那一下 U2 才写）；问 → `.answer`（`LedgerQueryEngine` 同一份过滤口径算，
//      ⛔ 不出百分比）；改 / 删 → `.proposal`（`SingleEntryEdit` / `BulkLedgerEdit` 先出预览）；
//      配 → 电力 / 规则摆确认小票，v7 砍掉的设置一句拒绝，别处办的一句指路；教 → 一句怎么说。
//   4. 说完的每一句过 `KeeperWords.sanitize`；任何一步抛错 → 「出票口卡纸了，再来一次」。
//  `apply(proposal)` 才写：改 / 删走 1.0 的 `applySingleEntry` / `applyBulkEdit`，回执 `HistoryEngine.record(actor: .keeper)`
//  带着你当时那句话、逆操作是整行快照（撤销原样回来）；电力 / 额度 / 先问我账单走可注入的 `KeeperActions`。
//
//  ⚠️ 对话历史只在内存（`turns`），App 一退就没了（IMPLEMENTATION-PLAN §1 总控默认）。
//
//  AI 接口批 F5 加的（契约 docs/v7/ai/AI-CONTRACTS.md §0.3、§2.18；`handle` 的签名与行为不变）：
//  · `reply`：同一条路，多带「办不了的原因」（`KeeperEscalationReason`，规格 §2.5 那几处设），会话编排据此决定升级 / 提示联网；
//    （总控 11-11 裁定又加两处：改账被拒 `editRefused`、一张都没对上 `editNoMatch`。）
//    另认「看上个月的月结单」「8 号那天买了什么」「看趋势」→ `.present`（只有 `reply` 认，老路的壳不懂展示出口）。
//  · `discardLastReply`：上一次 `reply` 当没说过（云端连不上、升级到工具路线时）。
//  · 撤销、收摊 / 补收、刚才那张改日子 / 改备注 / 换店：规则认（两个大脑都有），摆确认小票，按「好」才写；
//    改日子 / 备注 / 换店走 `ReceiptWriter.editTime / editNote / editShop`（⛔ 不走 `keeperApply`）。
//  · X1 补漏：批量删的欠条名单换成 `IOUEngine.deleteCascade` 的判据（还过钱的留着），确认小票点名。
//
//  FX-A 加的（R1 复审）：
//  · 草稿卡的去向回到引擎（R1-13）：会话编排在每句开头看引擎挂着的那张卡 —— 付掉 / 算了 / 过期了就调 `draftSettled`。
//    付掉的那张 5 分钟内说「改成 35」「是昨天的」「换到吃饭」= 改那张已经记上的小票（改的提案），⛔ 不再摆一张新草稿卡；
//    付掉之后说「算了」照实说已经记上了。`holdsDraft` 给会话编排判「引擎说了不记 ⇒ 卡也收掉」。
//  · 按「好」那一刻比对摆卡时的样子（R1-4 / R1-11）：删 AA 小票的连带名单、电力 / 额度的「从 A 到 B」、非删除批量命中的那批小票，
//    与摆卡时不一样 ⇒ 抛 `AssistantPreviewFailure(changedAfterPreview: true)`、一个字节不写（与 `propose_receipt_edit` / C1 同一个落点）。
//
//  第四轮 W1a 加的（RULINGS H1-78「联网时规则缩到一小撮，其余交给 Claude」；审查清单 A1 的联网那一半、A2）：
//  · `reply(_:context:scope:)` 多一个开关：会话编排的云端那一路传 `.cloud`，别处（端侧、老路、单测）默认 `.full`，行为一个字不变。
//  · `.cloud` 时这几条规则不接，整句交工具循环（升级原因 `cloudRuleOff`）：进账、借还（借入 / 别人还我 / 我还别人 / 记账那一跳读成借出的）、
//    给刚才那张贴贴纸、总预算 —— 电力那三条（设 / 撤 / 问）只认整句就是那一件事的精确句式（`KeeperHandoff.isPreciseBudget`），
//    走模型那一跳落到「配」的设电力 / 撤电力也不接。草稿卡挂着时给那张草稿贴纸是接上一句，照旧。
//  · `.cloud` 时引擎的反问和固定拒绝不摆给用户（升级原因 `askBack`）：哪一天 / 多少钱 / 这张是哪个数 / 几个人分 / 哪家店 / 还给谁、
//    「还没发生，到那天再说」。`.full` 时照旧摆出来、⛔ 不带升级原因。
//  · `.cloud` 时问账先过 1.0 的拒绝闸（`LedgerQueryRules.refusal(for:)`，只调不改）：时段 / 平均 / 金额条件引擎答不了的升级（`queryRefused`）。
//  · `.cloud` 时草稿卡挂着、说了一句带自己金额和商户 / 店又没改口的话（「Tesco 12.40」挂着时「Coffee 3.5」），当新的一笔、⛔ 不打补丁
//    （`KeeperHandoff.isFreshReceipt`；对方例句第 51 句）。
//    （端侧那一半 W1a 没开，第四轮 W1b 开了，见下。）
//  · `continuesThread`：放手的闸问「这一句是不是在接本引擎手里那件事」；`forgetAsks`：这一句交给工具循环之后，本引擎的「上一问」作废。
//
//  第四轮 W1b 加的（没联网那条路 —— 端侧 / 只有规则的人唯一的大脑；审查清单 A1 改法最后一条、A2 的没联网那一半、A3、B5；
//  逐句改前 / 改后见 docs/v7/ai/W1b-NOTES.md）。两条目标、冲突时前一条赢：① 别把账办错；② 别把现在办得对的普通开销挡到「要联网」后面。
//  · 收紧的规则（判据在 `KeeperRules` / `KeeperIOUPhrases` / `KeeperBankRules`）：钱往外走的不记成进账；借入不收「我 / me」（改记借出）；
//    贴纸要指着一张、不是问句；点了店的「预算」= 这家店的额度、电力不是主语的不认电力；「AA membership」「banana split」不是分摊；
//    「还买了水 3 块」的「还」是「又」；「小李帮我垫了 24」是别人付的；问怎么办 / 请掌柜记一笔不是问钱庄；「got 20 back from Amazon」是退款。
//  · 追问：「算了」= 这一问作废；问「多少钱？」时带了别的东西（「打车 15」）= 新的一笔；草稿卡挂着时一句新的「商户 + 金额」不打补丁（同 W1a 联网那一半）。
//  · 日子 / 币种：「8 号」「on the 8th」「11 月 8 号」「上个月 8 号」规则先读掉（`KeeperRules.namedDay`）；「下周的火车票」剪掉修饰；
//    「上周三」按日历周；「Sat」「two days ago」换成 1.0 读得出的写法；「円」= 日元；读不出的日子、分不清日元人民币的「¥」⇒ 回「要联网」。
//  · 问账：1.0 的拒绝闸没联网也过（`.budgetRemaining` 除外，引擎答店时带着额度还剩）；另拦「线上 / 线下」筛选、点了星期几。
//  · 「刚才那笔」（A3）：伴行（AA 欠条、自动存、报销差额）不算最近写下的那张；引擎钉住的那张 5 分钟内、之后没再写过别的才算。
//  · 回「要联网」用现成的升级原因（`outOfScope` / `queryRefused`，端侧都落「这句要联网才答得了。」+ 钮），没有新加原因。
//  · 币种（RULINGS H4-95，2026-11-13）：「200 元」= 人民币、「200 块」= 主币种，都不反问 —— 1.0 读完之后在 `currencyFor` / `incomeDraft` /
//    `counterpartyDraft` / 追问「多少钱？」的回答里改写（`KeeperRules.yuanCurrency`），联网与没联网同一处；电力和店的额度不读币种（永远主币种）；
//    「咖啡 3 元 5」1.0 读成两个数时没联网回「要联网」（贴纸只印得出主币种）。草稿卡上不加换币种的口子。
//
//  第四轮 W14 加的（RULINGS H4-104「只砍抽取快路」，2026-11-14）：
//  · `.cloud` 时引擎一次模型都不问：`modelIfReady` 抛 `KeeperCloudNoModel`，`respond` 落升级原因 `cloudNoModel`（整句交工具循环）。
//    放手的闸只把留给规则的那几支交到这里（撤销 / 收摊 / 精确句式 / 钱庄印出来的问法 / 订阅问句 / 接上一句 / 给刚才那张补备注），
//    这几支规则没接住时原来会落到 `resolve` → `route`（又发一次抽取），现在一律升级。`.full` 一个字不变。
//  · 联网时已走不到、这一批没删的（以后另批清理）：`logReply` / `makeDraft` 里 `if cloud` 的那几处（W13 的 shape 闸、`KeeperCloudDraftRules` 的商户 / 店 / 补金额）——
//    它们都排在 `modelIfReady().sentence` 之后。
//
//  借还的币种（没联网那一段；所有者 / 总控定的新规矩，联网时这一段开头照旧 `cloudRuleOff`、一个字没动）：
//  · 借还那一段抽成 `loanReply`（借入 / 别人问我借 / 别人还我 / 我还别人，判断次序不变），币种改读 `saidLoanCurrency`：「元」、1.0 记账那条路读币种用的
//    `currencyPrior`、日本 / 中国地名定下来的裸 ¥、「円」，都是现成的识别函数，⛔ 不另写词表；之前只认「元」，「日元 / ¥ / yen / 人民币」全被落成主币种。
//  · 借入 / 别人问我借：明说的 ?? 主币种（不跟旧欠条走；说了「块」也是主币种）。别人还我 / 我还别人：点了名 ⇒ 明说的；没明说 ⇒ 跟这个人在这一侧
//    的欠条走（有主币种那一组用主币种，没有就用他最近那一组，一张都没有 = 主币种）。没点名：一个人 ⇒ 他那一侧选组的规矩照旧、只是「句子那种币种」改用明说的；
//    两个人以上 ⇒ 先问「谁」，答了之后按问之前明说的币种记，没说就照上一条跟他的欠条走（`Pending.counterparty` 的币种改成可选，nil = 没说）。
//  · 「块」不算明说了币种（所有者 / 总控 11-17 定）：点了名的还钱 / 收回、以及问过「谁」之后答了名字，说了「块」和什么都没说走同一条判法（`loanCurrencyFollowingIOUs`）。
//    理由：对方只欠外币时把「3000 块」记成主币种，就是这次要修的那种错；平常情形（对方有主币种那一组 / 一张欠条都没有）结果仍是主币种。
//  · 裸 ¥ 分不清日元人民币 ⇒ 问「3000 是日元还是人民币？」+ 两颗贴纸（`Pending.loanYenOrYuan`，与花销那条路的 `yenOrYuan` 分开）：答了就把 ¥ 换成那一种、
//    重新走 `loanReply`；答了别的 = 这一问作废。例外：没点名、而还钱 / 收回那一侧一个人都没有 ⇒ 不问，直接回「钱庄里没有没还完的欠条。」。
//  · 主币种本身是 CNY / JPY 时，贴着数的裸 ¥ 算明说了主币种（1.0 记账同口径：`bareYenReading` 回 nil → 主币种），不问、也不跟欠条走。
//

import Foundation
import SwiftData

/// 对话里的一轮（15 屏：YOU · 14:06「这个月咖啡喝了多少」→ 答案块）。只在内存。
struct KeeperTurn: Identifiable {
    let id = UUID()
    let at: Date
    let said: String
    let reply: KeeperOutcome
}

/// 要调模型的那一跳碰上模型没就绪（fix10）：`KeeperEngine.handle` 把它变成 `.unavailable`。
struct KeeperModelNotReady: Error, Equatable {}

/// 第四轮 W14（RULINGS H4-104）：联网那一档（`KeeperRulesScope.cloud`）走到了要问模型的那一跳 —— 联网时引擎不再问模型，
/// `respond` 把它变成升级原因 `cloudNoModel`（整句交工具循环）。
struct KeeperCloudNoModel: Error, Equatable {}

/// 收摊写成了却找不到那条回执（不该发生；F5）。
struct KeeperRecordMissing: Error, Equatable {}

/// 这一句按哪套规则办（第四轮 W1a · RULINGS H1-78）。
enum KeeperRulesScope: Sendable {
    /// 全套规则（端侧 / 只有规则、老路、单测的默认）。
    case full
    /// 联网（会话编排的云端那一路）：规则只留一小撮，别的升级到工具循环（见文件头「第四轮 W1a」）。
    case cloud
}

@MainActor
final class KeeperEngine: KeeperEngineProtocol {

    /// 总控合流时注入真实实现（PowerEngine / ShopsEngine / BillsEngine）；没注入前是「未接线」。
    static var sharedActions: KeeperActions = UnwiredKeeperActions()

    /// 全 App 一个掌柜（掌柜条在每个频道都在，同一段对话）。第一次用到时才建。
    static var shared: KeeperEngine {
        if let existing = sharedInstance { return existing }
        let made = KeeperEngine()
        sharedInstance = made
        return made
    }
    private static var sharedInstance: KeeperEngine?

    /// 最近一张落库的主小票（「刚才那笔改成 30」指它；工具那条路的 `ref: "last"`、上下文头的 `last_receipt` 也读它）。
    /// `install()` 监听 `receiptWritten` 记下。第五批 W16（RULINGS H5-110 ⑧ ⑨）：落盘在 App 组、只在当天有效、后台自动补打的固定账单不算 ——
    /// 存取与判据在 `KeeperLastReceipt`（这里只看 id 和日子；`KeeperLastReceipt.current(context:)` 另核那张还在、是主小票）。
    static var lastWrittenReceiptID: UUID? { KeeperLastReceipt.currentID() }
    /// 每记下一张主小票加一（W1b · 清单 A3：引擎自己钉住的那一张之后又写过别的 ⇒ 「刚才那笔」让给新写的那张）。
    static private(set) var writtenSerial = 0
    /// 最近写下的几张主小票各是第几张（引擎钉住付掉的那张时拿它对：钉之前又写过别的也算「之后写过」）。只留最近 64 张。
    static private(set) var writtenSerials: [UUID: Int] = [:]

    /// 监听事件（壳启动时调一次）：记住最近写下的那张小票。重复调只登记一次，`StreetEvents.reset()` 之后能再装
    /// （键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("KeeperEngine.on") {
            StreetEvents.on { event, _ in
                guard case .receiptWritten(let tx) = event, !KeeperEngine.isCompanionRow(tx) else { return }
                // W16 · ⑨：后台自动打出来的固定账单不算「刚才那笔」（「先问我」由人按了才打的那张照记）。
                if BillsEngine.isAutoPosting { return }
                KeeperLastReceipt.record(tx.id)
                KeeperEngine.writtenSerial += 1
                KeeperEngine.writtenSerials[tx.id] = KeeperEngine.writtenSerial
                if KeeperEngine.writtenSerials.count > 64 {
                    let floor = KeeperEngine.writtenSerial - 32
                    KeeperEngine.writtenSerials = KeeperEngine.writtenSerials.filter { $0.value > floor }
                }
            }
        }
    }

    /// 一次写入里跟着主小票一起落库的「伴行」——「刚才那笔」⛔ 不指它们（第四轮 W1b · 清单 A3）：
    /// · AA / 别人付的那张欠条（`splitSourceID` + 借出档；同 `StampEngine.isEligible` 的「AA 欠条伴行」）：AA 写的是「我的那份 → 欠条们」，
    ///   改前最后一个 `receiptWritten` 是欠条，「刚才那笔改成 30」改的是欠条那一行；
    /// · 发工资后自动存进金库的那几张（`source == autoSave`）：改前带自动存的工资进账之后，「刚才那笔」指的是自动存那一张；
    /// · 报销差额回店那一张（`settlement-adjust`，同 `StampEngine` 的「挪账」）。
    /// 还款行（`loanRepay`，也挂 `splitSourceID` = 那张欠条）是还钱那一下的主小票，照记。手动存进金库的那张也是那一下的主小票，照记。
    static func isCompanionRow(_ tx: Transaction) -> Bool {
        if tx.splitSourceID != nil, tx.kind == .loanOut { return true }
        if tx.source == ReceiptSource.autoSave { return true }
        return tx.source == BankKit.settlementAdjust
    }

    // MARK: 依赖

    let model: KeeperModelPort
    let actions: KeeperActions
    private let readiness: () -> Bool
    private let clock: () -> Date
    private let langProvider: () -> String

    init(model: KeeperModelPort? = nil,
         actions: KeeperActions? = nil,
         readiness: (() -> Bool)? = nil,
         clock: (() -> Date)? = nil,
         lang: (() -> String)? = nil) {
        self.model = model ?? LiveKeeperModel()
        self.actions = actions ?? KeeperEngine.sharedActions
        // 下一版 · 中国内地：内地店面不调手机上的 Apple 模型（`KeeperRegion.onDeviceModelAllowed`），所以默认的就绪判据走 `OnDeviceModelGate`
        //（非内地 = 原来的 `AIReadiness.current.isReady`）。要调模型的几跳都经 `modelIfReady()`，没就绪 ⇒ `.unavailable`。
        self.readiness = readiness ?? { OnDeviceModelGate.ready }
        self.clock = clock ?? { StreetClock.now() }
        self.langProvider = lang ?? { AppLanguage.current }
    }

    var isAvailable: Bool { readiness() }

    /// 订阅快照从哪读（第三轮 S1：问订阅的事由规则照它答，RULINGS F8-44）。默认 App 里那一份；单测换成自己的。
    var subscriptionReader: () -> SubscriptionSnapshot = { SubscriptionCenter.shared.snapshot }

    /// 要调模型的那几跳从这里拿模型；没就绪 ⇒ 抛 `KeeperModelNotReady`，`handle` 把它变成 `.unavailable`（fix10）。
    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网那一档一律抛 `KeeperCloudNoModel`（排在就绪之前）—— 联网时引擎一次模型都不问，
    /// 留给规则的那几支规则没接住时升级到工具循环（`cloudNoModel`），⛔ 不再回头发一次抽取。没联网的档位一个字不变。
    private func modelIfReady() throws -> KeeperModelPort {
        if cloud { throw KeeperCloudNoModel() }
        guard isAvailable else { throw KeeperModelNotReady() }
        return model
    }

    // MARK: 会话状态（只在内存）

    /// 这次会话说过的话与回法。
    private(set) var turns: [KeeperTurn] = []
    /// 1.0 的多轮状态机（草稿卡挂着时「改成 35」「是昨天的」读成补丁）。
    private(set) var thread = AssistantThread()
    /// 指「刚才那笔」用的小票 id（付掉的草稿卡、无界面入口、测试设的；没设 / 过期 ⇒ `lastWrittenReceiptID`）。
    /// 第四轮 W1b（清单 A3「付过一张引擎的草稿卡之后，`lastReceiptID` 一直钉在那一张」）：钉下之后只在 5 分钟内（`AssistantThread.ttl`）、
    /// 而且之后没有再写过别的主小票时算（`recentReceiptID`）—— 改前它压过 `lastWrittenReceiptID`，之后用进店页记的小票「刚才那笔」指不到。
    var lastReceiptID: UUID? {
        didSet {
            pinnedAt = lastReceiptID == nil ? nil : clock()
            // 这张是第几张写下的（付掉的草稿卡：付款那一刻；夹具 / 测试指的老小票没有记录 ⇒ 按现在算）。之后又写过别的 ⇒ 不再算它。
            pinnedSerial = lastReceiptID.flatMap { KeeperEngine.writtenSerials[$0] } ?? KeeperEngine.writtenSerial
        }
    }
    private var pinnedAt: Date?
    private var pinnedSerial = 0

    /// 「刚才那笔」现在指哪一张（见 `lastReceiptID`）。
    var recentReceiptID: UUID? {
        if let id = lastReceiptID, let at = pinnedAt, clock().timeIntervalSince(at) <= AssistantThread.ttl,
           KeeperEngine.writtenSerial == pinnedSerial {
            return id
        }
        return KeeperEngine.lastWrittenReceiptID
    }

    private enum Pending {
        case chooseVerb(original: String)
        case aaPeople(draft: ReceiptDraft, utterance: String)
        /// `currency` = 问「谁」之前这句话明说的币种（「块」不算明说）；nil = 没说 ⇒ 答了名字之后跟他这一侧的欠条走（`loanCurrencyFollowingIOUs`）。
        case counterparty(entry: ReceiptEntry, amount: Double, currency: String?, date: Date, utterance: String)
        case limitShop(amount: Double?)
        case amount(draft: ReceiptDraft, utterance: String)
        /// 第五批 W16 · ②：没联网时一句里好几个数，问了「这一张是多少？」—— 点了贴纸接回原句（`draft` = 原句读出来、还没有金额的那张）。
        case pickAmount(draft: ReceiptDraft, utterance: String)
        /// 第五批 W16 · ③：没联网时只写了 ¥，问了「日元还是人民币？」（`utterance` = 原句）。
        case yenOrYuan(utterance: String)
        /// 借还那一段只写了 ¥（没联网时）：问了「日元还是人民币？」（`utterance` = 原句；答了换掉 ¥ 重新走 `loanReply`）。与花销那条路的 `yenOrYuan` 分开。
        case loanYenOrYuan(utterance: String)
    }
    private var pending: (state: Pending, at: Date)?

    /// 草稿卡挂着时的那份 v7 草稿与原话（补丁打完要把 v7 那几格带回来）。
    private var heldDraft: (draft: ReceiptDraft, utterance: String)?
    /// 挂着的那张草稿卡已经付掉了：写下的那张小票（`thread` 还挂着那张草稿，5 分钟内的补丁改它；FX-A · R1-13）。
    private var paidDraft: UUID?

    /// 引擎这边还挂着一张没付的草稿（会话编排判「引擎说了不记 ⇒ 卡也收掉」用；FX-A · R1-13）。
    var holdsDraft: Bool { heldDraft != nil }

    /// 上一个答案（「上个月呢」「只看星巴克」「这家店定个额度」）。
    private var lastAnswer: (query: LedgerQuery, shop: String?)?
    /// 上一句说到的店（「这家店额度改成 150」）。
    private var lastShop: String?
    /// 上一个钱庄答案问的是什么（R2：「上个月呢」「阿明呢」接着它）。
    private var lastBank: KeeperBankAsk?

    /// 摆出去还没按「好」的预览（按提案 id 找回）。
    private enum Plan {
        case single(SingleEntryPlan)
        /// FX-A · R1-4：删一张小票 + 摆卡那一刻算的连带欠条名单（卡上印的就是它；按「好」时重算，不一样就不写）。
        case singleDelete(SingleEntryPlan, SplitDebtCascade)
        /// `matched`：摆卡那一刻这次筛选圈到的小票（FX-A · R1-11：非删除的批量按「好」时重筛，圈到的不一样就不写）。
        case bulk(BulkEditPlan, LedgerEditRequest, matched: Set<UUID>)
        /// F5：改日子 / 备注 / 换店 —— 摆卡那一刻这张小票的样子（按「好」时比一遍，变了就不写）。
        case patch(TransactionSnapshot)
        /// FX-A · R1-11：电力 —— 摆卡那一刻这一期的电力额（nil = 没设）；按「好」时不一样就不写（卡上印着「从 A 到 B」）。
        case power(Double?)
        /// FX-A · R1-11：按店额度 —— 摆卡那一刻那家店的额度（nil = 没定）。
        case limit(shop: String, before: Double?)
    }
    private var plans: [UUID: Plan] = [:]

    // MARK: AI 接口批 F5：办不了的原因 +「这一句当没说过」（契约 §0.3、§2.18）

    /// 这一句办不了的原因（规格 §2.5 列的那几处设；每句开头清掉）。`reply` 读它，`handle` 不管。
    private var escalation: KeeperEscalationReason?
    /// 这一句按哪套规则办（W1a）：`reply` 进来时设、出去时放回 `.full`。
    private var scope: KeeperRulesScope = .full
    private var cloud: Bool { scope == .cloud }
    /// `reply` 开头拍下的多轮状态（`discardLastReply` 把引擎退回这一句之前）。
    private var savedState: SavedState?

    private struct SavedState {
        var turns: [KeeperTurn]
        var thread: AssistantThread
        var pending: (state: Pending, at: Date)?
        var heldDraft: (draft: ReceiptDraft, utterance: String)?
        var paidDraft: UUID?
        var lastAnswer: (query: LedgerQuery, shop: String?)?
        var lastShop: String?
        var lastBank: KeeperBankAsk?
        var plans: [UUID: Plan]
    }

    private var state: SavedState {
        get { SavedState(turns: turns, thread: thread, pending: pending, heldDraft: heldDraft, paidDraft: paidDraft, lastAnswer: lastAnswer,
                         lastShop: lastShop, lastBank: lastBank, plans: plans) }
        set {
            turns = newValue.turns
            thread = newValue.thread
            pending = newValue.pending
            heldDraft = newValue.heldDraft
            paidDraft = newValue.paidDraft
            lastAnswer = newValue.lastAnswer
            lastShop = newValue.lastShop
            lastBank = newValue.lastBank
            plans = newValue.plans
        }
    }

    // MARK: - 入口

    /// 老路（`KeeperBridge` 没有会话编排时 / 新手引导第二步）与现有单测用的入口。签名与行为不变（契约 §2.18）：
    /// 与 `reply` 走同一条路，只是不认「摆卡 / 去某页」那几句（老路的壳不认识展示出口）。
    func handle(_ text: String, context: ModelContext) async -> KeeperOutcome {
        await respond(text, context: context)
    }

    /// 会话编排（F5）用的入口：回法 + 办不了的原因（`KeeperReply.escalation`，规格 §2.5 的升级触发点）。
    /// 「看上个月的月结单」「8 号那天买了什么」「看趋势」这类规则认得出的句子回 `.present`（规格 §9 第 6 步），交给展示出口摆卡。
    /// `scope`（W1a）：会话编排的云端那一路传 `.cloud`（规则缩到一小撮，见文件头）；默认 `.full`，行为与 W1a 之前一个字不差。
    func reply(_ text: String, context: ModelContext, scope: KeeperRulesScope = .full) async -> KeeperReply {
        self.scope = scope
        defer { self.scope = .full }
        savedState = state
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !said.isEmpty, let request = subscriptionRequest(said, context: context) ?? presentRequest(said, now: clock()) {
            // W1b · WIN-033（总控 11-14 跟进二第三条）：趋势卡只画整本账 ——「Show my coffee spending trend」「星巴克的走势」点了店 / 商户，
            // 摆整本账的卡是答错 ⇒ 回「这句要联网才答得了」（`outOfScope`），⛔ 不摆卡。联网时这类句子闸就交工具循环了（不带数），到不了这里。
            if case .trend = request, Self.namesAShopOrMerchant(said, context: context) {
                escalation = nil
                let outcome = KeeperWords.sanitize(escalate(.outOfScope, .say(KeeperCopy.outOfScope(langProvider()))))
                turns.append(KeeperTurn(at: clock(), said: said, reply: outcome))
                return KeeperReply(outcome: outcome, escalation: escalation)
            }
            turns.append(KeeperTurn(at: clock(), said: said, reply: .present(request)))
            lastAnswer = nil    // 「上个月呢」从此不接更早那一问（同钱庄答案的做法）
            return KeeperReply(outcome: .present(request), escalation: nil)
        }
        let outcome = await respond(text, context: context)
        return KeeperReply(outcome: outcome, escalation: escalation)
    }

    /// 刚才那一句（上一次 `reply`）当没说过：多轮状态退回那一句之前（追问、草稿挂起、上一个答案、摆着的提案、说过的话）。
    /// 会话编排在两种时候调：云端连不上（那一轮的回法整个丢掉，免得挂着的「记还是问」把下一句带偏，F3-NOTES ⑤）；
    /// 云端升级到工具路线（这一句由工具路线办，引擎里不该留下它的追问）。
    func discardLastReply() {
        guard let saved = savedState else { return }
        state = saved
        savedState = nil
    }

    private func respond(_ text: String, context: ModelContext) async -> KeeperOutcome {
        escalation = nil
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lang = langProvider()
        let outcome: KeeperOutcome
        if said.isEmpty {
            outcome = .say(KeeperCopy.emptyPrompt(lang))
        } else {
            // fix10（规格 §10 第 6 条）：规则先走 —— 模型没就绪也照样答「阿明还欠我多少」「电力还剩多少」这类纯规则的句子；
            // 只有真走到要调模型的那一跳（`modelIfReady`）才回 `.unavailable`。
            let now = clock()
            do {
                outcome = try await resolve(said, context: context, now: now, lang: lang)
            } catch is KeeperModelNotReady {
                escalation = .modelUnavailable
                outcome = .unavailable
            } catch is KeeperCloudNoModel {
                // W14：只在 `.cloud` 抛；这句话不会摆出来（会话编排丢掉这一轮、整句交工具循环），回法同 `cloudRuleOff`。
                escalation = .cloudNoModel
                outcome = .say(KeeperCopy.outOfScope(lang))
            } catch LedgerIntentError.databaseUnavailable {
                // 账本库打不开（降级）：写入全被闸拒了，原因只可能是这个；不设 escalation，和下面泛泛那档一样。
                outcome = .say(AssistantPreviewCopy.databaseUnavailable(lang))
            } catch {
                outcome = .say(KeeperCopy.paperJam(lang))
            }
        }
        let clean = KeeperWords.sanitize(outcome)
        turns.append(KeeperTurn(at: clock(), said: said, reply: clean))
        return clean
    }

    /// 办不了：记下原因（规格 §2.5 的升级触发点），回法照旧是今天那句话。
    private func escalate(_ reason: KeeperEscalationReason, _ outcome: KeeperOutcome) -> KeeperOutcome {
        escalation = reason
        return outcome
    }

    /// W1a：联网时这条规则不接（进账 / 借还 / 贴纸 / 总预算），整句交工具循环。只在 `.cloud` 时调；那句话不会摆出来（会话编排丢掉这一轮）。
    private func cloudRuleOff(_ lang: String) -> KeeperOutcome {
        escalate(.cloudRuleOff, .say(KeeperCopy.outOfScope(lang)))
    }

    /// W1a：引擎的反问 / 固定拒绝。`.cloud` 时带上升级原因（会话编排丢掉这一轮、整句交工具循环）；`.full` 时原样回、⛔ 不带原因（端侧一个字不变）。
    private func askBack(_ outcome: KeeperOutcome) -> KeeperOutcome {
        cloud ? escalate(.askBack, outcome) : outcome
    }

    /// 清掉这段对话（UI 的「重新开始」；也给测试用）。
    func reset() {
        turns = []
        thread.clear()
        pending = nil
        heldDraft = nil
        paidDraft = nil
        lastAnswer = nil
        lastShop = nil
        lastBank = nil
        plans = [:]
        savedState = nil
    }

    /// 挂着的那张草稿卡离开了「摆着」（FX-A · R1-13；会话编排在每句开头调）：付掉了 ⇒ `paidReceiptID` = 写下的那张，
    /// 「刚才那笔」从此指它，5 分钟内的补丁改它（走改的提案）；算了 / 过期 / 没办成 / 被顶替 ⇒ nil，草稿和挂起一起作废。
    func draftSettled(paidReceiptID: UUID?) {
        heldDraft = nil
        if let id = paidReceiptID {
            lastReceiptID = id
            if case .card(.logDraft)? = thread.pending { paidDraft = id } else { paidDraft = nil }
        } else {
            thread.clear()
            paidDraft = nil
        }
    }

    // MARK: - W1a：放手的闸要问的两件事

    /// 这一句是不是在接本引擎手里那件事（RULINGS H1-78「接上一句的短话，而且引擎手里确实有上一问」）：
    /// ① 挂着的追问（5 分钟内）照 `followUpReply` ① 的收法；② 草稿卡挂着 / 刚付掉（5 分钟内）：给草稿贴纸、或 1.0 的多轮判据读成
    /// 改一格 / 分给谁 / 算了 / 撤销 —— 说了钱往哪走的不算（「给妈妈转了 200」是一句新话，⛔ 别读成改金额）；
    /// ③ 上一个答案的接话（「上个月呢」「只看星巴克」「这家店定个额度」）；④ 钱庄答案的接话（「上个月呢」「阿明呢」「10 月呢」）。
    /// 判据与 `followUpReply` / `bankReply` / `v7Reply` 末尾那几处同一份；⛔ 不改任何状态。
    func continuesThread(_ text: String, context: ModelContext) -> Bool {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return false }
        let now = clock()
        if let state = livePending(now) {
            if KeeperRules.isCancel(said) { return true }       // W1b：引擎那一问作废（同 `followUpReply` ①）
            switch state {
            case .chooseVerb:
                if KeeperRules.hit(#"^\s*(?:记一笔|记|记账|log it|log|问一下|问|查|look it up|ask|改一张|改|fix one|fix|edit)\s*$"#, said) { return true }
            case .aaPeople:
                if let n = KeeperRules.peopleCount(said) ?? KeeperRules.smallNumber(said.replacingOccurrences(of: "个", with: "")),
                   (2...20).contains(n) { return true }
            case .counterparty:
                if let name = KeeperRules.cleanName(said), name.count <= 12, KeeperRules.amounts(said).isEmpty { return true }
            case .limitShop:
                if KeeperRules.mentionedShop(said, shops: KeeperFacts.shopNames(context: context)) != nil { return true }
            case .amount:
                if KeeperRules.isBareAmount(said), let a = KeeperRules.singleAmount(said), a > 0 { return true }   // W1b：「打车 15」是新的一笔
            case .pickAmount:      // W16 · ②（只在没联网时挂；同 `followUpReply` 的收法）
                if KeeperRules.isBareAmount(said), let a = KeeperRules.singleAmount(said), a > 0 { return true }
            case .yenOrYuan, .loanYenOrYuan:       // W16 · ③（只在没联网时挂）；借还那一支同判据
                if KeeperOfflineRules.yenAnswer(said) != nil { return true }
            }
        }
        let paidStillLatest = paidDraft.map { $0 == recentReceiptID } ?? false     // W1b · A3：付掉之后又记过别的 ⇒ 不再接它
        if heldDraft != nil || paidStillLatest, case .card(.logDraft)? = thread.pending, !thread.isExpired(now) {
            if heldDraft != nil, KeeperRules.stickerCommand(said) != nil { return true }
            if !KeeperHandoff.mentionsDirection(said) {
                switch thread.follow(said, now: now, categories: TransactionManager(context: context).getAllCategoryNames()) {
                case .draftPatch(let patch): if !KeeperHandoff.isFreshReceipt(said, patch: patch) { return true }   // 「Coffee 3.5」是新的一笔
                case .dismiss, .undo: return true
                case .draftNames(let names): if heldDraft != nil, !names.isEmpty { return true }
                default: break
                }
            }
        }
        if let last = lastAnswer {
            if KeeperRules.isPeriodOnlyFollowUp(said), LedgerQueryRules.periodPrior(said) != nil { return true }
            if KeeperRules.onlyMerchantFollowUp(said) != nil { return true }
            if KeeperRules.refersToThisShop(said), KeeperRules.mentionsLimit(said), KeeperRules.singleAmount(said) == nil,
               last.shop != nil { return true }
        }
        if let lastBank, KeeperBankRules.followUp(said, last: lastBank, lexicon: { KeeperBankAnswers.lexicon(context: context) }) != nil {
            return true
        }
        return false
    }

    /// 这一句交给了工具循环（闸放手 / 引擎升级）之后调：本引擎的「上一问」不再是对话里最近的那一问 —— 挂着的追问、上一个答案、
    /// 上一个钱庄答案、上一句说到的店都作废，免得下一句「上个月呢」「额度改成 150」接到更早那一问上。
    /// 挂着 / 刚付掉的草稿卡还摆在屏上，留着（「改成 35」照样改它）。
    func forgetAsks() {
        pending = nil
        lastAnswer = nil
        lastBank = nil
        lastShop = nil
    }

    // MARK: - 分派

    private func resolve(_ text: String, context: ModelContext, now: Date, lang: String) async throws -> KeeperOutcome {
        let world = World(context: context, now: now, lang: lang)
        if let reply = bankReply(text, world) { return reply }
        if let reply = try await followUpReply(text, world) { return reply }
        if let reply = try await v7Reply(text, world) { return reply }

        // W14：联网那一档到这里就升级（`modelIfReady` 抛 `KeeperCloudNoModel`），⛔ 不再发抽取。
        let route = try await modelIfReady().route(text, names: world.routingNames, runtime: world.runtime)
        switch route {
        case .outOfScope:
            if let reply = try await v7Fallback(text, world) { return reply }
            return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang)))
        case .unclear:
            if let reply = try await v7Fallback(text, world) { return reply }
            hold(.chooseVerb(original: text), now)
            let u = KeeperCopy.unclear(lang)
            return escalate(.unclear, .followUp(question: u.question, chips: u.chips))
        case .verb(let verb):
            switch verb {
            case .log:       return try await logReply(text, world)
            case .query:     return try await queryReply(text, world)
            case .edit:      return try await editReply(text, world)
            case .configure: return try await configureReply(text, world)
            case .teach:     return escalate(.teach, .say(KeeperCopy.teach(lang)))
            }
        }
    }

    // MARK: - F5：摆卡 / 去某页（只有 `reply` 走这一步）

    /// W1b · WIN-033：句里点了账上的店（三种叫法，`KeeperRules.mentionedShop`）或记过的商户（英文按整词）。只在趋势那一句读库。
    static func namesAShopOrMerchant(_ text: String, context: ModelContext) -> Bool {
        if KeeperRules.mentionedShop(text, shops: KeeperFacts.shopNames(context: context)) != nil { return true }
        return KeeperBankRules.longestMention(of: KeeperFacts.merchantNames(context: context), in: text) != nil
    }

    /// 「看上个月的月结单」→ 月结单卡；「8 号那天买了什么」→ 某一天的卡；「看趋势」→ 趋势卡（规格 §9 第 6 步）。都不是 = nil。
    /// 卡上的数由展示出口从库里算（`KeeperCardDataBuilder`），引擎这里只认句子。
    private func presentRequest(_ text: String, now: Date) -> KeeperPresentRequest? {
        if let period = KeeperRules.statementRequest(text) { return .statement(period: period, currency: nil) }
        if let dayKey = KeeperRules.dayRequest(text, now: now) { return .day(dayKey: dayKey, route: false) }
        if KeeperRules.trendRequest(text) { return .trend(currency: nil, share: .full, excludeFixed: false) }
        return nil
    }

    /// 问订阅的事（第三轮 S1，RULINGS F8-44；稿图 112）：「怎么订阅」「订阅到哪天」「怎么取消订阅」「我有个优惠码」照订阅快照答一句 +
    /// 一条去处条；「把 Netflix 的订阅取消」是别家的，固定账单里有那一条才接。认法与答句在 `KeeperSubscriptionRules.swift`。
    /// 库（在跑的固定账单的名字）只在句子里真的带「订阅」这类词时才读。
    private func subscriptionRequest(_ text: String, context: ModelContext) -> KeeperPresentRequest? {
        guard KeeperSubscriptionRules.ask(text) != nil
                || KeeperRules.hit(#"订阅|\bsubscri\w*|\bunsubscribe\b"#, text) else { return nil }
        guard let ask = KeeperSubscriptionRules.ask(text, bills: KeeperSubscriptionAsk.BillRef.running(context: context)) else { return nil }
        return .subscription(KeeperSubscriptionCopy.reply(ask, snapshot: subscriptionReader(), lang: langProvider()))
    }

    /// 一句话里要反复用的库里的东西（只读一次）。
    private struct World {
        let context: ModelContext
        let now: Date
        let lang: String
        let manager: TransactionManager
        let home: String
        let shops: [KeeperRules.ShopName]
        let merchants: [String]
        let templates: [RecurringTemplate]

        init(context: ModelContext, now: Date, lang: String) {
            self.context = context
            self.now = now
            self.lang = lang
            self.manager = TransactionManager(context: context)
            self.home = StreetSettings.homeCurrency
            self.shops = KeeperFacts.shopNames(context: context)
            self.merchants = KeeperFacts.merchantNames(context: context)
            self.templates = (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        }

        /// 路由的名字闸：店名（中英 + 规范名）+ 账本里的商户。
        var routingNames: [String] {
            shops.flatMap { [$0.canonical, $0.zh, $0.en] } + merchants
        }

        var runtime: AssistantRouterRules.RuntimeNames {
            AssistantRouterRules.RuntimeNames(categories: shops.flatMap { [$0.canonical, $0.zh] },
                                              accounts: [],
                                              templates: templates.flatMap { [$0.merchant] + ($0.note.map { [$0] } ?? []) })
        }

        var dayKey: String { StreetClock.dayKey(now) }

        func display(_ canonical: String) -> String { ShopNaming.displayName(canonical: canonical, lang: lang) }
    }

    // MARK: - 0½. 问钱庄（R2）

    /// 问句点到欠条 / 报销 / 金库 / 进账 ⇒ 按 E3 的钱庄读口答（`KeeperBankRules` 认、`KeeperBankAnswers` 算）。不是 ⇒ nil，照原来的路走。
    /// ⚠️ 排在「接上一句」之前：挂着「还给谁的？」时问一句「我欠谁」是先要看名单，⛔ 别被当成名字吃掉（那一问接着挂着，
    ///    下一句报名字照样接得住）；这一层只认问句，草稿卡挂着时的「改成 35」「算了」「这个贴税」都不是问句，照旧往下走。
    /// 库里的名字（欠条上的人、金库目标）只在句子过了前两道闸、又带钱庄的词时才读，一句话最多读一次。
    private func bankReply(_ text: String, _ w: World) -> KeeperOutcome? {
        var cached: KeeperBankLexicon?
        let lexicon = { () -> KeeperBankLexicon in
            if let cached { return cached }
            let made = KeeperBankAnswers.lexicon(context: w.context)
            cached = made
            return made
        }
        let followed = lastBank.flatMap { KeeperBankRules.followUp(text, last: $0, lexicon: lexicon) }
        let ask = followed ?? KeeperBankRules.parse(text, lexicon: lexicon)
        guard let ask else {
            lastBank = nil
            return nil
        }
        // 第五批 W16（RULINGS H5-110 ⑩）：没联网时，钱庄规则认得、却不是问数 / 人 / 时间的那一句（「钱庄能删掉吗？」「欠条能写备注吗？」，
        // 以及把词当成人名的「AA的欠条算章吗？」「Does the total include money I lent out?」）⇒ 回「这句要联网才答得了」，⛔ 不摆一串数。
        // 接上一句的（「阿明呢」「上个月呢」）不管；联网时这一步不看（闸照整句比对，`KeeperHandoff.isBankAsk`）。
        if !cloud, followed == nil, KeeperOfflineRules.isBankHelpQuestion(text) {
            lastBank = nil
            return escalate(.outOfScope, .say(KeeperCopy.outOfScope(w.lang)))
        }
        lastBank = ask
        lastAnswer = nil   // 「上个月呢」「只看星巴克」从此接的是这个钱庄答案，⛔ 不再接更早那一问
        return KeeperBankAnswers.reply(ask, KeeperBankAnswers.Env(context: w.context, now: w.now, lang: w.lang, home: w.home))
    }

    // MARK: - 1. 接上一句

    private func hold(_ state: Pending, _ now: Date) { pending = (state, now) }

    private func livePending(_ now: Date) -> Pending? {
        guard let pending, now.timeIntervalSince(pending.at) <= AssistantThread.ttl else { return nil }
        return pending.state
    }

    private func followUpReply(_ text: String, _ w: World) async throws -> KeeperOutcome? {
        // ① 本引擎自己的追问。
        if let state = livePending(w.now) {
            // 第四轮 W1b（清单 A1：问「还给谁的？」时答「算了」改前记成还给一个叫「算了」的人）：整句就是不要了 ⇒ 这一问作废，⛔ 不当成回答。
            if KeeperRules.isCancel(text) {
                pending = nil
                return .say(KeeperCopy.askDropped(w.lang))
            }
            switch state {
            case .chooseVerb(let original):
                if KeeperRules.hit(#"^\s*(?:记一笔|记|记账|log it|log)\s*$"#, text) { pending = nil; return try await logReply(original, w) }
                if KeeperRules.hit(#"^\s*(?:问一下|问|查|look it up|ask)\s*$"#, text) { pending = nil; return try await queryReply(original, w) }
                if KeeperRules.hit(#"^\s*(?:改一张|改|fix one|fix|edit)\s*$"#, text) { pending = nil; return try await editReply(original, w) }
            case .aaPeople(var draft, let utterance):
                if let n = KeeperRules.peopleCount(text) ?? KeeperRules.smallNumber(text.replacingOccurrences(of: "个", with: "")),
                   (2...20).contains(n), let amount = draft.amount {
                    pending = nil
                    draft.aa = AASplitDraft.even(total: amount, people: n, currency: draft.currencyCode)
                    return draftOutcome(draft, utterance: utterance, w)
                }
            case .counterparty(let entry, let amount, let currency, let date, let utterance):
                if let name = KeeperRules.cleanName(text), name.count <= 12, KeeperRules.amounts(text).isEmpty {
                    pending = nil
                    // 问之前明说了币种 ⇒ 用它；没说 ⇒ 跟答的这个人在这一侧的欠条走（同点了名的句子）。
                    let side = KeeperFacts.openIOUs(entry == .repaid ? .iOwe : .owedToMe, context: w.context)
                    return bankDraft(entry: entry, who: name, amount: amount,
                                     currency: currency ?? loanCurrencyFollowingIOUs(of: name, in: side, w), date: date, utterance: utterance, w)
                }
            case .limitShop(let amount):
                if let shop = KeeperRules.mentionedShop(text, shops: w.shops) {
                    pending = nil
                    lastShop = shop
                    return limitProposal(shop: shop, amount: amount, utterance: text, w)
                }
            case .amount(var draft, let utterance):
                // W1b（清单 A1：问「多少钱？」时说「打车 15」改前把上一笔咖啡记成 15）：只有整句就是一个金额才算回答；带了别的东西的是新的一笔，
                // 这一问作废、照新的一句往下走。
                if !KeeperRules.isBareAmount(text) {
                    pending = nil
                } else if let a = KeeperRules.singleAmount(text), a > 0 {
                    pending = nil
                    draft.amount = a
                    // RULINGS H4-95：答的是「200 元」⇒ 人民币（问之前那张还没有金额，币种是主币种兜底的）。
                    if draft.currencyCode.uppercased() == w.home.uppercased(), let yuan = yuanCurrency(text, w) {
                        draft.currencyCode = yuan
                    }
                    if draft.stickers.contains(.aa), draft.aa == nil {
                        hold(.aaPeople(draft: draft, utterance: utterance), w.now)
                        let q = KeeperCopy.howManyPeople(w.lang)
                        return .followUp(question: q.question, chips: q.chips)
                    }
                    return draftOutcome(draft, utterance: utterance, w)
                }
            case .pickAmount(let draft, let utterance):
                // W16 · ②：只有整句就是一个金额（点的贴纸「£15.00」、或自己打「15」）才算回答；别的话是新的一句，这一问作废。
                pending = nil
                if KeeperRules.isBareAmount(text), let a = KeeperRules.singleAmount(text), a > 0 {
                    return try await pickedAmountReply(a, draft: draft, utterance: utterance, w)
                }
            case .yenOrYuan(let utterance):
                // W16 · ③：答的是日元 / 人民币（贴纸「¥ 日元」「¥ 人民币」或自己打）⇒ 把 ¥ 换成那一种再记；别的话是新的一句，这一问作废。
                pending = nil
                if let code = KeeperOfflineRules.yenAnswer(text) {
                    return try await logReply(KeeperOfflineRules.yenRewritten(utterance, code: code), w)
                }
            case .loanYenOrYuan(let utterance):
                // 借还那一支的 ③：答的是日元 / 人民币 ⇒ 把 ¥ 换成那一种（这时就是明说了币种）、重新走借还那一段；别的话是新的一句，这一问作废。
                pending = nil
                if let code = KeeperOfflineRules.yenAnswer(text) {
                    let rewritten = KeeperOfflineRules.yenRewritten(utterance, code: code)
                    if let amount = KeeperRules.singleAmount(rewritten), amount > 0, let reply = loanReply(rewritten, amount: amount, w) {
                        return reply
                    }
                }
            }
        }

        // ② 草稿卡挂着：1.0 的多轮判据读「改成 35」「是昨天的」「算了」。
        if let held = heldDraft, case .card(.logDraft(let lsd))? = thread.pending, !thread.isExpired(w.now) {
            // 给这张草稿贴贴纸（「这个贴税」）。
            if let sticker = KeeperRules.stickerCommand(text) {
                var draft = held.draft
                draft.stickers.insert(sticker)
                if sticker == .claim { draft.entry = .spend }
                return draftOutcome(draft, utterance: held.utterance, w)
            }
            let read = thread.follow(text, now: w.now, categories: w.manager.getAllCategoryNames())
            switch read {
            case .draftPatch(var patch):
                // W1a：联网时一句带自己金额和商户 / 店、又没改口的话是新的一笔（「Tesco 12.40」挂着时说「Coffee 3.5」），⛔ 不给挂着的那张打补丁 ——
                // 照新的一句往下走（新草稿卡摆出来时，会话编排把旧的那张收起来）。
                // 第四轮 W1b（W1a-NOTES §9 · 对方第 51 句）：没联网也这样 —— 改前 1.0 把它读成把 Tesco 那张改成 £3.50、挪进咖啡铺。
                if KeeperHandoff.isFreshReceipt(text, patch: patch) { break }
                if patch.merchantNeedsModel, patch.merchant == nil { patch.merchant = KeeperRules.merchantFallback(text) }
                let patched = patch.applied(to: lsd)
                var draft = held.draft
                if let m = patched.merchant { draft.merchant = m }
                if let a = patched.amount { draft.amount = a; if let aa = draft.aa { draft.aa = .even(total: a, people: aa.people, currency: draft.currencyCode, names: aa.names) } }
                // W1b：日子只在这一句改了日子时才动（草稿上可能是规则读出来的「8 号」，1.0 那份草稿里是今天 —— 改金额不该把它打回今天）。
                if patch.day != nil { draft.date = sentenceDate(patched.day, said: text, w) }
                if let c = patched.category, let shop = ShopNaming.resolve(c, context: w.context) {
                    draft.shopID = KeeperFacts.shopID(for: shop)
                    draft.shopName = shop.name
                }
                thread.hold(.card(.logDraft(patched)), at: w.now)
                return draftOutcome(draft, utterance: held.utterance, w, holdThread: false)
            case .draftNames(let names) where !names.isEmpty:
                var draft = held.draft
                if let amount = draft.amount {
                    let people = draft.aa?.people ?? names.count
                    draft.aa = .even(total: amount, people: people, currency: draft.currencyCode, names: names)
                }
                return draftOutcome(draft, utterance: held.utterance, w)
            case .dismiss:
                thread.clear()
                heldDraft = nil
                return .say(KeeperCopy.draftDropped(w.lang))
            case .undo:
                return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.history, w.lang)))
            default:
                break
            }
        }

        // ②' 草稿卡已经付掉了（FX-A · R1-13）：同一套多轮判据读这一句，但落到「改那张已经记上的小票」——
        //    「改成 35」→ 改金额、「是昨天的」→ 改日子、「换到吃饭」→ 换店，都是确认小票（按「好」才写），⛔ 不再摆一张新草稿卡；
        //    「算了」照实说已经记上了；「撤销刚才那个」交给下面的撤销提案。读不成这几种的照常往下走。
        //    第四轮 W1b（清单 A3）：付掉之后又用别的方式记了一张（进店页、工具那条路…）⇒「刚才那笔」是新的那张，这张草稿的补丁作废。
        if heldDraft == nil, let paid = paidDraft, recentReceiptID != paid {
            thread.clear()
            paidDraft = nil
        }
        if heldDraft == nil, let paid = paidDraft, case .card(.logDraft(let lsd))? = thread.pending, !thread.isExpired(w.now) {
            let read = thread.follow(text, now: w.now, categories: w.manager.getAllCategoryNames())
            switch read {
            case .draftPatch(let patch):
                thread.clear()
                paidDraft = nil
                if let reply = paidPatchReply(patch, lsd: lsd, receiptID: paid, text: text, w) { return reply }
            case .dismiss:
                thread.clear()
                paidDraft = nil
                return .say(KeeperCopy.alreadyLogged(w.lang))
            case .undo:
                thread.clear()
                paidDraft = nil
            default:
                break
            }
        }
        return nil
    }

    /// 付掉的那张草稿上打一个补丁 → 改那张小票的确认小票（只认一格：金额 / 日子 / 店；几格一起改或改商户 ⇒ nil，照常往下走）。
    /// 金额走 1.0 的单笔改（`.justLogged(那一张)`：它还得是账本里最后记下的那一张，中间又记过别的就照实拒）；日子 / 店走 F5 的改账提案。
    private func paidPatchReply(_ patch: AssistantDraftPatch, lsd: LedgerSentenceDraft, receiptID: UUID, text: String,
                                _ w: World) -> KeeperOutcome? {
        guard patch.touched.count == 1 else { return nil }
        let patched = patch.applied(to: lsd)
        lastReceiptID = receiptID
        if patch.amountToken != nil {
            guard let amount = patched.amount, amount > 0 else { return nil }
            let request = EntryEditRequest(action: .setAmount, ref: .justLogged(receiptID), newAmount: amount)
            switch w.manager.singleEntryPlan(request, utterance: text, now: w.now, calendar: StreetClock.calendar,
                                             startDay: StreetSettings.billingDay) {
            case .ready(let plan): return singleProposal(plan, utterance: text, w)
            case .refusedRef(let rejection): return .say(EntryRefusalCopy.entryRef(rejection, lang: w.lang))
            case .refused(let refusal, _): return .say(EntryRefusalCopy.entryEdit(refusal, lang: w.lang))
            }
        }
        if patch.day != nil {
            return patchProposal(ReceiptPatch(date: sentenceDate(patched.day, said: text, w)), utterance: text, w)
        }
        if let category = patched.category, patch.category != nil {
            return patchProposal(ReceiptPatch(shopName: category), utterance: text, w)
        }
        return nil
    }

    // MARK: - 2. v7 的代码侧判据

    private func v7Reply(_ text: String, _ w: World) async throws -> KeeperOutcome? {
        let lang = w.lang
        if KeeperRules.mentionsLanguageSwitch(text) { return escalate(.cutFeature, .say(KeeperCopy.languageSwitch(lang))) }

        // 题 450 A：没联网时「还原备份」「把备份还原一下」「怎么恢复备份」这类说法也回恢复页那一句（`KeeperCopy.elsewhere(.restore)`，文110）。
        // 联网时放手（工具循环自己答）。判据在 `KeeperRules.asksToRestoreBackup`，认词不改 1.0 的 `AssistantRouter`。
        if !cloud, KeeperRules.asksToRestoreBackup(text) { return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.restore, lang))) }

        // 题 D13 · 文137：没联网时英文「Delete the coffee one」同中文「把咖啡那笔删了」进同一个入口（当作改 / 删，由 1.0 的单笔规则答：对上一笔 ⇒ 删那一笔的确认小票，对不上 / 对上很多 ⇒ 一句说清为什么）。
        // 原来 1.0 的路由把这句判成设置类、答「Settings are behind the gear…」，答非所问。联网时放手（整句交工具循环）。判据在 `KeeperRules.deletesNamedEntry`，认词不改 1.0 的 `AssistantRouter`。
        if !cloud, KeeperRules.deletesNamedEntry(text) { return try await editReply(text, w) }

        // F5（规格 §9 第 5 步）：撤销、收摊 —— 规则认，两个大脑都有；摆确认小票，按「好」才写。
        if KeeperRules.undoCommand(text) { return undoProposal(utterance: text, w) }
        if let back = KeeperRules.closeDayCommand(text) {
            // 第四轮 W1b（清单 A1「把 11 月 8 号的摊补收了」改前摆的是「补收摊 · 昨天」）：说了哪一天就收哪一天；说了别的日子又读不出 ⇒
            // 回「要联网」（`outOfScope`），⛔ 不猜成昨天。今天 / 昨天 / 前天 / 没说日子照旧。（联网时带别的日子的收摊在放手的闸就交了工具循环。）
            if let dayKey = closeDayKey(text, now: w.now) { return closeDayProposal(dayKey: dayKey, utterance: text, w) }
            if KeeperHandoff.mentionsOtherDay(text) { return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang))) }
            return closeDayProposal(daysBack: back, saidDay: KeeperRules.closeDayNamesDay(text), utterance: text, w)
        }

        // 电力：撤 / 设 / 问。联网时只认整句就是那一件事的精确句式（W1a · H1-78）：「咖啡预算 100」「power cable 9.99」
        // 「预算内买了双鞋 300」⛔ 别认成设电力（清单 A1），整句交工具循环。
        // 第四轮 W1b（清单 A1「电力句里有店名就当额度，有购买动词就不收」，没联网那一半）：点了店的「预算 / budget」按这家店的额度办
        //（「咖啡预算 100」→ 咖啡铺额度 £100）；电力不是主语的（「power cable 9.99」「预算内买了双鞋 300」「超预算了 50」）电力那三条不认，照常往下走。
        let powerOff = cloud && !KeeperHandoff.isPreciseBudget(text)
        if !cloud, let shop = KeeperRules.powerWordNamesShop(text, shops: w.shops) {
            return budgetAsLimit(shop: shop, text: text, w)
        }
        let powerRules = cloud || !KeeperRules.powerIsNotTheSubject(text)
        if powerRules, KeeperRules.powerRemoval(text) {
            if powerOff { return cloudRuleOff(lang) }
            let current = KeeperFacts.power(now: w.now, context: w.context, currency: w.home)
            guard current != nil else { return .say(KeeperCopy.noPower(lang)) }
            return removePowerProposal(current: current, utterance: text, w)
        }
        if powerRules, let amount = KeeperRules.powerSet(text) {
            if powerOff { return cloudRuleOff(lang) }
            return powerProposal(amount: amount, utterance: text, w)
        }
        if powerRules, KeeperRules.powerQuery(text) {
            if powerOff { return cloudRuleOff(lang) }
            return powerAnswer(w)
        }

        // 按店额度：撤 / 设。
        if KeeperRules.limitRemoval(text) {
            guard let shop = KeeperRules.mentionedShop(text, shops: w.shops) ?? lastShop else {
                hold(.limitShop(amount: nil), w.now)
                let q = KeeperCopy.whichShop(w.shops.prefix(5).map { w.display($0.canonical) }, lang)
                return askBack(.followUp(question: q.question, chips: q.chips))
            }
            lastShop = shop
            return limitProposal(shop: shop, amount: nil, utterance: text, w)
        }
        if let amount = KeeperRules.limitSet(text) {
            guard let shop = KeeperRules.mentionedShop(text, shops: w.shops) ?? lastShop else {
                hold(.limitShop(amount: amount), w.now)
                let q = KeeperCopy.whichShop(w.shops.prefix(5).map { w.display($0.canonical) }, lang)
                return askBack(.followUp(question: q.question, chips: q.chips))
            }
            lastShop = shop
            return limitProposal(shop: shop, amount: amount, utterance: text, w)
        }

        // 「电费 68」= 答「先问我」账单（那张账单今天到日子了才算）。
        if let amount = KeeperRules.singleAmount(text), amount > 0, !KeeperRules.isQuestion(text),
           let bill = dueBill(mentionedIn: text, w) {
            return dueBillProposal(bill, amount: amount, utterance: text, w)
        }

        let amount = KeeperRules.singleAmount(text)

        // 第五批 W16（RULINGS H5-110 ⑤）：「200 from Mum」这类「from + 人」多半是进账 —— 没联网时 ⛔ 不给规则加「from + 人 = 进账」的认法，
        // 回「这句要联网才答得了」、不写库（改前记成一笔 £200 的开销）。人 = 家里人 / 身边人的叫法，或钱庄欠条上的人（只在句子带 from 时才读库）。
        if !cloud, let amount, amount > 0, !KeeperRules.isQuestion(text),
           KeeperOfflineRules.saysMoneyFromAPerson(text, people: { self.bankPeople(w) }) {
            return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang)))
        }

        // 进账：「工资 3200」「妈妈转了 200」。联网时不接（W1a · H1-78：「给妈妈转了 200」「发红包 200」「用工资卡付了 200」
        // 都被这条认成进账，清单 A1）—— 整句交工具循环。
        if let source = KeeperRules.incomeSource(text), let amount, amount > 0, !KeeperRules.isQuestion(text),
           KeeperRules.borrowedFrom(text) == nil, !KeeperRules.stickers(in: text).contains(.refund) {
            if cloud { return cloudRuleOff(lang) }
            return incomeDraft(source: source, amount: amount, text: text, w)
        }
        // 第四轮 W1b（清单 A1「进账要有给我 / 到账的形式」）：带着进账的词、钱却是往外走的（`KeeperRules.moneyGoesOut`：「给妈妈转了 200」「发红包 200」
        // 「给阿姨发工资 3000」「信用卡利息 23.5」「用工资卡付了 200」「payday drinks 45」）不再记成进账 —— 直接交「记」那一支记一笔开销
        //（1.0 的路由会把其中几句判成域外，「给阿姨发工资 3000」改后若交路由就落「要联网」）。联网时不接（同进账）。
        if KeeperRules.incomeWordSource(text) != nil, KeeperRules.moneyGoesOut(text), let amount, amount > 0, !KeeperRules.isQuestion(text) {
            if cloud { return cloudRuleOff(lang) }
            return try await logReply(text, w)
        }
        // W1b（清单 B5）：「还房贷 5000」「还信用卡 2000」还的是贷款 / 卡、不是还人钱 —— 没联网时当一笔开销记（店你选），
        // ⛔ 不挡在「要联网」后面（改前 `namedRepay` 放手；1.0 的路由又会把「还信用卡」「还车贷」判成域外）。联网时放手的闸照方向词「还」交工具循环。
        // 第五批 W16（RULINGS H5-110 ①）：还的是信用卡 / 花呗 / 白条 / 借呗 ⇒ 没联网回「这句要联网才答得了」、不写库
        //（刷卡时已经一笔一笔记过的话，还卡这一笔再记一次就重复了；联网时 Claude 能问清楚）。房贷车贷照旧记成开销（下一条）。
        if !cloud, KeeperOfflineRules.repaysACard(text), !KeeperRules.isQuestion(text) {
            return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang)))
        }
        if !cloud, KeeperRules.repaysADebtObject(text), let amount, amount > 0, !KeeperRules.isQuestion(text) {
            return try await logReply(text, w)
        }

        // 借还：借入 / 别人还我 / 我还别人（借出交给 1.0 的「记」那一支：它认得「借给小李 200」）。
        // 联网时三条都不接（W1a：「小李跟我借了 200」被读成我借入、对方是「我」，清单 A1）。具体在 `loanReply`。
        if let amount, amount > 0, !KeeperRules.isQuestion(text), let reply = loanReply(text, amount: amount, w) {
            return reply
        }

        // 给已有的那张贴贴纸（「这个贴税」）；草稿卡挂着时在上面那一步就接走了。
        // 联网时不接（W1a：「这个月线上花了多少」的「这个」被当成指一张，清单 A1）—— 草稿卡挂着时那一步照旧接。
        // 第四轮 W1b：问那张小票的贴纸（「Did that refund come through?」改前回「退款在那张小票上改金额。」）规则答不了 ⇒ 没联网回「要联网」。
        if !cloud, KeeperRules.asksAboutSticker(text) { return escalate(.queryRefused, .say(KeeperCopy.outOfScope(lang))) }
        if let sticker = KeeperRules.stickerCommand(text) {
            if cloud { return cloudRuleOff(lang) }
            return stickerProposal(sticker, utterance: text, w)
        }

        // 「洗衣机保两年」（没金额）：给账本里那件东西的小票贴「保」；找不到就当一笔新的、问多少钱。
        if let years = KeeperRules.warrantyYears(text), KeeperRules.amounts(text).isEmpty {
            return warrantyReply(years: years, text: text, w)
        }

        // 规则：「以后星巴克都记到咖啡」。
        if let rule = KeeperRules.ruleCommand(text, shops: w.shops) {
            return ruleProposal(merchant: rule.merchant, shop: rule.shop, utterance: text)
        }

        // F5（规格 §9 第 5 步）：刚才那张改备注 / 改日子 / 换店 —— 写入走带校验的 `ReceiptWriter.editNote / editTime / editShop`。
        if let note = KeeperRules.noteEdit(text) {
            return patchProposal(ReceiptPatch(note: note), utterance: text, w)
        }
        if let day = KeeperRules.dateEdit(text) {
            return patchProposal(ReceiptPatch(date: sentenceDate(day, said: text, w)), utterance: text, w)
        }
        if let shop = KeeperRules.shopEdit(text, shops: w.shops) {
            return patchProposal(ReceiptPatch(shopName: shop), utterance: text, w)
        }

        // 问账的追问：「上个月呢」「只看星巴克」「这家店定个额度」。
        if let last = lastAnswer {
            if KeeperRules.isPeriodOnlyFollowUp(text), let period = LedgerQueryRules.periodPrior(text) {
                var q = last.query
                q.period = period
                return answer(for: q, shop: last.shop, w)
            }
            if let name = KeeperRules.onlyMerchantFollowUp(text) {
                var q = last.query
                q.merchant = name
                return answer(for: q, shop: last.shop, w)
            }
            if KeeperRules.refersToThisShop(text), KeeperRules.mentionsLimit(text), amount == nil, let shop = last.shop {
                hold(.limitShop(amount: nil), w.now)
                lastShop = shop
                return .followUp(question: L("\(KeeperCopy.shopLabel(w.display(shop), lang))每月定多少？", "How much a month for \(w.display(shop))?", lang),
                                 chips: [100.0, 150, 200].map { KeeperCopy.chipChangeLimit($0, code: w.home, lang) })
            }
        }

        // W1b · WIN-028 B2：改口给一个新数、手里却没有要改的那一张（挂着的草稿 / 刚付掉的草稿在 `followUpReply` 就接走了；没指着一张；电力 / 额度前面认过了）——
        // 1.0 的路由把「Change Netflix to £17.99」「把咖啡改成 4.5」「Netflix 改成 17.99」读成「记一笔」，改前新出一张开销（edit 没有目标时不该当成记一笔）。
        // ⇒ 不记：联网升级（闸本来就放手）、没联网回「要联网」（改固定账单、找是哪一张，规则办不了）。
        if KeeperHandoff.correctsAnAmountWithoutPointing(text) { return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang))) }

        // 第四轮 W1b：问句、而问账答不了它（`queryRefusal`：「这个月报税的小票有哪些」「这个月线上花了多少」…）⇒ 没联网直接回「要联网」——
        // 1.0 的路由会把其中几句判成「说不清」，改前先问「记一笔，还是问一下？」，点了「问一下」才落到同一句。
        if !cloud, KeeperRules.asksSomething(text), let refusal = queryRefusal(text) {
            return escalate(.queryRefused, .say(KeeperCopy.queryRefusal(refusal, lang)))
        }
        return nil
    }

    // MARK: - 第四轮 W1b 的几个小判断

    /// 「刚才那张改到 / 是 X 那天」「上周三星巴克 32」：1.0 读出来的日子 → 日期；中文「上周 + 星期几」按日历周改正（`KeeperRules.calendarLastWeek`）。
    private func sentenceDate(_ day: LedgerSentenceDay, said text: String, _ w: World) -> Date {
        LedgerSentenceRules.date(for: KeeperRules.calendarLastWeek(day, said: text, now: w.now), today: w.now, calendar: StreetClock.calendar)
    }

    /// 那一天、时分照 `now`（规则读出来的「8 号」记成 8 号的这个钟点，同 `patchProposal`「只换那一天」）。
    private func onDay(_ day: Date, timeOf now: Date) -> Date {
        let cal = StreetClock.calendar
        let t = cal.dateComponents([.hour, .minute, .second], from: now)
        return cal.date(bySettingHour: t.hour ?? 12, minute: t.minute ?? 0, second: t.second ?? 0, of: day) ?? day
    }

    /// 收摊那句话点名的那一天（`nil` = 没点名、或是今天 / 昨天 / 前天 —— 这几种照原来的规矩办）：「11 月 8 号」「8 号」「上周五」「3 天前」。
    private func closeDayKey(_ text: String, now: Date) -> String? {
        if let named = KeeperRules.namedDay(text, now: now, rollBack: false) { return named.dayKey }
        let prior = LedgerSentenceRules.dayPrior(text)
        guard prior.said else { return nil }
        switch prior.day {
        case .today, .daysAgo(1), .daysAgo(2): return nil
        default:
            let day = KeeperRules.calendarLastWeek(prior.day, said: text, now: now)
            return StreetClock.dayKey(LedgerSentenceRules.date(for: day, today: now, calendar: StreetClock.calendar))
        }
    }

    /// 「got 20 back from Amazon」：from 后面是账上的商户、又不是钱庄里欠我钱的人 ⇒ 是退款，⛔ 不是「Amazon 还了我钱」（清单 A1）。
    /// 只管英文 got … back from 这一种形状（中文「小李还了我 200」照旧是还钱）。
    private func gotBackIsARefund(_ text: String, who: String, _ w: World) -> Bool {
        guard !who.isEmpty, KeeperRules.hit(KeeperRules.gotBackFromPattern, text) else { return false }
        let key = ShopNaming.foldKey(who)
        guard w.merchants.contains(where: { ShopNaming.foldKey($0) == key }) else { return false }
        // 钱庄里跟他有挂着的欠条（哪个方向都算）⇒ 是人，照还钱办。
        let people = KeeperFacts.openIOUs(.owedToMe, context: w.context) + KeeperFacts.openIOUs(.iOwe, context: w.context)
        return !people.contains { matches($0.display, who) }
    }

    /// 钱庄欠条上的人（两个方向；W16 · ⑤ 认「from + 人」用）。
    private func bankPeople(_ w: World) -> [String] {
        (KeeperFacts.openIOUs(.owedToMe, context: w.context) + KeeperFacts.openIOUs(.iOwe, context: w.context)).map(\.display)
    }

    /// 第五批 W16（RULINGS H5-110 ②）：没联网时一句里两笔，点了贴纸（或自己说了一个数）之后 —— 接回原句、记那一笔。
    /// · 原句切得出「一笔一截」、点的数恰好落在其中一截（「午饭 15，咖啡 3.5」点 £15 ⇒「午饭 15」）：那一截照记一笔的路走（店名、店、币种都从那一截读），
    ///   草稿那句话后面接「另一笔再说一次，我再记。」（一次只出一张草稿，⛔ 不替他记另一笔）；
    /// · 切不出（「奶茶 15 一杯」这种一样东西几个数、或说的数不在句子里）：原句那张草稿（商户 / 店 / 日子照原句读的）填上这个数。
    private func pickedAmountReply(_ amount: Double, draft: ReceiptDraft, utterance: String, _ w: World) async throws -> KeeperOutcome {
        if let piece = KeeperOfflineRules.segment(for: amount, in: utterance), piece != utterance {
            let outcome = try await logReply(piece, w)
            if case .draft(let d, let line) = outcome {
                return .draft(d, keeperLine: line + (w.lang.hasPrefix("zh") ? "" : " ") + KeeperCopy.sayTheOtherAgain(w.lang))
            }
            return outcome
        }
        var filled = draft
        filled.amount = amount
        return draftOutcome(filled, utterance: utterance, w)
    }

    /// 点了店的「预算 / budget」（W1b）：设 / 撤 / 问这家店的额度。
    private func budgetAsLimit(shop: String, text: String, _ w: World) -> KeeperOutcome {
        lastShop = shop
        if KeeperRules.hit(#"不要|取消|关掉|撤掉|去掉|停掉|不用|不设|删掉|删了|撤了|\b(?:remove|cancel|drop|clear|delete|no more|turn off)\b"#, text) {
            return limitProposal(shop: shop, amount: nil, utterance: text, w)
        }
        if let amount = KeeperRules.singleAmount(text), amount > 0, !KeeperRules.isQuestion(text),
           !KeeperRules.hit(#"(?:剩|还有)|\b(?:left|remaining)\b"#, text) {
            return limitProposal(shop: shop, amount: amount, utterance: text, w)
        }
        // 问（「咖啡预算还剩多少」「coffee budget left?」）：答这家店本期花了多少，定了额度的那句里带着「额度还剩」。
        return answer(for: LedgerQuery(category: shop), shop: shop, w)
    }

    /// 1.0 的路由落了域外 / 说不清时，v7 再认两种：
    /// · 「星巴克这个月」「咖啡上个月」：点了店 / 商户 + 时段、没有金额 ⇒ 问账；
    /// · 「Nando's 96 split four ways」：带钱的 AA ⇒ 记一笔。
    /// ⚠️ 排在路由**之后**：路由认出了动词（「把上个月所有 Tesco 改成吃饭」是改）就听路由的，⛔ 别被「商户 + 时段」抢成问账。
    private func v7Fallback(_ text: String, _ w: World) async throws -> KeeperOutcome? {
        let amount = KeeperRules.singleAmount(text)
        if amount == nil, KeeperRules.mentionsPeriod(text),
           KeeperRules.mentionedShop(text, shops: w.shops) != nil
            || LedgerQueryRules.knownMerchantPrior(text, merchants: w.merchants) != nil {
            return try await queryReply(text, w)
        }
        if amount != nil, KeeperRules.mentionsAA(text), !KeeperRules.isQuestion(text) {
            return try await logReply(text, w)
        }
        return nil
    }

    // MARK: - 3a. 记

    private func logReply(_ text: String, _ w: World) async throws -> KeeperOutcome {
        let lang = w.lang
        // 1.1 · RULINGS 203（2026-12-16 补）：没联网时「别人替你付」的句子（「小王给我垫了 24」「Tom paid £20 for me」）不出草稿 —— 1.0 的「垫」= 报销，会记成别人欠我、方向反了；
        // 走「读不出就说要联网」那条现成的（`outOfScope`）。联网时一个字不动（交给工具循环）。
        if !cloud, SiriSentenceJudge.isPaidForYou(text) { return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang))) }
        let aaSaid = KeeperRules.mentionsAA(text)
        var parseText = aaSaid ? KeeperRules.strippingPeopleCount(text) : text
        // 第四轮 W1b（没联网那条路；联网时这句交给模型那一跳的原话一个字不动）：1.0 读不准的几种，交给它之前先在 v7 这一层处理掉
        //（清单 A1 日期那几行、B5，对方第 43 / 44 句）——
        // ① 点名的那一天（「8号在 Tesco 花了 32」「Tesco 12.40 on the 8th」「11 月 8 号星巴克 32」「8日 Tesco 32」）：读出日子、剪掉再交，
        //   草稿记在那一天（改前问「哪一天的？」或干脆记成今天）；晚于今天的不猜，照旧交 1.0（落下面的 unsupportedDate）。
        var namedDay: Date?
        if !cloud {
            if let named = KeeperRules.namedDay(parseText, now: w.now, rollBack: false), let day = StreetClock.date(fromDayKey: named.dayKey) {
                namedDay = day
                parseText = named.remainder
            } else if KeeperRules.namedDay(parseText, now: w.now, rollBack: true) != nil {
                // 点名的那一天晚于今天（24 号说「28日 Tesco 32」「the 28th」）：上个月的还是还没到的，不猜 ⇒ 回「要联网」——
                // 1.0 对「28日」「the 28th」不报 unsupportedDate，交给它会静静记成今天。
                return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang)))
            }
            // ①' W1b · WIN-028 B3：相对说法的日子（「the day after」「第二天」「隔天」「次日」…）没有可以对的那一天，规则读不出 ——
            //    改前记成今天（「Lunch £15 the day after」商户「Lunch the day after」）⇒ 回「要联网」（同读不出的日子那一条）。
            if namedDay == nil, KeeperHandoff.mentionsRelativeDay(parseText) {
                return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang)))
            }
            // ② 「买了下周的火车票 45」「订了明天的电影票 30」：未来的词是在修饰那样东西、动词说了是今天买的 ⇒ 剪掉再交（改前「还没发生的先不记」）。
            //   ⚠️ 只在句子里有买 / 付 / 订这类动词时剪：「明天的电影票 30」「下个月的房租 800」没说买没买，照旧「还没发生的先不记」（W1b-NOTES 第 9 节问用户）。
            if LedgerSentenceRules.refusal(for: parseText) == .futureDate, KeeperRules.hit(KeeperRules.purchaseVerbs, parseText),
               let stripped = KeeperRules.futureModifierStripped(parseText), LedgerSentenceRules.refusal(for: stripped) != .futureDate {
                parseText = stripped
            }
            // ③ 「Sat dinner 45」「two days ago lunch 12」换成 1.0 读得出的写法；④ 句首「还 + 动词」的「还」是「又」（「还买了水 3 块」）；
            // ⑤ 「预算内买了双鞋 300」里的「预算内 / 超预算」是闲话（1.0 见了预算会把金额收起来）。
            parseText = KeeperRules.budgetRemarkStripped(KeeperRules.strippingAgainPrefix(KeeperRules.spelledOutDaysNormalized(parseText)))
        }
        // 1.1 · 「替 / 帮 X 垫付了 120」：没联网时读出了替谁垫 ⇒ 交给 1.0 之前把「垫付」当「垫」看（`SiriSentenceJudge.readingText`，Siri 同一个函数；联网时不动）。
        let lsdRead = try await modelIfReady().sentence(cloud ? parseText : SiriSentenceJudge.readingText(parseText), manager: w.manager, homeCurrency: w.home)
        // 1.1 · 「帮 / 替 X 垫（付）」（RULINGS 第 202–204 条）：没联网时读出了 X ⇒ 档位改成借出、商户 = X，下面走现成的借出草稿（`lsd.kind == .loan` 那一支）——
        // 和 Siri 那条路同一个函数（`SiriSentenceJudge`）、同一个规矩；公司 / 老板 / 报销这类词一律不读，照旧报销。联网时不动（联网记账靠工具循环，借出联网时本来就不接）。
        let lsd = cloud ? lsdRead : SiriSentenceJudge.readingFrontedFor(lsdRead, utterance: text)
        // ⑥ 钱往外走（`KeeperRules.moneyGoesOut`）：没联网时 ⛔ 不记成进账；1.0 因为分不清方向收起来的金额，照句子里那一个数补上。
        // 第四轮 W13 跟进④：联网时这条补金额的路只有抽取明说 purchase / split_even、句里恰好一个像钱的数才开
        //（`KeeperCloudDraftRules.shapeOpensAmountFill`；没有 shape / 别的类照旧关着 ⇒ 升级）。
        let outgoing = cloud
            ? KeeperCloudDraftRules.shapeOpensAmountFill(model.extractShape(text), parseText: parseText)
            : KeeperRules.moneyGoesOut(text)

        // W1a：下面几处反问 / 「还没发生」联网时带上升级原因 `askBack`（整句交工具循环，清单 A1：「哪一天？」原话没留住、
        // 「这张小票是哪个数？」另一笔丢掉、「多少钱？」时说「打车 15」把上一笔记成 15）；没联网照旧摆出来。
        switch LedgerSentenceRules.refusal(for: parseText) {
        case .futureDate?:
            return askBack(.say(KeeperCopy.futureDate(lang)))
        case .recurringEntry?:
            return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.bills, lang)))
        case .unsupportedDate?:
            // W1b：没联网时 v7 这一层也读不出的日子（晚于今天的「28 号」、「11/8」、节日…）回「要联网」（`outOfScope`）——
            // 改前问「哪一天的？」+ 今天 / 昨天，原话没留住，答了也接不回那一笔（清单 A1）。联网照 W1a。
            let q = KeeperCopy.whichDay(lang)
            if cloud { return askBack(.followUp(question: q.question, chips: q.chips)) }
            return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang)))
        case .income?:
            if !outgoing, let amount = lsd.amount ?? KeeperRules.singleAmount(parseText) {
                if cloud { return cloudRuleOff(lang) }          // 进账联网时不接（同 v7Reply）
                return incomeDraft(source: KeeperRules.incomeSource(text) ?? .otherIncome, amount: amount, text: text, w)
            }
        default:
            break
        }
        if LedgerSentenceRules.unsupported(lsd) == .multipleAmounts {
            // RULINGS H4-95：「咖啡 3 元 5」1.0 读成两个数 —— 贴纸只能印主币种（印「¥」点下去又是一个分不清的裸 ¥），点了就记成主币种的一笔 ⇒
            // 没联网回「要联网」（`outOfScope`），⛔ 不摆印着主币种的贴纸。「块」照旧问。联网照 W1a（升级）。
            if !cloud, yuanCurrency(parseText, w) != nil { return escalate(.outOfScope, .say(KeeperCopy.outOfScope(lang))) }
            // W1b · WIN-034：贴纸不印小数便士（「Fuel 152.9p every litre」改前印一颗 £152.90）—— 见 `KeeperRules.stickerAmounts`。
            let q = KeeperCopy.multipleAmounts(KeeperRules.stickerAmounts(parseText), code: lsd.currency, lang)
            // 第五批 W16（RULINGS H5-110 ②）：没联网时记下原句 —— 点了贴纸接回原句、记那一笔（店名带上），另一笔请用户再说一次（`pickedAmountReply`）。
            if !cloud { hold(.pickAmount(draft: makeDraft(lsd, text: text, merchantText: parseText, w, day: namedDay), utterance: text), w.now) }
            return askBack(.followUp(question: q.question, chips: q.chips))
        }
        if lsd.kind == .savingsDeposit {
            return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.vault, lang)))
        }
        // W1b · WIN-028 三：往金库存 / 从金库取（「往旅行基金存 200」「从金库取 100 出来」「Take £200 out of my holiday fund」）1.0 没认成存钱的 ——
        // 没联网时规则只能把它记成一笔商户叫「旅行基金」「金库」的开销（办错）⇒ ⛔ 不写库。
        // 第五批 W16（RULINGS H5-110 ⑦）：改前回「这句要联网才答得了」，现在照 1.0 认出存钱时的落点办 —— 指去金库那一页（`elsewhere(.vault)`，同上面 `savingsDeposit`）。
        // 联网时闸照方向词放手（`KeeperHandoff.movesVaultMoney`），到不了这里。
        if !cloud, KeeperHandoff.movesVaultMoney(text) {
            return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.vault, lang)))
        }
        // W1b：裸 ¥ / ￥ 分不清日元人民币（1.0 把金额收起来了）—— 改前问「多少钱？」，答了「1200」记成 £1,200（清单 A1）；W1b 改成回「要联网」。
        // 第五批 W16（RULINGS H5-110 ③，照稿图 85「1180 是日元还是英镑？」那一问）：没联网时问「日元还是人民币？」+ 两颗贴纸，点了就照那一种出草稿（`yenOrYuan`）。
        if !cloud, lsd.amount == nil, let yen = LedgerSentenceRules.bareYenReading(parseText, home: w.home.uppercased()), yen.ambiguous {
            hold(.yenOrYuan(utterance: text), w.now)
            let q = KeeperCopy.yenOrYuan(amount: KeeperOfflineRules.yenAmountText(parseText), lang)
            // 这一支只在没联网时走到（`!cloud`）：问话和贴纸照摆，不带升级原因（同上面「这一张是多少？」那一问在没联网时的回法）。
            return .followUp(question: q.question, chips: q.chips)
        }

        // 商户兜底读剪过的那一句（没联网：「Sat dinner」「下周的火车票」「还买了水」剪完再切）；贴纸 / AA / 店 / 币种照读原话 ——
        //（⚠️ 原话里的人数「split four ways」在剪过的那句里没了，拿它认贴纸会把 AA 丢掉）。
        var draft = makeDraft(lsd, text: text, merchantText: cloud ? text : parseText, w, day: namedDay)
        if outgoing, draft.amount == nil, let amount = KeeperRules.singleAmount(parseText), amount > 0 { draft.amount = amount }
        if lsd.kind == .loan {
            if cloud { return cloudRuleOff(lang) }              // 借出联网时不接（同 v7Reply 的借还）
            return bankDraft(entry: .lent, who: draft.merchant ?? "", amount: draft.amount ?? 0, currency: draft.currencyCode,
                             date: draft.date, utterance: text, w, lsd: lsd)
        }
        guard draft.amount != nil else {
            hold(.amount(draft: draft, utterance: text), w.now)
            return askBack(.followUp(question: KeeperCopy.howMuch(lang), chips: []))
        }
        if draft.stickers.contains(.aa), draft.aa == nil {
            if let n = KeeperRules.peopleCount(text) ?? lsd.splitNames.map({ $0.count }), n >= 2, let amount = draft.amount {
                draft.aa = AASplitDraft.even(total: amount, people: n, currency: draft.currencyCode, names: lsd.splitNames ?? [])
            } else {
                hold(.aaPeople(draft: draft, utterance: text), w.now)
                let q = KeeperCopy.howManyPeople(lang)
                return askBack(.followUp(question: q.question, chips: q.chips))
            }
        }
        // 第四轮 W13：联网时抽取多答的那一格 `shape` 再拦一道（判据与「没有这一格不拦」的理由在 `KeeperShapeGate`）——前面那几道照旧先拦。
        if cloud, let reason = KeeperShapeGate.reason(model.extractShape(text), evenSplitRead: draft.aa != nil) {
            return escalate(reason, .say(KeeperCopy.outOfScope(lang)))
        }
        thread.hold(.card(.logDraft(lsd)), at: w.now)
        return draftOutcome(draft, utterance: text, w, holdThread: false)
    }

    /// 1.0 草稿 → v7 草稿（店、币种、贴纸、保修、日子）。
    /// W1b：`day` = v7 这一层读出来的那一天（「8 号」，时分照现在）；日子按中文「上周 + 星期几」改正（`sentenceDate`）；「円」贴着数 = 日元；
    /// 「200 元」= 人民币（RULINGS H4-95，`KeeperRules.yuanCurrency`，见 `currencyFor`）。`merchantText` = 商户兜底读的那一句（没联网时是剪过日子等的）。
    private func makeDraft(_ lsd: LedgerSentenceDraft, text: String, merchantText: String? = nil, _ w: World, day: Date? = nil) -> ReceiptDraft {
        // 第四轮 W13 跟进①：联网时商户走 `KeeperCloudDraftRules.merchant`（抽取给的店名不清掉；兜底只收短而像名字的）；没联网照旧。
        let merchant = cloud
            ? KeeperCloudDraftRules.merchant(lsdMerchant: lsd.merchant, extracted: model.cloudExtraction(text)?.log["merchant"],
                                             text: text, shops: w.shops)
            : lsd.merchant ?? KeeperRules.merchantFallback(merchantText ?? text)
        let date = day.map { onDay($0, timeOf: w.now) } ?? sentenceDate(lsd.day, said: text, w)

        // 店：用户点名的店 > 规则 > 模型猜的分类。
        var shop: TransactionCategory?
        // 下一版 · POST-1.0 7.9（题 105）：**猜出来的**几步（规则 / 云端抽取给的分类 / `lsd.category` 回落 / 历史回落）解析出的店是关着的 ⇒ 当没猜到、接着往下找；
        // 全落空 = 没有店（卡上照旧让他挑）。不然草稿会停在关着的店上：卡上那一格是空的（`KeeperChatDraftPay.shop(for:)` 把关着的店当 nil）、
        // 按「记」又被拒（`AssistantPreviewDraftPay.check` 抛 shopClosed）。用户点名的几步（`explicitShop` / `categoryWasUserSelected` / `mentionedShop`）不动。
        // 历史回落读的是这家商家**最近一张**小票的店（`KeeperFacts.historyShop`，别处也在用，⛔ 不改它）：规则指向的店关了，那张小票多半就在那家店里，所以这里也要判。
        func guessedShop(_ name: String) -> TransactionCategory? {
            guard let found = ShopNaming.resolve(name, context: w.context), !found.isClosed else { return nil }
            return found
        }
        // 第四轮 W13 跟进②：联网时句里只是出现了店名（「taxi home」的 home）、没明说记到哪家店 ⇒ 抽取给的分类先说了算（规则仍在它前面）；
        // 明说了的照旧用户说了算。没联网照旧。
        // 「明说」的判法与工具路线（`propose_receipt` 的 `shop`）共用 `KeeperCloudDraftRules.explicitShop`。
        let explicitShop = cloud ? KeeperCloudDraftRules.explicitShop(text, shops: w.shops) : nil
        let cloudShop = cloud && explicitShop == nil
            ? model.cloudExtraction(text)?.log["category"].flatMap { guessedShop($0) } : nil
        if let explicitShop { shop = KeeperFacts.shop(named: explicitShop, context: w.context) }
        if shop == nil, cloudShop == nil, lsd.categoryWasUserSelected, let c = lsd.category { shop = ShopNaming.resolve(c, context: w.context) }
        if shop == nil, cloudShop == nil, let named = KeeperRules.mentionedShop(text, shops: w.shops) { shop = KeeperFacts.shop(named: named, context: w.context) }
        // 规则指向一家已经关掉的店 ⇒ 当这条规则没命中（`openShopRule`，其余几步的「关着的店当没猜到」见上面 `guessedShop`）。
        if shop == nil, let merchant, let rule = w.manager.openShopRule(for: merchant) { shop = guessedShop(rule.category) }
        if shop == nil, let cloudShop { shop = cloudShop }
        if shop == nil, let c = lsd.category { shop = guessedShop(c) }
        if shop == nil, let merchant, let last = KeeperFacts.historyShop(merchant: merchant, context: w.context) {
            shop = guessedShop(last)
        }

        var stickers = KeeperRules.stickers(in: text)
        if lsd.shared { stickers.insert(.aa) }
        if lsd.taxRelevant { stickers.insert(.tax) }
        if lsd.kind == .reimbursable { stickers.insert(.claim) }
        if LedgerSentenceRules.refusal(for: text) == .refund { stickers.insert(.refund) }
        var warrantyUntil: Date?
        if let years = KeeperRules.warrantyYears(text) {
            stickers.insert(.warranty)
            warrantyUntil = StreetClock.calendar.date(byAdding: .year, value: years, to: date)
        }
        let amount = lsd.amount.map(abs)
        let said = lsd.currency.uppercased() == w.home.uppercased() && KeeperRules.saysYenKanji(text) ? "JPY" : lsd.currency
        var currency = currencyFor(text, merchant: merchant, w, said: said)
        // 第四轮 W13 跟进③：联网时跟历史跟到一个没有小数位的币种、而句里的金额带小数（「7-Eleven 4.50」→ 日元）⇒ 不跟，用说的。
        if cloud, yuanCurrency(text, w) == nil,
           KeeperCloudDraftRules.dropsHistoryCurrency(followed: currency, said: said, amount: amount) {
            currency = said.uppercased()
        }
        return ReceiptDraft(shopID: shop.map(KeeperFacts.shopID(for:)),
                            merchant: merchant,
                            amount: amount,
                            currencyCode: currency,
                            date: date,
                            note: lsd.note,
                            stickers: stickers,
                            source: ReceiptSource.keeper,
                            warrantyUntil: warrantyUntil,
                            shopName: shop?.name)
    }

    /// 「元」的币种（RULINGS H4-95 + 第五批 W19 · H5-111「元」的记忆）：判据 `KeeperRules.yuanCurrency`，「元」算哪一种读
    /// `KeeperYuanMemory.current`（用户自己记的四种「元」里哪一种多；只在句子里真有没点名的「元」时才读库）。
    private func yuanCurrency(_ text: String, _ w: World) -> String? {
        KeeperRules.yuanCurrency(text, home: w.home, yuan: KeeperYuanMemory.current(context: w.context, home: w.home))
    }

    /// 币种：说了就用说的；没说（= 主币种）而这家商户以前只在别的币种街上记过 ⇒ 跟着历史走（「一兰 1180」→ JPY）。
    /// RULINGS H4-95（2026-11-13）：「200 元」= 人民币（`KeeperRules.yuanCurrency`：主币种本身叫「元」的几种除外、句子里点名了别的币种照点名的），
    /// 在 1.0 读完币种之后这里改写 —— 联网 / 没联网两条路的草稿都从这里取币种（店里的小票、借还的欠条）。「块」照旧主币种。
    private func currencyFor(_ text: String, merchant: String?, _ w: World, said: String? = nil) -> String {
        if let yuan = yuanCurrency(text, w) { return yuan }
        let saidCode = (said ?? w.home).uppercased()
        guard saidCode == w.home.uppercased(), let merchant,
              let history = KeeperFacts.historyCurrency(merchant: merchant, context: w.context),
              history != saidCode else { return saidCode }
        return history
    }

    /// 草稿 → `.draft` + 模板句（数字从库里算）。
    private func draftOutcome(_ draft: ReceiptDraft, utterance: String, _ w: World, holdThread: Bool = true) -> KeeperOutcome {
        heldDraft = (draft, utterance)
        if holdThread, thread.pending == nil {
            // 没经过 1.0 的抽取（追问补齐的）：照样挂一张草稿卡，「算了」「改成 35」接得住。
            let lsd = LedgerSentenceDraft(merchant: draft.merchant, amount: draft.amount, amountCandidateCount: draft.amount == nil ? 0 : 1,
                                          currency: draft.currencyCode, shared: draft.stickers.contains(.aa),
                                          taxRelevant: draft.stickers.contains(.tax))
            thread.hold(.card(.logDraft(lsd)), at: w.now)
        }
        if let name = draft.shopName { lastShop = name }
        return .draft(draft, keeperLine: keeperLine(for: draft, utterance: utterance, w))
    }

    private func keeperLine(for draft: ReceiptDraft, utterance: String, _ w: World) -> String {
        let lang = w.lang
        let code = draft.currencyCode
        let amount = draft.amount ?? 0
        let who = draft.merchant ?? ""
        let base: String
        switch draft.entry {
        case .income:
            let bank = KeeperFacts.bank(currency: code, now: w.now, context: w.context)
            let p = KeeperFacts.period(containing: w.now)
            let count = KeeperFacts.receipts(from: p.start, to: p.end, currency: code, context: w.context).filter { $0.kind == .income }.count
            return KeeperCopy.incomeLine(source: draft.incomeSource ?? .otherIncome, amount: amount, code: code,
                                         monthIncome: bank.income, monthCount: count, lang)
        case .lent:
            return KeeperCopy.lentLine(who: who, amount: amount, code: code, lang)
        case .borrowed:
            return KeeperCopy.borrowedLine(who: who, amount: amount, code: code, lang)
        case .repaid:
            // 还剩 = 我欠这个人（这个币种）的欠条逐张还剩之和 − 这一笔（W1b 追加 · RULINGS H3-91：⛔ 不拿他欠我的去抵）。
            let owed = KeeperFacts.openIOUs(.iOwe, context: w.context)
                .first { matches($0.display, who) && ReceiptRules.code($0.currency) == ReceiptRules.code(code) }
            return KeeperCopy.repaidLine(who: who, amount: amount, remaining: owed.map { $0.remaining - amount }, code: code, lang)
        case .gotBack:
            let owed = KeeperFacts.openIOUs(.owedToMe, context: w.context)
                .first { matches($0.display, who) && ReceiptRules.code($0.currency) == ReceiptRules.code(code) }
            return KeeperCopy.gotBackLine(who: who, amount: amount, remaining: owed.map { $0.remaining - amount }, code: code, lang)
        case .spend:
            let shopDisplay = draft.shopName.map { w.display($0) }
            if let aa = draft.aa {
                let power = KeeperFacts.power(now: w.now, context: w.context, currency: w.home) != nil && code == w.home.uppercased()
                base = KeeperCopy.aaLine(utterance: utterance, aa: aa, shop: shopDisplay, code: code, powerOn: power, lang)
            } else {
                let facts = draft.shopName.map { KeeperFacts.shopMonth(shopName: $0, currency: code, now: w.now, context: w.context) }
                base = KeeperCopy.draftLine(utterance: utterance, shop: shopDisplay, facts: facts, code: code, now: w.now, lang)
            }
        }
        let foreign = code != w.home.uppercased() ? code : nil
        let extras = KeeperCopy.draftExtras(stickers: draft.stickers.subtracting([.aa]), warrantyUntil: draft.warrantyUntil,
                                            foreign: foreign, day: draft.date, now: w.now,
                                            lateEntryStamps: StreetSettings.lateEntryStamps, lang)
        guard !extras.isEmpty else { return base }
        return base + (lang.hasPrefix("zh") ? "" : " ") + extras
    }

    private func matches(_ a: String, _ b: String) -> Bool {
        !b.isEmpty && ShopNaming.foldKey(a) == ShopNaming.foldKey(b)
    }

    // MARK: 钱庄的几种草稿

    private func incomeDraft(source: IncomeSource, amount: Double, text: String, _ w: World) -> KeeperOutcome {
        let payer = KeeperRules.incomePayer(text) ?? (source == .salary ? L("公司", "Work", w.lang) : nil)
        let lsd = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: w.home)
        // RULINGS H4-95：「工资 3000 元」= 人民币（同 `currencyFor`）。
        let draft = ReceiptDraft(merchant: payer, amount: abs(amount), currencyCode: yuanCurrency(text, w) ?? lsd.currency,
                                 date: LedgerSentenceRules.date(for: lsd.day, today: w.now, calendar: StreetClock.calendar),
                                 note: lsd.note, entry: .income, incomeSource: source)
        return draftOutcome(draft, utterance: text, w)
    }

    /// 借出 / 借入 / 还钱的草稿（钱庄的欠条）。
    private func bankDraft(entry: ReceiptEntry, who: String, amount: Double, currency: String, date: Date,
                           utterance: String, _ w: World, lsd: LedgerSentenceDraft? = nil) -> KeeperOutcome {
        guard amount > 0 else {
            let draft = ReceiptDraft(merchant: who.isEmpty ? nil : who, currencyCode: currency, date: date, entry: entry)
            hold(.amount(draft: draft, utterance: utterance), w.now)
            return askBack(.followUp(question: KeeperCopy.howMuch(w.lang), chips: []))
        }
        let draft = ReceiptDraft(merchant: who.isEmpty ? nil : who, amount: abs(amount), currencyCode: currency,
                                 date: date, note: lsd?.note, entry: entry)
        return draftOutcome(draft, utterance: utterance, w)
    }

    // MARK: 借还那一段（没联网；币种规矩见文件头「借还的币种」）

    /// 借还那一句明说的币种（`saidLoanCurrency` 读出来的）。
    private struct LoanCurrencySaid {
        /// 明说的币种（「元」= 人民币、1.0 记账那条路认的币种说法、日本 / 中国地名定下来的裸 ¥、「円」）；nil = 没说。
        var code: String?
        /// 裸 ¥ / ￥ 贴着数、分不清日元还是人民币（要问一句）。
        var ambiguousYen = false
        // 「块」不在这里：它不算明说了币种。点了名的还钱 / 收回（含问了谁之后）说了「块」和什么都没说一样，跟这个人这一侧的欠条走；借入 / 别人问我借本来就是主币种。
    }

    /// 这句话明说的币种。⛔ 不另写词表，全部调现成的识别函数，次序照 1.0 记账那条路 + v7 `makeDraft` / `currencyFor`：
    /// ①「元」（`yuanCurrency`）→ ② 1.0 记账读币种用的 `currencyPrior` → ③ 裸 ¥（`bareYenReading`：句里有日本 / 中国地名定下来，否则分不清）→ ④「円」→ ⑤ 没说（「块」也算没说）。
    private func saidLoanCurrency(_ text: String, _ w: World) -> LoanCurrencySaid {
        var said = LoanCurrencySaid()
        if let yuan = yuanCurrency(text, w) {
            said.code = yuan.uppercased()
            return said
        }
        let candidates = LedgerSentenceRules.detectableCurrencies(w.manager.recentCurrencies(limit: 6))
        if let code = LedgerSentenceRules.currencyPrior(text, from: candidates) {
            said.code = code.uppercased()
            return said
        }
        if let yen = LedgerSentenceRules.bareYenReading(text, home: w.home.uppercased()) {
            if let code = yen.code { said.code = code.uppercased() } else if yen.ambiguous { said.ambiguousYen = true }
            return said
        }
        // 主币种本身是 CNY / JPY 时，1.0 记账把贴着数的裸 ¥ 当主币种（`bareYenReading` 在这两种主币种下回 nil → `currency = … ?? homeCurrency`；
        // 中文用户的「星巴克 ¥32」是人民币，日元用户同理）：这里照同一个口径，算明说了主币种（不问、也不跟欠条走）。「¥ 贴着数」用现成的 `yenAmountText` 判。
        let home = w.home.uppercased()
        if home == "CNY" || home == "JPY", KeeperOfflineRules.yenAmountText(text) != nil {
            said.code = home
            return said
        }
        if KeeperRules.saysYenKanji(text) {
            said.code = "JPY"
            return said
        }
        return said
    }

    /// 裸 ¥ 分不清日元人民币 ⇒ 问「3000 是日元还是人民币？」+ 两颗贴纸（同花销那条路的回法：只在没联网时走到，不带升级原因），挂 `loanYenOrYuan`。
    /// 不是 ⇒ nil。
    private func loanYenQuestion(_ said: LoanCurrencySaid, text: String, _ w: World) -> KeeperOutcome? {
        guard said.ambiguousYen else { return nil }
        hold(.loanYenOrYuan(utterance: text), w.now)
        let q = KeeperCopy.yenOrYuan(amount: KeeperOfflineRules.yenAmountText(text), w.lang)
        return .followUp(question: q.question, chips: q.chips)
    }

    /// 借还：借入 / 别人问我借 / 别人还我 / 我还别人（借出交给 1.0 的「记」那一支）。四条的判断次序与联网时不接（`cloudRuleOff`）都照原来；
    /// 都不是 ⇒ nil，照原来往下走。
    /// 币种：借入、别人问我借 = 明说的 ?? 主币种（不跟旧欠条走）；还钱的两条见 `counterpartyDraft`。裸 ¥ 分不清 ⇒ 先问一句（`loanYenQuestion`；
    /// 没点名、那一侧一个人都没有的还钱 / 收回例外，见 `repayHasNobodyToAsk`）。
    private func loanReply(_ text: String, amount: Double, _ w: World) -> KeeperOutcome? {
        let lang = w.lang
        let home = w.home.uppercased()
        if let who = KeeperRules.borrowedFrom(text) {
            if cloud { return cloudRuleOff(lang) }
            let said = saidLoanCurrency(text, w)
            if let ask = loanYenQuestion(said, text: text, w) { return ask }
            return bankDraft(entry: .borrowed, who: who, amount: amount, currency: said.code ?? home, date: w.now, utterance: text, w)
        }
        // W1b（清单 A1「借入不收我 / me」）：「小李跟我借了 200」「Tom borrowed 50 from me」是别人问我借 ⇒ 借出，对方是句首那个人
        //（改前记成「问我借了」「问 me 借了」的借入）。1.0 自己读不出这两句的方向（金额收起来、路由「说不清」）。
        if let who = KeeperRules.lentTo(text) {
            if cloud { return cloudRuleOff(lang) }
            let said = saidLoanCurrency(text, w)
            if let ask = loanYenQuestion(said, text: text, w) { return ask }
            return bankDraft(entry: .lent, who: who, amount: amount, currency: said.code ?? home, date: w.now, utterance: text, w)
        }
        if let who = KeeperRules.gotBackFrom(text), !gotBackIsARefund(text, who: who, w) {
            if cloud { return cloudRuleOff(lang) }
            let said = saidLoanCurrency(text, w)
            if !repayHasNobodyToAsk(who: who, entry: .gotBack, w), let ask = loanYenQuestion(said, text: text, w) { return ask }
            return counterpartyDraft(entry: .gotBack, who: who, amount: amount, text: text, said: said, w)
        }
        if let who = KeeperRules.repaidTo(text) {
            if cloud { return cloudRuleOff(lang) }
            let said = saidLoanCurrency(text, w)
            if !repayHasNobodyToAsk(who: who, entry: .repaid, w), let ask = loanYenQuestion(said, text: text, w) { return ask }
            return counterpartyDraft(entry: .repaid, who: who, amount: amount, text: text, said: said, w)
        }
        return nil
    }

    /// 没点名（`who` 为空）、而这一侧（还钱 = 我欠的 / 收回 = 欠我的，`KeeperFacts.openIOUs`）一个人都没有 ⇒ `counterpartyDraft` 回「钱庄里没有没还完的欠条。」，
    /// 不必先问日元还是人民币（问了答完还是这一句）。点了名的、借入、别人问我借照旧先问。
    private func repayHasNobodyToAsk(who: String, entry: ReceiptEntry, _ w: World) -> Bool {
        who.isEmpty && KeeperFacts.openIOUs(entry == .repaid ? .iOwe : .owedToMe, context: w.context).isEmpty
    }

    /// 没说币种时，这笔还款的币种跟这个人在这一侧的欠条走：他这一侧有主币种那一组 ⇒ 主币种；没有 ⇒ 他最近那一组（`side` 已按最近排）；
    /// 他这一侧一张都没有 ⇒ 主币种。人名照 `matches` 认。
    private func loanCurrencyFollowingIOUs(of who: String, in side: [KeeperFacts.OpenIOUs], _ w: World) -> String {
        let mine = side.filter { matches($0.display, who) }
        guard let latest = mine.first else { return w.home.uppercased() }
        let atHome = mine.first { ReceiptRules.code($0.currency) == ReceiptRules.code(w.home) }
        return (atHome ?? latest).currency
    }

    /// 还钱的草稿：先从钱庄里找是谁（说了名字就对名字；没说、而那一侧恰好只有一个人 ⇒ 就是他；否则问一句）。
    /// 「那一侧」= 我欠的（还钱）/ 欠我的（收回）那几张欠条，逐张、两个方向不相抵（`KeeperFacts.openIOUs`，W1b 追加 · RULINGS H3-91）。
    /// 币种（`said` = 这句话明说的）：
    /// · 点了名：明说的；没明说（含说了「块」）⇒ 跟这个人在这一侧的欠条走（`loanCurrencyFollowingIOUs`）；
    /// · 没点名、一个人：选组的规矩照旧（有「明说的 ?? 主币种」那一组用它，没有就取最近那一组），记账币种 = 明说的 ?? 那一组的币种；「块」在这一支不管；
    /// · 没点名、两个人以上：先问「谁」，把问之前明说的币种（没明说 = nil，「块」不算）挂着，答了之后再定。
    /// 「块」不算明说了币种：对方只欠外币时把「3000 块」记成主币种，就是这次要修的那种错（所有者 / 总控 11-17 定）。
    private func counterpartyDraft(entry: ReceiptEntry, who: String, amount: Double, text: String, said: LoanCurrencySaid,
                                   _ w: World) -> KeeperOutcome {
        let side = KeeperFacts.openIOUs(entry == .repaid ? .iOwe : .owedToMe, context: w.context)
        let home = w.home.uppercased()
        if !who.isEmpty {
            let name = side.first { matches($0.display, who) }?.display ?? who
            let currency = said.code ?? loanCurrencyFollowingIOUs(of: who, in: side, w)
            return bankDraft(entry: entry, who: name, amount: amount, currency: currency, date: w.now, utterance: text, w)
        }
        // 一个人可能有几个币种的欠条（一组一个币种）：问的时候按人列，不按组。
        var people: [String] = []
        for group in side where !people.contains(where: { matches($0, group.display) }) { people.append(group.display) }
        if people.count == 1 {
            // 没说是谁、那一侧只有一个人 ⇒ 就是他；币种跟他那一组（几个币种都有时取句子明说的那一种，没说 = 主币种那一组，再没有 = 最近那一组）；
            // 句子说了「元」照 RULINGS H4-95 记人民币（对不上那张欠条就是一张单独的还款行）。
            let wanted = said.code ?? home
            let group = side.first { ReceiptRules.code($0.currency) == ReceiptRules.code(wanted) } ?? side[0]
            return bankDraft(entry: entry, who: group.display, amount: amount,
                             currency: said.code ?? group.currency, date: w.now, utterance: text, w)
        }
        guard !people.isEmpty else { return .say(KeeperCopy.noIOU(nil, w.lang)) }
        hold(.counterparty(entry: entry, amount: amount, currency: said.code, date: w.now, utterance: text), w.now)
        let q = entry == .repaid ? KeeperCopy.repaidWho(people, w.lang) : KeeperCopy.gotBackWho(people, w.lang)
        return askBack(.followUp(question: q.question, chips: q.chips))
    }

    // MARK: - 3b. 问

    private func queryReply(_ text: String, _ w: World) async throws -> KeeperOutcome {
        // W1a · 清单 A2：先过 1.0 的拒绝闸（时段 / 平均 / 金额条件 / 非相邻对比…引擎答不了的；只调不改）——
        // 原来只看 `unsupported(q)`，没说清的时段默认本期，「10 月花了多少」「这个月平均每天花多少」都答成本期到今天的合计。
        // 第四轮 W1b（UNITS「W1b 的补充」第 1 条）：没联网也过（W1a 只开了联网那一半），落现成的 `queryRefused` ——「这句要联网才答得了」。
        if let refusal = queryRefusal(text) { return escalate(.queryRefused, .say(KeeperCopy.queryRefusal(refusal, w.lang))) }
        var q = try await modelIfReady().query(text, manager: w.manager, today: w.dayKey)
        // 店名：1.0 的词表只有规范名（「Coffee」），中文说「咖啡」读不出 ⇒ v7 的店名表补上；模型给的也折回规范名。
        if let c = q.category, let shop = ShopNaming.resolve(c, context: w.context) { q.category = shop.name }
        if q.category == nil, let named = KeeperRules.mentionedShop(text, shops: w.shops) { q.category = named }
        if q.merchant == nil, q.category == nil, let m = LedgerQueryRules.knownMerchantPrior(text, merchants: w.merchants) { q.merchant = m }
        if let refusal = LedgerQueryRules.unsupported(q) { return escalate(.queryRefused, .say(KeeperCopy.queryRefusal(refusal, w.lang))) }
        return answer(for: q, shop: q.category, w)
    }

    /// 问账答不了的原因（nil = 照常答）：
    /// · 1.0 的拒绝闸 `LedgerQueryRules.refusal(for:)`（只调不改）。⚠️ 没联网时 `.budgetRemaining`（「咖啡还剩多少」「咖啡额度还剩多少」）不拦：
    ///   引擎答店的时候带着「额度还剩 £x」（`KeeperCopy.answerSay`），电力还剩多少由电力那条规则答 —— 拦了反而把现在答得对的挡到「要联网」后面。
    ///   联网时照 W1a 全拦（整句交工具循环）。
    /// · W1b 补的两种（1.0 那张表没有，引擎会答错的）：按「线上 / 线下」筛（问账的条件里没有这一格，⛔ 会答成全部的合计，清单 A1「这个月线上花了多少」）；
    ///   点了星期几（1.0 的时段表只有整周，⛔ 会把「周三」丢掉答整个上周，清单 A2「上周三花了多少」）。
    private func queryRefusal(_ text: String) -> LedgerQueryRefusal? {
        if let refusal = LedgerQueryRules.refusal(for: text), cloud || refusal != .budgetRemaining { return refusal }
        if KeeperRules.asksOnlineFilter(text) { return .otherDimension }
        if KeeperRules.namesWeekday(text) { return .unsupportedPeriod }
        return nil
    }

    /// 算答案：`LedgerQueryEngine` 出数（与 1.0 同一份口径），命中的小票按同一份 `LedgerRowMatcher` 取。
    private func answer(for query: LedgerQuery, shop: String?, _ w: World) -> KeeperOutcome {
        let lang = w.lang
        let billingDay = StreetSettings.billingDay
        let cal = StreetClock.calendar
        let engine = LedgerQueryEngine(manager: w.manager, calendar: cal, startDay: billingDay)
        let outcome = engine.run(query, now: w.now)
        guard case .answer(let ans) = outcome else {
            if case .refused(let r) = outcome { return escalate(.queryRefused, .say(KeeperCopy.queryRefusal(r, lang))) }
            return .say(KeeperCopy.paperJam(lang))
        }
        lastAnswer = (query, shop)
        if let shop { lastShop = shop }

        let range = LedgerPeriodResolver.range(query.period, now: w.now, calendar: cal, startDay: billingDay)
        let rows = matchedRows(query, range: range, w)
        let spendRows = rows.filter(\.countsTowardSpending)
        let code = (query.currency ?? w.home).uppercased()
        let homeRows = spendRows.filter { $0.currencyCode.uppercased() == code }
        // 答案下面印的小票：与大字同一个币种（别的币种在事实句里另说一句，⛔ 不混）。
        let receiptIDs = rows.filter { $0.currencyCode.uppercased() == code }.sorted { $0.date > $1.date }.prefix(20).map(\.id)
        // 标题的主语：点了商户就是商户（「星巴克 · 11 月到今天」），否则是店（15 屏「COFFEE · 11 月到今天」）。
        let subject = query.merchant ?? shop
        let k = KeeperCopy.answerTitle(subject: subject, periodLabel: KeeperCopy.periodLabel(query.period, now: w.now, billingDay: billingDay, lang))
        var chips: [String] = []
        let isThisPeriod = query.period == .thisPeriod || query.period == .thisCalendarMonth
        chips.append(isThisPeriod ? KeeperCopy.chipLastPeriod(lang) : KeeperCopy.chipThisPeriod(lang))

        switch ans.content {
        case .totals(let totals):
            // 与引擎 `.totals` 同一批行（计入花掉 × 这个币种），按最小单位求和。
            let total = KeeperFacts.sum(homeRows, currency: code)
            var top: (name: String, count: Int)?
            if shop != nil, query.merchant == nil {
                let counts = Dictionary(grouping: homeRows.filter { $0.amount > 0 }, by: { $0.merchant }).mapValues(\.count)
                if counts.count >= 2, let best = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }), best.value >= 2 {
                    top = (best.key, best.value)
                }
            }
            var delta: Double?
            if isThisPeriod {
                let prev = KeeperFacts.previousSamePeriod(now: w.now, billingDay: billingDay)
                let prevRows = matchedRows(query, range: LedgerDateRange(start: prev.start, end: prev.end), w)
                    .filter { $0.countsTowardSpending && $0.currencyCode.uppercased() == code }
                if !prevRows.isEmpty { delta = total - KeeperFacts.sum(prevRows, currency: code) }
            }
            // 店的额度是主币种的（`TransactionCategory.monthlyLimit`）：问别的币种时不拿它去减（V2A 补：原来不看币种）。
            let shopRow = shop.flatMap { KeeperFacts.shop(named: $0, context: w.context) }
            var limit: Double?, left: Double?
            if isThisPeriod, code == w.home.uppercased(), let l = shopRow?.monthlyLimit {
                limit = l; left = l - total
            }
            var text = KeeperCopy.answerText(count: homeRows.count, top: top, delta: delta, billingDay: billingDay,
                                             limit: limit, left: left, code: code, lang)
            // V2A：掌柜那一句（稿图 15）另拼；卡上的「10 张 · 星巴克 7 张」、口径、「去咖啡铺 ›」由映射照下面几格摆。
            let shopName = shopRow.map { ShopNaming.displayName($0, lang: lang) } ?? shop.map { w.display($0) }
            // 主语是商户（同时点了店和商户）时那句不说额度：「额度还剩」读着像是这家商户的额度。
            let subject = query.merchant ?? shopName
            var say = KeeperCopy.answerSay(subject: subject, period: query.period, total: total, count: homeRows.count,
                                           delta: delta, billingDay: billingDay, limit: query.merchant == nil ? limit : nil,
                                           left: left, code: code, lang)
            let others = totals.filter { $0.currency.uppercased() != code }
            // 别的币种（第五轮 R5A · UI-SPEC §3.24 第 1–5 条，对所有答案卡都一样）：那一句末尾另起一句「另有 ¥1,840。」；
            // 卡上大数下面单起一行（稿图 187 的写法「另有 €40 · 1 张」）、行接在主币种后面（`cardOthers` / `answerIDs`）。文59 / 文60：两处都不再说不和主币种相加。
            var cardOthers: KeeperAnswerOthers?
            var answerIDs = receiptIDs
            if !others.isEmpty {
                let list = others.map { t in KeeperMoney.exact(t.total, t.currency) }.joined(separator: " · ")
                let clause = L("另有 \(list)。", " Plus \(list).", lang)
                text += clause
                say += clause
                let foreign = spendRows.filter { $0.currencyCode.uppercased() != code }
                let items = others.map { t -> KeeperAnswerOthers.Item in
                    let n = foreign.filter { $0.currencyCode.uppercased() == t.currency.uppercased() }.count
                    return KeeperAnswerOthers.Item(code: t.currency.uppercased(), total: abs(t.total), count: n)
                }.sorted { $0.code < $1.code }
                cardOthers = KeeperAnswerOthers(main: code, items: items, unit: .receipts)
                let ordered = AssistantAnswerCurrencies.mainFirst(foreign.sorted { $0.date > $1.date }, main: code, currency: \.currencyCode)
                answerIDs = Array((receiptIDs + ordered.map(\.id)).prefix(20))
            }
            // 第二颗贴纸（V2A 换了先后，照稿图 15）：设了电力先问电力；没设才给「只看最多的那一家」。
            if KeeperFacts.power(now: w.now, context: w.context, currency: w.home) != nil { chips.append(KeeperCopy.chipPowerLeft(lang)) }
            else if let top, query.merchant == nil { chips.append(KeeperCopy.chipOnly(top.name, lang)) }
            // 额度那颗看店本身定没定（V2A 补：原来只在本期算了 `limit` 才给「额度改成」，问上个月时定了额度的店也给「这家店定个额度」）；
            // 额度是主币种的，贴纸上的钱也按主币种印。
            if shop != nil {
                if let l = shopRow?.monthlyLimit { chips.append(KeeperCopy.chipChangeLimit((l / 50).rounded(.down) * 50 + 50, code: w.home.uppercased(), lang)) }
                else { chips.append(KeeperCopy.chipSetLimit(lang)) }
            }
            // 「去咖啡铺 ›」：问的是一家店（不是点了商户）、店还开着。
            var link: KeeperAnswerShop?
            if query.merchant == nil, let row = shopRow, !row.isClosed, let shopName { link = KeeperAnswerShop(id: row.id, name: shopName) }
            return .answer(KeeperAnswer(k: k, big: KeeperMoney.exact(total, code), text: text, receiptIDs: answerIDs, chips: chips,
                                        say: say, count: homeRows.count, top: top.map { KeeperAnswerTop(name: $0.name, count: $0.count) },
                                        note: homeRows.isEmpty ? nil : KeeperCopy.spendNote(lang), shop: link, others: cardOthers))

        case .count(let n):
            return .answer(KeeperAnswer(k: k, big: "\(n)", text: L("这段时间记了 \(n) 张。", "\(KeeperCopy.receipts(n, lang)) in that stretch.", lang),
                                        receiptIDs: receiptIDs, chips: chips))

        case .categories(let buckets):
            let lines = buckets.filter { $0.currency.uppercased() == code && $0.total > 0 }
                .sorted { $0.total > $1.total }.prefix(3)
                .map { "\(w.display($0.category)) \(KeeperMoney.whole($0.total, code))" }
            let text = lines.isEmpty ? L("这段时间一张都没有。", "Nothing in that stretch.", lang) : lines.joined(separator: " · ")
            return .answer(KeeperAnswer(k: k, big: nil, text: text, receiptIDs: receiptIDs, chips: chips))

        case .merchants(let buckets, _):
            let lines = buckets.filter { $0.currency.uppercased() == code }.prefix(3)
                .map { "\($0.merchant) \(KeeperMoney.whole($0.total, code))" }
            let text = lines.isEmpty ? L("这段时间一张都没有。", "Nothing in that stretch.", lang) : lines.joined(separator: " · ")
            return .answer(KeeperAnswer(k: k, big: nil, text: text, receiptIDs: receiptIDs, chips: chips))

        case .deltas(let deltas, _):
            let d = deltas.first { $0.currency.uppercased() == code }?.delta ?? 0
            let text: String
            if d.rounded() == 0 { text = L("和上一期差不多。", "About the same as the period before.", lang) }
            else if d > 0 { text = L("比上一期多 \(KeeperMoney.whole(d, code))。", "\(KeeperMoney.whole(d, code)) more than the period before.", lang) }
            else { text = L("比上一期少 \(KeeperMoney.whole(-d, code))。", "\(KeeperMoney.whole(-d, code)) less than the period before.", lang) }
            return .answer(KeeperAnswer(k: k, big: KeeperMoney.signed(d, code), text: text, receiptIDs: receiptIDs, chips: chips))

        case .trend(let currency, let points):
            let shown = points.suffix(3).map { p -> String in
                let m = cal.component(.month, from: p.monthStart)
                return (lang.hasPrefix("zh") ? "\(m) 月 " : "\(KeeperCopy.monthAbbr(m)) ") + KeeperMoney.whole(p.total, currency)
            }
            return .answer(KeeperAnswer(k: k, big: nil, text: shown.joined(separator: " · "), receiptIDs: [], chips: chips))

        case .lastOccurrence(let entry):
            guard let entry else {
                return .answer(KeeperAnswer(k: k, big: nil, text: L("这段时间一张都没有。", "Nothing in that stretch.", lang), receiptIDs: [], chips: chips))
            }
            let when = KeeperCopy.relativeDay(entry.date, now: w.now, lang)
            let text = L("上次是\(when)，\(entry.merchant) \(KeeperMoney.exact(entry.amount, entry.currency))。",
                         "Last one was \(when): \(entry.merchant) \(KeeperMoney.exact(entry.amount, entry.currency)).", lang)
            return .answer(KeeperAnswer(k: k, big: KeeperMoney.exact(entry.amount, entry.currency), text: text,
                                        receiptIDs: Array(receiptIDs.prefix(1)), chips: chips))
        }
    }

    /// 与 `LedgerQueryEngine` 同一份过滤（`LedgerRowMatcher(query)` + `LedgerPeriodResolver.range`）。
    private func matchedRows(_ query: LedgerQuery, range: LedgerDateRange?, _ w: World) -> [Transaction] {
        let rows = w.manager.rangeTransactions(from: range?.start ?? .distantPast, to: range?.end ?? .distantFuture)
            .filter { $0.date < KeeperFacts.endOfToday(w.now) }
        let matcher = LedgerRowMatcher(query)
        return rows.filter {
            matcher.matches(merchant: $0.merchant, category: $0.category, currency: $0.currencyCode, amount: $0.amount,
                            entryKind: $0.entryKind, settledAt: $0.settledAt, accountName: $0.accountName)
        }
    }

    private func powerAnswer(_ w: World) -> KeeperOutcome {
        guard let p = KeeperFacts.power(now: w.now, context: w.context, currency: w.home) else {
            return .say(KeeperCopy.noPower(w.lang))
        }
        let code = w.home
        return .answer(KeeperAnswer(k: KeeperCopy.powerTitle(w.lang), big: KeeperMoney.whole(p.left, code),
                                    text: KeeperCopy.powerText(p, code: code, w.lang), receiptIDs: [],
                                    chips: [L("这个月花了多少", "Spent this month?", w.lang)]))
    }

    // MARK: - 3c. 改 / 删

    private func editReply(_ text: String, _ w: World) async throws -> KeeperOutcome {
        let lang = w.lang
        var request = try await modelIfReady().edit(text, manager: w.manager, today: w.dayKey)
        if let c = request.category, let shop = ShopNaming.resolve(c, context: w.context) { request.category = shop.name }
        if let t = request.targetCategory, let shop = ShopNaming.resolve(t, context: w.context) { request.targetCategory = shop.name }
        if request.action == .recategorize, request.targetCategory == nil,
           let target = KeeperRules.targetShop(text, shops: w.shops) {
            request.targetCategory = target
            request.hasUnstatedAction = false
        }
        let receiptID = recentReceiptID
        if let single = EntryEditRules.resolve(utterance: text, request: request, receiptID: receiptID) {
            let outcome = w.manager.singleEntryPlan(single, utterance: text, now: w.now, calendar: StreetClock.calendar,
                                                    startDay: StreetSettings.billingDay)
            switch outcome {
            case .ready(let plan):
                return singleProposal(plan, utterance: text, w)
            case .refusedRef(let rejection):
                // 第五批 W16（RULINGS H5-109 第一样 / H5-110 ⑧）：「刚才那笔」指不到（`.noReceipt`）时 1.0 那句是「这次对话里还没记过账…」——
                // ⑧ 之后「刚才那笔」认的是今天记下的那张、不看这次对话 ⇒ 换成 v7 这一层属实的那句（`KeeperCopy.noLastReceipt`，1.0 的话术只调不改）。
                if rejection.refusal == .noReceipt { return .say(KeeperCopy.noLastReceipt(lang)) }
                return .say(EntryRefusalCopy.entryRef(rejection, lang: lang))
            case .refused(let refusal, _):
                return .say(EntryRefusalCopy.entryEdit(refusal, lang: lang))
            }
        }
        // 改账被拒 / 一张都没对上：也是掌柜今天说「办不了」的地方（总控 11-11 裁定：云端升级，端侧句子留着加钮）。
        if LedgerEditRules.unsupported(request) != nil { return escalate(.editRefused, .say(KeeperCopy.editRefusal(lang))) }
        guard let plan = w.manager.bulkEditPlan(request, now: w.now, calendar: StreetClock.calendar,
                                                startDay: StreetSettings.billingDay) else {
            return escalate(.editRefused, .say(KeeperCopy.editRefusal(lang)))
        }
        guard !plan.changesNothing else {
            return escalate(.editNoMatch, .say(L("按你说的一张都没对上。", "Nothing matched that.", lang)))
        }
        return bulkProposal(plan, request: request, utterance: text, w)
    }

    private func singleProposal(_ plan: SingleEntryPlan, utterance: String, _ w: World) -> KeeperOutcome {
        let lang = w.lang
        guard let id = plan.entryID, let row = w.manager.transaction(id: id) else {
            return .say(EntryRefusalCopy.entryEdit(.entryGone, lang: lang))
        }
        let code = row.currencyCode
        let proposalID = UUID()
        switch plan.action {
        case .deleteOne:
            let shop = row.entryKind == nil ? row.category : nil
            var shopAfter: (Double, Int)?
            if let shop {
                let f = KeeperFacts.shopMonth(shopName: shop, currency: code, now: w.now, context: w.context)
                let inPeriod = KeeperFacts.period(containing: w.now)
                let counts = row.date >= inPeriod.start && row.date < inPeriod.end
                shopAfter = counts ? (f.total - row.amount, f.visits - (row.amount > 0 ? 1 : 0)) : (f.total, f.visits)
            }
            let dayStart = StreetClock.startOfDay(row.date)
            let dayEnd = StreetClock.calendar.date(byAdding: .day, value: 1, to: dayStart) ?? row.date
            let dayRows = KeeperFacts.shopReceipts(from: dayStart, to: dayEnd, currency: code, context: w.context)
            let dayAfter: Double? = row.entryKind == nil ? KeeperFacts.sum(dayRows.filter { $0.id != row.id }, currency: code) : nil
            let stamps = KeeperFacts.stamps(onReceipt: row.id, context: w.context).count
            var powerBack: Double?, powerLeft: Double?
            if row.entryKind == nil, row.source != ReceiptSource.bill, code == w.home.uppercased(),
               let p = KeeperFacts.power(now: w.now, context: w.context, currency: w.home) {
                let period = KeeperFacts.period(containing: w.now)
                if row.date >= period.start && row.date < period.end { powerBack = row.amount; powerLeft = p.left + row.amount }
            }
            let debts = IOUEngine.deleteCascade(of: row.id, context: w.context)
            let copy = KeeperCopy.deleteProposal(merchant: row.merchant, amount: row.amount, date: row.date, shop: shop,
                                                 shopAfter: shopAfter.map { (total: $0.0, visits: $0.1) }, dayAfter: dayAfter,
                                                 stamps: stamps, powerBack: powerBack, powerLeftAfter: powerLeft,
                                                 debts: debts, code: code, now: w.now, lang)
            plans[proposalID] = .singleDelete(plan, debts)      // 卡上印的连带名单记下来，按「好」时比（R1-4）
            return .proposal(makeProposal(proposalID, copy, kind: .delete(receiptID: id), utterance: utterance))

        case .setAmount:
            guard let newAmount = plan.newAmount else { return .say(EntryRefusalCopy.entryEdit(.amountUnreadable, lang: lang)) }
            var copy = KeeperCopy.amountProposal(merchant: row.merchant, from: row.amount, to: newAmount, date: row.date,
                                                 shop: row.entryKind == nil ? row.category : nil, code: code, lang)
            // 第三轮 S5 · RULINGS F9-64：别人付的那种，欠条跟着改成同一个数（按「好」走 `IOUEngine.changeMine`，见 `applySingle`）。
            // 卡上「跟着变」后面照实多印欠条那一两行；改不了的（比已还的小 / 已经结清 / 比一共大）照实说一句，不摆卡。
            if let share = IOUEngine.owedShare(of: row, context: w.context) {
                if let refusal = IOUEngine.mineChangeRefusal(share, to: abs(newAmount)) {
                    return .say(AssistantWriteToolsReceiptCopy.owedRefusal(refusal, amount: abs(newAmount), currency: share.currency, lang))
                }
                let owedLines = AssistantReceiptEditPlan.owedLines(share, to: abs(newAmount), lang: lang).map { KeeperLine(label: $0.label, value: $0.value) }
                copy.lines.insert(contentsOf: owedLines, at: min(2, copy.lines.count))
            }
            plans[proposalID] = .single(plan)
            return .proposal(makeProposal(proposalID, copy, kind: .edit(receiptID: id, patch: ReceiptPatch(amount: newAmount)),
                                          utterance: utterance))

        case .setWarranty:
            let copy = KeeperCopy.stickerProposal(merchant: row.merchant, amount: row.amount, date: row.date, sticker: .warranty,
                                                  warrantyUntil: plan.warrantyAfter, code: code, lang)
            plans[proposalID] = .single(plan)
            return .proposal(makeProposal(proposalID, copy,
                                          kind: .edit(receiptID: id, patch: ReceiptPatch(addStickers: [.warranty], warrantyUntil: plan.warrantyAfter)),
                                          utterance: utterance))

        case .claimShortfall, .settleWithRepayment:
            // 报销到账 / 门 A 收钱是钱庄（E3）的柜台；掌柜指路，⛔ 不在这里绕过 IOUEngine 写。
            return escalate(.elsewhere, .say(L("报销到账、收钱在钱庄里点那张欠条。", "Claims paid and money back are on the IOU in the Bank.", lang)))
        }
    }

    private func bulkProposal(_ plan: BulkEditPlan, request: LedgerEditRequest, utterance: String, _ w: World) -> KeeperOutcome {
        let lang = w.lang
        // X1 补漏（F5 收）：批量删的欠条名单换成 `IOUEngine.deleteCascade` 的同一个判据（一笔还款都没有的才跟着删，还过钱的留着），
        // 确认小票点名谁 / 多少钱（同 47 屏、聊天删除卡那两行）。1.0 的 `splitDebtCompanions` 是「没盖结清就删」，收过一部分的也会被删。
        var plan = plan
        var cascade = SplitDebtCascade()
        if request.action == .delete { (plan, cascade) = cascadeDeletion(plan, context: w.context) }
        let n = request.action == .delete ? (plan.approvedEntryIDs?.count ?? plan.matchedCount) : plan.matchedCount
        let what: (zh: String, en: String)
        switch request.action {
        case .recategorize:
            let target = request.targetCategory ?? ""
            what = ("换到\(KeeperCopy.shopLabel(ShopNaming.displayName(canonical: target, lang: "zh-Hans"), "zh-Hans"))",
                    "move to \(ShopNaming.displayName(canonical: target, lang: "en"))")
        case .delete:     what = ("删掉", "delete")
        case .setTaxTag:  what = request.targetTaxTag == false ? ("揭掉「税」", "remove the Tax sticker") : ("贴「税」", "add the Tax sticker")
        case .setSplit:   what = request.targetSplit == false ? ("揭掉「AA」", "remove the Split sticker") : ("贴「AA」", "add the Split sticker")
        case .settle:     what = ("结清", "settle")
        case .setKind:    what = ("改档位", "change the kind")
        case .setAccount: what = ("改卡", "change the card")
        }
        let samples = plan.samples.prefix(3).map {
            "\(KeeperCopy.shortDate($0.date, lang)) \($0.merchant) \(KeeperMoney.exact($0.amount, $0.currency))"
        }
        var copy = KeeperCopy.batchProposal(count: n, summaryZh: "\(what.zh) \(n) 张小票", summaryEn: "\(what.en.prefix(1).uppercased() + what.en.dropFirst()) · \(n == 1 ? "1 receipt" : "\(n) receipts")",
                                            samples: samples, lang)
        if !cascade.isEmpty {
            // 点名两行插在「后悔了」前面（同 `KeeperCopy.deleteProposal`）。
            copy.lines.insert(contentsOf: cascade.lines(lang: lang).map { KeeperLine(label: $0.k, value: $0.v) },
                              at: max(0, copy.lines.count - 1))
        }
        let proposalID = UUID()
        let token = UUID().uuidString
        let matched = Set(bulkRows(request, now: w.now, manager: w.manager).map(\.id))
        plans[proposalID] = .bulk(plan, request, matched: matched)
        return .proposal(makeProposal(proposalID, copy, kind: .batch(count: n, token: token), utterance: utterance))
    }

    private func makeProposal(_ id: UUID, _ copy: (zh: String, en: String, lines: [KeeperLine]),
                              kind: KeeperProposal.Kind, utterance: String) -> KeeperProposal {
        KeeperProposal(id: id, summaryZh: copy.zh, summaryEn: copy.en, consequences: copy.lines.map(\.joined),
                       kind: kind, lines: copy.lines, utterance: utterance)
    }

    // MARK: - 3d. 配

    private func configureReply(_ text: String, _ w: World) async throws -> KeeperOutcome {
        let lang = w.lang
        let allKeys = CapabilityKey.allCases.map(\.rawValue)
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys, runtime: w.runtime)
        if !options.isEmpty, options.allSatisfy({ KeeperRules.cutCapabilities.contains($0) }) {
            return escalate(.cutFeature, .say(KeeperCopy.cutFeature(lang)))
        }
        // 候选全都在同一处办（「每月房租 800」的几条全是固定账单）⇒ 不用等模型挑，直接指路。
        if let place = KeeperRules.elsewhere(forCandidates: options, text: text) {
            return escalate(.elsewhere, .say(KeeperCopy.elsewhere(place, lang)))
        }
        let key: String?
        if options.count == 1 { key = options[0] } else { key = try await modelIfReady().capability(text, allKeys: allKeys, runtime: w.runtime) }
        guard let key else { return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.settings, lang))) }
        if KeeperRules.cutCapabilities.contains(key) { return escalate(.cutFeature, .say(KeeperCopy.cutFeature(lang))) }
        // W1a：设电力 / 撤电力（总预算）联网时只认 v7Reply 那一步的精确句式；走到模型「配」这一跳的都不是精确句式 ⇒ 不接，交工具循环。
        if cloud, key == "budgetSet" || key == "budgetClear" { return cloudRuleOff(lang) }
        // 第四轮 W1b（没联网）：模型「配」那一跳落到设 / 撤电力的，也照 v7Reply 那两条把关 —— 点了店 ⇒ 这家店的额度；电力不是主语 ⇒ 当一笔开销记。
        if key == "budgetSet" || key == "budgetClear" {
            if let shop = KeeperRules.powerWordNamesShop(text, shops: w.shops) { return budgetAsLimit(shop: shop, text: text, w) }
            if KeeperRules.powerIsNotTheSubject(text) { return try await logReply(text, w) }
        }
        switch key {
        case "budgetSet":
            guard let amount = KeeperRules.singleAmount(text), amount > 0 else {
                return .followUp(question: L("这个月电力定多少？", "How much power this month?", lang),
                                 chips: [1000.0, 1200, 1500].map { L("这个月电力 \(KeeperMoney.plain($0))", "power \(KeeperMoney.plain($0)) this month", lang) })
            }
            return powerProposal(amount: amount, utterance: text, w)
        case "budgetClear":
            let current = KeeperFacts.power(now: w.now, context: w.context, currency: w.home)
            guard current != nil else { return .say(KeeperCopy.noPower(lang)) }
            return removePowerProposal(current: current, utterance: text, w)
        case "ruleUpsert":
            if let rule = KeeperRules.ruleCommand(text, shops: w.shops) {
                return ruleProposal(merchant: rule.merchant, shop: rule.shop, utterance: text)
            }
            return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.rules, lang)))
        default:
            if let place = KeeperRules.elsewhere(forCapability: key) { return escalate(.elsewhere, .say(KeeperCopy.elsewhere(place, lang))) }
            return escalate(.elsewhere, .say(KeeperCopy.elsewhere(.settings, lang)))
        }
    }

    // MARK: - 提案们

    private func powerProposal(amount: Double, utterance: String, _ w: World) -> KeeperOutcome {
        let current = KeeperFacts.power(now: w.now, context: w.context, currency: w.home)
        let p = KeeperFacts.period(containing: w.now)
        let spent = current?.spent ?? KeeperFacts.sum(
            KeeperFacts.shopReceipts(from: p.start, to: min(p.end, KeeperFacts.endOfToday(w.now)), currency: w.home, context: w.context)
                .filter { $0.source != ReceiptSource.bill }, currency: w.home)
        let copy = KeeperCopy.powerProposal(amount: amount, current: current, spent: spent, daysLeft: p.daysLeftAfterToday,
                                            previousAmount: current?.amount, code: w.home, w.lang)
        let proposalID = UUID()
        plans[proposalID] = .power(current?.amount)            // 卡上「从 A 到 B」的 A（R1-11）
        return .proposal(makeProposal(proposalID, copy, kind: .setPower(amount), utterance: utterance))
    }

    private func removePowerProposal(current: KeeperFacts.Power?, utterance: String, _ w: World) -> KeeperOutcome {
        let copy = KeeperCopy.removePowerProposal(current: current, code: w.home, w.lang)
        let proposalID = UUID()
        plans[proposalID] = .power(current?.amount)
        return .proposal(makeProposal(proposalID, copy, kind: .removePower, utterance: utterance))
    }

    private func limitProposal(shop: String, amount: Double?, utterance: String, _ w: World) -> KeeperOutcome {
        let facts = KeeperFacts.shopMonth(shopName: shop, currency: w.home, now: w.now, context: w.context)
        let proposalID = UUID()
        if let amount {
            let copy = KeeperCopy.limitProposal(shop: shop, amount: amount, facts: facts, code: w.home, w.lang)
            plans[proposalID] = .limit(shop: shop, before: facts.limit)     // 卡上「从 A 到 B」的 A（R1-11）
            return .proposal(makeProposal(proposalID, copy, kind: .setLimit(shop: shop, amount: amount), utterance: utterance))
        }
        guard facts.limit != nil else {
            return .say(L("\(KeeperCopy.shopLabel(w.display(shop), w.lang))本来就没定额度。", "\(w.display(shop)) has no limit anyway.", w.lang))
        }
        let copy = KeeperCopy.removeLimitProposal(shop: shop, facts: facts, code: w.home, w.lang)
        plans[proposalID] = .limit(shop: shop, before: facts.limit)
        return .proposal(makeProposal(proposalID, copy, kind: .removeLimit(shop: shop), utterance: utterance))
    }

    private func ruleProposal(merchant: String, shop: String, utterance: String) -> KeeperOutcome {
        let copy = KeeperCopy.ruleProposal(merchant: merchant, shop: shop, langProvider())
        return .proposal(makeProposal(UUID(), copy, kind: .rule(merchant: merchant, shop: shop), utterance: utterance))
    }

    /// 今天到日子的「先问我」账单里，被这句话点名的那一张（商户名 / 备注里的叫法 / 商户名的第一个词）。
    private func dueBill(mentionedIn text: String, _ w: World) -> RecurringTemplate? {
        let lowered = text.lowercased()
        return w.templates.first { t in
            guard t.isActive, t.askFirst, t.entryKind == nil, t.nextDueDate <= w.now else { return false }
            var names = [t.merchant]
            if let note = t.note { names.append(note) }
            if let first = t.merchant.split(separator: " ").first, first.count >= 3 { names.append(String(first)) }
            return names.contains { !$0.isEmpty && lowered.contains($0.lowercased()) }
        }
    }

    private func dueBillProposal(_ bill: RecurringTemplate, amount: Double, utterance: String, _ w: World) -> KeeperOutcome {
        let next = StreetClock.calendar.date(byAdding: .month, value: 1, to: bill.nextDueDate)
        let copy = KeeperCopy.dueBillProposal(name: bill.merchant, label: bill.note, amount: amount, last: bill.amount,
                                              shop: bill.categoryName, next: next, code: bill.currency, w.lang)
        return .proposal(makeProposal(UUID(), copy, kind: .postDueBill(name: bill.merchant, amount: amount), utterance: utterance))
    }

    private func stickerProposal(_ sticker: Sticker, utterance: String, _ w: World) -> KeeperOutcome {
        let lang = w.lang
        guard sticker != .refund else {
            return .say(L("退款在那张小票上改金额。", "Refunds: change the amount on that receipt.", lang))
        }
        guard let id = recentReceiptID, let row = w.manager.transaction(id: id) else {
            return .say(KeeperCopy.noLastReceipt(lang))
        }
        // 保修默认年限与界面同一份（买的那天 + 1 年，`StickerEngine.defaultWarrantyYears`；fix10 前这里是 2 年）。
        let until = sticker == .warranty ? StickerEngine.defaultWarrantyUntil(boughtOn: row.date) : nil
        let copy = KeeperCopy.stickerProposal(merchant: row.merchant, amount: row.amount, date: row.date, sticker: sticker,
                                              warrantyUntil: until, code: row.currencyCode, lang)
        return .proposal(makeProposal(UUID(), copy, kind: .sticker(receiptID: id, add: sticker), utterance: utterance))
    }

    /// 「洗衣机保两年」：账本里最近一张提到洗衣机的小票 → 贴「保」的确认小票；没有就当一笔新的，问多少钱。
    private func warrantyReply(years: Int, text: String, _ w: World) -> KeeperOutcome {
        let subject = KeeperRules.warrantySubject(text)
        if let subject {
            let key = subject.lowercased()
            let rows = ((try? w.context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? [])
                .filter { $0.entryKind == nil && $0.amount > 0 && $0.date < KeeperFacts.endOfToday(w.now) }
            if let row = rows.first(where: { $0.merchant.lowercased().contains(key) || ($0.note ?? "").lowercased().contains(key) }) {
                let until = StreetClock.calendar.date(byAdding: .year, value: years, to: row.date)
                let copy = KeeperCopy.stickerProposal(merchant: row.merchant, amount: row.amount, date: row.date, sticker: .warranty,
                                                      warrantyUntil: until, code: row.currencyCode, w.lang)
                return .proposal(makeProposal(UUID(), copy,
                                              kind: .edit(receiptID: row.id, patch: ReceiptPatch(addStickers: [.warranty], warrantyUntil: until)),
                                              utterance: text))
            }
        }
        let until = StreetClock.calendar.date(byAdding: .year, value: years, to: w.now)
        let draft = ReceiptDraft(merchant: subject, currencyCode: w.home, date: w.now, stickers: [.warranty], warrantyUntil: until)
        hold(.amount(draft: draft, utterance: text), w.now)
        return askBack(.followUp(question: subject.map { L("\($0)多少钱？", "How much was the \($0)?", w.lang) } ?? KeeperCopy.howMuch(w.lang),
                                 chips: []))
    }

    // MARK: - F5：撤销 / 收摊 / 改日子 · 备注 · 换店（规格 §9 第 5 步；契约 §2.18）
    // 都只摆确认小票（⛔ 不写库），按「好」才在 `apply` 里写；写入走带校验的那几个函数。

    /// 「撤销」：回执里最近一条结构上还能撤的（撤过的、不可撤的、「撤销了 …」跳过）。没有就照实说。
    /// FX-E：它撤不干净（之后又改过、欠条收过钱）⇒ 直接说判定那句原因，不摆卡；⛔ 不跳到更早的一条 —— 用户说「撤销」指的是最近那件事，
    /// 悄悄撤一条更早的、不相干的改动是错的（与 `propose_undo(last)` 同一个口径）。
    private func undoProposal(utterance: String, _ w: World) -> KeeperOutcome {
        guard let record = HistoryEngine.recent(limit: 200, context: w.context).first(where: HistoryEngine.canUndo) else {
            return .say(KeeperCopy.nothingToUndo(w.lang))
        }
        if let refusal = HistoryEngine.undoRefusal(record, context: w.context) { return .say(refusal.text(w.lang)) }
        let copy = KeeperCopy.undoProposal(title: (record.titleZh, record.titleEn), at: record.at,
                                           actor: record.changeActor, now: w.now, w.lang)
        return .proposal(makeProposal(UUID(), copy, kind: .undo(recordID: record.id), utterance: utterance))
    }

    /// 「帮我收摊」（没点名日子）：`DayCloseEngine.defaultCloseDayKey` —— 22:00–24:00 = 今天（同街区大钮）；0:00–22:00 昨天还没收
    /// = 先摆「补收摊 · 昨天」，昨天收过了才是今天（F1-3）。「今天收摊」= 今天；「把昨天的补收了」= 往前一天。收过了 / 还没到照实说。
    /// 卡上的张数与合计 = `PeriodEngine.spendingReceipts` 同一份口径（日结单上印的就是它）。
    private func closeDayProposal(daysBack: Int, saidDay: Bool, utterance: String, _ w: World) -> KeeperOutcome {
        let cal = StreetClock.calendar
        let today = StreetClock.dayKey(w.now)
        let dayKey: String
        if daysBack == 0, !saidDay {
            dayKey = DayCloseEngine.defaultCloseDayKey(env: periodEnv(w.now), context: w.context)
        } else {
            guard let todayStart = StreetClock.date(fromDayKey: today),
                  let back = cal.date(byAdding: .day, value: -daysBack, to: todayStart) else { return .say(KeeperCopy.paperJam(w.lang)) }
            dayKey = StreetClock.dayKey(back)
        }
        return closeDayProposal(dayKey: dayKey, utterance: utterance, w)
    }

    /// 收那一天（W1b 拆出来：句子点名的那一天也走这里）：收过了 / 还没到照实说，能收就摆确认小票。
    private func closeDayProposal(dayKey: String, utterance: String, _ w: World) -> KeeperOutcome {
        let cal = StreetClock.calendar
        let today = StreetClock.dayKey(w.now)
        guard let day = StreetClock.date(fromDayKey: dayKey) else { return .say(KeeperCopy.paperJam(w.lang)) }
        if DayCloseEngine.dayClose(dayKey: dayKey, context: w.context) != nil { return .say(KeeperCopy.alreadyClosed(day, w.lang)) }
        guard DayCloseEngine.canClose(dayKey: dayKey, env: periodEnv(w.now), context: w.context) else {
            return .say(KeeperCopy.cannotClose(w.lang))
        }
        let end = cal.date(byAdding: .day, value: 1, to: day) ?? day
        let rows = PeriodEngine.spendingReceipts(from: day, to: end, context: w.context)
        let money = PeriodEngine.totalsText(PeriodEngine.totalsByCurrency(rows, first: w.home), fallbackCurrency: w.home)
        let copy = KeeperCopy.closeDayProposal(day: day, late: dayKey < today, count: rows.count, money: money, w.lang)
        return .proposal(makeProposal(UUID(), copy, kind: .closeDay(dayKey: dayKey), utterance: utterance))
    }

    /// 收摊用的环境：现在 = 引擎的钟（单测钉死），其余照设置。
    private func periodEnv(_ now: Date) -> PeriodEngine.Env {
        var env = PeriodEngine.Env.current
        env.now = now
        return env
    }

    /// 「刚才那笔是昨天的 / 备注写上 … / 换到吃饭」：指的是最近记的那一张（`lastReceiptID`，同「刚才那笔改成 30」）。
    /// 摆卡之前先按写入函数的判据查一遍（日子不在未来、值真的变了、店在且开着、钱庄的行不换店），不过的直接说一句、不摆卡。
    private func patchProposal(_ patch: ReceiptPatch, utterance: String, _ w: World) -> KeeperOutcome {
        let lang = w.lang
        guard let id = recentReceiptID, let row = w.manager.transaction(id: id) else {
            return .say(KeeperCopy.noLastReceipt(lang))
        }
        let code = row.currencyCode
        let merchant = row.merchant.isEmpty ? w.display(row.category) : row.merchant
        var final = patch
        let copy: (zh: String, en: String, lines: [KeeperLine])
        if let day = patch.date {
            // 只换那一天，时分照旧。
            let cal = StreetClock.calendar
            var c = cal.dateComponents([.year, .month, .day], from: day)
            let t = cal.dateComponents([.hour, .minute, .second], from: row.date)
            c.hour = t.hour
            c.minute = t.minute
            c.second = t.second
            let moved = cal.date(from: c) ?? day
            guard moved < KeeperFacts.endOfToday(w.now) else { return askBack(.say(KeeperCopy.futureDate(lang))) }
            guard StreetClock.dayKey(moved) != StreetClock.dayKey(row.date) else { return .say(KeeperCopy.sameDay(lang)) }
            final = ReceiptPatch(date: moved)
            copy = KeeperCopy.dateProposal(merchant: merchant, amount: row.amount, code: code, from: row.date, to: moved, lang)
        } else if let note = patch.note {
            let new = TransactionManager.normalizedNote(note)
            let old = TransactionManager.normalizedNote(row.note)
            guard new != old else { return .say(KeeperCopy.sameNote(lang)) }
            final = ReceiptPatch(note: new ?? "")
            copy = KeeperCopy.noteProposal(merchant: merchant, amount: row.amount, code: code, from: old, to: new, lang)
        } else if let name = patch.shopName {
            guard ReceiptRules.isShopReceipt(row) else { return .say(KeeperCopy.bankRowStaysInBank(lang)) }
            guard let shop = ShopNaming.resolve(name, context: w.context) else { return .say(KeeperCopy.noSuchShop(lang)) }
            guard !shop.isClosed else { return .say(KeeperCopy.shopClosed(shop.name, lang)) }
            guard !ReceiptRules.sameShop(row.category, shop.name) else { return .say(KeeperCopy.sameShop(row.category, lang)) }
            final = ReceiptPatch(shopName: shop.name)
            copy = KeeperCopy.shopProposal(merchant: merchant, amount: row.amount, code: code, from: row.category, to: shop.name, lang)
        } else {
            return .say(KeeperCopy.paperJam(lang))
        }
        let proposalID = UUID()
        plans[proposalID] = .patch(TransactionSnapshot(row))
        return .proposal(makeProposal(proposalID, copy, kind: .edit(receiptID: id, patch: final), utterance: utterance))
    }

    // MARK: - apply（按「好」才写）

    func apply(_ proposal: KeeperProposal, context: ModelContext) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        let detail = KeeperCopy.historyDetail(utterance: proposal.utterance)
        defer { plans[proposal.id] = nil }
        try checkUnchanged(proposal, context: context)
        switch proposal.kind {
        case .setPower(let amount):
            return annotate(try actions.setPower(amount, context: context), detail, context)
        case .removePower:
            return annotate(try actions.removePower(context: context), detail, context)
        case .setLimit(let shop, let amount):
            return annotate(try actions.setLimit(shop: shop, amount: amount, context: context), detail, context)
        case .removeLimit(let shop):
            return annotate(try actions.setLimit(shop: shop, amount: nil, context: context), detail, context)
        case .postDueBill(let name, let amount):
            return annotate(try actions.postDueBill(name: name, amount: amount, context: context), detail, context)
        case .rule(let merchant, let shop):
            return try applyRule(merchant: merchant, shop: shop, proposal: proposal, manager: manager, context: context)
        case .delete, .edit:
            if case .single(let plan)? = plans[proposal.id] {
                return try applySingle(plan, proposal: proposal, manager: manager, context: context)
            }
            if case .singleDelete(let plan, _)? = plans[proposal.id] {
                return try applySingle(plan, proposal: proposal, manager: manager, context: context)
            }
            if case .patch(let snapshot)? = plans[proposal.id], case .edit(let id, let patch) = proposal.kind {
                return try applyReceiptEdit(patch, to: id, snapshot: snapshot, proposal: proposal, manager: manager, context: context)
            }
            if case .edit(let id, let patch) = proposal.kind {
                return try applyPatch(patch, to: id, proposal: proposal, manager: manager, context: context)
            }
            throw EntryEditRefusal.entryGone
        case .sticker(let id, let sticker):
            // 保修默认买的那天 + 1 年（与界面同一份；fix10 前这里是 2 年）。
            return try applyPatch(ReceiptPatch(addStickers: [sticker],
                                               warrantyUntil: sticker == .warranty ? manager.transaction(id: id).map {
                                                   StickerEngine.defaultWarrantyUntil(boughtOn: $0.date) } : nil),
                                  to: id, proposal: proposal, manager: manager, context: context)
        case .batch:
            guard case .bulk(let plan, let request, _)? = plans[proposal.id] else { throw BulkLedgerRefusal.invalidRequest }
            return try applyBulk(plan, request: request, proposal: proposal, manager: manager, context: context)
        case .undo(let recordID):
            // 同 52 屏那一行的执行器；撤销本身也记一条回执（掌柜做的，它自己不能再撤）。
            guard let record = HistoryEngine.record(id: recordID, context: context) else { throw HistoryEngine.UndoError.notUndoable }
            let undone = try HistoryEngine.undo(record, actor: .keeper, context: context)
            StreetEvents.post(.historyChanged, context: context)
            return annotate(undone, detail, context)
        case .closeDay(let dayKey):
            // 同 `StreetActions.closeDay` 的写入（日结单 + 封 + 回执）；日结单覆盖层（04）由会话编排在按「好」之后摆。
            let (slip, _) = try DayCloseEngine.close(dayKey: dayKey, actor: .keeper, env: periodEnv(clock()), context: context)
            guard let record = HistoryEngine.recent(limit: 0, context: context).first(where: { $0.entityIDs.contains(slip.id) }) else {
                throw KeeperRecordMissing()
            }
            return annotate(record, detail, context)
        }
    }

    /// FX-A（R1-4 / R1-11）：按「好」那一刻，卡上印的东西还是不是那个样子 —— 与 C1 / C2 的新路、`propose_receipt_edit` 同一个落点：
    /// 不一样 ⇒ 抛 `AssistantPreviewFailure(changedAfterPreview: true)`（卡收成「没办成 · 小票在预览之后变了」），⛔ 不硬写、不重试。
    /// · 删 AA 小票：连带欠条名单重算，与卡上印的（`deleteCascade`，含谁还过多少）不一样就不删 —— 摆着的时候有人还了 / 撤了一笔还款都算；
    /// · 电力 / 额度：「从 A 到 B」的 A 变了（别处改过）就不写；
    /// · 非删除的批量：同一个筛选重筛一遍，圈到的小票与摆卡时不一样（摆卡后新记了同名的、或有一张不在了）就不改。
    ///   （删除的批量照旧：按「好」时与卡上批准的那批取交集，只会少删、不会多删 —— X1 ⑤-1。）
    private func checkUnchanged(_ proposal: KeeperProposal, context: ModelContext) throws {
        let lang = langProvider()
        let changed = AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        switch plans[proposal.id] {
        case .singleDelete(let plan, let debts)?:
            guard let id = plan.entryID else { return }
            if IOUEngine.deleteCascade(of: id, context: context) != debts { throw changed }
        case .power(let before)?:
            let home = StreetSettings.homeCurrency
            if KeeperFacts.power(now: clock(), context: context, currency: home)?.amount != before { throw changed }
        case .limit(let shop, let before)?:
            let facts = KeeperFacts.shopMonth(shopName: shop, currency: StreetSettings.homeCurrency, now: clock(), context: context)
            if facts.limit != before { throw changed }
        case .bulk(_, let request, let matched)? where request.action != .delete:
            let now = Set(bulkRows(request, now: clock(), manager: TransactionManager(context: context)).map(\.id))
            if now != matched { throw changed }
        default:
            return
        }
    }

    /// F5：改日子 / 备注 / 换店按「好」：先比对摆卡那一刻的样子（变了 / 不在了 ⇒ 不写），再过 fix10 的 `keeperCheck`（日子不在未来、
    /// 店在且开着），然后走带校验的 `ReceiptWriter.editTime / editNote / editShop`（规格 §9 第 5 步、§10 第 3 条；⛔ 不走 `keeperApply`）。
    /// 那几个函数把回执记成「我做的」：改成掌柜做的，小字没有的补「掌柜 ·「你那句话」」（同 `propose_receipt_edit`）。
    private func applyReceiptEdit(_ patch: ReceiptPatch, to id: UUID, snapshot: TransactionSnapshot, proposal: KeeperProposal,
                                  manager: TransactionManager, context: ModelContext) throws -> ChangeRecord {
        let lang = langProvider()
        guard let row = manager.transaction(id: id) else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.receiptGone(lang), changedAfterPreview: true)
        }
        guard TransactionSnapshot(row) == snapshot else {
            throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
        }
        let shop = try manager.keeperCheck(patch, for: row, now: clock())
        var records: [ChangeRecord] = []
        do {
            if let date = patch.date, let r = try ReceiptWriter.editTime(row, to: date, context: context) { records.append(r) }
            if let note = patch.note, let r = try ReceiptWriter.editNote(row, to: note.isEmpty ? nil : note, context: context) {
                records.append(r)
            }
            if let shop { records += try ReceiptWriter.editShop(row, to: shop, remember: false, context: context) }
        } catch {
            for r in records.reversed() where HistoryEngine.canUndo(r) { _ = try? HistoryEngine.undo(r, actor: .keeper, context: context) }
            throw error
        }
        guard let first = records.first else { throw AssistantPreviewFailure(AssistantPreviewCopy.notWritten(lang)) }
        let said = KeeperCopy.historyDetail(utterance: proposal.utterance)
        for r in records {
            r.actor = ChangeActor.keeper.rawValue
            if r.detailZh == nil, r.detailEn == nil {
                r.detailZh = said.zh
                r.detailEn = said.en
            }
        }
        try? context.save()
        StreetEvents.post(.historyChanged, context: context)
        return first
    }

    /// 别的引擎记的回执补上「掌柜 · 你当时那句话」（52 屏）。
    private func annotate(_ record: ChangeRecord, _ detail: (zh: String, en: String), _ context: ModelContext) -> ChangeRecord {
        if record.detailZh == nil, record.detailEn == nil {
            record.detailZh = detail.zh
            record.detailEn = detail.en
            try? context.save()
        }
        return record
    }

    /// 「以后星巴克都记到咖啡」按「好」：走 v7 的 `RulesEngine.set`（fix10 · 规格 §10 第 7 条；原来走 1.0 的 `manager.upsertRule`，
    /// 自己拍快照、自己记回执）。同商家按归一化判、重复行一起收、撤销载荷由它出；你定的（`userDefined: true`）。
    /// 确认小票上写着「以前的 · 不搬」（`KeeperCopy.ruleProposal`）⇒ `moveHistory: false`。
    /// 回执的小字换成「掌柜 · 你当时那句话」（52 屏，与掌柜别的回执一致）。
    private func applyRule(merchant: String, shop: String, proposal: KeeperProposal,
                           manager: TransactionManager, context: ModelContext) throws -> ChangeRecord {
        let record = try RulesEngine.set(merchant: merchant, shopName: shop, userDefined: true, moveHistory: false,
                                         actor: .keeper, context: context)
        let detail = KeeperCopy.historyDetail(utterance: proposal.utterance)
        record.detailZh = detail.zh
        record.detailEn = detail.en
        try? context.save()
        StreetEvents.post(.historyChanged, context: context)
        return record
    }

    /// 单笔：先拍下这一行（和 AA 欠条伴行），1.0 落库，再按拍下的样子写逆操作。
    private func applySingle(_ plan: SingleEntryPlan, proposal: KeeperProposal,
                             manager: TransactionManager, context: ModelContext) throws -> ChangeRecord {
        guard let id = plan.entryID, let row = manager.transaction(id: id) else { throw EntryEditRefusal.entryGone }
        // 第三轮 S5 · RULINGS F9-64：别人付的那种改金额 = 店里那张和欠条一起改（1.0 的单笔改只动这一行）。
        // 按「好」这一刻再判一遍（摆着的时候还了一笔、比已还的小了 ⇒ 引擎照实拒，不硬写）。
        if plan.action == .setAmount, let newAmount = plan.newAmount, IOUEngine.owedShare(of: row, context: context) != nil {
            let record = try IOUEngine.changeMine(of: id, to: abs(newAmount), context: context, actor: .keeper, now: clock())
            StreetEvents.post(.historyChanged, context: context)   // 同 `recordWrite` 的收尾
            return record
        }
        // 第四轮 W11（RULINGS H5-108 · W11 设计页 §1.5-e）：指到钱庄的行时不再走 1.0 的单笔改直接写 —— 进账 / 还款 / 存取走 14 页同一个函数
        // （`ReceiptWriter`：比欠的多、目标变负照实拒；还清的欠条改小 / 删还款重新挂回；存钱改小摘「存到了」；删工资只删工资），
        // 欠条本身走欠条那一页同一个函数（`IOUEngine.editIOU / deleteIOU`，⑤ 同口径）。按「好」这一刻判，拒了照实抛、一个字节不写。
        if plan.action == .setAmount || plan.action == .deleteOne,
           AssistantReceiptEditPlan.isEditableBankRow(row) || ReceiptRules.opensIOUSheet(row) {
            let record: ChangeRecord
            if ReceiptRules.opensIOUSheet(row) {
                record = plan.action == .deleteOne ? try IOUEngine.deleteIOU(id, context: context, actor: .keeper)
                    : try IOUEngine.editIOU(id, amount: abs(plan.newAmount ?? 0), context: context, actor: .keeper, now: clock())
            } else if plan.action == .deleteOne {
                record = try ReceiptWriter.delete(row, context: context)
            } else {
                guard let r = try ReceiptWriter.editAmount(row, to: abs(plan.newAmount ?? 0), context: context) else {
                    throw EntryEditRefusal.amountOutOfRange
                }
                record = r
            }
            AssistantReceiptEditPlan.markKeeper([record], utterance: proposal.utterance, context: context)
            return record
        }
        // 删 AA 小票连带的欠条 = 与 `ReceiptWriter.delete` 同一个判据（X1：一笔还款都没有的才删，还过钱的留着）。
        // 1.0 的名单是「没盖结清就删」，收了一部分的也会被删、还款行落单 ⇒ 换成按「好」这一刻算的 `removedIDs`
        // （都没盖结清，1.0 `applySingleEntry` 的「批准 ∩ 未结清」原样放行这几张）。
        var plan = plan
        var debtSuffix: (zh: String, en: String)?
        if plan.action == .deleteOne {
            let cascade = IOUEngine.deleteCascade(of: id, context: context)
            plan.splitDebtIDs = cascade.removedIDs
            debtSuffix = cascade.recordSuffix
        }
        var touched = [row]
        if plan.action == .deleteOne { touched += plan.splitDebtIDs.compactMap { manager.transaction(id: $0) } }
        let before = touched.map(TransactionSnapshot.init)
        let title = singleTitle(plan, row: row)
        let deleting = plan.action == .deleteOne ? touched.map(\.id) : []
        let awardIDs = announceDeletes(deleting, context: context)
        do {
            try manager.applySingleEntry(plan, lang: AppLanguage.current, now: clock())
        } catch {
            reinstateAwards(awardIDs, context: context)
            throw error
        }
        return try recordWrite(before: before, awardIDs: awardIDs, announced: Set(deleting),
                               kind: plan.action == .deleteOne ? .deleteReceipt : (plan.action == .setWarranty ? .addSticker : .editAmount),
                               title: title, proposal: proposal, detailSuffix: debtSuffix, context: context)
    }

    private func singleTitle(_ plan: SingleEntryPlan, row: Transaction) -> (zh: String, en: String) {
        let a = KeeperMoney.exact(row.amount, row.currencyCode)
        switch plan.action {
        case .deleteOne:  return ("删了 \(row.merchant) \(a)", "Deleted \(row.merchant) \(a)")
        case .setAmount:
            let to = KeeperMoney.exact(plan.newAmount ?? row.amount, row.currencyCode)
            return ("改了 \(row.merchant) \(a) → \(to)", "Changed \(row.merchant) \(a) → \(to)")
        case .setWarranty: return ("贴了「保」· \(row.merchant)", "Warranty sticker · \(row.merchant)")
        case .claimShortfall, .settleWithRepayment: return ("改了 \(row.merchant)", "Changed \(row.merchant)")
        }
    }

    /// 给一张小票打补丁（贴纸 / 保修 / 金额 / 日子 / 备注 / 换店），走 `TransactionManager`。
    private func applyPatch(_ patch: ReceiptPatch, to id: UUID, proposal: KeeperProposal,
                            manager: TransactionManager, context: ModelContext) throws -> ChangeRecord {
        guard let row = manager.transaction(id: id) else { throw EntryEditRefusal.entryGone }
        let before = [TransactionSnapshot(row)]
        try manager.keeperApply(patch, to: row, now: clock())
        let names = patch.addStickers.map { $0.label(lang: "zh-Hans") }.sorted().joined(separator: "」「")
        let namesEn = patch.addStickers.map { $0.label(lang: "en") }.sorted().joined(separator: ", ")
        let title: (zh: String, en: String) = patch.addStickers.isEmpty
            ? ("改了 \(row.merchant)", "Changed \(row.merchant)")
            : ("贴了「\(names)」· \(row.merchant)", "\(namesEn) sticker · \(row.merchant)")
        return try recordWrite(before: before, awardIDs: [], announced: [],
                               kind: patch.addStickers.isEmpty ? .editAmount : .addSticker,
                               title: title, proposal: proposal, context: context)
    }

    /// 批量：先拍下这次筛选圈到的全部行（与 `bulkEditPlan` 同一份时段 + `LedgerRowMatcher`），1.0 落库，再按拍下的样子写逆操作。
    private func applyBulk(_ plan: BulkEditPlan, request: LedgerEditRequest, proposal: KeeperProposal,
                           manager: TransactionManager, context: ModelContext) throws -> ChangeRecord {
        let now = clock()
        var rows = bulkRows(request, now: now, manager: manager)
        var deleting: [UUID] = []
        var confirmed = plan
        if request.action == .delete {
            // 删除集合 = 预览里批准的那批（已按 `deleteCascade` 收过：还过钱的欠条不在里面）∩ 这一刻再算一遍的名单
            // （摆着的时候有人还了一笔 ⇒ 只会多留、不会多删；X1 ⑤-1 同口径）。1.0 落库时再与重筛结果取交集。
            let original = Set(plan.approvedEntryIDs ?? rows.map(\.id))
            let fresh = cascadeDeletion(plan, context: context).plan.approvedEntryIDs ?? []
            let approved = fresh.filter { original.contains($0) }
            confirmed.approvedEntryIDs = approved
            let keep = Set(approved)
            let matched = Set(rows.map(\.id))
            rows = rows.filter { keep.contains($0.id) }
            rows += approved.filter { !matched.contains($0) }.compactMap { manager.transaction(id: $0) }
            deleting = rows.map(\.id)
        }
        let before = rows.map(TransactionSnapshot.init)
        let awardIDs = announceDeletes(deleting, context: context)
        do {
            _ = try manager.applyBulkEdit(request, now: now, calendar: StreetClock.calendar, startDay: StreetSettings.billingDay,
                                          wholeLedgerConfirmed: true, confirmedPlan: confirmed)
        } catch {
            reinstateAwards(awardIDs, context: context)
            throw error
        }
        let kind: ChangeKind
        switch request.action {
        case .delete: kind = .deleteReceipt
        case .setTaxTag, .setSplit: kind = (request.targetTaxTag == false || request.targetSplit == false) ? .removeSticker : .addSticker
        case .settle: kind = .settleIOU
        case .recategorize, .setKind, .setAccount: kind = .editShop
        }
        return try recordWrite(before: before, awardIDs: awardIDs, announced: Set(deleting), kind: kind,
                               title: (proposal.summaryZh, proposal.summaryEn), proposal: proposal, context: context)
    }

    /// 这次筛选圈到的全部行（与 `bulkEditPlan` 同一份时段 + `LedgerRowMatcher`）。摆卡时记一份、按「好」时再筛一遍比（R1-11）。
    private func bulkRows(_ request: LedgerEditRequest, now: Date, manager: TransactionManager) -> [Transaction] {
        let range = LedgerPeriodResolver.range(request.period, now: now, calendar: StreetClock.calendar, startDay: StreetSettings.billingDay)
        let matcher = LedgerRowMatcher(category: request.category, currency: nil, merchant: request.merchant, kind: request.kind,
                                       settleState: nil, account: request.account, accountIsEmpty: request.accountIsEmpty,
                                       amountAbove: request.amountAbove, amountBelow: request.amountBelow, merchantWholeWord: true)
        return manager.rangeTransactions(from: range?.start ?? .distantPast, to: range?.end ?? .distantFuture).filter {
            matcher.matches(merchant: $0.merchant, category: $0.category, currency: $0.currencyCode, amount: $0.amount,
                            entryKind: $0.entryKind, settledAt: $0.settledAt, accountName: $0.accountName)
        }
    }

    /// X1：批量删要带走的欠条 = 这次圈到的每张 AA 小票各自的 `IOUEngine.deleteCascade(of:).removedIDs`（与 `ReceiptWriter.delete`、
    /// 47 屏、单笔老路同一个判据）。指回同一批里某张小票的借贷行算伴行，交给判据决定删不删；其余（小票本身、筛选直接圈到的欠条）照旧。
    private func cascadeDeletion(_ plan: BulkEditPlan, context: ModelContext) -> (plan: BulkEditPlan, cascade: SplitDebtCascade) {
        guard let approved = plan.approvedEntryIDs else { return (plan, SplitDebtCascade()) }
        let manager = TransactionManager(context: context)
        let ids = Set(approved)
        let rows = approved.compactMap { manager.transaction(id: $0) }
        let base = rows.filter { row in
            !(row.entryKind == LedgerEntryKind.loanOut.rawValue && (row.splitSourceID.map { ids.contains($0) } ?? false))
        }
        var cascade = SplitDebtCascade()
        for row in base {
            let one = IOUEngine.deleteCascade(of: row.id, context: context)
            cascade.removed += one.removed
            cascade.kept += one.kept
        }
        var out = plan
        out.approvedEntryIDs = base.map(\.id) + cascade.removedIDs
        return (out, cascade)
    }

    /// 写入姿势（总控 11-09）：删小票之前先取它们身上的章 / 封 id（`KeeperActions.activeAwardIDs`，总控注入 StampEngine 的），
    /// 再 `post(.receiptDeleted)` —— 章由 StampEngine 监听收；回执的 awardIDs 带着它们，撤销时一起回来。
    private func announceDeletes(_ ids: [UUID], context: ModelContext) -> [UUID] {
        guard !ids.isEmpty else { return [] }
        var awards: [UUID] = []
        for id in ids { awards += actions.activeAwardIDs(for: id, context: context) }
        for id in ids { StreetEvents.post(.receiptDeleted(id: id), context: context) }
        return awards
    }

    /// 删到一半失败了（库写不进去）：先前已经让 StampEngine 收掉的章，小票还在的放回去。
    private func reinstateAwards(_ ids: [UUID], context: ModelContext) {
        guard !ids.isEmpty else { return }
        let manager = TransactionManager(context: context)
        let wanted = Set(ids)
        let awards = ((try? context.fetch(FetchDescriptor<Award>())) ?? []).filter { wanted.contains($0.id) }
        for award in awards where award.revokedAt != nil {
            if let source = award.sourceID, manager.transaction(id: source) != nil { award.revokedAt = nil }
        }
        try? context.save()
        StreetEvents.post(.awardsChanged, context: context)
    }

    /// 写完之后对照拍下的样子：还在、变了的 ⇒ `patchTransaction(before:)`；不在了的 ⇒ `restoreTransaction` + 它们的章跟着回来
    /// （`restoreAwards`，同时也进回执的 awardIDs）。改了的发 `receiptPatched`；删了而事先没打过招呼的补发 `receiptDeleted`。
    /// 最后记回执（掌柜做的，带你当时那句话）。
    private func recordWrite(before: [TransactionSnapshot], awardIDs: [UUID], announced: Set<UUID>, kind: ChangeKind,
                             title: (zh: String, en: String), proposal: KeeperProposal,
                             detailSuffix: (zh: String, en: String)? = nil, context: ModelContext) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        var ops: [UndoOp] = []
        var deleted: [UUID] = []
        var patched: [Transaction] = []
        for snap in before {
            if let row = manager.transaction(id: snap.id) {
                if TransactionSnapshot(row) != snap {
                    ops.append(.patchTransaction(before: snap))
                    patched.append(row)
                }
            } else {
                ops.append(.restoreTransaction(snap))
                deleted.append(snap.id)
            }
        }
        if !deleted.isEmpty, !awardIDs.isEmpty { ops.append(.restoreAwards(awardIDs)) }
        for id in deleted where !announced.contains(id) { StreetEvents.post(.receiptDeleted(id: id), context: context) }
        for row in patched { StreetEvents.post(.receiptPatched(row), context: context) }
        let said = KeeperCopy.historyDetail(utterance: proposal.utterance)
        let record = try HistoryEngine.record(kind: kind, actor: .keeper, title: title,
                                              detail: (zh: said.zh + (detailSuffix?.zh ?? ""), en: said.en + (detailSuffix?.en ?? "")),
                                              undo: ops.isEmpty ? nil : UndoPlan(ops: ops),
                                              entityIDs: before.map(\.id),
                                              awardIDs: deleted.isEmpty ? [] : awardIDs, context: context)
        StreetEvents.post(.historyChanged, context: context)
        return record
    }
}
