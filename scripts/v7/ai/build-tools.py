#!/usr/bin/env python3
"""把规格的机读版 docs/v7/ai/spec/interfaces.json（+ 规格之外新增的 scripts/v7/ai/tool-extras.json）生成给模型的工具定义。

用法（在仓库根目录）：python3 -I scripts/v7/ai/build-tools.py [--check]
产物：finance/V7/Assistant/Resources/AssistantTools.json
  · 一个数组，按工具名排序；每项 {name, description, input_schema}；键排序、紧凑分隔符 —— 字节稳定，
    所有用户、每次构建都相同（规格 §7.4：前缀逐字节相同才吃得到缓存）。
  · 只含模型可调的：规格的 39 个 + tool-extras.json 里的（第四轮 W8 起 1 个：get_exchange_rate），共 40 个
    （`app.resolve_preview` 是 App 内部落点，不在里面）。
--check：不写文件，只比对现有产物与本次生成是否一致（不一致 exit 1）。

结构的出处：interfaces.json 的 parameters（名字 / 类型 / 必填 / 取值）+ 下面 OVERRIDES 里对规格几处写法的订正
（都记在 docs/v7/ai/AI-CONTRACTS.md §2.3）。说明文字的出处：interfaces.json 的 description_en +
scripts/v7/ai/tool-descriptions.json（F4 维护，只改文字）。
规格之外新增的工具（docs/v7/ai/spec/ 那份是用户的规格，⛔ 不改）写在 scripts/v7/ai/tool-extras.json：每项与 interfaces.json 的一项同形
（id / kind / model_callable / description_en / parameters[{name, type, required, allowed, desc}]），走同一条生成路，
产物里和别的工具同形；id 不许和规格里的重名。
⛔ 改参数名 / 类型 / 枚举 / 必填 = 改契约，只能由总控改；改完重跑本脚本并跑 AssistantToolCatalogTests。
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SPEC = ROOT / "docs/v7/ai/spec/interfaces.json"
EXTRAS = ROOT / "scripts/v7/ai/tool-extras.json"
TEXTS = ROOT / "scripts/v7/ai/tool-descriptions.json"
OUT = ROOT / "finance/V7/Assistant/Resources/AssistantTools.json"

FILTER_PROPS = ["text", "shop", "merchant", "period", "from", "to", "kinds", "tags", "currency", "amount_min", "amount_max"]

# 规格里写成一句话的嵌套对象、以及表格里几处要订正的地方。键 = "<工具>.<参数>"。
OVERRIDES = {
    # 规格只写「同筛选参数」：照规格里 show_receipts 那 11 个筛选参数（FILTER_PROPS，由 build() 填）。
    # WIN-029 起 show_receipts 的定义另多一格 tags_all（EXTRA_PARAMS），不进这里：改写工具不归 W8，match 照旧 11 格。
    "propose_receipt_edit.match": "FILTER",
    "propose_receipt_edit.set": {
        "type": "object", "additionalProperties": False,
        "properties": {
            "amount": {"type": "number"},
            "date": {"type": "string"},
            "time": {"type": "string"},
            "note": {"type": "string"},
            "shop": {"type": "string"},
        },
    },
    # 规格写「同上」。
    "propose_receipt_edit.remove_tags": {"type": "array", "items": {"type": "string", "enum": ["tax", "warranty", "online", "aa", "claim", "refund"]}},
    # N5（RULINGS F3-11 / F3-12）：别人付的 AA 能在聊天里办。三种说法：① 一共 + 人数；② 人数 + 我的那份（amount_is: mine，按平分算一共）；
    # ③ 只知道我的那份（amount_is: mine、paid_by 是名字、不给 people）。所以 people 不再必填（App 自己查：说的是一共时必给）。
    "propose_receipt.aa": {
        "type": "object", "additionalProperties": False,
        "properties": {
            "people": {"type": "integer", "description": "Everyone in the split, me included (2-50). Required unless amount_is is mine and someone else paid and the user never said how many."},
            "mine": {"type": "number", "description": "My share, only if it is not an equal share of the total."},
            "names": {"type": "array", "items": {"type": "string"}, "description": "The other people's names, when I paid (each gets an IOU)."},
            "paid_by": {"type": "string", "description": "me (default), or the name of the person who paid the whole bill: then I owe that person my share."},
            "amount_is": {"type": "string", "enum": ["total", "mine"], "description": "What amount is: total (default) = the whole bill; mine = my share only."},
        },
    },
    "ask_choice.options": {"type": "array", "items": {"type": "string"}, "minItems": 2, "maxItems": 4},
    # 第四轮 W2（对方第一步审计 T3）：规格只有 date_desc / amount_desc / created_desc，「最早那条回执是哪天的？」查不出来，加 date_asc。
    # 只给 find_receipts；show_receipts 的答案卡与搜索页都只按日子新的在前，没开（docs/v7/ai/W2-NOTES.md）。
    "find_receipts.sort": {"type": "string", "enum": ["date_desc", "date_asc", "amount_desc", "created_desc"]},
    # 第四轮 W3 追加（用户裁定 RULINGS H3-90）：规格只有 tax | aa，批量贴纸也开放报销和线上；保修（要日子）、退款（翻金额符号）仍只能一张张来。
    # App 侧同一张表在 `AssistantBulkEditPlan.tags`（docs/v7/ai/W3-NOTES.md「用户裁定之后的追加」）。
    "propose_bulk_edit.tag": {"type": "string", "enum": ["tax", "aa", "claim", "online"]},
    # 第四轮 W8（审查清单 B3「比去年同期」「和上上个月比」）：规格只有 none / previous；加 year_ago 与 range（第二段见 EXTRA_PARAMS）。
    "get_spending.compare": {"type": "string", "enum": ["none", "previous", "year_ago", "range"]},
    "propose_setting.value": {"type": ["integer", "string", "boolean"]},
    # 1.1（所有者 2026-12-05「直接不要声音了」）：设置里的音效开关没了，key 的枚举去掉 sound。规格（interfaces.json）⛔ 不改，所以在这里订正，
    # 记在 docs/v7/ai/AI-CONTRACTS.md §2.2 的订正表。relay/ 不动：转发服务要继续兼容审核中的 1.0（它还会发带 sound 的定义），relay 不看工具内容。
    "propose_setting.key": {"type": "string", "enum": ["billing_day", "home_currency", "close_reminder", "location_on_receipts",
                                                       "late_entry_stamps", "board_weekly"]},
    "propose_budget.amount": {"type": ["number", "null"]},
    # `find_receipts.fields` 不再订正：用户 11-11 晚裁定地点名（place）、付款卡名（card）交给联网的掌柜（RULINGS F2-7），
    # 取值表照规格原样（time|note|tags|kind|card|place|source|created），与 App 侧 `AssistantRow.Field` 一致。
}
# 第四轮 W5（对方帮助整轮测试 H2）：规格里有、工具定义里拿掉的参数。`help_search.area` 有三成选错区（选错就一节都搜不到），
# App 端不再按它筛；模型万一还带上，`AssistantHelpTools` 在门前摘掉、照常查（不回 invalid）。
DROPPED = {"help_search.area"}
# 自由字符串（规格的「取值」列写了几种写法，不是封闭枚举）。
FREE_STRINGS = {"show_statement.period", "show_day.date", "get_day.date", "propose_day_close.date", "propose_undo.target"}
# 规格正文提到、参数表里没单列的格。
EXTRA_PARAMS = {
    "propose_receipt_edit": [("warranty_years", {"type": "integer"})],
    # N5（稿图 94「我还欠谁钱」）：规格的 get_bank 没有「哪个方向」这一格；只看我欠别人的 / 别人欠我的，答案卡标题写方向。
    # 第四轮 W10 跟进二（钱庄查数 45 句：问不到存满的目标）：按名字只看一个金库目标。
    "get_bank": [("dir", {"type": "string", "enum": ["owed_to_me", "i_owe"]}), ("goal", {"type": "string"})],
    # 第四轮 W8（审查清单 B3；对方第一步审计 T2 / T4）：几家店一起、除了几家店、全文条件、任意第二段（compare: range）。
    # 组合规则（shop / shops / exclude_shop 三选一；compare_period 与 compare_from/to 二选一）在 App 里判（AssistantFilter.parse、
    # AssistantToolGetSpending.options），说明里写着。
    "get_spending": [
        ("shops", {"type": "array", "items": {"type": "string"}, "maxItems": 5}),
        ("exclude_shop", {"type": "array", "items": {"type": "string"}, "maxItems": 5}),
        ("text", {"type": "string"}),
        ("compare_period", {"type": "string", "enum": ["this_period", "last_period", "period_before_last", "this_month", "last_month",
                                                       "this_week", "last_week", "today", "yesterday", "this_quarter", "last_quarter",
                                                       "last_3_months", "last_6_months", "last_12_months", "this_year", "last_year"]}),
        ("compare_from", {"type": "string"}),
        ("compare_to", {"type": "string"}),
    ],
    # 第四轮 W8（对方第一步审计 T5「只看报销过的报税小票」）：tags 是「任一」，tags_all 是「都要有」。
    "find_receipts": [("tags_all", {"type": "array", "items": {"type": "string", "enum": ["late", "aa", "online", "refund", "tax", "warranty", "claim"]}})],
    # WIN-029（2026-11-14，对方真 API 复测）：「报销过的报税小票」8 次里 3 次模型直接给 show_receipts 带 tags_all，门回 invalid 再绕一步；
    # 判定与 find_receipts 同一个（AssistantFilter.parse → AssistantReceiptQuery.narrowed），搜索页摆不出「都要有」时答案卡不给「看全部」。
    "show_receipts": [("tags_all", {"type": "array", "items": {"type": "string", "enum": ["late", "aa", "online", "refund", "tax", "warranty", "claim"]}})],
    "propose_warranty": [("years", {"type": "integer", "enum": [1, 2, 3, 5]})],
    # 第四轮 W11（RULINGS H5-108 ① 选 B）：加固定进账的两条路 —— 记一笔进账顺带每月重复（带去 45），或只设固定进账、这一笔先不记（确认小票）。
    "propose_receipt": [("repeat_monthly", {"type": "boolean"})],
    "propose_bill": [("income_source", {"type": "string", "enum": ["salary", "transfer", "interest", "sale", "other"]})],
}


def enum_values(allowed: str):
    out = []
    for part in allowed.split("|"):
        token = re.sub(r"[（(].*?[）)]", "", part).strip().strip("`")
        if not token:
            continue
        if not re.fullmatch(r"[A-Za-z0-9_]+", token):
            raise SystemExit(f"枚举值不是标识符：{token!r}（来自 {allowed!r}）—— 给它加一条 OVERRIDES")
        out.append(token)
    if not out:
        raise SystemExit(f"枚举解析为空：{allowed!r}")
    return out


def schema_for(tool: str, p: dict) -> dict:
    key = f"{tool}.{p['name']}"
    if key in OVERRIDES and OVERRIDES[key] != "FILTER":
        return json.loads(json.dumps(OVERRIDES[key]))
    if key in FREE_STRINGS:
        return {"type": "string"}
    t = p["type"]
    if t in ("string", "date"):
        return {"type": "string"}
    if t == "number":
        return {"type": "number"}
    if t == "int":
        return {"type": "integer"}
    if t == "bool":
        return {"type": "boolean"}
    if t == "enum":
        return {"type": "string", "enum": enum_values(p["allowed"])}
    if t == "enum[]":
        return {"type": "array", "items": {"type": "string", "enum": enum_values(p["allowed"])}}
    if t == "string[]":
        return {"type": "array", "items": {"type": "string"}}
    raise SystemExit(f"{key}：类型 {t!r} 没有生成规则 —— 加一条 OVERRIDES")


def build():
    spec = json.loads(SPEC.read_text(encoding="utf-8"))
    extras = json.loads(EXTRAS.read_text(encoding="utf-8")) if EXTRAS.exists() else []
    clash = {x["id"] for x in spec} & {x["id"] for x in extras}
    if clash:
        raise SystemExit(f"tool-extras.json 里的工具和规格重名：{sorted(clash)}")
    spec = spec + extras
    texts = json.loads(TEXTS.read_text(encoding="utf-8"))
    by_id = {x["id"]: x for x in spec}
    filter_schema = {name: schema_for("show_receipts", next(p for p in by_id["show_receipts"]["parameters"] if p["name"] == name))
                     for name in FILTER_PROPS}

    def describe(tool: str, name: str, schema: dict) -> dict:
        text = texts.get(f"{tool}.{name}") or texts.get(f"*.{name}")
        if text:
            schema = dict(schema)
            schema["description"] = text
        return schema

    tools = []
    for x in spec:
        if not x.get("model_callable"):
            continue
        tool = x["id"]
        props, required, seen = {}, [], set()
        for p in x.get("parameters", []):
            name = p["name"]
            if name in seen:
                # 规格的 propose_bulk_edit 表里 shop 出现两次（筛选的店 / move_shop 的目标店）：第二个改名 to_shop。
                if tool == "propose_bulk_edit" and name == "shop":
                    name = "to_shop"
                    p = dict(p, name=name)
                else:
                    raise SystemExit(f"{tool}：参数 {name} 重名")
            seen.add(name)
            if f"{tool}.{name}" in DROPPED:
                continue
            if OVERRIDES.get(f"{tool}.{name}") == "FILTER":
                schema = {"type": "object", "additionalProperties": False,
                          "properties": {k: describe(tool, k, v) for k, v in filter_schema.items()}}
            else:
                schema = schema_for(tool, p)
            props[name] = describe(tool, name, schema)
            if p.get("required"):
                required.append(name)
        for name, schema in EXTRA_PARAMS.get(tool, []):
            props[name] = describe(tool, name, schema)
        input_schema = {"type": "object", "additionalProperties": False, "properties": props}
        if required:
            input_schema["required"] = required
        tools.append({"name": tool, "description": texts.get(tool) or x["description_en"], "input_schema": input_schema})
    tools.sort(key=lambda t: t["name"])
    return tools


def render(tools) -> str:
    return json.dumps(tools, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n"


def main():
    tools = build()
    text = render(tools)
    if "--check" in sys.argv:
        current = OUT.read_text(encoding="utf-8") if OUT.exists() else ""
        if current != text:
            print("AssistantTools.json 与生成结果不一致：重跑 python3 -I scripts/v7/ai/build-tools.py", file=sys.stderr)
            sys.exit(1)
        print(f"ok: {len(tools)} tools, {len(text.encode('utf-8'))} bytes")
        return
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(tools)} tools, {len(text.encode('utf-8'))} bytes")
    for t in tools:
        print(f"  {t['name']}: {len(t['input_schema']['properties'])} params, {len(json.dumps(t, ensure_ascii=False, separators=(',', ':')))} chars")


if __name__ == "__main__":
    main()
