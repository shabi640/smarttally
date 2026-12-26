# canonical ailab 模拟器 I/O 后端（native host 草稿）

本版只完成离线实现，尚未 Swift 编译、安装/启动新的 host 或调用模型。正式 finance.xcodeproj/targets/身份/App Group/team 均不变。原 Mac1026仍是Mac失败；不能由任何模拟器结果替代。

原 prebuilt App 方案在 e26 首趟真实 build-for-testing 直接 exit70：Xcode找不到host，尽管实际App/loader路径存在、原件与copy全字节不变，target+SDK只读求值也正确。旧失败、复制件和profile保留；本版明确取代其运行路线，移除bind-host命令。不会加无源码/伪product代理来冒充该App已经进入Xcode构建图。

现在的外置工程有两个真正PBXNativeTarget：test仍PayLogAilabSimulatorTests（bundle local.paylog.ailab.simulatortests），另有唯一源的PayLogAilabSimulatorHost（bundle local.paylog.ailab.simulatorhost）。host用HostApp.swift.txt生成8行SwiftUI App，只显示Color.clear，无账本/持久化/模型/网络/权限/entitlement配置；仅自动生成UI生命周期plist。test对host有真实target dependency和TestTargetID，scheme明确构建host，TEST_HOST/BUNDLE_LOADER指同Products的真实App。空team、禁签名、arm64/iOS27、Release/-O保持一致。新host身份与正式finance无关，不读取既有finance数据。

7ab86817是source-list baseline：test模块canonical6+生产9+生成入口1=16源不变；host模块另1源，总17编译输入。40来源文件是原39+新HostApp模板；不是增加第十个生产源。九不是永久产品契约；未来canonical run.sh增加共享shim时必须root显式重新冻结清单/proof/membership，不递归搜全repo，也不能继续声称旧九源覆盖新增业务。

verify_reuse.py从固定Git基线机械生成/逆变换Main/Env/Golden/run.sh；Probes/Lab/Corpus、九源、八旧corpus、十golden逐字节不变。每次audit/build/run独立核执行工具Git HEAD和40文件Git原字节，Git对象读取显式--no-replace-objects。自报profile/GeneratedEntry SHA自洽不足以通过。Main只有一份P1→P10注册和一次runner调用，原smoke、调用、顺序、参数、输出、判分和报告正文保持。Mac默认命令/退出不变；sim拒绝update-golden/root覆盖。

`backend.py prepare --source-root <frozen-tree> --scratch <fresh-private-tmp-dir>`只生成工程/host与test源/profile，不编译。host/build起初null，不能宣称host可运行。root独立审后另分槽，才可`build --profile ... --build-slot ...`。本次新方案不复制原App。build必须fresh Products；真实Xcode exit与后置gate分列保存。Xcode0后先核host实际Info/arm64/模块/类型与完整树，核真实两份SwiftFileList及各自编译命令唯一绑定：test16、host1，不能跨模块、遗漏、重复、直接额外Swift源或额外response输入。原始filelist与编译命令哈希纳入build记录，运行前再次核验；合成策略不能当实际编译证明。

实际xctestrun仍须单配置/单test target、准确bundle/Info/executable/模块、Only唯一canonical入口且无Skip；实际linker -bundle_loader须指新真实host。Products/host越界、坏/循环symlink仍拒绝。当前旧同SDK参考的缺IsUITestBundle默认false及SDK/system DYLD字段兼容仍待新target真实产物，不预先放宽。系统路径将由root审精确literal/字段和受信Xcode/实际runtime构建身份，自有代码/custom路径继续字节门；不会递归封存所有OS传递依赖或虚构不存在的文件SHA。

未来`run.sh --backend ios-simulator --check`仍需显式profile/UDID/build槽/model槽，无自动Mac fallback。每次先复核源/双模块Products/host/实际执行图。Swift入口从canonical Main的#filePath锚定真实源，不能偷偷退读另一container副本；不可读就失败。实际Bundle.main ID与可执行SHA必须匹配已验的独立host。preflight只0 probes/0 requests，普通编译/启动不等于模型可用；真实full须P1–P10完整原Golden比较、runner/Xcode均0和所有身份稳定，golden只能root逐格审差异后另行更新。

可捕获KeyboardInterrupt/SystemExit仍尽力导出已有raw、写false/unknown/interrupted并原异常同实例重抛；导出/sidecar/log读取错误不覆盖原中断。SIGKILL/断电无法保证finally，须另批只读恢复新目录，标记incomplete/false，不能拼旧趟或补成功。磁盘>=8GiB与root窗口仍必须满足，禁止保护机；本轮只有Python/合成控制，未执行新host恢复/模型。

N1独立审补强：逐条核同模块的所有含源文件编译命令，不能只找到预期FileList的那一条就跳过其他同模块任务。只含批准源的frontend子任务可保留并记录；另起的额外Swift源或未知response拒绝。两模块每条source invocation的输入与命令SHA均进build绑定。此策略的真实driver日志兼容性仍待实际build，未把合成通过当作Swift编译证明。

909复审续补：同模块的`-filelist`/`-primary-filelist`来源列表形态（含等号写法）明确拒绝，不能在没有direct/@输入时静默跳过，也不能混入已绑定driver。现阶段仅批准已验证的@SwiftFileList与批准源direct子任务；真实driver如用其他列表形态必须保留失败再独立核实，不据合成控制宣称兼容。

首趟真实59fe build记录为Xcode65/wrapper2：Testing不接受Suite上的冗余available，且Xcode只新增四个空workspace目录。本版移除该入口标注，保持deployment27/内部约束；prepare仅预建实际四目录并纳严格tree，不忽略任何未知文件。真实log还证明driver/Requirements/Compilation三种wrapper复用同一swiftc与FileList；仅SwiftDriver作唯一canonical，两个已知子角色各验同compiler/response并绑SHA，未知角色和N1额外源仍拒绝。此修订本身未重新编译。

50d第二次真实编译Xcode0/wrapper2，原件保留；本版修后置读者，尚未重编。host/test均从nm定义符号经官方swift-demangle逐行精确匹配module/type、App conformance或唯一canonical签名；原压缩raw名称不能据substring判断。UI-test字段仅缺省或显式false；本次确证的五个SDK/system loader组件按环境key和完整literal固定，__XPC/DYLD未知key/额外组件/错宏/改库名/越界仍拒。所选Xcode compiler/SDK需与两实际driver绑定，平台/Xcode/SDK/注入库/host OS与RPAC实体（存在时）SHA绑定并重核；RPAC仅逻辑来源时sha=null。App内缺XCTestBundleInject记录为Xcode逻辑注入路径、绑定SDK真实库，绝不宣称已嵌入或加载。实际runtime注入/Products变化仍待真实preflight；旧50d40工具SHA已嵌Entry，不重盖旧Products冒称新源码，下一轮必须fresh build。
