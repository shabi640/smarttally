//
//  KeeperConversation.swift
//  finance · v7 AI 接口批 · 会话编排（单元 F5；契约 docs/v7/ai/AI-CONTRACTS.md §0、§2.18；规格 §2 的接法 C、§9 第 5 / 6 / 11 步）
//
//  掌柜条上的一句话从这里走完全程。`KeeperBridge.submit` 有了它就整句转过来（新手引导第二步除外，RULINGS E4）。
//
//    说一句（`submit`）
//     ├─ 先让路：到点的预览作废 / 提醒（`expireDue`），上一句还停在卡上的工具调用回 `awaiting_user`（`yieldWaiting`）
//     ├─ 切到掌柜频道、回到根页，开一轮（屏幕状态在切之前拍：`ref: on_screen` 指用户停着的那张小票页）
//     ├─ 还没问过联网同意 → 这一轮先摆同意卡，这句话先押着；答完在同一轮上接着办（`answerConsent`）
//     ├─ 同意了、订着、美国、点的是旧卡（版本 < 2）→ 同样先摆卡（页眉「新加了一行」）、押着这句话（再摆，`cardRepromptDue`）
//     ├─ 选大脑（`AssistantBrainPolicy`，每一句现读同意）：同意 → 云端；不同意 → 端侧 / 只有规则
//     ├─ 云端先过放手的闸（`KeeperHandoff`，RULINGS H1-78）：留给规则的一小撮交引擎（`reply(scope: .cloud)`），其余直接交工具循环
//     │    （第四轮 W14 · H4-104 起联网时不再走抽取：引擎在 `.cloud` 一次模型都不问，规则没接住就升级 `cloudNoModel`）
//     ├─ 掌柜引擎（`KeeperEngine.reply`：没联网那只规则先走；要模型的那几跳走 `KeeperModelPort` —— 云端 `ClaudeKeeperModel`，端侧 `LiveKeeperModel`）
//     │    ├─ 办成了（草稿 / 答案 / 提案 / 追问 / 一句话）→ `KeeperChatMapper`（A3）换成会话流里的块；摆卡 / 去某页 → 展示出口（B1）
//     │    └─ 办不了（`KeeperEscalationReason`）
//     │         ├─ 云端：升级到带工具的那条路（`AssistantToolLoop`，F4），卡由工具摆，答句放进这一轮的 `say`
//     │         └─ 端侧 / 规则：「这句要联网才答得了。」+「让掌柜联网」（RULINGS A4、E2 的三处例外；不做端侧的工具路线）
//     └─ 云端连不上（抽取那一跳或工具循环）→ 「现在连不上，这句我答不了…」+「再试一次」（⛔ 不自动退回端侧）
//
//  ⚠️ 落点纪律（「对抗验伪要盯落点」）：每一种失败的落点都是一句照实的话 + 至多一颗钮，⛔ 不写库：
//     连不上 / 被拒答 / 撞上限 / 轮数用完都不摆卡；连不上那一轮引擎的多轮状态整个退回（`discardLastReply`），
//     免得挂着的「记还是问」把下一句带偏（F3-NOTES ⑤）；写入只在用户按卡上的钮那一刻（`approve` → 预览存储 → `apply`）。
//
//  一句话停在卡上（工具调用在等用户按，最长 4 分钟）时 `submit` 就回来（掌柜条能收下一句）；工具循环在后台接着等。
//  新的一句来了先让等着的那张卡回 `awaiting_user`（卡留着），工具循环把上一句办完、让出来，新的一句接着办（一次只办一句）。
//
//  FX-A（三路复审的修复，2026-11-11）：
//  · 撤回联网同意（R1-1 / R3-01）：同意不是「同意」的那一刻起不再有请求出设备 —— 两层：传输每一发之前现读同意（`RelayTransport.allowed`，
//    `RootComposition.wire` 接），这里在同意被改掉时当场停下正在办的那一句（停在卡上的立刻回来、下一发之前停；已经摆出来的卡留着照样能按），
//    这一轮落一句照实的话（`KeeperConversationCopy.withdrawn`），不给「再试一次」。
//  · `ask_choice` 的贴纸（R3-03）：点了（或照着打了那颗贴纸上的字）= 回答那个问题，直接回到同一段工具循环，⛔ 不先过掌柜引擎、不另摆草稿卡。
//  · 「再试一次」（R3-07）：模型已经看到过这句话、只是后面没接上 ⇒ 只把尾巴上的结果发回去续上（`AssistantToolLoop.resume`），不过掌柜引擎、
//    不把这句话再说一遍。
//  · 一句话线上只有一张活着的草稿卡（R1-13）：掌柜引擎每摆一张新草稿卡、模型每提一张新的同类提议，旧的那张收起来（不写库）；
//    卡付掉 / 算了 / 过期，引擎那边挂着的草稿跟着作废（每句开头 `syncDraftThread`）；引擎说了不记，卡跟着收。
//  · 卡办成之后才出事（R1-12）：同一轮里不再既印「已记」又说「这句我答不了」—— 先照实说办成了什么，再说哪一步没接上。
//
//  第三轮 S1（2026-11-12，RULINGS F8-32 / 35 / 36 / 44；契约 docs/v7/ai/SUB-CONTRACT.md §6）：订阅只管掌柜联网。
//  · 选大脑、工具循环的闸都改成「同意了联网 **且** 订阅着」（`cloudAllowed`）；同意了但没订阅 = 与「没同意」同一套落点（端侧 / 只有规则），
//    一个字节不出设备。订阅这一半每一句现读（`entitledReader`，默认 App 里那一份 `SubscriptionCenter.shared`）。
//  · 同意之后发现没订阅 ⇒ 发「该出订阅页了」（`paywall`，默认 `SubscriptionCenter.shared.requestPaywall(.consentCard)`）：订阅页收起之后
//    才接着办押着的那句（订上了走云端，「先不订」走端侧）。已经同意过、只差订阅的人点「让掌柜联网」：不再摆同意卡，直接出订阅页。
//  · 订阅中途没了（到期 / 退款 / 过了宽限期）：照「撤回联网」那一套当场停（`subscriptionChanged`），落的那句话照实说是订阅停了。
//  · 问订阅的事（「订阅到哪天」「怎么取消订阅」…）由规则认（`KeeperSubscriptionRules`），两只引擎都先走规则，所以联不联网都能答。
//
//  第四轮 W7（2026-11-13，审查清单 B6 / B7 客户端那一半 / B8 / B12；docs/v7/ai/W7-NOTES.md）：
//  · 一句话的总时限（B7）：云端传输包了一层 `KeeperTurnGuard`（抽取那一跳、工具循环的每一发都经过它），`handle` 进门开始计、出门停；
//    等转发服务回话的时间累计到 60 秒还没办完 ⇒ 在路上的那一发就地停掉，照现成的「连不上…再试一次」落（有卡办成的照 R1-12 那句）。
//    卡摆着等用户按的那段不算；到点时摆着的卡一张都不动。从外面叫停这一句：`stopCurrentTurn()`（取消钮这一轮不做，口子先留着）。
//  · 重试也没用的错不给「再试一次」（B8）：没配服务地址、设备验证没过、要等很久的「忙」各一句照实的话（`KeeperConversationCopy.noRetryLine`）。
//  · 回答 `ask_choice` 的那一发没得到回应：问题照旧挂着（B6，`AssistantToolLoop`）；「再试一次」续上、回答贴纸这两条直接进工具循环的路
//    也让引擎的「上一问」作废（W1a 留的 `forgetAsks`）。
//  · 「让掌柜联网」（B12）：点的是哪一颗就作用在哪一句上（`offerConsent(for:)`）；已经在联网了 ⇒ 那一句直接在那一轮上重办。
//    同一步里第一张卡摆着时关了联网，第二张不再摆（`AssistantToolLoop.execute` 每个工具之前现读）。
//
//  第五批 W18（RULINGS H5-112 / H5-109 第三样；docs/v7/ai/W18-NOTES.md）：
//  · 模型一步提的几张要按的卡一次全摆出来（工具循环 `waitAll`）；`onWait` 在几张都摆好之后按先后逐张来，所以「新的顶旧的」只往前顶。
//  · 下一句改口模型重提一张草稿（跟进后的规矩，见 `supersededDrafts`）：线上只有一张 ⇒ 照改前顶掉；几张 ⇒ 只顶同商户的 / 认不出商户的，
//    两边都写了商户、商户不同的留着（W18 第一版用的是整张 `sameEntry`，改日子 / 币种的改口会留下两张）。
//    掌柜引擎自己摆草稿（`afterEngineReply`）那一支没动。
//
//  下一版 · 中国内地（所有者 2026-11-24）：同意按「区」分开记，同意卡上写的是哪一区（`KeeperConsentCardModel.region`），点「好，可以」时把这一区记下
//  （`consentRegionWriter`；设置里那颗开关往开拨直接记回同意、⛔ 不写区；点「先不用」不动区）。转发服务换票说的一区与同意那一区对不上
//  （`AssistantTransportError.consentRegionChanged`，这一次一句话都没发）⇒ `landRegionChanged`：回到没问过、这一轮摆一张写着新一区的同意卡、押着这一句，
//  答了「好」照现成的 `answerConsent` 在同一轮上接着办；不放「再试一次」、不说「连不上」。
//  手机上的 Apple 模型在内地店面不调（`OnDeviceModelGate.ready`，默认的 `onDeviceReady` 走它）：内地掌柜只走千问。
//
//  下一版 · 截图记账交给掌柜 AI 读（所有者 2026-12-06 题 490 / 491 = A、500；方案 §2.5）：同意卡多了一行、「不会发」带上「截图本身」（只美国那张卡），卡有了版本（`AssistantConsentStore.cardRev`，
//  没有这个键 = 1）。在美国那张卡上点「好，可以」记 2（`answerConsent`，和记区同一处；设置里自己关掉的再打开不动版本）。同意了、订着、同意的那一区和显示用的那一区都是美国、版本 < 2 的人，
//  下次对掌柜说话时（`submit`）照「没问过」那一支先摆卡（`KeeperConsentCardModel.reprompt`，页眉换字）、押着这句话；答「好」走现成的 `answerConsent` 在同一轮上接着办，答「先不用」= 关掉联网
//  （和卡本来的意思一样）。**只挡 `submit`**，谁最后进 `submit` 谁就被挡：掌柜条回车 / →、深链、90 屏的例句（`KeeperBridge.submit`），
//  贴纸（含 `ask_choice` 的贴纸）和别的 `.say` 去处（`actions.perform(.say)`，`KeeperConversationActions`）都会被再摆挡；
//  「再试一次」（`retry`）找得到那一轮时不挡（原地 `run`），找不到那一轮退回 `submit` 时挡；
//  「让掌柜联网」的重办（`offerConsent` → `rerun`）、答完卡之后接着办押着的那句（`answerConsent`）不挡。
//  和换区重摆（`landRegionChanged`）两条路的先后：再摆在发之前判（`submit` 里），换区重摆要等发出去、服务器说了一区之后才知道（`landOffline`），一句话里先后不会同时成立 ——
//  先再摆；答了「好」接着办那一发要是撞上换区，再走换区那一支（同意写回「没问过」，版本跟着清）。内地店面（显示用的那一区是内地）的老用户不再摆这一张（那张卡是内地卡，没有新那一行）。
//  默认**不查**（`cardRevReader` 是 nil）：单测 / 无界面入口（`KeeperHeadless`）用假的同意读写，不该碰真的卡版本；App 里 `RootComposition.wire` 调 `useLiveCardRevision()` 接上真的。
//
//  第五轮新稿 R5B（稿图 186 · UI-SPEC §3.24；docs/v7/ai/R5B-NOTES.md）：重试也没用的那几种（`noRetryLine`）先办成了一张卡再撞上的，
//  那一句排在卡后面（`KeeperChatBlock.line`），不再印在卡的上面；字照设计改了的那几句在 `KeeperConversationCopy`。
//  R5B 跟进（RULINGS H2「第五轮新稿实现时总控定的三处」①）：今天次数用完、订阅三档、连不上 + 再试一次、卡纸这几种先办成了一张卡的，
//  同一个摆法（`landAfterDone`），「再试一次」在那一句底下；没办成的照旧是这一轮的那句话。
//

