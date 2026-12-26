#!/usr/bin/env python3
"""生成帮助数据 finance/V7/Assistant/Resources/AssistantHelp.json（E1，契约 §2.13）。

用法（在仓库根目录；全程不联网）：
  python3 -I scripts/v7/ai/build-help.py             # 生成产物（AssistantHelp.json 与 AssistantHelpCN.json 两份）
  python3 -I scripts/v7/ai/build-help.py --check      # 只比对现有两份产物与本次生成是否逐字节一致（任一不一致 exit 1）
  python3 -I scripts/v7/ai/build-help.py --eval       # 命中率自测（固定种子；见 docs/v7/ai/E1-NOTES.md）
  python3 -I scripts/v7/ai/build-help.py --sample     # 重写 Swift 单测用的抽样文件 financeTests/V7/Assistant/E1/HelpEvalSample.json
  python3 -I scripts/v7/ai/build-help.py --replay <calls.jsonl>   # 重放对方实测的 help_search 调用，报各步命中率（W5；数据在 docs/v7/ai/win/data/）

输入（只读）：
  · scripts/v7/ai/help-src/*.txt      每节的正文（中英各写各的）、分组、检索键、对应的清单 id —— 这里是手写的、逐条对过 v7 源码的稿。
  · docs/v7/ai/spec/features-domain.json、features-index.jsonl   清单 id 的全集（refs 必须在里面）
  · docs/v7/ai/spec/user-questions.jsonl                         检索键的来源之一 + 自测题
  · finance/V7/Assistant/Present/AssistantPresenter.swift         AssistantPage 的取值（page 只能用这里的）
产物：{"version": 1, "sections": [...]}；节按 id 排序、键排序、缩进 1、结尾一个换行 —— 重跑逐字节不变。
另一份产物 finance/V7/Assistant/Resources/AssistantHelpCN.json（中国内地这一路：App Store 账户在内地时，掌柜联网走阿里云的通义千问、
不调手机上的 Apple 模型，帮助里有几段说法要换）：{"version": 1, "overlays": {节 id: {"paras": {段号（从 0 起，字符串）: {"zh", "en"}},
"keysZh": [...], "keysEn": [...]}}}。来源是 help-src 里的 `z@cn:` / `e@cn:`（这一段在内地的中英文）和 `kz@cn:` / `ke@cn:`（内地另加的检索键）；
段里的 `{{CN_FILING}}` 原样留在产物里，App 读入时换成备案那一句（见 AssistantHelpIndex.applying）。
⛔ 基础产物 AssistantHelp.json 的内容与这些新行首无关：build_sections / render 不看它们；--eval / --sample / --replay 也不看。

检索算法（本文件的 tokenize / HelpIndex 与 finance/V7/Assistant/Help/AssistantHelpIndex.swift 逐步对应，
单测里拿 Python 这边算出的第一名去对 Swift 的结果）：中文去掉虚词后按二元切、英文按词（简单去词尾）；
命中「检索键」权重最高、标题次之、正文最低；idf 加权；找不到回空。
第一名是「掌柜管不了的事」（keeper.off_topic）时只回这一节：闲聊 / 账本以外的问话不挂上碰巧撞词的节（FX-D，R2-M2）。
第四轮 W5（对方帮助整轮测试的 H1–H5）：help_search 这一层另有 tool_search / tool_result（与 Swift 的 AssistantHelpIndex.toolSearch /
toolResult 逐步对应）：不看 area；每串字按它自己的文字选中文 / 英文索引；用户原话也查一次、与模型的查询交替合并；每节给整节、合计 ≤ 3,000 字符。
"""
import hashlib
import json
import math
import random
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SRC_DIR = ROOT / "scripts/v7/ai/help-src"
SPEC_DIR = ROOT / "docs/v7/ai/spec"
OUT = ROOT / "finance/V7/Assistant/Resources/AssistantHelp.json"
OUT_CN = ROOT / "finance/V7/Assistant/Resources/AssistantHelpCN.json"
PRESENTER = ROOT / "finance/V7/Assistant/Present/AssistantPresenter.swift"
SAMPLE_OUT = ROOT / "financeTests/V7/Assistant/E1/HelpEvalSample.json"

# 每段 ≤ 600 字；第一段 ≤ 360 字（帮助页与 help_get 一次一段；第四轮 W5 起 help_search 给整节，合计上限另见 SEARCH_CHARS）。
MAX_PARA = 600
MAX_FIRST = 360
# 内地这一路的变体段里可以写一个记号：App 读入时换成「，备案名称「X」，备案号 Y」那一句（号码没填 = 空串）。算长度时按 60 个字算。
CN_MARK = "{{CN_FILING}}"
CN_MARK_CHARS = 60
SEED = 20261111
# 各节的 area（帮助页的分组退回用；第四轮 W5 起不再是 help_search 的参数）。⚠️ 与 Swift 的 AssistantHelpTools.areas 逐项相同。
AREAS = ["receipts", "query", "budget", "shops", "rules", "bills", "bank", "tax", "warranty", "currency",
         "export", "settings", "widgets", "shortcuts", "rewards", "keeper", "removed"]
