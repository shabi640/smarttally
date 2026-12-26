//
//  MockupScreensU8.swift
//  finance · v7 屏幕组 U8 钱庄 —— `-v7Screen` 的八屏（U-COMMON「MockupScreens<组>」；总控把 `screens` 并进 `MockupScreenRegistry.all()`）
//
//  `-v7Fixture mockup` 起来时库里就是稿图那套数据（FIXTURE §5）；prepare 只负责推到那一屏、补这一屏特有的状态：
//  · 42 / 45：规划派（`MockupFixture.powerOn`）—— 42 屏掌柜那句「你设了 £1,200」要本期有电力；
//  · 44 / 45 / 46 / 48：弹层里「填到一半」的样子放进 `BankMockupPresets`，弹层出现时取走（稿图的数）。
//

import Foundation
import SwiftData

enum MockupScreensU8 {

    static let ids = ["20-bank", "42-income", "43-vault", "37-iou", "44-save", "45-income-add", "45-income-add-transfer", "46-goal", "48-claim-paid"]

    static let screens: [MockupScreen] = [
        // 20 钱庄 · 借还
        MockupScreen(id: "20-bank") { router, _ in
            router.push(.bank(.ious))
        },
        // 42 钱庄 · 进账（规划派：掌柜那句「你设了 £1,200」）
        MockupScreen(id: "42-income") { router, context in
            try? MockupFixture.powerOn(context: context)
            router.push(.bank(.income))
        },
        // 43 钱庄 · 金库
        MockupScreen(id: "43-vault") { router, _ in
            router.push(.bank(.vault))
        },
        // 37 一张欠条：20 + 阿明那张
        MockupScreen(id: "37-iou") { router, _ in
            router.push(.iou(MockupFixture.IDs.iouMing))
        },
        // 44 往金库存 · 日本机票：金额 200
        MockupScreen(id: "44-save") { router, _ in
            BankMockupPresets.vaultSave = .init(amount: "200")
            router.push(.bank(.vault))
            router.present(.vaultSave(goalID: MockupFixture.IDs.goalJapan, withdraw: false))
        },
        // 45 记一笔进账：工资 · 3,200 · 公司 · 11 月 20 日 · 每月重复开着
        MockupScreen(id: "45-income-add") { router, context in
            try? MockupFixture.powerOn(context: context)
            BankMockupPresets.incomeAdd = .init(source: .salary, amount: "3200", from: L("公司", "Work"),
                                                date: MockupFixture.date(2026, 11, 20), repeatMonthly: true)
            router.push(.bank(.income))
            router.present(.incomeAdd)
        },
        // 自检：45 记一笔进账 · 转账 · 200 · 妈妈 · 11 月 20 日 · 每月重复开着（夹具里没有转账的固定进账，所以这一屏不撞）
        MockupScreen(id: "45-income-add-transfer") { router, context in
            try? MockupFixture.powerOn(context: context)
            BankMockupPresets.incomeAdd = .init(source: .transfer, amount: "200", from: L("妈妈", "Mum"),
                                                date: MockupFixture.date(2026, 11, 20), repeatMonthly: true)
            router.push(.bank(.income))
            router.present(.incomeAdd)
        },
        // 46 新目标：换电脑 · £1,500 · 不填日期 · 发工资后自动存 £200
        MockupScreen(id: "46-goal") { router, _ in
            BankMockupPresets.newGoal = .init(name: L("换电脑", "New laptop"), target: 1500, autoSave: 200)
            router.push(.bank(.vault))
            router.present(.newGoal)
        },
        // 48 报销到账：20 + 公司 Uber £38 · 实收不一样 · 32
        MockupScreen(id: "48-claim-paid") { router, _ in
            BankMockupPresets.claim = .init(received: "32")
            router.push(.claim(MockupFixture.IDs.claimUber))
        },
    ]
}
