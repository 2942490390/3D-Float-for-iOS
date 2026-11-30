//
//  FLWThemeStore.h
//  3D Float for iOS
//
//  全局主题/参数状态单例。IPA 三个 tab 各有独立面板实例，dylib 悬浮窗又是一个实例；
//  所有面板读写同一份状态，保证「主题切换 / 开关 / 滑块」在任意页面都同步生效并持久化。
//

#import <Foundation/Foundation.h>

@class FLWPanelView;

NS_ASSUME_NONNULL_BEGIN

@interface FLWThemeStore : NSObject
+ (instancetype)shared;

@property (nonatomic, assign) NSInteger theme;          // 0/1/2 晴绿/薄雾/樱白
@property (nonatomic, assign) NSInteger accentIndex;    // 0/1/2 强调色
@property (nonatomic, assign) BOOL rainFX;
@property (nonatomic, assign) BOOL darkSkin;            // 浅雾/暗夜
@property (nonatomic, assign) BOOL enable3dSelf;
@property (nonatomic, assign) CGFloat menuSize;
@property (nonatomic, assign) CGFloat fontScale;
@property (nonatomic, assign) CGFloat menuAlpha;
@property (nonatomic, assign) CGFloat bgImageOpacity;   // 背景图片叠底透明度
@property (nonatomic, assign) CGFloat fps;
@property (nonatomic, assign) CGFloat spin;

/// 持久化当前属性到 NSUserDefaults
- (void)persist;
/// 从 NSUserDefaults 重新载入
- (void)load;

/// 从某个面板把当前参数存入单例（用户交互后调用，KVC 无编译期类依赖）
- (void)saveFromPanel:(id)panel;
/// 把单例参数应用到某个面板（页面出现 / 面板创建后调用）
- (void)applyToPanel:(id)panel;

@end

NS_ASSUME_NONNULL_END
