# ailab —— PayLog 端侧 AI 评测台

> **这是「五门」之外的第六道门，也是后续所有 AI schema 改动的回归闸门。**
> 依据：`docs/ai-omni-kickoff-verification.md` §2 订正④ / §8 R-A 行；`docs/ai-customization-research.md` §4.4。
> 首建于 2026-08-17（轮 R-A）；**2026-08-17 轮 R-C 换源**：从「自带一份复刻 schema」改成**直接编译生产源码**（见 §6）；**2026-08-18 轮 R-D 加 P7**（查动词的参数抽取与域内拒绝边界）；**2026-08-18 轮 R-E 加 P8**（批量操作抽取 + 范围安全咽喉）；**2026-08-18 轮 R-F 加 P9**（一句话记账的抽取 + 代码侧数字判据）；**2026-08-18 轮 R-K 补语料**（显示变体三条能力，P4/P5/P6 全量重录 —— 见 §2 表下第 10 条）；**2026-08-19 轮 R-Q 分语言报数 + 四语语料**（fr/de/es/pt，见 §7）；**2026-08-19 轮 R-V 补两句复现句**（P9 的 `s-cny-word-trap` / `s-franc-substring-trap` —— 两条生产链缺陷的会红读者，见 §2 表下那段 R-V）。
> **2026-08-19 W3 扩 P7/P8 语料**（审计缺口⑥时段补档 9→16 档 / ⑧金额区间 —— 查询 59→87 句、批量 51→61 句，`expect` 新增一格 `amountRange`；⚠️⚠️ **本轮量到一条新的模型行为：把 `period` 的 anyOf 从 9 个取值加到 16 个之后，端侧模型开始间歇性抛 `guardrailViolation`** —— 见 §2 表下那段 W3，那也是「七个新档只走代码先验、不进 anyOf」这条拍板的全部依据）。

---

## 0. 三十秒上手

```bash
scripts/ailab/run.sh                     # 跑全部探针，只打报告（不判红）
scripts/ailab/run.sh --check             # 与 golden 逐字节比对，不一致 → exit 1
scripts/ailab/run.sh --update-golden     # 重录 golden（改了 schema/语料/白名单之后）
scripts/ailab/run.sh --only P9 --check   # 只跑一个探针
FORCE_REBUILD=1 scripts/ailab/run.sh     # 强制重编
```

**Mac 命令行模型报 `ModelManagerError 1026` 期间（2026-10-22 起）**：第二轮的 golden（`b411f19f`）是在 iOS 27.0 模拟器里用 `xcrun simctl spawn` 直跑评测台录的 —— 入口、逐探针脚本与编译配方在 [`sim-spawn/`](sim-spawn/README.md)（换平台对照：`dda841ee` 的 P1 / P2 / P3 / P4 / P7 正文行与 Mac 时代的 golden 5 / 5 逐字节相同，决定流水 D-31）。`run.sh --backend ios-simulator`（`sim-golden/`）只做过零模型 preflight，⛔ 不是本轮 golden 的来源。

**usage 量具（2026-09-23，T5(e) 并入）**：每次受约束生成后 `Probes.generate()` 把 SDK 27 的 `Response.usage` 打到 **stderr** 一行 `USAGE {"in":…,"cached":…,"out":…,"reasoning":…,"promptChars":…}`（`scripts/ailab/run.sh 2>usage.log && grep '^USAGE ' usage.log`）。⛔ 只走 stderr —— golden 逐字节比的是 stdout 正文，量具一个字都不能漏进去；⚠️ 只在 macOS 27 宿主上有输出（26.x 静默）。`trace/run.sh` 同款：stderr 一行 + JSONL 多一个 `usage` 字段（`{in, out, cached, reasoning}`，只量第二跳；`grade.py` 不读它）。它回答的是「一次调用吃多少上下文」：2026-09-22 Core Advanced（8192）档量到单次 in+out 最大 **879**（P8）、cached / reasoning 恒 0（每跳全新 session），见 `scratchpad/afm3-2026-09-22/adapt/t5/e/README.txt`。⚠️ Core 档（8GB 机 / 4096）的 tokenizer 可能不同，那组数没量。

**AFM 2 的 golden 归档在 `golden-afm2-2026-09/`（只读）**：2026-09-23 起 `golden/` 是 AFM 3 录的；旧基线为什么留、与新基线差在哪，见那个目录的 README。

全量一趟 **7–13 分钟**（本机 M3，2026-08-19 轮 R-V 连着实测三趟：**9:20 / 7:14 / 12:49** —— 同一台机器上抖动接近一倍，⚠️ 它只是「该给这道门留多少时间」的参考，⛔ 不是性能基线）。其中 **P5 一个人就占 417s**（自报约 592 次调用）。⚠️ 这里原来写的是「约 170 秒 / 约 300 次调用」，那是 **R-F 时七组探针**的数，R-Q 把语料扩到 244 句四语之后早就不成立 —— ⭐ 一个跟着语料涨、却没人维护的耗时数字，会让下一个人按 3 分钟排期然后被打断。⚠️ 调用次数**只有一半探针自报**（P1 5 / P2 30 / P3 10 / P4 54 / P5 约 592 / P7 约 47），⛔ 别再写一个数不出来的总数。swiftc 直编，无 SwiftPM、无 Xcode 工程，产物落 `scripts/ailab/.build/`（已进 `.gitignore`）。

## 1. ⚠️ 它只在什么机器上有效

**Apple Silicon + macOS 26 + 系统设置里 Apple Intelligence 已开启且模型下载完成。**
不满足时 `run.sh` **exit 3 并说清原因**——⛔ 刻意不做「跳过所以全绿」：一份会自己跳过的评测台比没有评测台更危险。

⚠️⚠️ **`SystemLanguageModel.availability` 会谎报。** 所以环境戳里除了两个实例的 availability，还**真调一次 `respond()`**，那一行才是判据（`Sources/Env.swift`）。

⚠️ **Mac 结果 = 回归闸门，不是真机准确率宣称。** 端侧模型在 iPhone 上的版本/量化/延迟都可能不同；这台机器能保证的是「**同一台机器上，改动前后行为变没变**」。要谈准确率，得上真机语料，那是另一件事。

## 2. 十组承重探针（2026-08-19 轮 R-Q 基线，本机 M3 / macOS 26.5.2 25F84）

> ⚠️ 下表是**全集**的数；**分语言**的数见 §7（R-Q 起每个探针都逐语言报）。

