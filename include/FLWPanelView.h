//
//  FLWPanelView.h
//  3D Float for iOS
//
//  主面板 —— 1:1 复刻安卓 Window3D.h 的 AETHER 设置面板。
//  内部使用固定 1000x600 虚拟画布（与安卓完全一致），由外部 CATransform3D 缩放。
//  内容用 CoreGraphics 绘制（与 ImGui 逐图元绘制等价），主题卡用真实立绘，
//  底部 Tab 与滑块 thumb 使用 iOS 26 原生液态玻璃 UIVisualEffectView。
//

#import <UIKit/UIKit.h>
#import "FLWTabModule.h"

NS_ASSUME_NONNULL_BEGIN

/// 控件 ID（与安卓 Window3D.h 一致，供外层处理触摸）
typedef NS_ENUM(NSInteger, FLWControlID) {
    FLWCtrlNone = -1,
    FLWCtrlClose = 1, FLWCtrlMin, FLWCtrlReset,
    FLWCtrlNav0, FLWCtrlNav1, FLWCtrlNav2,
    FLWCtrlCard0, FLWCtrlCard1, FLWCtrlCard2,
    FLWCtrlSeg0, FLWCtrlSeg1,
    FLWCtrlRain, FLWCtrl3D, FLWCtrlBlur,
    FLWCtrlS0, FLWCtrlS1, FLWCtrlS2, FLWCtrlS3,
    FLWCtrlRot, FLWCtrlExit
};

@interface FLWPanelView : UIView

/// 逻辑画布尺寸（固定，对齐安卓 W=1000 H=600）
@property (nonatomic, readonly) CGSize canvasSize;   // {1000,600}

/// 已注册模块（实现 FLWTabModule）
@property (nonatomic, strong) NSArray<id<FLWTabModule>> *modules;
@property (nonatomic, assign) NSInteger selectedIndex;

/// 与安卓版对应的可调参数
@property (nonatomic, assign) CGFloat menuSize;
@property (nonatomic, assign) CGFloat fontScale;
@property (nonatomic, assign) CGFloat alpha;
@property (nonatomic, assign) CGFloat baseAlpha;
@property (nonatomic, assign) BOOL lightGlass;
@property (nonatomic, assign) CGFloat spin;          // 3D 旋转灵敏度

/// 当前选中的主题 0/1/2
@property (nonatomic, assign) NSInteger theme;

/// 3D 立体开关（关掉后不再自动旋转/呼吸摆动）
@property (nonatomic, assign) BOOL enable3dSelf;

/// 注册新模块（追加并显示）
- (void)registerModule:(id<FLWTabModule>)module;
- (void)selectModuleAtIndex:(NSInteger)index;

/// 供 FLWFloatingWindow 调用的交互入口（逻辑坐标）
- (NSInteger)hitTestAtLogicPoint:(CGPoint)p;
- (BOOL)applySpinAtLogicPoint:(CGPoint)p;            // 拖动 3D 灵敏度滑杆
- (BOOL)applySliderAtLogicPoint:(CGPoint)p;          // 拖动外观滑杆
- (void)activateControl:(NSInteger)controlID;

@end

NS_ASSUME_NONNULL_END
