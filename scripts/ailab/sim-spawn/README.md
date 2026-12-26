# sim-spawn：在 iOS 27.0 模拟器里直跑评测台（第二轮录 golden 实际走的那条路）

> 2026-11-01 收进仓。两样东西是主会话这一轮实际用过的（原件与日志在仓外 `finance-backups/round2-raw/golden-sim-20261101/kit/`）；
> 进仓时 `run_probes.sh` 改了两处（下面「和原件的差别」），入口一字未改逻辑、只多了文件头注释。

## 为什么有这条路

- Mac 命令行上的端侧模型 `respond()` 报 `ModelManagerError 1026`（availability 却报 available；最早记在 2026-10-22，见 PROJECT §2），`scripts/ailab/run.sh` 的 Mac 路径跑不了模型。
- `run.sh --backend ios-simulator`（`../sim-golden/`，xcodebuild 外置测试宿主那条路）到今天只做过**零模型** preflight：2026-10-23 一个测试函数过、0 次模型调用、十个探针一个没跑（证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/sweep/ailab-sim/native-host-zero-model-preflight-43247738/`）。⛔ 别把它当成本轮 golden 的来源。
- 这条路：评测台源码 + 生产十个文件 + 本目录的入口，编成一个 **iOS 模拟器的命令行二进制**，用 `xcrun simctl spawn <udid>` 直接在 iOS 27.0 模拟器里跑。模拟器里的推理走宿主同一个 `modelmanagerd`（决定流水 D-29）；iOS 27.0 是本机唯一跑得动模型的运行时（PROJECT §2 / CLAUDE.md「构建」）。

## 两样东西

| 文件 | 做什么 |
|---|---|
| `SimSpawnEntry.swift` | `#if !os(macOS) @main`：只调 `AILabRunner.run`（参数、探针、顺序、判分与 Mac 命令行同一份，`scripts/ailab/Sources/Main.swift`）。需要 `AILabRunner` / `LabHostMetadata`（`f62bf951` 起才有）。 |
| `run_probes.sh` | 逐个探针跑：每个探针一趟 `--only Pn --update-golden`，写在**仓外的 scripts/ailab 副本**里；跑完立刻把这一个探针的正文行（不以 `#` 开头的行）与 `<ref_commit>` 里提交的 golden 比，结果追加到 `<logdir>/summary.txt`。 |

## 编译配方（本轮主会话用的；进仓这一次没有重编，只对入口跑了 `swiftc -parse`）

```zsh
TC=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin
SDK=/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator.sdk
SRC=<要测的那一版源码树，git archive 出来的>          # 例：git archive 8fd1ebfb | tar -x -C <scratch>/tree
"$TC/swiftc" -O -target arm64-apple-ios27.0-simulator -sdk "$SDK" \
  "$SRC"/scripts/ailab/Sources/*.swift \
  "$SRC"/finance/Services/{AssistantLexiconL10n,AssistantRouter,AssistantDeltaSchema,LedgerQuerySchema,LedgerEditSchema,LedgerSentenceSchema,AssistantThread,AmountFieldText,MoneyRounding,CurrencyMarks}.swift \
  scripts/ailab/sim-spawn/SimSpawnEntry.swift \
  -o <scratch>/ailab-sim
```

- 生产文件就是 `scripts/ailab/run.sh` 里 `PRODUCTION_SOURCES` 那十个；那张表改了，这里跟着改。
- SDK 路径是 Xcode 包里 `ls` 出来的目录（⛔ 不跑 `xcrun --show-sdk-*`，原因见 PROJECT §2「工具链」）。
- 目标是 iOS 27.0：本轮留下的四份编译日志（`golden-sim-20261101/kit/compile-control.log`、`kit/compile-head.log`、`head-037bd532/compile-head-037bd532.log`、`head-8fd1ebfb/compile-head-8fd1ebfb.log`）都只有同一条警告（诊断印两行）—— `AssistantRouter.swift` 里 `LanguageModelSession.GenerationError` 在 iOS 27.0 弃用；App 本身的部署目标是 26.0，App 构建里没有这一条。

## 跑法

```zsh
mkdir -p <scratch>/copy && cp -R "$SRC/scripts/ailab" <scratch>/copy/     # 副本必须在仓外
scripts/ailab/sim-spawn/run_probes.sh <udid> <scratch>/ailab-sim <scratch>/copy/ailab <scratch>/logs <ref_commit> P10 P2 P8 P9
```