# help_search：查询截到 80 字、一次最多 3 节、合计 ≤ 3,000 字符（与 Swift 的 AssistantHelpIndex.queryCharLimit / searchCharLimit 相同）。
QUERY_CHARS = 80
SEARCH_CHARS = 3000
# 不挂成检索键的规格问法（逐字）：1.1 起去掉了「打小票的声音」（所有者 2026-12-05「不好听，直接不要声音了」），
# 规格文件 docs/v7/ai/spec/user-questions.jsonl 是所有者的、不改，所以只在 build_sections 挂键那一处挡掉这两句；
# 其余口径（--eval / --replay 读问法、自测二分）不动。
RETIRED_QUESTION_KEYS = {
    "打小票的声音怎么关？",
    "How do I turn off the printer sound?",
}

# 段前的小标签（稿图 89 与 i18n-en-4.js）；instead 是「已移除」条目的替代办法（稿图没有，A3 照 label 原样印）。
# close：稿图 0a10f38d 的 89 把第二段的标签换成「收摊」（M3）；英文照英文稿渲染出来的字「Close up」（i18n-en-1.js 的通用词条，
# 不是别的几枚那种全大写 —— 英文稿上就是这样印的）。
LABELS = {
    "short": ("一句话", "IN SHORT"),
    "why": ("为什么这样", "WHY"),
    "close": ("收摊", "Close up"),
    "follows": ("哪些跟着走", "WHAT FOLLOWS IT"),
    "change": ("想改", "TO CHANGE IT"),
    "instead": ("现在怎么办", "INSTEAD"),
}

# 分组名（帮助页页顶的「HELP · 收摊和日期」）：键 → (中文, English)。英文按 i18n-en-4.js 的大写写法由 App 端处理，这里写正常大小写。
GROUPS = {
    "dayclose": ("收摊和日期", "Closing up and dates"),
    "numbers": ("数字怎么算", "How the numbers work"),
    "logging": ("记账", "Logging"),
    "editing": ("改账和撤销", "Editing and undo"),
    "stickers": ("贴纸", "Stickers"),
    "street": ("街区和账本", "Street and ledger"),
    "search": ("搜索", "Search"),
    "keeper": ("掌柜", "Keeper"),
    "power": ("电力和额度", "Power and limits"),
    "shops": ("店和规则", "Shops and rules"),
    "bills": ("固定账单", "Fixed bills"),
    "bank": ("钱庄", "Bank"),
    "tax": ("报税和保修", "Tax and warranty"),
    "currency": ("币种和金额", "Currency and money"),
    "export": ("导出和备份", "Export and backup"),
    "settings": ("设置", "Settings"),
    "widgets": ("小组件", "Widgets"),
    "shortcuts": ("快捷指令和提醒", "Shortcuts and reminders"),
    "rewards": ("章和告示", "Stamps and Board"),
    "removed": ("这一版没有的", "Not in this version"),
}


# ---------------------------------------------------------------------------
# 检索：分词 + 打分（与 Swift 的 AssistantHelpIndex 逐步对应）
# ---------------------------------------------------------------------------

# 中文虚词 / 问句套话：先整段换成空格再切（长的在前）。
ZH_STOP = sorted([
    "为什么", "怎么办", "怎么样", "怎么", "怎样", "如何", "能不能", "可不可以", "是不是", "有没有", "会不会", "可以",
    "是什么", "什么", "哪里", "哪儿", "在哪", "请问", "一下", "吗", "呢", "吧", "的", "了", "我", "你", "是", "在", "有",
    "会", "要", "能", "把", "被", "就", "都", "也", "和", "与", "或", "还", "这", "那", "个", "么", "啊", "呀", "嘛", "它",
    "他", "她", "不", "没", "别", "对", "给", "让", "想", "能否", "是否", "多少", "哪个", "哪些", "怎",
], key=lambda s: (-len(s), s))
# 同义说法归一（词元化前先换）：中文按子串换，英文按整词换。⚠️ 与 Swift 的 AssistantHelpIndex.zhSynonyms / enSynonyms 逐项相同。
ZH_SYN = [("分类", "店"), ("类别", "店"), ("定位", "位置"), ("流水", "小票"),
          ("billing day", "month start"), ("billing date", "month start"), ("billing period", "month"), ("billing cycle", "month")]
EN_SYN = {"category": "shop", "categories": "shops", "assistant": "keeper", "transaction": "receipt",
          "transactions": "receipts", "expense": "receipt", "expenses": "receipts", "entry": "receipt",
          "entries": "receipts", "quid": "pound"}
EN_STOP = set("""a an the is are was were be been to of in on at for from and or my me i you it this that these those what how why
when where which who do does did can could should would will with by as about if not no there their its your our we they them
his her he she vs per am so than then also any some into out up""".split())


def _is_cjk(ch):
    return 0x4E00 <= ord(ch) <= 0x9FFF


def _is_alnum(ch):
    o = ord(ch)
    return (48 <= o <= 57) or (97 <= o <= 122)


