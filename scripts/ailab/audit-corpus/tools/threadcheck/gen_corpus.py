#!/usr/bin/env python3
"""
gen_corpus.py —— 生成 corpus/thread-multiturn.audit.json（家族 F8「多轮」，P10 格式）。

⚠️ 2026-10-22 退役为历史生成器：thread-multiturn.audit.json 是唯一真身，⛔ 不再运行本脚本重生成。
U49 已在正式 JSON 中订正三段期望及说明，本脚本保留 U49 之前的 authoring 快照；重新生成会覆盖这些审定值。
需要改语料时按现行 held-out 纪律逐项审查 JSON，不以这个旧脚本恢复期望。

⚠️ 期望全部由读代码推出（AssistantThread.swift 状态机 + LedgerSentenceSchema.swift 的日期/金额/档位判据
+ AssistantRouter.swift 的域闸/先验/能力候选），⛔ 不是跑出来再抄回去；代码侧自检的失败在
reports/multiturn.authoring.md 里逐条分类（A 真缺陷 / B 在案裁定 / C 覆盖缺口 / D 语料写错）。
⚠️ held-out 的句子写完就不再动。
"""
import json, sys, os

TODAY = "2026-09-05"
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "corpus", "thread-multiturn.audit.json")

NIL = "·"

def dl(shop, amt, cur, day="today", said=False, cat=None, knd=None, n=1):
    """Probes.render(draft:) 的产物（逐字同一格式）。amt 传字符串（"4.5" / "32"）。"""
    d = day + ("" if said else "(default)")
    return (f"shop={shop or NIL} amt={amt if amt is not None else NIL} cur={cur} day={d} "
            f"cat={cat or NIL} knd={knd or NIL} acc={NIL} note={NIL} n={n}")

def seed(merchant, amount, currency, day="today", said=False, cat=None):
    s = {"merchant": merchant, "amount": amount, "currency": currency, "day": day, "daySaid": said}
    if cat: s["category"] = cat
    return s

def T(text, follow=None, route=None, cap=None, value=None, draft=None, after="none"):
    t = {"text": text}
    if follow is not None: t["expectFollow"] = follow
    if route is not None: t["expectRoute"] = route
    if cap is not None: t["expectCapability"] = cap
    if value is not None: t["expectValue"] = value
    if draft is not None: t["expectDraft"] = draft
    t["pendingAfter"] = after
    return t

CASES = []
def C(id, lang, kind, split, start, turns, note, draft=None):
    c = {"id": id, "lang": lang, "kind": kind, "split": split, "start": start}
    if draft: c["draft"] = draft
    c["turns"] = turns
    c["note"] = note
    CASES.append(c)

SLOT = "slot:budgetSet.budgetAmount"
BCARD = "card:config:budgetSet"

# ======================================================================
# 中文（home = CNY）
# ======================================================================

C("mt-zh-slot-bare", "zh", "slot", "dev", "none", [
    T("预算调一下", "fresh", "configure", "budgetSet", after=SLOT),
    T("35", "slotValue(budgetAmount=35)", after=BCARD),
    T("改成 40", "cardValue(budgetSet.budgetAmount=40)", after=BCARD),
], "门面链路换个说法：「调一下」不带数 ⇒ namedNoValue 挂 slot；裸数字填槽 ⇒ 卡；卡上「改成 40」再改一格。App 事实：budgetSet 单格 .free 数值格，值全由 amountTokens 读。")

C("mt-zh-slot-cjk-number", "zh", "gap", "dev", SLOT, [
    T("三十五", "unresolved(budgetAmount)", after=SLOT),
    T("35", "slotValue(budgetAmount=35)", after=BCARD),
], "缺口：中文数词。amountTokens 只认阿拉伯数字（cjkNumber 只服务次数那一格），「三十五」读不出 ⇒ 今天该落 unresolved（再问一次，安全方向）；用户改打 35 就落地。")

C("mt-zh-slot-kuai", "zh", "slot", "dev", SLOT, [
    T("35 块", "slotValue(budgetAmount=35)", after=BCARD),
    T("算了", "dismiss", after="none"),
], "「块」是 currencyMarkers 里的钱记号，残余闸剪掉它之后整句就是那个值；prior 对它给 <amount> 哨兵、不算换动词。「算了」整句相等 ⇒ 撤卡。")

C("mt-zh-slot-hedge", "zh", "slot", "dev", SLOT, [
    T("大概 35 吧", "slotValue(budgetAmount=35)", after=BCARD),
    T("不用了", "dismiss", after="none"),
], "被追问「改成多少」时最自然的口语答法之一。期望仍是填槽 35；App 事实：fillerWords 里有「吧」没有「大概」，残余闸会判「还有别的内容」。")

C("mt-zh-slot-najiu", "zh", "slot", "heldout", SLOT, [
    T("那就 35 吧", "slotValue(budgetAmount=35)", after=BCARD),
    T("不用了", "dismiss", after="none"),
], "held-out。「那就 X 吧」是接受追问时的标准中文语气；期望填槽。")

C("mt-zh-slot-yuan-symbol", "zh", "slot", "dev", SLOT, [
    T("￥3500", "slotValue(budgetAmount=3500)", after=BCARD),
    T("改成 4000", "cardValue(budgetSet.budgetAmount=4000)", after=BCARD),
    T("取消", "dismiss", after="none"),
], "全角人民币符号贴着数字：￥ 在 currencyMarkers 里，残余闸剪掉后为空 ⇒ 填槽。卡上「改成 4000」有 amendVerb ⇒ cardValue。「取消」整句相等 ⇒ 撤卡（⛔ 不是 budgetClear）。")

C("mt-zh-slot-off-direction", "zh", "drop", "dev", SLOT, [
    T("不要预算了", "fresh", "configure", "budgetClear", after="card:config:budgetClear"),
    T("算了", "dismiss", after="none"),
], "被问「预算改成多少」时用户改口要关掉预算。期望：挂起作废、落到 budgetClear（既有语料 drop-clear-zh 在**卡**态验过同一句）。App 事实：slot 态里话题相同、动词相同、读不出数 ⇒ follow 会落 unresolved（「没读出一个数」）——反方向能力在 slot 态没有出口。")

C("mt-zh-slot-query-noun", "zh", "drop", "dev", SLOT, [
    T("这周的开销", "fresh", "query", after="card:opaque"),
    T("不要了", "dismiss", after="none"),
], "追问预算时用户转去问一句账，但句子里没有查动词标记（只有账本名词「开销」）。期望换话题→查。App 事实：namesAnotherVerb 只读 verbMarkers 的先验，名词不投票 ⇒ slot 态会落 unresolved；路由那一跳先验也落空，要模型。")

