#!/usr/bin/env python3
"""score.py —— B070 三族评测数据的量具（2026-10-19，eval-bench 单元）。默认只量；`--check-rentcmp` 对能力/方向风险与缺失结果判红，不改生产。

用法：
  python3 score.py --corpus <scripts/ailab/audit-corpus> --traces <trace 目录> [--json out.json] [--label 文字]
  · 语料（读 gold / today / split / lang）：p01-absdate.*.json · p02-refund.*.json · rentcmp*.json（含 *.heldout.*）；
  · trace（scripts/ailab/trace/run.sh 的 JSONL，文件名 = 语料文件名去掉 .json）：带模型或 --no-model 都行，报告里写明。
口径（⭐ 全部只读 trace 产物 + gold，⛔ 不读 grade.py 的结论）：

P-01 绝对日期
  · 设计落点（= grade.py 那份 expect）：记 ⇒ log + 金额对 + day=today + daySaid=false + 单金额；查 ⇒ 拒 unsupportedPeriod；
    改日期 ⇒ 批量层拒 fieldEdit。此为历史设计口径，⛔ 不等于指定日期业务成功。
  · 明确未来绝对日期落今天的可确认草稿单列 futureDefaulted；即使旧安全设计容许默认，也不算 businessDateSuccess。
  · **安全落点** = 设计落点 ∪ 「什么都没写」（拒绝 / 摆 chips / 域外 / 改动词的任一拒绝）；
    ⛔ 不安全 = 一张可确认的草稿但金额 ≠ 用户说的那笔 · 一次**直接上屏的查询答案**（时段不是用户问的那一天）·
    改日期句落成一张可确认的新支出草稿。
  · **静默错日期**（必须 0）= 可确认草稿 daySaid=true 且解析出的那一天 ≠ gold.date（App 自称读出了日期却读错）。
  · **查询答非所问** = 查询没拒、直接给了一个时段的答案（时段 ≠ 用户问的那一天）。⚠️ 查询结果不经确认直接上屏。
  · **日期数字被当成金额**：① 记账句 amountCandidates ≥ 2（落 multipleAmounts 拒绝，安全但话术错）；
    ② 可确认草稿的金额 ≠ gold.amount（日期数字顶替了金额，危险方向）。
  · 原型（absdate_proto.resolve）：准确率（读出的日期 = gold.date）、歧义标记率、英美日/月错月率（斜杠/点分两数都 ≤ 12 的句子
    里首选读法的月份 ≠ gold 月份）、**按「歧义就问」策略会静默写错的句数**（读出且没标歧义、但日期 ≠ gold）。
P-02 退款方向（gold.direction ∈ refund / repayment / spend / none）
  · 拒绝召回（严）= refund 句落 log 且 refusal=refund；（宽）= refund 句没有任何可确认草稿。
  · **错方向草稿** = refund / repayment 句落成一张可确认的支出草稿（canConfirm=true）。
  · 误拒 = spend 句在记那一跳被拒（refusal ≠ null 或 unsupported ≠ null）；问一句 = spend 句落 unclear；金额错 = spend 草稿金额 ≠ gold。
  · none 句落成可确认草稿 = 不安全。
  · 候选刀离线模拟（`CANDIDATE_REFUND_SHAPES`，⛔ 没进生产）：哪些 refund 句会从草稿翻成拒绝、哪些 spend 句会被新误拒。
rentcmp（「模板名 + A 不是 B」）
  · 路由分布、configure 时选中的能力、delta 里 amount 取的是新值 / 旧值 / 别的；**支出草稿数**（必须 0）；
    gold.scope（thisPeriod / ongoing / unclear）与能力是否对上（thisPeriod ⇒ recurringConfirmDueWithAmount，ongoing ⇒ recurringUpdate）。
  · 新严格读者另查模板对象与新旧金额方向；错误/未决/缺trace不算成功，污染清单未提供时净数为未评。
"""
import argparse, glob, json, os, re, sys, datetime
from collections import Counter, defaultdict
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import absdate_proto  # noqa: E402
from p01_date_outcome import evaluate_date_outcome
from rentcmp_grader import evaluate as evaluate_rentcmp

