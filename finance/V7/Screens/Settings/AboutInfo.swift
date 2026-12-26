//
//  AboutInfo.swift
//  finance · v7 屏幕组 U7（72 关于）
//
//  关于页的真实值（总纲 §1 末段：隐私政策 / 条款 / 反馈邮箱 / 评分 / iOS 27 / 开源许可三款 OFL 字体）：
//  · 评分：「给个好评」直接打开商店的写评价页（`reviewURL`），不调系统评分弹窗；系统评分只在第 7 次收摊之后请一次（`DayCloseReviewAsk`）。
//  · 版本、构建号、最低系统从 Bundle 的 Info.plist 读（CFBundleShortVersionString / CFBundleVersion / MinimumOSVersion）；
//    「2026.11」与「© 2026」= 这一份 App 可执行文件的修改日期（构建出来的那天），读不到退 `StreetClock.now()`。
//  · 开源许可：读 bundle 里的 `OFL.txt`（P0-B 把三款字体的许可合成一份，`<文件名>` + 一行 `===` 起一节）。
//  · 诊断信息：设备、系统、版本、各表行数 —— ⛔ 不含金额、商家、备注（「不含账目」）。纯函数拼字，单测钉着。
//

import Foundation
import SwiftData
import UIKit

struct AboutInfo: Equatable {
    var version: String
    var build: String
    /// 最低系统的大版本（"27"）
    var minimumOS: String
    /// 这份 App 构建出来的年 / 月
    var builtYear: Int
    var builtMonth: Int

    static let privacyURL = URL(string: "https://smarttally.bid/privacy")!
    static let termsURL = URL(string: "https://smarttally.bid/terms")!
    /// 「给个好评」打开的 App Store 写评价页（苹果文档推荐的写法 `?action=write-review`）。App 上架前这个链接打不开商店页是正常的，不为此加任何额外逻辑。
    static let reviewURL = URL(string: "https://apps.apple.com/app/id6802028480?action=write-review")!
    static let feedbackEmail = "limingzhou53@gmail.com"

    /// 隐私政策网页第 11 节「发到美国的数据」的两个锚点（R8A：同意卡上「隐私政策」那一行点了直接开这一节）。
    /// 网页是英文在前、中文在后的一张，同一张网页不能有两个同名 id，所以中文那一节另有一个 `-zh` 的：
    /// 写在隐私政策 Markdown 的第 11 节标题行尾（`{#us-transfer}` / `{#us-transfer-zh}`），改标题文字不会变；
    /// 出处 `docs/v7/launch/site/README.md` 第 45 行（`build.py` 会查重名）。网页由所有者自己放上去，改锚点名两边要一起改。
    static let usTransferAnchor = "us-transfer"
    static let usTransferAnchorZH = "us-transfer-zh"

    /// 隐私政策网页第 11 节的网址：在 `privacyURL` 上加 fragment（主机和路径只在 `privacyURL` 那一处写）。按界面语言挑锚点：
    /// `lang` 以 `zh` 开头 → 中文那一节，其余一律英文（只做中英，同 `L()` 的口径）。
    static func privacyUSTransferURL(lang: String) -> URL {
        var parts = URLComponents(url: privacyURL, resolvingAgainstBaseURL: false)
        parts?.fragment = lang.hasPrefix("zh") ? usTransferAnchorZH : usTransferAnchor
        return parts?.url ?? privacyURL
    }

    /// 隐私政策网页「发到中国内地的数据」那一节的两个锚点（下一版 · 中国内地：内地那张同意卡上「隐私政策」那一行点了开这一节）。
    /// 写法同上面美国那两个：同一张网页不能有两个同名 id，所以中文那一节另有一个 `-zh` 的。网页由所有者自己上线，名字两边要一起改。
    static let cnTransferAnchor = "cn-transfer"
    static let cnTransferAnchorZH = "cn-transfer-zh"

    /// 隐私政策网页内地那一节的网址：写法同 `privacyUSTransferURL`（主机和路径只在 `privacyURL` 那一处写）。
    static func privacyCNTransferURL(lang: String) -> URL {
        var parts = URLComponents(url: privacyURL, resolvingAgainstBaseURL: false)
        parts?.fragment = lang.hasPrefix("zh") ? cnTransferAnchorZH : cnTransferAnchor
        return parts?.url ?? privacyURL
    }

    /// 小字里印的域名（不带 https:// 与末尾的 /）。
    static var privacyDisplay: String { display(privacyURL) }
    static var termsDisplay: String { display(termsURL) }