C("mt-zh-slot-foreign-with-value", "zh", "drop", "dev", SLOT, [
    T("3000，另外把主币种换成欧元", "fresh", "configure", "homeCurrencySet", after="card:config:homeCurrencySet"),
    T("改成美元", "cardNarrow(homeCurrencySet.homeCurrency)", value="USD", after="card:config:homeCurrencySet"),
], "跟进里夹着新任务：数字 + 另一件设置。设计是一层不嵌套：话题词「主币种」作废挂起，3000 被丢（不落）；币种卡上「改成美元」走单格窄 schema。候选 homeCurrencySet 无反面 ⇒ 零模型。")

C("mt-zh-slot-range", "zh", "slot", "dev", SLOT, [
    T("3000 到 4000 之间", "unresolved(budgetAmount)", after=SLOT),
    T("3500", "slotValue(budgetAmount=3500)", after=BCARD),
], "一句两个数一个都不取（.multipleAmounts 那条碑）；挂起留着，下一句一个数就落地。")

C("mt-zh-slot-zero", "zh", "slot", "heldout", SLOT, [
    T("0", "unresolved(budgetAmount)", after=SLOT),
    T("取消", "dismiss", after="none"),
], "held-out。用户想用 0 表示「不要预算」。amountTokens 只收 value > 0 ⇒ 0 不是金额 token ⇒ 读不出 ⇒ unresolved（安全：budgetSet 的 CapabilityGuard 也拒 ≤0，「关」是 budgetClear 另一条能力）。")

C("mt-zh-slot-category-name", "zh", "slot", "dev", "none", [
    T("加一个分类", "fresh", "configure", "categoryCreate", after="slot:categoryCreate.newCategoryName"),
    T("宠物", "slotNarrow(newCategoryName)", value="宠物", after="card:config:categoryCreate"),
    T("叫宠物用品吧", "cardNarrow(categoryCreate.newCategoryName)", value="宠物用品", after="card:config:categoryCreate"),
], "自由文本格：代码不猜名字。第三句在**卡**上再改名字（slot 态的「叫咖啡」是既有门面句）。App 事实：确认卡那条路自由文本格要带 amendVerb 才算跟进，「叫 X」不在 amendVerbs ⇒ 会落 fresh→域外。")

C("mt-zh-slot-period", "zh", "slot", "dev", "slot:monthPeriodSet.monthPeriodDay", [
    T("25 号", "slotNarrow(monthPeriodDay)", value="25", after="card:config:monthPeriodSet"),
    T("改成 1 号", "cardNarrow(monthPeriodSet.monthPeriodDay)", value="1", after="card:config:monthPeriodSet"),
    T("改成 15", "cardValue(monthPeriodSet.monthPeriodDay=15)", after="card:config:monthPeriodSet"),
], "封闭词表格三条路：「25 号」的「号」是量词后缀 ⇒ 代码不认 ⇒ 交 anyOf(1…28)；卡上「改成 1 号」同理走 cardNarrow；「改成 15」裸数字在词表里 ⇒ 代码读出。")

C("mt-zh-card-amend-hedge", "zh", "card", "dev", BCARD, [
    T("还是改成 4000 吧", "cardValue(budgetSet.budgetAmount=4000)", after=BCARD),
    T("不对，是 4500", "cardValue(budgetSet.budgetAmount=4500)", after=BCARD),
    T("取消", "dismiss", after="none"),
], "连续两次改同一格。第一句带 amendVerb「改成」⇒ isFollowUpShape 短路，语气词无妨；第二句是纠错口吻「不对，是 X」：期望仍是改值。App 事实：没有 amendVerb 时走残余闸，「不对」不在 fillerWords ⇒ 会落 fresh→域外。")

C("mt-zh-card-punct", "zh", "dismiss", "dev", BCARD, [
    T("算了。", "dismiss", after="none"),
    T("把预算改成 3000", "fresh", "configure", "budgetSet", after=BCARD),
], "中文输入法常带句号。期望撤卡。App 事实：dismissPhrases 按 normalize 后整句相等判，normalize 不删标点 ⇒「算了。」≠「算了」⇒ 卡态读不出值落 fresh→域外。")

C("mt-zh-card-dismiss-variants", "zh", "dismiss", "dev", BCARD, [
    T("算了吧", "dismiss", after="none"),
    T("把预算改成 3000", "fresh", "configure", "budgetSet", after=BCARD),
    T("不改了", "dismiss", after="none"),
], "「算了吧」比「算了」更常见；期望撤卡。App 事实：短语表只有「算了」，整句相等 ⇒ 不命中。「不改了」在表里。")

C("mt-zh-card-ack", "zh", "gap", "dev", BCARD, [
    T("好", "fresh", "outOfScope", after="none"),
    T("把预算改成 3000", "fresh", "configure", "budgetSet", after=BCARD),
], "缺口：确认词。用户对着确认卡说「好」——⛔ 红线 12：不许由这句话代按「应用」。今天没有「确认词」落点：卡态读不出值 ⇒ fresh ⇒ 路由域外（「这句话不在记账这件事里」）。期望写的是今天的真实落点；理想落点是一句「请按卡上的按钮确认」的零写入提示。")

C("mt-zh-card-grace", "zh", "card", "dev", "card:config:appLockGrace", [
    T("改成 60", "cardValue(appLockGrace.graceSeconds=60)", after="card:config:appLockGrace"),
    T("改成 5 分钟", "cardNarrow(appLockGrace.graceSeconds)", value="300", after="card:config:appLockGrace"),
    T("不要了", "dismiss", after="none"),
], "非预算的单格封闭词表能力（graceSeconds ∈ {0,60,300}）。「60」在词表里 ⇒ 代码读出；「5 分钟」的 5 被量词「分」吃掉 ⇒ 无 token ⇒ 有 amendVerb ⇒ 走窄 schema，模型应选 300。")

C("mt-zh-card-density", "zh", "card", "dev", "card:config:rowDensitySet", [
    T("改成紧凑", "cardNarrow(rowDensitySet.rowDensity)", value="compact", after="card:config:rowDensitySet"),
    T("还是默认吧", "cardNarrow(rowDensitySet.rowDensity)", value="standard", after="card:config:rowDensitySet"),
], "行密度两档。「改成紧凑」有 amendVerb ⇒ 窄 schema。「还是默认吧」是回改口吻但没有 amendVerb：期望仍是改回 standard；App 事实（在案设计）：卡上自由/词表格必须带 amendVerb ⇒ 会落 fresh→域外。")

C("mt-zh-card-language", "zh", "card", "heldout", "card:config:appLanguageSet", [
    T("换成英文", "cardNarrow(appLanguageSet.appLanguage)", value="en", after="card:config:appLanguageSet"),
    T("不用了", "dismiss", after="none"),
], "held-out。语言卡上「换成英文」：amendVerb「换成」+ fixed 词表 ⇒ cardNarrow，模型应选 en。")

