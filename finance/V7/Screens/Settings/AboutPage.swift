//
//  AboutPage.swift
//  finance · v7 屏幕组 U7（72 关于，`STRoute.about`）
//
//  screens.html 72-about：.page.full { hdrBack(设置, 关于) · blk({ k: ABOUT · 关于, right: tg(iOS 17 起, ghost), big: 1.0,
//    side: Build 1<br>2026.11, capL: Smart Tally · 街区 · 收摊, capR: 账都在你手机里 }) · sk(隐私那句, paper) ·   （新稿 383eaeea 的 capR）
//    list(隐私政策 / 使用条款 / 给个好评 / 反馈 · 写信给掌柜 / 开源许可 / 诊断信息〔复制〕) · note 居中 © … }
//  隐私那两句（黑块右下、掌柜那句）：新稿把联网 / 没联网两种情况写在同一句里（`AboutPrivacyCopy`，第三轮 S4）。
//  稿里的占位全部换成真的（总纲 §1 末段 + 简报）：iOS 27 起（Info.plist MinimumOSVersion）、版本 / 构建号 / 年月从 Bundle 读、
//  隐私政策与条款是 smarttally.bid 那一站（/privacy、/terms）、反馈写信给 limingzhou53@gmail.com（正文附诊断信息）、评分打开商店的写评价页（`AboutInfo.reviewURL`）、
//  开源许可是 bundle 里 OFL.txt 的三款字体（数也是真的：3）。
//

import SwiftUI
import SwiftData
import UIKit

