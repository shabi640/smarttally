# AI 审计语料与量具 —— 怎么用（2026-09-06）

> 这一堆是 2026-09-05/06「AI 接口审计与修复」批的产物。**语料是长期资产**：以后改任何 AI 判据，
> 先拿它跑一遍，就知道改动把什么修好了、把什么弄坏了。
> ⚠️ **它为什么在仓里而不在 `scratchpad/`**：那个目录被清空过一次（记忆在案），而这批语料是要长期用的。
> 报告在 [`docs/ai-audit-2026-09-06.md`](../../../docs/ai-audit-2026-09-06.md) 与 `docs/ai-audit-2026-09-06/`；
> 实跑产物（trace JSONL，18MB）**刻意不进仓**（可重跑）—— 本轮那一份留在 `scratchpad/ai-audit-2026-09-05/traces/`。

## 三十秒上手

```bash
# 一句话：看它在链路里走到哪、每一格读成什么
scripts/ailab/trace/run.sh --text "我和李明洲在帝豪饭店吃了100，aa" --home CNY

# 一份语料：全量实跑（带模型）
scripts/ailab/trace/run.sh --file scripts/ailab/audit-corpus/log-social.zh.json --out /tmp/out.jsonl
python3 scripts/ailab/audit-corpus/grade.py /tmp/out.jsonl --fails-only

# 全部语料，串行跑（⚠️ 端侧模型串行化，⛔ 别并发多份）
scripts/ailab/audit-corpus/run_all.sh <仓库树> <输出目录>

# 只跑代码侧（域闸 / 先验 / 词表），秒级
scripts/ailab/trace/run.sh --file <语料> --no-model --out /tmp/out.nomodel.jsonl

# 两次跑批逐句比对（改判据之后必做：×away 是走反了的句子）
python3 scripts/ailab/audit-corpus/compare_nomodel.py <改前目录> <改后目录>
```

⚠️ **多轮那一份走另一条路**：`thread-multiturn.audit.json` 是 P10 的 `ThreadCorpus` 格式（一条 case 是一段
`turns[]`、没有顶层 `text`），`trace/run.sh --file` 对它解出 **0 句**，`run_all.sh` 已按 `thread-*` 跳过。
跑法（2026-10-19 订正，⛔ 不再盖写仓里的文件）：把 `scripts/ailab/corpus/` 整个复制到一个临时目录 `<副本>/corpus/`，把本文件拷成副本里的 `thread-multiturn.json`，再 `scripts/ailab/run.sh --only P10 --root <副本>`（run.sh 末行先传自己的 `--root`，后出现的那个覆盖它；报告模式不比 golden、不录 golden）。代码侧自检（零模型）的 `tools/threadcheck` 2026-12-05 删了（它要的 `scripts/ailab/Sources/Corpus.swift` 已经不在，跑不起来）。2026-10-19 在 AFM 3 上首跑：对话级 78/88、句级 200/207、弃挂起落点 46/49、单格窄抽取 19/25（`docs/validation/multiturn-audit-afm3-2026-10-19/`）。

## 语料清单（`corpus/`）

## 语料清单

