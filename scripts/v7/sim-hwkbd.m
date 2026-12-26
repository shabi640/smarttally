// v7 · 关 / 开一台模拟器的「硬件键盘」（只动模拟器，不进 App，不属于任何 Xcode target；由 scripts/v7/sim-hwkbd.sh 现编现用）。
//
// 为什么要它：模拟器每次开机，CoreSimulator 都往里挂一个虚拟的外接键盘（模拟器日志里 backboardd 记「Keyboard attached」），
//   iOS 一见到「接着硬件键盘」就不画屏幕键盘，所以带键盘的页（改名、备注……）拍不出键盘、有的界面测试要碰运气。
//   这个状态不在任何 defaults / plist 里，每开一次机回来一次。详见 docs/v7/page-map/README.md「已知的坑」里键盘那一条。
// 它调的是 DeviceHub / Simulator 菜单「连接硬件键盘」背后的同一个方法：CoreSimulator 的 -[SimDevice setHardwareKeyboardEnabled:keyboardType:error:]。
//   ⚠️ 这是苹果的私有 API，随 Xcode / CoreSimulator 升级可能改名、改签名或没了。所以调之前先核：类 SimServiceContext 在不在、
//   设备对象有没有这个方法、方法的类型编码是不是 B32@0:8B16C20^@24（BOOL 返回、参数 BOOL + 一字节 + NSError **）；对不上就不调，退 6。
//   包装脚本 sim-hwkbd.sh 见到非 0 只会打一行警告、照常往下走（不拖累开机 / 拍图 / 测试）。
//
// 用法：sim-hwkbd <UDID> info|off|on [DeveloperDir]
//   info  只读：打印这台机器的名字、状态、私有方法在不在
//   off   关「硬件键盘」（keyboardType 传 0）→ 屏幕键盘照常弹；on 反过来
//   DeveloperDir：Xcode 的 Developer 目录（包装脚本传 xcode-select -p 的结果）；不给就看环境变量 DEVELOPER_DIR，再不然回落到 /Applications/Xcode.app/Contents/Developer。
// 退出码：0 成功；64 参数不对；2 加载不了 CoreSimulator；3 连不上 CoreSimulator 服务；4 找不到这台机器；
//   5 调用了但失败（返回 NO）；6 私有接口没了或变样了（类 / 方法 / 类型编码对不上）。
// 手动编：clang -fobjc-arc -framework Foundation -o <输出> scripts/v7/sim-hwkbd.m
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