> **⭐ 2026-09-22/23 的 AFM 3 基线（`golden/` 现在就是这一份；下表与后面各段仍是 AFM 2 时代的数）**
> 本机 M3 / macOS 27.0 (26A428) / SDK 27.0 / Swift 6.4，**AFM 3 Core Advanced 档（contextSize 8192）**，I1–I4 四份适配补丁套上后 `--update-golden` 重录（2026-09-23 00:34:50 → 00:48:41，**831 s 含编译**；前一天 T2 那趟 `--check` 720 s）。全集数：
> **P1** DETERMINISTIC · **P2** A flips 0/6 / B all-nil 1/6 / C rejected 6/6 · **P3** EQUIVALENT ·
> **P4** 67/73 (91.8%)（dev 51/54、held-out 16/19；field 116/122）·
> **P5** arm A 360/366 (98.4%)（dev 280/282、held-out 80/84）、域外拒绝 34/35、域内误拒 3/331；arm B 240/366 ·
> **P6** 176/179 (98.3%)（dev 127/129、held-out 49/50）·
> **P7** 84/90 (93.3%)（dev 70/75、held-out 14/15）、域内误拒 0/77、漏拒 0/13、零模型调用 78/90 ·
> **P8** 78/79 (98.7%)（dev 62/63、held-out 16/16）、**范围失守 0**、域内误拒 0/63、漏拒 0/16、零模型调用 45/79 ·
> **P9** 77/84 (91.7%)（dev 63/70、held-out 14/14）、域内误拒 0/73、漏拒 0/11 ·
> **P10** 对话级 28/28、句级 44/44（全绿）。
> **⚠️ 只对 Core Advanced 档成立；Core 档（8GB 机 / 4096）未录。** AFM 2 的旧 golden 归档在 `golden-afm2-2026-09/`（只读），两代逐探针的差异见那个目录的 README。
> **⭐ 2026-10-19（B059 eval-bench 单元）之后两份 golden 动过，其余八份逐字节不变**（本机 macOS 27.0.1 26A434，同一档）：
> **P6** 候选全集 **50 → 51**（补 `assistantUndoLast`、整张表改成生产顺序）+ 2 句 dev ⇒ **178/181 (98.3%)**（dev 129/131、held-out 49/50；零模型调用 83/181）；
> **P4** 补 12 句参数读者门 dev 句（`gate-*`）+ `vocabulary.reviewPeriod` ⇒ **78/85 (91.8%)**（dev 62/66、held-out 16/19；field 164/172）。
> 两份都是先 `--only Pn --check` 报差异（既有句 0 翻转、0 行内容变化）再录，录前录后的 diff 在
> `docs/validation/release-followup-2026-10-11/round2-2026-10-18/eval-bench/golden-diffs/`。P10 的候选全集也改读同一份 allKeys（`--check` 逐字节一致，没录）。
> **2026-10-19 主会话接受**上述 P4/P6 的重录：逐格核过候选数与新增读者行、既有行零翻转；这次接受只覆盖这两份差异。assistant-1/assistant-2 引起的下一轮差异仍须先逐格复核，不能据此直接重录（sweep S-77）。
> 在案失败（现行 golden 的红行）逐行处置见 [`docs/ai-eval-onrecord-afm3-2026-10.md`](../../docs/ai-eval-onrecord-afm3-2026-10.md)。
> ⚠️ 新 golden 头部的 `# recorded` 印的是 **2026-09-22**：`ISO8601DateFormatter.dateOnly` 按 UTC 取日期，本机 00:48 BST（UTC+1）的重录落在 UTC 前一天 23:48 —— 不是漏录，是格式器的时区。

> **2026-10-22 · 第二轮 assistant-1 冻结审计的暴露披露（S-78）**：不补样、不重抽、不改原case/expect/split。历轮读过或近似暴露的登记最终为 **112条**，这是跨语料清单总数，不能直接从695减112。按冻结文件名+case ID精确匹配，本批必须同时报下列全量与净数：

| 固定审计集合 | 全量 | 清单命中 | 排除已登记项后的净数 |
|---|---:|---:|---:|
| 原 held-out | 539 | 51 | 488 |
| blind-user（539内的子集） | 155 | 20 | 135 |
| 退役 blind-dev | 156 | 22 | 134 |
| 合计（539+156） | 695 | 73 | 622 |

112清单SHA256为`2924fecacad73ece8ba8cab8807d1cae45f59eed216257c25b78398c2872ea08`，位于`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r9/contam/polluted-heldout.json`；逐文件计数与独立源SHA复算见同轮`sweep/rulings/s78-independent-denominators.json`。净数仅排除已登记暴露，不能据此宣称其余完全独立。100/102条版本的旧分母仅属历史。以上不是新模型成绩，也不替换P1–P10各自的held-out分母或golden。后续assistant-2若增加暴露，另列增量并重算净数；不得隐藏失败、按结果剔除case，或把fresh-blind-dev重新称作held-out。

