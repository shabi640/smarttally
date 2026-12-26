# golden-afm2-2026-09 —— AFM 2 时代的 golden 归档（只读）

> **这不是 `run.sh --check` 读的那份 golden。** 门读的是 `../golden/`（2026-09-23 起是 AFM 3 录的）。
> 这里十份文件是 2026-09-23 从 `../golden/` 原样 `mv` 过来的，一个字节没动 —— 2026-09-06/08 录的 AFM 2 基线。

## 环境（各文件头部 `#` 行就是当时的环境戳）

| | |
|---|---|
| 模型 | Apple Foundation Models **第 2 代**（macOS 26.5 附带的那版；本机已跑不了它） |
| 宿主 | macOS 26.5.2 (25F84), arm64（M3） |
| SDK / 编译器 | macOS SDK 26.5 · Apple Swift 6.3.3 (swiftlang-6.3.3.1.3 clang-2100.1.1.101) |
| recorded | 2026-09-06（P1 P2 P3 P4 P6 P7 P8 P10）· 2026-09-08（P5 P9） |
| 生成参数 | temperature=0, maximumResponseTokens=160（`AssistantModelOptions.standard`） |

## 为什么留着

- **用户 2026-09-22 拍板「保留对 AFM 2 的调教」**：2026-08-17 R-A 起到 2026-09-08 的三十几轮词表 / 先验 / 拒绝边界都是照这份基线调出来的。这十份文件是那段调教**唯一逐句的证据**（哪句在 AFM 2 上过、哪句刻意不修）。
- 本机 2026-09-22 升到 macOS 27.0 + Xcode 27 之后 **AFM 2 已经拿不到了**（26.5 模拟器在本宿主也拿不到模型，见 `docs/ai-audit-2026-09-06/afm3-adaptation-2026-09-22.md`）。⇒ 这份 golden **不可能再重录**，丢了就没了。
- 将来若 AFM 3 上某句退步，要回答「这句在 AFM 2 上本来过不过」，只有翻这里。

## ⛔ 纪律

- **只读归档**。⛔ 别把它挪回 `../golden/`、别拿它去 `--check`（会整片红：AFM 3 与 AFM 2 的差异见下）。
- ⛔ 别「顺手」重录或改动其中任何一行 —— 一改就不再是 AFM 2 的证据。

## 与新 golden（AFM 3 Core Advanced，2026-09-23 录）的已知差异

逐探针的 diff 与逐 id 归类在 `scratchpad/afm3-2026-09-22/adapt/t2/`：

- `Px.b.diff` —— **(b) 组：这份 AFM 2 golden → 改后 AFM 3**（同一套 I1–I4 补丁；⭐ 要看「换模型换了什么」看这一组）
- `Px.a.diff` —— (a) 组：改前 AFM 3 → 改后 AFM 3（同一模型，看的是补丁效果，不是模型差异）
- `rows-P4/P7/P8.txt` —— 逐 id 归类（FAIL→PASS / PASS→FAIL / 换错法）；`numbers.txt` —— golden / 改前 / 改后三列汇总数
- `P5.b.notags.diff` + `P5.tags-changed.txt` —— P5 去掉 tags 列再比 + tags 列逐 id 对拍（contentTagging 的标签词面在 AFM 3 上整片换了）

⚠️ 上面那组 diff 的「改后」是 2026-09-22 T2 那趟的正文；2026-09-23 U2 重录的 `../golden/` 与 T2 正文的逐探针对拍见 `scratchpad/afm3-2026-09-22/adapt/u2/golden-diff-vs-t2.txt`。
