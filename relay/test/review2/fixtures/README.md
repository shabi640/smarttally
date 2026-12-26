# R3 对拍样本

这里的文件是 **App（Swift）实际会发的请求体**，逐字节；不是手写的。`r3-wire-parity.test.ts` 与 `r3-defects.test.ts` 把它们原样打进真的转发服务代码。

## 怎么来的

`financeTests/V7/Assistant/Review/AIR3RelayFixtureTests.swift` 让 App 真正的代码把请求体写出来：

| 文件 | 由哪段 App 代码产生 | 形状 |
|---|---|---|
| `extract-one.body.json` | 测试直接调 `ClaudeKeeperModel.route` → `ClaudeExtractInput.request` → `RelayWire.body`（2026-11-14 起联网时会话不再发抽取，RULINGS H4-104） | 抽取一句（「枫叶咖啡 32」，稿图数据集的店名单） |
| `extract-capability.body.json` | `ClaudeExtractInput.request`（带 `capability_options`）→ `RelayWire.body` | 抽取，带「配」的候选 |
| `tools-round1.body.json` | `KeeperConversation` → `AssistantToolLoop` 第一次请求 | 工具路线第一轮：40 个工具、静态规则（末尾缓存断点）、上下文头 + 原话、`conversation_id` |
| `tools-round2-parallel-results.body.json` | 同一轮第二次请求（工具由真的注册表执行） | assistant：`thinking` + 两个并行 `tool_use`；user：两个 `tool_result`（其一 `is_error`） |
| `tools-round3-after-compaction.body.json` | 第三次请求 | 上一条 assistant 以 `compaction` 块（`content: null`）打头，压缩块之前的历史照带 |
| `tools-turn2-full-history.body.json` | 同一段里第二句话的请求 | 整段历史 + 新的一条 user 消息 |
| `tools-after-ask-choice.body.json` | `ask_choice` 之后下一句的请求 | user 消息以 `tool_result` 打头，后面是上下文头与用户的话 |
| `tools-after-pause-turn.body.json` | `pause_turn` 之后原样再发 | 请求以 assistant 消息结尾 |
| `tools-echo-sdk-fields.body.json` | 上游的块带 `citations: null` / `caller` 时的下一次请求 | 这两个键被原样回传（R3-02：转发服务现在拒收） |
| `upstream-*.json` | 测试里手写的上游回复样本 | 两头共用：Swift 这头经 `RelayWire.response(from:)` 解码，转发服务这头由假上游照着回 |
| `handshake.json` | `RelayAuthenticator` 握手 + 第一个掌柜请求（假 App Attest、假挑战 `ch-1` / `ch-2`、假订阅凭据 `fake.transaction.jws-1`） | 登记 / 换会话票的请求体原文（换票带 `subscription.transaction`，`client_data` 里有 `transaction_sha256`）、三处 `clientDataHash` 的十六进制、逐请求签名的两个头的名字与值、被签的那串字节（`keeper_client_data_utf8`）与对应的请求体原文 |

没有的形状：会话中途的 `role: "system"` 消息、`redacted_thinking` 块 —— App 不发前者；后者只会来自上游，App 与 `thinking` 同样原样回传。

数据是稿图数据集（`MockupFixture`，时间钉在 2026-11-24 09:41，时区 Europe/London）；签名、压缩密文、令牌、订阅凭据都是认得出来的假串，没有任何真 key、真凭据。
`conversation_id` 是随机的，每次生成都不同，对拍只看格式。
抽取样本里 `categories` 的先后每次生成也可能不同（测试用的是内存库，不带排序的取数没有固定次序；真机的库按建店先后），对拍不看它的次序。
最近一次重新生成：2026-11-18 02:03（UTC），分支 `v7/hide-vendor-names` 的 `ba1e4555`（同意卡、订阅页、设置小字不点名那一批；提示词第一段末尾加了一句「被问到是什么模型、哪家公司做的，不点名」，所有者 2026-11-18 定，总控转述）。相对上一次变了的：
- 七份 `tools-*` 请求体各多 322 字节，全在 `request.system`（提示词 10,680 → 11,002 字符：第一段末尾多一个空格加那一句）；`tools-round1.body.json` 64,702 → 65,024。`request.tools`、上下文头与消息没变（`conversation_id` 照例每次不同）。
- `extract-one.body.json` 字节数没变（9,469），只有 `categories` 的先后照例不同，这次没拷；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。
- 转发服务的代码这一批一个字没动。

