#!/usr/bin/env python3
"""summarize.py <raw.jsonl> <summary.json> —— 月回顾 AI 短评实测的汇总（B059 · U53）。
逐语言：判掉率与判掉原因、语言判对率（NLLanguageRecognizer 主语言 = 应写语言）、长度分布（字符 / 词）、
「闸门放行但含评价词」（四语自拟词表，⭐ 只数与本行语言同语的命中；跨语命中另列，那多半是同形词）。"""
import json, sys, statistics
from collections import Counter, defaultdict
from quality import audit_row

rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8") if l.strip()]
env = next((r for r in rows if r.get("kind") == "env"), {})
done = next((r for r in rows if r.get("kind") == "done"), {})
rows = [r for r in rows if r.get("kind") == "row"]
for row in rows:
    row["qualityAudit"] = audit_row(row)
order = ["zh-Hans", "en", "fr", "de", "es", "pt"]
short = {"zh-Hans": "zh", "en": "en", "fr": "fr", "de": "de", "es": "es", "pt": "pt"}

def pct(a, b): return f"{a}/{b} ({(100.0 * a / b) if b else 0:.1f}%)"

summary = {"env": env, "seconds": done.get("seconds"), "total": len(rows), "byLang": {}}
lines = [f"环境：{env.get('os')} · availability={env.get('availability')} · 每格重复 {env.get('repeats')} 次 · 共 {len(rows)} 条结果记录 · 耗时 {done.get('seconds')} s",
         "（硬件/模型档位以本次 env 记录为准；缺失档位不推断为 iPhone Core 或 Mac Core Advanced）", ""]
all_pass = 0; mismatch = 0; err = 0
for lang in order:
    rs = [r for r in rows if r["lang"] == lang]
    if not rs: continue
    passed = [r for r in rs if r.get("passed")]
    errors = [r for r in rs if "error" in r]
    reasons = Counter((r.get("reason") or "?") for r in rs if not r.get("passed") and "error" not in r)
    lang_ok = sum(1 for r in rs if r.get("languageOK"))
    lang_ok_passed = sum(1 for r in passed if r.get("languageOK"))
    chars = [r["chars"] for r in passed if "chars" in r]
    words = [r["words"] for r in passed if "words" in r]
    same_lang_eval = [r for r in passed if any(h.split(":", 1)[0] == short[lang] for h in r.get("evaluative4", []))]
    cross_eval = [r for r in passed if r.get("evaluative4") and r not in same_lang_eval]
    by_sample = defaultdict(lambda: [0, 0])
    for r in rs:
        by_sample[r["sample"]][1] += 1; by_sample[r["sample"]][0] += bool(r.get("passed"))
    mismatch += sum(1 for r in rs if r.get("reasonMismatch"))
    err += len(errors); all_pass += len(passed)
    dominants = Counter((r.get("nlDominant") or "?") for r in rs)
    summary["byLang"][lang] = {
        "n": len(rs), "passed": len(passed), "dropped": len(rs) - len(passed), "errors": len(errors),
        "dropReasons": dict(reasons), "languageOK": lang_ok, "languageOKAmongShown": lang_ok_passed,
        "nlDominant": dict(dominants),
        "charsShown": {"min": min(chars) if chars else None, "median": statistics.median(chars) if chars else None,
                       "max": max(chars) if chars else None},
        "wordsShown": {"min": min(words) if words else None, "median": statistics.median(words) if words else None,
                       "max": max(words) if words else None},
        "shownWithSameLanguageEvaluative": [{"sample": r["sample"], "run": r["run"], "text": r["shown"], "hits": r["evaluative4"]} for r in same_lang_eval],
        "shownWithCrossLanguageEvaluative": [{"sample": r["sample"], "run": r["run"], "text": r["shown"], "hits": r["evaluative4"]} for r in cross_eval],
        "bySample": {k: {"passed": v[0], "n": v[1]} for k, v in by_sample.items()},
        "qualityAudit": {
            "status": "bounded diagnostics only; no-hit is unassessed, not grammar/semantic approval",
            "shownKnownIssues": [{"sample": r["sample"], "run": r["run"], "text": r.get("shown"), "audit": r["qualityAudit"]}
                                 for r in passed if r["qualityAudit"]["status"] == "known-issue"],
            "allRows": [{"sample": r["sample"], "run": r["run"], "audit": r["qualityAudit"]} for r in rs],
            "nilCategoryInputs": sum("category" in r and r["category"] is None for r in rs),
            "nilMerchantRecorded": sum("topMerchant" in r and r["topMerchant"] is None for r in rs),
            "factMetadataMissing": sum("topMerchant" not in r or "category" not in r for r in rs),
        },
    }
    lines.append(f"[{lang}] 放行 {pct(len(passed), len(rs))} · 判掉 {len(rs) - len(passed)}（原因 {dict(reasons)}）· 报错 {len(errors)}")
    lines.append(f"       语言判对（全部输出）{pct(lang_ok, len(rs))} · 放行里判对 {pct(lang_ok_passed, len(passed))} · 主语言分布 {dict(dominants)}")
    if chars:
        lines.append(f"       放行长度：字符 min/中位/max = {min(chars)}/{statistics.median(chars)}/{max(chars)} · 词 {min(words)}/{statistics.median(words)}/{max(words)}")
    lines.append(f"       ⭐ 闸门放行但含同语评价词：{len(same_lang_eval)} 条" + ("" if not same_lang_eval else "：" + " | ".join(f"{r['shown']} ⟨{','.join(r['evaluative4'])}⟩" for r in same_lang_eval)))
    if cross_eval:
        lines.append(f"       （跨语同形命中 {len(cross_eval)} 条，不计：" + " | ".join(f"{r['shown']} ⟨{','.join(r['evaluative4'])}⟩" for r in cross_eval) + "）")
    lines.append(f"       语法/分类/地区词汇已知问题（放行面）：{len(summary['byLang'][lang]['qualityAudit']['shownKnownIssues'])}；无命中仍未评，不算语法成功。")
    lines.append(f"       分样本放行：" + " · ".join(f"{k} {v[0]}/{v[1]}" for k, v in by_sample.items()))
summary["passedAll"] = all_pass; summary["reasonMismatch"] = mismatch; summary["errors"] = err
lines += ["", f"合计放行 {pct(all_pass, len(rows))} · 诊断原因与生产判定不一致 {mismatch} 行（应为 0）· 报错 {err}"]
json.dump(summary, open(sys.argv[2], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("\n".join(lines))

if "--check-known-issues" in sys.argv[3:]:
    known = sum(len(v["qualityAudit"]["shownKnownIssues"]) for v in summary["byLang"].values())
    raise SystemExit(1 if known or err or mismatch or not rows else 0)