struct AboutPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.stEnglish) private var en

    @State private var info = AboutInfo.current
    @State private var licenses: [OpenSourceLicenses.Section] = []
    @State private var showLicenses = false
    @State private var copied = false

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        ZStack {
            STPage(full: true) {
                STBackHeader(back: L("设置", "Settings", lang), title: L("关于", "About", lang), onBack: { router.pop() })
                STBlackBlock(k: L("ABOUT · 关于", "ABOUT", lang),
                             big: info.version,
                             side: "Build \(info.build)\n\(info.builtStamp)",
                             capL: STStripPart(L("Smart Tally · 街区 · 收摊", "Smart Tally · Street · Close up", lang)),
                             capR: STStripPart(AboutPrivacyCopy.strip(lang: lang))) {
                    STTag(L("iOS \(info.minimumOS) 起", "iOS \(info.minimumOS)+", lang), style: .ghost)
                }
                let line = AboutPrivacyCopy.keeperLine(lang: lang)
                STKeeperBubble(line.text, bold: line.bold, paper: true)
                STList {
                    STListRow(label: L("隐私政策", "Privacy policy", lang),
                              small: L("\(AboutInfo.privacyDisplay) · 收什么、不收什么、怎么删",
                                       "\(AboutInfo.privacyDisplay) · what is collected, what isn't, how to delete", lang),
                              onTap: { openURL(AboutInfo.privacyURL) })
                    STListRow(label: L("使用条款", "Terms of use", lang),
                              // 第三轮 S2b：稿图 72 这一行写明「含订阅和自动续的条款」
                              small: L("\(AboutInfo.termsDisplay) · 含订阅和自动续的条款",
                                       "\(AboutInfo.termsDisplay) · incl. subscription and auto-renewal terms", lang),
                              onTap: { openURL(AboutInfo.termsURL) })
                    STListRow(label: L("给个好评", "Rate the app", lang),
                              small: L("App Store · 喜欢就留一句", "App Store · leave a line if you like it", lang),
                              onTap: { openURL(AboutInfo.reviewURL) })
                    STListRow(label: L("反馈 · 写信给掌柜", "Feedback · write to the Keeper", lang),
                              small: L("\(AboutInfo.feedbackEmail) · 可附诊断信息",
                                       "\(AboutInfo.feedbackEmail) · attach diagnostics if you like", lang),
                              onTap: writeFeedback)
                    STListRow(label: L("开源许可", "Open-source licences", lang),
                              small: L("用到的开源库 · \(licenses.count) 个",
                                       licenses.count == 1 ? "1 library used" : "\(licenses.count) libraries used", lang),
                              onTap: { showLicenses = true })
                    STListRow(label: L("诊断信息", "Diagnostics", lang),
                              small: L("设备、系统、版本、数据条数 · 不含账目", "device, OS, version, record counts · no amounts", lang),
                              value: copied ? L("已复制", "copied", lang) : L("复制", "copy", lang),
                              onTap: copyDiagnostics)
                    // 下一版 · 中国内地：App 备案号（只在内地那一区、而且号码填了才有这一行；今天号码是空串，整行不出现）。
                    // 全 App 唯一新加的视图分支，取字与判断都在纯函数 `AboutCNFiling.icpRow` 里。
                    if let icp = AboutCNFiling.icpRow(lang: lang) {
                        STListRow(label: icp.label, small: icp.small, value: icp.value,
                                  onTap: { openURL(CNMainlandFiling.filingSystemURL) })
                    }
                }
                STNote(Self.footerLine(info: info, lang: lang), center: true)
                    .stMargin(top: 12, bottom: 24)
            }
            STSheetHost(isPresented: $showLicenses) {
                LicensesSheet(sections: licenses) { showLicenses = false }
            }
            // Duo 上宿主要铺到条那一列（暗幕连条一起压暗），面板由 `STSheetHost` 自己让开条宽一次（契约 §4）；D4 实测导航栈里的页拿到的是窗口的真安全区
            // （竖条那一边 84），宿主不横向忽略的话框已经被让掉 84、面板再让 84 就多让一份（D5-NOTES ⑥-5，写法同 `NewShopPage` 的两个宿主）。
            // 只横向、只 container：手机竖屏横向安全区是 0，这一句不起作用。
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .task {
            info = AboutInfo.current
            licenses = OpenSourceLicenses.load()
        }
    }

    // MARK: - 页底那行字

    /// 页底那行小字：「© 2026 Smart Tally · 版本 1.0 (7)」/「© 2026 Smart Tally · version 1.0 (7)」。
    /// 2026-11-17 所有者定、设计 UI-SPEC §3.27「顺带看到的两处」里点了：原来这一行中间还有「Made in London · 」
    /// （设计早先随手写的；条款定的是苏格兰法律，人不一定在伦敦），拿掉这一截；年份、版本、构建号照旧从 `info` 读。
    /// 收成一个纯函数是为了单测能逐字钉（`R7AboutFooterTests`）。
    nonisolated static func footerLine(info: AboutInfo, lang: String) -> String {
        L("© \(String(info.builtYear)) Smart Tally · 版本 \(info.version) (\(info.build))",
          "© \(String(info.builtYear)) Smart Tally · version \(info.version) (\(info.build))", lang)
    }

    // MARK: - 动作

    private func writeFeedback() {
        let diagnostics = AboutDiagnostics.collect(context: context, info: info)
        if let url = diagnostics.mailURL(lang: lang) { openURL(url) }
    }

    private func copyDiagnostics() {
        UIPasteboard.general.string = AboutDiagnostics.collect(context: context, info: info).text(lang: lang)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

// MARK: - 开源许可弹层

/// 三款字体的 SIL OFL 1.1 原文（bundle 里的 OFL.txt）。页内弹层（契约 `STSheet` 里没有这一档）。
struct LicensesSheet: View {
    var sections: [OpenSourceLicenses.Section]
    var onClose: () -> Void

    @Environment(\.stEnglish) private var en

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        STBottomSheet(title: L("开源许可", "Open-source licences", lang),
                      sub: L("\(sections.count) 款字体 · SIL Open Font License 1.1 · 原文照录",
                             "\(SettingsCopy.plural(sections.count, "font")) · SIL Open Font License 1.1 · full text", lang)) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(sections) { s in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: s.title)
                                .stType(.mono(11, bold: true, lh: 1.4))
                                .foregroundStyle(ST.Color.ink)
                            Text(verbatim: s.body)
                                .stType(.mono(9, lh: 1.6))
                                .foregroundStyle(ST.Color.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.visible)
            .frame(height: 440)
            .stDefaultMargin(top: 12)
        } buttons: {
            STButton(L("好", "OK", lang), style: .lime, small: true, expand: true) { onClose() }
        }
    }
}
