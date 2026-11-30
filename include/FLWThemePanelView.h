//
//  FLWThemePanelView.h
//  3D Float for iOS
//
//  统一的 AETHER 面板视图（对齐效果图 1/2/3）：
//   · 【单窗口单边框】整块面板只有一层液态玻璃边框；内部导航/卡片用半透明色块，
//     不再各自套毛玻璃，避免"嵌套多个窗口"的观感。
//   · 【壁纸叠加背景】面板玻璃底层铺一张主题立绘壁纸（透明度可调），透出后面屏幕，
//     而不是纯白/纯黑。
//   · 横屏：左侧竖排导航栏；竖屏：顶部横向导航栏（对齐 VansonCLI 竖屏）。
//   · 所有原版功能真实可用：主题切换、强调色、下雨特效、菜单大小/字体/透明度、
//     3D 旋转、载入配置、FPS、帧率、薄雾/磨砂、设置页操作。
//

#import <UIKit/UIKit.h>

@interface FLWThemePanelView : UIView

/// 0=视觉  1=设置  2=主题（默认 2）
@property (nonatomic, assign) NSInteger pageIndex;
/// 是否显示内置侧栏/顶栏（dylib=YES；IPA 用底栏时可设 NO）
@property (nonatomic, assign) BOOL showsSidebar;
/// 是否显示右上角关闭按钮（dylib=YES）
@property (nonatomic, assign) BOOL showCloseButton;
/// 导航切换回调（dylib 内切换页面 / IPA 同步底栏 selectedIndex）
@property (nonatomic, copy, nullable) void (^onNavigate)(NSInteger page);
/// 关闭按钮回调（收起面板回到悬浮球）
@property (nonatomic, copy, nullable) void (^onClose)(void);
/// 配置变更回调（菜单大小/透明度等变化后，宿主据此刷新自身；不再承载 3D 倾斜）
@property (nonatomic, copy, nullable) void (^onConfigChanged)(void);
/// 上传背景图回调：宿主负责 present 系统相册选择器，选完图后调用
/// [panel setCustomBackgroundImage:img]；用户取消/非图片时什么都不做。
@property (nonatomic, copy, nullable) void (^onPickImage)(void);
/// 设置用户上传的自定义背景图（nil=恢复内置主题图）。面板会立即刷新壁纸。
- (void)setCustomBackgroundImage:(nullable UIImage *)image;

/// 手动同步当前主题状态到控件（壁纸/强调色/开关/滑块）
- (void)syncFromStore;

/// b27：面板即将显示时刷新下雨特效（重建被离屏暂停的雨滴动画）
- (void)refreshRain;

/// 把当前窗口 yaw 同步到"3D旋转"只读进度条（实时显示倾斜角，不可拖动）
- (void)syncTiltIndicator:(CGFloat)yaw;

/// 传感器重力姿态：roll/pitch 为 [-1,1] 的设备姿态增量（来自 CoreMotion）。
/// 与手动 3D 旋转共同驱动"空间场景"的 3D 透视（各 z 深度图层自动产生视差）。
- (void)setParallaxRoll:(CGFloat)roll pitch:(CGFloat)pitch;

/// 手动 3D 旋转联动空间场景：宿主拖动窗口 / 倾斜滑块时调用，yaw/pitch 为弧度。
/// 与传感器姿态合成为同一个场景观察角 —— 二者都让背景立体感随之变化。
- (void)setSceneYaw:(CGFloat)yaw pitch:(CGFloat)pitch;

/// 当前是否启用 3D 立体（关闭时场景透视与面板倾斜归零）
- (BOOL)is3DEnabled;

@end