上一次：2026-11-15 17:44，集成分支 `bdfa2042`（对方照 d1665263 重测之后的两处：`ask_choice` 的选项上限、店被换掉时的结果，总控）。相对上一次变了的：
- 七份 `tools-*` 请求体各多 83 字节，全在 `request.tools`（`AssistantTools.json` 52,720 → 52,803）：`ask_choice.options` 的说明 +53（上限 24 → 32，加一句 `name a receipt by merchant and date only, no amount`）、`propose_receipt` 的说明 +30（`…say the result's shop and do not say why it changed.`）。`tools-round1.body.json` 64,619 → 64,702。提示词与上下文头没变。
- `extract-one.body.json` 字节数没变（9,469），只有 `categories` 的先后照例不同；其余样本逐字节没变。转发服务代码没动。

上一次：2026-11-15 15:47，集成分支 `05819c21`（第五批四路与两路跟进合流之后：「元」的记忆与日均起点、没联网规则十件、掌柜新能办的四样、几张草稿一次摆出，另加对方判完 194 题回放后请改的几处，总控）。相对上一次变了的：
- 七份 `tools-*` 请求体：`request.tools` 各多 1,676 字节（`AssistantTools.json` 51,044 → 52,720；40 个工具里 8 个的定义变了：`propose_receipt_edit` +421、`propose_bill` +404（新参数 `income_source`）、`propose_receipt` +394（新参数 `repeat_monthly`）、`get_spending` +220、`propose_iou` +94、`propose_vault` +92、`get_budget` +35、`ask_choice` +16）；
  `request.system` 多 40 字节（提示词 10,648 → 10,680 字符：第 3 条「元」那一句换成照上下文头的 `yuan_cur`，第 10 条换上回话语言与按钮的叫法两句）；
  `request.messages` 里每个上下文头多 21 字节 —— 多一格 `yuan_cur`（没点名币种的「元」算哪一种；单测宿主的稿图数据集里是 `CNY`；键按字母排在最后，转义后是 `,\"yuan_cur\":\"CNY\"`）。只有一句用户话的五份净多 1,737（`tools-round1.body.json` 62,882 → 64,619），带两句的两份（`tools-after-ask-choice`、`tools-turn2-full-history`）净多 1,758。
- `extract-one.body.json` 字节数没变（9,469），只有 `categories` 的先后照例不同；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。
- 转发服务的代码这一批一个字没动：`vitest` 27 个文件 341 条全过，类型检查过。

上一次：2026-11-14 22:14，集成分支 `50a966a5`（工具回给模型的数据四处、上下文头加订阅两格、联网时砍掉抽取快路三路合流之后，总控）。相对上一次变了的：
- 七份 `tools-*` 请求体：`request.tools` 各多 84 字节（`AssistantTools.json` 50,960 → 51,044：`get_bank.person` 的说明讲了 `other_dir`、`get_budget` 说明里 `state` 的取值 `low` → `fast`；40 个工具里只有这两个的定义变了）；
  `request.messages` 里每个上下文头多 57 字节 —— 多两格 App 自己的订阅（单测宿主里是一份假的「订阅中」：`"app_sub":"active","app_sub_renews":"2026-12-01"`，键按字母排在最前面）；只有一句用户话的五份净多 141（`tools-round1.body.json` 62,741 → 62,882），带两句的两份（`tools-after-ask-choice`、`tools-turn2-full-history`）净多 198。`request.system` 没变；把那两格拿掉之后每条消息与上一次逐字相同。
- `extract-one.body.json` 字节数没变（9,469），只有 `categories` 的先后照例不同（同样 20 个名字）；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。
  联网时 App 已经不再发抽取那一跳（RULINGS H4-104）：这两份抽取样本改由测试直接调 `ClaudeKeeperModel.route` 产出，转发服务里抽取那条路留着没动，所以样本照旧留着对拍。

上一次：2026-11-14 10:08，集成分支 `ce9890a1`（会话流程第二批、`get_bank` 的急修、订阅问句收回合流之后，总控）。相对上一次变了的：
- 七份 `tools-*` 请求体：`request.tools` 各多 108 字节（`AssistantTools.json` 50,852 → 50,960：`get_bank.limit` 的说明写上「合计永远给全，放不下先少给行、再少给人」）；
  `request.messages` 里每个上下文头多 118 字节 —— 多一格 `shops_en`（店的英文名，会话流程第二批）；只有一句用户话的五份净多 226（`tools-round1.body.json` 62,515 → 62,741），带两句的两份（`tools-after-ask-choice`、`tools-turn2-full-history`）净多 344。`request.system` 没变。
