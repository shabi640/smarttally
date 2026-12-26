#!/usr/bin/env python3
# 把 batch2 的三个 fragment 逐字拼进 corpus.json 的 cases 数组尾部。
# ⛔ 旧 58 句的字节一个不动（纯文本插入，不做 json.dump 重排版）。
import json, io, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parent
CORPUS = ROOT.parent / "corpus.json"
BASE = ROOT.parent / "corpus.round1.json"

base_text = BASE.read_text(encoding="utf-8")
old = json.loads(base_text)
assert len(old["cases"]) == 58, len(old["cases"])

frag_text_parts = []
new_cases = []
for name in ["fragment-a.json", "fragment-b.json", "fragment-c.json"]:
    raw = (ROOT / name).read_text(encoding="utf-8")
    obj = json.loads(raw)                      # 语法先验一遍
    new_cases.extend(obj["cases"])
    # 取 `{ "cases": [` 与结尾 `] }` 之间的原文，保持手写排版
    start = raw.index("[", raw.index('"cases"')) + 1
    end = raw.rindex("]")
    frag_text_parts.append(raw[start:end].strip("\n"))

# id 唯一性
ids = [c["id"] for c in old["cases"]] + [c["id"] for c in new_cases]
dupes = {i for i in ids if ids.count(i) > 1}
assert not dupes, f"重复 id: {dupes}"

# 结构自检
for c in new_cases:
    assert c.get("batch") == 2, c["id"]
    assert c["split"] in ("dev", "heldout"), c["id"]
    e = c["expect"]
    if "refusal" in e:
        assert "entries" not in e, c["id"]
    else:
        assert e["entries"], c["id"]
        for x in e["entries"]:
            assert "seg" in x and x["seg"], (c["id"], x)
            assert x["amount"] is not None, (c["id"], x)
            assert x["seg"] in c["text"] or x["seg"].replace(" ", "") in c["text"].replace(" ", ""), (c["id"], x["seg"])
            if x["merchant"]:
                assert x["merchant"].replace(" ", "").lower() in x["seg"].replace(" ", "").lower(), (c["id"], x)

# 拼文本：找到 cases 数组最后一个 `}` 与结尾 `]` 之间
tail_idx = base_text.rindex("]")            # cases 数组的收尾（文件里 cases 是最后一个数组）
head = base_text[:tail_idx].rstrip()
assert head.endswith("}"), head[-40:]
body = "\n\n    ,\n    " + ",\n    ".join(p.strip() for p in frag_text_parts)
out = head + body + "\n  " + base_text[tail_idx:]

CORPUS.write_text(out, encoding="utf-8")
merged = json.loads(CORPUS.read_text(encoding="utf-8"))
assert len(merged["cases"]) == 58 + len(new_cases), len(merged["cases"])
# 旧句逐字未变
assert merged["cases"][:58] == old["cases"]

from collections import Counter
fam = Counter(c.get("family", "batch1") for c in merged["cases"])
spl = Counter((c.get("batch", 1), c["split"]) for c in merged["cases"])
lang = Counter(c["lang"] for c in merged["cases"] if c.get("batch") == 2)
print("总句数", len(merged["cases"]), "| 新增", len(new_cases))
print("分族", dict(fam))
print("分批×split", dict(spl))
print("batch2 分语言", dict(lang))
print("batch2 heldout 占比 %.1f%%" % (100 * sum(1 for c in new_cases if c["split"] == "heldout") / len(new_cases)))
print("digitTrap 句数", sum(1 for c in merged["cases"] if c.get("digitTrap")))
