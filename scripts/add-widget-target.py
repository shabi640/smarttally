#!/usr/bin/env python3
"""给 finance.xcodeproj 加 PayLogWidgetExtension target（Widget Extension）。

历史工具：已于 2026-08 执行；现行共享清单以 pbxproj 为准（13 项）。

前提（与 HEAD c2e08ac 的 pbxproj 逐字对应）：
  · objectVersion = 77，经典 24 位十六进制 UUID；
  · 3 个既有 target：finance / financeTests / financeUITests；
  · finance 目录是 PBXFileSystemSynchronizedRootGroup（036B21E0…）。

改动清单（幂等：检测到已打过即退出）：
  1. PBXContainerItemProxy：app → widget 的代理；
  2. PBXFileReference：PayLogWidgetExtension.appex 产品引用（挂进 Products）；
  3. 新增 PBXBuildFile 段（本工程原本没有这个段）：appex 进 Embed 阶段；
  4. 新增 PBXCopyFilesBuildPhase 段：Embed Foundation Extensions（dstSubfolderSpec=13）；
  5. PBXFileSystemSynchronizedBuildFileExceptionSet ×2：
     a) PayLogWidget 目录里的 Info.plist 不进 widget target 的构建（INFOPLIST_FILE 指它）；
     b) finance 目录里的 6 个共享文件**加入** widget target（对非属主 target，
        membershipExceptions 语义是「加入」——与属主 target 的「排除」相反）；
  6. PBXFileSystemSynchronizedRootGroup：新增 PayLogWidget 目录；finance 目录挂上 5b；
  7. 三个空 build phase（Sources/Frameworks/Resources）+ PBXNativeTarget（widget）；
  8. app target：buildPhases 挂 Embed 阶段、dependencies 挂 widget 依赖；
  9. PBXProject.targets 挂 widget；mainGroup / Products 挂新引用；
 10. XCBuildConfiguration ×2 + XCConfigurationList（widget，Team 与 app target 一致）；
 11. app target 两个配置补 CODE_SIGN_ENTITLEMENTS。

运行前自动备份到 project.pbxproj.pre-widget.bak；回滚 = 拷回备份。
"""
import re
import shutil
import sys
from pathlib import Path

PBX = Path(__file__).resolve().parent.parent / "finance.xcodeproj" / "project.pbxproj"

# ---- 新对象的 UUID（24 位十六进制，与既有 03… 前缀错开，肉眼可识别本批次）----
APPEX_REF     = "CAFE00012EE0000000000001"  # PBXFileReference: .appex
WIDGET_GROUP  = "CAFE00022EE0000000000002"  # PBXFileSystemSynchronizedRootGroup: PayLogWidget
EXC_WIDGET    = "CAFE00032EE0000000000003"  # ExceptionSet: PayLogWidget/Info.plist 出 widget target
EXC_SHARED    = "CAFE00042EE0000000000004"  # ExceptionSet: finance 共享文件 入 widget target
WIDGET_TARGET = "CAFE00052EE0000000000005"  # PBXNativeTarget
CFG_LIST      = "CAFE00062EE0000000000006"  # XCConfigurationList
CFG_DEBUG     = "CAFE00072EE0000000000007"  # XCBuildConfiguration Debug
CFG_RELEASE   = "CAFE00082EE0000000000008"  # XCBuildConfiguration Release
PH_SOURCES    = "CAFE00092EE0000000000009"  # PBXSourcesBuildPhase
PH_FRAMEWORKS = "CAFE000A2EE000000000000A"  # PBXFrameworksBuildPhase
PH_RESOURCES  = "CAFE000B2EE000000000000B"  # PBXResourcesBuildPhase
PH_EMBED      = "CAFE000C2EE000000000000C"  # PBXCopyFilesBuildPhase (app target)
BF_EMBED      = "CAFE000D2EE000000000000D"  # PBXBuildFile: appex in Embed
PROXY         = "CAFE000E2EE000000000000E"  # PBXContainerItemProxy
DEP           = "CAFE000F2EE000000000000F"  # PBXTargetDependency

