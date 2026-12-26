//
//  CNHelpOverlayTests.swift
//  financeTests · v7 中国内地版 · 帮助的内地覆盖（`AssistantHelpIndex.Overlay` / `applying` / `bundledCN` / `current`）
//
//  内地 App Store 账户那一路：掌柜联网走阿里云的通义千问、不调手机上的 Apple 模型，帮助里有 12 节共 21 段说法在那一路要换掉
//  （源在 `scripts/v7/ai/help-src` 的 `z@cn` / `e@cn` / `kz@cn` / `ke@cn`，产物 `Resources/AssistantHelpCN.json`）。
//  钉的是：① 非内地时 `current` 就是 `bundled` 那一个对象；② 内地时是 `bundledCN`，它与基础的节数、顺序相同，覆盖没提到的节逐字段相同，
//  提到的段与覆盖一致（`{{CN_FILING}}` 换过之后）、检索键是基础键 + 追加的；③ 记号换完以后不剩 `{{` / `}}`，备案没填时那几段里没有「备案」/ "filing"，填了就有；
//  ④ 同意说明里不再有美国那家供应商的字眼，写的是通义千问；⑤ `applying` 对不认得的节 / 段号只跳过那一条。
//  ⚠️ 不钉 `AssistantHelp.json` 的字节（那是这一批的发版门槛，用 `git show 3c6bea62:… | cmp` 量，不是以后每次改帮助都要过的单测）。
//  跑法：`bash scripts/v7/test.sh financeTests/CNHelpOverlayTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct CNHelpOverlayTests {

    private static let consentID = "keeper.cloud_consent"

    /// 钉住显示的这一区（先清再设；用例里 `defer { KeeperRegionStore.clearTestOverride() }`）。
    private func pin(_ region: KeeperRegion) {
        KeeperRegionStore.clearTestOverride()
        KeeperRegionStore.setTestOverride(storefront: region == .cn ? "CHN" : "GBR", server: region)
    }

    private func section(_ id: String, in sections: [AssistantHelpSection]) -> AssistantHelpSection? {
        sections.first { $0.id == id }
    }

    // MARK: - current：非内地是 bundled 那一个对象，内地是 bundledCN

    @Test func currentIsTheBundledObjectOutsideMainland() {
        pin(.us)
        defer { KeeperRegionStore.clearTestOverride() }
        #expect(AssistantHelpIndex.current === AssistantHelpIndex.bundled)
        #expect(AssistantHelpIndex.current !== AssistantHelpIndex.bundledCN)
    }

    @Test func currentIsBundledCNInMainland() {
        pin(.cn)
        defer { KeeperRegionStore.clearTestOverride() }
        #expect(AssistantHelpIndex.current === AssistantHelpIndex.bundledCN)
        #expect(AssistantHelpIndex.current !== AssistantHelpIndex.bundled)
    }

    // MARK: - bundledCN 与 bundled 的关系

    @Test func bundledCNHasTheSameSectionsInTheSameOrder() {
        let base = AssistantHelpIndex.bundled.sections
        let cn = AssistantHelpIndex.bundledCN.sections
        #expect(!base.isEmpty)
        #expect(cn.count == base.count)
        #expect(cn.map(\.id) == base.map(\.id))
    }

    @Test func sectionsTheOverlayDoesNotMentionAreIdenticalToTheBase() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        let base = AssistantHelpIndex.bundled.sections
        let cn = AssistantHelpIndex.bundledCN.sections
        var compared = 0
        for (b, c) in zip(base, cn) where overlay.overlays[b.id] == nil {
            compared += 1
            if b != c { Issue.record("覆盖没提到的节 \(b.id) 与基础不一样") }
        }
        #expect(compared == base.count - overlay.overlays.count)
    }

    @Test func overlaidParasMatchTheOverlayAndKeysAreAppended() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        #expect(overlay.version == 1)
        #expect(!overlay.overlays.isEmpty)
        let base = AssistantHelpIndex.bundled.sections
        let cn = AssistantHelpIndex.bundledCN.sections
        let mark = AssistantHelpIndex.filingMark
        for (id, entry) in overlay.overlays {
            guard let b = section(id, in: base), let c = section(id, in: cn) else {
                Issue.record("覆盖里的节 \(id) 在基础或内地那份里找不到")
                continue
            }
            #expect(c.paras.count == b.paras.count)
            let touched = Set((entry.paras ?? [:]).keys.compactMap { Int($0) })
            for i in b.paras.indices where i < c.paras.count {
                if touched.contains(i) {
                    guard let para = entry.paras?[String(i)] else { continue }
                    let zh = para.zh.replacingOccurrences(of: mark, with: CNMainlandFiling.modelClause("zh-Hans"))
                    let en = para.en.replacingOccurrences(of: mark, with: CNMainlandFiling.modelClause("en"))
                    if c.paras[i].body.zh != zh { Issue.record("\(id) 第 \(i) 段中文不是覆盖里那一句") }
                    if c.paras[i].body.en != en { Issue.record("\(id) 第 \(i) 段英文不是覆盖里那一句") }
                    if c.paras[i].label != b.paras[i].label { Issue.record("\(id) 第 \(i) 段的小标签被改了") }
                } else if c.paras[i] != b.paras[i] {
                    Issue.record("\(id) 第 \(i) 段覆盖没提到，却与基础不一样")
                }
            }
            if c.keysZh != b.keysZh + (entry.keysZh ?? []) { Issue.record("\(id) 的中文检索键不是基础键 + 追加的") }
            if c.keysEn != b.keysEn + (entry.keysEn ?? []) { Issue.record("\(id) 的英文检索键不是基础键 + 追加的") }
            var shell = c
            shell.paras = b.paras
            shell.keysZh = b.keysZh
            shell.keysEn = b.keysEn
            if shell != b { Issue.record("\(id) 除了段和检索键，别的字段不该变") }
        }
    }

    @Test func everyOverlayEntryPointsAtAnExistingSectionAndPara() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        let base = AssistantHelpIndex.bundled.sections
        for (id, entry) in overlay.overlays {
            guard let b = section(id, in: base) else {
                Issue.record("覆盖里的节 \(id) 在基础里不存在")
                continue
            }
            for key in (entry.paras ?? [:]).keys {
                guard let i = Int(key), b.paras.indices.contains(i) else {
                    Issue.record("覆盖里 \(id) 的段号 \(key) 在基础里没有")
                    continue
                }
            }
        }
    }

    @Test func nonMainlandKeysDoNotGainTheMainlandOnes() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        let base = AssistantHelpIndex.bundled.sections
        let entry = try #require(overlay.overlays[Self.consentID])
        let b = try #require(section(Self.consentID, in: base))
        let appendedZh = entry.keysZh ?? []
        let appendedEn = entry.keysEn ?? []
        #expect(!appendedZh.isEmpty)
        #expect(!appendedEn.isEmpty)
        for key in appendedZh where b.keysZh.contains(key) { Issue.record("基础的中文检索键里不该有内地追加的「\(key)」") }
        for key in appendedEn where b.keysEn.contains(key) { Issue.record("基础的英文检索键里不该有内地追加的 \(key)") }
    }

    // MARK: - 记号 {{CN_FILING}} 与备案那一句

    @Test func noBracesLeftInAnyMainlandParagraph() {
        for s in AssistantHelpIndex.bundledCN.sections {
            for (i, p) in s.paras.enumerated() {
                for text in [p.body.zh, p.body.en] where text.contains("{{") || text.contains("}}") {
                    Issue.record("\(s.id) 第 \(i) 段里还留着 {{ 或 }}")
                }
            }
        }
    }

    @Test func noBracesLeftWhenTheClauseIsFilledOrEmpty() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        let base = AssistantHelpIndex.bundled.sections
        let variants: [(String) -> String] = [{ _ in "" }, { CNMainlandFiling.modelClause($0, name: "测试名", number: "测试号") }]
        for clause in variants {
            for s in AssistantHelpIndex.applying(overlay, to: base, filingClause: clause) {
                for (i, p) in s.paras.enumerated() {
                    for text in [p.body.zh, p.body.en] where text.contains("{{") || text.contains("}}") {
                        Issue.record("\(s.id) 第 \(i) 段里还留着 {{ 或 }}")
                    }
                }
            }
        }
    }

    @Test func emptyClauseLeavesNoFilingWordsInTheConsentFirstParagraph() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        let sections = AssistantHelpIndex.applying(overlay, to: AssistantHelpIndex.bundled.sections, filingClause: { _ in "" })
        let consent = try #require(section(Self.consentID, in: sections))
        let first = try #require(consent.paras.first)
        #expect(!first.body.zh.contains("备案"))
        #expect(!first.body.en.contains("filing"))
        #expect(first.body.zh.contains("通义千问"))
        #expect(first.body.en.contains("Qwen3.8-Flash"))
    }

    @Test func filledClauseShowsTheNameAndTheNumberInTheConsentFirstParagraph() throws {
        let overlay = try #require(AssistantHelpIndex.loadOverlayCN())
        let sections = AssistantHelpIndex.applying(overlay, to: AssistantHelpIndex.bundled.sections,
                                                   filingClause: { CNMainlandFiling.modelClause($0, name: "测试名", number: "测试号") })
        let consent = try #require(section(Self.consentID, in: sections))
        let first = try #require(consent.paras.first)
        #expect(first.body.zh.contains("测试名"))
        #expect(first.body.zh.contains("测试号"))
        #expect(first.body.en.contains("测试名"))
        #expect(first.body.en.contains("测试号"))
        // 记号在模型名后面：备案那一句紧跟着模型名，不是被塞到别处（只钉开头，整句的格式归 `CNMainlandFiling.modelClause`）。
        #expect(first.body.zh.contains("Qwen3.8-Flash 模型，备案名称「测试名」"))
        #expect(first.body.en.contains("Qwen3.8-Flash, registered as 测试名"))
    }

    // MARK: - 同意说明：写的是通义千问，不再是美国那家

    @Test func mainlandConsentNamesQwenAndNotTheUSVendor() throws {
        let consent = try #require(section(Self.consentID, in: AssistantHelpIndex.bundledCN.sections))
        #expect(consent.paras.count >= 5)
        for (i, p) in consent.paras.enumerated() {
            for word in ["Anthropic", "Claude", "美国的"] where p.body.zh.contains(word) {
                Issue.record("内地 \(Self.consentID) 第 \(i) 段中文里还有「\(word)」")
            }
            for word in ["Anthropic", "Claude", "in the US"] where p.body.en.contains(word) {
                Issue.record("内地 \(Self.consentID) 第 \(i) 段英文里还有 \(word)")
            }
        }
        let first = try #require(consent.paras.first)
        #expect(first.body.zh.contains("通义千问"))
        #expect(first.body.en.contains("Qwen3.8-Flash"))
    }

    @Test func nonMainlandConsentIsTheBaseText() throws {
        // 基础那份没被动：同意说明里还是原来的供应商（不钉整句，只钉「内地那一路没有串到基础里」）。
        let consent = try #require(section(Self.consentID, in: AssistantHelpIndex.bundled.sections))
        let all = consent.paras.map { $0.body.en }.joined(separator: "\n")
        #expect(all.contains("Anthropic"))
        #expect(!all.contains("Qwen"))
        let allZh = consent.paras.map { $0.body.zh }.joined(separator: "\n")
        #expect(!allZh.contains("通义千问"))
    }

    // MARK: - 检索：追加的键只在内地那份里能搜到

    @Test func appendedKeysFindTheConsentSectionOnlyInTheMainlandIndex() {
        let cn = AssistantHelpIndex.bundledCN
        let base = AssistantHelpIndex.bundled
        for (query, lang) in [("通义千问", "zh-Hans"), ("阿里云", "zh-Hans"), ("Qwen", "en")] {
            let cnIDs = cn.search(query, limit: 3, lang: lang).map(\.id)
            let baseIDs = base.search(query, limit: 3, lang: lang).map(\.id)
            if cnIDs != [Self.consentID] { Issue.record("内地索引搜「\(query)」该只回同意说明那一节，实际 \(cnIDs)") }
            if !baseIDs.isEmpty { Issue.record("基础索引搜「\(query)」该回空，实际 \(baseIDs)") }
        }
    }

    // MARK: - applying：纯函数

    private func sampleSections() -> [AssistantHelpSection] {
        func make(_ id: String, paras: Int) -> AssistantHelpSection {
            AssistantHelpSection(id: id, area: "keeper", title: AssistantHelpText(zh: "标题" + id, en: "Title " + id),
                                 paras: (0..<paras).map { (i: Int) -> AssistantHelpSection.Para in
                                     AssistantHelpSection.Para(label: AssistantHelpText(zh: "标签\(i)", en: "Label \(i)"),
                                                               body: AssistantHelpText(zh: "基础\(i)", en: "base \(i)"))
                                 },
                                 page: nil, removed: false, keysZh: ["基础键"], keysEn: ["base key"], related: [])
        }
        return [make("a", paras: 2), make("b", paras: 1)]
    }

    @Test func applyingReplacesParasFillsTheMarkPerLanguageAndAppendsKeys() {
        let overlay = AssistantHelpIndex.Overlay(version: 1, overlays: [
            "a": .init(paras: ["1": .init(zh: "中{{CN_FILING}}尾", en: "en{{CN_FILING}} end")], keysZh: ["追加键"], keysEn: ["extra key"]),
        ])
        let out = AssistantHelpIndex.applying(overlay, to: sampleSections(), filingClause: { $0.hasPrefix("zh") ? "（备）" : " (filed)" })
        #expect(out.map(\.id) == ["a", "b"])
        #expect(out[0].paras[0].body == AssistantHelpText(zh: "基础0", en: "base 0"))
        #expect(out[0].paras[1].body == AssistantHelpText(zh: "中（备）尾", en: "en (filed) end"))
        #expect(out[0].paras[1].label == AssistantHelpText(zh: "标签1", en: "Label 1"))
        #expect(out[0].keysZh == ["基础键", "追加键"])
        #expect(out[0].keysEn == ["base key", "extra key"])
        #expect(out[1] == sampleSections()[1])
    }

    @Test func applyingSkipsUnknownSectionsAndParaIndices() {
        let overlay = AssistantHelpIndex.Overlay(version: 1, overlays: [
            "nope": .init(paras: ["0": .init(zh: "x", en: "x")], keysZh: ["不存在的节"], keysEn: nil),
            "b": .init(paras: ["5": .init(zh: "越界", en: "out of range"), "-1": .init(zh: "负", en: "neg"),
                               "x": .init(zh: "非数字", en: "nan")], keysZh: nil, keysEn: nil),
        ])
        let out = AssistantHelpIndex.applying(overlay, to: sampleSections(), filingClause: { _ in "" })
        #expect(out == sampleSections())
    }

    @Test func applyingTheEmptyOverlayChangesNothing() {
        let base = AssistantHelpIndex.bundled.sections
        let out = AssistantHelpIndex.applying(.empty, to: base, filingClause: { _ in "不该出现" })
        #expect(out == base)
    }

    @Test func overlayDecodesWithOptionalCells() throws {
        let json = #"{"version":1,"overlays":{"a":{"paras":{"0":{"zh":"z","en":"e"}},"keysZh":["k"]},"b":{"keysEn":["k2"]}}}"#
        let overlay = try JSONDecoder().decode(AssistantHelpIndex.Overlay.self, from: Data(json.utf8))
        #expect(overlay.version == 1)
        let a = try #require(overlay.overlays["a"])
        let b = try #require(overlay.overlays["b"])
        let aPara = try #require(a.paras?["0"])
        #expect(aPara.zh == "z")
        #expect(aPara.en == "e")
        #expect(a.keysZh == ["k"])
        #expect(a.keysEn == nil)
        #expect(b.paras == nil)
        #expect(b.keysEn == ["k2"])
    }

    // MARK: - 默认索引：AssistantServices.help 与 HelpPageSource.section

    @Test func servicesHelpIsTheInjectedOneOtherwiseCurrent() {
        pin(.us)
        defer { KeeperRegionStore.clearTestOverride() }
        let injected = AssistantHelpIndex(sections: [])
        #expect(AssistantServices(help: injected).help === injected)
        let services = AssistantServices()
        #expect(services.help === AssistantHelpIndex.bundled)
        // 没注入的那份每次取都看一眼这一区：同一个 services 在区变了之后跟着变。
        pin(.cn)
        #expect(services.help === AssistantHelpIndex.bundledCN)
        // 注入了的不受区影响。
        #expect(AssistantServices(help: injected).help === injected)
    }

    @Test func helpPageSourceDefaultFollowsTheRegion() throws {
        defer { KeeperRegionStore.clearTestOverride() }
        pin(.us)
        let us = try #require(HelpPageSource.section(Self.consentID))
        #expect(us == AssistantHelpIndex.bundled.section(Self.consentID))
        pin(.cn)
        let cn = try #require(HelpPageSource.section(Self.consentID))
        #expect(cn == AssistantHelpIndex.bundledCN.section(Self.consentID))
        #expect(cn != us)
        // 给了索引就用给的，不看区。
        let injected = AssistantHelpIndex(sections: [])
        #expect(HelpPageSource.section(Self.consentID, index: injected) == nil)
    }
}
