//
//  STComponentGallery.swift
//  v7 设计层 · 组件画廊（debug）
//
//  一个长滚动页：每个组件用稿图里的示例数据各放一份。分节 = STGallerySection，
//  自检测试（financeTests/V7/Design/STRenderProbeTests）按节渲染成 PNG 和稿图比对。
//

import SwiftUI

extension STComponentGallery {
    @MainActor static var sections: [STGallerySection] {
        chrome + main + board + lists + duo
    }

    @MainActor static var chrome: [STGallerySection] {
        [
            STGallerySection(id: "tag", title: "STTag · STSticker") {
                AnyView(VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        STTag("营业中", style: .lime); STTag("固定", style: .paper); STTag("到日子了", style: .orange)
                        STTag("补记", style: .ghost); STTag("AI", style: .lime); STTag("税", style: .tax); STTag("black")
                    }
                    HStack(spacing: 14) { STSticker("掌柜填的"); STSticker("+1 章", lime: true); STSticker("+1 封", lime: true) }
                }.padding(.vertical, 6))
            },
            STGallerySection(id: "sec", title: "STSectionHeader") {
                AnyView(Group {
                    STSectionHeader("今天的小票", right: "3 张 · 路线 ›")
                    STSectionHeader("街上的东西", right: "11 / 32")
                })
            },
            STGallerySection(id: "button", title: "STButton · STSquareButton") {
                AnyView(VStack(alignment: .leading, spacing: 10) {
                    STButton("进店付款", icon: "store", style: .lime, expand: true)
                    STButtonRow {
                        STButton("取消", style: .paper, small: true, expand: true)
                        STButton("就 £150 / 月", icon: "check", style: .lime, small: true, expand: true)
                    }
                    HStack(spacing: 10) {
                        STButton("收摊 11.23", icon: "checkC", style: .paper)
                        STButton("删掉", icon: "x", style: .orange, small: true)
                    }
                    HStack(spacing: 10) {
                        STButton("先输入金额", style: .dim, small: true)
                        STButton("删除", style: .danger, small: true)
                        STSquareButton(icon: "more"); STSquareButton(icon: "x")
                    }
                    STNote("模型不可用时手记一样算。改了都能在回执里撤销。")
                })
            },
            STGallerySection(id: "chh", title: "STChannelHeader · STBackHeader") {
                AnyView(VStack(spacing: 0) {
                    STChannelHeader(no: "01", title: "街区", sub: "11.24 TUE · 第 24 天") {
                        Text("1,318 章").stType(.display(24)).foregroundStyle(ST.Color.ink)
                    }
                    STBackHeader(back: "街区", title: "小票", tool: "more")
                })
            },
            STGallerySection(id: "spine", title: "STSpine · STKeeperBar", bare: true) {
                AnyView(ZStack(alignment: .bottom) {
                    HStack(spacing: 0) {
                        Spacer()
                        STSpine(active: .street).frame(height: 716)
                    }
                    .padding(.bottom, 104)
                    STKeeperBar(text: .constant(""), placeholder: "跟掌柜说一句：星巴克 32", isEditable: false)
                        .padding(.horizontal, 14).padding(.bottom, 30)
                }
                .frame(width: 402, height: 820, alignment: .bottom))
            },
        ]
    }
}