def stem(word):
    """简单去词尾（先去 ies / es / s，再去 ing / ed，最后去一个结尾的 e）；Swift 那边逐行照抄。"""
    w = word
    if len(w) > 3:
        if w.endswith("ies"):
            w = w[:-3] + "y"
        elif w.endswith(("sses", "xes", "zes", "ches", "shes")):
            w = w[:-2]
        elif w.endswith("s") and not w.endswith(("ss", "us", "is")):
            w = w[:-1]
    if len(w) > 5 and w.endswith("ing"):
        w = w[:-3]
    elif len(w) > 4 and w.endswith("ed"):
        w = w[:-2]
    if len(w) > 3 and w.endswith("e"):
        w = w[:-1]
    return w


def tokenize(text):
    """→ 词元列表（可重复）。中文二元 + 单字落单时的一元；英文按词（去停用词、去词尾）；数字按串。"""
    s = text.lower()
    for old, new in ZH_SYN:
        s = s.replace(old, new)
    for stop in ZH_STOP:
        if stop in s:
            s = s.replace(stop, " ")
    tokens = []
    run = []          # 当前连续的中文字
    word = []         # 当前连续的 ASCII 字母 / 数字

    def flush_run():
        if len(run) == 1:
            tokens.append(run[0])
        elif len(run) >= 2:
            for i in range(len(run) - 1):
                tokens.append(run[i] + run[i + 1])
        run.clear()

    def flush_word():
        if word:
            w = "".join(word)
            word.clear()
            w = EN_SYN.get(w, w)
            if w in EN_STOP:
                return
            if w.isdigit():
                tokens.append(w)
            elif len(w) > 1:
                tokens.append(stem(w))

    for ch in s:
        if _is_cjk(ch):
            flush_word()
            run.append(ch)
        elif _is_alnum(ch):
            flush_run()
            word.append(ch)
        else:
            flush_run()
            flush_word()
    flush_run()
    flush_word()
    return tokens


W_KEYS, W_TITLE, W_BODY = 4.0, 2.5, 1.0
MIN_SCORE_FACTOR = 1.65     # 总分下限 = 系数 × ln(1 + 节数)：130 节时约 8.0；节数少（单测里手搓的小数据）时下限跟着降，不然什么都搜不到
# 「掌柜管不了的事」那一节：它排第一 = 这句话是闲聊 / 账本以外的事，别的节再像也是碰巧撞了词（「今天天气」撞「今天」那一块），只回这一节（FX-D，R2-M2）。
OFF_TOPIC_ID = "keeper.off_topic"


def _sat(x):
    return 2.0 * x / (x + 1.0)


class HelpIndex:
    """某一种语言的索引（lang = "zh" / "en"）。sections 是产物里的节（dict）。"""

    def __init__(self, sections, lang):
        self.lang = lang
        self.docs = []          # [(id, area, Counter keys, Counter title, Counter body)]
        df = Counter()
        for sec in sections:
            keys = Counter(t for k in sec["keys" + ("Zh" if lang == "zh" else "En")] for t in tokenize(k))
            title = Counter(tokenize(sec["title"][lang]))
            body = Counter(t for p in sec["paras"] for t in tokenize(p["body"][lang]))
            self.docs.append((sec["id"], sec["area"], keys, title, body))
            for t in set(keys) | set(title) | set(body):
                df[t] += 1
        n = len(self.docs)
        self.idf = {t: math.log(1.0 + (n - c + 0.5) / (c + 0.5)) for t, c in df.items()}
        self.min_score = MIN_SCORE_FACTOR * math.log(1.0 + n)

    def search(self, query, limit=1, area=None):
        qs = []
        for t in tokenize(query):
            if t not in qs:
                qs.append(t)
        if not qs:
            return []
        scored = []
        for sid, sarea, keys, title, body in self.docs:
            if area and sarea != area:
                continue
            total, hit = 0.0, 0
            strong = False
            for t in qs:
                idf = self.idf.get(t)
                if idf is None:
                    continue
                fk, ft, fb = keys.get(t, 0), title.get(t, 0), body.get(t, 0)
                if fk == 0 and ft == 0 and fb == 0:
                    continue
                hit += 1
                if fk or ft:
                    strong = True
                total += idf * (W_KEYS * _sat(fk) + W_TITLE * _sat(ft) + W_BODY * _sat(fb))
            if hit == 0 or not strong and hit < 2:
                continue
            total *= 0.4 + 0.6 * hit / len(qs)
            if total >= self.min_score:
                scored.append((-total, sid))
        scored.sort()
        if scored and scored[0][1] == OFF_TOPIC_ID:
            return [OFF_TOPIC_ID]
        return [sid for _, sid in scored[:max(1, min(3, limit))]]



# ---------------------------------------------------------------------------
# help_search 这一层（第四轮 W5；与 Swift 的 AssistantHelpIndex.toolSearch / toolResult 逐步对应）
# ---------------------------------------------------------------------------

def text_lang(text):
    """按文字选索引（H4 / 清单 A7）：有中文字就用中文索引，不然英文索引；手机的语言不参与。"""
    return "zh" if any(_is_cjk(c) for c in text) else "en"