# finance/ 里共享给 widget 的文件（相对 finance 目录）
SHARED_FILES = [
    "Localization.swift",
    # ⭐ 译文表必须跟 Localization.swift 一起进来，两者是一套：
    #    `LocalizationTable` 只在这个生成文件里定义（没有 `#if` 包着），少了它
    #    widget 里 `L()` 编不过；而它单独进来又没人用。少加这一条 = fr/de/es/pt
    #    的 widget 文案全部回退英文（2026-08-13 之前就是这个状态）。
    "Localization+Translations.swift",
    "OpenQuickAddIntent.swift",
    "DraftHandoffRouter.swift",
    "TransactionSharedEntities.swift",
    "Services/WidgetSnapshotStore.swift",
]

APP_TARGET = "036B21DD2EDF071D00CB88BC"
PROJECT_OBJ = "036B21D62EDF071D00CB88BC"

def pbx_quote(s: str) -> str:
    """按 Xcode 自己的口径给 pbxproj 里的裸串加引号。

    Xcode 只让 `[A-Za-z0-9_$./]` 组成的串裸着写，其余一律加双引号 ——
    工程里现成的例子：`PayLogWidgetExtension.appex` 裸着，
    `"wrapper.app-extension"`（有 `-`）、`"$(inherited)"`（有括号）带引号。
    `Localization+Translations.swift` 里的 `+` 不在裸字符集里，必须引起来。
    """
    return s if re.fullmatch(r"[A-Za-z0-9_$./]+", s) else f'"{s}"'

def insert_after(text: str, anchor: str, addition: str) -> str:
    idx = text.index(anchor) + len(anchor)
    return text[:idx] + addition + text[idx:]

def checked_replace(text: str, old: str, new: str, label: str) -> str:
    assert text.count(old) == 1, f"锚点未唯一命中: {label} (count={text.count(old)})"
    return text.replace(old, new, 1)

