# 截图量具

这两份 shell 脚本从 2026-09-28 的实拍量具搬来，原件及原始哈希见
`docs/retained-file-preservation-2026-10-01.json`。旧默认指向用户的拍摄模拟器和
Xcode 派生目录；保存版已改为显式参数，并在任何卸载、构建或清空输出前检查隔离条件。

运行前创建专用 Git worktree、新模拟器（名称必须是 `Codex Tally Shots <run>`），
把 `AuditShotsUITests.final.swift` 复制到该 worktree 的
`financeUITests/AuditShotsUITests.swift`，检查并调整旧页面入口，再设置：

```sh
export TALLY_SHOT_ROOT='/absolute/path/to/isolated-worktree'
export TALLY_SHOT_UDID='<new-simulator-uuid>'
export TALLY_SHOT_RUN='/private/tmp/tally-shots-<unique-run>'
zsh scripts/shots/after-r3-shots.sh
```

所有派生数据、结果包与导出截图都放在该临时运行目录。源文件哈希、worktree 和模拟器
写入 `capture-inputs.json`；续跑时任一项变化就拒绝复用旧结果。
`ledger-shots.sh` 使用相同参数，只跑账单相关页面。测试失败会返回非零退出码。

这是一份历史量具的保存与安全订正，不代表量具已经适配或执行在当前产品上。
正式截图必须记录实际版本、语言、尺寸、测试结果，并检查输出画面。

## iPhone Duo 实截量具（2026-10-31）

`DuoCaptureUITests.swift`（外屏真机型实截）与 `DuoProxySnapshotTests.swift`（内屏代理窗口）都**只在隔离源码树里**
拷进 target 跑，`duo-capture.sh` 负责铺树、构建、采集与导出：

```sh
# 构建（Duo 模拟器关机时做；数据卷剩余 ≥ 8 GiB，低于 7 GiB 自动停）
DUO_STEP=build DUO_UDID=<duo-udid> DUO_DD=/private/tmp/<run>-dd DUO_SRC=/private/tmp/<run>-src DUO_PROXY=1 \
  zsh scripts/shots/duo-capture.sh
# 采集一档（外屏）：姿态 / 语言 / 外观 / 字号只是标签与启动参数，姿态要事先切好（本机切不了，见 Duo 证据目录 posture-switching.md）
DUO_STEP=capture DUO_UDID=<duo-udid> DUO_DD=... DUO_OUT=<new-dir> DUO_POSE=closed DUO_LANG=en DUO_APPEARANCE=light DUO_AX5=0 \
  zsh scripts/shots/duo-capture.sh
# 内屏代理一档：同上，加 DUO_ONLY=financeTests/DuoProxySnapshotTests（每张图带 "proxy: regular/regular window,
# no vertical bars / no reserved regions" 标签，看不见系统竖栏与铰链分隔区）
```

⚠️ Duo 合上时系统竖栏在无障碍树里是一个铺满整窗的 `Toolbar`，不是 tab bar；两份量具都按 tab 的标题 /
SF Symbol 找按钮。⚠️ 首个 test（`test00`）只在刚装好 App 的机上拍得到首启屏；`test01` / `test02` 播种
（`perf1000` + `rmModules`），之后的 test 不再播种。⛔ 不碰端侧模型：记账助手只打字不发送。