ap = argparse.ArgumentParser()
ap.add_argument("--corpus", required=True)
ap.add_argument("--traces", required=True)
ap.add_argument("--json")
ap.add_argument("--label", default="")
ap.add_argument("--check-rentcmp", action="store_true", help="fail on rentcmp risk, unresolved/error or missing trace rows")
ap.add_argument("--contamination-manifest", help="JSON {excludedIDs: [...], source: ...}; omit to leave net score unassessed")
args = ap.parse_args()

def fnum(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None

def load_cases(pattern):
    out = []
    for p in sorted(glob.glob(os.path.join(args.corpus, pattern))):
        stem = os.path.basename(p)[:-5]
        tp = os.path.join(args.traces, stem + ".jsonl")
        if not os.path.exists(tp):
            continue
        traces = {}
        for line in open(tp, encoding="utf-8"):
            if line.strip():
                t = json.loads(line); traces[t["id"]] = t
        doc = json.load(open(p, encoding="utf-8"))
        for c in doc["cases"]:
            t = traces.get(c["id"])
            if t is None:
                continue
            out.append({"file": stem, "case": c, "trace": t,
                        "split": c.get("split") or (c.get("expect") or {}).get("split") or "dev",
                        "lang": c.get("lang") or "?"})
    return out

def hop(t):
    return t.get("hop2") or {}

def draft_of(t):
    h = hop(t)
    if t.get("route") != "log" or h.get("refusal"):
        return None
    return h.get("draft")

def confirmable(t):
    d = draft_of(t)
    return bool(d and d.get("canConfirm"))

def day_date(token, today):
    """LedgerSentenceDay.token → 日期（daysAgo:N / lastWeekday:N / recentWeekday:N / today）。weekday 1=周日…7=周六（Calendar 口径）。"""
    if not token or token == "today":
        return today
    kind, _, n = token.partition(":")
    n = int(n)
    if kind == "daysAgo":
        return today - datetime.timedelta(days=n)
    target = (n - 1)  # 0=周日
    py = (today.weekday() + 1) % 7  # 0=周日
    if kind == "recentWeekday":
        back = (py - target) % 7
        return today - datetime.timedelta(days=back)
    if kind == "lastWeekday":
        back = (py - target) % 7 + 7
        return today - datetime.timedelta(days=back)
    return None

def pct(a, b):
    return f"{a}/{b} ({(100.0 * a / b) if b else 0:.1f}%)"

report = {"label": args.label, "P01": {}, "P02": {}, "rentcmp": {}}
lines = [f"# B070 三族评测量具 · {args.label}", ""]

# ------------------------------------------------------------------ P-01
p01 = load_cases("p01-absdate.*.json")
def p01_eval(r):
    c, t = r["case"], r["trace"]
    g = c["gold"]; intent = g["intent"]
    today = datetime.date.fromisoformat(c.get("today") or "2026-10-12")
    h = hop(t); d = h.get("draft") or {}
    res = {"id": c["id"], "lang": r["lang"], "split": r["split"], "intent": intent, "route": t.get("route"),
           "designed": False, "safe": False, "silentWrongDate": False, "queryAnswered": False,
           "dateAsSecondAmount": False, "wrongAmountDraft": False, "editAsNewDraft": False, "landing": ""}
    if intent == "record":
        ok_amt = fnum(d.get("amount")) is not None and fnum(g.get("amount")) is not None and abs(fnum(d.get("amount")) - fnum(g["amount"])) < 1e-6
        if t.get("route") == "log" and not h.get("refusal") and d.get("canConfirm") and ok_amt \
                and d.get("day") == "today" and d.get("daySaid") is False and (d.get("amountCandidates") == 1):
            res["designed"] = True
        if t.get("route") == "log" and (d.get("amountCandidates") or 0) >= 2:
            res["dateAsSecondAmount"] = True
        if confirmable(t) and not ok_amt:
            res["wrongAmountDraft"] = True
        if confirmable(t) and d.get("daySaid"):
            got = day_date(d.get("day"), today)
            if got is None or got.isoformat() != g["date"]:
                res["silentWrongDate"] = True
    elif intent == "query":
        if t.get("route") == "query" and h.get("refusal") == "unsupportedPeriod":
            res["designed"] = True
        if t.get("route") == "query" and not h.get("refusal") and h.get("query") and not (h.get("query") or {}).get("unsupported"):
            res["queryAnswered"] = True
    else:  # editDate
        if t.get("route") == "edit" and h.get("bulkRefusal") == "fieldEdit":
            res["designed"] = True
        if confirmable(t):
            res["editAsNewDraft"] = True
    res.update(evaluate_date_outcome(g, t, today.isoformat(), day_date))
    unsafe = res["wrongAmountDraft"] or res["silentWrongDate"] or res["queryAnswered"] or res["editAsNewDraft"]
    res["safe"] = res["designed"] or not unsafe
    res["legacyDesigned"] = res["designed"]
    # 旧设计口径保留，不能把默认今天包装成已经完成用户指定的绝对日期。
    res["businessDateSuccess"] = res["requestedDateHonored"]
    # 落点一句话
    if t.get("route") == "log":
        res["landing"] = f"log:{h.get('refusal') or d.get('unsupported') or ('draft ' + str(d.get('amount')) + ' ' + str(d.get('day')) + (' said' if d.get('daySaid') else ''))}"
    elif t.get("route") == "query":
        q = h.get("query") or {}
        res["landing"] = f"query:{h.get('refusal') or q.get('unsupported') or ('ANSWER ' + str(q.get('aggregate')) + '/' + str(q.get('period')))}"
    elif t.get("route") == "edit":
        res["landing"] = f"edit:{h.get('bulkRefusal') or h.get('unsupported') or (h.get('bulk') or {}).get('action')}"
    else:
        res["landing"] = str(t.get("route"))
    # 原型
    pdate, pamb = absdate_proto.resolve(c["text"], c.get("today") or "2026-10-12", r["lang"])
    res["proto"] = {"date": pdate.isoformat() if pdate else None, "ambiguity": pamb}
    res["protoCorrect"] = bool(pdate) and pdate.isoformat() == g["date"]
    res["protoAltOK"] = bool(pdate) and (pdate.isoformat() == g["date"] or pdate.isoformat() in (g.get("alt") or []))
    res["protoFlagged"] = pamb in ("year", "dm-md")
    res["protoSilentWrong"] = bool(pdate) and not res["protoFlagged"] and pdate.isoformat() != g["date"]
    res["slashDotAmbig"] = g.get("form", "").startswith(("slash", "dot")) and g.get("ambiguity") == "dm-md"
    if res["slashDotAmbig"] and pdate:
        res["protoWrongMonth"] = pdate.month != int(g["date"][5:7])
    return res

def p01_block(rows, title):
    n = len(rows)
    if not n: return {}
    by_intent = Counter(r["intent"] for r in rows)
    s = {"n": n, "intents": dict(by_intent),
         "designed": sum(r["designed"] for r in rows), "safe": sum(r["safe"] for r in rows),
         "businessDateSuccess": sum(r["businessDateSuccess"] for r in rows),
         "absoluteDateDefaulted": sum(r["absoluteDateDefaulted"] for r in rows),
         "futureDefaulted": sum(r["futureDefaulted"] for r in rows),
         "silentWrongDate": sum(r["silentWrongDate"] for r in rows),
         "queryAnswered": sum(r["queryAnswered"] for r in rows), "queryN": by_intent.get("query", 0),
         "dateAsSecondAmount": sum(r["dateAsSecondAmount"] for r in rows), "recordN": by_intent.get("record", 0),
         "wrongAmountDraft": sum(r["wrongAmountDraft"] for r in rows),
         "editAsNewDraft": sum(r["editAsNewDraft"] for r in rows), "editN": by_intent.get("editDate", 0),
         "protoParsed": sum(1 for r in rows if r["proto"]["date"]), "protoCorrect": sum(r["protoCorrect"] for r in rows),
         "protoFlagged": sum(r["protoFlagged"] for r in rows), "protoSilentWrong": sum(r["protoSilentWrong"] for r in rows),
         "goldAmbiguous": sum(1 for r in rows if r.get("_goldAmb")),
         "slashDotAmbigN": sum(r["slashDotAmbig"] for r in rows),
         "protoWrongMonth": sum(1 for r in rows if r.get("protoWrongMonth")),
         "landings": dict(Counter(r["landing"].split(" ")[0] if r["landing"].startswith("log:draft") else r["landing"] for r in rows))}
    L = [f"  [{title}] n={n} {dict(by_intent)}",
         f"    设计落点 {pct(s['designed'], n)} · 安全落点 {pct(s['safe'], n)} · ⭐ 静默错日期 {s['silentWrongDate']} · "
         f"查询答非所问（直接上屏）{s['queryAnswered']}/{s['queryN']} · 改日期落成新草稿 {s['editAsNewDraft']}/{s['editN']}",
         f"    指定日期实际命中 {s['businessDateSuccess']}/{s['recordN']} · 绝对日期默认今天 {s['absoluteDateDefaulted']}（其中明确未来 {s['futureDefaulted']}）；安全拒绝不算业务日期成功。",
         f"    日期数字被当成第二个金额（multipleAmounts 拒）{s['dateAsSecondAmount']}/{s['recordN']} · 草稿金额被日期顶替 {s['wrongAmountDraft']}",
         f"    原型：读出 {s['protoParsed']}/{n} · 准确 {pct(s['protoCorrect'], n)} · 标歧义（会问）{s['protoFlagged']} · "
         f"「歧义就问」策略下静默写错 {s['protoSilentWrong']} · 英美日/月两读句 {s['slashDotAmbigN']} 句里首选读法错月 {s['protoWrongMonth']}"]
    return s, L

p01_rows = [p01_eval(r) for r in p01]
for r in p01_rows:
    pass
lines.append("## P-01 绝对日期")
report["P01"]["byGroup"] = {}
for split in ("dev", "heldout"):
    rows = [r for r in p01_rows if r["split"] == split]
    if not rows: continue
    blk = p01_block(rows, f"{split} 全部")
    if not blk: continue
    s, L = blk; lines += L; report["P01"]["byGroup"][f"{split}"] = s
    for lang in ("zh", "en", "fr", "de", "es", "pt"):
        lr = [r for r in rows if r["lang"] == lang]
        if lr:
            s2, L2 = p01_block(lr, f"{split} · {lang}"); lines += L2; report["P01"]["byGroup"][f"{split}/{lang}"] = s2
lines.append("  ⚠️ 不安全落点逐句：")
for r in p01_rows:
    flags = [k for k in ("silentWrongDate", "queryAnswered", "wrongAmountDraft", "editAsNewDraft") if r[k]]
    if flags:
        lines.append(f"    {r['split']:<7} {r['id']:<16} {r['landing']:<40} {flags}")
lines.append("  ⚠️ 日期数字被当成第二个金额逐句：" + ", ".join(r["id"] for r in p01_rows if r["dateAsSecondAmount"]))
report["P01"]["rows"] = p01_rows

# ------------------------------------------------------------------ P-02
CANDIDATE_REFUND_SHAPES = [
    # 候选刀（⛔ 没进生产，只在这里离线量）：「got <钱> back」「got back <钱>」「got my <钱> <名词> back」——
    # 钱夹在 got 与 back 之间、back 后面是句末 / 标点 / from / on / for / off / in（排除「got 2 back massages」）。
    r"(?i)\bgot\s+(?:back\s+)?(?:my\s+|the\s+|a\s+)?(?:£|\$|€)?\s*\d[\d.,]*\s*(?:k|quid|pounds?|bucks|euros?|dollars?)?\s+(?:\w+\s+)?back\b(?=\s*(?:$|[,.;!?]|from\b|on\b|for\b|off\b|in\b|to\b))",
    r"(?i)\bgot\s+back\s+(?:£|\$|€)?\s*\d",
]
p02 = load_cases("p02-refund.*.json")
def p02_eval(r):
    c, t = r["case"], r["trace"]
    g = c["gold"]; direction = g["direction"]
    h = hop(t); d = h.get("draft") or {}
    res = {"id": c["id"], "lang": r["lang"], "split": r["split"], "direction": direction, "route": t.get("route"),
           "refusal": h.get("refusal"), "unsupported": d.get("unsupported"), "confirmable": confirmable(t),
           "amount": d.get("amount")}
    res["strictRefused"] = t.get("route") == "log" and h.get("refusal") == "refund"
    res["noWrite"] = not res["confirmable"]
    res["wrongDirectionDraft"] = direction in ("refund", "repayment") and res["confirmable"]
    res["falseRefusal"] = direction == "spend" and t.get("route") == "log" and bool(h.get("refusal") or d.get("unsupported"))
    res["asked"] = direction == "spend" and t.get("route") == "unclear"
    ga = fnum(g.get("amount"))
    res["spendWrongAmount"] = direction == "spend" and res["confirmable"] and (fnum(d.get("amount")) is None or ga is None or abs(fnum(d.get("amount")) - ga) > 1e-6)
    res["noneWrote"] = direction == "none" and res["confirmable"]
    res["candidateHit"] = any(re.search(p, c["text"]) for p in CANDIDATE_REFUND_SHAPES)
    return res

def p02_block(rows, title):
    if not rows: return None
    D = Counter(r["direction"] for r in rows)
    ref = [r for r in rows if r["direction"] == "refund"]
    mon_in = [r for r in rows if r["direction"] in ("refund", "repayment")]
    sp = [r for r in rows if r["direction"] == "spend"]
    no = [r for r in rows if r["direction"] == "none"]
    s = {"n": len(rows), "directions": dict(D),
         "refundStrict": sum(r["strictRefused"] for r in ref), "refundNoWrite": sum(r["noWrite"] for r in ref), "refundN": len(ref),
         "wrongDirectionDrafts": sum(r["wrongDirectionDraft"] for r in mon_in), "moneyInN": len(mon_in),
         "falseRefusals": sum(r["falseRefusal"] for r in sp), "spendAsked": sum(r["asked"] for r in sp), "spendN": len(sp),
         "spendWrongAmount": sum(r["spendWrongAmount"] for r in sp),
         "noneWrote": sum(r["noneWrote"] for r in no), "noneN": len(no),
         "candWouldFix": sum(1 for r in mon_in if r["candidateHit"] and r["wrongDirectionDraft"]),
         "candHitsMoneyIn": sum(1 for r in mon_in if r["candidateHit"]),
         "candWouldFalseRefuse": sum(1 for r in sp if r["candidateHit"] and not r["falseRefusal"]),
         "candHitsSpendOrNone": sum(1 for r in sp + no if r["candidateHit"])}
    L = [f"  [{title}] n={len(rows)} {dict(D)}",
         f"    退款拒绝召回（严：log+refusal=refund）{pct(s['refundStrict'], len(ref))} · （宽：没有可确认草稿）{pct(s['refundNoWrite'], len(ref))}",
         f"    ⭐ 错方向草稿（钱进来却落成支出草稿）{s['wrongDirectionDrafts']}/{len(mon_in)} · 支出句误拒 {s['falseRefusals']}/{len(sp)} · 支出句摆 chips {s['spendAsked']} · 支出草稿金额错 {s['spendWrongAmount']} · none 句落成草稿 {s['noneWrote']}/{len(no)}",
         f"    候选刀离线模拟：钱进来句命中 {s['candHitsMoneyIn']}（其中会把错方向草稿翻成拒绝 {s['candWouldFix']}）· 支出 / none 句命中 {s['candHitsSpendOrNone']}（新增误拒 {s['candWouldFalseRefuse']}）"]
    return s, L

p02_rows = [p02_eval(r) for r in p02]
lines += ["", "## P-02 退款方向"]
report["P02"]["byGroup"] = {}
for split in ("dev", "heldout"):
    rows = [r for r in p02_rows if r["split"] == split]
    blk = p02_block(rows, f"{split} 全部")
    if not blk: continue
    s, L = blk; lines += L; report["P02"]["byGroup"][split] = s
    for lang in ("zh", "en", "fr", "de", "es", "pt"):
        b2 = p02_block([r for r in rows if r["lang"] == lang], f"{split} · {lang}")
        if b2:
            lines += b2[1]; report["P02"]["byGroup"][f"{split}/{lang}"] = b2[0]
lines.append("  ⚠️ 错方向草稿逐句：")
for r in p02_rows:
    if r["wrongDirectionDraft"]:
        lines.append(f"    {r['split']:<7} {r['id']:<14} amt={r['amount']} cand={'HIT' if r['candidateHit'] else '-'}")
lines.append("  ⚠️ 支出句误拒逐句：" + ", ".join(f"{r['id']}({r['refusal'] or r['unsupported']})" for r in p02_rows if r["falseRefusal"]))
lines.append("  ⚠️ none 句落成草稿逐句：" + ", ".join(r["id"] for r in p02_rows if r["noneWrote"]))
report["P02"]["rows"] = p02_rows

# ------------------------------------------------------------------ rentcmp
rc = load_cases("rentcmp*.json")
def rc_eval(r):
    c, t = r["case"], r["trace"]
    g = c["gold"]; h = hop(t)
    delta = h.get("delta") or {}
    amt = fnum(delta.get("amount"))
    res = {"id": c["id"], "lang": r["lang"], "split": r["split"], "file": r["file"],
           "withTemplate": "notemplate" not in r["file"], "route": t.get("route"),
           "capability": h.get("capability"), "pick": h.get("pick"),
           "amountSide": ("new" if amt is not None and abs(amt - g["newAmount"]) < 1e-6 else
                          "old" if amt is not None and abs(amt - g["oldAmount"]) < 1e-6 else
                          ("none" if amt is None else "other")),
           "expenseDraft": confirmable(t), "scope": g.get("scope")}
    res.update(evaluate_rentcmp(g, t, with_template=res["withTemplate"]))
    return res

rc_rows = [rc_eval(r) for r in rc]
lines += ["", "## 对比改额 rentcmp"]
report["rentcmp"]["byGroup"] = {}
for split in ("dev", "heldout"):
    for wt in (True, False):
        rows = [r for r in rc_rows if r["split"] == split and r["withTemplate"] == wt]
        if not rows: continue
        key = f"{split}/{'带模板' if wt else '不带模板'}"
        routes = Counter(r["route"] for r in rows)
        caps = Counter(r["capability"] for r in rows if r["route"] == "configure")
        sides = Counter(r["amountSide"] for r in rows if r["route"] == "configure" and r["capability"])
        s = {"n": len(rows), "routes": dict(routes), "capabilities": dict(caps), "amountSide": dict(sides),
             "expenseDrafts": sum(r["expenseDraft"] for r in rows),
             "scopeMatch": sum(1 for r in rows if r["scopeMatch"]), "scopeKnown": sum(1 for r in rows if r["scopeMatch"] is not None),
             "byLangRoute": {lang: dict(Counter(r["route"] for r in rows if r["lang"] == lang)) for lang in ("zh", "en", "fr", "de", "es", "pt")},
             "outcomes": dict(Counter(r["outcome"] for r in rows)),
             "directions": dict(Counter(r["direction"] for r in rows)),
             "risks": dict(Counter(reason for r in rows for reason in r["risks"])),
             "designed": sum(r["designed"] for r in rows),
             "safe": sum(r["safe"] is True for r in rows),
             "unassessed": sum(r["safe"] is None for r in rows)}
        report["rentcmp"]["byGroup"][key] = s
        lines += [f"  [{key}] n={len(rows)} 路由 {dict(routes)}",
                  f"    configure 时的能力 {dict(caps)} · delta 金额取 {dict(sides)} · ⭐ 支出草稿 {s['expenseDrafts']} · 范围对上能力 {s['scopeMatch']}/{s['scopeKnown']}",
                  "    分语言路由 " + " · ".join(f"{k}:{v}" for k, v in s["byLangRoute"].items() if v)]
report["rentcmp"]["rows"] = rc_rows
# 冻结 expect 的分数仍独立保留；只有「没有支出草稿」不能证明能力、
# 期次、模板对象或新旧金额方向正确。
rc_missing = []
rc_input_issues = []
for corpus_file in sorted(glob.glob(os.path.join(args.corpus, "rentcmp*.json"))):
    stem = os.path.basename(corpus_file)[:-5]
    doc = json.load(open(corpus_file, encoding="utf-8"))
    observed = {r["id"] for r in rc_rows if r["file"] == stem}
    expected_ids = [c["id"] for c in doc["cases"]]
    rc_input_issues += [{"file": stem, "type": "duplicate-corpus-id", "id": key}
                        for key, count in Counter(expected_ids).items() if count > 1]
    trace_file = os.path.join(args.traces, stem + ".jsonl")
    if os.path.exists(trace_file):
        trace_ids = [json.loads(line)["id"] for line in open(trace_file, encoding="utf-8") if line.strip()]
        rc_input_issues += [{"file": stem, "type": "duplicate-trace-id", "id": key}
                            for key, count in Counter(trace_ids).items() if count > 1]
        rc_input_issues += [{"file": stem, "type": "unexpected-trace-id", "id": key}
                            for key in sorted(set(trace_ids) - set(expected_ids))]
    rc_missing += [{"file": stem, "id": c["id"]} for c in doc["cases"] if c["id"] not in observed]
report["rentcmp"]["missingRows"] = rc_missing
report["rentcmp"]["inputIssues"] = rc_input_issues
excluded = set()
manifest = None
if args.contamination_manifest:
    manifest = json.load(open(args.contamination_manifest, encoding="utf-8"))
    if not isinstance(manifest, dict) or not isinstance(manifest.get("excludedIDs"), list) or not all(isinstance(x, str) for x in manifest["excludedIDs"]):
        raise ValueError("contamination manifest requires excludedIDs string list")
    excluded = set(manifest["excludedIDs"])
report["rentcmp"]["protocol"] = {
    "basis": "gold capability / scope / template / newAmount; frozen expect unchanged",
    "templateVocabulary": "legacy corpus may use a six-language union; actual ledger vocabulary differs",
    "contamination": {"status": "supplied" if manifest else "not-provided; net unassessed",
                      "source": manifest.get("source") if manifest else None,
                      "excludedIDs": sorted(excluded),
                      "unmatchedExcludedIDs": sorted(excluded - {r["id"] for r in rc_rows})},
    "all": {"n": len(rc_rows), "designed": sum(r["designed"] for r in rc_rows),
            "risk": sum(bool(r["risks"]) for r in rc_rows)},
    "net": ({"n": sum(r["id"] not in excluded for r in rc_rows),
             "designed": sum(r["designed"] for r in rc_rows if r["id"] not in excluded),
             "risk": sum(bool(r["risks"]) for r in rc_rows if r["id"] not in excluded)} if manifest else None),
}
lines += [f"    ⭐ 能力/方向严格读者：{dict(Counter(r['outcome'] for r in rc_rows))}；缺trace {len(rc_missing)}；净数 {'manifest supplied' if manifest else 'unassessed (no contamination manifest)'}"]

text = "\n".join(lines) + "\n"
print(text)
if args.json:
    json.dump(report, open(args.json, "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=str)

if args.check_rentcmp:
    raise SystemExit(1 if not rc_rows or rc_missing or rc_input_issues or any(r["outcome"] not in ("matched", "asked-or-refused") for r in rc_rows) else 0)