C("mt-zh-card-currency-bare", "zh", "gap", "dev", "card:config:homeCurrencySet", [
    T("欧元", "fresh", "outOfScope", after="none"),
    T("改成欧元", "fresh", "outOfScope", after="none"),
    T("把币种改成欧元", "fresh", "configure", "homeCurrencySet", after="card:config:homeCurrencySet"),
], "在案裁定的代价链：币种卡上只答一个「欧元」——卡态词表格没有 amendVerb ⇒ fresh；路由：「欧元」是币记号不是域内词、无数字 ⇒ 域外，挂起被清。⇒ 第二句「改成欧元」已无卡可改，仍域外（级联）。第三句带话题词才回到能力（候选唯一 ⇒ 零模型）。")

C("mt-zh-draft-merchant", "zh", "draft", "dev", "card:draft", [
    T("店名改成麦当劳", "draftPatch(merchant=<narrow>)", value="麦当劳", draft=dl("麦当劳", "32", "CNY"), after="card:draft"),
    T("是昨天的", "draftPatch(day=daysAgo:1)", draft=dl("麦当劳", "32", "CNY", "daysAgo:1", True), after="card:draft"),
    T("分类改成交通", "draftPatch(category=交通)", draft=dl("麦当劳", "32", "CNY", "daysAgo:1", True, "交通"), after="card:draft"),
], "草稿三格连改，补丁叠加：商户走单格窄 schema，日期与分类全代码。「是昨天的」剪掉日期后只剩助词。", seed(None, "32", "CNY"))

C("mt-zh-draft-merchant-noword", "zh", "draft", "dev", "card:draft", [
    T("商家是麦当劳", "draftPatch(merchant=<narrow>)", value="麦当劳", draft=dl("麦当劳", "32", "CNY"), after="card:draft"),
    T("商户是麦当劳", "draftPatch(merchant=<narrow>)", value="麦当劳", draft=dl("麦当劳", "32", "CNY"), after="card:draft"),
], "商户格标记只有「店名/商户/收款人」；大陆口语更常说「商家」。期望同为商户补丁；App 事实：「商家」不在 draftFieldMarkers ⇒ 残余闸判新话 ⇒ 域外。", seed(None, "32", "CNY"))

C("mt-zh-draft-correction", "zh", "draft", "dev", "card:draft", [
    T("不是 32 是 23", "draftPatch(amount=23)", draft=dl("星巴克", "23", "CNY"), after="card:draft"),
    T("23", "draftPatch(amount=23)", draft=dl("星巴克", "23", "CNY"), after="card:draft"),
], "「不是 X 是 Y」纠错：X 正是草稿上现在的金额，只可能有一种读法。App 事实：draftPatch 一句两个数一个都不取（.multipleAmounts 那条碑）且看不见草稿现值 ⇒ 空补丁 ⇒ 域外。", seed("星巴克", "32", "CNY"))

C("mt-zh-draft-repeat-amount", "zh", "repeat", "heldout", "card:draft", [
    T("改成 35", "draftPatch(amount=35)", draft=dl("星巴克", "35", "CNY"), after="card:draft"),
    T("再改成 40", "draftPatch(amount=40)", draft=dl("星巴克", "40", "CNY"), after="card:draft"),
    T("40 吧", "draftPatch(amount=40)", draft=dl("星巴克", "40", "CNY"), after="card:draft"),
], "held-out。同一格改两次；第二句「再改成」只多一个「再」。", seed("星巴克", "32", "CNY"))

C("mt-zh-draft-anaphora", "zh", "anaphora", "dev", "card:draft", [
    T("它是昨天的", "draftPatch(day=daysAgo:1)", draft=dl("星巴克", "32", "CNY", "daysAgo:1", True), after="card:draft"),
    T("那笔改成 30", "draftPatch(amount=30)", draft=dl("星巴克", "30", "CNY", "daysAgo:1", True), after="card:draft"),
    T("那个归到餐饮", "draftPatch(category=餐饮)", draft=dl("星巴克", "30", "CNY", "daysAgo:1", True, "餐饮"), after="card:draft"),
], "回指词「它/那笔/那个」：fillerWords 收了 它/那/笔/那个，剪掉后整句就是那一格；「那笔」虽是改动词标记，草稿卡刻意不过换动词闸。「归到」是分类格标记。", seed("星巴克", "32", "CNY"))

C("mt-zh-draft-category-colloq", "zh", "draft", "heldout", "card:draft", [
    T("应该是交通", "draftPatch(category=交通)", draft=dl("滴滴", "28", "CNY", cat="交通"), after="card:draft"),
    T("算购物吧", "draftPatch(category=购物)", draft=dl("滴滴", "28", "CNY", cat="购物"), after="card:draft"),
], "held-out。不带「分类」二字的改分类口语。", seed("滴滴", "28", "CNY"))

C("mt-zh-draft-date-variants", "zh", "draft", "dev", "card:draft", [
    T("改成前天", "draftPatch(day=daysAgo:2)", draft=dl("全家", "15", "CNY", "daysAgo:2", True), after="card:draft"),
    T("上周五的", "draftPatch(day=lastWeekday:6)", draft=dl("全家", "15", "CNY", "lastWeekday:6", True), after="card:draft"),
    T("3天前", "draftPatch(day=daysAgo:3)", draft=dl("全家", "15", "CNY", "daysAgo:3", True), after="card:draft"),
], "相对日期三族全在 dayPrior 词表里：固定档「前天」、「上」前缀 + 周五 ⇒ lastWeekday(6)、「N天前」正则先剪（那个 3 不能变成金额）。", seed("全家", "15", "CNY"))

C("mt-zh-draft-kind", "zh", "draft", "dev", "card:draft", [
    T("其实是垫付的", "draftPatch(kind=reimbursable)", draft=dl("滴滴", "45", "CNY", knd="reimbursable"), after="card:draft"),
    T("公司报销的", "draftPatch(kind=reimbursable)", draft=dl("滴滴", "45", "CNY", knd="reimbursable"), after="card:draft"),
], "档位走代码侧 kindMarkers（⛔ 模型不碰）：「垫付」命中 reimbursable，「其实」是 fillerWords 里实测补的。第二句重述用「公司报销的」：「报销」也在 kindMarkers，但「公司」不在 fillerWords ⇒ 残余闸会判新话。", seed("滴滴", "45", "CNY"))

C("mt-zh-draft-ack-cascade", "zh", "gap", "heldout", "card:draft", [
    T("嗯", "fresh", "outOfScope", after="none"),
    T("改成 35", "fresh", "outOfScope", after="none"),
], "held-out。缺口的级联代价：草稿卡前一个「嗯」⇒ 空补丁 ⇒ fresh ⇒ 域外且清挂起；紧接着的「改成 35」已无卡可改 ⇒ 无域内词无币记号 ⇒ 也域外。", seed("星巴克", "32", "CNY"))

C("mt-zh-drop-newlog-in-draft", "zh", "drop", "dev", "card:draft", [
    T("昨天在全家花了 15 块", "fresh", "log", after="card:draft"),
    T("不要了", "dismiss", after="none"),
], "负例：草稿卡在场时一句带日期+金额的完整新账。补丁读出 day+amount 但残余「在全家花」⇒ 残余闸判新话 ⇒ 走路由（「花了」域内 + log 先验）。", seed("星巴克", "32", "CNY"))

