//
//  AppDelegate.m
//  3D Float for iOS (IPA demo host)
//
//  独立 App 版本：启动后展示同一个 3D 悬浮窗引擎。
//  这样无需越狱即可预览全部 UI/动画；dylib 版则注入 SpringBoard 在桌面显示。
//

#import "AppDelegate.h"
#import "FLWFloatingWindow.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.10 alpha:1.0];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"3D Float for iOS\n拖动面板旋转 · 底部切换模块\n音量键显隐（越狱版）";
    hint.numberOfLines = 0;
    hint.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
    hint.font = [UIFont systemFontOfSize:15];
    hint.textAlignment = NSTextAlignmentCenter;
    hint.frame = CGRectMake(20, 80, [UIScreen mainScreen].bounds.size.width - 40, 100);
    [root.view addSubview:hint];

    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

    // 展示 3D 悬浮窗（共享引擎）
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[FLWFloatingWindow shared] show];
    });
    return YES;
}

@end