static const char *kSetterEncoding = "B32@0:8B16C20^@24";   // setHardwareKeyboardEnabled:keyboardType:error: 的类型编码（2026-12-06 在 Xcode 27.2 上量得）

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 3) { fprintf(stderr, "用法：sim-hwkbd <UDID> info|off|on [DeveloperDir]\n"); return 64; }
        NSString *cmd = [NSString stringWithUTF8String:argv[2]];
        BOOL isInfo = [cmd isEqualToString:@"info"];
        BOOL enable = [cmd isEqualToString:@"on"];
        if (!isInfo && !enable && ![cmd isEqualToString:@"off"]) { fprintf(stderr, "用法：第二个参数只认 info|off|on\n"); return 64; }

        NSString *devDir = nil;
        if (argc >= 4 && argv[3][0] != '\0') devDir = [NSString stringWithUTF8String:argv[3]];
        else if (getenv("DEVELOPER_DIR") && getenv("DEVELOPER_DIR")[0] != '\0') devDir = [NSString stringWithUTF8String:getenv("DEVELOPER_DIR")];
        else devDir = @"/Applications/Xcode.app/Contents/Developer";

        if (!dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW)) {
            fprintf(stderr, "加载不了 CoreSimulator 框架：%s\n", dlerror());
            return 2;
        }
        NSError *err = nil;
        Class ctxCls = NSClassFromString(@"SimServiceContext");
        SEL ctxSel = NSSelectorFromString(@"sharedServiceContextForDeveloperDir:error:");
        SEL setSel = NSSelectorFromString(@"defaultDeviceSetWithError:");
        if (!ctxCls || ![ctxCls respondsToSelector:ctxSel]) { fprintf(stderr, "CoreSimulator 里没有 SimServiceContext 或它的 sharedServiceContextForDeveloperDir:error:（私有接口变了）\n"); return 6; }
        id ctx = ((id (*)(Class, SEL, id, NSError **))objc_msgSend)(ctxCls, ctxSel, devDir, &err);
        if (!ctx) { fprintf(stderr, "连不上 CoreSimulator 服务（Developer 目录 %s）：%s\n", devDir.UTF8String, err.localizedDescription.UTF8String); return 3; }
        if (![ctx respondsToSelector:setSel]) { fprintf(stderr, "SimServiceContext 没有 defaultDeviceSetWithError:（私有接口变了）\n"); return 6; }
        id set = ((id (*)(id, SEL, NSError **))objc_msgSend)(ctx, setSel, &err);
        if (!set) { fprintf(stderr, "拿不到模拟器设备集：%s\n", err.localizedDescription.UTF8String); return 3; }
        SEL devsSel = NSSelectorFromString(@"devices");
        if (![set respondsToSelector:devsSel]) { fprintf(stderr, "设备集没有 devices（私有接口变了）\n"); return 6; }
        NSArray *devices = ((id (*)(id, SEL))objc_msgSend)(set, devsSel);

        SEL udidSel = NSSelectorFromString(@"UDID"), nameSel = NSSelectorFromString(@"name"), stateSel = NSSelectorFromString(@"stateString");
        NSString *want = [NSString stringWithUTF8String:argv[1]];
        id found = nil;
        for (id d in devices) {
            if (![d respondsToSelector:udidSel]) { fprintf(stderr, "设备对象没有 UDID（私有接口变了）\n"); return 6; }
            NSUUID *u = ((id (*)(id, SEL))objc_msgSend)(d, udidSel);
            if ([u.UUIDString caseInsensitiveCompare:want] == NSOrderedSame) { found = d; break; }
        }
        if (!found) { fprintf(stderr, "找不到编号 %s 的模拟器\n", argv[1]); return 4; }
        NSString *name = [found respondsToSelector:nameSel] ? ((id (*)(id, SEL))objc_msgSend)(found, nameSel) : @"?";
        NSString *state = [found respondsToSelector:stateSel] ? ((id (*)(id, SEL))objc_msgSend)(found, stateSel) : @"?";

        SEL kbSel = NSSelectorFromString(@"setHardwareKeyboardEnabled:keyboardType:error:");
        Method m = [found respondsToSelector:kbSel] ? class_getInstanceMethod(object_getClass(found), kbSel) : NULL;
        const char *enc = m ? method_getTypeEncoding(m) : NULL;
        BOOL apiOK = (enc != NULL && strcmp(enc, kSetterEncoding) == 0);
        if (isInfo) { printf("device: %s state: %s setHardwareKeyboardEnabled: %s\n", name.UTF8String, state.UTF8String, apiOK ? "available" : (m ? "signature changed" : "missing")); return 0; }
        if (!m) { fprintf(stderr, "设备对象没有 setHardwareKeyboardEnabled:keyboardType:error:（私有接口没了）\n"); return 6; }
        if (!apiOK) { fprintf(stderr, "setHardwareKeyboardEnabled:keyboardType:error: 的签名变了（现在是 %s，预期 %s），不敢调\n", enc ? enc : "?", kSetterEncoding); return 6; }

        BOOL ok = ((BOOL (*)(id, SEL, BOOL, unsigned char, NSError **))objc_msgSend)(found, kbSel, enable, 0, &err);
        if (!ok) { fprintf(stderr, "调用 setHardwareKeyboardEnabled:%s 失败（机器 %s，状态 %s）：%s\n", enable ? "YES" : "NO", name.UTF8String, state.UTF8String, err.localizedDescription.UTF8String); return 5; }
        printf("device: %s state: %s setHardwareKeyboardEnabled:%s -> ok\n", name.UTF8String, state.UTF8String, enable ? "YES" : "NO");
        return 0;
    }
}