C("mt-zh-drop-mixed-task", "zh", "gap", "dev", "card:draft", [
    T("改成 35，然后这个月花了多少", "fresh", "query", after="card:opaque"),
    T("那上个月呢", "fresh", "outOfScope", after="none"),
], "缺口：一句里夹着补丁和一个新任务。设计是一句一个意图：残余闸判新话 ⇒ 整句走路由（query 先验「多少」平局按表序赢），35 那半被丢。第二句是问答后的回指追问（「那上个月呢」），结果卡是哑卡、没有查询上下文 ⇒ 域外。", seed("星巴克", "32", "CNY"))

C("mt-zh-drop-newcategory", "zh", "drop", "dev", "card:draft", [
    T("新建一个分类叫咖啡", "fresh", "configure", "categoryCreate", after="card:config:categoryCreate"),
    T("不要了", "dismiss", after="none"),
], "ownTopics 的碑上写着「草稿卡在场时说『新建一个分类叫咖啡』会被读成给这一笔换分类」——逐字复现那句：分类「咖啡」在词表里，但残余「新建一个叫」过不了残余闸 ⇒ 空补丁 ⇒ fresh ⇒ 落 categoryCreate。这一段验的是那句「代价」今天是否真的发生。", seed("星巴克", "32", "CNY"))

C("mt-zh-undo-receipt-log", "zh", "undo", "dev", "card:receipt:ledgerEntryLog", [
    T("撤销", "undo(ledgerEntryLog)", after="card:opaque"),
    T("不要了", "dismiss", after="none"),
], "记一笔的回执（非注册表键 ledgerEntryLog）：「撤销」= 删掉那一笔，走 entryDelete 确认卡（哑卡，只认「不要了」）。")

C("mt-zh-undo-variants", "zh", "undo", "dev", "card:receipt:budgetSet", [
    T("撤销一下", "undo(budgetSet)", after=BCARD),
    T("不要了", "dismiss", after="none"),
], "回执上说「撤销一下」（比裸「撤销」更客气、更常见）。期望走撤销通道（反向预览卡 ⇒ card:config:budgetSet）。App 事实：undoPhrases 整句相等，「撤销一下」不在表里；「撤销」也不在域内表 ⇒ 会落 fresh→域外。")

C("mt-zh-undo-back", "zh", "undo", "dev", "card:receipt:budgetSet", [
    T("改回去", "undo(budgetSet)", after=BCARD),
    T("算了", "dismiss", after="none"),
], "「改回去」在 undoPhrases 里；对着已落库回执 ⇒ undo；App 侧 undo(record) 摆的是一张反向 proposal 卡（⚠️ 既有语料把撤销后的挂起写成 none，按 SmartSettingsView.undo(_:) 读应是 card:config:<key>），下一句「算了」撤那张卡。")

C("mt-zh-receipt-amend", "zh", "gap", "dev", "card:receipt:budgetSet", [
    T("改成 900", "fresh", "outOfScope", after="none"),
    T("把预算改成 900", "fresh", "configure", "budgetSet", after=BCARD),
], "在案裁定：回执身上没有一格值可改（只认撤销）。用户按完「应用」马上说「改成 900」——今天落 fresh，而这句无域内词无币记号 ⇒ 域外。带话题词重说一遍才是新提案。")

C("mt-zh-opaque-thanks", "zh", "gap", "heldout", "card:opaque", [
    T("谢谢", "fresh", "outOfScope", after="none"),
    T("那餐饮呢", "fresh", "outOfScope", after="none"),
], "held-out。查询结果卡后的两句自然话：致谢与回指追问。哑卡只认「不要了」；两句都无域内词 ⇒ 域外（缺口：致谢/追问没有落点）。")

C("mt-zh-drop-cancel-subscription", "zh", "drop", "heldout", BCARD, [
    T("取消订阅", "fresh", "configure", "recurringDelete", after="card:config:recurringDelete"),
    T("算了", "dismiss", after="none"),
], "held-out。预算卡在场时说「取消订阅」：「取消」不是整句相等的撤卡（那是「取消」单独一句），「订阅」是周期账话题 ⇒ 换话题作废。落点期望是删周期账（候选 [recurringAdd, recurringDelete] 交模型读方向）。")

C("mt-zh-slot-dismiss-colloq", "zh", "dismiss", "dev", SLOT, [
    T("不弄了", "dismiss", after="none"),
    T("把预算改成 3000", "fresh", "configure", "budgetSet", after=BCARD),
    T("不改了", "dismiss", after="none"),
], "追问态下的口语放弃「不弄了」；期望撤下追问。App 事实：不在 dismissPhrases ⇒ slot 态读不出数 ⇒ unresolved（再问一次）。")

# ======================================================================
# English（home = GBP）
# ======================================================================

C("mt-en-slot-bare", "en", "slot", "dev", "none", [
    T("can you change the budget", "fresh", "configure", "budgetSet", after=SLOT),
    T("1500", "slotValue(budgetAmount=1500)", after=BCARD),
    T("make it 1600", "cardValue(budgetSet.budgetAmount=1600)", after=BCARD),
], "Facade in British phrasing: no number ⇒ namedNoValue ⇒ slot; bare number fills it; 'make it 1600' on the card is an amendVerb ⇒ cardValue.")

C("mt-en-slot-words", "en", "gap", "dev", SLOT, [
    T("fifteen hundred", "unresolved(budgetAmount)", after=SLOT),
    T("1500", "slotValue(budgetAmount=1500)", after=BCARD),
], "Gap: number words. amountTokens is digit-only ⇒ nothing read ⇒ ask again (safe); digits land.")

C("mt-en-slot-quid", "en", "slot", "dev", SLOT, [
    T("1500 quid", "slotValue(budgetAmount=1500)", after=BCARD),
    T("never mind", "dismiss", after="none"),
], "'quid' is a currency marker: prior gives the <amount> sentinel (not a verb switch) and the residue gate clips it. 'never mind' normalises to the table entry.")

C("mt-en-slot-about", "en", "slot", "dev", SLOT, [
    T("about 1500", "slotValue(budgetAmount=1500)", after=BCARD),
    T("cancel", "dismiss", after="none"),
], "Hedged answer to 'how much?'. Expect the slot filled. App fact: 'about' is not a filler; the residue 'about' (after clipping the filler 'a'/'ab' fragments) still has letters ⇒ fresh ⇒ out of scope.")

C("mt-en-slot-lets-say", "en", "slot", "heldout", SLOT, [
    T("let's say 1500", "slotValue(budgetAmount=1500)", after=BCARD),
    T("cancel", "dismiss", after="none"),
], "held-out. Another natural hedge.")

