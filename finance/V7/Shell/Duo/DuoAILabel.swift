//
//  DuoAILabel.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 · 掌柜条正下方的小字「内容由 AI 生成」，英文 "AI-generated content"）
//
//  所有者 2026-11-24 定的：所有地区都加（`KeeperAILabel` 文件头、`docs/v7/ai/RULINGS.md` H5-148 / H5-149）。手机壳里是 `KeeperAILabel`（掌柜频道根页、条正下方）；
//  这是它在 Duo 壳里的版本：只画「那一行字」，摆在哪、摆不摆全由摆法表 `DuoShellPlan.aiLabel` 算（框 = 条的框往下：行盒顶贴在条的硬影下沿，横向 = 条那一段），
//  壳把这一份用 `duoPlace` 摆进画布。
//
//  这一行字的样子逐项照抄 `KeeperAILabel.body`：字样 `KeeperAILabel.text(_:)` / `.type`、颜色 `ST.Color.ink2`、一行、读屏标识 `KeeperAILabel.identifier`、
//  左右各 8 的内边距、行盒高、后面只垫字那一小块页底色（键盘起来时会话流从它后面滚过，字不和内容叠在一起）、在这一段里居中。
//  手机那一支（`KeeperAILabel`）一字不动。
//
//  `slide`：撑满 / 引导结束时左格从左边滑进来（契约 §6.5），跟着掌柜条、foot 一起偏移（`DuoShell.barSlide`）。
//  语言作为参数从壳传进来（壳的 body 每次重算都读一遍 `AppLanguage.current`），免得这个没有任何输入的小视图在换语言时不刷新。
//

import SwiftUI

struct DuoAILabel: View {
    let lang: String
    let slide: CGFloat

    var body: some View {
        Text(verbatim: KeeperAILabel.text(lang))
            .stType(KeeperAILabel.type)
            .foregroundStyle(ST.Color.ink2)           // 这一行是要人看清的告知，用 ink2、不用 ink3（同 `KeeperAILabel`）
            .lineLimit(1)
            .accessibilityIdentifier(KeeperAILabel.identifier)
            .padding(.horizontal, 8)
            .frame(height: KeeperAILabel.type.lineBox)
            .background(ST.Color.page)
            .frame(maxWidth: .infinity)
            .offset(x: slide)
    }
}