def main() -> None:
    src = PBX.read_text()
    if "PayLogWidgetExtension" in src:
        print("已打过补丁，跳过。")
        return
    backup = PBX.with_suffix(".pbxproj.pre-widget.bak")
    shutil.copy2(PBX, backup)
    t = src

    # 1. PBXContainerItemProxy —— 挂在段首注释后
    t = insert_after(t, "/* Begin PBXContainerItemProxy section */\n", f"""\t\t{PROXY} /* PBXContainerItemProxy */ = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {PROJECT_OBJ} /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {WIDGET_TARGET};
\t\t\tremoteInfo = PayLogWidgetExtension;
\t\t}};
""")

    # 2. PBXFileReference —— appex 产品
    t = insert_after(t, "/* Begin PBXFileReference section */\n", f"""\t\t{APPEX_REF} /* PayLogWidgetExtension.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = PayLogWidgetExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
""")

    # 3. 新增 PBXBuildFile 段（放在 PBXContainerItemProxy 段之前）
    t = t.replace("/* Begin PBXContainerItemProxy section */", f"""/* Begin PBXBuildFile section */
\t\t{BF_EMBED} /* PayLogWidgetExtension.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {APPEX_REF} /* PayLogWidgetExtension.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */""", 1)

    # 4. 新增 PBXCopyFilesBuildPhase 段（放在 PBXFileReference 段之后）
    t = t.replace("/* End PBXFileReference section */", f"""/* End PBXFileReference section */

/* Begin PBXCopyFilesBuildPhase section */
\t\t{PH_EMBED} /* Embed Foundation Extensions */ = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{BF_EMBED} /* PayLogWidgetExtension.appex in Embed Foundation Extensions */,
\t\t\t);
\t\t\tname = "Embed Foundation Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXCopyFilesBuildPhase section */""", 1)

    # 5. 两个 ExceptionSet
    shared_lines = "".join(f"\t\t\t\t{pbx_quote(p)},\n" for p in SHARED_FILES)
    t = insert_after(t, "/* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */\n", f"""\t\t{EXC_WIDGET} /* Exceptions for "PayLogWidget" folder in "PayLogWidgetExtension" target */ = {{
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
\t\t\t\tInfo.plist,
\t\t\t);
\t\t\ttarget = {WIDGET_TARGET} /* PayLogWidgetExtension */;
\t\t}};
\t\t{EXC_SHARED} /* Exceptions for "finance" folder in "PayLogWidgetExtension" target */ = {{
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
{shared_lines}\t\t\t);
\t\t\ttarget = {WIDGET_TARGET} /* PayLogWidgetExtension */;
\t\t}};
""")

    # 6a. finance 根组挂上共享 ExceptionSet
    t = t.replace("""\t\t\texceptions = (
\t\t\t\t03AB0F3D2EE0F5AB000021B4 /* Exceptions for "finance" folder in "finance" target */,
\t\t\t);""", f"""\t\t\texceptions = (
\t\t\t\t03AB0F3D2EE0F5AB000021B4 /* Exceptions for "finance" folder in "finance" target */,
\t\t\t\t{EXC_SHARED} /* Exceptions for "finance" folder in "PayLogWidgetExtension" target */,
\t\t\t);""", 1)

    # 6b. 新增 PayLogWidget 根组
    t = insert_after(t, "/* Begin PBXFileSystemSynchronizedRootGroup section */\n", f"""\t\t{WIDGET_GROUP} /* PayLogWidget */ = {{
\t\t\tisa = PBXFileSystemSynchronizedRootGroup;
\t\t\texceptions = (
\t\t\t\t{EXC_WIDGET} /* Exceptions for "PayLogWidget" folder in "PayLogWidgetExtension" target */,
\t\t\t);
\t\t\tpath = PayLogWidget;
\t\t\tsourceTree = "<group>";
\t\t}};
""")

    # 7a. Frameworks phase（空）
    t = insert_after(t, "/* Begin PBXFrameworksBuildPhase section */\n", f"""\t\t{PH_FRAMEWORKS} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
""")

    # 7b. Sources phase（空 —— 文件由同步目录注入）
    t = insert_after(t, "/* Begin PBXSourcesBuildPhase section */\n", f"""\t\t{PH_SOURCES} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
""")

    # 7c. Resources phase（空）
    t = insert_after(t, "/* Begin PBXResourcesBuildPhase section */\n", f"""\t\t{PH_RESOURCES} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
""")

    # 7d. PBXNativeTarget（widget）
    t = insert_after(t, "/* Begin PBXNativeTarget section */\n", f"""\t\t{WIDGET_TARGET} /* PayLogWidgetExtension */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {CFG_LIST} /* Build configuration list for PBXNativeTarget "PayLogWidgetExtension" */;
\t\t\tbuildPhases = (
\t\t\t\t{PH_SOURCES} /* Sources */,
\t\t\t\t{PH_FRAMEWORKS} /* Frameworks */,
\t\t\t\t{PH_RESOURCES} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
\t\t\t\t{WIDGET_GROUP} /* PayLogWidget */,
\t\t\t);
\t\t\tname = PayLogWidgetExtension;
\t\t\tpackageProductDependencies = (
\t\t\t);
\t\t\tproductName = PayLogWidgetExtension;
\t\t\tproductReference = {APPEX_REF} /* PayLogWidgetExtension.appex */;
\t\t\tproductType = "com.apple.product-type.app-extension";
\t\t}};
""")

    # 8a. app target 的 buildPhases 挂 Embed 阶段
    t = t.replace("""\t\t\t\t036B21DC2EDF071D00CB88BC /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);""", f"""\t\t\t\t036B21DC2EDF071D00CB88BC /* Resources */,
\t\t\t\t{PH_EMBED} /* Embed Foundation Extensions */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t{DEP} /* PBXTargetDependency */,
\t\t\t);""", 1)

    # 9a. PBXProject.targets（锚在 targets 列表独有的「financeUITests 后紧跟 ); + };」上；
    # ⚠️ 别把 `};` 写进 f-string 的模板段 —— 之前一版在普通字符串里写 `}};` 导致静默不匹配）
    anchor_9a = "\t\t\t\t036B21F62EDF071E00CB88BC /* financeUITests */,\n\t\t\t);\n\t\t};\n/* End PBXProject section */"
    assert t.count(anchor_9a) == 1, "PBXProject.targets 锚点未命中"
    t = t.replace(anchor_9a,
                  f"\t\t\t\t036B21F62EDF071E00CB88BC /* financeUITests */,\n\t\t\t\t{WIDGET_TARGET} /* PayLogWidgetExtension */,\n\t\t\t);\n\t\t}};\n/* End PBXProject section */".replace("}};", "};"),
                  1)

    # 9b. mainGroup 挂 PayLogWidget 目录
    t = t.replace("""\t\t\t\t036B21FA2EDF071E00CB88BC /* financeUITests */,
\t\t\t\t036B21DF2EDF071D00CB88BC /* Products */,""", f"""\t\t\t\t036B21FA2EDF071E00CB88BC /* financeUITests */,
\t\t\t\t{WIDGET_GROUP} /* PayLogWidget */,
\t\t\t\t036B21DF2EDF071D00CB88BC /* Products */,""", 1)

    # 9c. Products 组挂 appex
    t = t.replace("""\t\t\t\t036B21F72EDF071E00CB88BC /* financeUITests.xctest */,
\t\t\t);
\t\t\tname = Products;""", f"""\t\t\t\t036B21F72EDF071E00CB88BC /* financeUITests.xctest */,
\t\t\t\t{APPEX_REF} /* PayLogWidgetExtension.appex */,
\t\t\t);
\t\t\tname = Products;""", 1)

    # 8b. PBXTargetDependency
    t = insert_after(t, "/* Begin PBXTargetDependency section */\n", f"""\t\t{DEP} /* PBXTargetDependency */ = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {WIDGET_TARGET} /* PayLogWidgetExtension */;
\t\t\ttargetProxy = {PROXY} /* PBXContainerItemProxy */;
\t\t}};
""")

    # 10. widget 的两份 XCBuildConfiguration + 配置表
    widget_settings = """\t\t\t\tCODE_SIGN_ENTITLEMENTS = PayLogWidget/PayLogWidget.entitlements;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tDEVELOPMENT_TEAM = U25TMS7M98;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tINFOPLIST_FILE = PayLogWidget/Info.plist;
\t\t\t\tINFOPLIST_KEY_CFBundleDisplayName = PayLog;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 26.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@executable_path/../../Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = mingzhouli.personal.finance.widget;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSKIP_INSTALL = YES;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "PAYLOG_WIDGET_EXT $(inherited)";
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";"""
    t = insert_after(t, "/* Begin XCBuildConfiguration section */\n", f"""\t\t{CFG_DEBUG} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{widget_settings}
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{CFG_RELEASE} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{widget_settings}
\t\t\t}};
\t\t\tname = Release;
\t\t}};
""")
    t = insert_after(t, "/* Begin XCConfigurationList section */\n", f"""\t\t{CFG_LIST} /* Build configuration list for PBXNativeTarget "PayLogWidgetExtension" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{CFG_DEBUG} /* Debug */,
\t\t\t\t{CFG_RELEASE} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
""")

    # 11. app target 两个配置补 entitlements（锚在 app 配置独有的行上）
    n = t.count("\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;")
    assert n == 2, f"app 配置锚点数不对: {n}"
    t = t.replace("\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;",
                  "\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;\n\t\t\t\tCODE_SIGN_ENTITLEMENTS = finance/finance.entitlements;")

    # ---- 落盘前整体自检：任何一处替换静默失手都在这里炸掉，绝不写出半成品 ----
    for label, needle, expect in [
        ("PBXProject.targets 挂 widget",      f"\t\t\t\t{WIDGET_TARGET} /* PayLogWidgetExtension */,\n\t\t\t);\n\t\t}};", 1),
        ("finance 组挂共享 ExceptionSet",      f"{EXC_SHARED} /* Exceptions for \"finance\" folder", 2),   # 定义处 + 引用处
        ("app buildPhases 挂 Embed",           f"{PH_EMBED} /* Embed Foundation Extensions */,", 1),
        ("app dependencies 挂 widget",         f"{DEP} /* PBXTargetDependency */,", 1),
        ("Products 挂 appex",                  f"{APPEX_REF} /* PayLogWidgetExtension.appex */,", 1),
        ("PayLogWidget 组被引用(mainGroup+widget target)", f"{WIDGET_GROUP} /* PayLogWidget */,", 2),
        ("widget 两份配置的编译条件",           'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "PAYLOG_WIDGET_EXT $(inherited)";', 2),
        ("app 两份配置的 entitlements",         "CODE_SIGN_ENTITLEMENTS = finance/finance.entitlements;", 2),
    ]:
        got = t.count(needle)
        assert got == expect, f"自检失败: {label} (期望 {expect} 处, 实得 {got})"

    PBX.write_text(t)
    print(f"补丁完成并通过自检。备份在 {backup}")

if __name__ == "__main__":
    sys.exit(main())
