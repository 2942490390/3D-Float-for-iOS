//
//  FLWPanelView.h
//  3D Float for iOS
//
//  主面板视图 —— 对应安卓版 Window3D 的内容区。
//  左侧导航栏（视觉/设置/主题/后续模块）+ 右侧内容区。
//  整体由 FLWFloatingWindow 施加 CATransform3D 做 3D 透视。
//

#import <UIKit/UIKit.h>
#import "FLWTabModule.h"

NS_ASSUME_NONNULL_BEGIN

@interface FLWPanelView : UIView

/// 已注册的模块（实现 FLWTabModule），默认内置视觉/设置/主题三个
@property (nonatomic, strong) NSArray<id<FLWTabModule>> *modules;

/// 当前选中模块索引
@property (nonatomic, assign) NSInteger selectedIndex;

/// 尺寸/透明度参数（与安卓版对应，供侧栏滑杆调整）
@property (nonatomic, assign) CGFloat menuSize;     ///< 0.8 ~ 1.15
@property (nonatomic, assign) CGFloat fontScale;    ///< 0.85 ~ 1.45
@property (nonatomic, assign) CGFloat alpha;        ///< 0.35 ~ 1.0

/// 是否浅色玻璃（YES=浅雾，NO=暗夜全息）
@property (nonatomic, assign) BOOL lightGlass;

/// 基础透明度（入场动画会在此之上叠加 0->1）
@property (nonatomic, assign) CGFloat baseAlpha;

/// 3D 灵敏度 0~1（由侧栏滑杆调整）
@property (nonatomic, assign) CGFloat spin;

/// 注册一个新模块（追加到末尾并立即刷新 tab 栏）
- (void)registerModule:(id<FLWTabModule>)module;

/// 选中指定模块
- (void)selectModuleAtIndex:(NSInteger)index;

@end

NS_ASSUME_NONNULL_END
