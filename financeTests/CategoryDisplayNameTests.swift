//
//  CategoryDisplayNameTests.swift
//  financeTests
//
//  钉住分类名的**显示写法**（`CategoryChip.displayName`）。
//
//  为什么值得单开：`"Uncategorized"` 是**存储层的哨兵值**（库里那一列真的是这几个
//  英文字母），而屏幕上它必须显示成「未分类 / Uncategorized」。这个映射原来分散在
//  三处各写一份 `text == "Uncategorized"`：
//    · 分类胶囊 `CategoryChip.body`（DesignSystem.swift）
//    · 账单行的 VoiceOver hint `TransactionRowView.accessibilityDetail`
//    · 详情页「分类」那一行（原来是借 `selected: true` 蓝底的胶囊，现已改成普通文字）
//  三份拷贝里漏改任何一份，用户就会当面看到内部哨兵值。收敛成一个静态纯函数之后，
//  这几条断言是它唯一的护栏（`@State` / `@Query` 驱动的 body 在单测里跑不动，
//  所以判据必须是纯函数 —— 同 `EnglishPluralTests` 的理由）。
//
//  ⛔ 这个函数只管**显示**：库里存的永远是 `"Uncategorized"`，
//     绝不能反过来把「未分类」写回去（那会让哨兵值随语言分裂成三个值）。
//

import Testing
import Foundation
@testable import finance

struct CategoryDisplayNameTests {

    @Test("哨兵值按语言翻译：中文档显示「未分类」")
    func sentinelIsTranslatedInChinese() {
        #expect(CategoryChip.displayName("Uncategorized", lang: "zh-Hans") == "未分类")
    }

    @Test("哨兵值在英文档原样是 Uncategorized")
    func sentinelStaysInEnglish() {
        #expect(CategoryChip.displayName("Uncategorized", lang: "en") == "Uncategorized")
    }

    @Test("普通分类名两种语言都原样返回 —— 绝不翻译用户自己起的名字")
    func realCategoriesArePassedThrough() {
        #expect(CategoryChip.displayName("餐饮", lang: "en") == "餐饮")
        #expect(CategoryChip.displayName("Groceries", lang: "zh-Hans") == "Groceries")
        #expect(CategoryChip.displayName("Uncategorised", lang: "zh-Hans") == "Uncategorised")
    }

    @Test("判据是**全等**不是包含：叫「Uncategorized food」的分类不该被吃掉")
    func matchIsExactNotSubstring() {
        #expect(CategoryChip.displayName("Uncategorized food", lang: "zh-Hans") == "Uncategorized food")
        #expect(CategoryChip.displayName(" Uncategorized", lang: "zh-Hans") == " Uncategorized")
    }

    @Test("空分类名原样返回（不冒充哨兵值）")
    func emptyStaysEmpty() {
        #expect(CategoryChip.displayName("", lang: "zh-Hans") == "")
    }
}