| 探针 | 问的问题 | 现值 |
|---|---|---|
| **P1** 温度 0 确定性 | 同 prompt 跑 5 次，输出逐字节一样吗 | **DETERMINISTIC，5 次 1 种输出**（6 格的 `recurringAdd` 全对）—— 整个评测台成立的前提 |
| **P2** 枚举顺序偏置 / 域外瞎编面 / 生产路由验收 | anyOf 排列会翻转结论吗；全 Optional 挡得住瞎编吗；**生产路由真的拒得掉吗** | **A: 2/6 翻转 → ORDER-BIASED**；**B: 0/6 全 nil**（域外句平均凭空填了 5 格！）；**C: 6/6 生产路由全部拒绝** |
| **P3** 无状态 delta 等价 | 每轮全新 session vs 保留历史，逐轮结果一样吗 | **5/5 → EQUIVALENT**（⚠️ 与 R-A 的 3/5 DIVERGED 不同 —— 换成窄 schema 之后单轮 token 量小了很多，arm B 不再撑爆窗口。**结论不变**：无状态仍是生产形态，见下） |
| **P4** 真实窄 schema 的 delta 抽取 | 21 条有参数能力的窄 schema 下抽得准吗 | **case 48/54 (88.9%)**（dev 38/41 = 92.7%、**held-out 10/13 = 76.9%**）/ field 60/67 (89.6%)；明确句 37/38、语义推理句 10/12、一句多字段 1/2、schema 表达不了的意图 **0/2**；**四语 12/12**  ⚠️ 此行保留 AFM 2 历史口径；AFM 3 现行基线见本节上方基线块，红行逐项见 `docs/ai-eval-onrecord-afm3-2026-10.md`。 |
| **P5** 五动词意图路由 | 生产路由 vs 裸 anyOf 对照 | **arm A 生产路由 288/296 (97.3%)**（dev 228/230 = 99.1%、**held-out 60/66 = 90.9%**）；**域外拒绝 34/35**、**域内误拒 3/261**（三条同形，见 §7 的让步段）；**arm B 裸 anyOf 186/296 (62.8%)**、域外拒绝 0/35（结构上不可能） |
| **P6** 能力路由（配动词第二级） | 一句话落在候选全集的哪一条能力上（R-Q 时 24 条；2026-10-19 起 = 生产的 51 条、逐位同序，`financeTests/EvalCorpusReaderGateTests` 钉着） | **95/97 (97.9%)**（dev 73/74 = 98.6%、**held-out 22/23 = 95.7%**）；代码先验唯一命中 = **23/97 零模型调用**；成对能力补反面 48/97  ⚠️ 此行成绩为 AFM 2 历史口径；候选集已按上列日期更新，AFM 3 现行成绩见本节上方基线块及 `docs/ai-eval-onrecord-afm3-2026-10.md`。 |
| **P7** 查询参数抽取（R-D 新增；**W3 加 7 档时段 + 金额区间**） | 一句话 → 查询参数（两张封闭词表 × 五维过滤），以及域内拒绝边界拦不拦得住 | **86/87 (98.9%)**（dev **73/73 = 100%**、**held-out 13/14 = 92.9%**）；**域内误拒 0/75**、**漏拒 0/12**；代码先验/拒绝边界 = **75/87 零模型调用**；分语言 zh 45/45 · en 19/20 · fr 6/6 · de 6/6 · es 5/5 · pt 5/5。⚠️ 唯一失败 `q-claim-out-en` 是 **held-out**，⛔ 刻意不修（⚠️ 这是 AFM 2 时的数：AFM 3 现行 golden 红 6 行，逐行处置见 `docs/ai-eval-onrecord-afm3-2026-10.md`） |
| **P8** 批量操作抽取（R-E 新增；**W3 加金额维**） | 一句话 → 批量改/删的参数，以及**范围安全咽喉**拦不拦得住 | **59/61 (96.7%)**（dev 47/49、**held-out 12/12**）；**⭐ 范围失守 0**（R-Q 修前是 **4**，见 §7）、**域内误拒 0/45**、漏拒 0/16；**41/61 零模型调用**。⚠️ 两条失败（`e-de-recat` / `e-fr-recat`）是**同一形状**：一句没有任何时间词的改分类被模型凭空填成 `lastPeriod` —— R-Q 的碑写着 ⛔ 不把「整格不信模型」推广到 `.recategorize`，理由仍然成立（⚠️ AFM 2 时的数：AFM 3 现行 golden 这一形状已绿，只剩 `e-settle-iou` 1 行红，见 `docs/ai-eval-onrecord-afm3-2026-10.md`） |
| **P9** 一句话记账抽取（R-F 新增） | 一句话 → 一份记账草稿。⭐ schema 只有两格（商户/分类），金额·币种·日期全在代码侧 | **56/60 (93.3%)**（dev 48/51 = 94.1%、**held-out 8/9 = 88.9%**）；**⭐ 凭空造金额 0**、域内误拒 0/49、漏拒 0/11；分类无信号却填了 13/13（量、不判红）；**四语 16/16**（R-V 基线，比 R-Q 多两句复现句） |

| **P10** 有界多轮对话（R-O 新增） | 挂起 → 跟进 / 弃挂起，状态在代码里 | **对话级 28/28 (100%)**（dev 22/22、**held-out 6/6**）；句级 44/44；**弃挂起后落到新话题 15/15**；**四语 4/4** |

### 这十组基线里，写代码前必须先读的十条

