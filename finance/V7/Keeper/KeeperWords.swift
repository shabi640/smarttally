//
//  KeeperWords.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜说出口的每一句都过这一道：UI-SPEC §3.7「禁用词：超支、失败、又、才、省着点」+ 契约 §6
//  「没有百分比数字、没有『超支 / 休业 / 评级 / 评分』」。掌柜自己的句子全是模板（不会撞），这一道是兜底 ——
//  也给告示的 AI 题、月结单末尾那句评语（模型写的）用（E1 / E4 直接调 `KeeperWords.sanitize`）。
//
//  改写口径：
//  · 「超支」→「多出」（UI-SPEC §8：电力用完 =「用完了 · 多出 £X」）；「休业」→「关店」；
//  · 「失败」「又」「才」「省着点」「评级」「评分」→ 删；
//  · 「才」只删副词那一个字：刚才 / 方才 / 人才 / 天才 / 口才 / 才能 / 才华 … 这些词里的「才」不动；「又」同理（又名 / 又称）；
//  · 百分比（「80%」「百分之八十」）整段删 —— 掌柜说钱数和段数，不说百分比；
//  · 英文：over budget / overspent → past the limit；failed / failure → 删；again → 删；cut back / spend less / go easy → 删。
//  删完把多出来的空白与重复标点收一收。
//

import Foundation

enum KeeperWords {

    /// 中文禁词 → 替换（空串 = 删）。顺序有意义：长的先换。
    static let zhRewrites: [(pattern: String, replacement: String)] = [
        (#"省着点(?:花)?"#, ""),
        (#"超支"#, "多出"),
        (#"休业"#, "关店"),
        (#"失败"#, ""),
        (#"评级|评分"#, ""),
        (#"(?<![刚方人天口英奇秀蠢鬼全])才(?![能华子艺干智女情气思俊])"#, ""),
        (#"又(?![名称])"#, ""),
        (#"百分之[零〇一二两三四五六七八九十百点]+"#, ""),
    ]

    /// 英文禁词 → 替换（大小写不敏感，整词）。
    static let enRewrites: [(pattern: String, replacement: String)] = [
        (#"\bover[- ]budget\b"#, "past the limit"),
        (#"\bover[- ]?spen(?:t|d|ding)\b"#, "past the limit"),
        (#"\b(?:failed|failure|fail)\b"#, ""),
        (#"\bagain\b"#, ""),
        (#"\b(?:cut back|spend less|go easy|tighten your belt)\b"#, ""),
        (#"\b(?:rating|score)\b"#, ""),
    ]

    /// 百分比数字（两种语言都删）。
    static let percentPattern = #"[+\-−]?\d+(?:[.,]\d+)?\s*(?:%|％|percent\b|per cent\b)"#

    /// 过一遍禁词。⚠️ 只改写字面，不懂语义：句子里引用的商户名撞上禁字（极少见）也会被改 —— 掌柜的句子是模板，可控。
    static func sanitize(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var out = text
        out = replace(percentPattern, in: out, with: "", caseInsensitive: true)
        for rule in zhRewrites { out = replace(rule.pattern, in: out, with: rule.replacement, caseInsensitive: false) }
        for rule in enRewrites { out = replace(rule.pattern, in: out, with: rule.replacement, caseInsensitive: true) }
        return tidy(out)
    }

    /// 有没有禁词（单测、以及别的引擎想先判一下再决定要不要重写时用）。
    static func containsForbidden(_ text: String) -> Bool {
        sanitize(text) != tidy(text)
    }

    /// 一个回法里所有的字都过一遍。
    static func sanitize(_ outcome: KeeperOutcome) -> KeeperOutcome {
        switch outcome {
        case .draft(let draft, let line):
            return .draft(draft, keeperLine: sanitize(line))
        case .answer(var answer):
            answer.k = sanitize(answer.k)
            answer.text = sanitize(answer.text)
            answer.say = answer.say.map(sanitize)
            answer.note = answer.note.map(sanitize)
            answer.chips = answer.chips.map(sanitize)
            return .answer(answer)
        case .proposal(var proposal):
            proposal.summaryZh = sanitize(proposal.summaryZh)
            proposal.summaryEn = sanitize(proposal.summaryEn)
            proposal.consequences = proposal.consequences.map(sanitize)
            return .proposal(proposal)
        case .followUp(let question, let chips):
            return .followUp(question: sanitize(question), chips: chips.map(sanitize))
        case .say(let text):
            return .say(sanitize(text))
        case .unavailable:
            return .unavailable
        case .present(let request):
            // 摆卡 / 带去某页：卡上的字由展示出口从库里拼（不经模型、不带掌柜的话），这里没有要过的字。
            return .present(request)
        }
    }

    // MARK: - 内部

    /// `template == false`：替换串按字面插入；`true`：替换串里的 `$1` 是捕获组。
    private static func replace(_ pattern: String, in text: String, with replacement: String,
                                caseInsensitive: Bool, template: Bool = false) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: caseInsensitive ? [.caseInsensitive] : []) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        let tpl = template ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: tpl)
    }

    /// 收拾删字留下的空白与重复标点。
    static func tidy(_ text: String) -> String {
        var out = text
        out = replace(#"[ \t]{2,}"#, in: out, with: " ", caseInsensitive: false)
        out = replace(#"\s+([，。！？、；：,.!?;:])"#, in: out, with: "$1", caseInsensitive: false, template: true)
        out = replace(#"([，、；,;])\1+"#, in: out, with: "$1", caseInsensitive: false, template: true)
        out = replace(#"^[，、；,;。.\s]+"#, in: out, with: "", caseInsensitive: false)
        out = replace(#"[，、；,;\s]+$"#, in: out, with: "", caseInsensitive: false)
        out = replace(#"[.。]([!！?？])"#, in: out, with: "$1", caseInsensitive: false, template: true)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