import Foundation
import Observation
import SwiftData

/// 掌柜办不了这一句的原因 —— 规格 §2.5 列的升级触发点（`KeeperEngine.swift` 里今天说「办不了」的那几处），外加契约加的一档。
enum KeeperEscalationReason: Hashable, Sendable {
    /// 路由判成「教」（怎么办 / 为什么）：今天只回一句固定的话。
    case teach
    /// 路由说不清是哪个动词，v7 的兜底也没接住。
    case unclear
    /// 路由判成域外，v7 的兜底也没接住。
    case outOfScope
    /// 问账被拒答（引擎不支持的组合：任意起止日期、平均数、去年同期…）。
    case queryRefused
    /// 今天只会指路的那几类（存钱目标、结账日、主币种、店的管理、规则、固定账单、导出、回执、设置）。
    case elsewhere
    /// v7 砍掉的功能（契约加的：云端升级后能提最接近的替代；端侧照旧说那句固定的话，不提示联网）。
    case cutFeature
    /// 要模型的那一跳用不了（端侧模型没就绪）。
    case modelUnavailable
    /// 改账被拒（1.0 批量改不支持的组合：没说改成什么、跨分句的范围…）：今天回一句「这个改不了」。
    /// 总控 11-11 裁定补的（规格 §2.5 没列全）：云端升级（工具路线能 `find_receipts` 先查再 `propose_*`，或者追问）。
    case editRefused
    /// 改账按说的条件一张都没对上：今天回「按你说的一张都没对上。」。同上。
    case editNoMatch
    /// 第四轮 W1a（RULINGS H1-78）：联网时这条规则不接 —— 进账、借还、给刚才那张贴贴纸、总预算（电力只认精确句式）。
    /// 只有云端那只引擎（`reply(scope: .cloud)`）会给；整句交工具循环。
    case cloudRuleOff
    /// 第四轮 W1a：引擎要反问（哪一天 / 多少钱 / 哪个数 / 几个人 / 哪家店 / 还给谁）或回固定的「还没发生，到那天再说」——
    /// 联网时不摆给用户，整句交工具循环。只有云端那只引擎会给；端侧那只照旧把反问摆出来、不带原因。
    case askBack
    /// 第四轮 W13：联网时引擎要出开销草稿了，抽取多答的那一格 `shape` 不放行（`KeeperShapeGate.reason`）——
    /// 带着模型判的类与动词那一票（nil = 动词弃权），整句交工具循环。只有云端那只引擎会给（端侧模型没有这一格）。
    case extractShape(ClaudeExtractShape, verb: AssistantVerb?)
    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网那一档引擎走到了要问模型的那一跳（路由 / 记 / 问 / 改 / 配）——
    /// 联网时引擎不再问模型（不发抽取），整句交工具循环。只有云端那只引擎（`reply(scope: .cloud)`）会给；留给规则的那几支规则没接住时落到这里。
    case cloudNoModel

    /// 记进 trace / 评测出口的名字。改前这个枚举是 `String` 原始值（`rawValue` = 档名），带上 W13 那一档的类与动词之后改成算出来的：
    /// 别的档照旧是档名（与改前逐字相同），W13 那一档是 `extractShape:<shape>:<verb>`（动词弃权写 none）。
    var rawValue: String {
        switch self {
        case .extractShape(let shape, let verb): return "extractShape:\(shape.rawValue):\(verb?.rawValue ?? "none")"
        default: return String(describing: self)
        }
    }

    /// 端侧 / 规则这一边：这个原因要不要提示「联网后可以」（RULINGS A4；E2 认可的三处例外）。
    /// `unclear` 照旧追问（那是端侧掌柜今天就会的）；`cutFeature` 照旧说「这个现在没有了」。
    /// W1a 的两档（`cloudRuleOff` / `askBack`）、W13 的 `extractShape`、W14 的 `cloudNoModel` 只在云端出现；万一到了端侧也不提示联网、原话照摆（没联网的人完全无感）。
    var promptsCloudOnDevice: Bool {
        switch self {
        case .teach, .outOfScope, .queryRefused, .elsewhere, .modelUnavailable, .editRefused, .editNoMatch: return true
        case .unclear, .cutFeature, .cloudRuleOff, .askBack, .extractShape, .cloudNoModel: return false
        }
    }

    /// 端侧 / 规则这一边：掌柜原来那句话还留不留。`elsewhere` 的指路话本身有用（说了在哪），留着，再加「让掌柜联网」；
    /// 改账被拒 / 一张都没对上同一种落法（端侧掌柜今天就会说的话，总控 11-11 裁定）。其余的换成「这句要联网才答得了。」。
    var keepsOnDeviceLine: Bool {
        switch self {
        case .elsewhere, .editRefused, .editNoMatch: return true
        case .teach, .unclear, .outOfScope, .queryRefused, .cutFeature, .modelUnavailable, .cloudRuleOff, .askBack, .extractShape,
             .cloudNoModel: return false
        }
    }
}

/// 掌柜引擎对一句话的回法 + 办不了的原因（`KeeperEngine.reply` 返回它；`handle` 的签名不变）。
struct KeeperReply {
    var outcome: KeeperOutcome
    /// nil = 掌柜办成了；非 nil = `outcome` 是它办不了时说的那句话。
    var escalation: KeeperEscalationReason?
}

/// 掌柜引擎（规则那几步）要展示出口摆的东西 —— 规格 §4.1「走 A 时掌柜调它」的那几种回法。是 `KeeperOutcome.present` 的内容。
enum KeeperPresentRequest: Hashable {
    case receipts(AssistantFilter)
    case receipt(UUID)
    case statement(period: String?, currency: String?)
    case trend(currency: String?, share: TrendShareMode, excludeFixed: Bool)
    case day(dayKey: String, route: Bool)
    case page(AssistantPage, id: String?, currency: String?)
    case export(AssistantExportKind, taxYear: Int?)
    case help(id: String)
    /// 问订阅的事（第三轮 S1，RULINGS F8-44，稿图 112）：规则照订阅快照答的一句 + 一条去处条。不经模型、不经展示出口。
    case subscription(KeeperSubscriptionReply)
}

/// 云端抽取那只模型：除了五跳，还要能报「这一句连不上」（`ClaudeKeeperModel.takeFailure()`，F3）。单测可以注入别的实现。
@MainActor
protocol KeeperCloudModelPort: KeeperModelPort {
    /// 上一次调用连不上的那个错（取走即清）；nil = 没出错。
    func takeFailure() -> AssistantTransportError?
}

extension ClaudeKeeperModel: KeeperCloudModelPort {}

@MainActor
final class KeeperConversation {

    let chat: KeeperChat
    let services: AssistantServices
    /// 云端传输（`RootComposition.wire` 注入 `RelayTransport()`；单测 / 无界面入口注入 `ScriptedAssistantTransport`）。
    let transport: any AssistantTransport
    /// 云端抽取（默认 `ClaudeKeeperModel(transport:)`）与它的那只引擎（一个大脑一只，各有各的多轮状态）。
    let cloudModel: any KeeperCloudModelPort
    let cloudEngine: KeeperEngine
    /// 端侧 / 只有规则的那只引擎（默认 `LiveKeeperModel`，提示词 / schema 一个字不动；就绪看 `onDeviceReady`）。
    let deviceEngine: KeeperEngine
    /// 带工具的那条路（云端那只，长期持有：历史只追加、5 分钟分段在它里面）。
    let toolLoop: AssistantToolLoop
    /// 一句话的总时限与从外面叫停（第四轮 W7 · 审查清单 B7）：包着 `transport`，抽取那一跳和工具循环的每一发都经过它。
    /// 单测换它的钟（`turnGuard.clock`）。
    let turnGuard: KeeperTurnGuard

    /// 现在几点、用哪种语言、端侧模型就绪没有：两只引擎与这里读同一份（单测 / 无界面入口钉死）。
    private let env: Env

    /// 联网同意读 / 写（默认 App Group 里那一份 `AssistantConsentStore`，设置页那一行开关写的也是它；
    /// 无界面入口与单测换成自己的，⛔ 不碰用户的答复）。
    var consentReader: () -> AssistantConsent = { AssistantConsentStore.current }
    var consentWriter: (AssistantConsent, Date) -> Void = { AssistantConsentStore.set($0, now: $1) }
    /// 同意卡上点「好，可以」时记下卡上写的那一区（下一版 · 中国内地；默认写 App Group 里那一份 `AssistantConsentStore.setRegion`）。
    /// 只有 `answerConsent` 的「好」会调它；设置里那颗开关往开拨（`offerConsent` 里 `.grant` / `.grantAndPaywall` 那一支）⛔ 不调，点「先不用」也不调。
    /// 无界面入口与单测换成自己的，⛔ 不碰用户的存储。
    var consentRegionWriter: (KeeperRegion) -> Void = { AssistantConsentStore.setRegion($0) }
    /// 同意的那一区读（再摆只看美国；默认读 App Group 里那一份 `AssistantConsentStore.consentRegion`）。只在 `cardRevReader` 接上之后才读。
    var consentRegionReader: () -> KeeperRegion = { AssistantConsentStore.consentRegion }
    /// 点头的那张卡的版本读 / 写（下一版 · 截图记账；`AssistantConsentStore.cardRev` / `setCardRev`）。**默认 nil = 不查、不记**：单测与无界面入口（`KeeperHeadless`、评测入口）
    /// 用的是假的同意读写，不该碰用户的卡版本，也不该因为真存储里没有这个键（= 1）而被「再摆」拦下；App 里 `RootComposition.wire` 调 `useLiveCardRevision()` 接上真的。
    /// 写：只有 `answerConsent` 在美国那张卡上点「好，可以」时调（记 `latestCardRev`）；设置里自己关掉的再打开、拨到关、点「先不用」都不调。
    var cardRevReader: (() -> Int)?
    var cardRevWriter: ((Int) -> Void)?

