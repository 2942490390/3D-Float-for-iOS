//
//  FLWBottomNavBar.h
//  3D Float for iOS (IPA 全屏版)
//
//  独立的液态玻璃底部导航栏（视觉 / 设置 / 主题），与 3D 悬浮面板【分离】。
//  · iOS 26+ 用 UIGlassEffect / UIGlassContainerEffect；老系统退回毛玻璃。
//  · 点击 item 触发 -onSelect 回调，宿主对面板做淡入过渡切换页面。
//  · 宽度/位置随屏幕横竖屏自适应，安全区适配。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface FLWBottomNavBar : UIView

/// 当前选中项 0=视觉 1=设置 2=主题
@property (nonatomic, assign) NSInteger selectedIndex;
/// 选中回调
@property (nonatomic, copy, nullable) void (^onSelect)(NSInteger index);

/// 更新高亮（不触发回调）
- (void)setSelectedIndex:(NSInteger)index animated:(BOOL)animated;

@end

NS_ASSUME_NONNULL_END
