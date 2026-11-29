//
//  AppDelegate.m
//  3D Float for iOS (IPA 全屏版)
//
//  IPA 版本是全屏 App：根控制器直接展示 3D 面板（不是悬浮窗）。
//  悬浮窗能力仅由 dylib(tweak) 版本提供。
//

#import "AppDelegate.h"
#import "FLWFullscreenVC.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window=[[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    FLWFullscreenVC *vc=[[FLWFullscreenVC alloc] init];
    self.window.rootViewController=vc;
    [self.window makeKeyAndVisible];
    return YES;
}

@end
