//
//  MockupScreensAI.swift
//  finance · v7 AI 接口批 · 稿图屏的聚合（⚠️ 这份由总控维护；各单元只改自己那份 `MockupScreensAI<单元>.swift`）
//
//  `MockupScreenRegistry.all()` 里只有一行 `MockupScreensAI.screens`；这里把各单元的数组拼起来。
//

import Foundation

enum MockupScreensAI {
    static var screens: [MockupScreen] {
        MockupScreensAIA1.screens       // 73 74 75 76 77 78 91 92（纸的三张卡）
            + MockupScreensAIA2.screens // 79 80 81 82 83 84 85（块的那几张、贴纸）
            + MockupScreensAIA3.screens // 86 87 88 89 90（频道壳、帮助页）
            + MockupScreensAIB2.screens // 自检：31-search-filter
            + MockupScreensAIX1.screens // 自检：47-delete-aa（X1：删 AA 小票连带欠条）
            + MockupScreensAIN3.screens // 96 97（第二轮 · 欠条的方向 · 页面这一头）
            + MockupScreensAIN4.screens // 98（第二轮 · 撤销之后）
            + MockupScreensAIN5.screens // 93 94 95（第二轮 · 欠条的方向 · 聊天这一头）
            + MockupScreensAIS3.screens // 113–121（第三轮 · 别人付的那一面补齐）
            + MockupScreensAIW4.screens // 171（第四轮 W4 · 撤销确认小票的另外两种行；原来的自检屏 w4-undo-fields 并进来了）
            + MockupScreensSUBA.screens // 99 101 102 111 123（第三轮 · 订阅页一族）
            + MockupScreensSUBB.screens // 103 104 106 107 108 109 112 125（第三轮 · 设置里的订阅一族）
            + MockupScreensAIW7.screens // 172（第四轮 · 问题过去之后的追问贴纸；W7 加的这一行，总控合流时照收或挪）
            + MockupScreensAIW12.screens // 174（第四轮 W12 · 答案卡两个方向分开印、工资草稿卡印自动存；总控授权 W12 加这一行）
            + MockupScreensAIW18.screens // 200 201（第六轮 R6C · 一步几张卡底下只印一句）+ 自检 w18-chips-wide
            + MockupScreensAIR5A.screens // 187 188 189（第五轮新稿 R5A · 钱庄答案卡上别的币种、几个方向的答案卡）
            + MockupScreensAIR6B.screens // 197 199（第六轮新稿 R6B · 草稿卡与回执卡上的币种）
    }
}
