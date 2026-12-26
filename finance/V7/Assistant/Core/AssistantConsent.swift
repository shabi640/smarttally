//
//  AssistantConsent.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.7；归属：总控。文案定稿归单元 F1）
//
//  「联网同意」和由它决定的「掌柜用哪个大脑」（用户裁定，docs/v7/ai/RULINGS.md A4 / A7）：
//  · 同意（第三轮起：**而且订阅着**，RULINGS F8-32 / 35）→ 云端 Claude：规则 → 云端抽取 → 掌柜办不了的升级到带工具的那条路；
//    同意了但没订阅 = 下面「不同意」那两行的落点，一个字节不出设备；
//  · 不同意 → 现有的端侧掌柜（`LiveKeeperModel`，Apple 智能），提示词 / schema 一个字不动；它办不了的回「要联网」；
//  · 没同意、设备又没有 Apple 智能 → 只剩规则那几步，其余回「要联网」；手动记账照常；
//  · 同意了但没网 / 请求失败 → 说「现在连不上」+「再试一次」，⛔ 不自动退回端侧。
//  同意只问一次（第一次用掌柜时，在掌柜频道里摆稿图 88 的同意卡），设置里能改（能撤回）。
//
//  存在哪：App Group suite（`StreetSettings.defaults`），键带 `v7.` 前缀。⚠️ 这两个键不在 `StreetSettings.Key.all` 里
//  （那份文件归数据层），要清干净请调 `AssistantConsentStore.reset()`。
//

import Foundation

/// 用户对「掌柜联网」的答复。
enum AssistantConsent: String, CaseIterable, Sendable {
    /// 还没问过（第一次用掌柜时问）。
    case undecided
    /// 好，可以。
    case granted
    /// 先不用。
    case declined
}

enum AssistantConsentStore {

    static let consentKey = "v7.assistantConsent"
    static let decidedAtKey = "v7.assistantConsentAt"

    static var defaults: UserDefaults { StreetSettings.defaults }

    static var current: AssistantConsent {
        get { defaults.string(forKey: consentKey).flatMap(AssistantConsent.init(rawValue:)) ?? .undecided }
        set { set(newValue, now: StreetClock.now()) }
    }

    /// 什么时候答的（设置页那一行的小字用）；没答过 = nil。
    static var decidedAt: Date? { defaults.object(forKey: decidedAtKey) as? Date }

    static func set(_ consent: AssistantConsent, now: Date) {
        if consent == .undecided {
            reset()
        } else {
            defaults.set(consent.rawValue, forKey: consentKey)
            defaults.set(now, forKey: decidedAtKey)
        }
    }

    /// 回到「没问过」（单测；以后的「重新问我」）。
    static func reset() {
        defaults.removeObject(forKey: consentKey)
        defaults.removeObject(forKey: decidedAtKey)
    }
}

/// 掌柜这一句交给谁。
enum AssistantBrainKind: String, Sendable {
    /// 云端 Claude（经转发服务）。
    case cloud
    /// 端侧掌柜（Apple 智能）。
    case onDevice
    /// 只有规则（没同意、也没有 Apple 智能）。
    case rulesOnly
}

enum AssistantBrainPolicy {
    /// RULINGS A4 的那张表 + F8-32 / 35（第三轮 S1）：**同意了联网、而且订阅着**才走云端；
    /// 同意了但没订阅（没订过 / 到期 / 退款 / 过了宽限期）与「没同意」是同一套落点 —— 端侧，没有端侧就只剩规则。
    /// `undecided` 不该走到这里（先摆同意卡）；真走到了按「没同意」算。
    /// `entitled` 默认 true 只为了让不关心订阅的老调用点（单测里的表）照旧；会话编排每一句都现读订阅再传进来。
    static func brain(consent: AssistantConsent, entitled: Bool = true, onDeviceReady: Bool) -> AssistantBrainKind {
        if cloudAllowed(consent: consent, entitled: entitled) { return .cloud }
        return onDeviceReady ? .onDevice : .rulesOnly
    }