def tool_search(indexes, query, said, limit=3):
    """help_search 的检索（H2–H5）：不看 area；模型给的查询与用户这句原话各按自己的文字选索引查一次，交替合并
    （模型的在前，重复的只留一次），取前 limit 节。合并后第一名是「掌柜管不了的事」⇒ 只回它；不是第一名 ⇒ 拿掉
    （那是另一路碰巧撞上的，模型的查询已经找到了正经的节）。indexes = {"zh": HelpIndex, "en": HelpIndex}。"""
    limit = max(1, min(3, limit))
    q = query.strip()[:QUERY_CHARS]
    s = said.strip()[:QUERY_CHARS]
    model = indexes[text_lang(q)].search(q, limit=limit) if q else []
    own = indexes[text_lang(s)].search(s, limit=limit) if s and s != q else []
    merged = []
    for i in range(max(len(model), len(own))):
        for lst in (model, own):
            if i < len(lst) and lst[i] not in merged:
                merged.append(lst[i])
    if merged and merged[0] == OFF_TOPIC_ID:
        return [OFF_TOPIC_ID]
    return [x for x in merged if x != OFF_TOPIC_ID][:limit]


def _hit_dict(sec, lang, paras=None):
    """一条命中：整节（各段用换行连起来）；paras 只放前几段时带 next_part。键与 Swift 的 AssistantHelpHit.json 相同。"""
    texts = [p["body"][lang][:MAX_PARA] for p in sec["paras"]]
    k = len(texts) if paras is None else paras
    d = {"id": sec["id"], "title": sec["title"][lang], "text": "\n".join(texts[:k])}
    if sec.get("page"):
        d["page"] = sec["page"]
    if sec.get("removed"):
        d["removed"] = True
    if k < len(texts):
        d["next_part"] = k + 1
    return d


def _chars(hits):
    return len(json.dumps({"hits": hits}, ensure_ascii=False, sort_keys=True, separators=(",", ":")))


def tool_result(sections_by_id, ids, lang, limit_chars=SEARCH_CHARS):
    """按排名往里放整节，合计 ≤ limit_chars：第一节一定放（整节放不下就从后往前去段，至少留第一段）；
    后面的放不下整节就只放前几段（带 next_part），连第一段都放不下就停。→ {"hits": [...]}"""
    hits = []
    for sid in ids:
        sec = sections_by_id[sid]
        placed = None
        for k in range(len(sec["paras"]), 0, -1):
            cand = hits + [_hit_dict(sec, lang, None if k == len(sec["paras"]) else k)]
            if _chars(cand) <= limit_chars or (not hits and k == 1):
                placed = cand
                break
        if placed is None:
            break
        hits = placed
    return {"hits": hits}


def replay(path):
    """重放对方实测的 help_search 调用（docs/v7/ai/win/data/win-help-search-calls-20261113.jsonl），报各步「返回的节里有没有应该命中的那一节」。"""
    secs = json.loads(OUT.read_text(encoding="utf-8"))["sections"]
    by_id = {s["id"]: s for s in secs}
    idx = {"zh": HelpIndex(secs, "zh"), "en": HelpIndex(secs, "en")}
    rows = [json.loads(l) for l in Path(path).read_text(encoding="utf-8").splitlines() if l.strip()]
    rows = [r for r in rows if r.get("expected_sections")]

    def union(lists):
        out = []
        for lst in lists:
            for x in lst:
                if x not in out:
                    out.append(x)
        return out

    def before(r, c, area=True, limit=None):
        return idx[r["lang"]].search(c["query"].strip()[:QUERY_CHARS], limit=limit or c.get("limit") or 1,
                                     area=c.get("area") if area else None)

    def final(r, c, limit=None):
        ids = tool_search(idx, c["query"], r["q"], limit or c.get("limit") or 3)
        return [h["id"] for h in tool_result(by_id, ids, text_lang(r["q"]))["hits"]]

    steps = [
        ("改前（手机语言的索引 · 带 area · limit 照给，没给 = 1）", lambda r, c: before(r, c)),
        ("不看 area", lambda r, c: before(r, c, area=False)),
        ("不看 area · 固定 3 节", lambda r, c: before(r, c, area=False, limit=3)),
        ("+ 按查询的文字选索引", lambda r, c: idx[text_lang(c["query"])].search(c["query"].strip()[:QUERY_CHARS], limit=3)),
        ("+ 用户原话也查一次 · 交替取 3 节", lambda r, c: tool_search(idx, c["query"], r["q"], 3)),
        ("+ 整节 · 3,000 字符封顶 · limit 照模型当时给的（没给 = 3）", lambda r, c: final(r, c)),
        ("+ 整节 · 3,000 字符封顶 · limit 都给 3", lambda r, c: final(r, c, 3)),
    ]
    groups = [("全部", None), ("已收进检索键", "in_index_keys"), ("没见过的问法", "unseen")]
    for name, fn in steps:
        cells = []
        for gname, ph in groups:
            sub = [r for r in rows if ph is None or r["phrasing"] == ph]
            hit = sum(1 for r in sub if any(e in union([fn(r, c) for c in r["help_search_calls"]]) for e in r["expected_sections"]))
            cells.append("%s %d/%d = %.1f%%" % (gname, hit, len(sub), 100.0 * hit / max(1, len(sub))))
        print("%s：%s" % (name, " · ".join(cells)))

