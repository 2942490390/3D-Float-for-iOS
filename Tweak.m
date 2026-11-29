//
//  Tweak.m
//  3D Float for iOS —— dylib 入口（无 Logos 版本，可直接用 clang 编译）
//
//  这是 Tweak.xm 的等价实现：不依赖 Theos/Logos，用 +constructor + 通知监听
//  在 SpringBoard 里展示 3D 悬浮窗。适合在没有 Theos 的环境交叉编译出 dylib。
//  若用 Theos 构建，请改用 Tweak.xm（Makefile 已指向它）。
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "FLWFloatingWindow.h"

static FLWFloatingWindow *gFloatWindow = nil;
static float lastVolume = -1.0;

__attribute__((constructor))
static void FLWInit(void) {
    @autoreleasepool {
        // 应用/桌面就绪后展示浮层
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (!gFloatWindow) gFloatWindow = [FLWFloatingWindow shared];
                [gFloatWindow show];
            });
        }];

        // 音量键：音量- 隐藏 / 音量+ 显示
        [[NSNotificationCenter defaultCenter] addObserverForName:@"AVSystemController_SystemVolumeDidChangeNotification"
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            float v = [[[note userInfo] objectForKey:@"AVSystemController_AudioVolumeNotificationParameter"] floatValue];
            if (lastVolume < 0.0) { lastVolume = v; return; }
            if (v < lastVolume)      [gFloatWindow hidePanel];
            else if (v > lastVolume) [gFloatWindow showPanel];
            lastVolume = v;
        }];
    }
}
