#!/usr/bin/env python3
"""把 translations/*.json 合成 finance/Localization+Translations.swift。

输入：translations/<lang>.part<N>.json —— 每份是「中文模板 → 译文」的字典，
      译文要么是字符串，要么是 {"one": …, "other": …}（复数）。
      同一语言的多个 part 会被合并；part 之间不该有重复 key，重复了会报错退出。
输出：finance/Localization+Translations.swift —— 一个编译期字典，零运行时 IO。

哪些 key 该进表、哪些 key 需要单复数，**直接从源码里抽**（复用
`check-translations.py` 的抽取器，全仓唯一一份）。曾经这里读的是一份手工生成的
`keys.json`，代价是：那份快照里三条带 `\\n` 的长文案 key 存成了「反斜杠 + n」，
与运行时的真 key 差一个字符，四种语言全部静默回退英文 —— 而生成器、编译器、
单测一律绿灯。抽取器只留一份，这种「两份 key 各自漂移」的坑就不存在了。
（那份 `keys.json` 已经从仓库删掉 —— 留着它下一个人会当它还是输入。）

文案住在数据模型里、只经由 `L(zh:en:)` 消费的那些串（`DraftAudit` 的 reasonZH/evidenceZH
等）语法上抽不出来，由 `check-translations.py` 的 `DYNAMIC_KEYS` 手写登记补进 `known_keys`；
今天还查不到表的（构造点已把插值替换完）登记在 `DYNAMIC_PARKED`，**不进表**，
这里只把它们的警告与「源码里已经没有的 key」区分开 —— 两者的处置完全相反。

以 `_note` 开头的 key 是每份 part 顶上的**文档条目**（这一批加了什么、为什么），
不是译文，也永远进不了表 —— 它们在这里被整条豁免（`DOC_KEY_PREFIX`）。
豁免的理由有两条，都不是洁癖：① 信噪比 —— 2026-08-24 实测（HEAD a398a6b）
每跑一次生成器吐 116 行 stderr，其中 52 行是这些文档条目的假警告，正好把
「真有死译文」那些行淹掉；② 它们会**挡住构建** —— 说明文里写一个 `%@`
就撞上下面那条「%@ 个数必须与中文模板一致」，整份生成非零退出。

幂等：同样的输入永远生成同样的字节（key 排过序），可以随便重跑。
校验（不通过就非零退出，不写文件）：
  · 译文里的 %@ 个数必须与中文模板一致 —— 少一个就是运行时丢一个变量；
  · 英文侧不是字面量（`xxxCountEN(n)` 那类）的 key，四种语言都必须给 {one, other}；
    不需要复数的 key 给了复数结构也算错（渲染时选不出数）。
覆盖率不足**不算错**：查不到的 key 运行时回退英文（见 Localization.swift 的
`L`），所以译者还没交的半边不该挡住构建 —— 只在 stderr 上报缺口。
体检（「一条都没漏」）不归这里管，归 `scripts/check-translations.py`。
"""

from __future__ import annotations

import importlib.util
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TRANSLATIONS_DIR = ROOT / "translations"
OUT_SWIFT = ROOT / "finance" / "Localization+Translations.swift"

# 顺序即生成文件里 switch 的顺序，也是报告顺序。zh/en 不进表：
# 中文来自调用点的模板本身，英文来自调用点的第二个参数。
LANGUAGES = ["fr", "de", "es", "pt"]

PLACEHOLDER = "%@"

# 源 JSON 里以它开头的 key 是**文档条目**（`_note` / `_note20` / `_note25b` …，
# 每份 part 顶上那段「这一批加了什么、为什么」的说明），不是译文。
# 它们没有调用点，`known_keys` 里永远不会有 —— 见 `validate()` 里那段豁免。
DOC_KEY_PREFIX = "_note"


def load_extractor():
    """借 `check-translations.py` 的抽取器（文件名带连字符，import 不到，只能按路径加载）。"""
    path = Path(__file__).resolve().parent / "check-translations.py"
    spec = importlib.util.spec_from_file_location("check_translations", path)
    module = importlib.util.module_from_spec(spec)
    # 不留 __pycache__：这是仓库目录，不是包目录。
    saved, sys.dont_write_bytecode = sys.dont_write_bytecode, True
    try:
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = saved
    return module


def swift_string_literal(s: str) -> str:
    """Swift 双引号字符串字面量。反斜杠必须先转，否则会把后面转出来的又转一遍。"""
    out = s.replace("\\", "\\\\").replace('"', '\\"')
    out = out.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
    # \0 与其它控制字符走 \u{…}；正常文案里不该有，出现了也不能让生成的文件编不过。
    return "".join(c if (ord(c) >= 0x20 and ord(c) != 0x7F) else f"\\u{{{ord(c):X}}}" for c in out)


