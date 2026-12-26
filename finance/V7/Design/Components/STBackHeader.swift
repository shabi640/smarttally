//
//  STBackHeader.swift —— kit.js `hdrBack(back, title, tool)` / kit.css `.hdr` `.back` `.hdr .ttl`
//
//  .hdr { padding-top: 60px; height: 112px; display: flex; align-items: center; justify-content: space-between }
//  .back { display: inline-flex; align-items: center; gap: 2px; color: --ink; font: 900 15px/1; letter-spacing: .08em }  英文 .04em
//  .back svg { 20×20 }（chevL，stroke 1.8）
//  .hdr .ttl { position: absolute; left: 0; right: 0; top: 74px; text-align: center; font: 900 17px/1; letter-spacing: .12em }  英文 .06em
//      ⇒ 标题按整台手机（.page 的 padding box）居中，不是按内容区；带竖栏的页内容区左右不对称（16 / 62），
//         传 `spine: true` 把标题往右挪 (62 − 16) / 2 = 23。
//  右边：工具钮 .sq（44×44）或空。`toolLabel` = 工具钮给读屏念的名字（D2，U3 提的：不给就念图标名「more」）。
//

import SwiftUI

struct STBackHeader: View {
    let back: String
    let title: String
    var tool: String?
    /// 工具钮读屏念的名字（「账本设置」「加一条」）；nil = 念图标名。
    var toolLabel: String?
    var spine: Bool = false
    var onBack: () -> Void
    var onTool: () -> Void

    @Environment(\.stEnglish) private var en

    init(back: String, title: String, tool: String? = nil, toolLabel: String? = nil, spine: Bool = false,
         onBack: @escaping () -> Void = {}, onTool: @escaping () -> Void = {}) {
        self.back = back; self.title = title; self.tool = tool; self.toolLabel = toolLabel; self.spine = spine
        self.onBack = onBack; self.onTool = onTool
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                HStack(spacing: 2) {
                    STIcon("chevL", size: 20)
                    Text(verbatim: back)
                        .stType(.sans(.black, 15, lh: 1, em: en ? 0.04 : 0.08))
                        .fixedSize()
                }
                .foregroundStyle(ST.Color.ink)
                .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
            Spacer(minLength: 0)
            if let tool {
                STSquareButton(icon: tool, label: toolLabel, action: onTool)
            }
        }
        .frame(height: 52)
        .padding(.top, 60)
        .overlay(alignment: .top) {
            Text(verbatim: title)
                .stType(.sans(.black, 17, lh: 1, em: en ? 0.06 : 0.12))
                .foregroundStyle(ST.Color.ink)
                .lineLimit(1)
                .fixedSize()
                .offset(x: spine ? 23 : 0, y: 74)
                .allowsHitTesting(false)
        }
    }
}
