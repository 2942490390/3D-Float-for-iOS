//
//  FLWNativePageVC.h
//  3D Float for iOS (IPA 全屏版)
//
//  IPA 每个 tab 的宿主控制器：内部包一层 FLWThemePanelView（统一 AETHER 面板），
//  保留系统底部 UITabBarController 的液态玻璃底栏。dylib 不使用本类。
//

#import <UIKit/UIKit.h>

@interface FLWNativePageVC : UIViewController
/// 0=视觉  1=设置  2=主题
@property (nonatomic, assign) NSInteger pageIndex;
/// 面板侧栏导航回调（用于同步底栏 selectedIndex）
@property (nonatomic, copy, nullable) void (^onNavigate)(NSInteger page);
@end
