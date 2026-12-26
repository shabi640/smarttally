#!/usr/bin/env python3
"""把 scripts/ailab/corpus 的既有语料折成 trace 探针的输入格式（只为代码侧路由对照；期望只写 route）。"""
import json, sys, os
SRC = sys.argv[1]; OUT = sys.argv[2]
def load(name):
    return json.load(open(os.path.join(SRC, name)))
cases = []
d = load("intent-route.json")
for c in d["cases"]:
    v = c["verb"]
    cases.append({"id": "p5-" + c["id"], "text": c["text"], "split": c.get("split", "dev"),
                  "expect": {"route": v}})
d = load("capability-route.json")
for c in d["cases"]:
    cases.append({"id": "p6-" + c["id"], "text": c["text"], "split": c.get("split", "dev"),
                  "expect": {"route": "configure", "capability": c["capability"]}})
d = load("out-of-scope.json")
for i, s in enumerate(d.get("sentences", [])):
    text = s if isinstance(s, str) else s.get("text")
    cases.append({"id": f"p2c-{i+1}", "text": text, "split": "dev", "expect": {"route": "outOfScope"}})
for name, prefix, route in [("ledger-query.json", "p7", "query"), ("ledger-edit.json", "p8", "edit"),
                            ("ledger-sentence.json", "p9", "log")]:
    d = load(name)
    for c in d["cases"]:
        # 这三族直调第二跳、跳过路由；这里只作「代码侧路由会不会把它们顶回去」的对照，期望写它们的动词。
        cases.append({"id": f"{prefix}-{c['id']}", "text": c["text"], "split": c.get("split", "dev"),
                      "expect": {"route": route}, "note": "ailab 第二跳语料；期望动词是族名，⛔ 不是路由判据"})
out = {"_comment": "scripts/ailab/corpus 折成 trace 输入（fix-router 对照用）", "today": "2026-09-05", "home": "GBP",
       "vocabulary": {"category": ["餐饮", "日用", "交通", "购物", "娱乐", "账单", "订阅", "医疗", "房租",
                                   "Dining", "Groceries", "Transport", "Shopping", "Entertainment", "Bills", "Subscriptions", "Health", "Rent"],
                      "currency": ["GBP", "EUR", "CNY"], "account": ["健身卡", "地铁卡", "Gym card", "Oyster card"]},
       "cases": cases}
json.dump(out, open(OUT, "w"), ensure_ascii=False, indent=1)
print(len(cases), "cases")