def load_language(lang: str, problems: list[str]) -> dict[str, object]:
    merged: dict[str, object] = {}
    parts = sorted(TRANSLATIONS_DIR.glob(f"{lang}.part*.json"))
    if not parts:
        problems.append(f"[{lang}] translations/{lang}.part*.json 一份都没有")
        return merged
    for path in parts:
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as e:
            problems.append(f"[{lang}] {path.name} 不是合法 JSON：{e}")
            continue
        if not isinstance(data, dict):
            problems.append(f"[{lang}] {path.name} 顶层不是对象")
            continue
        for key, value in data.items():
            if key in merged and merged[key] != value:
                problems.append(f"[{lang}] key 在多个 part 里给了不同译文：{key!r}")
            merged[key] = value
    return merged


def validate(lang: str, table: dict[str, object], plural_keys: set[str],
             known_keys: set[str], parked_keys: set[str],
             problems: list[str], warnings: list[str]) -> None:
    for key, value in sorted(table.items()):
        if key.startswith(DOC_KEY_PREFIX):
            # `_note*` 是**故意**写在 JSON 里的文档条目（每份 part 的分批说明），不是译文：
            # 没有调用点、永远不会进表、也永远不可能变成真信号。让它们走下面那条
            # 「表里有源码里已经没有的 key」，等于每跑一次生成器就吐一片假警告，
            # 而假警告的代价是**盖住真警告**（同 `check-translations.py` 的 DYNAMIC_PARKED
            # 那段碑文：「成片的假警告正好盖住真警告」）。
            # ⚠️ 实测口径（2026-08-24，HEAD a398a6b，⛔ 别抄这两个数当常量 ——
            #    文档条目每加一份 part 就多一条，死译文清一条少一条）：那时每语言
            #    29 条「源码不认识的 key」= 13 条 `_note*` + 16 条真死内容键，
            #    四语合计 116 行 stderr，真信号只占 55%。豁免文档条目之后，
            #    剩下的每一行都是真的该删的死译文；清干净就是 0 行，
            #    此后任何一具新尸体一出现就是孤零零一行，真的会自己叫。
            # ⚠️ **整条 continue**（与 DYNAMIC_PARKED 那支相反）：文档条目不上屏，
            #    对它做 %@ 个数/裸 % 校验只会因为说明文里写了个百分号就挡住构建 ——
            #    这不是假设：`_note30_settings_io` 的说明文里就写着一个 `%@`，
            #    豁免之前它让整份生成**非零退出、一个字节都写不出来**。
            continue
        if key in parked_keys:
            # 登记在 `check-translations.py` 的 DYNAMIC_PARKED 里：源码里**在**，只是今天
            # 查不到表（构造点已经把插值替换完了）。译文先攒着，等那边的产品改动落地。
            # 单独说一句，别混进下面那条假警告里 —— 那句话会把「文案改过」的真信号淹掉。
            # ⚠️ **不 continue**：%@ 个数那几条照样校验，不然攒着的译文会带着错烂到解冻那天。
            warnings.append(f"[{lang}] 这条译文今天还查不到（DYNAMIC_PARKED，不进表）：{key!r}")
        elif key not in known_keys:
            # 不是错：调用点删了但译文还留着，只是白占体积。
            warnings.append(f"[{lang}] 表里有源码里已经没有的 key：{key!r}")
        want = key.count(PLACEHOLDER)
        forms = value if isinstance(value, dict) else {"other": value}
        if isinstance(value, dict):
            missing = {"one", "other"} - set(forms)
            if missing:
                problems.append(f"[{lang}] 复数结构缺 {sorted(missing)}：{key!r}")
            if key not in plural_keys:
                problems.append(f"[{lang}] 这个 key 不需要复数，却给了 one/other：{key!r}")
        elif key in plural_keys:
            problems.append(f"[{lang}] 这个 key 需要 one/other，却只给了一串：{key!r}")
        for form, text in forms.items():
            if not isinstance(text, str):
                problems.append(f"[{lang}] 译文不是字符串（{form}）：{key!r}")
                continue
            got = text.count(PLACEHOLDER)
            if got != want:
                problems.append(
                    f"[{lang}] %@ 个数对不上（中文 {want} 个，译文 {got} 个，{form}）：{key!r}"
                )
            if re.search(r"%(?!@)", text):
                problems.append(f"[{lang}] 译文里有裸 % （渲染只认 %@）：{key!r}")


