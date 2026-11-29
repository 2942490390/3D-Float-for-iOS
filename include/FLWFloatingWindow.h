//
//  FLWFloatingWindow.h
//  3D Float for iOS
//
//  3D 悬浮窗总控制器 —— 对应安卓版 Window3D::Frame/HandlePanel 的主循环。
//    · 高 windowLevel 的 UIWindow，浮在桌面/其它 App 之上
//    · CATransform3D 透视：拖空白处旋转（yaw/pitch），松手惯性衰减
//    · 空闲时轻微自动摆动（呼吸感），入场缩放淡入
//    · 收起为右侧小圆点（Orb），点击/音量+ 重新展开
//    · 横竖屏切换自动重算尺寸与中心
//
//  两种宿主：
//    1) dylib(tweak)：共享实例单例，注入 SpringBoard 后调用 +show。
//    2) IPA(App)：AppDelegate 里调用 +show 展示演示浮层。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FLWFloatingWindow : NSObject

/// 单例
+ (instancetype)shared;

/// 显示悬浮窗（若已显示则置前）
- (void)show;
/// 隐藏为小圆点
- (void)hide;
/// 完全销毁悬浮窗（退出菜单二次确认后调用）
- (void)dismiss;

/// 视角复位（绿点）
- (void)resetView;

/// 便捷：音量+/音量- 语义
- (void)showPanel;
- (void)hidePanel;

@end

NS_ASSUME_NONNULL_END