| 文件 | 句数 | 量的是什么 |
|---|---|---|
| `log-basic.{zh,en}.json` | 101 / 102 | 记一笔的基础形状：商户+金额、金额写法、币种、相对日期、口语动词、错别字、emoji |
| `log-social.{zh,en}.json` | 88 / 86 | AA / 分摊 · 借出借入 · 人情 · 报销垫付 · 储值卡充值 · 存钱 · 次数（**你那句在这里**：`ls-zh-aa-bare-tail`）|
| `log-edge.{zh,en}.json` | 104 / 110 | 边界：备注 · 税务标 · 退款 · 收入 · 一句多笔 · 未来日期 · 周期账 · 量词 · 店名夹着币种词 · **店名夹着日期词**（`datetrap`，2026-09-20 新增 5 条：`ayer` ⊂ `Sayers`、`hier` ⊂ `cashier`、`hoy` ⊂ `Hoyts`、`yesterday` ⊂ `Yesterdays` —— 每条 `note` 里写着**修前实测值**） |
| `query.{zh,en}.json` | 109 / 119 | 查账：7 种聚合 × 16 档时段 × 7 维过滤 + 9 种在案拒绝 |
| `edit.{zh,en}.json` | 105 / 102 | 改账：批量七动作 + 单笔五动作 + 安全咽喉 |
| `configure.{zh,en}.json` | 167 / 160 | 改设置：52 条能力逐条（成对能力正反都有）+ 15 句「没有值的设置话」|
| `teach-oos.{zh,en}.json` | 170 / 182 | 问路（目录 50 条逐条）+ 域外哨兵 94 句 + 域内无动词线索 |
| `blind-user.{zh,en}.json` | 77 / 78 | ⭐ **盲写 · 永久 held-out**（2026-09-07 起）：最接近真实用户的唯一量具，⛔ 任何判据改动都不许读它的失败去推导，修完只看它涨不涨。原来那句：⭐ **盲写**：六个虚构用户（北京上班族 / 广州大学生 / 上海宝妈 / 伦敦留学生 / 曼彻斯特自雇 / 美国程序员），写它的 agent **被禁止读任何词表源码** —— 量的是真实用户被拦掉多少 |
| `blind-dev.{zh,en}.json` | 78 / 78 | ⭐ 第二轮盲写（2026-09-07，六个新人物：成都退休阿姨 / 深圳创业者 / 杭州新婚夫妻 / 爱丁堡护士 / 伯明翰出租车司机 / 多伦多留学生；禁读词表 / 既有语料 / 审计报告）。⭐ **2026-10-19 起退役成永久 held-out**（CO-4：10-13 那份新盲写 dev 上岗后按第 0 条退役；只改了 split 与文件头 today=2026-09-07 / home zh CNY · en GBP，句子与期望一字未动）。⛔ 从此不许对着它调 |
| `inventory.{zh,en}.json` | 138 / 143 | 功能盘点的触发句（每个动作至少一句） |
| `thread-multiturn.audit.json` | 88 段 207 句 | 多轮：补槽位 / 改草稿一格 / 弃挂起 / 撤销 / 回指（**P10 格式**，用 `scripts/ailab/run.sh --only P10` 跑） |
| `user-sentences.json` | 12 | 收官对照用的那十二句（含你的原话） |
| `inventory.determinism.json` · `inventory.extra.json` · `log-social.sentinels.json` | 6 / 6 / 22 | 三份小哨兵（同一句连跑判稳定性 · 盘点补漏 · 分摊域外哨兵） |
| `blind-dev-2026-10-13.{zh,en}.json` | 33 / 18 | ⭐ **第三轮盲写 dev**（2026-10-13，assistant-fixes-r2）：写手是端侧 AFM 3（全新 session，只给「人物 + 情景」），覆盖 B068 课时卡问路 / 开关、B094 带分摊说法的一笔、VR-11 不要存钱目标三族。⚠️ 写手与被测同一个模型家族。按第 0 条它上岗后 09-07 那份 `blind-dev.*` 退成 held-out —— 2026-10-19 已退（CO-4，见上一行） |
| `receipt-safety.dev.json` | 3 | U63 开发集（2026-10-02 `eca416e3`）：已有账本的商户词表通道（`vocabulary.merchant`）；不改 blind-user 与冻结的 edit 语料 |
| `p01-absdate.{zh,en,l10n}.json` | 40 / 40 / 32 | B070 · **P-01 绝对日期 dev**（2026-10-19 eval-bench 写，⚠️ 写的人读过词表）：记 / 查 / 改日期三条路 × 3月5日 · 3号 · 9/3 · 05/03 · March 5 · 3rd Sept · ISO · 带年 / 不带年 · 跨年 · 未来；today 逐句给（跨年锚点 2026-01-02）；`gold` = {intent, date, ambiguity, alt, form, amount}（grade.py 不读，`experiments/p01-p02/score.py` 读） |
| `p02-refund.{zh,en,l10n}.json` | 35 / 39 / 32 | B070 · **P-02 退款方向 dev**：退款口语 · 反面（不可退 / 退烧药 / 退房 / return ticket / got back home）· 无事 · 歧义探针（got 7 back in change 等）；`gold` = {direction, amount, currency} |
| `rentcmp.json` · `rentcmp-notemplate.json` | 40 · 40 | B070 · **对比改额 dev**：六语「模板名 + A 不是 B」，带 `vocabulary.template` / 同一句不带模板的对照；`gold` = {template, newAmount, oldAmount, scope} |
| `p01-absdate.heldout.{zh,en,l10n}` · `p02-refund.heldout.{zh,en,l10n}` · `rentcmp.heldout` · `rentcmp-notemplate.heldout` | 37/36/36 · 31/32/40 · 71 · 30 | ⭐ B070 三族**盲写 held-out**（2026-10-19，另起的盲写 agent 写，禁读词表 / 语料 / 报告；原件在 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/eval-bench/blind-heldout/`）。本目录只做格式包装：句子 / gold / note 与原件逐字相同，`expect` 按 gold 意图机械推出。⛔ 永久 held-out。数字与处置见 `docs/ai-eval-p01-p02-rentcmp-2026-10-18.md` |
| `assistant1-*.json`（43 份：`income.dev` · `edit-period.dev` · `qcat.{zh,en,fr,de,es,pt}` · `p6-direction.dev` · `p4-nav-grace.dev` · `latin-merchant.dev` · `unit-price.dev` · `config-veto.dev`；审查修补 +7 份 `fix-{income,veto,direction,grace,period,qcat,unitprice}.dev`；第三轮 +8 份 `r3-*`；第 4 轮 +3 份 `r4-*`；第 5 轮 +3 份 `r5-*`；第 6 轮 +2 份 `r6-*`；第 7 轮 +3 份 `r7-*`；第 8 轮 +4 份 `r8-*`） | 38 · 25 · 9/7/3/3/3/3 · 25 · 23 · 22 · 44 · 35；fix：31 · 42 · 26 · 21 · 50 · 22 · 25 | B097 · **AFM 3 第二轮调教八项的 dev 语料**（2026-10-19 round2 assistant-1 写，⚠️ 写的人读过词表 —— **不是盲写**）：收入句形状 · 改动词时段不支持 · 查询口语类目 · P6 方向词 · P4 宽限 / 相对月份 · P9 拉丁商户 · N-A10 单价写法 · 配置域 / 改动词否定；六语（fr / de / es / pt 共 98 句）；期望按设计落点写，today 2026-10-19；qcat 六份各带自己语言的播种分类词表。同日审查修补 +7 份 217 句（fr / de / es / pt 共 108 句；审查点名的每一族 + 同族变体 + 反向护栏，同样读过词表）。2026-10-20 第三轮审查修补 +8 份 `r3-{direction,grace,income,qcat,period,veto,unitprice,merchant}.dev`（28 · 20 · 24 · 21 · 26 · 61 · 24 · 22 = 226 句，六语，同样读过词表；期望按设计落点写，today 2026-10-20）。⭐ 同日第 4 轮修补：按「污染核查」从这几份里**删掉 27 句**（held-out 原句、近似改写与 held-out 句的四语译写 —— 清单在证据目录 README「第 4 轮修补」节的污染清单，⛔ 只量不调的句子不许躺在 dev 里），再 +3 份 `r4-{bill,rateunit,retract}.dev`（28 · 26 · 28 = 82 句，六语，同样读过词表：审查 major ① 账单 / 费用诱饵、⑦ 计价单位、⑧ 撤回 / 开玩笑 / 禁止的新说法与反向护栏）。⭐ 同日第 5 轮修补 +3 份 `r5-{retract,income-dative,budget-det}.dev`（37 · 21 · 20 = 78 句，六语，同样读过词表 —— 另起盲写 agent 机器到不了：审查 major ⑧ 再审的存疑尾片 / 词干撤回 / 威胁 / 评价句与反向护栏、major ① 再审的与格「付给我」+ 账单名词、blocker 的预算设值限定词必填）。⭐ 同日第 6 轮修补 +2 份 `r6-{income-clause,retract}.dev`（47 · 58 = 105 句，六语，同样读过词表 —— 另起盲写 agent 照旧机器到不了：审查第五轮 blocker 的「领工资之后付账单 / 买东西」与数在收入小句里 / 同位语的对照、major ⑧ 的撤回之后的时段 / 留到 X / 括号与星号里的玩笑 / 愚人节与反向护栏）；另把 `latin-merchant.dev` `a1-lm-fr-08`、`r3-merchant.dev` `a1r3-lm-fr-22`（B070 held-out `bh-p01-fr-01` 的近似改写）与 `r3-veto.dev` `a1r3-veto-zh-30`（整句包含 539 的 `cf-zh-currency-usd-sentinel`）换成自写句。⭐ 2026-10-21 第 7 轮修补 +3 份 `r7-{income-number,rateunit,retract}.dev`（35 · 36 · 42 = 113 句，六语，同样读过词表 —— 另起盲写 agent 照旧机器到不了：审查第六轮 blocker 的「领工资那个小句里带一个不是钱的数（时长 / 次数 / 件数 / 钟点 / 日号 / 年份 / 上门），钱在另一个小句里」与钱在收入小句里的对照、major ⑦ 的计价介词 × 计价单位（je Liter / den Kilometer / du kilomètre / au kilo / ao quilómetro / every mile / for each hour）与反向护栏、major ⑧ 的开玩笑同族（Witze / Scherze / Streich das / je te fais marcher / não ligues / no me hagas caso / ignore me）、撤回之后的口头语、以问号收尾的括号片与否定的两半之间夹副词 / 强调状语）。⭐ 2026-10-21 第 8 轮修补 +4 份 `r8-{xlang,retract,rateunit,bareq}.dev`（36 · 22 · 28 · 22 = 108 句，六语、每份都含 fr / de / es / pt，同样读过词表 —— 另起盲写 agent 照旧机器到不了：审查第七轮 major A 的跨语种动词词干（important / tired / quite / subscriptions / definitely / pushed / couple / lights）与同语种同形词（c'est important / es importante / é importante）⛔ 是第二条指令 / 改口、真第二条指令照旧；major B 的德语「大写 = 专名」⛔ 用在德语片上、auf den Arm nehmen / hochnehmen / veräppeln / je te mets en boîte / annule ce que je viens de dire；major C 的计价写法（l'heure / la journée / à hora / el día / den Tag / in der Stunde / für den Liter / pro Std. / x km / per hr / an hr / ph / per diem / per ltr）与冠词 + 时间在说哪天的反向护栏；minor D 的括号里只有问号）；另把 `r7-retract.dev` 的 `a1r7-retg-de-01`「Lösch das Budget, du Witzbold」期望由 configure 改 unclear（第 7 轮「不算撤回」靠的是把 Witzbold 当专名，被审查第七轮 major B 证伪）。证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/` |
| **合计** | **87 份 / 4238 条（展开成句 4357）** | held-out **1025 条 = 24.2%**（含 blind-user 155、blind-dev 156、B070 三族 313、多轮 17；2026-10-19 assistant-1 +13 份 240 条、审查修补 +7 份 217 条、2026-10-20 第三轮审查修补 +8 份 226 条、第 4 轮修补 −27 + 82 条、第 5 轮修补 +78 条、第 6 轮修补 +105 条、第 7 轮修补 +113 条、第 8 轮修补 +108 条，全是 dev） |