def emit(tables: dict[str, dict[str, object]], coverage: dict[str, tuple[int, int]]) -> str:
    lines: list[str] = []
    w = lines.append
    w("//")
    w("//  Localization+Translations.swift")
    w("//  finance")
    w("//")
    w("//  ⚠️⚠️ 本文件由 scripts/gen-translations.py 从 translations/*.json 生成，**不要手改**。")
    w("//  手改的内容会在下一次 `python3 scripts/gen-translations.py` 时被整个覆盖掉。")
    w("//  要改译文：改 translations/<lang>.part*.json，然后重跑脚本。")
    w("//")
    w("//  查表口径见 Localization.swift 的 `L()`：key 是**中文模板**（插值位写成 %@），")
    w("//  查不到一律回退英文 —— 绝不回退中文。所以这张表可以缺项，缺项不是 bug。")
    w("//")
    w("//  当前覆盖（相对源码里抽出的 %d 个 key）：" % coverage["_total"][1])
    for lang in LANGUAGES:
        have, total = coverage[lang]
        w(f"//    · {lang}: {have}/{total}")
    w("//")
    w("")
    w("import Foundation")
    w("")
    w("/// 四种译文语言的查找表。zh/en 不在这里：中文是 key 本身，英文是 `L()` 的第二个参数。")
    w("///")
    w("/// 为什么是「一句一行赋值」而不是一个大字典字面量：424 条 × 4 种语言的字典字面量")
    w("/// 会把 Swift 的类型检查器拖到分钟级（每个元素都要参与同一次类型统一）。逐句赋值")
    w("/// 每行独立推断，编译时间是线性的；`static let` 又是惰性的，只有真被读到的那种语言")
    w("/// 才会建表（中文/英文用户一条都不建）。")
    w("enum LocalizationTable {")
    w("")
    w("    /// 语言码 → 表。zh / en / 任何没收录的语言都返回 nil（调用方回退英文）。")
    w("    static func table(for lang: String) -> [String: LocalizedValue]? {")
    w("        switch lang {")
    for lang in LANGUAGES:
        w(f'        case "{lang}": return {lang}')
    w("        default: return nil")
    w("        }")
    w("    }")
    for lang in LANGUAGES:
        table = tables[lang]
        w("")
        w(f"    static let {lang}: [String: LocalizedValue] = {{")
        w(f"        var t = [String: LocalizedValue](minimumCapacity: {max(len(table), 1)})")
        for key in sorted(table):
            value = table[key]
            k = swift_string_literal(key)
            if isinstance(value, dict):
                one = swift_string_literal(value["one"])
                other = swift_string_literal(value["other"])
                w(f'        t["{k}"] = .plural(one: "{one}", other: "{other}")')
            else:
                w(f'        t["{k}"] = .text("{swift_string_literal(value)}")')
        w("        return t")
        w("    }()")
    w("}")
    w("")
    return "\n".join(lines)


def main() -> int:
    problems: list[str] = []
    # extract_sources 现在还吐回第三样：每个调用点中英两侧的插值表达式（check-translations.py
    # 的第 6 条断言用它比对）。生成器不关心那一样，但必须照着解包，否则 ValueError。
    extractor = load_extractor()
    sites, _dynamic, _arg_sites = extractor.extract_sources(problems)
    parked_keys = set(extractor.DYNAMIC_PARKED)
    if problems:
        for line in problems:
            print("ERROR: " + line, file=sys.stderr)
        print("源码抽取阶段就出错了，没有生成任何东西", file=sys.stderr)
        return 2
    known_keys = set(sites)
    plural_keys = {k for k, v in sites.items() if v["plural"]}

    warnings: list[str] = []
    tables: dict[str, dict[str, object]] = {}
    coverage: dict[str, tuple[int, int]] = {"_total": (len(known_keys), len(known_keys))}

    for lang in LANGUAGES:
        table = load_language(lang, problems)
        validate(lang, table, plural_keys, known_keys, parked_keys, problems, warnings)
        # 只留源码里还在的 key（`known_keys` 来自抽取器）：调用点删掉的文案不必进二进制。
        table = {k: v for k, v in table.items() if k in known_keys}
        tables[lang] = table
        coverage[lang] = (len(table), len(known_keys))
        missing = known_keys - set(table)
        if missing:
            warnings.append(f"[{lang}] 还缺 {len(missing)} 个 key（运行时回退英文）")

    for line in warnings:
        print("warn: " + line, file=sys.stderr)
    if problems:
        for line in problems:
            print("ERROR: " + line, file=sys.stderr)
        print(f"{len(problems)} 处错误，没有写出 {OUT_SWIFT.name}", file=sys.stderr)
        return 1

    OUT_SWIFT.write_text(emit(tables, coverage), encoding="utf-8")
    print(f"已生成 {OUT_SWIFT.relative_to(ROOT)}")
    for lang in LANGUAGES:
        have, total = coverage[lang]
        print(f"  {lang}: {have}/{total}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
