//
//  FLWTabModule.h
//  3D Float for iOS
//
//  底部 Tab 的通用模块协议 —— 这是「以后会增加其他模块」的关键设计。
//  新增一个功能页，只需新建一个实现 <FLWTabModule> 的类，然后注册进
//  FLWTabBar.modules 即可，面板容器无需改动任何代码。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@protocol FLWTabModule <NSObject>

@required
/// Tab 标题（如「主题」）
@property (nonatomic, readonly, copy) NSString *title;
/// Tab 英文副标题（如「THEME」）
@property (nonatomic, readonly, copy) NSString *subtitle;
/// Tab 图标（建议模板渲染 25x25）
@property (nonatomic, readonly, strong) UIImage *icon;
/// 模块内容视图；容器会把它铺满内容区（自动处理 3D 变换与横竖屏）
@property (nonatomic, readonly, strong) UIView *contentView;

@optional
/// 模块即将显示 / 已经显示 / 即将隐藏，用于懒加载与释放资源
- (void)moduleWillAppear;
- (void)moduleDidAppear;
- (void)moduleWillDisappear;

/// 模块自己处理 3D 灵敏度滑杆以外的交互时可用（默认由容器统一处理）
@property (nonatomic, readonly, assign) BOOL prefersTransparentBackground;

@end

NS_ASSUME_NONNULL_END
