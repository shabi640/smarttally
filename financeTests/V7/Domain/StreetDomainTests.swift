//
//  StreetDomainTests.swift
//  financeTests · v7 数据层（P0-C1）
//
//  一个总的 `.serialized` 套件，下面按文件挂子套件（extension）。为什么串行：
//  `StreetClock.now`、`StreetSettings`（App Group suite + .standard 里的 billingDay / homeCurrency）
//  都是进程级共享状态，Swift Testing 默认并行会互相踩。
//  跑法：`bash scripts/v7/test.sh financeTests/StreetDomainTests`
//  （⚠️ `-only-testing` 认的是套件名，不是目录 —— 写 `financeTests/V7/Domain` 什么都不会跑）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
struct StreetDomainTests {}

/// 测试小工具。
enum V7Test {
    /// 一份全新的内存库（`StreetSchemaV1`）。⚠️ 调用方要把 container 拿住，别只留 context。
    static func store() throws -> (ModelContainer, ModelContext) {
        let container = try SharedModelContainer.makeInMemoryContainer()
        return (container, ModelContext(container))
    }

    /// 金额换成整数便士再比（Double 求和有尾差）。
    static func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

    static func cents(_ values: [Double]) -> Int { values.reduce(0) { $0 + cents($1) } }

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(y, m, d, h, min)
    }
}
