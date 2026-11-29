//
//  Tweak.xm
//  3D Float for iOS —— dylib (越狱 tweak) 入口
//
//  注入 SpringBoard 后，在桌面显示 3D 悬浮窗。
//  用音量键控制显隐（对齐安卓版：音量- 隐藏 / 音量+ 显示）。
//
//  编译：make package  （Theos，产出 .deb，内含 dylib）
//

#import <UIKit/UIKit.h>
#import "FLWFloatingWindow.h"

static FLWFloatingWindow *gFloatWindow = nil;

#pragma mark - 状态栏/桌面就绪后展示浮层

%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    // 延迟到 UI 初始化完成后再创建浮层，避免早期 window 环境未就绪
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!gFloatWindow) gFloatWindow = [FLWFloatingWindow shared];
        [gFloatWindow show];
    });
}

%end

#pragma mark - 音量键：音量- 隐藏 / 音量+ 显示

// 通过监听系统音量变化来间接捕获音量键（无需私有 API hook）
static float lastVolume = -1.0;

static void observeVolume(void) {
    [[NSNotificationCenter defaultCenter] addObserverForName:@"AVSystemController_SystemVolumeDidChangeNotification"
        object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
        float v = [[[note userInfo] objectForKey:@"AVSystemController_AudioVolumeNotificationParameter"] floatValue];
        if (lastVolume < 0.0) { lastVolume = v; return; }
        if (v < lastVolume) {
            [gFloatWindow hidePanel];
        } else if (v > lastVolume) {
            [gFloatWindow showPanel];
        }
        lastVolume = v;
    }];
}

%ctor {
    @autoreleasepool {
        observeVolume();
    }
}
