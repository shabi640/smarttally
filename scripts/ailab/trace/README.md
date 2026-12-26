# trace 与单笔回放

`run.sh --no-model` 直接编译生产路由、记账、查账、批量改账和草稿线程的纯代码判据，不调用模型。未加该参数时仍需要本机 Apple Intelligence 就绪。

trace 不包含依赖账本类型的 EntryRef、EntryEditSchema 和 SingleEntryEdit。它的批量输出不能证明 App 的单笔分岔、定位或写入正确。

`financeTests/SingleEntryCorpusReplayTests.swift` 从冻结的 `audit-corpus/edit.zh.json`、`edit.en.json` 读取 `expect.single`，回放单笔动作、新金额、实收、保修期限及活名单还款人定位。没有模型调用，也没有把 golden 或 held-out 改成当前输出。

这条回放只覆盖上述值层判据。模型给出的筛选维、回执 UUID 是否指向用户说的商户、确认卡和实际落库还需相应规则测试及 App 验证。