> 合计那一行 2026-10-19 重数（eval-bench：+16 份 B070 三族、blind-dev 退役进 held-out）；之前 2026-10-18 重数（逐份数 `cases`、多轮按 `turns` 展开、`split: heldout` 写在 case 上或 `expect` 里都算）。原写的「23 份 / 2255 条（展开成句 2374）/ held-out 432」截在 09-07 `blind-dev.*` 进来之前，表里 configure / log-social / teach-oos 三行也停在 10-13 之前（10-14 `342a262d` 加了 20 条 dev 句），这一次一起订正。
> ⚠️ 各批门里引的「2311 / 2331 句零模型」「held-out 539」是那一趟实跑的句数，跑哪几份由当趟命令决定（`run_all.sh` 只跳 `thread-*`）—— 与本表口径不同，⛔ 别拿来互相对账。
> ⭐ 2026-10-19 起的两个门用口径（eval-bench 单元立的，实跑为证）：
>  · **held-out 回放集 = 695 句**（10-02 那份 539 句子集逐句不变 + 退役的 blind-dev 156）：各文件 `split=heldout` 的 case + blind-user / blind-dev 全量；⛔ 不含 B070 三族那 313 句（另报）与多轮 17 段。改前改后逐句对照用它；退役后的首次带模型跑见 `round2-2026-10-18/eval-bench/heldout/`。
>  · **零模型全量回放 = 41 份 / 2993 句**（除 `thread-multiturn.audit` / `user-sentences` / `receipt-safety.dev` 之外全部）。历史：23 份 2311 句（10-13 前）→ 2331（10-14 +20）→ 25 份 2382（+51 句 10-13 盲写 dev）→ 41 份 2993（+611 句 B070 三族）。
>  · 2026-10-19 round2 assistant-1 再 +13 份 `assistant1-*`（240 句，全 dev）⇒ 全量回放 **54 份 / 3233 句**；同日审查修补再 +7 份 `assistant1-fix-*`（217 句，全 dev）⇒ **61 份 / 3450 句**；2026-10-20 第三轮审查修补再 +8 份 `assistant1-r3-*`（226 句，全 dev）⇒ **69 份 / 3676 句**；同日第 4 轮修补删 27 句（污染核查）、+3 份 `assistant1-r4-*`（82 句）⇒ **72 份 / 3731 句**；同日第 5 轮修补 +3 份 `assistant1-r5-*`（78 句）⇒ **75 份 / 3809 句**；同日第 6 轮修补 +2 份 `assistant1-r6-*`（105 句）⇒ **77 份 / 3914 句**；10-21 第 7 轮修补 +3 份 `assistant1-r7-*`（113 句）⇒ **80 份 / 4027 句**；同日第 8 轮修补 +4 份 `assistant1-r8-*`（108 句）⇒ **84 份 / 4135 句**。assistant-1 自己的门仍按 41 份 2993 句对拍（改前树没有这 43 份），这 40 份的改前改后另报（`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/` §3 / §6 与「审查修补」节）。