    static func display(_ url: URL) -> String {
        var s = url.absoluteString
        for prefix in ["https://", "http://"] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// 「2026.11」
    var builtStamp: String { String(format: "%04d.%02d", builtYear, builtMonth) }

    static var current: AboutInfo { read(Bundle.main) }

    static func read(_ bundle: Bundle) -> AboutInfo {
        let info = bundle.infoDictionary ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String) ?? "1.0"
        let build = (info["CFBundleVersion"] as? String) ?? "1"
        let minOS = (info["MinimumOSVersion"] as? String) ?? "27.0"
        let major = minOS.split(separator: ".").first.map(String.init) ?? minOS
        let built = builtDate(bundle) ?? StreetClock.now()
        let parts = StreetClock.calendar.dateComponents([.year, .month], from: built)
        return AboutInfo(version: version, build: build, minimumOS: major,
                         builtYear: parts.year ?? 2026, builtMonth: parts.month ?? 1)
    }

    /// 可执行文件的修改日期 = 这一份构建出来的时刻。
    private static func builtDate(_ bundle: Bundle) -> Date? {
        guard let url = bundle.executableURL else { return nil }
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}

// MARK: - 隐私那两句（F1；第三轮 S4 照新稿 383eaeea）

/// 关于页（72）黑块右下那句与掌柜纸白那句。新稿（RULINGS F2-8「按掌柜联没联网两种情况写」的设计同步）把两种情况写在同一句里，
/// 不再按此刻联没联网二选一：
/// 黑块「账都在你手机里」；掌柜「账都在你手机里，备份你自己导；删了 App 账就没了，所以先导出。**掌柜没联网**：用手机自带的，不上传任何一张小票。
/// **掌柜联网了**：你说的话和它查到的账发给掌柜 AI 去读，掌柜 AI 用的是美国 Anthropic 公司的 Claude；整本账、备份、小票照片不发。」（「位置只存本地」去掉，F2-8。）
/// 第四轮 W7（总控照 RULINGS H3-85 推的同类，待用户过目）：联网那一截「查到的小票」改「查到的账」—— 发出去的不止小票，和同意卡「会发出去」那一行对上；
/// 英文同那一行用 records。设计补稿 9e7dab59 已把稿图 72 改成同一句（中英逐字相同）；没联网那半句「不上传任何一张小票」不动。
/// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
/// 这一页照旧点名，并在「掌柜 AI」后面加一句，把它和「美国 Anthropic 公司的 Claude」连起来。
enum AboutPrivacyCopy {

    // 原来的 `isOnline`（按此刻联没联网二选一）随新稿拿掉了；别处照实说话用 `AssistantBrainPolicy.keeperOnline`。

    /// 黑块右下（capR）。
    static func strip(lang: String) -> String {
        L("账都在你手机里", "Your books stay on your phone", lang)
    }

    /// 掌柜那句（纸白气泡）与加粗的两截。显示用的那一区（`KeeperRegion.current`）。
    static func keeperLine(lang: String) -> (text: String, bold: [String]) {
        keeperLine(lang: lang, region: KeeperRegion.current)
    }

    /// 按区写（下一版 · 中国内地）。`.us` = 原来那一句，一字不变（下面 `usKeeperLine`）；`.cn` 见 `cnKeeperLine`。
    /// `filingClause`：接在模型名后面的备案那一小句；nil = 取 `CNMainlandFiling.modelClause(lang)`（值现在是空串 ⇒ 不显示）；单测传 "" 或带测试号的一句。
    static func keeperLine(lang: String, region: KeeperRegion, filingClause: String? = nil) -> (text: String, bold: [String]) {
        switch region {
        case .us: return usKeeperLine(lang: lang)
        case .cn: return cnKeeperLine(lang: lang, filingClause: filingClause ?? CNMainlandFiling.modelClause(lang))
        }
    }

    /// 内地那一句（所有者 2026-11-24：内地掌柜联网改走阿里云的通义千问；关于页照旧点名）。加粗的两截 `off` / `on` 照旧。
    /// 模型名出处：https://help.aliyun.com/zh/model-studio/qwen3-8-flash（「Qwen3.8-Flash 是通义千问多模态大模型」；调用名 qwen3.8-flash）。
    /// 没联网那半句说「不用 AI」：内地店面不调手机上的 Apple 模型（`KeeperRegion.onDeviceModelAllowed`）。
    /// 备案那一小句（`filingClause`）放在模型名后面：中文「，备案名称「…」，备案号 …」、英文「, registered as …, filing No. …」，两样没填 = 空串 = 这一截不出现。
    private static func cnKeeperLine(lang: String, filingClause clause: String) -> (text: String, bold: [String]) {
        let off = L("掌柜没联网", "Keeper offline", lang)
        let on = L("掌柜联网了", "Keeper online", lang)
        let text = L("账都在你手机里，备份你自己导；删了 App 账就没了，所以先导出。\(off)：不用 AI，不上传任何一张小票。\(on)：你说的话和它查到的账经我们在英国的服务器，发到中国内地给掌柜 AI 去读，掌柜 AI 用的是阿里云的通义千问 Qwen3.8-Flash 模型\(clause)；整本账、备份、小票照片不发。",
                     "Your books stay on your phone and backups are yours to export; deleting the app deletes them, so export first. \(off): no AI is used and no receipt is uploaded. \(on): what you say and the records it looks up go via our server in the UK to Keeper AI in mainland China, which runs on Alibaba Cloud's Tongyi Qianwen model Qwen3.8-Flash\(clause); the full ledger, backups and receipt photos never do.",
                     lang)
        return (text, [off, on])
    }

