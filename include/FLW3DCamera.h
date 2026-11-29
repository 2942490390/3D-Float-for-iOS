//
//  FLW3DCamera.h
//  3D Float for iOS
//
//  3D 透视相机 —— 移植自安卓版 jni/src/ui/Transform3D.h 的 Cam3D。
//  相机放在原点朝 +Z 看，面板中心在 (0,0,dist)。
//  面板局部坐标：x 向右，y 向下（和屏幕一致），z 向前（负值 = 远离相机）。
//
//  数学完全对齐安卓版：
//    R = Rx(pitch) * Ry(yaw)
//    Project: 局部坐标 --旋转--> 世界坐标 --透视除法(focal/wz)--> 屏幕像素
//    Unproject: 屏幕像素 --反投影--> 面板局部坐标（用于命中测试）
//
//  在 iOS 上我们有两种落地方式：
//    1) CoreGraphics 逐点投影：把画布内容当作点集，逐顶点 project 后绘制（与安卓一致）。
//    2) CATransform3D：把矩阵写进 layer.transform，让 GPU 做透视（更丝滑，推荐）。
//  本类同时提供「矩阵」和「逐点投影」两套接口，UI 层按需取用。
//

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

@interface FLW3DCamera : NSObject

/// 绕 Y 轴偏航（左右转），弧度
@property (nonatomic, assign) CGFloat yaw;
/// 绕 X 轴俯仰（上下转），弧度
@property (nonatomic, assign) CGFloat pitch;
/// 面板到相机的距离
@property (nonatomic, assign) CGFloat dist;
/// 焦距（像素/单位）
@property (nonatomic, assign) CGFloat focal;
/// 面板中心在屏幕上的位置
@property (nonatomic, assign) CGPoint center;
/// 面板本地尺寸
@property (nonatomic, assign) CGSize panelSize;

/// 更新 yaw/pitch 并重算旋转矩阵 R = Rx(pitch) * Ry(yaw)
- (void)updateYaw:(CGFloat)yaw pitch:(CGFloat)pitch;

/// 局部坐标 (x,y,z) -> 屏幕像素
- (CGPoint)projectX:(CGFloat)x y:(CGFloat)y z:(CGFloat)z;

/// 屏幕像素 -> 面板局部坐标，命中面板平面则返回 YES
- (BOOL)unprojectPoint:(CGPoint)screenPoint toU:(CGFloat *)u v:(CGFloat *)v;

/// 生成等价的 CATransform3D（含 m34 透视），可直接赋给 panelLayer.transform。
/// 注意：调用前把 panelLayer 的 anchorPoint 设为 (0.5,0.5)、position 设为 cam.center。
- (CATransform3D)panelTransform3D;

/// 供 AI 注释：当前旋转矩阵元素（只读，调试用）
- (NSString *)matrixDescription;

@end

NS_ASSUME_NONNULL_END
