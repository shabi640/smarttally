#!/usr/bin/env python3
"""compare_nomodel.py <before_dir> <after_dir> —— 逐语料比对 --no-model 产物的域闸/先验/路由。
   两边 JSONL 同名；只看代码侧三格（domainSignal / prior / route）。"""
import json, sys, glob, os
before, after = sys.argv[1], sys.argv[2]
tot = {"gate_opened": 0, "gate_closed": 0, "route_toward": 0, "route_away": 0, "route_other": 0, "n": 0}
for fa in sorted(glob.glob(os.path.join(after, "*.jsonl"))):
    name = os.path.basename(fa)
    fb = os.path.join(before, name.replace(".jsonl", ".nomodel.jsonl")) if not name.endswith(".nomodel.jsonl") else os.path.join(before, name)
    if not os.path.exists(fb):
        fb = os.path.join(before, name)
    if not os.path.exists(fb): continue
    A = {json.loads(l)["id"]: json.loads(l) for l in open(fb)}
    B = {json.loads(l)["id"]: json.loads(l) for l in open(fa)}
    lines = []
    for k, b in B.items():
        a = A.get(k)
        if not a: continue
        tot["n"] += 1
        want = (b.get("expect") or {}).get("route")
        ga, gb = a["gate"], b["gate"]
        if ga.get("domainSignal") != gb.get("domainSignal"):
            tot["gate_opened" if gb.get("domainSignal") else "gate_closed"] += 1
        if a.get("route") != b.get("route"):
            kind = "→want" if b.get("route") == want else ("×away" if a.get("route") == want else "other")
            tot[{"→want": "route_toward", "×away": "route_away", "other": "route_other"}[kind]] += 1
            lines.append(f"  {kind:6} {k:<34} {b['text'][:60]!s:<62} {a.get('route')}({ga.get('priorMarker')}) → {b.get('route')}({gb.get('priorMarker')}) want={want}")
    if lines:
        print(f"== {name} ({len(lines)} route flips)")
        print("\n".join(sorted(lines)))
print("\nTOTAL", tot)