# ---------------------------------------------------------------------------
# 读输入、校验
# ---------------------------------------------------------------------------

def load_spec_ids():
    ids = set()
    data = json.loads((SPEC_DIR / "features-domain.json").read_text(encoding="utf-8"))
    for c in data["capabilities"]:
        ids.add(c["id"])
    for c in data["computed_numbers"]:
        ids.add(c["id"])
    for line in (SPEC_DIR / "features-index.jsonl").read_text(encoding="utf-8").splitlines():
        if line.strip():
            ids.add(json.loads(line)["id"])
    return ids


def load_areas():
    return list(AREAS)


def load_pages():
    text = PRESENTER.read_text(encoding="utf-8")
    m = re.search(r"enum AssistantPage: String[^{]*\{(.*?)\n\}", text, re.S)
    pages = set()
    for line in m.group(1).splitlines():
        line = line.split("//")[0].strip()
        if line.startswith(("var ", "func ")):
            break      # 枚举的 case 都在属性 / 方法之前
        if not line.startswith("case "):
            continue
        for part in line[5:].split(","):
            part = part.strip()
            if not part:
                continue
            mm = re.match(r'(\w+)\s*(?:=\s*"([^"]+)")?$', part)
            pages.add(mm.group(2) or mm.group(1))
    return pages


def load_questions():
    out = []
    for line in (SPEC_DIR / "user-questions.jsonl").read_text(encoding="utf-8").splitlines():
        if line.strip():
            out.append(json.loads(line))
    return out


def split_of(q):
    """训练 / 自测二分：按问法文本的 sha1 首字节对 4 取余（0、1、2 = 训练，约四分之三；3 = 自测，约四分之一），固定、与顺序无关。
    训练的问法进检索键，写稿和调参时可以看；自测的问法写稿时不看、不打印，只报数（调参半边 = 余数 2，写稿中途拿来调过，现在并进训练）。"""
    r = hashlib.sha1(q.encode("utf-8")).digest()[0] % 4
    return "train" if r < 3 else "test"


def seen_questions():
    """二分改成三分之前，有 80 条（落在当时的自测半边里的）问法已经被打印出来看过：它们不算自测题。"""
    path = SRC_DIR / "eval-seen.list"
    return set(path.read_text(encoding="utf-8").splitlines()) if path.exists() else set()


def parse_sources():
    """help-src/*.txt → 节列表（还没填检索键）。格式见 help-src/README.txt。"""
    sections = []
    cur = None
    para = None
    for path in sorted(SRC_DIR.glob("*.txt")):
        for no, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            line = raw.rstrip()
            where = "%s:%d" % (path.name, no)
            if not line or line.startswith("#"):
                continue
            if line.startswith("@ "):
                parts = [p.strip() for p in line[2:].split("|")]
                if len(parts) < 3:
                    raise SystemExit(where + "：@ 行要 id | area | group [| page] [| removed]")
                cur = {"id": parts[0], "area": parts[1], "group": parts[2], "page": None, "removed": False,
                       "refs": [], "related": [], "title": None, "kz": [], "ke": [], "paras": [], "where": where,
                       "kz_cn": [], "ke_cn": []}       # kz_cn / ke_cn：内地这一路另加的检索键（只进 AssistantHelpCN.json）
                for extra in parts[3:]:
                    if extra and extra != "-":
                        cur["page"] = extra
                cur["removed"] = parts[1] == "removed"      # area 是 removed 的节就是「v7 砍掉的」那一类
                sections.append(cur)
                para = None
                continue
            if cur is None:
                raise SystemExit(where + "：还没有 @ 行")
            tag, _, rest = line.partition(":")
            tag, rest = tag.strip(), rest.strip()
            if tag == "refs":
                cur["refs"] += [x.strip() for x in rest.split(",") if x.strip()]
            elif tag == "related":
                cur["related"] += [x.strip() for x in rest.split(",") if x.strip()]
            elif tag == "t":
                zh, _, en = rest.partition("||")
                cur["title"] = {"zh": zh.strip(), "en": en.strip()}
            elif tag == "kz":
                cur["kz"] += [x.strip() for x in rest.split(";") if x.strip()]
            elif tag == "ke":
                cur["ke"] += [x.strip() for x in rest.split(";") if x.strip()]
            elif tag == "p":
                if rest not in LABELS:
                    raise SystemExit(where + "：段标签只能是 " + "/".join(LABELS))
                # zh_cn / en_cn：这一段在内地这一路的中英文；cn_where：它们各自的「文件:行号」（校验报错用）。基础产物不看这三项。
                para = {"label": rest, "zh": None, "en": None, "zh_cn": None, "en_cn": None, "cn_where": {}}
                cur["paras"].append(para)
            elif tag == "z":
                para["zh"] = rest
            elif tag == "e":
                para["en"] = rest
            elif tag in ("z@cn", "e@cn"):
                if para is None or para["zh"] is None or para["en"] is None:
                    raise SystemExit(where + "：" + tag + " 只能紧跟在同一段的 z: / e: 之后（下一个 p: 或 @ 之前）")
                key = "zh_cn" if tag == "z@cn" else "en_cn"
                if para[key] is not None:
                    raise SystemExit(where + "：这一段已经有一行 " + tag)
                para[key] = rest
                para["cn_where"][key] = where
            elif tag == "kz@cn":
                cur["kz_cn"] += [x.strip() for x in rest.split(";") if x.strip()]
            elif tag == "ke@cn":
                cur["ke_cn"] += [x.strip() for x in rest.split(";") if x.strip()]
            else:
                raise SystemExit(where + "：认不得的行首 " + tag)
    return sections


