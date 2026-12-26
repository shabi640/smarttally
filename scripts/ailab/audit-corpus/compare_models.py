#!/usr/bin/env python3
"""
compare_models.py —— 两次**带模型**跑批逐句对比（2026-09-22，AFM 2 → AFM 3 重跑时写的）。

用法：
    python3 scripts/ailab/audit-corpus/compare_models.py <旧目录> <新目录> [--only blind-user] [--ask-old] [--flips]

  · 两边是 `run_all.sh` / `trace/run.sh --out` 的产物目录，同名 JSONL 按句 id 对齐（只比两边都有的句子）。
  · `--ask-old`：旧目录是 2026-09-08「多问一句」之前那棵树跑的（如 09-08 的全量 trace），
    离线套上 `decideWithEvidence` 那条规则（无先验 ∧ 无标签票 ∧ 有模型票 ⇒ unclear）再比。
  · 输出：每份语料的整句 / 错路由 / 问句变化、合计的路由三档、三票各自的表现、第二跳逐格（只看两边路由都对的句子）。

⚠️ 比的是**模型**，前提是两边代码判据相同：先拿两棵树各跑一遍 `--no-model` 用 `compare_nomodel.py` 确认
   代码侧逐句一致，再用这个脚本 —— 否则代码的变化会被算到模型头上。
⚠️ 两边的主币种口径要一样（`blind-dev.*` 文件里没写 `home`，默认 GBP；09-08 的 `ask/` 那份是 `--home CNY` 跑的）。
"""
import argparse, copy, glob, json, os, sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import grade as G  # 同一份判分

VERBS = {"log", "query", "edit", "configure", "teach"}


def load(path):
    rows = {}
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if line:
            t = json.loads(line)
            rows[t["id"]] = t
    return rows


def apply_ask(t):
    g = t.get("gate") or {}
    if t.get("route") in VERBS and g.get("prior") is None and g.get("tagVerb") is None and g.get("modelVerb"):
        t = copy.deepcopy(t)
        t["route"] = "unclear"
        t.pop("hop2", None)
    return t


def tier(t):
    want = (t.get("expect") or {}).get("route")
    if t.get("route") == want:
        return "对"
    return "问" if t.get("route") == "unclear" else "错"


def tiers(rows):
    rows = [t for t in rows if "expect" in t]
    c = Counter(tier(t) for t in rows if (t.get("expect") or {}).get("route"))
    return dict(n=sum(c.values()), ok=c["对"], ask=c["问"], wrong=c["错"],
                passed=sum(1 for t in rows if not G.grade(t)), total=len(rows))


def fmt(d):
    n = d["n"] or 1
    return (f"对 {d['ok']:>4} ({100*d['ok']/n:4.1f}%) · 问 {d['ask']:>3} ({100*d['ask']/n:4.1f}%) · "
            f"错 {d['wrong']:>3} ({100*d['wrong']/n:4.1f}%) | 整句 {d['passed']}/{d['total']} ({100*d['passed']/max(d['total'],1):.1f}%)")


def votes(rows):
    c = Counter()
    for t in rows:
        want = (t.get("expect") or {}).get("route")
        if want not in VERBS:
            continue
        g = t.get("gate") or {}
        c["n"] += 1
        for k, v in (("model", g.get("modelVerb")), ("tag", g.get("tagVerb")), ("prior", g.get("prior"))):
            c[k + "_has"] += v is not None
            c[k + "_ok"] += v == want
        c["oos"] += t.get("route") == "outOfScope"
    return (f"n={c['n']}  模型票 投 {c['model_has']} 对 {c['model_ok']} · 标签票 投 {c['tag_has']} 对 {c['tag_ok']}"
            f" · 先验 投 {c['prior_has']} 对 {c['prior_ok']} · 域闸顶回 {c['oos']}")