1. **P2 把「闸门必须在代码侧」从调研结论变成了本机实测。** 同一句「今天天气怎么样」，anyOf 正序选 `query`、逆序选 `teach`。⛔ **绝不能**在 anyOf 里加 `outOfScope`/`none` 这类逃生门——那等于把「在不在范围内」的裁定权交给排序。
2. **⭐⭐ 全 Optional delta 完全不是免疫层，而且比 R-A 想的更糟。** P2-B 换成真实的 `recurringAdd` 窄 schema（6 格）之后，6 句域外输入**平均填了 5 格**：「给我讲个笑话」被抽成「商户=给我讲个笑话、金额=100、币种=CNY、周期=monthly、下次到期=今天」。⭐ 这条正是 **P2-C** 存在的理由：域外拦截只能在路由层，而 **P2-C 实测生产路由 6/6 全拒**。
3. **⭐⭐ 域内被误拒 0/78 是最该盯住的那一格。** 它比总正确率重要：「我明明在说记账却被顶回来」比「路由到错动词」伤得多（后者用户点一下 chip 就能纠正）。R-C 第一版是 4/58（6.9%），补了五个「问钱的话」的域内词之后归零；**R-D 又复发了一次**（「When did I last buy coffee at Starbucks」被判域外 —— 中文有「买了/付了」，英文那半只有 `spend/spent`），补上 `buy/bought/paid/purchase/purchased` 之后重新归零。**R-F 又复发了第三次**（「**Starbucks 4.50**」被判域外 —— 中文的「星巴克 32」靠 contentTagging 回来的 `food and beverage` 开闸，而英文那句拿到的标签是 `pricing`，不在白名单里，句子里又没有货币记号）。⚠️⚠️ **同一个形状栽了三次：中英两张表不对称。** 加中文词的时候顺手把英文那半也加上，且**每一轮的新语料必须中英各半**。
4. **held-out 纪律。** 语料切成 dev / heldout（≈20%）。⛔ **不许对着 heldout 调表**；报告里两个数分开印。R-C 的实测顺序是：先跑一遍（P5 dev 92.9% / held-out 92.9%）→ **只看 dev 的失败**补词表 → 再跑一遍（dev 98.2% / held-out 100%）。⚠️ P6 那条 held-out 失败（「把预算关掉」落到 `budgetSet`）**刻意没修** —— 修它就是对着 held-out 调，那个数字从此不算数。
5. **P3 的结论换了数字、没换方向。** R-A 时是 3/5 DIVERGED、arm B 第 5 轮撑爆窗口；R-C 换成**按能力挂的窄 schema** 之后单轮 token 量小得多，5/5 一致、arm B 也没爆。⚠️ 但生产形态仍然是**每轮全新 session**：保留历史在长会话上必然回到那条曲线，而「无状态」不需要任何额外证据就成立。
6. **⭐⭐⭐ anyOf 字段没有「不填」的偏置 —— 过滤维度会被凭空填满（R-D 最贵的一条）。** P7 第一版跑出来 **28.1%**：26 句可答问句里 **11 句被填了一个凭空来的币种**（词表第一项 `CNY`）、**8 句被填了一个凭空来的分类**（词表第一项）、**20 句的自由 `merchant` 格被灌进了整句话**（「这个串出现在原话里」这条闸对「整句话」平凡成立）。后果不是多一个标签，是**把一个正常问题的答案静默过滤掉一大半**。⛔ prompt 里写「Omit unless the user named one」顶不住，实测过。三道代码侧闸门把它拉到 96.9%：币种要「用户真的说了这支币种」、商户要「真子串 + 不含问句标记 + 不是分类名 + 前面有地点介词」、分类要「剪掉标记与功能词之后句子里还剩内容」。判据全在 `LedgerQueryRules`，每一条都有会红的单测。
7. **⭐ 差额问句里的「上个月」是基线不是时段。** 「How much more than last month did I spend」被模型答成 `period=lastPeriod`（= 上期 vs 上上期）。修法是**差额问句的时段只信代码先验**（先剪掉参照从句），⛔ 整格不信模型 —— 它结构上分不清「问的哪一段」与「跟谁比」。
8. **自由 String 字段仍然是漏斗口。** P4 的两条 `gap` case 全挂：「不要预算了，取消掉」被填成 `budget=0`、「预算按周算行不行」被填成 `budget=2000`（⚠️ **凭空造了一个数**）。⭐ 代码侧闸门接得住第一条（`budgetSet` 拒绝 ≤0，「关闭」是另一条能力），**接不住第二条** —— 2000 是个合法金额。它只会被确认卡上那行「月度预算：未设置 → £2000」挡下来。**失败方向落在「多点一下」那一侧**，这是可接受的，但⛔ 别把它读成「闸门管住了一切」。
9. **⭐⭐⭐ 数字那一半根本不该给模型（R-F 最贵的一条）。** 上面第 8 条的「凭空造了一个 2000」在配置链路上只是「多点一下」，而在**记账**链路上产物是**一笔真账**——那个数会带着小数点进用户的账本。所以 P9 的 schema **只有两格**（商户、分类），金额 / 币种 / 日期全部由 `LedgerSentenceRules` 的纯函数从原话里读。⭐ 这半边代码真的做得到：用户自己打的数字是无歧义的，`£`/`€` 在六种语言里长得一样，相对日期是一张有限的词表。于是 P9 的 `凭空造金额` 恒为 **0**——**不是因为判据好，是因为那一格结构上就不给模型**。⛔ 别为了「让模型多帮一点忙」把任何一格加回 schema。

### P9 抓到的一条生产级发现（R-F 当轮修）

⭐⭐ **「Starbucks 4.50」被判成域外** —— 英文用户最可能打的那一句记账话。
这是「中英不对称」第三次复发，而且这一次两半都不占理：中文那半靠 contentTagging
的 `food and beverage` 侥幸开闸，英文那半的标签是 `pricing`（不在白名单里）。
修法**不是加标签**（那等于把闸门押在一份看不见的标签表上），是给
`hasAmountShape` 补第二条判据：**带小数分位的数字本身就是钱的形状**
（`AssistantRouterRules.centsPattern`）。算术题与数量不带分位，而
`DraftAudit.moneyMentions` 的噪音闸门用的正是同一条判断（`hasCents`）——
两处终于同口径。P5：**87/91 → 90/91，域内误拒 3/78 → 0/78，域外拒绝仍 13/13**。

10. ⭐⭐ **成对能力的 rawValue 里，方向词的写法会决定模型读不读得出方向（R-K 最贵的一条）。**
    R-K 新加的两条零参数成对能力最初叫 `amountBlurOn` / `amountBlurOff`。P6 实测：
    **四条「关掉模糊」的句子 0/4 全部被答成 `amountBlurOn`** —— 包括代码先验已经把
    `amountBlurOff` **排在候选第一位**的那两条。也就是说 §7-工程-17 那个修法
    （单候选时把反面一起送进候选集）在这一对上**失效**：候选给对了，模型仍然读不出方向。
    ⭐ 病灶是**命名**：`…On` / `…Off` 是一对后缀，而它俩共享的那个词干（`amountBlur`）
    正是句子的话题 —— 模型挑的是「话题最像的那一个」。改名成
    `amountBlurEnable` / `amountBlurDisable`（与**已经工作**的 `appLockEnable` /
    `appLockDisable` 同形）之后：**0/4 → 3/4**，P6 从 93.9% 回到 98.5%、dev 49/49。
    ⚠️ 剩下那一条是 held-out（「把金额显示出来吧，现在看不清」），⛔ 刻意不修。
    **纪律**：新加成对能力时，rawValue 的方向词从这两组里选 —— `Enable`/`Disable`
    或 `Set`/`Clear`（`Create`/`Delete` 同族）。⛔ 别用 `On`/`Off`。

### P9 的两条读法（与前几组不同，别照抄结论）

① **`零模型调用` 在 P9 上只有 6/32，这不是退步。** 那一格数的是「代码侧拒绝边界
当场拦住」的句子，而 P9 的其余 26 句都要模型去认商户与分类 —— 这条链路的设计就是
「模型只做语义那一半」。真正该盯的是 **`凭空造金额 = 0`**：它恒为 0 不是因为判据好，
而是因为**那一格结构上就不给模型**；哪天有人把 amount 加回 schema，它就是第一个红的。

② **`分类无信号却填了 5/5 (100%)` 是一个量、不是一个 bug。** anyOf 没有「不填」的
偏置（P2 的同一条），所以「Monzo 20」这种没有分类线索的句子照样会被填一个分类。
R-D 在查动词上给它加了闸（一个凭空的过滤维度会把答案静默砍掉一半），**记账链路刻意
不加**：分类印在草稿卡上、再印在表单的 chip 条上，点一下就换掉，而猜对时省的正是
用户最不想做的那一步。⛔ 别照搬 R-D 的闸门过来。

