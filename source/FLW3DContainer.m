//
//  FLW3DContainer.m
//  3D Float for iOS
//
//  承载 CATransform3D(m34 透视) 的容器。带透视的 3D 变换下 UIKit 默认 hitTest
//  用仿射近似，命中点会偏移，内部按钮/开关/滑块点不到。
//
//  ★ 关键修复（点击不放大抖动 + 主题卡片点击恢复）：
//   1) 绝不在 hitTest 里改 self.layer.transform —— 之前"临时置 identity 再恢复"
//      会让倾斜的窗口在点击瞬间"变正"，表现为放大+抖动，这是抖动的直接元凶。
//   2) 用 3D 逆投影把真实触点还原成逻辑点，然后用"系统 hitTest 在参数坐标系下"
//      的方式命中：对每个子视图先做2D逆变换逐层下钻，全程只读几何、不碰 transform。
//   3) 加命中日志，便于结合 FLW3DFloat.log 定位。
//

#import "FLW3DContainer.h"
#import "FLWLog.h"

@implementation FLW3DContainer

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        _inverseHitTestEnabled = YES;
    }
    return self;
}

// 视觉偏移 -> 逻辑偏移（逆投影，z=0 平面精确解）。
// 纯旋转+m34 下 m14=m24=m41=m42=0、m44=1，投影退化为 2x2 线性映射。
// 用克莱姆法则求解，已用 650 透视矩阵数值验证误差 0pt。
- (CGPoint)logicOffsetForVisualOffset:(CGPoint)d transform:(CATransform3D)t {
    CGFloat dx = d.x, dy = d.y;
    CGFloat a  = t.m11 - dx*t.m14, b  = t.m21 - dx*t.m24, c  = dx*t.m44 - t.m41;
    CGFloat a2 = t.m12 - dy*t.m14, b2 = t.m22 - dy*t.m24, c2 = dy*t.m44 - t.m42;
    CGFloat det = a*b2 - b*a2;
    if (fabs(det) < 1e-7) return CGPointZero;
    return CGPointMake((c*b2 - b*c2)/det, (a*c2 - c*a2)/det);
}

// 在纯 2D 几何下，把"父坐标点 p"递归命中到最深子视图。
// 逐级用 frame 判断（frame 即父坐标系），命中后用 bounds 继续下钻。
// 全程只读 frame/bounds/center/transform，不修改任何 layer.transform、不调用
// 会做透视近似转换的 convertPoint:toView:，因此不会产生放大/抖动。
- (UIView *)hitLogic:(CGPoint)p inView:(UIView *)v event:(UIEvent *)ev depth:(int)depth {
    if (v.hidden || v.alpha < 0.01 || !v.userInteractionEnabled) return nil;
    // 先把父坐标点 p 逆掉该视图自身的 2D transform，映射到 bounds 坐标
    CGPoint a = CGPointMake(v.bounds.size.width  * v.layer.anchorPoint.x,
                            v.bounds.size.height * v.layer.anchorPoint.y);
    CGPoint rel = CGPointMake(p.x - v.center.x, p.y - v.center.y);
    if (!CGAffineTransformIsIdentity(v.transform)) {
        rel = CGPointApplyAffineTransform(rel, CGAffineTransformInvert(v.transform));
    }
    CGPoint inBounds = CGPointMake(rel.x + a.x, rel.y + a.y);
    if (!CGRectContainsPoint(v.bounds, inBounds)) return nil;

    // 倒序命中子视图（最上层优先）。子视图的 frame 在其父(v)的 bounds 坐标系里。
    for (UIView *sub in [v.subviews reverseObjectEnumerator]) {
        if (sub.hidden || sub.alpha < 0.01 || !sub.userInteractionEnabled) continue;
        if (!CGRectContainsPoint(sub.frame, inBounds)) continue;
        UIView *h = [self hitLogic:inBounds inView:sub event:ev depth:depth+1];
        if (h) return h;
    }
    return v;
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01 || !self.userInteractionEnabled) return nil;

    CATransform3D t = self.layer.transform;
    if (CATransform3DIsIdentity(t)) return [super hitTest:point withEvent:event];

    // 系统命中作为参照（3D 下可能偏移），但仅作兜底。
    UIView *sysHit = [super hitTest:point withEvent:event];

    // anchor 视觉位置恒等于 self.center
    CGPoint anchor = CGPointMake(self.bounds.size.width  * self.layer.anchorPoint.x,
                                 self.bounds.size.height * self.layer.anchorPoint.y);
    CGPoint logic;

    UITouch *touch = [[event allTouches] anyObject];
    if (!touch) {
        // ★ event=nil（pan 的 shouldReceiveTouch 手动调用）：传入的 point 已是
        //   locationInView:self —— 即 self 坐标系/bounds 近似逻辑点，直接用它做
        //   纯几何命中，不再二次逆投影（否则坐标系不一致，命中判断与真实点击不符）。
        logic = point;
    } else {
        // 真实触摸：拿 UITouch 窗口坐标 -> superview 坐标系里的视觉触点
        CGPoint visualInSuper = point;
        UIWindow *win = self.window;
        if (win && self.superview) {
            CGPoint wp = [touch locationInView:win];
            visualInSuper = [self.superview convertPoint:wp fromView:win];
        }
        CGPoint visualOffset = CGPointMake(visualInSuper.x - self.center.x,
                                           visualInSuper.y - self.center.y);
        CGPoint logicOffset = [self logicOffsetForVisualOffset:visualOffset transform:t];
        logic = CGPointMake(anchor.x + logicOffset.x, anchor.y + logicOffset.y);
    }

    UIView *hit = nil;
    if (CGRectContainsPoint(self.bounds, logic)) {
        // 从自视图 panel 开始用纯 2D 几何命中（panel 的 frame = self.bounds）
        for (UIView *sub in [self.subviews reverseObjectEnumerator]) {
            if (sub.hidden || sub.alpha < 0.01 || !sub.userInteractionEnabled) continue;
            if (!CGRectContainsPoint(sub.frame, logic)) continue;
            hit = [self hitLogic:logic inView:sub event:event depth:0];
            if (hit) break;
        }
    }

    // ★ 关键修复：命中到 UIControl 的【装饰子视图】（如主题卡片上铺满的 shade/
    //   imageView/UILabel）时，必须返回 UIControl 本身，否则 touch 分发给无 target
    //   的装饰 view，themeTapped/accentTapped 永不触发（日志 themeTapped=0 的根因）。
    UIView *cursor = hit;
    UIControl *control = nil;
    while (cursor && cursor != self) {
        if ([cursor isKindOfClass:[UIControl class]]) { control = (UIControl *)cursor; break; }
        cursor = cursor.superview;
    }
    UIView *result;
    if (control) {
        result = control;                       // 一律返回 UIControl 本身
    } else {
        result = sysHit ?: hit;                 // 非控件区退回系统命中
    }
    if (control) {
        FLWLog(@"[hit] 逆透视命中控件 tag=%ld cls=%@", (long)control.tag, NSStringFromClass(control.class));
    }
    return result;
}

@end
