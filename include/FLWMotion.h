//
//  FLWMotion.h
//  3D Float for iOS
//
//  传感器 / 重力感应模块 —— 驱动"裸眼3D"视差（parallax）。
//  ★ 与横竖屏旋转完全解耦：本模块只输出设备姿态的微小偏移 roll/pitch（弧度，
//    归一到 [-1,1]），用于背景图片前景层 vs 背景层的相对位移，产生裸眼立体景深；
//    它不读取 UIDeviceOrientation，也不改变面板的 3D 旋转角，绝不混淆横竖屏。
//
//  数据来源：CMMotionManager 的 deviceMotion.attitude（陀螺仪+加速度融合），
//  以 start 时刻的姿态为基准做增量，避免屏幕方向变化带来的常值跳变。
//  注入环境若 CoreMotion 不可用，start 静默失败，回调不触发，功能降级不影响主流程。
//

#import <Foundation/Foundation.h>

@interface FLWMotion : NSObject

+ (instancetype)shared;

/// 注册一个视差订阅者（幂等，按 owner 去重）。回调在主线程，值为相对基准的 [-1,1] 偏移。
/// 多个页面可同时订阅；硬件只在首个订阅者时启动、最后一个移除时停止，切页不再反复启停。
- (void)startWithParallax:(void (^)(CGFloat roll, CGFloat pitch))parallax owner:(id)owner;
/// 兼容旧调用：以 parity 单例 block 注册（内部转 owner=self）
- (void)startWithParallax:(void (^)(CGFloat roll, CGFloat pitch))parallax;
/// 移除指定订阅者
- (void)stopForOwner:(id)owner;
/// 移除全部订阅者（兼容旧调用）
- (void)stop;
/// 当前是否可用
@property (nonatomic, readonly) BOOL available;

@end