def cn_len(text):
    """内地变体段的长度：{{CN_FILING}} 按 60 个字算（App 读入时它换成「，备案名称「…」，备案号 …」）。"""
    return len(text.replace(CN_MARK, "字" * CN_MARK_CHARS))


def validate_cn_para(s, i, p):
    """一段的内地变体（z@cn / e@cn）：中英都得有；长度按基础那条规矩（第一段 ≤ 360、其余 ≤ 600，记号按 60 字算）；
    {{ / }} 只许以 {{CN_FILING}} 的样子出现。→ 错误列表（带「文件:行号」）。"""
    if p["zh_cn"] is None and p["en_cn"] is None:
        return []
    errors = []
    any_where = next(iter(p["cn_where"].values()))
    for lang, tag, key in (("zh", "z@cn", "zh_cn"), ("en", "e@cn", "en_cn")):
        text = p[key]
        w = p["cn_where"].get(key, any_where)
        if not text:
            errors.append("%s：第 %d 段的内地变体缺 %s（变体段中英都得有）" % (w, i + 1, tag))
            continue
        limit = MAX_FIRST if i == 0 else MAX_PARA
        n = cn_len(text)
        if n > limit:
            errors.append("%s：第 %d 段 %s %d 字（%s 按 %d 字算），超过 %d" % (w, i + 1, tag, n, CN_MARK, CN_MARK_CHARS, limit))
        rest = text.replace(CN_MARK, "")
        if "{{" in rest or "}}" in rest:
            errors.append("%s：第 %d 段 %s 里的 {{ 或 }} 只许以 %s 的样子出现" % (w, i + 1, tag, CN_MARK))
    return errors


def validate(raw, spec_ids, areas, pages):
    errors = []
    ids = set()
    for s in raw:
        w = s["where"]
        if s["id"] in ids:
            errors.append(w + "：id 重复 " + s["id"])
        ids.add(s["id"])
        if s["area"] not in areas:
            errors.append("%s：area %s 不在 help_search.area 的取值里" % (w, s["area"]))
        if s["group"] not in GROUPS:
            errors.append("%s：分组 %s 没定义" % (w, s["group"]))
        if s["page"] and s["page"] not in pages:
            errors.append("%s：page %s 不是 AssistantPage 的取值" % (w, s["page"]))
        if not s["title"] or not s["title"]["zh"] or not s["title"]["en"]:
            errors.append(w + "：缺标题（t: 中文 || English）")
        if not s["paras"]:
            errors.append(w + "：一段都没有")
        for i, p in enumerate(s["paras"]):
            for lang in ("zh", "en"):
                text = p[lang]
                if not text:
                    errors.append("%s：第 %d 段缺 %s" % (w, i + 1, lang))
                    continue
                limit = MAX_FIRST if i == 0 else MAX_PARA
                if len(text) > limit:
                    errors.append("%s：第 %d 段 %s %d 字，超过 %d" % (w, i + 1, lang, len(text), limit))
                if "{{" in text or "}}" in text:     # 基础这一路不许有任何 {{…}}（记号只在内地变体段里）
                    errors.append("%s：第 %d 段 %s 里有 {{ 或 }}（只有内地变体段 z@cn / e@cn 里能写 %s）" % (w, i + 1, lang, CN_MARK))
            errors += validate_cn_para(s, i, p)
        if s["paras"] and s["paras"][0]["label"] != "short":
            errors.append(w + "：第一段必须是 short（一句话）")
        for r in s["refs"]:
            if r not in spec_ids:
                errors.append("%s：refs %s 不在清单里" % (w, r))
        if len(s["related"]) > 4:
            errors.append(w + "：related 最多 4 个")
        for what, texts in (("标题", list(s["title"].values()) if s["title"] else []), ("检索键 kz/ke", s["kz"] + s["ke"]),
                            ("检索键 kz@cn/ke@cn", s["kz_cn"] + s["ke_cn"])):
            if any("{{" in t or "}}" in t for t in texts):
                errors.append("%s：%s 里不许有 {{ 或 }}" % (w, what))
    for s in raw:
        for r in s["related"]:
            if r not in ids:
                errors.append("%s：related %s 不存在" % (s["where"], r))
    if errors:
        raise SystemExit("\n".join(errors))