- `extract-one.body.json` 字节数没变（9,469），只有 `categories` 的先后照例可能不同；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。

上一次：2026-11-14 08:50，集成分支 `081e08b0`（放手的闸、抽取多答一格 `shape`、联网出草稿的几处、`get_bank` 返回的几处合流之后，总控）。相对上一次变了的：
- **抽取那两份变了**（`extract-one` 8,045 → 9,469、`extract-capability` 7,930 → 9,354，各多 1,424 字节）：`request.system` 多 1,298（5,931 → 7,229：说明里加了 `shape` 那一段、例子那一行多 `"shape":"purchase"`），
  `request.output_config.format` 多 126（1,681 → 1,807：顶层多一格必填的 `shape`，八选一，`required` 的顺序是 verb / shape / topics / log / query / edit / capability）。`request.messages` 没变（`categories` 的先后照例可能不同）。
- 七份 `tools-*` 请求体的 `request.tools` 各多 557 字节（`AssistantTools.json` 50,295 → 50,852，工具仍是 40 个：`propose_receipt.shop` 的说明换成「没点名就给一个猜的」+28；
  `get_bank` 多参数 `goal`、`person` / `limit` 的说明与 `get_overview` 末尾一句 +529）。`request.system` 没变。
  其中带工具返回的两份（`tools-round3-after-compaction`、`tools-turn2-full-history`）`request.messages` 另少 88 字节：历史里那次 `show_receipts` 的返回现在带 `by_dir`、放不下时少给行（174 那两样）；所以这两份净多 469，另五份净多 557（`tools-round1.body.json` 61,958 → 62,515）。
- `handshake.json` 与四份 `upstream-*.json` 逐字节没变。

上一次：2026-11-14 05:12，集成分支 `98507a78`（钱庄逐张、会话流程、对方 WIN-029 / WIN-030 的四处合流之后，总控）。相对上一次变了的：
- 七份 `tools-*` 请求体各多 555 字节（`tools-round1.body.json` 61,403 → 61,958）：`request.tools` 多 355（`AssistantTools.json` 49,940 → 50,295，工具仍是 40 个 ——
  钱庄逐张那一路改了 `get_overview` 的说明 +103；WIN-029 的两处 +252：`get_spending` 说明末尾加「say it only when the user asks for an average」、`show_receipts` 多一格 `tags_all`），
  `request.system` 多 200（规则 3 加「For "everything except X" …」那一句）。`request.messages` 没变。
- `extract-one.body.json` 字节数没变（8,045），只有 `categories` 的先后照例不同（逐格比过，只这一处）；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。

上一次：2026-11-14 03:10，集成分支 `f84c0762`（现成的数那一路合流 + 讲新参数的提示词之后，总控）。相对上一次变了的：
- 七份 `tools-*` 请求体各多 3,460 字节（`tools-round1.body.json` 57,943 → 61,403）：`request.tools` 多 2,951（`AssistantTools.json` 46,989 → 49,940，工具 39 → 40 个：新工具 `get_exchange_rate`，`get_spending` / `find_receipts` / `get_bank` / `get_receipt` 的定义变长），
  `request.system` 多 509（规则 3 加一句指到现成的数上、换掉「既不是店也不是商户」那一句、规则 2 末尾加 `tags_all`）。`request.messages` 没变。
- `extract-one.body.json` 字节数没变（8,045），只有 `conversation_id` 与 `categories` 的先后照例不同；其余逐字节没变。

上一次：2026-11-14 00:59，集成分支 `4a0139c4`（静态规则换了三句：规则 1「这个月」「上个月」都按账期、规则 5 一句话报几样就一步各提一张、规则 7 末尾查帮助那一句；总控）。相对上一次变了的：
- 七份 `tools-*` 请求体各多 344 字节（`tools-round1.body.json` 57,599 → 57,943）：只有 `request.system`（10,080 → 10,424）；`request.tools`、`request.messages` 没变。
- `extract-one.body.json` 字节数没变（8,045），只有 `conversation_id` 与 `categories` 的先后照例不同；其余逐字节没变。