**每句的格式**（`expect` 里写了的键才判，`null` = 断言那一格为空）：

```json
{"id": "ls-zh-aa-bare-tail", "lang": "zh", "kind": "split", "split": "dev",
 "text": "我和小李在帝豪饭店吃了100，aa",
 "expect": {"route": "log", "draft": {"merchant": "帝豪饭店", "amount": "100", "shared": true}},
 "note": "用户原话的合成版；裸 aa 在句尾独立成词"}
```

`expect.route` ∈ `log / query / edit / configure / teach / outOfScope / unclear`；
第二跳按动词写 `draft` / `query` / `bulk` / `capability` + `delta` / `teach`。完整键表见 `docs/ai-audit-2026-09-06/BRIEF.md` §4。

## 纪律（下一轮照这个来）

0. ⭐⭐ **盲写的量具纪律**（2026-09-07 用户拍板「先提升 agent 盲写的成功率」；2026-10-19 CO-4 照这一条把 09-07 那份 `blind-dev.*` 退成了 held-out）：`blind-user.*` 永久 held-out；每轮让一个**新** agent 盲写一份 dev 集（`blind-dev.*`），禁读 `finance/Services/*Schema*.swift` / `AssistantRouter.swift` / `AssistantLexiconL10n.swift` / `CapabilityRegistry.swift` / `scripts/ailab/**` / `docs/ai-audit-*`；修法从 dev 集**按族推广**（⛔ 不是给那几句各加一个词），修完只看 held-out 涨不涨。跑 zh 语料记得 `--home CNY`。
1. **≈20% 标 `split: "heldout"`**：改判据时只看 `dev` 的失败，⛔ 不许对着 held-out 调、⛔ 不许把 heldout 改成 dev。本轮 P5 的 held-out 从 91.7% 涨到 95.2%，值钱就值钱在**判据没碰过它**。
2. **语料全部合成、零隐私**：人名只用 小王 / 老李 / 小张 / Tom / Anna / Sam。⛔ 别把真实账本抄进来。
3. **改了词表 / schema / prompt ⇒ 评测台全量 `--check`**（约束解码是联合分布，动一格全盘动）。
4. **期望写错也是一种发现**：判定要读 App 代码里的真实落点，⛔ 不是以语料为准；改期望要在 `note` 里写明原期望与为什么改。
5. **`scratchpad/` 已在 `.gitignore`**（`/scratchpad/*`，只有 `launch/` 下几份提审源文件例外；2026-10-19 订正 —— 原写的「未跟踪也未忽略」早已过期）：⛔ 照旧别 `git add -A`，提交一律 `git commit -o <路径>`。

## 目录

- 本目录：语料 `*.json` · `grade.py` 判分 · `compare_nomodel.py` 逐句比对 · `run_all.sh` 串行跑批
- 报告：`docs/ai-audit-2026-09-06.md`（收官）+ `docs/ai-audit-2026-09-06/`（功能盘点 · 改前改后 · 评测台差异 · 各路修复 · 语料设计）
- 工具：`scripts/ailab/trace/`（全程 trace）· `scripts/ailab/run.sh`（十探针评测台）