def build_sections(raw, with_question_keys=True):
    """→ 产物里的节（dict 列表，已排序）。检索键 = 手写的 + 训练半边问法（同一功能 id 挂到对应节）。"""
    by_ref = defaultdict(list)
    for s in raw:
        for r in s["refs"]:
            by_ref[r].append(s["id"])
    qkeys = defaultdict(lambda: {"zh": [], "en": []})
    if with_question_keys:
        for q in load_questions():
            if split_of(q["q"]) != "train":
                continue
            if q["q"] in RETIRED_QUESTION_KEYS:
                continue
            lang = "zh" if any(_is_cjk(c) for c in q["q"]) else "en"
            for sid in by_ref.get(q["id"], []):
                if q["q"] not in qkeys[sid][lang]:
                    qkeys[sid][lang].append(q["q"])
    out = []
    for s in sorted(raw, key=lambda x: x["id"]):
        paras = []
        for p in s["paras"]:
            item = {"body": {"en": p["en"], "zh": p["zh"]},
                    "label": {"en": LABELS[p["label"]][1], "zh": LABELS[p["label"]][0]}}
            paras.append(item)
        sec = {
            "id": s["id"],
            "area": s["area"],
            "group": {"en": GROUPS[s["group"]][1], "zh": GROUPS[s["group"]][0]},
            "title": s["title"],
            "paras": paras,
            "removed": s["removed"],
            "related": s["related"],
            "keysZh": s["kz"] + qkeys[s["id"]]["zh"],
            "keysEn": s["ke"] + qkeys[s["id"]]["en"],
        }
        if s["page"]:
            sec["page"] = s["page"]
        out.append(sec)
    return out


def render(sections):
    return json.dumps({"version": 1, "sections": sections}, ensure_ascii=False, sort_keys=True, indent=1) + "\n"


def build_overlay(raw):
    """→ 内地这一路的覆盖：{节 id: {"paras": {段号（从 0 起，字符串）: {"zh", "en"}}, "keysZh": [...], "keysEn": [...]}}（用不到的格不写）。
    段号 = 这一节里 p: 的先后（第一个 p: = "0"）。{{CN_FILING}} 原样留着，App 读入时才换。只读 zh_cn / en_cn / kz_cn / ke_cn，不碰基础产物。"""
    overlays = {}
    for s in raw:
        entry = {}
        paras = {}
        for i, p in enumerate(s["paras"]):
            if p["zh_cn"] is not None and p["en_cn"] is not None:
                paras[str(i)] = {"zh": p["zh_cn"], "en": p["en_cn"]}
        if paras:
            entry["paras"] = paras
        if s["kz_cn"]:
            entry["keysZh"] = list(s["kz_cn"])
        if s["ke_cn"]:
            entry["keysEn"] = list(s["ke_cn"])
        if entry:
            overlays[s["id"]] = entry
    return overlays


def render_overlay(overlays):
    return json.dumps({"version": 1, "overlays": overlays}, ensure_ascii=False, sort_keys=True, indent=1) + "\n"


# ---------------------------------------------------------------------------
# 自测
# ---------------------------------------------------------------------------

def id_status():
    """功能 id → 状态：live / kept-unused / unclear（清单自己标的）；口径 id = num；屏幕条目 = screen。"""
    status = {}
    data = json.loads((SPEC_DIR / "features-domain.json").read_text(encoding="utf-8"))
    for c in data["capabilities"]:
        status[c["id"]] = c["status"]
    for c in data["computed_numbers"]:
        status[c["id"]] = "num"
    for line in (SPEC_DIR / "features-index.jsonl").read_text(encoding="utf-8").splitlines():
        if line.strip():
            j = json.loads(line)
            if j["source"] == "screens":
                status.setdefault(j["id"], "screen")
    return status


def norm_area(a):
    return a.strip().lower().replace(" ", "_")


def evaluate(raw, verbose=True):
    """在「自测半边」的问法上量命中率。期望 = 挂着该功能 id 的那几节（任一即算命中）。"""
    questions = load_questions()
    by_ref = defaultdict(set)
    for s in raw:
        for r in s["refs"]:
            by_ref[r].add(s["id"])
    result = {}
    for variant, flag in (("手写键 + 训练半边问法", True), ("只有手写键", False)):
        secs = build_sections(raw, with_question_keys=flag)
        idx = {"zh": HelpIndex(secs, "zh"), "en": HelpIndex(secs, "en")}
        rows = []
        seen = seen_questions()
        for q in questions:
            part = split_of(q["q"])
            if part == "test" and q["q"] in seen:
                continue
            expected = by_ref.get(q["id"])
            lang = "zh" if any(_is_cjk(c) for c in q["q"]) else "en"
            got = idx[lang].search(q["q"], limit=3)
            rows.append({"q": q["q"], "part": part, "id": q["id"], "area": norm_area(q["area"]), "lang": lang,
                         "expected": sorted(expected) if expected else None, "got": got})
        result[variant] = rows
    return result