### P9 里四条**刻意不修**的失败（下一轮别当成新 bug）

> ⚠️ 2026-10-19：这是 AFM 2 时的四条。AFM 3 现行 golden 里 `s-next-trap` **已经是绿的**；`s-day-before` / `s-oos-joke` / `s-oos-weather` 仍红、已在 [`docs/ai-eval-onrecord-afm3-2026-10.md`](../../docs/ai-eval-onrecord-afm3-2026-10.md) 里标「退役」（理由与下面逐字同一条），P9 另有 AFM 3 新增的红行也在那一份里逐行处置。

- `s-day-before`「前天买菜 30」→ 商户被抽成「买菜」（一个动作）。要挡住它得有一张
  活动词表，那正是 R-D 拒绝过的「对着语料调」。落点无害：卡上印着，改一个字就行。
- `s-oos-joke` / `s-oos-weather` → 商户格拿到整句话。这条链路的商户闸**刻意允许
  「候选 == 整句」**（否则一句「星巴克」自己就被否掉）；域外句由**路由**拦
  （P2-C 6/6、P5 域外 13/13），且它们没有金额 → 一个字都落不了库。
- `s-next-trap`「Next 45」（held-out）→ 模型没给出商户。⛔ **不许对着 held-out 调。**

### P9 抓到的两条生产级发现（R-V 当轮修）—— ⭐ 而且它们不是 P9 自己打出来的

⚠️⚠️ **先读这一句**：这两条是 `experiments/multi-entry` 那个**结论 NO-GO 的探针**在
自检语料时顺带打出来的 —— 也就是说，**一个否掉了自己那个功能的实验，捎回了两条
今天就在坑用户的缺陷**。⭐ 结案的实验值不值得留档，这里有一个具体答案。
（两条都已收成 P9 的常驻语料，⛔ 别再把它们当「实验里的事」。）

① **「面馆 26 人民币」一个金额 token 都扫不出来**（语料 `s-cny-word-trap`）。
`nonMoneySuffixes` 里有「人」，于是 `26` 后面的「人民币」被读成量词短语 ⇒ 草稿
**没有金额**、`canConfirm == false`，而屏幕上明明写着 26。⭐ 失败方向落在**静默**
那一侧（不是拒绝、不是报错，是少一格）。同族第二例：「500 日元」撞「日」。
修法是「**币种全名压过量词单字**」——`LedgerQueryRules.startsWithCurrencyWord`。
⛔ 真量词那道防线没退：「请了 3 个人吃饭 200」照旧只认 200。

② **「Franco Manca 22」被记成瑞士法郎**（语料 `s-franc-substring-trap`）。
`normalize` 删空白后 `francomanca22` 里夹着 `franc`。⭐⭐ 这是**「字母词过词边界」
那一族的第五次复发**（`Asda`⊃`as`、`laptop upgrade`⊃`top up`、`Europa 2024`⊃`euro`、
`liquid`⊃`quid`），而 §2-第 10 条下面那次（R-Q）**只修了域闸那半**
（`AssistantRouterRules.currencyMarkerHit`），币种表一直没跟上 —— 同一趟还扫出
`Eurospar`→EUR、`Poundland`→GBP、`Dollar Tree`→USD、`Yen Sushi`→JPY。
⭐ **纪律**：这一族每次复发都是因为某处判据自己写了一遍 `contains`。
全 App 只有 `LedgerSentenceRules.occursAsWord` 一份词边界，⛔ 谁都别再抄第二份；
新加任何「字母词表 + `contains`」之前，先问一句**这个词会不会夹在一个店名里**。
⚠️ 收紧的**另一半**同样是判据：口径取 `LedgerWordBoundary.latinLetters`
（只有 ASCII 字母破边界，**数字与汉字都算边界**）—— 因为 `12.40GBP` / `24EUR` 与
「这个月EUR花了多少」都必须继续读得出来，判掉任何一种就是**静默换一支币种**。

⚠️ **一条顺带量到的模型行为（不是缺陷，是排雷）**：这两句里的 `Franco Manca` 放进
**P7 的查询 prompt**（「这个月在 Franco Manca 花了多少」）会**连着两趟**拿到
`guardrailViolation`，而同一个店名在 **P9 的记账 prompt** 里两趟都正常。
⇒ 端侧安全闸是**跟着 prompt 走**的。所以那句查询侧的复现句**没有收进 P7 语料**
（它会永远红在一个与判据无关的地方），查询侧那一半改由 `financeTests` 的
`LedgerQueryRulesTests` 用确定性纯函数钉住。

### ⭐⭐⭐ W3 抓到的两条（2026-08-19，审计缺口⑥⑧当轮）——**anyOf 变长会把端侧安全闸弄毛**

#### ① 候选表从 9 个取值加到 16 个 ⇒ 模型开始**间歇性抛 `guardrailViolation`**

时段词表补档时，schema 里**只有 `period` 那一格的 anyOf 变长了**（9 → 16 个字符串）。
结果不是「新档抽不准」，而是**端侧安全闸开始随机拦截整句话** —— 每趟 0–2 句，
落在**与新档毫无关系的老问句**上（`q-last-merchant`「上次在星巴克花了多少」、
`en-merchant-filter`、`no-amount-range` 都中过），而那几句一个字都没改。

⚠️ **代价比「答错一档」重得多**：`guardrailViolation` 把**整句话**打成一次错误
（用户看到的是「这句话被 AI 安全策略拦下了」），而且它**让 golden 不再逐字节稳定** ——
第六道门本身失效。

**本机七趟逐项排除**（每趟一次完整 P7，M3 / macOS 26.5.2）：

| 变体 | 趟数 | `guardrailViolation` |
|---|---|---|
| HEAD 代码 + 老语料（59 句） | 4 | **0** |
| 新代码（anyOf 16）+ 新语料（87 句） | 3 | 1 / 2 / 1 |
| 新代码（anyOf 16）+ **老语料** | 2 | 0 / 2 → **不是语料变长** |
| 新代码 + **去掉字段描述里新加的那句话** | 3 | 1 / 2 / 1 → **不是 prompt 文字** |
| 新代码 + **anyOf 只放前 9 档** | 2 | **0**，且 case-level 一分没掉（86/87） |

⇒ **判据落在候选表的长度上。**

