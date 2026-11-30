//
//  FLWTabBarController.m
//  3D Float for iOS (IPA 全屏版)
//
//  ★ 对齐 VansonMod 参考包的纯系统原生路线：
//   · 底栏 = 系统 UITabBarController，液态玻璃由系统自动渲染（规则1）。
//   · 不做任何手动 insertSubview 自定义转场 —— 那会破坏系统视图层级导致白屏。
//   · 页面切换用系统默认（系统自带淡入），丝滑且稳定。
//   · appearance 用 configureWithDefaultBackground，不设纯色 backgroundColor。
//

#import "FLWTabBarController.h"
#import "FLWNativePageVC.h"

@interface FLWTabBarController ()
@end

@implementation FLWTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];

    NSArray *titles  = @[@"视觉", @"设置", @"主题"];
    NSArray *symbols = @[@"eye", @"gearshape", @"paintbrush"];
    NSMutableArray *vcs = [NSMutableArray arrayWithCapacity:3];
    for (NSInteger i = 0; i < 3; i++) {
        FLWNativePageVC *vc = [[FLWNativePageVC alloc] init];
        vc.pageIndex = i;
        vc.title = titles[i];
        __weak typeof(self) ws = self;
        // 面板侧栏点击 -> 同步切换底部 tab（保持侧栏与底栏一致）
        vc.onNavigate = ^(NSInteger page){
            if (page >= 0 && page <= 2) ws.selectedIndex = page;
        };
        vc.tabBarItem = [[UITabBarItem alloc] initWithTitle:titles[i]
                                                      image:[UIImage systemImageNamed:symbols[i]]
                                                        tag:i];
        [vcs addObject:vc];
    }
    self.viewControllers = vcs;

    // 默认停在「主题」页（与视频/参考图一致）
    self.selectedIndex = 2;

    // 系统默认背景 = 液态玻璃能显示的关键；切勿设 backgroundColor / barTintColor。
    if (@available(iOS 13.0, *)) {
        UITabBarAppearance *appearance = [[UITabBarAppearance alloc] init];
        [appearance configureWithDefaultBackground];
        self.tabBar.standardAppearance = appearance;
        self.tabBar.scrollEdgeAppearance = appearance;
    }
}

@end
