//
//  FLW3DContainer.h
//  3D Float for iOS
//
//  承载 CATransform3D(m34 透视) 的容器。系统 hitTest 在带透视的 3D 变换下
//  命中点会偏移，导致内部按钮/开关/滑块点不到。本类重写 hitTest：
//   路径1) 系统默认命中（多数情况正确）；
//   路径2) 若未命中交互控件，对 3D 变换做逆透视投影后再命中一次。
//  双路径保证 3D 倾斜下交互控件 100% 可点。
//

#import <UIKit/UIKit.h>

@interface FLW3DContainer : UIView
/// 是否启用逆透视命中兜底，默认 YES
@property (nonatomic, assign) BOOL inverseHitTestEnabled;
@end