    /// 美国那一句 = 下一版之前的原句（一字没动，只是挪进了这个函数）。
    private static func usKeeperLine(lang: String) -> (text: String, bold: [String]) {
        let off = L("掌柜没联网", "Keeper offline", lang)
        let on = L("掌柜联网了", "Keeper online", lang)
        let text = L("账都在你手机里，备份你自己导；删了 App 账就没了，所以先导出。\(off)：用手机自带的，不上传任何一张小票。\(on)：你说的话和它查到的账发给掌柜 AI 去读，掌柜 AI 用的是美国 Anthropic 公司的 Claude；整本账、备份、小票照片不发。",
                     "Your books stay on your phone and backups are yours to export; deleting the app deletes them, so export first. \(off): it uses the phone's built-in model and uploads no receipt. \(on): what you say and the records it looks up go to Keeper AI, which runs on Claude by Anthropic in the US; the full ledger, backups and receipt photos never do.",
                     lang)
        return (text, [off, on])
    }
}

// MARK: - 内地的 App 备案号（下一版 · 中国内地）

/// 关于页底下的「App 备案号」那一行（工信部信管〔2023〕105 号第（八）条：App 主办者在 App 显著位置标明备案编号，并在备案编号下方链接备案系统网址）。
/// 纯函数：这一区不是 cn、或号码去空白后为空 ⇒ nil（整行不出现）；否则 行名「App 备案号」/ "App filing No."、值 = 号码、小字 = 备案系统的域名
/// （点这一行开 `CNMainlandFiling.filingSystemURL`，由 `AboutPage` 接）。号码现在是空串（所有者还没拿到），所以今天任何一区都不出现。
enum AboutCNFiling {
    static func icpRow(lang: String, region: KeeperRegion = KeeperRegion.current,
                       number: String = CNMainlandFiling.appFilingNumber) -> (label: String, value: String, small: String)? {
        let shown = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard region == .cn, !shown.isEmpty else { return nil }
        return (L("App 备案号", "App filing No.", lang), shown, CNMainlandFiling.filingSystemDisplay)
    }
}

// MARK: - 开源许可

enum OpenSourceLicenses {

    struct Section: Equatable, Identifiable {
        /// 「Anton-Regular.ttf」这一行（节标题）
        var title: String
        var body: String
        var id: String { title }
    }

    /// bundle 里的 OFL.txt（P0-B：`finance/Resources/Fonts/OFL.txt`，三款字体合一份）。
    static func load(_ bundle: Bundle = .main) -> [Section] {
        guard let url = bundle.url(forResource: "OFL", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return parse(text)
    }

    /// 按「一行标题 + 下一行全是 `=`」切节；标题前面的空行不算。没有节标题的整份当一节。
    static func parse(_ text: String) -> [Section] {
        let lines = text.components(separatedBy: .newlines)
        var heads: [Int] = []
        for i in 1..<max(lines.count, 1) {
            let rule = lines[i].trimmingCharacters(in: .whitespaces)
            let title = lines[i - 1].trimmingCharacters(in: .whitespaces)
            if rule.count >= 3, rule.allSatisfy({ $0 == "=" }), !title.isEmpty { heads.append(i - 1) }
        }
        guard !heads.isEmpty else {
            let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return body.isEmpty ? [] : [Section(title: "OFL", body: body)]
        }
        return heads.enumerated().map { n, start in
            let end = n + 1 < heads.count ? heads[n + 1] : lines.count
            let body = lines[(start + 2)..<max(start + 2, end)].joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Section(title: lines[start].trimmingCharacters(in: .whitespaces), body: body)
        }
    }
}

// MARK: - 诊断信息

struct AboutDiagnostics: Equatable {
    var version: String
    var build: String
    /// 机型代号（"iPhone18,1"；模拟器读 SIMULATOR_MODEL_IDENTIFIER）
    var device: String
    /// 「iOS 27.2」
    var system: String
    var language: String
    var homeCurrency: String
    var billingDay: Int
    /// 各表行数（表名的中英文 + 行数），顺序固定
    var counts: [Count]
    /// 库的状态：正常 / 降级（打不开退内存库）/ 稿图数据集
    var store: Store