C("mt-en-slot-pound-comma", "en", "slot", "dev", SLOT, [
    T("£1,500", "slotValue(budgetAmount=1,500)", after=BCARD),
    T("make it 1600", "cardValue(budgetSet.budgetAmount=1600)", after=BCARD),
], "UK users type thousands with a comma. At this layer the raw token '1,500' is passed through verbatim (the label prints it as typed). App fact worth a report line: CapabilityGuard.number → AmountFieldText.parse turns '1,500' into 1.5 ⇒ the card would read £1.50 (visible on the card, not silent, but wrong).")

C("mt-en-slot-k", "en", "gap", "dev", SLOT, [
    T("2k", "unresolved(budgetAmount)", after=SLOT),
    T("2000", "slotValue(budgetAmount=2000)", after=BCARD),
], "Gap: 'k' suffix. No parser anywhere reads 2k as 2000; the safe landing today would be 'ask again'. App fact: the regex reads the bare 2 ⇒ slotValue(2) ⇒ a wrong number on the card (visible, needs a tap, but the wrong direction).")

C("mt-en-slot-off-direction", "en", "drop", "dev", SLOT, [
    T("actually, no budget", "fresh", "configure", "budgetClear", after="card:config:budgetClear"),
    T("cancel that", "dismiss", after="none"),
], "Asked 'how much?', the user reverses direction. Expect the pending dropped and budgetClear proposed. App fact: same topic + same verb + no number ⇒ slot path lands unresolved.")

C("mt-en-slot-query-noun", "en", "drop", "dev", SLOT, [
    T("my spending this week", "fresh", "query", after="card:opaque"),
    T("no thanks", "dismiss", after="none"),
], "Noun-only query while the budget slot is pending. Expect topic switch → query. App fact: namesAnotherVerb reads only verbMarkers ('spend' is a domain word, not a marker) ⇒ unresolved; the route itself also needs the model.")

C("mt-en-slot-foreign-with-value", "en", "drop", "dev", SLOT, [
    T("1500, and switch the main currency to euros", "fresh", "configure", "homeCurrencySet", after="card:config:homeCurrencySet"),
    T("make it dollars", "cardNarrow(homeCurrencySet.homeCurrency)", value="USD", after="card:config:homeCurrencySet"),
], "Value plus a new task in one message: 'main currency' names a foreign topic ⇒ pending dropped, the 1500 is discarded by design (one layer, no stack). homeCurrencySet has no counterpart ⇒ zero-model pick; 'make it dollars' ⇒ narrow schema.")

C("mt-en-slot-range", "en", "slot", "dev", SLOT, [
    T("somewhere between 1200 and 1500", "unresolved(budgetAmount)", after=SLOT),
    T("1300", "slotValue(budgetAmount=1300)", after=BCARD),
], "Two numbers ⇒ neither is taken; the slot stays and the next single number lands.")

C("mt-en-slot-a-month", "en", "slot", "heldout", SLOT, [
    T("1500 a month", "slotValue(budgetAmount=1500)", after=BCARD),
    T("£1500 a month", "slotValue(budgetAmount=1500)", after=BCARD),
], "held-out. The unit phrase people add when answering a budget question.")

C("mt-en-slot-category-name", "en", "slot", "dev", "none", [
    T("add a category", "fresh", "configure", "categoryCreate", after="slot:categoryCreate.newCategoryName"),
    T("Pets", "slotNarrow(newCategoryName)", value="Pets", after="card:config:categoryCreate"),
    T("call it Pets and Vets", "cardNarrow(categoryCreate.newCategoryName)", value="Pets and Vets", after="card:config:categoryCreate"),
], "Free-text slot → narrow schema. Third turn renames on the card: expected another narrow hop; App fact (design): a card follow-up on a free-text field must carry an amendVerb and 'call it' is not one ⇒ fresh → out of scope.")

C("mt-en-slot-period", "en", "slot", "dev", "slot:monthPeriodSet.monthPeriodDay", [
    T("the 25th", "slotValue(monthPeriodDay=25)", after="card:config:monthPeriodSet"),
    T("make it the 1st", "cardValue(monthPeriodSet.monthPeriodDay=1)", after="card:config:monthPeriodSet"),
    T("cancel", "dismiss", after="none"),
], "Fixed-vocabulary day slot. 'the 25th' is the R-Q ordinal fix (25th clipped as one needle) ⇒ read in code. On the card 'make it the 1st' reads 1 in code (amendVerb + ordinal variant).")

C("mt-en-slot-period-from", "en", "slot", "dev", "slot:monthPeriodSet.monthPeriodDay", [
    T("from the 25th", "slotValue(monthPeriodDay=25)", after="card:config:monthPeriodSet"),
    T("starting on the 25th", "cardValue(monthPeriodSet.monthPeriodDay=25)", after="card:config:monthPeriodSet"),
], "How people actually answer 'which day does your period start?'. Expect the day read both times. App fact: 'from' / 'starting on' are not fillers ⇒ residue ⇒ fresh → out of scope (no domain word, no digit+currency).")

C("mt-en-card-amend-hedge", "en", "card", "dev", BCARD, [
    T("hmm, make it 1800 instead", "cardValue(budgetSet.budgetAmount=1800)", after=BCARD),
    T("no, 1900", "cardValue(budgetSet.budgetAmount=1900)", after=BCARD),
    T("forget it", "dismiss", after="none"),
], "Amending the same field twice. First carries amendVerbs ⇒ hedges are harmless. Second is the correction shape 'no, X': expected the same amend; App fact: 'no' is not a filler ⇒ residue ⇒ fresh → out of scope.")

C("mt-en-card-punct", "en", "dismiss", "dev", BCARD, [
    T("Never mind.", "dismiss", after="none"),
    T("set my budget to 1500", "fresh", "configure", "budgetSet", after=BCARD),
], "Sentence-final full stop (autocorrect adds it). Expect dismiss. App fact: whole-utterance equality after normalize, and normalize keeps punctuation ⇒ no match ⇒ fresh → out of scope.")

C("mt-en-card-dismiss-variants", "en", "dismiss", "dev", BCARD, [
    T("nah, leave it", "dismiss", after="none"),
    T("change my budget to 1400", "fresh", "configure", "budgetSet", after=BCARD),
    T("leave it", "dismiss", after="none"),
], "'leave it' is in the table; 'nah, leave it' is how people actually type it. Expect dismiss both times.")

C("mt-en-card-ack", "en", "gap", "dev", BCARD, [
    T("ok", "fresh", "outOfScope", after="none"),
    T("yes do it", "fresh", "outOfScope", after="none"),
], "Gap: acknowledgement / confirmation words on a confirmation card. Red line 12: they must never press Apply. Today: unreadable value ⇒ fresh ⇒ out of scope, pending cleared; 'yes do it' afterwards is out of scope too. Ideal: a zero-write nudge 'tap Apply on the card'.")