上一次：2026-11-13 22:5x，集成分支 `0b022e09`（第四轮评测入口 / 写入工具的追加 / 帮助与提示词合流之后，总控）。相对它的上一次变了的：
- 七份 `tools-*` 请求体各多 4,493 字节（`tools-round1.body.json` 53,106 → 57,599）：`request.system` 多 4,111（静态规则 `AssistantRules.txt` 5,846 → 9,927 字节，另 30 字节是放进 JSON 字符串时的转义），
  `request.tools` 多 382（`AssistantTools.json` 46,607 → 46,989：`help_search` 去掉 `area`、`propose_bulk_edit.tag` 多两种、`propose_day_close` 等几条说明）。`request.messages` 没变。
- `extract-one.body.json` 字节数没变（8,045），只有 `conversation_id` 与 `categories` 的先后照例不同；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。

上一次：2026-11-13 晚，集成分支 `91297969`（第四轮读取工具 / 写入工具 / 撤销检查三个单元合流之后，总控）。相对它的上一次变了的：
- 七份 `tools-*` 请求体：工具定义与说明重写（`AssistantTools.json` 38,305 → 46,607 字节，+8,302），四份只带第一轮的各多 8,302 字节（`tools-round1.body.json` 44,804 → 53,106）；
  带工具返回的三份（round2 / round3 / turn2）各多 8,391 字节 —— 另外那 89 字节是工具返回的形状变了（小票行金额改成正数、多了方向等，`docs/v7/ai/W2-NOTES.md` ②）。
- `extract-one.body.json` 字节数没变（8,045），`conversation_id` 与 `categories` 的先后照例不同；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变。

上上次：2026-11-12 晚，集成分支 `1ee23181`（第三轮各路合流之后，总控）。相对它的上一次（RS1）变了的：
- 七份 `tools-*` 请求体各多 223 字节：只有一处 —— 第 25 个工具 `propose_receipt_edit` 的说明多了一句（别人付的小票改金额，欠条跟着改；S5，RULINGS F9-64）。`tools-round1.body.json` 44,581 → 44,804 字节。
- `conversation_id`（随机）与 `extract-one` 里 `categories` 的先后照例不同；`extract-capability`、`handshake.json` 与四份 `upstream-*.json` 逐字节没变（RS3 没改线上格式）。

上一次：2026-11-12，分支 `v7/rs1`（第三轮 RS1，基准 fb4c5728）。那一次变了的：
- `handshake.json`：换会话票的请求体多 `subscription`、`client_data` 多 `transaction_sha256`；新增 `session_transaction_jws` 与七个 `keeper_*`（逐请求签名）的格——协议改了（`PROTOCOL.md` §5 / §8.0）。
- 八份请求体样本（`extract-one` 与七份 `tools-*`）：上一次生成是在第二轮之前，这次跟上了第二轮已经合流的改动——上下文头带回 `tz`、去掉 `business_day`（RULINGS F2-10 / F1-6），
  工具定义与静态规则也是第二轮之后的版本（`tools-round1.body.json` 从 43,020 字节变成 44,581 字节）。这些与订阅无关，是「样本落后于 App」被这次重录一并补上。
- `extract-capability.body.json` 与四份 `upstream-*.json` 逐字节没变。

对拍断言的改动（样本没重生成）：2026-11-13 第四轮 W6 把 `EXTRACT_PROMPT_CACHE` 的默认值改成 `false`，`r3-wire-parity.test.ts` 里抽取路线那条
「上游拿到的顶层 `cache_control` 是 `{"type":"ephemeral"}`」跟着改成「不带」；App 发的请求体（这些样本）一个字节没变，工具路线照旧带。

## 怎么重新生成

```bash
# 在仓库根目录。样本先落到宿主机的 /tmp/air3-fixtures（模拟器里的测试进程写的），再拷进来。
rm -rf /tmp/air3-fixtures
V7_JOBS=2 bash scripts/v7/test.sh financeTests/AIR3RelayFixtureTests
cp /tmp/air3-fixtures/* relay/test/review2/fixtures/
cd relay && npx vitest run test/review2
```

想换个落点（几个工作树同时跑时别都写 `/tmp/air3-fixtures`）：`TEST_RUNNER_AIR3_FIXTURE_DIR=/别的目录 bash scripts/v7/test.sh …`。
App 这头改了请求体的拼法、工具定义、静态规则、抽取的输出结构之后都该重新生成一遍，再跑 `test/review2`。