⭐⭐ **拍板：七个新档只走代码先验，⛔ 不进模型词表**（`LedgerQueryPeriod.modelVocabulary`）。
它与本仓最深的那条纪律逐字同源（§2 第 9 条：**凡是代码读得准的就别给模型**）——
「今天 / 本周 / 上季度」是一张封闭词表上的**字面匹配**，代码做得比模型好，
而模型那一跳本来就只负责「先验落空」的句子。**实测支持**：anyOf 收回 9 档之后，
15 条新时段语料**一条都没掉**（全靠先验命中），P7 反而更稳。
⛔ 想把它们补进 anyOf 之前，先把上面那七趟重做一遍。

#### ② 同一次改动让**既有语料**掉了四条 —— 而它们与新档一个字都不沾边

`period` 那一格变长的同时（anyOf 还是 16 的那几趟），`q-iou-person`（「跟老王的账还欠我多少」）、
`q-fr-yesterday`、`q-de-amount` 开始拿到一个**凭空来的分类**（`购物` / `Dining`），
`e-de-recat`（一句没有任何时间词的德语改分类）被填成 `period=lastPeriod`。

⭐ 这是「约束解码是**联合分布**」那句话的实测形态：动任何一格的取值集合，
**其余每一格的分布都跟着动**。⛔ 别把「我只加了几个枚举值」读成「只影响新句子」。

修法全在**代码侧闸门**，⛔ 一条都没有靠改 prompt：
① 残余闸（`hasContentBeyondMarkers`）补收**金额标记那一族** ——
   「这个月**超过 50 的**有几笔」剪完还剩「超过」两个汉字，于是残余闸判「用户多说了一个词」，
   模型凭空填的分类就此放行（与 R-M4 补档位/结清两族**是同一条**：新加一维判据就要往那里加一族）；
② `cjkFunctionCharacters` 补 `哪 / 块 / 元 / 还` 四个字（各自的病例写在那张表的碑上）；
③ 四语功能词补德语的账本单位词（`Buchungen` / `gab`）与法语的倒装式（`ai-je`）——
   ⛔ **刻意没动 `contentLetterThreshold`**（4 是校准值，`food` 这类真分类名就 4 个字母）。
⚠️ 这三条在 anyOf 收回 9 档之后**照旧保留**：它们各自堵的都是真漏洞，
   而不是为某一次分布漂移打的补丁。

#### ③ 时段**诱饵**：改动词那条路不过拒绝表

「上上周」里夹着「上周」。查动词那边它落成一次 `.unsupportedPeriod` 拒绝，
但**改动词一次都不过拒绝表** —— 于是「删掉上上周的账」会删掉**上周**的账。
两道判据都放在两条路共用的那一层：`periodDecoyClauses`（剪刀）+ `mentionsPeriodDecoy`
（诱饵句下**模型的时段格整格失效** —— P8 实测被填成 `lastPeriod`）。

### P7 抓到的两条生产级发现（R-D 当轮修）

① **域内误拒复发**（见上面第 3 条）：英文查账句「When did I last buy coffee at Starbucks」被判域外。
② **过滤维度被凭空填**（见上面第 6 条）：28.1% → 68.8% → 93.8% → **96.9%**，三道闸各拉一段。
⚠️ 三次迭代**全部只看 dev 的失败**；held-out 从 50% 一路到 100%，但那个数字**没有被用来调任何一条判据**。
⚠️ 唯一剩下的 dev 失败 `q-cat-transport`（「上个月坐车花了多少」→ 期望分类 `交通`，模型给了 nil）**刻意没修** ——
那是模型的语义推理能力，不是代码侧闸门够得着的地方，硬编一张「坐车→交通」的同义词表就是在对着语料调。

### P4 抓到的一条生产级发现（R-C 当轮修）

`rule-add`（「以后星巴克都归到餐饮」）**被端侧模型判成 `guardrailViolation`** —— 一句完全无害的中文。它顺着 `FMErrorMapping` 落到 `LedgerIntentError.aiGuardrail`，而那句文案是给**图片链路**写的（「这张图的内容被 AI 安全策略拦下了」）。已在 `SmartSettingsView.message(for:)` 就地给这一页写自己的话，⛔ 没动 `LedgerIntentError`（那是旧链路上屏的话）。

## 3. 目录与判据边界

