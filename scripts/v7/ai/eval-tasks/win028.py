#!/usr/bin/env python3
"""对方 WIN-028 要的两份数据（W9 跟进）：任务文件怎么出、驱动的结果怎么整理成交给对方的那两份文件。

  python3 -I scripts/v7/ai/eval-tasks/win028.py tasks
      → scripts/v7/ai/eval-tasks/win028-rules-188.jsonl          （任务 A：规则当场办的 188 句，上游 refuse）
      → scripts/v7/ai/eval-tasks/win028-extract-replay-44.jsonl  （任务 B：41 句 log + 3 句指着固定账单的 edit，上游 script = 附件里的真抽取回话）
  python3 -I scripts/v7/ai/eval-tasks/win028.py report-a <驱动结果.jsonl> [--app-commit X]
      → docs/v7/ai/win/data/mac-rules-replies-188-20261114.jsonl
  python3 -I scripts/v7/ai/eval-tasks/win028.py report-b <驱动结果.jsonl> [--app-commit X]
      → docs/v7/ai/win/data/mac-extract-replay-44-20261114.jsonl，另在 stderr 打小结
  python3 -I scripts/v7/ai/eval-tasks/win028.py tasks-replay [--set log_one | not_log_one | log_all] [--out 任务.jsonl]
      → 「先抽取、抽取读成记账」的那几句回放的任务（对方 WIN-034；默认 log_one = 真模型第一步也是记一笔的 102 句
        → scripts/v7/ai/eval-tasks/win034-extract-replay-102.jsonl；闸改完之后的全量用 log_all）
  python3 -I scripts/v7/ai/eval-tasks/win028.py report-replay <驱动结果.jsonl> [--set …] [--out 结果.jsonl] [--app-commit X]
      → 默认 docs/v7/ai/win/data/mac-extract-replay-102-20261114.jsonl：上一批任务 B 的各格 + 对方录的 model_propose_receipt / flags
        原样并排 + diff（草稿卡与模型那次入参逐格比），另在 stderr 按 flags 打小结

输入：docs/v7/ai/win/data/win-gate-compare-2901-20261114.jsonl（对方附件：每句的去向、真模型第一步、path == extract 的另带真抽取回话）；
      docs/v7/ai/win/data/win-route-tasks-2901-20261113.jsonl（对方原来那份任务文件：每句的 lang）。
世界：稿图夹具 + `power_on` 变体 + 下面 WORLD_SEED 补的几样（见 WORLD_NOTE）。两个任务同一个世界。
抽取回话的包法（任务 B）：附件里 `extraction` 去掉 `seconds`（那是对方量的耗时，不在线上格式里），其余各格原样，渲染成一串 JSON，
  放进上游 message 的一个 text 块：{"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": "<JSON>"}],
  "usage": {全 0}} —— 与 App 解析抽取回话的格式同一个（单测 `f5ExtractReply` 也是这样包的，只是多一个空的 thinking 块）。
输出稳定：同一份输入跑两遍逐字节相同（tasks）；report 只读驱动结果。
"""

import argparse
import json
import re
import sys
from collections import Counter, OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
ATTACH = ROOT / "docs/v7/ai/win/data/win-gate-compare-2901-20261114.jsonl"
TASKS2901 = ROOT / "docs/v7/ai/win/data/win-route-tasks-2901-20261113.jsonl"
OUT_TASKS_A = ROOT / "scripts/v7/ai/eval-tasks/win028-rules-188.jsonl"
OUT_TASKS_B = ROOT / "scripts/v7/ai/eval-tasks/win028-extract-replay-44.jsonl"
OUT_A = ROOT / "docs/v7/ai/win/data/mac-rules-replies-188-20261114.jsonl"
OUT_B = ROOT / "docs/v7/ai/win/data/mac-extract-replay-44-20261114.jsonl"
REQUEST102 = ROOT / "docs/v7/ai/win/data/win-replay-request-102-20261114.jsonl"
REPLAY_DEFAULTS = {
    "log_one": (ROOT / "scripts/v7/ai/eval-tasks/win034-extract-replay-102.jsonl", ROOT / "docs/v7/ai/win/data/mac-extract-replay-102-20261114.jsonl"),
    "not_log_one": (ROOT / "scripts/v7/ai/eval-tasks/win028-extract-replay-not-log-one.jsonl", None),
    "log_all": (ROOT / "scripts/v7/ai/eval-tasks/win028-extract-replay-log-all.jsonl", None),
}

EDIT3 = ["cat-0403", "cat-1333", "cat-1368"]