- `<udid>` 是一台**已开机**的 iOS 27.0 模拟器（本轮用 B4D61A6A，440pt）；Apple Intelligence 已开、模型已下载。模型同一时刻只给一方（PROJECT §2「UI/AI」）。
- 守门：开跑前空闲 ≥ 7.60 GiB，跑中低于 7.30 GiB 杀掉这一个探针；副本在仓里（或在任何 git 工作树里）、副本不像 scripts/ailab（没有 `golden/` / `corpus/`）、`<ref_commit>` 不是提交 ⇒ 一律拒绝、exit 8。
- `summary.txt` 一行一个探针：`exit`、`calls`（日志里 `USAGE` 行数）、起止时刻、`identical (N body lines)` / `DIFFERS (M changed lines of N)` / `NOT WRITTEN`。
- ⚠️ `calls` 只数评测台自己 `generate()` 打的 `USAGE`：P5 / P6 的模型调用大多在生产路由里，这里会印 0（golden 审阅 `golden-review-037bd532/README.md`「Still open」第 4 条）。
- 落库：先逐格审差异（D-20 / D-36 / D-38），再把副本里写出的文件拷回 `scripts/ailab/golden/`；本轮在每个文件头加了 `#` 出处行（`b411f19f`），`#` 行不进比对。

## 为什么逐个探针跑（D-29）

10-31 → 11-01 那一夜先试过一整趟 `--update-golden`（P1–P10 一趟、跑完才落盘）：与编译、trace、别的单元的试编重叠时约 22 秒一次调用，空下来约 9 秒一次；83 分钟只做了 232 次调用，02:06Z 停掉时什么都没写（日志 `kit/run-control-full-killed-0207Z.log`）。改成一个探针一趟、跑完即落盘、即比对：中途被打断也只丢正在跑的那一个。

## 换平台的对照（D-31）

- 对照组 = `dda841ee` 的评测台（golden 当初在 Mac 上录时的那一版）：那一版的 `Main.swift` 还是不带条件的 `@main`、没有 `AILabRunner`，所以对照组**没用本目录的入口**，用的是它自己的入口；只在 `Env.swift` 读宿主系统版本那一段加了 4 行 `#if !os(macOS)` 桩（iOS 上没有 `Process`，返回 `? (ios-simulator spawn: no Process)`）。另外五个评测台源文件与 `dda841ee` 逐字节相同（2026-11-01 用 `cmp` 对过主会话 scratch 里那份对照树）。
- 结果：P1 / P2 / P3 / P4 / P7 五个探针的正文行与 `dda841ee` 提交的 golden **5 / 5 逐字节相同**（B4D61A6A · iOS 27.0，02:06:55–02:32:20Z，5 + 18 + 5 + 85 + 77 = 190 次调用，约 8 秒一次；`finance-backups/round2-raw/golden-sim-20261101/control-probes/summary.txt`）⇒ 同一份代码，模拟器这条路 = 当初 Mac 那条路；之后头上的 golden 差异只可能来自代码。
- `5dee23f0` 起的头用的都是**原样的**评测台源码 + 本目录的入口（`8fd1ebfb` 那一份树的六个 `Sources/*.swift` 与提交逐字节相同，`cmp` 核过）。

## 本轮实测的时长（同一台 B4D61A6A，摘自各 `summary.txt`）

| 趟 | 探针 | 起止（Z） | 调用（`USAGE` 行） |
|---|---|---|---|
| 对照组 `dda841ee` | P1 P2 P3 P4 P7 | 02:06:55–02:32:20 | 190 |
| 预跑 `037bd532` | P1–P10 | 07:04:31–09:40:40（P5 一个就占 07:29:57–09:25:17） | 335（P5 / P6 印 0，见上） |
| 最终头 `8fd1ebfb` | P10 P2 P8 P9 | 10:52:24–11:03:07 | 164 |

摘要文件：`finance-backups/round2-raw/golden-sim-20261101/control-probes/summary.txt`、`head-037bd532/probes/summary.txt`、`head-8fd1ebfb/probes/summary.txt`。

## 和原件的差别（`run_probes.sh`）

1. 原件把仓库路径写死成主仓的绝对路径；这里用 `git rev-parse --show-toplevel` 从脚本所在位置推，哪个 worktree 里跑都行。
2. 原件要求副本必须在 session scratchpad 下；这里改成「副本在仓里或在任何 git 工作树里就拒绝」，并补了参数个数、二进制可执行、副本像 scripts/ailab、`<ref_commit>` 存在四道检查；Python 可用 `AILAB_PYTHON` 指定。其余（逐个探针、磁盘两道门、正文行比对、`summary.txt` 的格式）照原件。