    /// 此刻许不许出设备：两样都过才许（F8-35「两样都过才真的联网」）。
    static func cloudAllowed(consent: AssistantConsent, entitled: Bool) -> Bool {
        consent == .granted && entitled
    }

    /// 「掌柜现在是不是联网的」—— 给照实说话的地方用（`get_settings` 的 `keeper_online`、关于页那两句）：同意了且订阅着。
    /// 订阅这一半读 `SubscriptionGate`（任何线程都能读；`SubscriptionCenter.shared` 建出来之前 = 没订着）。
    static var keeperOnline: Bool {
        cloudAllowed(consent: AssistantConsentStore.current, entitled: SubscriptionGate.cloudEntitled)
    }
}

/// 同意卡上的字：稿图 88 的那张卡（中文照 screens.html，英文照 i18n-en-4.js）+ RULINGS A7 加的两处（原来点名 Anthropic，2026-11-18 起改说「掌柜 AI」；写明查到的小票也会发）
/// + RULINGS E1 的按设备分两句（标题、「先不用」那一行）+ RULINGS H3-85（「会发出去」按类别写全，第四轮 W7 改）。
/// **定稿：单元 F1（2026-11-11）**，依据与两种设备下的全文见 `docs/v7/ai/F1-NOTES.md`；
/// 发什么 / 不发什么与隐私文字的对照见 `docs/v7/ai/PRIVACY-DRAFT.md` §1。A3 的视图只读这里，不自己写字。
/// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
enum AssistantConsentCopy {

    /// 页眉右边（顶替「No.P-82」的位置）。
    static func tag(_ lang: String) -> String {
        L("只问这一次 · 设置里能关", "ASKED ONCE · OFF IN SETTINGS", lang)
    }

    /// 标题（RULINGS E1）：没有 Apple 智能 = 稿图原句（不联网真的听不懂）；有 = 不联网也听得懂一部分，联网听懂更多。
    static func title(onDeviceReady: Bool, _ lang: String) -> String {
        onDeviceReady
            ? L("掌柜联网能听懂更多", "Online, the Keeper understands more", lang)
            : L("掌柜要联网才听得懂", "The Keeper goes online to understand you", lang)
    }

    /// 不分设备的写法 = 稿图原句（没有 Apple 智能那一句）。新代码请传 `onDeviceReady`。
    static func title(_ lang: String) -> String { title(onDeviceReady: false, lang) }

    /// 标题下面那行灰字。稿图是「发给云端的模型」，这里写「掌柜 AI（第三方服务）」、不点名收的一方（苹果审核条款 5.1.2(i)：交给第三方 AI 之前写明交给谁，
    /// 这里写明是第三方服务；具体是谁，关于页、帮助、隐私政策里点名）。
    /// R7A（2026-11-17 上架审核，UI-SPEC §3.27 第 6 件①，RULINGS H5-124 第 8 小点）：原来后面还有半句「读完就回来」，和事实对不上
    /// （Anthropic 那边留多久不是「读完就走」），去掉；留多久单起一行（`keptFor`）。英文照设计补稿 `i18n-en-11.js`。
    /// R8A（2026-11-17 第七轮，UI-SPEC §3.28 第 3 件）：日本等地要「同意之前告知」去哪国，这一行是整张卡最先读到的一句，所以写明「发到美国」
    /// （设计的字，所有者定的）；「发到美国」成立有一个前提：转发服务发给 Anthropic 的每个请求顶层带 `inference_geo: "us"`
    /// （Anthropic 文档：不带时推理默认 global、可能在任何可用地区跑；转发服务那一路是 R8B，在做）。
    /// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
    static func said(_ lang: String) -> String {
        L("你说的话会发到美国，给掌柜 AI（第三方服务）去读",
          "What you say goes to the US, for Keeper AI (a third-party service) to read", lang)
    }