    /// 把卡版本的读写接到 App Group 里真的那一份（`RootComposition.wire` 调一次，和 `listenForConsentChanges()` 放一起）。
    func useLiveCardRevision() {
        cardRevReader = { AssistantConsentStore.cardRev }
        cardRevWriter = { AssistantConsentStore.setCardRev($0) }
    }
    /// 订阅这一半过不过（F8-32：订阅只管掌柜联网）。默认读 App 里那一份；单测 / 无界面入口换成自己的，⛔ 不碰全局。
    var entitledReader: () -> Bool = { SubscriptionCenter.shared.snapshot.cloudEntitled }
    /// 上下文头里那两格订阅用的快照（第四轮 W15 · RULINGS H4-105：订没订、到哪天）。默认读 App 里那一份；单测 / 无界面入口换成自己的。
    /// nil = 拿不到 ⇒ 头里不出那两格。
    var subscriptionReader: () -> SubscriptionSnapshot? = { SubscriptionCenter.shared.snapshot }
    /// 「该出订阅页了」（F8-35）：同意了、没订阅时发；订阅页收起时回「现在订没订着」。已经订着 = 不出页、当场回 true。
    /// 默认发给 App 里那一份中心；没人接（订阅页那一路还没接线）就当场了结成「没订」，押着的那句照没订阅办，不干等。
    var paywall: (SubscriptionPaywallOrigin, @escaping @MainActor (Bool) -> Void) -> Void = { origin, completion in
        let center = SubscriptionCenter.shared
        center.requestPaywall(origin, completion: completion)
        if center.paywallRequest != nil, center.onPaywallRequested == nil { center.finishPaywall() }
    }
    /// 上一次看到的「订阅这一半」（`subscriptionChanged` 只在真的变了时动手）。
    private var lastEntitled: Bool?
    /// 正在办的这一句是因为订阅没了才停的（落的那句话照实说）。
    private var stoppedByLapse = false
    /// 收摊按「好」之后震一下（同 `StreetActions.closeDay`）；单测 / 无界面入口关掉。
    var feedback = true
    /// 停在卡上时调（参数 = 预览 id）。无界面入口靠它「模拟用户怎么按」。
    var onParked: ((String) -> Void)?
    /// 评测入口（`KeeperHeadlessSession`，只在 DEBUG 里）用：对这句话回 true ⇒ 不过放手的闸、不过规则、不过抽取，直接交工具循环。App 里不设。
    /// （第四轮 W7b 照 W9-NOTES §9 S1 原样加的。）
    var forcesTools: ((String) -> Bool)?
    /// 评测入口用：一句话的去向（闸的判定 / 引擎的升级原因 / 工具循环的落点）。App 里不设。（同上，S1。）
    var onTrace: ((KeeperConversationTrace) -> Void)?

    var onDeviceReady: () -> Bool {
        get { env.onDeviceReady }
        set { env.onDeviceReady = newValue }
    }

    /// 一句话在办 / 排队（`waitUntilIdle` 等它们）。
    private var works: [Task<Void, Never>] = []
    /// 一次只办一句：正在办的那句占着，后来的排队。
    private var running = false
    private var queue: [CheckedContinuation<Void, Never>] = []
    /// 已经交下来、还没轮到的句子数（停在卡上时有人在等 ⇒ 让卡先回 `awaiting_user`）。
    private var waitingRuns = 0
    /// 正在办的那一轮和它的门（停在卡上时把「在想」收起来、开门让 `submit` 回来）。
    private weak var runningTurn: KeeperChatTurn?
    private var runningGate: Gate?
    /// 按「好」写成之后还要做的事（收摊 → 日结单覆盖层），按预览 id。
    private var afterApply: [String: () -> Void] = [:]
    /// 「让掌柜联网」再摆出来的同意卡（答「先不用」时不重办那一句：结果和刚才一样）。
    private var reofferedCards: Set<UUID> = []
    /// 每只引擎挂着的那张草稿卡（预览 id）：每句开头看它还摆不摆着，引擎那边的挂起跟着走（FX-A · R1-13）。
    private var engineDrafts: [ObjectIdentifier: String] = [:]
    /// 掌柜引擎最近那一问摆的那一排贴纸（`KeeperOutcome.followUp`；第四轮 W7b，稿图 172 的同类）：只有它能点。
    /// 下一句一来就了结：答的是其中一颗 ⇒ 先灰、引擎接住了再给那一颗打勾；不是 ⇒ 灰、不带勾。
    private weak var engineAsk: KeeperPicksModel?
    /// 这一句在回答 `engineAsk` 那一问（那一排、点的哪一颗）：引擎接住了（`show`）就打勾；没接住（连不上）就留着，「再试一次」还算回答。
    private var engineAnswer: (picks: KeeperPicksModel, title: String)?
    /// 这一句回答引擎那一问、却落了「连不上」+「再试一次」：那一问还挂着（引擎退回了这句之前），`engineAsk` 留着。
    private var keepsEngineAsk = false

    /// 这一句怎么办：新说的 / 「再试一次」（能续上就续上，R3-07）。
    private enum RunMode { case fresh, retry }

    init(chat: KeeperChat? = nil, services: AssistantServices? = nil, transport: (any AssistantTransport)? = nil,
         cloudModel: (any KeeperCloudModelPort)? = nil, deviceModel: KeeperModelPort? = nil, actions: KeeperActions? = nil,
         registry: AssistantToolRegistry? = nil, clock: (() -> Date)? = nil, lang: (() -> String)? = nil,
         onDeviceReady: (() -> Bool)? = nil) {
        let env = Env(clock: clock ?? { StreetClock.now() }, lang: lang ?? { AppLanguage.current },
                      onDeviceReady: onDeviceReady ?? { OnDeviceModelGate.ready })
        self.env = env
        let chat = chat ?? .shared
        let services = services ?? .shared
        let transport = transport ?? UnconfiguredAssistantTransport()
        self.chat = chat
        self.services = services
        self.transport = transport
        let guarded = KeeperTurnGuard(base: transport)
        turnGuard = guarded
        let cloud: any KeeperCloudModelPort
        if let cloudModel {
            cloud = cloudModel
        } else {
            let claude = ClaudeKeeperModel(transport: guarded, clock: { env.clock() })
            claude.eval = services.eval
            cloud = claude
        }
        self.cloudModel = cloud
        cloudEngine = KeeperEngine(model: cloud, actions: actions, readiness: { true },
                                   clock: { env.clock() }, lang: { env.lang() })
        deviceEngine = KeeperEngine(model: deviceModel ?? LiveKeeperModel(), actions: actions,
                                    readiness: { env.onDeviceReady() }, clock: { env.clock() }, lang: { env.lang() })
        let loop = AssistantToolLoop(transport: guarded, registry: registry ?? .standard())
        loop.clock = { env.clock() }
        toolLoop = loop
        services.previews.onWait = { [weak self] id in self?.parked(id) }
        // 联网的闸（R1-1 / R3-01；第三轮起连订阅一起）：工具循环每一发之前、每次拿到回复要执行工具之前、同一步里每个工具之前（W7 · B12）现读
        //（设置里撤回、订阅到期 ⇒ 正在办的那句就地停下）。
        loop.mayContinue = { [weak self] in self?.cloudAllowed ?? false }
        // 叫停了（W7 · B7）：同一步里还没执行的工具不再执行。
        loop.isHalted = { guarded.stopReason == .halted }
        // 上下文头的「引擎挂着、还没付的草稿卡」（第四轮 W7b）：「这个贴税」这类话交给工具循环时，模型才知道指的是哪一张。
        loop.engineDraft = { [weak self] ctx in self?.engineDraftHeader(ctx) }
        // 上下文头里 App 自己的订阅（第四轮 W15）：每句现读，订阅中途变了下一句就按新的写。
        loop.subscription = { [weak self] in self?.subscriptionReader() }
    }

    /// 此刻还许不许出设备：联网同意与订阅都现读，两样都过才许（F8-35）。
    private var cloudAllowed: Bool {
        AssistantBrainPolicy.cloudAllowed(consent: consentReader(), entitled: entitledReader())
    }

    /// 现在这一句交给谁（每一句现读同意与订阅：设置里改了、订阅到期了，下一句就按新的走）。
    var brain: AssistantBrainKind {
        AssistantBrainPolicy.brain(consent: consentReader(), entitled: entitledReader(), onDeviceReady: onDeviceReady())
    }

    // MARK: - 说一句

