//
//  Tweak.m
//  3D Float for iOS —— dylib 入口（无 Logos 版本，可直接用 clang 编译）
//
//  ★ 稳定 + 交互：
//   1) constructor 只延迟显示【悬浮球】，绝不自动打开面板（避免宿主早期建复杂 UI 崩溃）。
//   2) 音量+ 打开菜单 / 音量- 隐藏菜单（原版功能），仅切面板开合，带异常保护。
//   3) 一切 UI 操作主线程 + @try，dispatch_once 防重复。
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "FLWFloatingWindow.h"
#import "FLWLog.h"

static FLWFloatingWindow *gFloatWindow = nil;
static BOOL flwShown = NO;
static float lastVolume = -1.0;

/// 只显示悬浮球，绝不自动打开面板
static void FLWShowOrbSafely(void) {
    if (flwShown) return;
    flwShown = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (!gFloatWindow) gFloatWindow = [FLWFloatingWindow shared];
            [gFloatWindow show];   // show 内部只建窗口 + 悬浮球
        } @catch (NSException *e) {
            FLWLog(@"[dylib] show orb failed: %@", e);
        }
    });
}

__attribute__((constructor))
static void FLWInit(void) {
    @autoreleasepool {
        FLWLogInit();
        FLWLog(@"[dylib] Tweak constructor 注入成功, 日志: %@", FLWLogFilePath());
        // 延迟 2.5s 让宿主 UI 环境稳定后，只挂出悬浮球；面板等用户点击/音量键。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            FLWShowOrbSafely();
        });

        // 音量+ 打开菜单 / 音量- 隐藏菜单（原版功能）
        @try {
            [[NSNotificationCenter defaultCenter] addObserverForName:@"AVSystemController_SystemVolumeDidChangeNotification"
                object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
                @try {
                    float v = [[[note userInfo] objectForKey:@"AVSystemController_AudioVolumeNotificationParameter"] floatValue];
                    if (lastVolume < 0.0) { lastVolume = v; return; }
                    if (!gFloatWindow) gFloatWindow = [FLWFloatingWindow shared];
                    if (v > lastVolume)      { FLWLog(@"[dylib] 音量+ -> 打开菜单"); [gFloatWindow showPanel]; }
                    else if (v < lastVolume) { FLWLog(@"[dylib] 音量- -> 隐藏菜单"); [gFloatWindow hidePanel]; }
                    lastVolume = v;
                } @catch (NSException *e) { FLWLog(@"[dylib] volume handler 异常: %@", e); }
            }];
        } @catch (NSException *e) { FLWLog(@"[dylib] volume observe failed: %@", e); }
    }
}