def field_rows(A, B):
    acc = defaultdict(lambda: [0, 0, 0])
    for i, a in A.items():
        b = B[i]
        exp = a.get("expect") or {}
        if tier(a) != "对" or tier(b) != "对":
            continue
        for sec in ("draft", "query", "bulk", "delta"):
            want = exp.get(sec)
            if not isinstance(want, dict):
                continue
            for k, v in want.items():
                def ok(t):
                    h = t.get("hop2") or {}
                    d = dict(h.get(sec) or {})
                    d.setdefault("refusal", h.get("refusal"))
                    return G.cmp(v, d.get(k))
                r = acc[f"{sec}.{k}"]
                r[0] += 1; r[1] += ok(a); r[2] += ok(b)
        if "capability" in exp:
            r = acc["capability"]
            r[0] += 1
            r[1] += G.cmp(exp["capability"], (a.get("hop2") or {}).get("capability"))
            r[2] += G.cmp(exp["capability"], (b.get("hop2") or {}).get("capability"))
    return acc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("old"); ap.add_argument("new")
    ap.add_argument("--only", help="只比文件名含这个子串的语料")
    ap.add_argument("--ask-old", action="store_true", help="旧目录离线套「多问一句」")
    ap.add_argument("--flips", action="store_true", help="逐句列出路由档位翻转")
    args = ap.parse_args()

    A, B = {}, {}
    print(f"{'语料':<24} 整句（旧→新/共）  错路由  问句")
    for fb in sorted(glob.glob(os.path.join(args.new, "*.jsonl"))):
        name = os.path.basename(fb)[:-6]
        fa = os.path.join(args.old, name + ".jsonl")
        if (args.only and args.only not in name) or not os.path.exists(fa):
            continue
        a = load(fa); b = load(fb)
        if args.ask_old:
            a = {i: apply_ask(t) for i, t in a.items()}
        ids = [i for i in a if i in b and "expect" in a[i]]
        ta, tb = tiers(a[i] for i in ids), tiers(b[i] for i in ids)
        print(f"{name:<24} {ta['passed']:>3}→{tb['passed']:>3}/{len(ids):<4} {ta['wrong']:>3}→{tb['wrong']:<3} {ta['ask']:>3}→{tb['ask']:<3}")
        for i in ids:
            A[name + "/" + i] = a[i]; B[name + "/" + i] = b[i]

    print(f"\n旧  {fmt(tiers(A.values()))}\n新  {fmt(tiers(B.values()))}")
    flips = Counter((tier(A[k]), tier(B[k])) for k in A if tier(A[k]) != tier(B[k]))
    pf = Counter((not G.grade(A[k]), not G.grade(B[k])) for k in A)
    print("路由档位翻转：" + (", ".join(f"{x}→{y} {n}" for (x, y), n in sorted(flips.items())) or "无"))
    print(f"整句：过→挂 {pf[(True, False)]} · 挂→过 {pf[(False, True)]}")
    if args.flips:
        for k in A:
            a, b = A[k], B[k]
            if tier(a) != tier(b):
                ga, gb = a.get("gate") or {}, b.get("gate") or {}
                print(f"  {tier(a)}→{tier(b)} {k:<40} want={a['expect'].get('route')} {a.get('route')}→{b.get('route')}"
                      f"  tag {ga.get('tagVerb')}→{gb.get('tagVerb')} model {ga.get('modelVerb')}→{gb.get('modelVerb')} | {a.get('text')}")

    print(f"\n三票（期望是五动词之一的句子）\n  旧 {votes(A.values())}\n  新 {votes(B.values())}")

    print(f"\n第二跳逐格（两边路由都对；n ≥ 5）\n  {'格':<22} {'n':>4}   旧       新")
    for k, (n, x, y) in sorted(field_rows(A, B).items(), key=lambda kv: -kv[1][0]):
        if n >= 5:
            print(f"  {k:<22} {n:>4}  {100*x/n:5.1f}%  {100*y/n:5.1f}%  {y-x:+d}")


if __name__ == "__main__":
    main()
