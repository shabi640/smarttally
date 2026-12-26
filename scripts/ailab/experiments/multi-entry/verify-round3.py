#!/usr/bin/env python3
"""round3 的四条**开跑前**机检 —— 任何一条红就别跑。

① 语料 184 句与 round2 冻结的 SHA256 逐字节一致（⛔ 一字不改）。
② `Sources3/Judge.swift` 是 round2 `Sources/Main.swift` 第 10–292 行的逐字切片（判分器不改）。
③ `Sources3/Arms3.swift` 里那三段下游是 `Sources/Arms.swift` 的逐行切片（对照才算数）。
④ F1 的 5 个新造 few-shot 里，**没有一个店名/商品名/句子**出现在 184 句语料里（防污染）。
"""
import hashlib, json, pathlib, re, sys

ROOT = pathlib.Path(__file__).parent
FREEZE = ROOT / "results" / "round2-freeze.sha256"
bad = []


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


# ① 冻结校验
frozen = {}
for line in FREEZE.read_text().splitlines():
    if not line.strip():
        continue
    h, name = line.split(None, 1)
    frozen[name.strip()] = h
for name, want in frozen.items():
    got = sha(ROOT / name)
    ok = got == want
    print(f"{'✓' if ok else '✗'} ① 冻结 {name:24} {got[:16]}… {'== round2' if ok else '≠ round2 ' + want[:16]}")
    if not ok:
        bad.append(f"① {name} 变了")

# ② 判分器切片
main = (ROOT / "Sources" / "Main.swift").read_text(encoding="utf-8").splitlines(keepends=True)
judge = (ROOT / "Sources3" / "Judge.swift").read_text(encoding="utf-8").splitlines(keepends=True)
want = "".join(main[9:292])
got = "".join(judge[6:])
print(f"{'✓' if want == got else '✗'} ② Judge.swift == Main.swift[10..292]（判分器一字不改）")
if want != got:
    bad.append("② 判分器切片对不上")

# ③ Arms3 的三段下游
arms = (ROOT / "Sources" / "Arms.swift").read_text(encoding="utf-8").splitlines(keepends=True)
arms3 = (ROOT / "Sources3" / "Arms3.swift").read_text(encoding="utf-8")
for name, (lo, hi) in {"resolveSegment": (242, 274),
                       "armBDownstream": (345, 423),
                       "distance": (427, 431)}.items():
    chunk = "".join(arms[lo - 1:hi]).rstrip("\n")
    ok = chunk in arms3
    print(f"{'✓' if ok else '✗'} ③ Arms3.swift 含 Arms.swift[{lo}..{hi}] 逐字（{name}）")
    if not ok:
        bad.append(f"③ {name} 不是逐字拷贝")

# ④ few-shot 防污染
corpus = json.loads((ROOT / "corpus.json").read_text(encoding="utf-8"))
texts = [c["text"] for c in corpus["cases"]]
blob = " || ".join(texts)
head = (ROOT / "parts" / "Arms3.head.swift.in").read_text(encoding="utf-8")
m = re.search(r'static let fewShot = """\n(.*?)\n    """', head, re.S)
if not m:
    bad.append("④ 找不到 fewShot")
    print("✗ ④ 找不到 fewShot 块")
else:
    shots = [l.strip() for l in m.group(1).splitlines() if l.strip()]
    print(f"·  ④ few-shot 共 {len(shots)} 条")
    # 每条示例里被引号括起来的那句话 = 例句；例句与它的每个「词」都不许在语料里
    for s in shots:
        for quoted in re.findall(r'"([^"]+)"', s):
            hit = quoted in blob
            print(f"   {'✗' if hit else '✓'} 例句 «{quoted}» {'出现在语料里！' if hit else '不在语料里'}")
            if hit:
                bad.append(f"④ 例句 {quoted} 取自语料")
    # 专有名词逐个查
    for token in ["Canon", "EOS 90D", "camera bag", "罗技", "G304", "鼠标",
                  "Salt and Pepper Grill", "Decathlon", "Currys", "Shell",
                  "老乡鸡", "面包新语"]:
        hit = token in blob
        print(f"   {'✗' if hit else '✓'} 专名 «{token}» {'出现在语料里！' if hit else '不在语料里'}")
        if hit:
            bad.append(f"④ 专名 {token} 取自语料")

print()
if bad:
    print("✗ 开跑前机检不过：\n  - " + "\n  - ".join(bad))
    sys.exit(1)
print("✓ 四条开跑前机检全过")
