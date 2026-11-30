//
//  AppDelegate.m
//  3D Float for iOS (IPA 全屏版)
//
//  ★ 与 dylib 版完全一致：只有一个 3D 悬浮窗，壁纸在悬浮窗【内部】随面板立体变换；
//    悬浮窗外面是中性"桌面"背景，绝不再把壁纸铺满全屏（那是多余的大边框/最外层背景）。
//    IPA 与 dylib 的唯一区别：IPA 底部多一条系统 UITabBar（液态玻璃自动渲染）。
//

#import "AppDelegate.h"
#import "FLWTabBarController.h"
#import "FLWThemeStore.h"
#import "FLWLog.h"

@interface AppDelegate ()
@property (nonatomic, copy)   NSString *pendingIconName;   // b27：最新目标图标（去重）
@property (nonatomic, assign) BOOL iconSwitching;          // b27：串行化，避免并发被系统取消
@property (nonatomic, assign) NSInteger lastAppliedTheme;  // b27：防止重复切换
@end

@implementation AppDelegate

// ★★ b27 修复⑤（IPA 图标没正确更换）：
//   根因：原实现每次主题变化都 dispatch_async 直接 setAlternateIconName，用户快速
//   连点主题时多个调用并发/乱序，iOS 对短时间连续换图标会返回 3072 cancelled 并
//   静默丢弃，最终停留在中间某个主题 = "图标还是之前的"。
//   修复：① 记录最新目标名；② 串行队列（一次只发一个）；③ 已是目标则跳过；
//        ④ completion 失败/被取消则延迟重试，直到真正切到目标图标。
- (void)applyIconForTheme {
    if (@available(iOS 10.3, *)) {
        if (![[UIApplication sharedApplication] supportsAlternateIcons]) {
            FLWLog(@"[IPA] 设备不支持动态图标，跳过");
            return;
        }
        NSInteger th = [FLWThemeStore shared].theme;
        NSArray *names = @[@"Icon-Sunlit", @"Icon-Mist", @"Icon-Sakura"];
        NSString *name = names[MAX(0, MIN(2, th))];
        self.pendingIconName = name;
        [self pumpIconSwitch];
    }
}

// 串行泵：保证同一时刻只有一个 setAlternateIconName 在飞，结束后核对是否命中最新目标
- (void)pumpIconSwitch {
    if (self.iconSwitching) return;
    NSString *target = self.pendingIconName;
    if (!target) return;
    UIApplication *app = [UIApplication sharedApplication];
    // 已是目标图标（或默认态目标为 nil）则无需切换
    NSString *cur = app.alternateIconName;
    if ((cur && [cur isEqualToString:target]) || (!cur && [target length]==0)) {
        self.lastAppliedTheme = [FLWThemeStore shared].theme;
        return;
    }
    self.iconSwitching = YES;
    __weak typeof(self) ws = self;
    [app setAlternateIconName:target completionHandler:^(NSError * _Nullable error) {
        __strong typeof(self) s = ws; if (!s) return;
        s.iconSwitching = NO;
        if (error) {
            FLWLog(@"[IPA] setAlternateIconName 失败(将重试): %@", error);
            // 3072=被取消/节流，延迟重试，期间若目标已变会自动切换成新目标
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [ws pumpIconSwitch]; });
        } else {
            s.lastAppliedTheme = [FLWThemeStore shared].theme;
            FLWLog(@"[IPA] App 图标已切换为 %@", target);
            // 若切换期间主题又变了，继续泵到最新目标
            if (![target isEqualToString:s.pendingIconName]) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ [ws pumpIconSwitch]; });
            }
        }
    }];
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    FLWLogInit();
    FLWLog(@"[IPA] App 启动, 日志文件: %@", FLWLogFilePath());
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    // 中性"桌面"背景（像越狱主屏的深色壁纸），悬浮窗浮在其上，突出单窗口层次。
    if (@available(iOS 13.0, *)) {
        self.window.backgroundColor = [UIColor colorWithRed:0.09 green:0.11 blue:0.19 alpha:1.0];
    } else {
        self.window.backgroundColor = [UIColor colorWithRed:0.09 green:0.11 blue:0.19 alpha:1.0];
    }
    if (@available(iOS 13.0, *)) {
        self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    }

    FLWTabBarController *tabs = [[FLWTabBarController alloc] init];
    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];

    // ★ b30：只监听【用户主动点主题卡】发出的独立通知，不再监听壁纸通知。
    //   上传背景图片也发 FLWThemeWallpaperDidChange，但那不该换图标弹窗。
    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(themeDidChange:) name:@"FLWAppIconDidChange" object:nil];
    // ★ b30 修复：启动时【绝不】调用 setAlternateIconName。
    //   根因：iOS 只要图标名发生变化（首次安装 nil -> Icon-Sakura）就会弹出系统级
    //   "App 图标已更新"确认弹窗，且无法在代码里静默。用户没有手动设置也弹，就是
    //   因为这里启动期主动换了图标。
    //   依据：b28 起默认主图标 AppIcon.png 已是樱白立绘，与默认主题 theme=2（樱白）
    //   天然一致；首次打开显示的主图标本来就对，无需调用 setAlternateIconName。
    //   之后只有用户手动点击主题卡（themeTapped 发 FLWThemeWallpaperDidChange）时
    //   才走 themeDidChange -> applyIconForTheme 换图标，此时弹窗是用户主动操作的
    //   正常 iOS 行为，不是"莫名其妙弹窗"。
    return YES;
}

- (void)themeDidChange:(NSNotification *)n {
    FLWLog(@"[IPA] 收到主题切换通知, 更新 App 图标");
    // 内部已串行化+去重，直接调用即可，避免并发乱序
    [self applyIconForTheme];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