    /// 「会发出去」那一行。稿图是「你这句话 · 店名 · 商户名单 · 用到的几个数」，这里加了查到的小票（RULINGS A7）和小票上的
    /// 地点名、付款卡名（RULINGS F2-8：读取接口 `get_receipt` 有就给、`find_receipts` 点名才给，见 `Core/AssistantRows.swift`）；
    /// 「商户名单」拿掉了（总控 11-11）：抽取那条路实际不发账本里的商户名单（`AIF3ClaudeKeeperModelTests` 钉着），卡上写了反而不实。
    /// 第四轮（RULINGS H3-85，改了 F10-77）：掌柜查到的不只小票 —— 按类别写全，中文是用户定的原字；英文照同样的类别、同样的先后，
    /// 叫法照 UI-SPEC §12 与现有英文（IOU、fixed bills、income、savings goals、warranty、History 里的改动记录写 change history）。
    /// 英文的「商家」写 merchant、不写稿图词汇表里的 place（界面上那一格叫 Place）：同一个括号里还有 place name，place 会和它混。
    /// 「查到的账」英文写 records（同一张卡「不会发」那一行是 the whole ledger）。
    /// 帮助 `keeper.cloud_consent` 同一个写法；关于页、设置里「掌柜联网」那一行的小字是同一件事的简写，跟着改成「你说的话和（它）查到的账」/
    /// "what you say and the records it looks up"（总控照 H3-85 推的同类，待用户过目；`docs/v7/ai/W7-NOTES.md` 第 11 节）。
    /// 第四轮 W7b：英文换成设计补稿 `i18n-en-7.js` 的那一句（类别和先后与中文一致；原来是 W7 写的 "this sentence · shop names ·
    /// records the Keeper looks up: … place name, card name … items under warranty …"）。帮助那一段的英文没动（这一批不碰帮助）。
    /// R7A（2026-11-17 上架审核，UI-SPEC §3.27 第 6 件③，RULINGS H5-124 第 8 小点）：设计把这一栏分成四小行（补了「每句带一行背景」和「订阅」两样，
    /// 字太多、连成一段没法读），每行打头两三个字说这一行是什么；原来打头的「你这句话」「店名」和结尾的「用到的几个数」都还在，只是各归各的小行。
    /// 类别那一串是用户定的原字（H3-85），一个没少；英文照设计补稿 `i18n-en-11.js`。卡上一小行一个 `Text`（`sentLines`），不加粗。
    /// `sent(_:).value` 是各小行用换行连起来的一整段（别的测试、帮助对照用它按类别查）。
    /// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
    /// 「会发出去」第 5 小行（刷卡定店）是同一天所有者点过头的字。
    static func sentLines(_ lang: String) -> [String] {
        [L("你说的话：这一句，连同这段对话前面几轮（你说的和掌柜答的）",
           "What you say: this message and this chat's earlier turns", lang),
         L("掌柜查到的账：小票（商家、金额、日期、备注、地点名、付款卡名）、欠条和上面的人名、固定账单、进账、存钱目标、保修的物品、规则、改动记录、设置；用到的几个数",
           "What the Keeper looks up: receipts (merchant, amount, date, note, place, card), IOUs and the names on them, fixed bills, income, savings goals, warranty items, rules, change history, settings; the few numbers used",
           lang),
         L("每句带一行背景：日期、时刻和时区，语言，主币种，结账日和这一期，店名，你在看哪一页，最近一张小票的编号，摆着没按的草稿卡",
           "Context each time: date, time and time zone, language, home currency, period start and dates, shop names, current page, latest receipt number, unconfirmed drafts",
           lang),
         L("订阅：状态和续费日（取消了的是到期日）",
           "Subscription: status and renewal or expiry date", lang),
         L("刷卡记的账：没有规则的商家名和你的店名，给掌柜 AI 定店",
           "Card payments with no rule: merchant name and your shop names, for Keeper AI to pick a shop", lang)]
    }

    static func sent(_ lang: String) -> (label: String, value: String) {
        (L("会发出去", "Sent", lang), sentLines(lang).joined(separator: "\n"))
    }

