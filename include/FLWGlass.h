//
//  FLWGlass.h
//  3D Float for iOS
//
//  原生液态玻璃（Liquid Glass）适配层。
//
//  iOS 26+ 提供原生 UIGlassEffect / UIGlassContainerEffect（见 Apple Developer
//  Documentation）：

//  - UIGlassEffect : UIVisualEffect，initWithStyle: (.clear / .regular)，
//                    属性 isInteractive、tintColor。
//  - UIGlassContainerEffect : 把多个玻璃元素合成一个连续效果（tab 栏连体用）。
//
//  由于这些类只在 iOS 26 SDK 才有头文件，而 tweak/dylib 通常针对较低 SDK 编译，
//  本层全部使用「运行时按类名/选择器动态调用」，不需要链接 iOS 26 头文件：
//    - 在 iOS 26 设备上 -> 自动使用真正的原生液态玻璃；
//    - 在 iOS 15~25 上   -> 自动降级为 UIBlurEffect(systemMaterial) + 描边高光，
//                          视觉上尽量贴近液态玻璃。
//
//  这样一份二进制同时兼容新旧系统，正是越狱 dylib 需要的特性。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 玻璃风格
typedef NS_ENUM(NSInteger, FLWGlassStyle) {
    FLWGlassStyleRegular = 0,   ///< 标准玻璃（对应 UIGlassEffectStyle.regular）
    FLWGlassStyleClear = 1,     ///< 清透玻璃（对应 .clear）
};

#pragma mark - 能力探测

/// 当前系统是否原生支持 UIGlassEffect（iOS 26+）
FOUNDATION_EXPORT BOOL FLWGlassNativeAvailable(void);

#pragma mark - 玻璃视图

/// 返回一个「液态玻璃」UIVisualEffectView：
/// iOS 26+ 用 UIGlassEffect（含 isInteractive/tintColor），否则降级 UIBlurEffect。
/// 调用方负责设置 frame / cornerRadius / 约束。
FOUNDATION_EXPORT UIVisualEffectView *FLWGlassEffectView(FLWGlassStyle style,
                                                        BOOL interactive,
                                                        UIColor * _Nullable tintColor);

/// 给 tab 栏这种「多个玻璃胶囊连在一起」的场景：iOS 26+ 用 UIGlassContainerEffect
/// 让相邻玻璃融合；低版本返回普通 UIVisualEffectView 容器。
FOUNDATION_EXPORT UIVisualEffectView *FLWGlassContainerView(void);

/// 把已有的 UIVisualEffectView 的 effect 原地升级为原生玻璃（若可用）。
/// 用于横竖屏切换后重建材质等场景。
FOUNDATION_EXPORT void FLWApplyGlassEffect(UIVisualEffectView *view,
                                           FLWGlassStyle style,
                                           BOOL interactive,
                                           UIColor * _Nullable tintColor);

/// 统一的高光描边：液态玻璃边缘那圈极淡的白色高光（新旧系统都叠加，增强质感）。
FOUNDATION_EXPORT void FLWApplyGlassHighlight(UIView *view, CGFloat cornerRadius);

NS_ASSUME_NONNULL_END
