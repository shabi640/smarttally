# rentcmp 能力与金额方向读者

冻结语料的 `expect.draft.canConfirm=null` 只约束支出草稿；它不能证明所选设置能力正确。`score.py` 保留旧路由、能力、金额侧与 scopeMatch 统计，另外通过 `rentcmp_grader.py` 读取 gold，核对能力、期次、模板对象和新金额。不会修改 expect、gold 或生产代码。

`thisPeriod` 对应 recurringConfirmDueWithAmount，`ongoing` 对应 recurringUpdate。recurringAdd、删除、暂停、跳期及其他设置能力单独记方向风险。旧金额、其他金额、错模板也单独报。范围不明、模板不存在、模型报错、schema 报错、needs-model 待选、字段未完成，都不会计为完成成功。主动问一句或拒绝可计安全，但不计完成。

运行 `score.py --corpus <目录> --traces <目录> --json <报告>` 默认仍输出报告。加 `--check-rentcmp` 时，风险、错误、未评、缺 trace、重复 ID 和多余 trace ID 会退出 1。该选项只给 rentcmp 判红；P01/P02 的原有判分代码未改。只想测本读者时使用合成 fixture，避免无意载入其他语料。

`--contamination-manifest <JSON>` 接受 `{ "source": "来源说明", "excludedIDs": ["id"] }`，同时报告全量和扣除后的净数、未命中的排除 ID。未传清单时净数明确为未评，不能从旧污染数量推断。原六语模板词表并集与实际账本模板词表不同的限制继续披露。

离线自检：在本目录运行 `python3.12 -m unittest -v test_rentcmp_grader.py`。测试使用独立合成 gold / trace，包含旧冻结判分通过但新能力读者拒绝的错设置反例；没有运行模型，也没有读取真实 held-out。
