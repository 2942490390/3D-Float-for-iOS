//
//  FLWPanelView.h
//  3D Float for iOS
//
//  主面板 —— 1:1 复刻参考图里 AETHER 设置面板（固定 1000x600 逻辑画布）。
//  · 面板自身透明、无黑底；液态玻璃作为底材，UI 画在其上的独立画布。
//  · 面板背景 = 主题立绘图片叠底，透明度可调（默认全透明 0）。
//  · 左侧竖排导航：视觉 / 设置 / 主题 + 3D 旋转（dylib 版本即用此侧边栏）。
//  · IPA 版本隐藏侧边栏，改用 FLWBottomNavBar 独立液态玻璃底部导航栏。
//

#import <UIKit/UIKit.h>
#import "FLWTabModule.h"

NS_ASSUME_NONNULL_BEGIN

/// 控件 ID（供外层处理触摸）
typedef NS_ENUM(NSInteger, FLWControlID) {
    FLWCtrlNone = -1,
    FLWCtrlClose = 1, FLWCtrlMin, FLWCtrlReset,
    FLWCtrlNav0, FLWCtrlNav1, FLWCtrlNav2,
    FLWCtrlCard0, FLWCtrlCard1, FLWCtrlCard2,
    FLWCtrlSeg0, FLWCtrlSeg1,
    FLWCtrlRain, FLWCtrl3D, FLWCtrlBlur,
    FLWCtrlAcc0, FLWCtrlAcc1, FLWCtrlAcc2,       // 强调色圆点
    FLWCtrlS0, FLWCtrlS1, FLWCtrlS2, FLWCtrlS3,  // 菜单大小/字体大小/菜单透明度/背景图片透明度
    FLWCtrlFPS,                                   // 帧率滑杆（展示）
    FLWCtrlRot, FLWCtrlExit,
    FLWCtrlSave, FLWCtrlLoad, FLWCtrlConnect, FLWCtrlQuit // 设置页按钮
};

@interface FLWPanelView : UIView

/// 逻辑画布尺寸（固定 1000x600，对齐参考图/安卓）
@property (nonatomic, readonly) CGSize canvasSize;

/// 已注册模块（实现 FLWTabModule）
@property (nonatomic, strong) NSArray<id<FLWTabModule>> *modules;
@property (nonatomic, assign) NSInteger selectedIndex;

#pragma mark - 主题参数（完整实现）
@property (nonatomic, assign) CGFloat menuSize;      // 菜单大小 0.8~1.35
@property (nonatomic, assign) CGFloat fontScale;     // 字体大小 0.85~1.45
@property (nonatomic, assign) CGFloat menuAlpha;     // 菜单透明度（内容白纱）0.35~1
@property (nonatomic, assign) CGFloat bgImageOpacity;// ★ 背景图片叠底透明度，默认 0（全透明）
@property (nonatomic, assign) NSInteger accentIndex; // 强调色 0/1/2
@property (nonatomic, assign) BOOL rainFX;           // 下雨特效
@property (nonatomic, assign) BOOL darkSkin;         // 浅雾(NO)/暗夜全息(YES)
@property (nonatomic, assign) BOOL enable3dSelf;     // 3D 立体开关
@property (nonatomic, assign) NSInteger fps;         // 菜单帧率（展示 + 驱动 CADisplayLink）

/// 当前选中的主题 0/1/2（晴绿/薄雾/樱白）
@property (nonatomic, assign) NSInteger theme;

@property (nonatomic, assign) CGFloat spin;          // 3D 旋转灵敏度

/// 是否显示左侧竖排导航（dylib=YES，IPA=NO 使用独立底部导航栏）
@property (nonatomic, assign) BOOL showSidebar;

/// 页面切换回调（供独立底部导航栏同步高亮）
@property (nonatomic, copy, nullable) void (^onPageChanged)(NSInteger index);
/// 退出/关闭回调
@property (nonatomic, copy, nullable) void (^onExit)(void);
@property (nonatomic, copy, nullable) void (^onClose)(void);
@property (nonatomic, copy, nullable) void (^onReset)(void);
@property (nonatomic, copy, nullable) void (^onToast)(NSString *message);

/// 注册新模块（追加并显示）
- (void)registerModule:(id<FLWTabModule>)module;

/// 切换页面（带过渡动画）
- (void)selectModuleAtIndex:(NSInteger)index animated:(BOOL)animated;

/// 供宿主调用的交互入口（逻辑坐标）
- (NSInteger)hitTestAtLogicPoint:(CGPoint)p;
/// 拖动 3D 旋转手柄（逻辑坐标），返回是否命中
- (BOOL)applySpinAtLogicPoint:(CGPoint)p;
/// 拖动某个滑杆：control 为 FLWCtrlS0..S3 / FLWCtrlFPS，内部按 p.x 计算并更新对应参数
- (BOOL)dragSlider:(NSInteger)control atLogicPoint:(CGPoint)p;
- (void)activateControl:(NSInteger)controlID;
/// 内部提示（底部 toast）
- (void)showToast:(NSString *)message;

@end

NS_ASSUME_NONNULL_END