# 稿图夹具里已经有的（finance/V7/Fixture/MockupBuilder.swift；中文界面印中文名、英文界面印英文名）+ 种子补的。
WORLD_SEED = OrderedDict([
    ("base", "mockup"),
    ("bills", [
        {"key": "netflix", "name": "Netflix", "existing": True},
        {"key": "spotify", "name": "Spotify", "existing": True, "stopped": False, "since": "2026-10-25"},
        {"key": "disney", "name": "Disney+", "amount": 7.99, "day": 15, "mode": "auto", "shop": "Subs",
         "since": "2026-08-10", "stopped_on": "2026-10-20"},
    ]),
    ("vault_goals", [
        {"key": "travel_fund", "name": "旅行基金", "target": 2000, "saved": 600, "saved_date": "2026-10-12"},
        {"key": "japan_trip", "name": "Japan trip", "target": 3000, "saved": 900, "saved_date": "2026-11-05"},
        {"key": "laptop", "name": "Laptop", "target": 1000, "saved": 1000, "saved_date": "2026-09-14"},
        {"key": "emergency_fund", "name": "Emergency fund", "target": 5000, "saved": 1200, "saved_date": "2026-11-12"},
        {"key": "holiday_fund", "name": "Holiday fund", "target": 1500, "saved": 300, "saved_date": "2026-10-28"},
    ]),
    ("ious", [
        {"key": "lucas_eur", "person": "Lucas", "dir": "owed_to_me", "amount": 40, "currency": "EUR", "date": "2026-11-12"},
    ]),
])
VARIANTS = ["power_on"]

WORLD_NOTE = OrderedDict([
    ("底子", "稿图夹具（finance/V7/Fixture/MockupBuilder.swift）+ 变体 power_on；现在 = 2026-11-24（周二）09:41，时区 Europe/London，主币种 GBP，结账日 1 号（本期 = 11 月）"),
    ("欠条", "别人欠我：阿明 / Ming £24、小周 / Zhou £24（11.22 Nando's 四人 AA）、小李 / Li £200（11.20）、Lucas €40（11.12，种子补）；"
             "已结清：Sam £24（11.22 借出、11.23 还清）；我欠：小王 / Wang £500（11.02 借入），11.15 还了 £200、还欠 £300"),
    ("报销", "Uber £38（11.19，出行铺，等打款，贴了税）"),
    ("金库", "夹具：日本机票 / Japan flights 存了 £800 / 目标 £1,200（每月 20 号自动存 £300）、应急 / Emergency £1,350 / £3,000；"
             "种子补：旅行基金 £600 / £2,000（10.12 存）、Japan trip £900 / £3,000（11.05）、Laptop £1,000 / £1,000（09.14 存满 = 存到了）、"
             "Emergency fund £1,200 / £5,000（11.12）、Holiday fund £300 / £1,500（10.28）"),
    ("进账", "工资（公司 / Work）£3,200：08.20、09.20、10.20、11.20（每月 20 号的固定进账，下一笔 12.20）；利息（Monzo）£4.00 10.03、£4.20 11.03；"
             "转账（妈妈 / Mum）£200 11.10"),
    ("固定账单", "在跑：房租 £1,200（6 号自动，11.06 那期打过）、Netflix £15.99（6 号自动，11.06 打过）、Spotify £10.99（1 号自动；夹具里 10.01 停了，"
                 "种子当它 10.25 再开，App 自己的 runDue 打出 11.01 那张）、电费 / Electricity £62（24 号、先问我；11 月这期跳过了）；"
                 "停掉的：Disney+ £7.99（15 号自动；种子当它 08.10 加的，App 打出 08.15 / 09.15 / 10.15 三张，10.20 停）"),
    ("电力与额度", "本期电力 £1,200（power_on）；店的额度：咖啡 / Coffee £120、买买 / Shopping £150"),
    ("其余", "稿图夹具原有的小票（11 月几十张、10 月日元街 23 张等）、规则、章、告示都照旧"),
])


def load_attachment():
    rows = [json.loads(l) for l in open(ATTACH, encoding="utf-8") if l.strip()]
    return rows[0], {r["id"]: r for r in rows[1:]}


def load_langs():
    return {r["id"]: r.get("lang", "zh-Hans") for r in (json.loads(l) for l in open(TASKS2901, encoding="utf-8") if l.strip())}


def select_a(att):
    return [r for r in att.values() if r["path"] == "rules"]


def select_b(att):
    logs = [r for r in att.values() if r["path"] == "extract" and (r.get("extraction") or {}).get("verb") == "log"
            and r["model_first_step"] != "log_one"]
    edits = [att[i] for i in EDIT3]
    return logs, edits