    /// 「留多久」（R7A，UI-SPEC §3.27 第 6 件，RULINGS H5-124 第 8 小点）：上下排一段。
    /// 前半句「我们的服务器只转手，不留这些内容」设计请开发核过：转发服务的日志只收白名单字段、表里只有设备 / 订阅 / 用量 / 通知、没有正文
    /// （见 `docs/v7/ai/UNITS.md` R7A 第 4 条）；Cloudflare 开着代理看得到经过的内容，那归隐私政策、卡上不展开。
    /// 「默认 30 天内删掉」「违规的最长留 2 年」是设计稿 §3.27 的字；Anthropic 留存政策原文摘录在
    /// `main-session-tools-20261101/ship-1.0/compliance-check-20261116.md` §1。要是服务器哪天开始存内容，这半句要先改。
    /// 「30 天」这一句里收的一方 2026-11-18 起写「掌柜 AI」（背后是 Anthropic，它的留存政策照旧是这一句的依据）。
    /// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
    static func keptFor(_ lang: String) -> (label: String, value: String) {
        (L("留多久", "Kept for", lang),
         L("我们的服务器只转手，不留这些内容。掌柜 AI 那边默认 30 天内删掉；被它的自动审查判成违规的，最长留 2 年；法律要求时会更久。不拿去训练模型。",
           "Our server keeps none of it. Keeper AI deletes it within 30 days by default; up to 2 years if flagged for a policy violation; longer if required by law. Never used for training.",
           lang))
    }

    /// 「AI 会出错」（R7A，UI-SPEC §3.27 第 8 件）：左右排。话是模型写的，卡上的数是 App 从账本里算的，所以数以卡上和账本里的为准。
    static func canBeWrong(_ lang: String) -> (label: String, value: String) {
        (L("AI 会出错", "AI can be wrong", lang),
         L("掌柜的话是 AI 写的，会说错；数以卡上和账本里的为准",
           "AI-written words can be wrong; for numbers, trust the cards and the ledger", lang))
    }

    /// 「发到哪」（R8A，UI-SPEC §3.28 第 3 件）：左右排，排在「不会发」和「留多久」中间。收的一方在美国（背后是 Anthropic，卡上写「掌柜 AI」）；
    /// 路上经过一家美国网络公司（实际是 Cloudflare，卡上不点名；它开着代理、看得到经过的内容，点同意之前该让人知道）。
    /// 值的字不照稿图 88 的「路上经过美国公司 Cloudflare」，照所有者 2026-11-17 定的（总控转述，原话「都按建议」；建议项是「路上经过 Cloudflare（美国公司，在离你最近的机房转发）」这类说法，
    /// 裁定原文由总控记进 `RULINGS.md`）：Cloudflare 把请求「在离你最近的机房转发」，所以不写「在美国转发」。事实依据是
    /// `main-session-tools-20261101/ship-1.0/compliance-check-20261116.md` 末尾 2026-11-17 10:18 那一节（Cloudflare 架构文档：请求由离用户最近的节点接手、
    /// 先在那儿解密转发，不一定在美国）和隐私政策第 11 节。中英的具体字由领班照所有者定的意思拟，待所有者过目（行名 "Sent to" 照设计词典 `i18n-en-11.js`）。我们自己的转发服务器（经营者自己的机器）卡上不写，归隐私政策。
    /// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
    static func sentTo(_ lang: String) -> (label: String, value: String) {
        (L("发到哪", "Sent to", lang),
         L("美国的掌柜 AI，路上经过一家美国网络公司，在离你最近的机房转发",
           "Keeper AI in the US, via a US network firm at its data centre nearest you", lang))
    }