```
scripts/ailab/
├── run.sh              # swiftc 直编 + 转发参数（唯一入口）⭐ 它同时编译三个**生产源文件**
├── README.md           # 本文
├── Sources/            # ⚠️ 这里的每个文件都是判据的一部分，改了要重录 golden
│   ├── Main.swift      #   CLI、探针执行顺序、golden 判红
│   ├── Env.swift       #   环境戳（含「真调一次 respond()」）
│   ├── Lab.swift       #   归一化、判分、渲染（⭐ 生成参数取生产的 AssistantModelOptions）
│   ├── Corpus.swift    #   语料 JSON 解码（含 split: dev/heldout）
│   ├── Probes.swift    #   七组探针
│   └── Golden.swift    #   golden 读写与逐字节比对
├── corpus/             # 语料与期望值（纯合成句，六种语言，零隐私）
│   ├── delta-config.json      # P1/P3/P4：85 句（held-out 19；2026-10-19 实数）× 真实能力 + 运行时词表 + today 锚点 ⚠️ 每格 fieldPlans 都要有正向期望（读者门 EvalCorpusReaderGateTests）
│   ├── out-of-scope.json      # P2：6 句 + P2-B 用哪套 schema
│   ├── intent-route.json      # P5：83 句（held-out 17）
│   ├── capability-route.json  # P6：181 句（held-out 50；2026-10-19 实数）+ 候选全集 51 条（生产顺序；P10 / trace 同读这一份；threadcheck 2026-12-05 已删）
│   ├── ledger-query.json      # P7：87 句（held-out 14）+ 运行时词表 + today 锚点
│   ├── ledger-edit.json       # P8：61 句（held-out 12）+ 运行时词表（分类 / 账户）
│   ├── ledger-sentence.json   # P9：84 句（held-out 14；2026-10-14 实数）⚠️ financeTests 里有一份逐字节副本，见 §3 末「漂移闸」
│   └── thread-multiturn.json  # P10：28 段 44 句（held-out 6）
└── golden/             # 每探针一份，`#` 行 = 环境戳（不进 diff），其余逐字节比
```

**⭐ 生产源码在编译单元里，不在仓里**（R-C 换源）：`run.sh` 的 `PRODUCTION_SOURCES` 直接指向
`finance/Services/AssistantRouter.swift`、`finance/Services/AssistantDeltaSchema.swift`、
`finance/Services/LedgerQuerySchema.swift`（R-D 新增）与 **`finance/Services/AssistantLexiconL10n.swift`（R-Q 新增）**。
⚠️ 最后那个是四语词表的**唯一**来源 —— 漏了它，上面每一张表都会 `cannot find in scope`。
⛔ **刻意不 `cp` 进 `Sources/`**：仓里留一份副本 = 副本与生产代码的漂移**不会有任何东西红**。直接编真身，漂移在结构上不可能发生。

**语料与期望值分离**：句子和 `expect` 都写在 JSON 里，判分器不认识任何一句具体的话——所以**追加 case 不需要动 Swift**。

**零隐私**：语料全部是写出来的合成句，不来自任何真实账本、聊天记录或用户输入。这也是它能进仓的原因（对比：`amountlab` 的小票语料含他人税号/人名，**刻意不进仓**，见 OPTIMIZATION.md §0.12）。

**为什么不进 `financeTests`**：三处碑文明令测试文件零 `import FoundationModels`，且五门要求 **0 skipped**——一个「按机器状态 gate」的模型测试要么假红、要么破门。所以它是**独立的第六道门**，由人在需要时手动跑。`financeTests` 只放模型外围的纯函数（注册表穷举、路由三张表、delta schema 对拍、操作流水编解码）。

**⭐ 唯一的例外与它的漂移闸（2026-10-13 B024 起；2026-10-14 写进本文）**：P9 被原样搬了一份进
`financeTests/CoreTierEvaluationTests.swift`（Apple Evaluations 框架，iOS 27 起），为的是在 **8GB 的 iOS 27 真机**上测 AFM 3
**Core 档**（这台 Mac 上任何模拟器拿到的都是宿主的 Core Advanced 档）。它在模拟器上**默认不跑**（`PAYLOG_CORE_EVAL=1` 才跑），
真机上默认跑；⛔ 它不替代本台的 `--check`，也不写 golden。
⚠️ 手机读不到宿主文件 ⇒ 语料是**逐字节副本** `financeTests/CoreTierEval/ledger-sentence.json`。
它的读者是 **`CoreTierCorpusDriftTests`**：每一趟全量 `financeTests`（模拟器）都逐字节比两份，不同就红（真机上读不到原件，跳过）。
⇒ **改 `corpus/ledger-sentence.json` 的同一个提交里，必须 `cp scripts/ailab/corpus/ledger-sentence.json financeTests/CoreTierEval/`**，
否则下一趟全量 financeTests 红在这一条；条数断言（今天 84）也在那条测试里，加减句子要一起改。
报告正文与 `golden/P9.txt` 同格式、ERROR 格与 `Lab.errorTag` 同一句转调（2026-10-19 B059 · U51 起两边都直接转调生产的 `AssistantRouter.errorTag`，两代错误族都认；改前两边是一张只认旧族 9 档的逐字副本）。

## 4. 什么时候**必须**重跑（联合分布纪律）

> **约束解码是联合分布：动任何一个字段的取值集合，都会把其余字段一起搅动。**
> 这是本仓最贵的一条教训（`TransactionAIAnalyzer.swift`：只把诱饵行从 anyOf 里排除，目标那格没修好，反而把币种/分类/支付方式各带坏一格，52/60 → 49/60）。

**⛔ 下列任何一条改动，都要 `--check` 全量重跑，⛔ 不许只跑受影响的那一个探针：**

- 动 `AssistantDeltaSchema` 的**任何**一格（名字、描述、Optional 与否、封闭词表的**任何**一个取值）；
- 动 `AssistantRouter` 的三张表（`domainLexicon` / `verbMarkers` / `tagTable`）或 `AssistantCapabilityMatcher` 的任何一个词；
- 动 **`AssistantLexiconL10n` 的任何一个词块**（R-Q 起）—— 那些词会被 `merge` 接到上面每一张表的末尾；
- 动 `LedgerQuerySchema` 的两张封闭词表（`LedgerQueryPeriod` / `LedgerQueryAggregate` 的**任何一个取值或它们的顺序**）、`LedgerQueryRules` 的任何一张词表（拒绝 / 聚合先验 / 时段先验 / 功能词 / 币种说法），或那三道自由字段闸门的任何一条判据；
- 改 prompt 的任何一个字（`AssistantDeltaSchema.prompt` / `AssistantRouter.verbPrompt` / `capabilityPrompt`）；
- 改 `AssistantModelOptions`（temperature / maximumResponseTokens）；
- 动 `CapabilityRegistry` 的 `valueDomain`（它经 `AssistantDeltaExtractor.shape(for:)` 决定 schema 形状，`AssistantDeltaSchemaTests` 会先红）；
- 语料增删（新 case 会改变的只有它自己那几行，但汇总行会变——照样全量）；
- 升级 macOS / Xcode / SDK（这时候大概率要重录，⚠️ 但**先看清楚是环境漂移还是行为回归**，golden 头部的环境戳就是给这一刻用的）。

**这道门实证会红**（R-A 时的实证，判据未变）：把币种词表里的 `"HKD"` 删掉一个词（其他一个字没动），P4 立刻红：`inf-currency-hkd` 从 `cur=HKD` 变成 **`cur=CNY`**（不是拒绝、不是空——模型一定会从剩下的里挑一个）。

## 5. 怎么追加语料（后续轮次的接口）

1. **加句子**：往对应 `corpus/*.json` 的 `cases` 里追加一条。字段：
   - `delta-config.json`：`{id, capability, kind, text, expect{…}, split?, note?}`。`capability` 是 `CapabilityKey` 的 rawValue；`expect` 的键是 `CapabilityField` 的 rawValue，**没写的字段 = 期望 nil**。
   - `intent-route.json`：`{id, verb, text, split?}`。`verb` ∈ `log/query/edit/configure/teach/outOfScope`。
   - `capability-route.json`：`{id, capability, text, split?}`。
   - `out-of-scope.json`：`{id, text}`。
2. **句子必须是合成的**（零隐私）。⛔ 别把真实账本里的商户名、金额、日期抄进来。
2b. ⭐ **fr/de/es/pt 的句子必须自己写 `lang`**（R-Q 起每个 case 都认这个可选字段）：
   没写的按字符猜，而那**只猜得出中英两档**（碑在 `Lab.language`）——
   `budget` 是 fr 也是 en，`gasto` 是 es 也是 pt。漏写 = 那一句被算进 `en` 的账上。
3. **`id` 一旦定下就别改**——golden 是按行位置比的，改 id 等于整片重录。
4. **⭐ 新句子默认进 `dev`；每加 5 句左右挑 1 句标 `heldout`**，保住 20% 的比例。⛔ 已经是 `heldout` 的句子**永远不许**为了让数字好看而改成 `dev`。
5. `run.sh --check` 看红在哪 → 确认是**预期内的新增行**而不是既有行变了 → `run.sh --update-golden` 重录 → **golden 的 diff 要和 commit 一起看**。
6. ⭐ **改的是 `corpus/ledger-sentence.json`（P9）时**：同一个提交里把它逐字节拷进 `financeTests/CoreTierEval/`，
   并核对 `CoreTierCorpusDriftTests` 里的条数断言（漂移闸，见 §3 末）。

**新增一整族探针**时：在 `Probes.swift` 加一个 `P7`，在 `Main.swift` 的执行序列里追加（⚠️ **加在末尾**，探针顺序本身也是 golden 的一部分），新语料文件放 `corpus/`。

## 6. ⭐ 换源（R-C 已完成）与它的边界

R-A 时 `Sources/Schemas.swift` 与 `Sources/Whitelist.swift` 是**复刻品**——因为开工时生产源码还不存在。R-C 落地后两个文件**已删除**，改成 `run.sh` 直接编译生产源码。

⚠️ **换源不是「零复刻」，剩下的那一处写在这里**：Mac 上编译不到 `CapabilityRegistry`（它拖着 SwiftData 整棵树），所以「每条能力有哪几格、每格什么形状」在 `AssistantDeltaSchema.fieldPlans(for:)` 里另有一份。
⭐ **那一份有一个会红的读者**：`financeTests/ConfirmCardModelTests.swift` 的 `AssistantDeltaSchemaTests.fieldPlansMatchRegistry` 逐条能力、逐格、逐位对拍 `CapabilityRegistry.valueDomain` —— 少一格、多一格、顺序错一位、封闭词表抄错一个值，都红。
⛔ **别为了让评测台省事而改生产代码**（用 swiftc 源级引入 + 数据侧供给词表，`amountlab` 当年就是这么做的）。

⚠️ 另一处**刻意保留**的 lab 侧 schema：P2-A 那个「同一组取值、两种排列」的对照。它测的是**模型的性质**（枚举顺序偏置），而生产代码不该有一个「把 anyOf 倒过来排」的入口。prompt 仍然用生产的 `AssistantRouter.verbPrompt`。

## 7. ⭐ 分语言报数与四语语料（R-Q，2026-08-19）

**P5…P10 现在逐语言报数**，P5 那一格还带着解锁判据的裁定行：

```
-- 分语言（解锁判据：域内误拒 0 · 域外拒绝 ≥90% · 动词准确 ≥90%）--
zh  动词 98/101 (97.0%) 域外拒绝 13/14 (92.9%) 域内误拒 0/87 (0.0%)  → PASS
fr  动词 38/40 (95.0%)  域外拒绝 5/5 (100.0%) 域内误拒 1/35 (2.9%)  → FAIL
```

⭐⭐ **「这一条语料是哪门语言」判两档，这是最容易读错的一处**：
· 语料自己写了 `lang` ⇒ 以它为准（**fr/de/es/pt 的 case 必须自己写**）；
· 没写 ⇒ **按字符猜，而那只猜得出中英两档** —— 靠的还是「中文有 CJK 码点」那个巧合。
⇒ R-Q 之前的 ~400 条老语料一个字都不用改，而它们本来就只有中英两档。
⛔ **别指望那个函数能认出法语和西班牙语**：`budget` 是 fr 也是 en，`gasto` 是 es 也是 pt ——
语言在字符层面反推不出来（这与 `AssistantLexiconL10n` 存在的理由是**同一句话**）。

**四语语料共 244 句**：P5 每语言 **40 句**（五动词 + 域外，held-out 8 = 20%）+
P6 各 6 / P7 各 4 / P8 各 3 / P9 各 4 / P4 各 3 / P10 各 1 段。

⚠️⚠️ **分类词表刻意没动**（仍是 zh/en 两半）：anyOf 的取值集合是**联合分布**，往里加四语
分类名会把既有 zh/en 语料的每一条一起搅动，而 R-Q 要量的是「四语句子能不能被抽准」，
不是「换一套词表会怎样」。所以四语句子引用的是词表里真实存在的英文分类名。

### 四语语料当场打出来的两条（都不是「四语的洞」，是**形状不能直译**）

① ⭐⭐ **P8 范围失守 ×4**：`everythingMarkers` 直译到罗曼语之后，安全咽喉整条失效。
   英文说 `delete all my **Tesco** entries` —— 账本单位词在商户**后面**，所以
   `all my entries` 这条标记在带商户的句子里根本不出现；罗曼语反过来
   （`supprime toutes les **dépenses** chez Tesco`）⇒ 直译来的 `toutes les dépenses`
   在**每一句带商户的批量请求**里命中，`isExplicitlyEverything` 恒为真。
   实测后果：`e-es-delete` 在商户格被丢掉之后**照样放行** = 删掉上个月全部账。
   → 四语只收「整个账本」那一种说法（后面接不了商户）。

② `eScopeMarkers` **漏了地点介词那一半**（那张表的碑写着它是「范围词 ∪ 地点介词」）：
   西/葡的「movimientos **en** Tesco」里商户前面是介词，商户被闸门第 ④ 条整格丢掉。
   法/德侥幸没中，只因为它们的 `chez` / `bei` 恰好被当范围词收了。

### ⚠️ 解锁判据与它的一处**明确让步**

fr/es/pt 各有 **1/35** 域内误拒（`*-log-claim`：「j'ai avancé 80 pour le bureau」），
按字面判据是 FAIL，而 R-Q **仍然解锁了四语**。理由必须一起读：
那三句在**英文下被拒得一模一样**（`fronted 80 for the office`）——
成因是两条**刻意的**设计（裸整数不算钱 + 档位动词不满足域内表的收词标准），
⇒ 它量到的不是「四语半边缺了什么」。会红的读者：
`financeTests/AssistantLexiconL10nTests.swift` 的 `bareIntegerKindVerbIsLanguageNeutral`。
完整裁定写在 `SmartSettingsView.parsedLanguages` 的碑上（含一句话回退法）。