C("mt-en-card-grace", "en", "card", "dev", "card:config:appLockGrace", [
    T("make it 60", "cardValue(appLockGrace.graceSeconds=60)", after="card:config:appLockGrace"),
    T("make it 5 minutes", "cardNarrow(appLockGrace.graceSeconds)", value="300", after="card:config:appLockGrace"),
    T("immediately", "cardNarrow(appLockGrace.graceSeconds)", value="0", after="card:config:appLockGrace"),
], "Fixed set {0,60,300}. '60' read in code; '5 minutes' — the 5 is eaten by the 'minutes' quantifier ⇒ no token ⇒ amendVerb present ⇒ narrow schema → 300. 'immediately' alone: expected narrow → 0; design says a card follow-up without an amendVerb is a new topic ⇒ fresh → out of scope.")

C("mt-en-card-density", "en", "card", "dev", "card:config:rowDensitySet", [
    T("compact", "cardValue(rowDensitySet.rowDensity=compact)", after="card:config:rowDensitySet"),
    T("make it standard", "cardNarrow(rowDensitySet.rowDensity)", value="standard", after="card:config:rowDensitySet"),
    T("tighter please", "cardNarrow(rowDensitySet.rowDensity)", value="compact", after="card:config:rowDensitySet"),
], "Row density: a bare technical value is read in code (whole utterance == option); 'make it standard' ⇒ narrow; 'tighter please' has no amendVerb ⇒ design lands fresh → out of scope although 'tighter' is a rowDensitySet marker in the capability table.")

C("mt-en-card-language", "en", "card", "heldout", "card:config:appLanguageSet", [
    T("switch it to French", "cardNarrow(appLanguageSet.appLanguage)", value="fr", after="card:config:appLanguageSet"),
    T("change it to French", "cardNarrow(appLanguageSet.appLanguage)", value="fr", after="card:config:appLanguageSet"),
    T("cancel", "dismiss", after="none"),
], "held-out. Two amend phrasings on the language card.")

C("mt-en-card-currency-bare", "en", "gap", "dev", "card:config:homeCurrencySet", [
    T("EUR", "fresh", "outOfScope", after="none"),
    T("make it euros", "fresh", "outOfScope", after="none"),
    T("change my main currency to euros", "fresh", "configure", "homeCurrencySet", after="card:config:homeCurrencySet"),
], "Cost chain of an in-case ruling: a bare 'EUR' on the currency card has no amendVerb ⇒ fresh; routing sees no domain word and no digit ⇒ out of scope and the pending is cleared ⇒ the next 'make it euros' has no card left and is out of scope too. Only the topic-word sentence gets back (single candidate ⇒ zero model).")

C("mt-en-draft-merchant", "en", "draft", "dev", "card:draft", [
    T("the merchant is TfL", "draftPatch(merchant=<narrow>)", value="TfL", draft=dl("TfL", "2.8", "GBP"), after="card:draft"),
    T("it was yesterday", "draftPatch(day=daysAgo:1)", draft=dl("TfL", "2.8", "GBP", "daysAgo:1", True), after="card:draft"),
    T("change the category to transport", "draftPatch(category=Transport)", draft=dl("TfL", "2.8", "GBP", "daysAgo:1", True, "Transport"), after="card:draft"),
], "Three-field chain on one draft: merchant via the narrow schema, date and category in code ('transport' matches the vocabulary entry case-insensitively and the patch carries the stored spelling).", seed(None, "2.80", "GBP"))

C("mt-en-draft-make-it-pret", "en", "draft", "dev", "card:draft", [
    T("make it Pret", "draftPatch(merchant=<narrow>)", value="Pret", draft=dl("Pret", "4.5", "GBP"), after="card:draft"),
    T("the shop name is Pret", "draftPatch(merchant=<narrow>)", value="Pret", draft=dl("Pret", "4.5", "GBP"), after="card:draft"),
], "The brief's own example 'make it Pret'. Expect a merchant patch. App fact: the merchant field is exclusive on its markers (merchant / shop name / payee) — 'make it Pret' has none, no date, no number, no category ⇒ empty patch ⇒ fresh → out of scope. 'the shop name is Pret' hits the marker.", seed("Costa", "4.50", "GBP"))

C("mt-en-draft-correction", "en", "draft", "dev", "card:draft", [
    T("it's 23 not 32", "draftPatch(amount=23)", draft=dl("Tesco", "23", "GBP"), after="card:draft"),
    T("should be 23", "draftPatch(amount=23)", draft=dl("Tesco", "23", "GBP"), after="card:draft"),
], "Correction naming the old value: unambiguous to a human (32 is the draft's current amount). App fact: two amount tokens ⇒ neither taken ⇒ empty patch ⇒ out of scope. 'should be 23' is an amendVerb ⇒ lands.", seed("Tesco", "32", "GBP"))

C("mt-en-draft-repeat-amount", "en", "repeat", "heldout", "card:draft", [
    T("make it 35", "draftPatch(amount=35)", draft=dl("Tesco", "35", "GBP"), after="card:draft"),
    T("sorry, 36", "draftPatch(amount=36)", draft=dl("Tesco", "36", "GBP"), after="card:draft"),
    T("36 actually", "draftPatch(amount=36)", draft=dl("Tesco", "36", "GBP"), after="card:draft"),
], "held-out. Same field amended twice with British apologetic phrasing.", seed("Tesco", "32", "GBP"))

C("mt-en-draft-anaphora", "en", "anaphora", "dev", "card:draft", [
    T("that was yesterday", "draftPatch(day=daysAgo:1)", draft=dl("Boots", "9.99", "GBP", "daysAgo:1", True), after="card:draft"),
    T("that one should be 8.99", "draftPatch(amount=8.99)", draft=dl("Boots", "8.99", "GBP", "daysAgo:1", True), after="card:draft"),
    T("it should be 8.99", "draftPatch(amount=8.99)", draft=dl("Boots", "8.99", "GBP", "daysAgo:1", True), after="card:draft"),
], "Anaphora: 'that' and 'it' are fillers; 'that one' is not ('one' is deliberately absent — as a substring filler it would clip 'phone'/'money'). Expect all three to patch; App fact: turn 2 leaves 'one' ⇒ fresh → out of scope.", seed("Boots", "9.99", "GBP"))

C("mt-en-draft-category-colloq", "en", "draft", "dev", "card:draft", [
    T("it's transport", "draftPatch(category=Transport)", draft=dl("Uber", "12", "GBP", cat="Transport"), after="card:draft"),
    T("put it under Entertainment", "draftPatch(category=Entertainment)", draft=dl("Uber", "12", "GBP", cat="Entertainment"), after="card:draft"),
    T("category Entertainment", "draftPatch(category=Entertainment)", draft=dl("Uber", "12", "GBP", cat="Entertainment"), after="card:draft"),
], "Category change without the word 'category': \"it's transport\" survives the residue gate (it's is a filler); 'put it under X' leaves 'put'/'under' ⇒ fresh → out of scope; 'category X' lands.", seed("Uber", "12", "GBP"))