def summarize(rows, title):
    covered = [r for r in rows if r["expected"]]
    top1 = sum(1 for r in covered if r["got"] and r["got"][0] in r["expected"])
    top3 = sum(1 for r in covered if any(g in r["expected"] for g in r["got"]))
    empty = sum(1 for r in covered if not r["got"])
    print("%s：共 %d 条，其中功能 id 有对应节的 %d 条（%d 条没有对应节）；第一名命中 %d（%.1f%%），前三命中 %d（%.1f%%），返回空 %d"
          % (title, len(rows), len(covered), len(rows) - len(covered), top1, 100.0 * top1 / max(1, len(covered)),
             top3, 100.0 * top3 / max(1, len(covered)), empty))


def stratified_sample(rows, per_area=6):
    """按问法自带的领域（area）分层、每层最多 per_area 条，固定种子。只取有对应节的。"""
    rng = random.Random(SEED)
    strata = defaultdict(list)
    for r in rows:
        if r["expected"]:
            strata[r["area"]].append(r)
    picked = []
    for area in sorted(strata):
        items = sorted(strata[area], key=lambda r: (r["id"], r["q"]))
        rng.shuffle(items)
        picked += items[:per_area]
    return picked


def main():
    args = sys.argv[1:]
    if "--replay" in args:
        replay(args[args.index("--replay") + 1])
        return 0
    raw = parse_sources()
    validate(raw, load_spec_ids(), load_areas(), load_pages())
    if "--eval" in args or "--sample" in args:
        result = evaluate(raw)
        main_rows = [r for r in result["手写键 + 训练半边问法"] if r["part"] == "test"]
        if "--eval" in args:
            for name, rows in result.items():
                for part, label in (("test", "自测"),):
                    part_rows = [r for r in rows if r["part"] == part]
                    summarize(part_rows, "%s · %s" % (name, label))
                test_rows = [r for r in rows if r["part"] == "test"]
                summarize(stratified_sample(test_rows), "%s · 自测半边分层抽样（每个领域最多 6 条，种子 %d）" % (name, SEED))
                status = id_status()
                for label, kinds in (("用户界面里真有的（清单标 live 的功能 + 屏幕条目）", ("live", "screen")),
                                     ("口径条目（num.*）", ("num",)),
                                     ("1.0 遗留 / 清单自己都标不清的（kept-unused / unclear）", ("kept-unused", "unclear"))):
                    sub = [r for r in test_rows if status.get(r["id"]) in kinds]
                    summarize(sub, "%s · 自测 · %s" % (name, label))
            if "-v" in args:
                for r in result["手写键 + 训练半边问法"]:
                    if r["part"] == "train" and r["expected"] and not (r["got"] and r["got"][0] in r["expected"]):
                        print("MISS", r["lang"], r["q"], "| 期望", r["expected"][:2], "| 得到", r["got"][:2])
            if "-u" in args:
                covered = set(i for r in result["手写键 + 训练半边问法"] if r["expected"] for i in [r["id"]])
                for r in sorted(result["手写键 + 训练半边问法"], key=lambda r: r["id"]):
                    if not r["expected"] and r["part"] == "train":
                        print("UNCOVERED", r["id"], "|", r["q"])
        if "--sample" in args:
            sample = stratified_sample(main_rows)
            payload = [{"q": r["q"], "expected": r["expected"], "lang": r["lang"], "top": r["got"][0] if r["got"] else None}
                       for r in sample]
            SAMPLE_OUT.parent.mkdir(parents=True, exist_ok=True)
            SAMPLE_OUT.write_text(json.dumps({"seed": SEED, "items": payload}, ensure_ascii=False, sort_keys=True, indent=1) + "\n",
                                  encoding="utf-8")
            print("写了 %s（%d 条）" % (SAMPLE_OUT.relative_to(ROOT), len(payload)))
        return 0
    text = render(build_sections(raw))
    overlays = build_overlay(raw)
    text_cn = render_overlay(overlays)
    cn_paras = sum(len(o.get("paras", {})) for o in overlays.values())
    cn_note = "%d 节、%d 段，%d 字节" % (len(overlays), cn_paras, len(text_cn.encode("utf-8")))
    if "--check" in args:
        ok = True
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != text:
            print("AssistantHelp.json 与 build-help.py 的产物不一致（重跑一次不带参数的 build-help.py）")
            ok = False
        else:
            print("AssistantHelp.json 是最新的（%d 节，%d 字节）" % (len(json.loads(text)["sections"]), len(text.encode("utf-8"))))
        current_cn = OUT_CN.read_text(encoding="utf-8") if OUT_CN.exists() else ""
        if current_cn != text_cn:
            print("AssistantHelpCN.json 与 build-help.py 的产物不一致（重跑一次不带参数的 build-help.py）")
            ok = False
        else:
            print("AssistantHelpCN.json 是最新的（%s）" % cn_note)
        return 0 if ok else 1
    OUT.write_text(text, encoding="utf-8")
    secs = json.loads(text)["sections"]
    print("写了 %s：%d 节、%d 字节" % (OUT.relative_to(ROOT), len(secs), len(text.encode("utf-8"))))
    OUT_CN.write_text(text_cn, encoding="utf-8")
    print("写了 %s：%s" % (OUT_CN.relative_to(ROOT), cn_note))
    return 0


if __name__ == "__main__":
    sys.exit(main())