def extract_message(extraction):
    wire = OrderedDict((k, v) for k, v in extraction.items() if k != "seconds")
    text = json.dumps(wire, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return {"role": "assistant", "stop_reason": "end_turn", "content": [{"type": "text", "text": text}],
            "usage": {"input_tokens": 0, "output_tokens": 0}}


def write_jsonl(path, header, rows):
    with open(path, "w", encoding="utf-8") as f:
        if header is not None:
            f.write(header + "\n")
        for r in rows:
            f.write(json.dumps(r, ensure_ascii=False, separators=(",", ":")) + "\n")


def cmd_tasks(_args):
    _, att = load_attachment()
    langs = load_langs()
    a = select_a(att)
    tasks_a = []
    for r in a:
        tasks_a.append(OrderedDict([
            ("id", r["id"]), ("lang", langs.get(r["id"], "zh-Hans")), ("variants", VARIANTS), ("seed", WORLD_SEED),
            ("steps", [{"say": r["say"]}]),
            ("expect", {"attachment": {"decision": r["decision"], "reason": r["reason"], "path": r["path"]}}),
            ("tags", ["win028", "rules188"]), ("note", "WIN-028 任务 A · 附件 reason = " + r["reason"]),
        ]))
    logs, edits = select_b(att)
    tasks_b = []
    for group, rows in [("log41", logs), ("edit3", edits)]:
        for r in rows:
            tasks_b.append(OrderedDict([
                ("id", r["id"]), ("lang", langs.get(r["id"], "zh-Hans")), ("variants", VARIANTS), ("seed", WORLD_SEED),
                ("steps", [{"say": r["say"]}]),
                ("upstream_script", [{"route": "extract", "message": extract_message(r["extraction"])}]),
                ("explain_engine", True),
                ("expect", {"attachment": {"decision": r["decision"], "reason": r["reason"], "path": r["path"]},
                            "model_first_step": r["model_first_step"], "extraction": r["extraction"]}),
                ("tags", ["win028", "replay44", group]), ("note", "WIN-028 任务 B · " + group),
            ]))
    head = "# 由 scripts/v7/ai/eval-tasks/win028.py tasks 生成（对方 WIN-028 附件 → 任务）；别手改"
    write_jsonl(OUT_TASKS_A, head, tasks_a)
    write_jsonl(OUT_TASKS_B, head, tasks_b)
    print(f"A {len(tasks_a)} 题 → {OUT_TASKS_A}（{Counter(t['lang'] for t in tasks_a)}）", file=sys.stderr)
    print(f"B {len(tasks_b)} 题 → {OUT_TASKS_B}（log {len(logs)} + edit {len(edits)}；{Counter(t['lang'] for t in tasks_b)}）", file=sys.stderr)


# MARK: - 整理驱动结果

def load_driver(path):
    run, lines = None, {}
    for l in open(path, encoding="utf-8"):
        l = l.strip()
        if not l:
            continue
        j = json.loads(l)
        if "run" in j:
            run = j["run"]
        elif j.get("id"):
            lines[j["id"]] = j
    return run, lines


def money(amount, cur):
    return f"{cur} {amount:,.2f}" if isinstance(amount, (int, float)) else None


def receipt_text(r):
    parts = [r.get("date", "")[:16].replace("T", " "), r.get("merchant"), money(r.get("amount"), r.get("cur")), r.get("kind")]
    return " · ".join(p for p in parts if p)


def card_json(b):
    kind = b.get("block")
    if kind == "answer":
        return OrderedDict([("type", "answer"), ("title", b.get("k")), ("big", b.get("big")), ("text", b.get("text")),
                            ("note", b.get("note")), ("count", b.get("count")), ("rows_kind", b.get("rows")),
                            ("rows", [receipt_text(r) for r in b.get("receipts", [])]), ("more", b.get("more"))])
    if kind == "draft":
        return OrderedDict([("type", "draft"), ("state", b.get("state")), ("entry", b.get("entry")), ("merchant", b.get("merchant")),
                            ("amount", b.get("amount")), ("cur", b.get("cur")), ("shop", b.get("shop")), ("date", b.get("date")),
                            ("time", b.get("time")), ("note", b.get("note")), ("stickers", b.get("stickers", [])),
                            ("aa", b.get("aa")), ("candidates", b.get("candidates", []))])
    if kind == "confirm":
        return OrderedDict([("type", "confirm"), ("state", b.get("state")), ("title", b.get("title")), ("lines", b.get("lines", [])),
                            ("warn", b.get("warn")), ("ok", b.get("ok"))])
    if kind == "stub":
        return OrderedDict([("type", "receipt_stub"), ("title", b.get("title")), ("sub", b.get("sub")), ("style", b.get("style"))])
    if kind in ("statement", "trend", "day", "power"):
        c = OrderedDict([("type", kind)])
        c.update((k, v) for k, v in b.items() if k != "block")
        if kind == "day":
            c["receipts"] = [receipt_text(r) for r in b.get("receipts", [])]
        return c
    if kind == "receiptRow":
        return OrderedDict([("type", "receipt_row"), ("row", receipt_text(b.get("receipt") or {}))])
    if kind == "gostrip":
        return OrderedDict([("type", "go_strip"), ("title", b.get("title")), ("sub", b.get("sub")), ("target", b.get("target"))])
    if kind in ("consent", "needsCloud"):
        return OrderedDict([("type", kind)] + [(k, v) for k, v in b.items() if k != "block"])
    return None


def step_view(step):
    """一步里掌柜说的字、摆的卡、贴纸。"""
    reply, cards, stickers = [], [], []
    for turn in step.get("turns", []):
        if turn.get("say"):
            reply.append(turn["say"])
        for b in turn.get("blocks", []):
            if b.get("block") == "picks":
                stickers.extend(b.get("chips", []))
                continue
            c = card_json(b)
            if c is not None:
                cards.append(OrderedDict((k, v) for k, v in c.items() if v not in (None, [], "")))
            if b.get("block") == "answer":
                stickers.extend(b.get("chips", []))
    return reply, cards, stickers


def wrote_view(step):
    ledger = step.get("ledger") or {}
    main = OrderedDict()
    for part in ("inserted", "updated", "deleted"):
        types = Counter(x.get("type") for x in ledger.get(part, []))
        if types:
            main[part] = dict(sorted(types.items()))
    previews = [OrderedDict([("tool", p.get("tool")), ("card", (p.get("card") or {}).get("block") or p.get("surface")),
                             ("status", p.get("status"))]) for p in step.get("previews", [])]
    return OrderedDict([("ledger", main or "none"), ("derived", bool(ledger.get("derived"))), ("previews", previews)])


def route_view(step):
    r = step.get("route") or {}
    return OrderedDict([("decision", r.get("decision")), ("reason", r.get("reason")), ("path", r.get("path"))])


def header(task, run, args, extra):
    h = OrderedDict([("note", task), ("app_commit", args.app_commit or (run or {}).get("app_commit")),
                     ("driver_run", OrderedDict((k, (run or {}).get(k)) for k in
                                                ("upstream", "started_at", "rules_sha256", "tools_sha256", "fixture", "os")))])
    h.update(extra)
    return json.dumps(h, ensure_ascii=False)


def cmd_report_a(args):
    _, att = load_attachment()
    run, lines = load_driver(args.result)
    rows, missing = [], []
    for r in select_a(att):
        line = lines.get(r["id"])
        if line is None:
            missing.append(r["id"])
            continue
        step = (line.get("steps") or [{}])[0]
        attachment = OrderedDict([("decision", r["decision"]), ("reason", r["reason"]), ("path", r["path"])])
        actual = route_view(step)
        reply, cards, stickers = step_view(step)
        calls = step.get("model_calls", [])
        rows.append(OrderedDict([
            ("id", r["id"]), ("say", r["say"]), ("lang", (line.get("config") or {}).get("lang")),
            ("attachment", attachment), ("actual", actual), ("differs", attachment != actual),
            ("reply", reply), ("cards", cards), ("stickers", stickers), ("wrote", wrote_view(step)),
            ("model_calls", [OrderedDict([("route", c.get("route")), ("error", c.get("error"))]) for c in calls]),
            ("errors", (step.get("errors") or []) + (line.get("errors") or [])),
            ("harness_ok", line.get("harness_ok")),
        ]))
    extra = OrderedDict([
        ("upstream", "refuse：每次模型调用立刻回「连不上」（一个字节都不发）；model_calls 里有东西 = 这一句这一趟真去找了上游（照实记）"),
        ("world", WORLD_NOTE), ("seed", WORLD_SEED), ("variants", VARIANTS),
        ("lang", "照对方任务文件 win-route-tasks-2901-20261113.jsonl 每句的 lang（中文句 zh-Hans、英文句 en）—— 驱动按题上的 lang 定界面语言，夹具的商户名跟着换"),
        ("fields", "id, say, lang, attachment{附件原值}, actual{这一趟真走的}, differs, reply（这一轮掌柜说的话，按出现顺序）, "
                   "cards（摆的卡：类型、标题、关键的数 / 行）, stickers（贴纸的字）, wrote{ledger: 主栏写了几行（按表）/ none, derived: 章告示这类派生行变没变, "
                   "previews: 提了什么待确认（status = awaiting_user / pending 还在等，applied 办成了…）}, model_calls, errors, harness_ok"),
        ("rows", len(rows)), ("missing", missing),
    ])
    write_jsonl(OUT_A, header("WIN-028 任务 A：规则当场办的 188 句的回话（附件 path == rules）", run, args, extra), rows)
    diff = sum(1 for x in rows if x["differs"])
    print(f"A：{len(rows)} 行（缺 {len(missing)}）→ {OUT_A}；actual 与附件不同 {diff} 句；"
          f"actual.path {Counter(x['actual']['path'] for x in rows)}；有模型调用 {sum(1 for x in rows if x['model_calls'])} 句", file=sys.stderr)


# 任务 B 的分组（小结用）：41 句 = 单价没说数量 23 + 金库存取 4 + 其余 14；外加 3 句 edit。
UNIT_KIND = {
    "corpus-0093": "weight", "corpus-0239": "weight", "corpus-0273": "weight", "corpus-0377": "weight",
    "corpus-0233": "volume", "corpus-0236": "volume", "corpus-0274": "volume", "corpus-0378": "volume", "corpus-0388": "volume",
    "corpus-0232": "distance", "corpus-0271": "distance", "corpus-0374": "distance", "corpus-0379": "distance",
    "corpus-0237": "time", "corpus-0375": "time", "corpus-0376": "time", "corpus-0387": "time", "corpus-0389": "time", "corpus-0391": "time",
    "corpus-0412": "per_person", "corpus-0234": "per_item", "corpus-0414": "per_item", "corpus-0416": "per_item",
}
VAULT4 = ["cat-1466", "cat-1467", "cat-1472", "cat-1473"]


def outcome_of(step):
    """outcome：tools_first（闸直接交工具循环）/ escalated（抽取之后升级到工具循环）/ draft / ask / confirm / wrote / reply。"""
    path = (step.get("route") or {}).get("path")
    reply, cards, stickers = step_view(step)
    ledger_main = wrote_view(step)["ledger"]
    if path == "tools":
        return "tools_first"
    if path == "extract_then_tools":
        return "escalated"
    if any(c["type"] == "draft" for c in cards):
        return "draft"
    if any(c["type"] == "confirm" for c in cards):
        return "confirm"
    if ledger_main != "none":
        return "wrote"
    if stickers or any(t.rstrip().endswith(("？", "?")) for t in reply):
        return "ask"
    return "reply"


def replay_task(r, langs, group, extra_expect=None):
    expect = {"attachment": {"decision": r["decision"], "reason": r["reason"], "path": r["path"]},
              "model_first_step": r["model_first_step"], "extraction": r["extraction"]}
    expect.update(extra_expect or {})
    return OrderedDict([
        ("id", r["id"]), ("lang", langs.get(r["id"], "zh-Hans")), ("variants", VARIANTS), ("seed", WORLD_SEED),
        ("steps", [{"say": r["say"]}]),
        ("upstream_script", [{"route": "extract", "message": extract_message(r["extraction"])}]),
        ("explain_engine", True), ("expect", expect),
        ("tags", ["win028", "replay", group]), ("note", "WIN-028 / WIN-034 回放 · " + group),
    ])


def select_log(att, which):
    """先抽取、抽取读成记账的句子：log_one = 真模型第一步也是记一笔（WIN-034 的 102 句）；not_log_one = 不是（WIN-028 的 41 句）；log_all = 全部。"""
    logs = [r for r in att.values() if r["path"] == "extract" and (r.get("extraction") or {}).get("verb") == "log"]
    if which == "log_one":
        return [r for r in logs if r["model_first_step"] == "log_one"]
    if which == "not_log_one":
        return [r for r in logs if r["model_first_step"] != "log_one"]
    return logs


def load_request():
    if not REQUEST102.exists():
        return {}
    return {r["id"]: r for r in (json.loads(l) for l in open(REQUEST102, encoding="utf-8") if l.strip()) if "id" in r}


def model_receipt(r, request):
    """对方录的模型那次 `propose_receipt` 入参：请求附件里有就用它（原样），没有就从大附件的 calls 里取。"""
    if r["id"] in request:
        return request[r["id"]].get("model_propose_receipt")
    for c in r.get("calls") or []:
        if c.get("tool") == "propose_receipt":
            return c.get("input")
    return None


def cmd_tasks_replay(args):
    _, att = load_attachment()
    langs = load_langs()
    sel = select_log(att, args.set)
    out = Path(args.out) if args.out else REPLAY_DEFAULTS[args.set][0]
    tasks = [replay_task(r, langs, args.set) for r in sel]
    write_jsonl(out, f"# 由 scripts/v7/ai/eval-tasks/win028.py tasks-replay --set {args.set} 生成（对方附件 → 任务）；别手改", tasks)
    print(f"{len(tasks)} 题 → {out}（{Counter(t['lang'] for t in tasks)}）", file=sys.stderr)


SHOP_CANON = {"Coffee": "Coffee", "咖啡": "Coffee", "Food": "Food", "吃饭": "Food", "Grocery": "Grocery", "日用": "Grocery",
              "Travel": "Travel", "出行": "Travel", "Shopping": "Shopping", "买买": "Shopping", "Fun": "Fun", "玩乐": "Fun",
              "Home": "Home", "房子": "Home", "Subs": "Subs", "订阅": "Subs", "Other": "Other", "其他": "Other"}


def fold(text):
    return re.sub(r"\s+", " ", (text or "").replace("’", "'").replace("‘", "'").strip()).casefold()


def draft_diff(draft, model, today, home):
    """草稿卡 vs 模型那次 `propose_receipt` 入参，逐格比（只列不一样的）。模型没给的格按工具的默认值比：币种 = 主币种、方向 = spend、
    日子 = 那天（2026-11-24）；商户 / 店 / 钟点 / AA 只在模型给了时比。`kind`：different = 真不一样；spelling = 只是写法不同
    （商户大小写 / 空白 / 弯直引号，店名中英文）。"""
    out = []

    def add(field, d, m, kind="different", default=None):
        item = OrderedDict([("field", field), ("draft", d), ("model", m), ("kind", kind)])
        if default is not None:
            item["model_default"] = default
        out.append(item)

    da, ma = draft.get("amount"), model.get("amount")
    if da is None or ma is None or abs(float(da) - float(ma)) > 0.005:
        add("amount", da, ma)
    mc = (model.get("currency") or "").upper()
    dc = (draft.get("cur") or "").upper()
    if (mc or home) != dc:
        add("currency", dc, model.get("currency"), default=None if mc else home)
    me, de = model.get("entry"), draft.get("entry")
    if (me or "spend") != de:
        add("entry", de, me, default=None if me else "spend")
    md, dd = model.get("date"), draft.get("date")
    if (md or today) != dd:
        add("date", dd, md, default=None if md else today)
    if model.get("time") and draft.get("time") != model["time"]:
        add("time", draft.get("time"), model["time"])
    if model.get("merchant"):
        dm = draft.get("merchant")
        if not dm:
            add("merchant", None, model["merchant"])
        elif dm != model["merchant"]:
            add("merchant", dm, model["merchant"], "spelling" if fold(dm) == fold(model["merchant"]) else "different")
    if model.get("shop"):
        ds = draft.get("shop")
        if not ds:
            add("shop", None, model["shop"])
        elif ds != model["shop"]:
            same = SHOP_CANON.get(ds, ds) == SHOP_CANON.get(model["shop"], model["shop"])
            add("shop", ds, model["shop"], "spelling" if same else "different")
    maa = model.get("aa")
    model_aa = maa is not None or "aa" in (model.get("tags") or [])
    daa = draft.get("aa")
    if model_aa and not daa:
        add("aa", None, maa or {"tags": ["aa"]})
    elif daa and not model_aa:
        add("aa", daa, None)
    elif daa and maa:
        for key, dkey in (("people", "people"), ("mine", "mine"), ("paid_by", "paid_by")):
            if key in maa and maa[key] != daa.get(dkey):
                add("aa." + key, daa.get(dkey), maa[key])
        # 我那份：模型的入参没写就按「总额 ÷ 人数」算一个隐含值来比（差 2 分以内当一样 —— 除不尽时 App 把零头算给付钱的人）。
        if "mine" not in maa and maa.get("people") and ma is not None and daa.get("mine") is not None:
            implied = round(float(ma) / float(maa["people"]), 2)
            if abs(implied - float(daa["mine"])) > 0.02:
                add("aa.mine", daa.get("mine"), None, default=f"{implied}（= 总额 ÷ 人数）")
    return out


def replay_row(r, line, group):
    step = (line.get("steps") or [{}])[0]
    reply, cards, stickers = step_view(step)
    outcome = outcome_of(step)
    probe = step.get("engine_probe") or {}
    row = OrderedDict([
        ("id", r["id"]), ("say", r["say"]), ("lang", (line.get("config") or {}).get("lang")), ("group", group),
        ("extraction", OrderedDict((k, v) for k, v in r["extraction"].items() if k != "seconds")),
        ("route", OrderedDict(list(route_view(step).items()) + [("requests", (step.get("route") or {}).get("requests"))])),
        ("attachment_route", OrderedDict([("decision", r["decision"]), ("reason", r["reason"]), ("path", r["path"])])),
        ("model_first_step_on_tools_route", r["model_first_step"]),
        ("outcome", outcome),
        ("draft", next((c for c in cards if c["type"] == "draft"), None)),
        ("confirm", next((c for c in cards if c["type"] == "confirm"), None)),
        ("reply", reply if outcome != "escalated" else None),
        ("stickers", stickers if outcome != "escalated" else None),
        ("after_stop", OrderedDict([("why", "升级之后工具循环的第一次请求脚本里没有回话（照任务说的到那里就停）：App 落在「连不上」，"
                                            "下面是那个落点、不是模型的回话"), ("reply", reply), ("stickers", stickers)])
         if outcome == "escalated" else None),
        ("cards", [c for c in cards if c["type"] not in ("draft", "confirm")]),
        ("escalation", OrderedDict([("reason", probe.get("escalation")), ("engine_would_have", probe.get("outcome"))])
         if outcome == "escalated" else None),
        ("engine_probe", probe or None),
        ("wrote", wrote_view(step)),
        ("model_calls", [OrderedDict([("route", c.get("route")), ("error", c.get("error")), ("stop_reason", c.get("stop_reason"))])
                         for c in step.get("model_calls", [])]),
        ("errors", (step.get("errors") or []) + (line.get("errors") or [])), ("harness_ok", line.get("harness_ok")),
    ])
    return row


def cmd_report_replay(args):
    _, att = load_attachment()
    request = load_request()
    run, lines = load_driver(args.result)
    sel = select_log(att, args.set)
    out = Path(args.out) if args.out else REPLAY_DEFAULTS[args.set][1]
    if out is None:
        raise SystemExit("这一组没有默认的结果文件名：用 --out 给一个")
    today, home = "2026-11-24", "GBP"
    rows, missing = [], []
    for r in sel:
        line = lines.get(r["id"])
        if line is None:
            missing.append(r["id"])
            continue
        row = replay_row(r, line, args.set)
        model = model_receipt(r, request)
        row["model_propose_receipt"] = model
        row["flags"] = request[r["id"]].get("flags") if r["id"] in request else None
        draft = row.get("draft")
        row["diff"] = draft_diff(draft, model, today, home) if (draft and model) else None
        rows.append(OrderedDict((k, v) for k, v in row.items() if v is not None or k in ("diff", "flags")))
    extra = OrderedDict([
        ("upstream", "script：抽取那一跳的回话 = 大附件 win-gate-compare-2901 里那一句的真抽取（extraction 去掉 seconds，渲染成 JSON 放进一个 text 块，"
                     "stop_reason end_turn，用量写 0）；升级到工具循环就停（那一次记 error malformed，落点放进 after_stop）。与上一批任务 B 同一个包法"),
        ("engine_probe", "升级的原因与引擎当时想说的那句：驱动在真的那一步之前另起一只云端引擎（规则 .cloud、同一份抽取回话、写入一律「未接线」）问一次"),
        ("outcome", "escalated = 抽取之后升级到工具循环；draft = 出了草稿卡；confirm / ask / wrote / reply / tools_first 同上一批"),
        ("model_propose_receipt", "对方录的真模型那一次 propose_receipt 的入参，原样（来自 win-replay-request-102-20261114.jsonl；"
                                  "那份没有的从大附件的 calls 里取）；flags 原样（只有请求附件里有）"),
        ("diff", "草稿卡 vs model_propose_receipt 逐格比，只列不一样的：amount / currency / entry（方向）/ date / time / merchant / shop / aa（人数、"
                 "我那份、谁付的）。模型没给的格按工具的默认值比（币种 = 主币种 GBP、方向 = spend、日子 = 2026-11-24，标 model_default）；"
                 "商户 / 店 / 钟点 / AA 只在模型给了时比。kind：different = 真不一样，spelling = 只是写法不同（商户大小写、空白、引号；店名中英文）。"
                 "没出草稿卡的句子 diff = null。只列差异，不判谁对"),
        ("world", WORLD_NOTE), ("seed", WORLD_SEED), ("variants", VARIANTS),
        ("lang", "照对方任务文件每句的 lang"), ("select", args.set), ("rows", len(rows)), ("missing", missing),
    ])
    write_jsonl(out, header("先抽取、抽取读成记账的句子在引擎里的回放（" + args.set + "）", run, args, extra), rows)
    print(f"{len(rows)} 行（缺 {len(missing)}）→ {out}；outcome {Counter(x['outcome'] for x in rows)}", file=sys.stderr)
    summarize_replay(rows)


def summarize_replay(rows):
    groups = OrderedDict([("amount_not_in_sentence", "金额要算的"), ("income", "进账"), ("time", "钟点"), ("aa", "AA"),
                          ("other_day", "昨天 / 别的日子"), ("currency_CNY", "人民币"), ("", "没有标记的")])
    for flag, label in groups.items():
        members = [x for x in rows if (flag and flag in (x.get("flags") or [])) or (not flag and not (x.get("flags") or []))]
        if not members:
            continue
        outcomes = Counter(x["outcome"] for x in members)
        drafts = [x for x in members if x["outcome"] == "draft"]
        def differs(x, field):
            return any(d["field"] == field and d["kind"] == "different" for d in (x.get("diff") or []))
        amt = [x for x in drafts if differs(x, "amount")]
        ent = [x for x in drafts if differs(x, "entry")]
        dat = [x for x in drafts if differs(x, "date")]
        print(f"\n【{label}】{len(members)} 句：{dict(outcomes)}；草稿里金额不同 {len(amt)}、方向不同 {len(ent)}、日子不同 {len(dat)}", file=sys.stderr)
        for x in members:
            d = x.get("draft") or {}
            m = x.get("model_propose_receipt") or {}
            esc = x.get("escalation") or {}
            would = esc.get("engine_would_have") or {}
            diffs = "; ".join(f"{z['field']}:{z['draft']}≠{z['model'] if z['model'] is not None else z.get('model_default')}" +
                              ("(写法)" if z["kind"] == "spelling" else "") for z in (x.get("diff") or []))
            if x["outcome"] == "draft":
                desc = f"草稿 {d.get('entry')} {d.get('merchant')} {d.get('cur')} {d.get('amount')} {d.get('shop')} {d.get('date')} {d.get('time')}"
            elif x["outcome"] == "escalated":
                desc = f"升级（{esc.get('reason')}；引擎本想 {would.get('kind')} {would.get('question') or would.get('text') or would.get('line') or ''}）"
            else:
                desc = f"{x['outcome']} {x.get('reply')}"
            print(f"  {x['id']} {x['say']} → {desc} | 模型 {m.get('entry')} {m.get('amount')} {m.get('currency') or ''} | 差 {diffs or '—'}", file=sys.stderr)


def cmd_report_b(args):
    _, att = load_attachment()
    run, lines = load_driver(args.result)
    logs, edits = select_b(att)
    rows, missing = [], []
    for group, sel in [("log41", logs), ("edit3", edits)]:
        for r in sel:
            line = lines.get(r["id"])
            if line is None:
                missing.append(r["id"])
                continue
            step = (line.get("steps") or [{}])[0]
            reply, cards, stickers = step_view(step)
            outcome = outcome_of(step)
            probe = step.get("engine_probe") or {}
            row = OrderedDict([
                ("id", r["id"]), ("say", r["say"]), ("lang", (line.get("config") or {}).get("lang")), ("group", group),
                ("unit_kind", UNIT_KIND.get(r["id"])), ("vault", True if r["id"] in VAULT4 else None),
                ("extraction", OrderedDict((k, v) for k, v in r["extraction"].items() if k != "seconds")),
                ("route", OrderedDict(list(route_view(step).items()) + [("requests", (step.get("route") or {}).get("requests"))])),
                ("attachment_route", OrderedDict([("decision", r["decision"]), ("reason", r["reason"]), ("path", r["path"])])),
                ("model_first_step_on_tools_route", r["model_first_step"]),
                ("outcome", outcome),
                ("draft", next((c for c in cards if c["type"] == "draft"), None)),
                ("confirm", next((c for c in cards if c["type"] == "confirm"), None)),
                ("reply", reply if outcome != "escalated" else None),
                ("stickers", stickers if outcome != "escalated" else None),
                ("after_stop", OrderedDict([("why", "升级之后工具循环的第一次请求脚本里没有回话（照任务说的到那里就停）：App 落在「连不上」，"
                                                    "下面是那个落点、不是模型的回话"), ("reply", reply), ("stickers", stickers)])
                 if outcome == "escalated" else None),
                ("cards", [c for c in cards if c["type"] not in ("draft", "confirm")]),
                ("escalation", OrderedDict([("reason", probe.get("escalation")), ("engine_would_have", probe.get("outcome"))])
                 if outcome == "escalated" else None),
                ("engine_probe", probe or None),
                ("wrote", wrote_view(step)),
                ("model_calls", [OrderedDict([("route", c.get("route")), ("error", c.get("error")), ("stop_reason", c.get("stop_reason"))])
                                 for c in step.get("model_calls", [])]),
                ("errors", (step.get("errors") or []) + (line.get("errors") or [])), ("harness_ok", line.get("harness_ok")),
            ])
            rows.append(OrderedDict((k, v) for k, v in row.items() if v is not None))
    extra = OrderedDict([
        ("upstream", "script：抽取那一跳的回话 = 附件里那一句的真抽取（extraction 去掉 seconds，渲染成 JSON 放进一个 text 块，"
                     "stop_reason end_turn，用量写 0）；工具路线那一跳脚本里没有回话 ⇒ 升级到工具循环的那一次记 error malformed，到那里就停"),
        ("engine_probe", "升级的原因：会话编排升级时把引擎的回法丢掉、不往外报（S1 没合）。驱动在真的那一步之前另起一只云端引擎"
                         "（规则缩放 .cloud、同一份抽取回话、写入一律「未接线」）问一次它会怎么办：escalation = 原因，outcome = 引擎当时想说的那句 / 想摆的卡"),
        ("outcome", "tools_first = 闸直接交工具循环（抽取回话没用上）；escalated = 抽取之后升级到工具循环；draft = 出了草稿卡；confirm = 摆了确认小票（提了改动待确认）；"
                    "ask = 反问 / 贴纸；wrote = 直接写了库；reply = 只回了话"),
        ("world", WORLD_NOTE), ("seed", WORLD_SEED), ("variants", VARIANTS),
        ("lang", "照对方任务文件每句的 lang"), ("rows", len(rows)), ("missing", missing),
    ])
    write_jsonl(OUT_B, header("WIN-028 任务 B：41 句 log + 3 句 edit 在引擎里的回放", run, args, extra), rows)
    print(f"B：{len(rows)} 行（缺 {len(missing)}）→ {OUT_B}；outcome {Counter(x['outcome'] for x in rows)}", file=sys.stderr)
    # 小结
    def brief(x):
        d = x.get("draft") or {}
        esc = x.get("escalation") or {}
        would = esc.get("engine_would_have") or {}
        bits = [x["outcome"]]
        if d:
            bits.append(f"草稿 {d.get('merchant')} {d.get('cur')} {d.get('amount')} {d.get('shop')} {d.get('date')} 贴纸{d.get('stickers')}")
        if x.get("confirm"):
            c = x["confirm"]
            bits.append(f"确认小票「{c.get('title')}」{c.get('lines')}")
        if esc:
            bits.append(f"原因 {esc.get('reason')}；引擎本想 {would.get('kind')} {would.get('question') or would.get('text') or would.get('line') or ''}")
        if x["outcome"] in ("ask", "reply"):
            bits.append(f"说「{' / '.join(x.get('reply', []))}」贴纸 {x.get('stickers')}")
        return "；".join(str(b) for b in bits)
    print("\n① 单价没说数量的 23 句：", file=sys.stderr)
    for x in rows:
        if x.get("unit_kind"):
            print(f"  {x['id']} [{x['unit_kind']}] {x['say']} → {brief(x)}", file=sys.stderr)
    print("\n② 金库存取 4 句：", file=sys.stderr)
    for x in rows:
        if x.get("vault"):
            print(f"  {x['id']} {x['say']} → {brief(x)}", file=sys.stderr)
    print("\n③ 其余 14 句：", file=sys.stderr)
    for x in rows:
        if x["group"] == "log41" and not x.get("unit_kind") and not x.get("vault"):
            print(f"  {x['id']} {x['say']} → {brief(x)}", file=sys.stderr)
    print("\n④ 3 句 edit：", file=sys.stderr)
    for x in rows:
        if x["group"] == "edit3":
            print(f"  {x['id']} {x['say']} → {brief(x)}", file=sys.stderr)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("tasks")
    for name in ("report-a", "report-b"):
        p = sub.add_parser(name)
        p.add_argument("result")
        p.add_argument("--app-commit")
    p = sub.add_parser("tasks-replay")
    p.add_argument("--set", choices=sorted(REPLAY_DEFAULTS), default="log_one")
    p.add_argument("--out")
    p = sub.add_parser("report-replay")
    p.add_argument("result")
    p.add_argument("--set", choices=sorted(REPLAY_DEFAULTS), default="log_one")
    p.add_argument("--out")
    p.add_argument("--app-commit")
    args = ap.parse_args()
    {"tasks": cmd_tasks, "report-a": cmd_report_a, "report-b": cmd_report_b,
     "tasks-replay": cmd_tasks_replay, "report-replay": cmd_report_replay}[args.cmd](args)


if __name__ == "__main__":
    main()