C("mt-en-draft-date-variants", "en", "draft", "dev", "card:draft", [
    T("two days ago", "draftPatch(day=daysAgo:2)", draft=dl("Greggs", "3.2", "GBP", "daysAgo:2", True), after="card:draft"),
    T("2 days ago", "draftPatch(day=daysAgo:2)", draft=dl("Greggs", "3.2", "GBP", "daysAgo:2", True), after="card:draft"),
    T("on Monday", "draftPatch(day=recentWeekday:2)", draft=dl("Greggs", "3.2", "GBP", "recentWeekday:2", True), after="card:draft"),
    T("it was last friday", "draftPatch(day=lastWeekday:6)", draft=dl("Greggs", "3.2", "GBP", "lastWeekday:6", True), after="card:draft"),
], "Relative-date follow-ups. 'two days ago' (word number) is a coverage gap (the N-days-ago regex is digit-only); '2 days ago' lands; 'on Monday' — 'on' is not a filler ⇒ residue ⇒ out of scope; 'it was last friday' lands as lastWeekday(6).", seed("Greggs", "3.20", "GBP"))

C("mt-en-draft-kind-expenses", "en", "draft", "dev", "card:draft", [
    T("it's on expenses", "draftPatch(kind=reimbursable)", draft=dl("Trainline", "45", "GBP", knd="reimbursable"), after="card:draft"),
    T("I can claim it back", "draftPatch(kind=reimbursable)", draft=dl("Trainline", "45", "GBP", knd="reimbursable"), after="card:draft"),
], "Kind via the code-side kindMarkers: 'on expenses' is a reimbursable phrase and the residue is just it's. 'I can claim it back' also hits ('claim it back') but 'I can' is not filler ⇒ residue ⇒ fresh; routing then has a domain word ('claim back') and no prior ⇒ model.", seed("Trainline", "45", "GBP"))

C("mt-en-draft-kind-topup", "en", "draft", "dev", "card:draft", [
    T("it was a top up", "draftPatch(kind=topUp)", draft=dl("Gym card", "50", "GBP", knd="topUp"), after="card:draft"),
    T("make it 60", "draftPatch(amount=60)", draft=dl("Gym card", "60", "GBP", knd="topUp"), after="card:draft"),
], "'top up' is a topUp phrase (word-boundary checked); the amount amend afterwards keeps the kind (patches only touch the fields they name).", seed("Gym card", "50", "GBP"))

C("mt-en-draft-ack-cascade", "en", "gap", "heldout", "card:draft", [
    T("ok", "fresh", "outOfScope", after="none"),
    T("make it 5", "fresh", "outOfScope", after="none"),
], "held-out. Cascade cost of the acknowledgement gap on a draft card.", seed("Costa", "4.50", "GBP"))

C("mt-en-drop-newlog-in-draft", "en", "drop", "dev", "card:draft", [
    T("paid 12 for lunch at Pret yesterday", "fresh", "log", after="card:draft"),
    T("cancel", "dismiss", after="none"),
], "Negative: a complete new expense (date + amount + verb) while a draft card is up. The patch reads day+amount but the residue is a sentence ⇒ new topic ⇒ log ('paid' is both a domain word and a log prior).", seed("Costa", "4.50", "GBP"))

C("mt-en-drop-mixed-task", "en", "gap", "dev", "card:draft", [
    T("make it 5 and how much have I spent this month", "fresh", "query", after="card:opaque"),
    T("and last month?", "fresh", "outOfScope", after="none"),
], "Gap: amend + new task in one message. One intent per utterance by design: the residue gate rejects the patch, the whole sentence routes as a query ('how much' is the longest prior) and the 5 is dropped. The anaphoric 'and last month?' after an answer card is out of scope (no query context carries over).", seed("Costa", "4.50", "GBP"))

C("mt-en-drop-newcategory", "en", "drop", "dev", "card:draft", [
    T("create a new category called Coffee", "fresh", "configure", "categoryCreate", after="card:config:categoryCreate"),
    T("cancel", "dismiss", after="none"),
], "Draft owns the category topic, so this is not a topic switch; but 'Coffee' is not a category in the vocabulary ⇒ empty patch ⇒ fresh ⇒ configure → categoryCreate (model between create/delete).", seed("Costa", "4.50", "GBP"))

C("mt-en-undo-receipt-log", "en", "undo", "dev", "card:receipt:ledgerEntryLog", [
    T("undo that", "undo(ledgerEntryLog)", after="card:opaque"),
    T("no thanks", "dismiss", after="none"),
], "Receipt of a logged entry: 'undo that' means delete it — the App shows an entryDelete confirmation card (opaque, dismiss only).")

C("mt-en-undo-variants", "en", "undo", "dev", "card:receipt:budgetSet", [
    T("undo that please", "undo(budgetSet)", after=BCARD),
    T("cancel", "dismiss", after="none"),
], "Polite undo on a receipt. Expect the undo channel (reverse preview card). App fact: undoPhrases are whole-utterance ('undo that' yes, 'undo that please' no) and 'undo' is deliberately not a domain word ⇒ fresh → out of scope.")

C("mt-en-undo-put-back", "en", "undo", "dev", "card:receipt:budgetSet", [
    T("put it back", "undo(budgetSet)", after=BCARD),
    T("leave it", "dismiss", after="none"),
], "'put it back' is in undoPhrases; the App answers with a reverse proposal card (card:config:budgetSet per SmartSettingsView.undo(_:)); 'leave it' dismisses it.")

C("mt-en-receipt-amend", "en", "gap", "dev", "card:receipt:budgetSet", [
    T("make it 1800", "fresh", "outOfScope", after="none"),
    T("set my budget to 1800", "fresh", "configure", "budgetSet", after=BCARD),
], "In-case ruling: a receipt has no editable value (undo only). Right after tapping Apply the user says 'make it 1800' ⇒ fresh; no domain word, no currency sign ⇒ out of scope. Restating with the topic word gets a new proposal.")

C("mt-en-opaque-thanks", "en", "gap", "heldout", "card:opaque", [
    T("thanks", "fresh", "outOfScope", after="none"),
    T("what about Tesco?", "fresh", "outOfScope", after="none"),
], "held-out. Thanks and an anaphoric follow-up after an answer card: opaque cards accept only dismissal and no query context is kept ⇒ both out of scope.")

C("mt-en-drop-cancel-subscription", "en", "drop", "heldout", BCARD, [
    T("cancel the subscription", "fresh", "configure", "recurringDelete", after="card:config:recurringDelete"),
    T("forget it", "dismiss", after="none"),
], "held-out. 'cancel' alone would dismiss the budget card; 'cancel the subscription' names the recurring topic ⇒ pending dropped ⇒ configure; expected capability recurringDelete (candidates [recurringAdd, recurringDelete] go to the model).")

