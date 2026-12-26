#!/usr/bin/env python3
"""
grade.py —— 给 scripts/ailab/trace 的 JSONL 产物判分（2026-09-05 AI 接口审计）。

用法：
    python3 scratchpad/ai-audit-2026-09-05/grade.py traces/xxx.jsonl [--fails-only] [--json out.json]

判分口径（⛔ 与 scripts/ailab 的 golden 无关，这是审计语料自己的判据）：
  · `expect.route` 必判。
  · `expect.draft / query / bulk / delta / capability / teach` 里**写了的键才判**；
    值写 null = 断言那一格为 nil / false / 缺席。
  · 金额按字符串比（"100" == "100.0" 视为相同，按 float 比）。
  · category 在 draft 里只有写了才判（同 P9 纪律：猜错无害）。
  · route 为 outOfScope/unclear 的期望只判 route。
"""
import json, sys, argparse
from collections import defaultdict

def norm(v):
    if v is None: return None
    if isinstance(v, bool): return v
    if isinstance(v, (int, float)): return float(v)
    if isinstance(v, str):
        s = v.strip()
        if s == "" or s == "<null>": return None
        try:
            return float(s)
        except ValueError:
            return s.lower()
    if isinstance(v, list): return [norm(x) for x in v]
    return v

def cmp(expected, actual):
    e, a = norm(expected), norm(actual)
    if e is None:
        return a in (None, False, 0.0, "") or a == []
    if isinstance(e, float) and isinstance(a, float):
        return abs(e - a) < 1e-6
    if isinstance(e, list) and isinstance(a, list):
        return sorted(map(str, e)) == sorted(map(str, a))
    return e == a

def grade(t):
    exp = t.get("expect") or {}
    fails = []
    if "route" in exp and not cmp(exp["route"], t.get("route")):
        fails.append(f"route: want {exp['route']} got {t.get('route')}")
        return fails
    h = t.get("hop2") or {}
    def section(name, actual):
        want = exp.get(name)
        if not isinstance(want, dict): return
        actual = actual or {}
        for k, v in want.items():
            if not cmp(v, actual.get(k)):
                fails.append(f"{name}.{k}: want {v!r} got {actual.get(k)!r}")
    if "refusal" in exp:
        if not cmp(exp["refusal"], h.get("refusal")):
            fails.append(f"refusal: want {exp['refusal']!r} got {h.get('refusal')!r}")
    draft = h.get("draft") or {}
    if "unsupported" in draft: draft = dict(draft)  # keep
    section("draft", {**draft, "refusal": h.get("refusal")})
    q = h.get("query") or {}
    section("query", {**q, "refusal": h.get("refusal")})
    b = h.get("bulk") or {}
    section("bulk", {**b, "refusal": h.get("refusal"), "unsupported": h.get("unsupported"), "bulkRefusal": h.get("bulkRefusal")})
    if "capability" in exp and not cmp(exp["capability"], h.get("capability")):
        fails.append(f"capability: want {exp['capability']!r} got {h.get('capability')!r} (pick={h.get('pick')} opts={h.get('options')})")
    section("delta", h.get("delta"))
    section("deltaLists", h.get("deltaLists"))
    if "teach" in exp:
        got = "capabilityIndex" if h.get("outcome") == "capabilityIndex" else "guide"
        if not cmp(exp["teach"], got):
            fails.append(f"teach: want {exp['teach']!r} got {got!r}")
    return fails

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--fails-only", action="store_true")
    ap.add_argument("--json")
    args = ap.parse_args()
    rows = []
    for f in args.files:
        for line in open(f, encoding="utf-8"):
            line = line.strip()
            if not line: continue
            t = json.loads(line)
            t["_file"] = f
            rows.append(t)
    total = 0; passed = 0
    by = defaultdict(lambda: [0, 0])
    out = []
    for t in rows:
        if "expect" not in t: continue
        total += 1
        fails = grade(t)
        ok = not fails
        passed += ok
        lang = t.get("lang", "?"); split = (t.get("expect") or {}).get("split") or t.get("split") or "dev"
        kind = (t.get("expect") or {}).get("kind") or t.get("kind") or "-"
        for key in (f"lang={lang}", f"split={split}", f"kind={kind}", f"route={t.get('route')}"):
            by[key][1] += 1; by[key][0] += ok
        out.append({"id": t.get("id"), "text": t.get("text"), "lang": lang, "split": split,
                    "ok": ok, "fails": fails, "route": t.get("route"),
                    "gate": t.get("gate"), "hop2": t.get("hop2"), "note": t.get("note")})
        if ok and args.fails_only: continue
        mark = "PASS" if ok else "FAIL"
        g = t.get("gate") or {}
        print(f"[{mark}] {t.get('id')!s:<22} {lang:<2} {split:<7} {t.get('text')}")
        if not ok:
            print(f"        route={t.get('route')} gate[D={g.get('domainSignal')} tag={g.get('tagVerb')} prior={g.get('prior')}/{g.get('priorMarker')} model={g.get('modelVerb')}]")
            for fl in fails: print(f"        ✗ {fl}")
    print(f"\n== 汇总: {passed}/{total} ({(100.0*passed/total if total else 0):.1f}%)")
    # ⭐ 2026-09-08「多问一句」拍板之后的第二个口径：路由一跳分三档（对 / 问 / 错）。
    #    `unclear` 在整句 pass 率里记 FAIL（它确实没一次完成），但它是一次**问**、不是一次**错** ——
    #    评测要同时看错路由率与问句率，⛔ 别再只报一个 pass 率。
    r_ok = sum(1 for r in rows if (r.get("expect") or {}).get("route") and r.get("route") == r["expect"]["route"])
    r_ask = sum(1 for r in rows if (r.get("expect") or {}).get("route") and r.get("route") == "unclear" and r["expect"]["route"] != "unclear")
    r_n = sum(1 for r in rows if (r.get("expect") or {}).get("route"))
    print(f"   路由三档: 对 {r_ok} · 问 {r_ask} · 错 {r_n - r_ok - r_ask}  （/{r_n}）")
    for k in sorted(by):
        p, n = by[k]
        print(f"   {k:<24} {p}/{n} ({100.0*p/n:.1f}%)")
    if args.json:
        json.dump({"total": total, "passed": passed, "by": by, "cases": out}, open(args.json, "w"), ensure_ascii=False, indent=1)

if __name__ == "__main__":
    main()