    /// 「隐私政策」那一行（R7A，UI-SPEC §3.27 第 6 件②；R8A 第七轮 §3.28 第 4 件改右边）：左边行名，右边一句话 =「同意之前请看：」（`lead`，正文字、不画线）
    /// +「到了美国怎么保护」（`link`，链接字：加粗 + 2pt 黑下划线）+ 一个空格和 `privacyArrow`（不加粗不画线）。
    /// 为什么写「同意之前请看」：日本个人信息保护委员会问答 Q12-10 允许把要告知的内容放在网页上给个链接，条件是链接放在容易看到的地方、
    /// 而且在同意之前明着请本人先确认；光放一条「打开看全文」不够（设计核的是转述，原文由合规那一路再对；见 UI-SPEC §3.28 第 4 件）。
    /// 英文的 lead 末尾带一个空格（"Read first: "），中文的冒号后面不留空格。整行能点，点了开隐私政策网页第 11 节（`privacyURL(_:)`）。
    static func privacyPolicy(_ lang: String) -> (label: String, lead: String, link: String) {
        (L("隐私政策", "Privacy policy", lang),
         L("同意之前请看：", "Read first: ", lang),
         L("到了美国怎么保护", "safeguards in the US", lang))
    }

    /// 链接字后面的箭头（不加粗、不画线）。
    static let privacyArrow = "›"

    /// 「隐私政策」那一行点了去的网址：隐私政策网页第 11 节「发到美国的数据」，按界面语言挑锚点（`AboutInfo.privacyUSTransferURL(lang:)`）。
    /// 主机和路径和订阅页底下、关于页那两条同一处（`AboutInfo.privacyURL`），这里只转手、不另写一份网址。
    static func privacyURL(_ lang: String) -> URL { AboutInfo.privacyUSTransferURL(lang: lang) }

    /// 「不会发」那一行（RULINGS F2-8）：稿图是「整本账 · 位置 · 备份 · 小票照片」，「位置」去掉了 —— 小票的地点名会发（上一行）。
    /// 经纬度不进任何接口（`AssistantRows` 文件头），卡上不单列。
    static func notSent(_ lang: String) -> (label: String, value: String) {
        (L("不会发", "Never sent", lang),
         L("整本账 · 备份 · 小票照片", "the whole ledger · backups · photos", lang))
    }

    /// 「先不用」那一行（RULINGS E1）：有 Apple 智能 = 掌柜先用手机自带的；没有 = 掌柜先歇着。两种都留稿图那句「点招牌手记、搜索、账本照常」。
    /// 第四轮 W7b：英文照稿图 `i18n-en-7.js`（有 Apple 智能那一句；原来 "use Apple Intelligence on this phone for now, which can do less;
    /// sign logging, search and ledger still work"）。没有 Apple 智能那一句稿图没画英文，照同一个写法推的（W7b 写的，待用户过目）。
    static func declineMeans(onDeviceReady: Bool, _ lang: String) -> (label: String, value: String) {
        (L("先不用", "Not now", lang),
         onDeviceReady
            ? L("先用手机自带的 Apple 智能，能办的少一些；点招牌手记、搜索、账本照常",
                "On-device Apple Intelligence does less; logging, search and the ledger as usual", lang)
            : L("掌柜先歇着；点招牌手记、搜索、账本照常",
                "The Keeper takes a break; logging, search and the ledger as usual", lang))
    }

    static func decline(_ lang: String) -> String { L("先不用", "Not now", lang) }
    static func accept(_ lang: String) -> String { L("好，可以", "OK, go ahead", lang) }

    /// 端侧 / 规则办不了时那一句（RULINGS A4）。英文照新稿 `i18n-en-7.js` 原字（第三轮 S5 收尾；原来 "I need to go online to answer that one."）。
    static func needsCloud(_ lang: String) -> String {
        L("这句要联网才答得了。", "This one needs the Keeper online.", lang)
    }
    /// 上面那句下面的钮（点了摆出同意卡）。英文照新稿 `i18n-en-7.js`（原来 "Let the Keeper go online"）。
    static func turnOn(_ lang: String) -> String { L("让掌柜联网", "Take the Keeper online", lang) }

    /// 同意了但连不上（稿图 88 原句）。
    static func offline(_ lang: String) -> String {
        L("现在连不上，这句我答不了。点招牌手记、搜索、账本都照常。",
          "Can't connect right now, so I can't answer this one. Logging from a sign, search and the ledger all still work.", lang)
    }
    static func retry(_ lang: String) -> String { L("再试一次", "Try again", lang) }
}