    /// 掌柜条回车 / →、贴纸、例句。在新的一轮上办；办完或停在卡上（等用户按）就回来。
    func submit(_ text: String, router: AppRouter, context: ModelContext) async {
        let said = ST.straightQuotes(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !said.isEmpty else { return }
        let now = env.clock()
        prepare(router: router, now: now)
        let screen = services.presenter.screenState()
        router.showKeeperChat()             // 两格时右格不动、只记最后碰的是掌柜格（Duo 契约 §3.2，Q2）
        let turn = chat.begin(said: said, at: now)
        if consentReader() == .undecided {
            // 第一次用掌柜：这一轮先问联网同意（稿图 88），那句话押着；答完在这一轮上接着办（契约 §2.7）。
            turn.add(.consent(KeeperConsentCardModel(onDeviceReady: onDeviceReady(), heldUtterance: said)))
            return
        }
        if cardRepromptDue {
            // 再摆（题 490 = A）：点过旧卡（没有「截图记账」那一行）、订着的人，更新后下次对掌柜说话时先摆新卡、押着这句话；答完在这一轮上接着办。
            // 摆的一定是美国那张（`cardRepromptDue` 要求显示用的那一区是美国）；页眉换字（`reprompt: true`，题 491 = A）。
            // 进到这里的是所有最后落进 `submit` 的入口（掌柜条、深链、例句、贴纸和别的 `.say` 去处，以及 `retry` 找不到那一轮时退回来的）；
            // `retry` 找得到那一轮、`offerConsent` 的重办、`answerConsent` 之后接着办的不经过这里（文件头有清单）。
            turn.add(.consent(KeeperConsentCardModel(onDeviceReady: onDeviceReady(), heldUtterance: said, region: .us, reprompt: true)))
            return
        }
        await run(said, turn: turn, router: router, context: context, screen: screen, mode: .fresh)
    }

    /// 这一句要不要先再摆一次同意卡（`AssistantConsentStore.repromptDue` 的五个条件，每一句现读）。`cardRevReader` 没接（nil）⇒ 不摆。
    private var cardRepromptDue: Bool {
        guard let cardRevReader else { return false }
        return AssistantConsentStore.repromptDue(consent: consentReader(), entitled: entitledReader(), consentRegion: consentRegionReader(),
                                                 displayRegion: KeeperRegion.current, cardRev: cardRevReader())
    }

    /// 「再试一次」（RULINGS E3）：原地重试 —— 还是那一轮，不多出一条「你」的话；「连不上」那一句和那颗钮收掉、换成「在想」，办完换成结果。
    /// 找不到那一轮（被清掉了）就当新说一句。
    func retry(_ utterance: String, router: AppRouter, context: ModelContext) async {
        guard let (turn, picksID) = retryTurn(utterance) else {
            await submit(utterance, router: router, context: context)
            return
        }
        prepare(router: router, now: env.clock())
        let screen = services.presenter.screenState()
        turn.remove(picksID)
        turn.say = nil
        // 停下之后卡后面那一句（W7b · 169 / 170）一起收掉：续上之后掌柜照常说新的一句。
        for case .line(let line) in turn.blocks { turn.remove(line.id) }
        await run(utterance, turn: turn, router: router, context: context, screen: screen, mode: .retry)
    }

    /// 同意卡的两颗钮（契约 §2.7）：记下答复（设置页那一行开关读同一份），工具循环新开一段（契约 §0.2 末条），
    /// 再在同一轮上接着办押着的那句 ——「好」走云端、「先不用」走端侧 / 只有规则。同一张卡只认第一次答复。
    func answerConsent(_ card: KeeperConsentCardModel, granted: Bool, router: AppRouter, context: ModelContext) async {
        guard card.decision == nil else { return }
        let decision: AssistantConsent = granted ? .granted : .declined
        // 下一版 · 中国内地：点「好，可以」就是对卡上写的那一区的同意 —— 先记区、再记同意；「先不用」不动区。
        if granted { consentRegionWriter(card.region) }
        // 下一版 · 截图记账：在美国那张卡上点「好，可以」= 点的是有「截图记账」那一行的卡 ⇒ 记卡版本（`latestCardRev`）；内地那张卡没有那一行，不记。
        // 所有「卡上点好」都走这里（聊天里第一次摆的、再摆的、「让掌柜联网」重摆的、设置 / 订阅页前摆的、换区重摆的）；设置里自己关掉的再打开不走这里。
        if granted, card.region == .us { cardRevWriter?(AssistantConsentStore.latestCardRev) }
        consentWriter(decision, env.clock())
        card.decision = decision
        consentChanged()
        let reoffered = reofferedCards.remove(card.id) != nil
        // F8-35：同意了、没订阅 ⇒ 再出订阅页；订阅页收起之后才往下走（已经订着的人这里当场回来、不出页）。
        var entitled = true
        if granted, !entitledReader() {
            // 下一版 · 订阅前先出同意卡（POST-1.0 1.8）：卡上记着「答应之后要做的那件事」（没点过同意的人在订阅页 / 设置 › 订阅上点了「开始订阅」或兑码）⇒
            // 订阅页一出来就替他按那颗钮（`PaywallAutoStart`，一次性；订阅页回来之后无论订没订上都清掉，没取走的也清）。点「先不用」走不到这里：什么都不设、不付款。
            if let then = card.then { PaywallAutoStart.pending = then }
            entitled = await askPaywall(.consentCard)
            PaywallAutoStart.pending = nil
            if entitled { consentChanged() }     // 刚订上：工具循环新开一段
        }
        guard let held = card.heldUtterance, let turn = turn(containing: card.id) else { return }
        // 「让掌柜联网」之后又答「先不用」/ 同意了但订阅页上没订：照旧是那句「要联网」，不重办（结果和刚才一样）
        if reoffered && !(granted && entitled) { return }
        prepare(router: router, now: env.clock())
        let screen = services.presenter.screenState()
        turn.say = nil
        await run(held, turn: turn, router: router, context: context, screen: screen, mode: .fresh)
    }

    /// 「让掌柜联网」那颗钮（`KeeperLinkTarget.consent`）：把同意卡再摆一次 —— 摆在那一句的那一轮上（那颗钮换成卡），
    /// 答「好」就在那一轮上接着办那一句。会话流里没有那颗钮（从别处来的）就单开一轮摆卡（没有「你」那一条）。
    /// 已经同意过、只差订阅的人（F8-35；同意只问一次，RULINGS A7）：不再摆同意卡，直接出订阅页；订上了就在那一轮上接着办那一句
    /// （`router` / `context` 给了才办得了；没给 = 只出订阅页）。
    /// 点过同意、自己在设置里关掉的人（RULINGS F10-74；判据同设置里那颗开关 `SettingsConsentToggle.flip`，不另写一份）：也不再摆同意卡 ——
    /// 订着的（`.grant`）直接记回「同意」、押着的那一句在那一轮上接着办（同同意卡上点「好」）；没订的（`.grantAndPaywall`）同意记回去之后
    /// 就是「同意过、只差订阅」，接着走下面那一支出订阅页（同设置里那颗开关）。
    /// 不知道点的是哪一颗（老的 `.consent` 去处、从别处来的）⇒ 作用在会话流里最新那一颗上；知道的走 `offerConsent(for:)`。
    func offerConsent(router: AppRouter? = nil, context: ModelContext? = nil) {
        offerConsent(at: latestNeedsCloud(), router: router, context: context)
    }

    /// 点的是会话流里哪一颗「让掌柜联网」（第四轮 W7 · 审查清单 B12 第三条）：作用在那一颗所在的那一轮、它押着的那一句上 ——
    /// ⛔ 不再是最新那一颗（会话流里有两颗时，点旧的那颗原来作用在最新一条上）。那一颗已经不在会话流里了 ⇒ 当作从别处来的。
    func offerConsent(for block: KeeperNeedsCloudModel, router: AppRouter? = nil, context: ModelContext? = nil) {
        offerConsent(at: turn(containing: block.id).map { ($0, block) }, router: router, context: context)
    }

    private func offerConsent(at target: (KeeperChatTurn, KeeperNeedsCloudModel)?, router: AppRouter?, context: ModelContext?) {
        // W7 · B12 第二条：已经在联网（同意了、订着 —— 例如之后在设置里开了）：不再问、不出订阅页，那一句直接在那一轮上重办
        //（同下面 `.grant` 那一支）。原来这里什么都不做，那颗钮按了没反应、押着的那句也不重跑。
        if cloudAllowed {
            rerun(target, router: router, context: context)
            return
        }
        let flip = SettingsConsentToggle.flip(to: true, consent: consentReader(), entitled: entitledReader(),
                                              switchedOff: SettingsConsentToggle.switchedOff)
        if flip == .grant || flip == .grantAndPaywall {
            consentWriter(.granted, env.clock())
            consentChanged()
        }
        if flip == .grant {
            rerun(target, router: router, context: context)
            return
        }
        if consentReader() == .granted {
            guard !entitledReader() else { return }
            paywall(.consentCard) { [weak self] entitled in
                guard entitled, let self else { return }
                self.consentChanged()
                self.rerun(target, router: router, context: context)
            }
            return
        }
        if let (turn, block) = target {
            let card = KeeperConsentCardModel(onDeviceReady: onDeviceReady(), heldUtterance: block.utterance)
            turn.replace(block.id, with: .consent(card))
            reofferedCards.insert(card.id)
            return
        }
        chat.begin(said: "", at: env.clock()).add(.consent(KeeperConsentCardModel(onDeviceReady: onDeviceReady())))
    }

    /// 「让掌柜联网」那颗钮换掉，它押着的那一句在那一轮上重办（走现在的大脑）。没有那颗钮 / 没给路由（只出订阅页的那种）⇒ 什么都不办。
    private func rerun(_ target: (KeeperChatTurn, KeeperNeedsCloudModel)?, router: AppRouter?, context: ModelContext?) {
        guard let (turn, block) = target, let router, let context else { return }
        turn.remove(block.id)
        turn.say = nil
        prepare(router: router, now: env.clock())
        let screen = services.presenter.screenState()
        Task { @MainActor in
            await self.run(block.utterance, turn: turn, router: router, context: context, screen: screen, mode: .fresh)
        }
    }

    /// 联网同意变了（同意卡答了 / 设置里那一行开关改了）。
    /// · 变成「同意」：工具循环新开一段（正在办的那句办完再换）。
    /// · 不再是「同意」（R1-1 / R3-01）：这一段整个作废、什么都不带过去；正在办的那一句当场停 —— 停在卡上等用户按的工具调用立刻回来，
    ///   循环在下一发之前看到同意已经不是「同意」就停下（`mayContinue`），⛔ 不再发任何请求（4 分钟那一声、重试都不发）。卡留着照样能按。
    func consentChanged() {
        if cloudAllowed {
            toolLoop.resetSegment()
        } else {
            toolLoop.withdraw()
            services.previews.yieldWaiting()
        }
    }

    /// 订阅这一半变了（契约 §6 最后一行）：从订着变成没订着 ⇒ 照「撤回联网」那一套当场停（正在办的那句落一句「订阅停了」）；
    /// 从没订变成订着 ⇒ 工具循环新开一段。没变 = 什么都不做。
    func subscriptionChanged() {
        let now = entitledReader()
        defer { lastEntitled = now }
        guard let before = lastEntitled, before != now else { return }
        if !now, consentReader() == .granted, runningTurn != nil { stoppedByLapse = true }
        consentChanged()
    }

    /// 听 App 里那一份订阅快照（`RootComposition.wire` 调一次）：`cloudEntitled` 一变就 `subscriptionChanged()`。
    func listenForSubscriptionChanges(center: SubscriptionCenter? = nil) {
        let center = center ?? .shared
        lastEntitled = entitledReader()
        observeEntitlement(of: center)
    }

    private func observeEntitlement(of center: SubscriptionCenter) {
        withObservationTracking {
            _ = center.snapshot.cloudEntitled
        } onChange: { [weak self, weak center] in
            Task { @MainActor in
                guard let self, let center else { return }
                self.subscriptionChanged()
                self.observeEntitlement(of: center)
            }
        }
    }

    /// 发「该出订阅页了」并等它收起。
    private func askPaywall(_ origin: SubscriptionPaywallOrigin) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            paywall(origin) { entitled in continuation.resume(returning: entitled) }
        }
    }

    /// 设置页改了答复会发 `settingsChanged(key: v7.assistantConsent)`（F1）：听它（`RootComposition.wire` 调一次）。
    func listenForConsentChanges() {
        StreetEvents.on { [weak self] event, _ in
            if case .settingsChanged(let key) = event, key == AssistantConsentStore.consentKey { self?.consentChanged() }
        }
    }

    /// 卡上的「好 / 付款」：交给预览存储（`resolve(.approve)` 才跑 `apply` 写库）；写成了再做按「好」之后的那件事（收摊 → 04）。
    @discardableResult
    func approve(_ previewID: String) -> AssistantPreviewOutcome {
        let outcome = services.previews.approve(previewID)
        if outcome.status.isApplied, let after = afterApply.removeValue(forKey: previewID) { after() }
        return outcome
    }

    /// 从外面叫停正在办的这一句（第四轮 W7 · 审查清单 B7：取消钮这一轮不做 —— 稿图没有这颗钮，要问用户；口子先留着）。
    /// · 在路上的那一发就地停掉（底下的 `URLSession` 任务跟着取消），这一句之后一个请求都不再发（`KeeperTurnGuard.halt`）；
    /// · 停在卡上等用户按的：那一步立刻回 `awaiting_user`，卡留着、照样能按（⛔ 不作废，用户可能正在看）；同一步里还没执行的工具不再执行；
    /// · 落点（`landStopped`）：「这一句停下了，没再往外发。」—— 这一轮已经有卡办成的先说办成了什么，还有卡摆着的补「摆出来的卡照样能按。」——
    ///   +「再试一次」（模型已经看到过这句话的就续上尾巴）。
    /// 没有一句在办 ⇒ false，什么都不做。排在后面还没轮到的句子不受影响（轮到了照常办）。
    @discardableResult
    func stopCurrentTurn() -> Bool {
        guard runningTurn != nil, turnGuard.halt() else { return false }
        services.previews.yieldWaiting()
        return true
    }

    /// 等手上这几句都办完（无界面入口、单测用；App 里不用等）。
    func waitUntilIdle() async {
        while !works.isEmpty {
            let pending = works
            works = []
            for work in pending { await work.value }
        }
    }

    // MARK: - 办一句

    /// 每次办一句之前：到点的预览作废 / 提醒（契约 §2.12），上一句还停在卡上的回 `awaiting_user`；展示出口没有路由就借这一个。
    private func prepare(router: AppRouter, now: Date) {
        services.previews.expireDue(now: now)
        services.previews.yieldWaiting()
        if services.presenter.router == nil { services.presenter.router = router }
    }

    /// 在这一轮上办这一句（新说的、同意卡答完的、「再试一次」都走这里）。办完或停在卡上就回来，办的那件事在后台接着走。
    private func run(_ said: String, turn: KeeperChatTurn, router: AppRouter, context: ModelContext,
                     screen: AssistantScreenState, mode: RunMode) async {
        turn.isThinking = true
        let gate = Gate()
        waitingRuns += 1
        let work = Task { @MainActor [weak self] in
            guard let self else { gate.open(); return }
            await self.serially {
                self.waitingRuns -= 1
                self.runningTurn = turn
                self.runningGate = gate
                await self.handle(said, turn: turn, router: router, context: context, screen: screen, mode: mode)
                self.runningTurn = nil
                self.runningGate = nil
            }
            turn.isThinking = false
            gate.open()
        }
        works.append(work)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if gate.opened { continuation.resume() } else { gate.continuation = continuation }
        }
    }

    /// 一次只办一句（两只引擎都有多轮状态，交叉办会写坏；工具循环自己也排队）。
    private func serially(_ body: () async -> Void) async {
        if running {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in queue.append(continuation) }
        } else {
            running = true
        }
        await body()
        if queue.isEmpty { running = false } else { queue.removeFirst().resume() }   // 轮到时 running 原样交接
    }

    /// 有工具调用开始等用户按（预览存储的 `onWait`）。后面还有句子在排队 ⇒ 让这张卡先回 `awaiting_user`（卡留着），
    /// 不然后面那句要等上 4 分钟；没有排队的 ⇒ 这一句停在卡上了：收起「在想」、开门让 `submit` 回来（掌柜条能收下一句）。
    private func parked(_ previewID: String) {
        retireSuperseded(by: previewID)
        if waitingRuns > 0 {
            Task { @MainActor [weak self] in self?.services.previews.yieldWaiting() }
            return
        }
        runningTurn?.isThinking = false
        runningGate?.open()
        onParked?(previewID)
    }

    private func handle(_ said: String, turn: KeeperChatTurn, router: AppRouter, context: ModelContext,
                        screen: AssistantScreenState, mode: RunMode) async {
        // 一句话的总时限从这里开始计、到这里出门停（W7 · B7；只算等转发服务回话的时间，见 `KeeperTurnGuard`）。
        turnGuard.begin()
        defer { turnGuard.end() }
        let ctx = AssistantToolContext(modelContext: context, now: env.clock(), lang: env.lang(), utterance: said,
                                       turn: turn, screen: screen, services: services)
        // 掌柜引擎上一问的那一排（W7b · 172 的同类）：这一句来了就了结（答的是其中一颗 ⇒ 等引擎接住再打勾；不是 ⇒ 灰）。
        settleEngineAsk(said)
        defer {
            // 回答了引擎那一问、引擎却没接住（交给了工具循环 / 要联网）⇒ 那一问作废；落了「再试一次」⇒ 留着，重试还算回答。
            if engineAnswer != nil, !keepsEngineAsk { engineAsk = nil }
            engineAnswer = nil
            keepsEngineAsk = false
        }
        switch brain {
        case .cloud:
            // 「再试一次」：模型已经看到过这句话、只是后面没接上 ⇒ 续上尾巴（R3-07），不过掌柜引擎、不把这句话再说一遍。
            // 这一句又交给了工具循环：引擎的「上一问」不再是最近那一问（W1a 留的一句，W7 补上；同 `handleCloud` 放手那一支）。
            if mode == .retry, toolLoop.canResume(said) {
                cloudEngine.forgetAsks()
                if let outcome = await toolLoop.resume(said, ctx: ctx) {
                    land(outcome, said: said, turn: turn, lang: ctx.lang)
                    return
                }
            }
            // 点了 `ask_choice` 的贴纸（或照着打了那颗贴纸上的字）：回答那个问题，直接回到同一段工具循环（R3-03）。
            // 回答的那一发没得到回应时问题照旧挂着（W7 · B6，`AssistantToolLoop.endUnfinished`），所以「再试一次」也走这一支。
            if toolLoop.answersPendingChoice(said) {
                cloudEngine.forgetAsks()                    // 同上（W1a 留的一句）
                let outcome = await toolLoop.run(said, ctx: ctx)
                land(outcome, said: said, turn: turn, lang: ctx.lang)
                return
            }
            // 换了话题（W7 · 稿图 172）：还挂着的那个问题的贴纸灰掉（哪条路办这一句都一样，规则答的也算）。
            toolLoop.noteSaid(said)
            syncDraftThread(cloudEngine)
            await handleCloud(said, turn: turn, router: router, ctx: ctx)
        case .onDevice, .rulesOnly:
            syncDraftThread(deviceEngine)
            await handleOnDevice(said, turn: turn, router: router, ctx: ctx)
        }
    }

    /// 云端：放手的闸 → 规则（只留一小撮）→ 掌柜办不了的升级到工具循环（RULINGS A4、H1-78）。
    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）起这里不再经过 `ClaudeKeeperModel` 抽取：闸只把留给规则的那几支交引擎，
    /// 引擎在 `.cloud` 不问模型（规则没接住 ⇒ `cloudNoModel` 升级），所以下面的 `takeFailure()` 联网时恒为 nil，留着防回归。
    /// 每次 `reply` 之后先 `takeFailure()`（F3）：连不上 ⇒ 这一轮的回法整个丢掉、引擎退回这句之前，摆「连不上」+「再试一次」。
    private func handleCloud(_ said: String, turn: KeeperChatTurn, router: AppRouter, ctx: AssistantToolContext) async {
        // 第四轮 W1a · RULINGS H1-78「联网时规则缩到一小撮，其余交给 Claude」：先过放手的闸（判据只在 `KeeperHandoff` 一处；
        // N5 / S5 那几种说法 `KeeperIOUPhrases.needsTools` 是它的放手条件之一）。留给规则的那一小撮（撤销、收摊、电力 / 额度的
        // 精确句式、钱庄 / 订阅的原样问句、接引擎的上一句）交引擎；接工具循环的上一句、带方向词、别的日子、两个以上的数、点了人、
        // 问句 ⇒ 不过掌柜引擎（规则、抽取都不走），直接交给带工具的那条路。
        // 工具循环手里的那件事（这一段里它提的、还摆着的卡；还在等的 ask_choice）：「那张是昨天的」「算了」这类接话交回工具循环。
        let context = ctx.modelContext
        let pendingCards = Set(services.previews.pendingIDs)
        let toolsHoldCard = AssistantToolName.allCases.contains { tool in
            toolLoop.segmentPreviewIDs(tool: tool).contains(where: pendingCards.contains)
        }
        let facts = KeeperHandoff.Facts(continuesThread: cloudEngine.continuesThread(said, context: context),
                                        toolsHoldCard: toolsHoldCard, toolsAwaitChoice: toolLoop.pendingChoice != nil,
                                        lexicon: { KeeperBankAnswers.lexicon(context: context) },
                                        bills: { KeeperSubscriptionAsk.BillRef.running(context: context) },
                                        // W1b 的接线（合流时接的）：账上的店名与商户名 ——「Coffee from Costa 3.2」里 from / for / with 后面是它们时不算点了人名。
                                        names: { KeeperFacts.shopNames(context: context).flatMap { [$0.canonical, $0.zh, $0.en] }
                                                 + KeeperFacts.merchantNames(context: context) },
                                        // W1b 跟进二的接线（合流时接的）：「刚才那笔备注写上…」只在引擎手里真有刚才那笔时才留给引擎，没有就照别的句子走放手的条件。
                                        hasRecentReceipt: { [cloudEngine] in cloudEngine.recentReceiptID != nil })
        let forced = forcesTools?(said) == true
        let decision = KeeperHandoff.route(said, facts: facts)
        onTrace?(.gate(said, forced ? nil : decision))
        if forced || decision.handsOff {
            cloudEngine.forgetAsks()            // 引擎的「上一问」不再是最近那一问（「上个月呢」别接到更早那一问上）
            let outcome = await toolLoop.run(said, ctx: ctx)
            land(outcome, said: said, turn: turn, lang: ctx.lang)
            return
        }
        // 闸漏过去的句子按联网那套办：贴纸 / 进账 / 借还 / 总预算（非精确句式）不接、反问和「还没发生」不摆 —— 都回升级原因，下面接住。
        let reply = await cloudEngine.reply(said, context: context, scope: .cloud)
        let failure = cloudModel.takeFailure()
        if failure == .consentWithdrawn || !cloudAllowed {
            // 抽取那一跳的路上撤回了联网（R1-1）：这一句的回法整个丢掉（它来自撤回之后才回来的云端结果），照实说停下了。
            cloudEngine.discardLastReply()
            landWithdrawn(turn: turn, lang: ctx.lang)
            return
        }
        if let failure {
            cloudEngine.discardLastReply()
            landOffline(failure, said: said, turn: turn, lang: ctx.lang)
            return
        }
        if let reason = reply.escalation {
            onTrace?(.escalated(said, reason))
            // 这一句由工具路线办：引擎里不留它的追问 / 挂起（「记还是问」那颗贴纸不出来），更早那一问也作废（W1a）。
            cloudEngine.discardLastReply()
            cloudEngine.forgetAsks()
            let outcome = await toolLoop.run(said, ctx: ctx)
            land(outcome, said: said, turn: turn, lang: ctx.lang)
            return
        }
        show(reply.outcome, engine: cloudEngine, turn: turn, router: router, ctx: ctx)
    }

    /// 端侧 / 只有规则：规则 → `LiveKeeperModel`（提示词 / schema 一个字不动）。办不了的回「这句要联网才答得了。」+「让掌柜联网」，
    /// 三处例外照 RULINGS E2：`unclear` 照旧追问、`elsewhere` 留着指路话再加钮、`cutFeature` 照旧一句。⛔ 不调工具循环、不碰传输。
    private func handleOnDevice(_ said: String, turn: KeeperChatTurn, router: AppRouter, ctx: AssistantToolContext) async {
        // 题 529 A：「别人替你付」的句子（「小王帮我垫了 24」）没联网时答「在钱庄 · 借还记一张欠条…」（所有者批的两句，`KeeperCopy.paidByOther`），不再说要联网。
        if KeeperIOUPhrases.paidByOther(said) {
            turn.say = KeeperSay(KeeperCopy.paidByOther(ctx.lang))
            return
        }
        // N5 · RULINGS F7-28：同上那几种说法，没联网就照实说要联网（不过规则、不过端侧模型 —— 它们只会认成借入 / 花销）。
        if KeeperIOUPhrases.needsTools(said) {
            KeeperChatMapper.needsCloud(to: turn, lang: ctx.lang)
            return
        }
        let reply = await deviceEngine.reply(said, context: ctx.modelContext)
        // 题 529 A 的另一条路：规则没认出来、引擎里 `SiriSentenceJudge` 认出是别人替你付（「Tom paid £20 for me」）落了域外 ⇒ 同一句。
        if reply.escalation == .outOfScope, SiriSentenceJudge.isPaidForYou(said) {
            turn.say = KeeperSay(KeeperCopy.paidByOther(ctx.lang))
            return
        }
        if let reason = reply.escalation, reason.promptsCloudOnDevice {
            if reason.keepsOnDeviceLine {
                show(reply.outcome, engine: deviceEngine, turn: turn, router: router, ctx: ctx)
                turn.add(.needsCloud(KeeperNeedsCloudModel(utterance: said)))
            } else {
                KeeperChatMapper.needsCloud(to: turn, lang: ctx.lang)
            }
            return
        }
        show(reply.outcome, engine: deviceEngine, turn: turn, router: router, ctx: ctx)
    }

    /// 掌柜办成了的回法 → 会话流（`KeeperChatMapper`）；摆卡 / 去某页 → 展示出口。收摊的确认小票记下按「好」之后摆 04。
    private func show(_ outcome: KeeperOutcome, engine: KeeperEngine, turn: KeeperChatTurn, router: AppRouter, ctx: AssistantToolContext) {
        if case .present(let request) = outcome {
            present(request, turn: turn, ctx: ctx)
            return
        }
        let before = turn.blocks.count
        KeeperChatMapper.apply(outcome, to: turn, services: services, lang: ctx.lang, context: ctx.modelContext,
                               engine: engine, now: ctx.now)
        // 评测出口（审查清单 F1；W9-NOTES §9 S2）：答案卡 / 追问贴纸进 presented[]（草稿卡 / 确认小票走 previews[]，recordEngineShown 自己跳过）
        for block in turn.blocks.dropFirst(before) { services.eval.recordEngineShown(block, at: ctx.now) }
        // 引擎接住了这一句（W7b · 172 的同类）：它在回答上一问 ⇒ 那一颗打勾；这一回又问了一句 ⇒ 新的一排记下来、只有它能点。
        if let answer = engineAnswer {
            answer.picks.markTook(answer.title)
            if engineAsk === answer.picks { engineAsk = nil }
            engineAnswer = nil
        }
        if case .followUp = outcome { linkEngineAsk(in: turn, from: before) }
        afterEngineReply(outcome, engine: engine, turn: turn, lang: ctx.lang)
        if case .proposal(let p) = outcome, case .closeDay(let dayKey) = p.kind, let card = lastConfirm(in: turn) {
            let feedback = self.feedback
            afterApply[card.previewID] = { [weak router] in
                router?.show(.dayClosed(dayKey: dayKey))
                if feedback {
                    Haptics.seal()
                }
            }
        }
    }

    /// `KeeperOutcome.present` → 展示出口的同名函数（B1-NOTES ⑦）。没摆出来（busy 已经由展示出口放了「等着」那一行）就照实说一句。
    private func present(_ request: KeeperPresentRequest, turn: KeeperChatTurn, ctx: AssistantToolContext) {
        let presenter = services.presenter
        let result: AssistantToolResult
        switch request {
        case .receipts(let filter):
            result = presenter.showReceipts(filter, ctx: ctx)
        case .receipt(let id):
            let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })
            guard let tx = (try? ctx.modelContext.fetch(descriptor))?.first else {
                turn.say = KeeperSay(KeeperConversationCopy.receiptGone(ctx.lang))
                return
            }
            result = presenter.showReceipt(tx, ctx: ctx)
        case .statement(let period, let currency):
            result = presenter.showStatement(period: period, currency: currency, ctx: ctx)
        case .trend(let currency, let share, let excludeFixed):
            result = presenter.showTrend(currency: currency, share: share, excludeFixed: excludeFixed, ctx: ctx)
        case .day(let dayKey, let route):
            result = presenter.showDay(date: dayKey, route: route, ctx: ctx)
        case .page(let page, let id, let currency):
            result = presenter.showPage(page, id: id, currency: currency, ctx: ctx)
        case .export(let kind, let taxYear):
            result = presenter.showExport(kind, taxYear: taxYear, ctx: ctx)
        case .help(let id):
            result = presenter.showHelp(id: id, ctx: ctx)
        case .subscription(let reply):
            // 规则照订阅快照答的（F8-44）：一句话 + 至多一条去处条。不写库、不联网。摆法与稿图屏 112 同一处（S4 合线）。
            SubscriptionChat.add(reply, to: turn)
            return
        }
        if case .failed(let error) = result { turn.say = KeeperSay(KeeperWords.sanitize(error.message)) }
    }

    /// 工具循环的落点（契约 §2.16 的表）。每一种都只是一句话（+ 至多一颗「再试一次」），⛔ 不摆卡、不写库。
    /// 这一轮已经有卡办成了、之后才出事（R1-12）：先照实说办成了什么，再说哪一步没接上（不再一边印「已记」一边说「这句我答不了」）。
    private func land(_ outcome: AssistantLoopOutcome, said: String, turn: KeeperChatTurn, lang: String) {
        onTrace?(.landed(said, outcome))
        switch outcome {
        case .said(let text):
            // 可能是空串：卡已经摆了、模型没写字（F4-NOTES ⑦）⇒ 不设。
            if !text.isEmpty { turn.say = KeeperSay(KeeperWords.sanitize(text)) }
        case .asked:
            break                                   // 问话和贴纸 `ask_choice` 已经摆了
        case .refused:
            turn.say = KeeperSay(KeeperCopy.outOfScope(lang))
        case .truncated, .exhausted:
            let done = doneTitles(in: turn)
            landAfterDone(done.isEmpty ? KeeperCopy.paperJam(lang) : KeeperConversationCopy.doneThen(done, .paperJam, lang), done: done, turn: turn)
        case .offline(let error):
            landOffline(error, said: said, turn: turn, lang: lang)
        case .withdrawn:
            landWithdrawn(turn: turn, lang: lang)
        }
    }

    /// 连不上：「现在连不上，这句我答不了…」+「再试一次」；今天的次数用完了（`quotaExceeded`）换一句、不给「再试一次」；
    /// 订阅那三档（第三轮 RS2）各换一句、同样不给「再试一次」；重试也没用的那几种（第四轮 W7 · B8）各换一句、同样不给。
    /// 这一轮已经有卡办成了（R1-12）：换成「…已经办好了；之后没连上…」，「再试一次」照给（续上的是尾巴，不会重提已经办成的）。
    /// 一句话的总时限到了（W7 · B7）：传输报的是 `offline`，就照这里「连不上」那一支落。被叫停的（`stopCurrentTurn`）落 `landStopped`。
    private func landOffline(_ error: AssistantTransportError, said: String, turn: KeeperChatTurn, lang: String) {
        if error == .consentWithdrawn {
            landWithdrawn(turn: turn, lang: lang)
            return
        }
        // 下一版 · 中国内地：服务器说的一区与同意那一区对不上（这一次一句话都没发）⇒ 不是「连不上」，回到同意卡。
        // 排在看 `turnGuard.stopReason` 之前：这一发根本没出设备，不管是不是同时被叫停 / 到点，卡都要摆出来（押着的这一句不能丢）。
        if case .consentRegionChanged(let region) = error {
            landRegionChanged(region, said: said, turn: turn)
            return
        }
        // 停下来的（W7b · 稿图 169 / 170）：点了停 / 一分钟到点。不再借用「现在连不上…」那一句（没连上和办得慢是两回事）。
        switch turnGuard.stopReason {
        case .halted?:
            landStopped(.tapped, said: said, turn: turn, lang: lang)
            return
        case .deadline?:
            landStopped(.deadline, said: said, turn: turn, lang: lang)
            return
        case nil:
            break
        }
        let done = doneTitles(in: turn)
        if case .quotaExceeded = error {
            landAfterDone(done.isEmpty ? KeeperConversationCopy.quotaUsedUp(lang) : KeeperConversationCopy.doneThen(done, .quota, lang),
                          done: done, turn: turn)
            return
        }
        // 第三轮 RS2：订阅那三档（没通过验证 / 第 4 台设备 / 这一期用完）各一句用户定的话，不给「再试一次」（RULINGS F9-50 / 51 / 53）；
        // 这一轮已经有卡办成了 ⇒ 同样先说办成了什么（F9-69，与上面「今天用完了」一样）。
        if let line = KeeperConversationCopy.subscriptionLine(for: error, done: done, lang) {
            landAfterDone(line, done: done, turn: turn)
            return
        }
        // 第四轮 W7 · B8：重试也没用的那几种 —— 没配服务地址、设备验证没过（设备不支持 App Attest / 被停用 / 握手失败后的冷却期内）、
        // 要等很久的「忙」（全服务当天的预算、当天的新登记名额用完，等到 UTC 零点）—— 各一句照实的话，说几点之后再来的那一种用上服务器给的
        // `retryAfter`；不给「再试一次」（同上面几档，先说办成了什么）。
        // 第五轮 R5B（稿图 186 · UI-SPEC §3.24「先办成了一张卡再撞上的…这一句排在卡后面」）：先办成了一张卡的，那一句排在卡后面（`landAfterDone`）。
        if let line = KeeperConversationCopy.noRetryLine(for: error, done: done, now: env.clock(), lang) {
            landAfterDone(line, done: done, turn: turn)
            return
        }
        // FX-F · Q2：写入办成的那一句优先；没有办成的、但这一轮已经摆出了展示类的卡 ⇒ 照实说「查到的已经摆在下面了」，
        // 不再一边摆着卡一边说「这句我答不了」。三种都照给「再试一次」。
        // R5B 跟进：写入办成了的那一句排在卡后面、「再试一次」在它底下（`landAfterDone`）；查到的卡摆着、没办成的照旧是这一轮的那句话。
        let line = !done.isEmpty ? KeeperConversationCopy.doneThen(done, .offline, lang)
            : hasShownCard(in: turn) ? KeeperConversationCopy.shownThenOffline(lang)
            : AssistantConsentCopy.offline(lang)
        landAfterDone(line, done: done, turn: turn)
        keepsEngineAsk = true                       // 回答引擎那一问的这一句没发成：「再试一次」还算回答（W7b · 172 的同类）
        turn.add(.picks(KeeperPicksModel([KeeperChip(AssistantConsentCopy.retry(lang), target: .retry(utterance: said))])))
    }

    /// 转发服务说的这一区（`region`）与同意那一区对不上（`AssistantTransportError.consentRegionChanged`）：这一次一句话都没发（只换了票）。
    /// 回到「没问过」（`consentWriter(.undecided, …)` 走 `AssistantConsentStore.reset()`，同意的区一起清）→ 让工具循环那一段作废（`consentChanged`）→
    /// 这一轮摆一张写着新一区的同意卡，押着这一句（`heldUtterance`）；答了「好」就走现成的 `answerConsent`（先记区、再记同意、在同一轮上接着办押着的那句）。
    /// 不放「再试一次」、不说「连不上」、不设 `turn.say`。
    private func landRegionChanged(_ region: KeeperRegion, said: String, turn: KeeperChatTurn) {
        consentWriter(.undecided, env.clock())
        consentChanged()
        turn.add(.consent(KeeperConsentCardModel(onDeviceReady: onDeviceReady(), heldUtterance: said, region: region)))
    }

    /// 这一轮先办成了一张卡、之后才出事的那一句（R1-12 / F9-69 / B8）：排在办成的卡后面（`KeeperChatBlock.line`，同 169 / 170 停下之后那一句），
    /// 办成的那一件照常留着回执卡；这一轮什么都没办成 ⇒ 照旧是这一轮的那句话（`turn.say`）。「再试一次」由调用方加在它后面（`retry` 两样一起收掉）。
    /// 第五轮 R5B：设计 186 先定了「重试也没用」那一族；跟进（RULINGS H2「第五轮新稿实现时总控定的三处」①）今天次数用完、订阅三档、
    /// 连不上 + 再试一次、卡纸照同一个摆法。
    private func landAfterDone(_ line: String, done: [String], turn: KeeperChatTurn) {
        if done.isEmpty {
            turn.say = KeeperSay(line)
        } else {
            turn.add(.line(KeeperLineModel(KeeperSay(line))))
        }
    }

    /// 这一轮已经摆出了展示类的卡（答案卡 / 月结单 / 趋势 / 某一天 / 一张小票 / 去处条 / 电力条）—— FX-F · Q2。
    /// 草稿卡、确认小票、回执行、贴纸、同意卡不算（前三种是写入那一路，归 `doneTitles`；后两种不是「查到的」）。
    private func hasShownCard(in turn: KeeperChatTurn) -> Bool {
        turn.blocks.contains { block in
            switch block {
            case .answer, .statement, .trend, .day, .receiptRow, .gostrip, .power: return true
            case .draft, .confirm, .stub, .picks, .consent, .needsCloud, .line: return false
            }
        }
    }

    /// 联网撤回了（R1-1 / R3-01）：照实说停下了、没再往外发；不给「再试一次」。这一轮还摆着的卡留着、照样能按。
    private func landWithdrawn(turn: KeeperChatTurn, lang: String) {
        let pending = pendingCardCount(in: turn)          // W18 跟进：英文照张数说（几张卡一起摆出来之后常有两张）
        let lapsed = stoppedByLapse || (consentReader() == .granted && !entitledReader())
        stoppedByLapse = false
        turn.say = KeeperSay(lapsed ? KeeperConversationCopy.lapsed(pendingCards: pending, lang)
                                    : KeeperConversationCopy.withdrawn(pendingCards: pending, lang))
    }

    /// 停下来了（W7b · 稿图 169 / 170）：点了掌柜条上的停（`stopCurrentTurn`）/ 一句话一分钟还没办完。照设计的那几句说（办成了的先说、
    /// 摆着的卡说一声还在）；「再试一次」只在只办得了没办的那一截时给。
    private func landStopped(_ cause: KeeperConversationCopy.StopCause, said: String, turn: KeeperChatTurn, lang: String) {
        let done = doneTitles(in: turn)
        let pending = pendingCard(in: turn)
        let line = KeeperConversationCopy.stopped(cause, done: done, pending: pending, shown: hasShownCard(in: turn), lang)
        // 这一轮已经摆了卡（办成的回执卡、还等着按的卡、查到的卡）：那一句排在卡后面（「上面这张草稿还在」）；没摆卡 ⇒ 一轮的那句话。
        if turn.blocks.isEmpty {
            turn.say = KeeperSay(line)
        } else {
            turn.add(.line(KeeperLineModel(KeeperSay(line))))
        }
        // 「再试一次」只办还没办的那一截，已经办好的不重办（UI-SPEC §3.23）：什么都还没办成、也没有卡摆着 ⇒ 整句重来没有坏处；
        // 办成了 / 摆着卡 ⇒ 只有工具循环续得上尾巴（模型看过这句话、办成的在它的历史里，R3-07）才给，续不上就只留那句话。
        guard (done.isEmpty && pending == nil) || toolLoop.canResume(said) else { return }
        turn.add(.picks(KeeperPicksModel([KeeperChip(AssistantConsentCopy.retry(lang), target: .retry(utterance: said))])))
        keepsEngineAsk = true                       // 同 `landOffline`：「再试一次」还算回答引擎那一问
    }

    /// 这一轮还摆着、没按的卡：几张草稿卡（大钮都是「付款」/ 都是「记上」）、几张确认小票，或者混着的几张。
    /// 一句话两笔、两张都还摆着时那一句说「上面这两张草稿还在」（W7 之后那一件）。
    private func pendingCard(in turn: KeeperChatTurn) -> KeeperConversationCopy.PendingCard? {
        var drafts: [Bool] = []                     // 每张草稿卡：大钮是不是「记上」
        var confirms = 0
        for block in turn.blocks {
            switch block {
            case .draft(let card) where card.state.isPending:
                drafts.append(card.draft.entry.isBank || card.draft.aa?.paidBySomeoneElse == true)
            case .confirm(let card) where card.state.isPending:
                confirms += 1
            default:
                continue
            }
        }
        switch (drafts.count, confirms) {
        case (0, 0): return nil
        case (0, let n): return .confirm(count: n)
        case (let n, 0) where Set(drafts).count == 1: return .draft(logs: drafts[0], count: n)
        default: return .mixed(count: drafts.count + confirms)
        }
    }

    // MARK: - 掌柜引擎的追问贴纸（第四轮 W7b · 稿图 172 的同类）

    /// 一句话开头：引擎上一问那一排了结。答的是其中一颗 ⇒ 先灰、记下（`show` 里引擎接住了再打勾）；不是 ⇒ 灰、不带勾，那一问作废。
    private func settleEngineAsk(_ said: String) {
        guard let picks = engineAsk else { return }
        picks.markPast()
        let hit = picks.items.first { chip in
            guard case .say = chip.target else { return false }
            return ST.straightQuotes(chip.title.trimmingCharacters(in: .whitespacesAndNewlines)) == said
        }
        if let hit {
            engineAnswer = (picks, hit.title)
        } else {
            engineAsk = nil
        }
    }

    /// 引擎这一回又问了一句：这一轮里新摆的那一排贴纸记下来，只有它能点（点之前现问：还是不是最近那一问）。
    private func linkEngineAsk(in turn: KeeperChatTurn, from start: Int) {
        engineAsk?.markPast()
        engineAsk = nil
        for case .picks(let picks) in turn.blocks.dropFirst(start).reversed() {
            engineAsk = picks
            picks.isAnswerable = { [weak self, weak picks] in
                guard let self, let picks else { return false }
                return self.engineAsk === picks
            }
            return
        }
    }

    /// 上下文头的那一格：云端那只引擎挂着、还没付的草稿卡（第四轮 W7b）。没有 ⇒ nil（这一格不出）。
    /// 键名同 `propose_receipt` 的入参，模型要「这个贴税」就能照着重提一张（新的一张会把这张顶掉，R1-13）。
    private func engineDraftHeader(_ ctx: AssistantToolContext) -> AssistantJSON? {
        guard let id = engineDrafts[ObjectIdentifier(cloudEngine)], services.previews.outcome(id) == nil,
              let card = services.previews.draftCard(id), card.state.isPending else { return nil }
        let d = card.draft
        let shop = KeeperChatDraftPay.shop(for: d, context: ctx.modelContext).map { ShopNaming.displayName($0, lang: ctx.lang) }
        return .compact([
            ("preview_id", .string(id)),
            ("merchant", d.merchant.map(AssistantJSON.string)),
            ("amount", d.amount.map { .number($0) }),
            ("currency", .string(d.currencyCode)),
            ("shop", shop.map(AssistantJSON.string)),
            ("date", .string(StreetClock.dayKey(d.date))),
            ("tags", d.stickers.isEmpty ? nil : .array(d.stickers.map(\.rawValue).sorted().map(AssistantJSON.string))),
        ])
    }

    /// 这一轮还没按的草稿卡 / 确认小票有几张。
    private func pendingCardCount(in turn: KeeperChatTurn) -> Int {
        turn.blocks.filter { block in
            switch block {
            case .draft(let card): return card.state.isPending
            case .confirm(let card): return card.state.isPending
            default: return false
            }
        }.count
    }

    /// 这一轮还有没按的草稿卡 / 确认小票。
    private func hasPendingCard(in turn: KeeperChatTurn) -> Bool {
        turn.blocks.contains { block in
            switch block {
            case .draft(let card): return card.state.isPending
            case .confirm(let card): return card.state.isPending
            default: return false
            }
        }
    }

    /// 这一轮里已经办成的卡（草稿卡 / 确认小票收成的回执行、手动页面办成后追加的回执行）各自那一行的标题。
    private func doneTitles(in turn: KeeperChatTurn) -> [String] {
        turn.blocks.compactMap { block -> String? in
            switch block {
            case .draft(let card): return card.state == .applied ? card.outcome?.title : nil
            case .confirm(let card): return card.state == .applied ? card.outcome?.title : nil
            case .stub(let stub): return stub.style == .done ? stub.title : nil
            default: return nil
            }
        }.filter { !$0.isEmpty }
    }

    // MARK: - 一句话线上的草稿卡（FX-A · R1-13）

    /// 每句开头：这只引擎挂着的那张草稿卡还摆不摆着。付掉了 ⇒ 告诉引擎写下的是哪一张（之后的「改成 35」改它）；
    /// 算了 / 过期 / 没办成 / 被收起 ⇒ 引擎那边的草稿和挂起一起作废。还摆着 ⇒ 什么都不动。
    private func syncDraftThread(_ engine: KeeperEngine) {
        let key = ObjectIdentifier(engine)
        guard let id = engineDrafts[key], let outcome = services.previews.outcome(id) else { return }
        engineDrafts[key] = nil
        engine.draftSettled(paidReceiptID: outcome.status.isApplied ? outcome.stub?.receiptID : nil)
    }

    /// 掌柜引擎的回法摆好之后：摆了一张新草稿卡 ⇒ 线上别的还摆着的草稿卡收起来（不管哪条路摆的），记下这张；
    /// 引擎那边不再挂着草稿（「算了」→「不记了」）而它那张卡还摆着 ⇒ 卡跟着收起来。
    private func afterEngineReply(_ outcome: KeeperOutcome, engine: KeeperEngine, turn: KeeperChatTurn, lang: String) {
        let key = ObjectIdentifier(engine)
        if case .draft = outcome, let card = lastDraft(in: turn) {
            let old = services.previews.pendingDraftIDs.filter { $0 != card.previewID }
            retire(old, sub: KeeperConversationCopy.retiredReplaced(lang), reason: "replaced", lang: lang)
            engineDrafts[key] = card.previewID
            return
        }
        if !engine.holdsDraft, let id = engineDrafts[key] {
            engineDrafts[key] = nil
            retire([id], sub: KeeperConversationCopy.retiredDropped(lang), reason: "dropped", lang: lang)
        }
    }

    /// 工具那条路摆出一张新卡、开始等用户按（预览存储的 `onWait`）：新的草稿卡顶掉线上别的还摆着的草稿卡（规矩见 `supersededDrafts`）；
    /// 新的确认小票顶掉这一段里**同一个接口、同一个对象**还摆着的旧卡（模型没有收回预览的办法，改口时只会再提一次）。
    /// 新卡的结果里点名顶掉了哪几张。
    /// 对象 = 预览登记时的 `target`（哪家店的额度、哪张小票、哪一项设置……）。不同对象的不顶：一句话里先后提两家店的额度、
    /// 第一张还没按（4 分钟到点、或用户又说了一句让它先让路），第二张摆出来时第一张要留着 —— 用户两样都要。
    private func retireSuperseded(by newID: String) {
        let previews = services.previews
        var old: [String] = []
        if previews.draftCard(newID) != nil {
            old = supersededDrafts(by: newID)
        } else if previews.confirmCard(newID) != nil, let tool = previews.tool(of: newID) ?? toolLoop.currentCall,
                  let target = previews.target(of: newID) {
            // W18：一步里几张卡摆完才逐张通知 ⇒ 接口名读预览自己登记的（`currentCall` 那时已经是 nil），只往前顶（比它先登记的）。
            old = toolLoop.segmentPreviewIDs(tool: tool).filter { id in
                id != newID && previews.outcome(id) == nil && previews.confirmCard(id) != nil && previews.target(of: id) == target
                    && previews.registered(id, before: newID)
            }
        }
        guard !old.isEmpty else { return }
        let lang = env.lang()
        let retired = retire(old, sub: KeeperConversationCopy.retiredReplaced(lang), reason: "replaced", lang: lang)
        toolLoop.noteRetired(retired, reason: "replaced", by: newID)
    }

    /// 新的一张草稿卡（工具那条路）顶掉哪几张还摆着的草稿卡。R1-13「新的一张顶掉旧的」是给改口用的（下一句「改成 35」模型重提一张），
    /// ⛔ 不许落在同一句话里的另一笔上（文件桥试跑 trial-03：「午饭 15，咖啡 3.5」第一张到点没按、第二张摆出来把第一张收了）：
    /// · 同一步里并排提的几张 ⇒ 不同的几笔，互不顶（`AssistantToolStep.parkedDrafts`）；
    /// · 同一句（同一轮）、后面的步又提一张 ⇒ 只有「同一笔的重提」才顶：同一种账、同一个币种、同一天、同一个商户（商户两边都写了才算；
    ///   一模一样的那种 `propose_receipt` 自己就不摆第二张）；商户没写的认不出是不是同一笔，不顶；
    /// · 别的轮次提的（下一句改口，模型重提一张）⇒ 第五批 W18 跟进（总控 11-15 定的；防「旧卡新卡都摆着、用户两张都按、记重了」）：
    ///   a 线上只有一张还摆着的草稿 ⇒ 照改前顶掉它（R1-13 原样：改日子、改币种、改成进账、旧卡没商户、商户不同，都顶）；
    ///   b 线上摆着几张 ⇒ 和新卡同一个商户的顶掉（日子、币种、金额、哪种账都可以变）；有一边没写商户的认不出 ⇒ 也顶掉（宁可多收一张）；
    ///     只有两边都写了商户、而且商户不一样的才留着（`sameMerchantOrUnknown`）。
    ///   （W18 第一版这里用的是整张 `sameEntry`：改日子 / 币种的改口会让新旧两张都摆着，跟进时改掉。）
    /// · 只往前顶：比新卡后登记的不顶（W18：一步里几张卡一次摆出来、摆完才逐张通知，通知第一张时第二张已经在线上了）。
    /// 掌柜引擎那条路摆的草稿（`afterEngineReply`）不走这里，照旧。
    private func supersededDrafts(by newID: String) -> [String] {
        let previews = services.previews
        let step = toolLoop.currentStep
        defer { step?.parkedDrafts.insert(newID) }
        guard let new = previews.draftCard(newID) else { return [] }
        let newTurn = previews.turn(of: newID)
        // 线上还摆着、比新卡先登记、不是这一步并排的草稿。
        let live = previews.pendingDraftIDs.compactMap { id -> (id: String, card: KeeperDraftCardModel, sameTurn: Bool)? in
            guard id != newID, step?.parkedDrafts.contains(id) != true, previews.registered(id, before: newID),
                  let card = previews.draftCard(id) else { return nil }
            let turn = previews.turn(of: id)
            return (id, card, newTurn != nil && turn === newTurn)
        }
        return live.filter { old in
            if old.sameTurn { return Self.sameEntry(old.card.draft, new.draft) }       // c：同一句里照整张表
            if live.count == 1 { return true }                                         // a：只有一张，照改前
            return Self.sameMerchantOrUnknown(old.card.draft, new.draft)               // b
        }.map(\.id)
    }

    /// 别的轮次、线上几张草稿时「这张算不算被改口的那张」：同一个商户（不分大小写、去首尾空白），或者有一边没写商户（认不出）。
    static func sameMerchantOrUnknown(_ a: ReceiptDraft, _ b: ReceiptDraft) -> Bool {
        let name = { (d: ReceiptDraft) in (d.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return name(a).isEmpty || name(b).isEmpty || name(a) == name(b)
    }

    /// 同一句话里后面一步提的那张是不是前面那一笔的重提（见 `supersededDrafts`）。
    static func sameEntry(_ a: ReceiptDraft, _ b: ReceiptDraft) -> Bool {
        let name = { (d: ReceiptDraft) in (d.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard a.entry == b.entry, a.currencyCode == b.currencyCode, !name(a).isEmpty, name(a) == name(b) else { return false }
        return StreetClock.dayKey(a.date) == StreetClock.dayKey(b.date)
    }

    /// 收起几张还摆着的卡（不写库），回真的收成了的那几张。工具那条路的卡之后了结的事件多带 `withdrawn`。
    @discardableResult
    private func retire(_ ids: [String], sub: String, reason: String, lang: String) -> [String] {
        let previews = services.previews
        let retired = ids.filter { id in
            previews.retire(id, sub: sub, turn: turn(holdingPreview: id), lang: lang, now: previews.clock())
        }
        toolLoop.noteRetired(retired, reason: reason)
        return retired
    }

    private func lastDraft(in turn: KeeperChatTurn) -> KeeperDraftCardModel? {
        for block in turn.blocks.reversed() {
            if case .draft(let card) = block { return card }
        }
        return nil
    }

    /// 摆着这张卡的那一轮。
    private func turn(holdingPreview id: String) -> KeeperChatTurn? {
        chat.turns.last { turn in
            turn.blocks.contains { block in
                switch block {
                case .draft(let card): return card.previewID == id
                case .confirm(let card): return card.previewID == id
                default: return false
                }
            }
        }
    }

    // MARK: - 会话流里找东西

    /// 「再试一次」是哪一轮的：最近一轮、你说的就是这句、带着那颗「再试一次」。
    private func retryTurn(_ utterance: String) -> (KeeperChatTurn, UUID)? {
        for turn in chat.turns.reversed() where turn.said == utterance {
            for block in turn.blocks {
                if case .picks(let picks) = block, picks.items.contains(where: { $0.target == .retry(utterance: utterance) }) {
                    return (turn, picks.id)
                }
            }
        }
        return nil
    }

    private func turn(containing blockID: UUID) -> KeeperChatTurn? {
        chat.turns.last { turn in turn.blocks.contains { $0.id == blockID } }
    }

    private func latestNeedsCloud() -> (KeeperChatTurn, KeeperNeedsCloudModel)? {
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                if case .needsCloud(let model) = block { return (turn, model) }
            }
        }
        return nil
    }

    private func lastConfirm(in turn: KeeperChatTurn) -> KeeperConfirmCardModel? {
        for block in turn.blocks.reversed() {
            if case .confirm(let card) = block { return card }
        }
        return nil
    }

    // MARK: - 小件

    /// 两只引擎、工具循环、这里共读的钟 / 语言 / 端侧就绪。
    private final class Env {
        var clock: () -> Date
        var lang: () -> String
        var onDeviceReady: () -> Bool
        init(clock: @escaping () -> Date, lang: @escaping () -> String, onDeviceReady: @escaping () -> Bool) {
            self.clock = clock
            self.lang = lang
            self.onDeviceReady = onDeviceReady
        }
    }

    /// `submit` 在门口等：办完或停在卡上开一次（开过的再开什么都不做）。
    private final class Gate {
        var continuation: CheckedContinuation<Void, Never>?
        var opened = false
        func open() {
            guard !opened else { return }
            opened = true
            continuation?.resume()
            continuation = nil
        }
    }
}

/// 评测入口看的一句话的去向（`KeeperConversation.onTrace`；第四轮 W7b 照 W9-NOTES §9 S1 原样加的）。
enum KeeperConversationTrace {
    /// 放手的闸的判定；nil = `forcesTools` 命中，没问闸。
    case gate(String, KeeperHandoff.Decision?)
    case escalated(String, KeeperEscalationReason)
    case landed(String, AssistantLoopOutcome)
}