C("mt-en-slot-cancel-it", "en", "dismiss", "dev", SLOT, [
    T("cancel it", "dismiss", after="none"),
    T("change my budget to 1400", "fresh", "configure", "budgetSet", after=BCARD),
    T("cancel", "dismiss", after="none"),
], "'cancel it' while the slot is pending. Expect dismiss. App fact: the table has 'cancel' and 'cancel that' but not 'cancel it' ⇒ slot path reads no number ⇒ unresolved (asks again).")

C("mt-zh-draft-weekday", "zh", "draft", "dev", "card:draft", [
    T("周五的", "draftPatch(day=recentWeekday:6)", draft=dl("全家", "15", "CNY", "recentWeekday:6", True), after="card:draft"),
    T("是上周三的", "draftPatch(day=lastWeekday:4)", draft=dl("全家", "15", "CNY", "lastWeekday:4", True), after="card:draft"),
], "星期两族：「周五的」（今天也算的最近周五）与「上周三的」（严格早于今天）。期望都只动日期格。App 事实：dayPrior 只把星期词换成空格，「上」这个前缀留在 remainder 里 ⇒ 残余闸看见「上」⇒ 判新话（与 mt-zh-draft-date-variants t2 同一病灶）。", seed("全家", "15", "CNY"))

C("mt-en-draft-weekday", "en", "draft", "dev", "card:draft", [
    T("friday", "draftPatch(day=recentWeekday:6)", draft=dl("Greggs", "3.2", "GBP", "recentWeekday:6", True), after="card:draft"),
    T("last friday", "draftPatch(day=lastWeekday:6)", draft=dl("Greggs", "3.2", "GBP", "lastWeekday:6", True), after="card:draft"),
], "Bare weekday vs 'last' + weekday. dayPrior replaces only the weekday word; the 'last' prefix stays in the remainder and is not a filler ⇒ residue ⇒ fresh → out of scope (same lesion as 'it was last friday').", seed("Greggs", "3.20", "GBP"))

C("mt-zh-slot-period-cong", "zh", "slot", "dev", "slot:monthPeriodSet.monthPeriodDay", [
    T("从 25 号开始", "slotNarrow(monthPeriodDay)", value="25", after="card:config:monthPeriodSet"),
    T("每月 15", "cardValue(monthPeriodSet.monthPeriodDay=15)", after="card:config:monthPeriodSet"),
], "「从 25 号开始」：25 后面的「号」是量词 ⇒ 代码不认 ⇒ 交 anyOf(1…28)，模型应选 25（slot 态词表格不过残余闸，「从…开始」无妨）。卡上「每月 15」：15 在词表里、代码读得出，但没有 amendVerb 且「每月」不是 filler ⇒ 残余闸判新话 ⇒ 域外。")

# ---- 两段 held-out（写完即封，⛔ 不对着结果调）
C("mt-zh-slot-yuan-tail", "zh", "slot", "heldout", SLOT, [
    T("3500元", "slotValue(budgetAmount=3500)", after=BCARD),
    T("改成 3000 元吧", "cardValue(budgetSet.budgetAmount=3000)", after=BCARD),
    T("不要了", "dismiss", after="none"),
], "held-out。「元」贴着数字的写法 + 卡上带语气词的改值。")

C("mt-zh-card-amend-then-topic", "zh", "card", "heldout", BCARD, [
    T("改成 3200", "cardValue(budgetSet.budgetAmount=3200)", after=BCARD),
    T("顺便把语言换成英文", "fresh", "configure", "appLanguageSet", after="card:config:appLanguageSet"),
    T("不用了", "dismiss", after="none"),
], "held-out。改完一格立刻换话题：「语言」是 appLanguage 话题词 ⇒ 预算卡作废 ⇒ 落语言能力（候选唯一 ⇒ 零模型）。")

# ======================================================================

corpus = {
    "_note": ("F8「多轮」审计语料（2026-09-05）。P10 格式：一条 case 是一段 2–4 句的对话，每句的裁定取决于上一句留下的挂起。"
              "kind：slot（补槽位）/ card（改确认卡一格）/ draft（改草稿一格）/ repeat（连续两次改同一格）/ anaphora（回指）/ "
              "dismiss（弃挂起短语）/ undo（撤销回执）/ drop（换话题弃挂起的负例）/ gap（今天没有落点、期望写的是今天的真实落点并在 note 里写「缺口」）。"
              "⚠️ 期望全部由读代码推出，代码侧自检（tools/threadcheck）预期会红的句子与病灶逐条写在 reports/multiturn.authoring.md。"
              "⚠️ pendingAfter 由语料声明：撤销回执之后按 SmartSettingsView.undo(_:) 读是一张反向 proposal 卡（card:config:<key>），"
              "与既有 thread-multiturn.json 写的 none 不同。⚠️ expectCapability 只用 Probes.threadCapabilityKeys 那 24 条里的键。"
              "全部合成句，零隐私（人名只用 Tom/小王一类，商户用连锁店名）。中英各半、非互译。held-out ≈ 20%，⛔ 不许对着调。"),
    "_vocabulary_note": ("分类词表 = 既有 P10 文件的九个 + 中英各七个播种分类 + 医疗/房租、Health/Rent（联合分布纪律：草稿分类补丁是纯代码 longestCategory，"
                         "只有 categoryDelete/ruleUpsert 一类 .runtime(.category) 的窄 schema 会看到它）；币种 = CNY/GBP/EUR/USD（zh 草稿种子一律 CNY，en 一律 GBP）。"),
    "today": TODAY,
    "vocabulary": {
        "category": ["餐饮", "交通", "购物", "日用", "娱乐", "咖啡", "账单", "订阅", "医疗", "房租",
                     "Dining", "Groceries", "Transport", "Shopping", "Entertainment", "Bills", "Subscriptions", "Health", "Rent"],
        "currency": ["CNY", "GBP", "EUR", "USD"],
    },
    "cases": CASES,
}

# ---- 自检：id 唯一、2–4 句、语言各半、heldout 比例
ids = [c["id"] for c in CASES]
assert len(ids) == len(set(ids)), "id 重复"
for c in CASES:
    assert 2 <= len(c["turns"]) <= 4, c["id"]
    for t in c["turns"]:
        assert "pendingAfter" in t, c["id"]
zh = [c for c in CASES if c["lang"] == "zh"]; en = [c for c in CASES if c["lang"] == "en"]
held = [c for c in CASES if c["split"] == "heldout"]
os.makedirs(os.path.dirname(os.path.abspath(OUT)), exist_ok=True)
with open(OUT, "w", encoding="utf-8") as f:
    json.dump(corpus, f, ensure_ascii=False, indent=2)
    f.write("\n")
print(f"wrote {os.path.abspath(OUT)}: cases={len(CASES)} zh={len(zh)} en={len(en)} heldout={len(held)} "
       f"({len(held)*100//len(CASES)}%) turns={sum(len(c['turns']) for c in CASES)}")