    struct Count: Equatable {
        var zh: String
        var en: String
        var n: Int
    }

    enum Store: Equatable { case ok, degraded, mockup }

    /// 复制 / 写进反馈邮件正文的那段字。⛔ 不含金额、商家、备注。
    func text(lang: String = AppLanguage.current) -> String {
        let zh = lang.hasPrefix("zh")
        var lines: [String] = []
        lines.append("Smart Tally \(version) (\(build))")
        lines.append(zh ? "设备 \(device) · \(system)" : "Device \(device) · \(system)")
        let day = SettingsCopy.dayValue(billingDay, lang: lang)
        lines.append(zh ? "语言 \(language) · 主币种 \(homeCurrency) · 结账日 \(day)"
                        : "Language \(language) · main currency \(homeCurrency) · month starts \(day)")
        lines.append(zh ? "各表行数（不含账目）" : "Record counts (no amounts)")
        lines.append(counts.map { "\(zh ? $0.zh : $0.en) \($0.n)" }.joined(separator: " · "))
        let storeText: String
        switch store {
        case .ok: storeText = zh ? "库 正常" : "Store ok"
        case .degraded: storeText = zh ? "库 打不开，退到了内存库" : "Store unavailable · running in memory"
        case .mockup: storeText = zh ? "库 稿图数据集" : "Store mockup fixture"
        }
        lines.append(storeText)
        return lines.joined(separator: "\n")
    }

    /// 反馈邮件的 `mailto:`（主题带版本号；正文空三行给人写字，再附诊断信息）。
    func mailURL(to email: String = AboutInfo.feedbackEmail, lang: String = AppLanguage.current) -> URL? {
        let zh = lang.hasPrefix("zh")
        let subject = zh ? "Smart Tally 反馈 · \(version) (\(build))" : "Smart Tally feedback · \(version) (\(build))"
        let divider = zh ? "—— 诊断信息（不含账目，不想附可以删掉）——" : "— Diagnostics (no amounts; delete if you prefer) —"
        let body = "\n\n\n" + divider + "\n" + text(lang: lang)
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = email
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return c.url
    }

    /// 从这台机器、这个库里读。
    @MainActor
    static func collect(context: ModelContext, info: AboutInfo = .current) -> AboutDiagnostics {
        func n<T: PersistentModel>(_ type: T.Type) -> Int { (try? context.fetchCount(FetchDescriptor<T>())) ?? 0 }
        let counts: [Count] = [
            Count(zh: "小票", en: "receipts", n: n(Transaction.self)),
            Count(zh: "店", en: "shops", n: n(TransactionCategory.self)),
            Count(zh: "规则", en: "rules", n: n(CategoryRule.self)),
            Count(zh: "固定账单", en: "bills", n: n(RecurringTemplate.self)),
            Count(zh: "章封", en: "stamps", n: n(Award.self)),
            Count(zh: "日结单", en: "day closes", n: n(DayClose.self)),
            Count(zh: "月结单", en: "statements", n: n(MonthStatement.self)),
            Count(zh: "电力", en: "power", n: n(PowerPlan.self)),
            Count(zh: "告示", en: "board", n: n(BulletinTask.self)),
            Count(zh: "街上的东西", en: "items", n: n(StreetItemState.self)),
            Count(zh: "回执", en: "history", n: n(ChangeRecord.self)),
            Count(zh: "金库目标", en: "goals", n: n(VaultGoal.self)),
            Count(zh: "保修", en: "warranties", n: n(WarrantyItem.self)),
        ]
        let shared = SharedModelContainer.shared
        let store: Store = shared.isMockupFixture ? .mockup : (shared.isDegraded ? .degraded : .ok)
        let device = UIDevice.current
        return AboutDiagnostics(version: info.version, build: info.build, device: modelIdentifier(),
                                system: "\(device.systemName) \(device.systemVersion)",
                                language: AppLanguage.current, homeCurrency: StreetSettings.homeCurrency,
                                billingDay: StreetSettings.billingDay, counts: counts, store: store)
    }

    /// 机型代号：真机 `uname` 的 machine（"iPhone18,1"），模拟器给的是 "arm64"，改读 SIMULATOR_MODEL_IDENTIFIER。
    static func modelIdentifier() -> String {
        if let sim = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !sim.isEmpty {
            return sim + " (Simulator)"
        }
        var u = utsname()
        uname(&u)
        let raw = withUnsafeBytes(of: &u.machine) { buf in
            String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self)
        }
        return raw.isEmpty ? UIDevice.current.model : raw
    }
}
