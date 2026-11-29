//
//  FLW3DCamera.m
//  3D Float for iOS
//

#import "FLW3DCamera.h"

@implementation FLW3DCamera {
    // 旋转矩阵 R = Rx(pitch) * Ry(yaw)，与安卓版 Cam3D 完全同名同义
    CGFloat _r00, _r01, _r02;
    CGFloat _r10, _r11, _r12;
    CGFloat _r20, _r21, _r22;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _yaw = 0.0;
        _pitch = 0.0;
        _dist = 1600.0;
        _focal = 1600.0;
        _center = CGPointZero;
        _panelSize = CGSizeMake(800.0, 560.0);
        [self updateYaw:0.0 pitch:0.0];
    }
    return self;
}

- (void)updateYaw:(CGFloat)yaw pitch:(CGFloat)pitch {
    _yaw = yaw;
    _pitch = pitch;
    CGFloat cy = cos(yaw), sy = sin(yaw);
    CGFloat cp = cos(pitch), sp = sin(pitch);

    // R = Rx(pitch) * Ry(yaw)  —— 逐项对应安卓 Cam3D::Update
    _r00 = cy;       _r01 = 0.0;  _r02 = sy;
    _r10 = sp * sy;  _r11 = cp;   _r12 = -sp * cy;
    _r20 = -cp * sy; _r21 = sp;   _r22 = cp * cy;
}

- (CGPoint)projectX:(CGFloat)x y:(CGFloat)y z:(CGFloat)z {
    // 局部 -> 世界：把原点移到面板中心，并翻转 y（屏幕 y 向下，世界 y 向上）
    CGFloat lx = x - _panelSize.width * 0.5;
    CGFloat ly = _panelSize.height * 0.5 - y;
    CGFloat wx = _r00 * lx + _r01 * ly + _r02 * z;
    CGFloat wy = _r10 * lx + _r11 * ly + _r12 * z;
    CGFloat wz = _r20 * lx + _r21 * ly + _r22 * z + _dist;
    if (wz < 8.0) wz = 8.0;                 // 防止除零 / 穿透相机
    CGFloat k = _focal / wz;                // 透视除法
    return CGPointMake(_center.x + wx * k, _center.y - wy * k);
}

- (BOOL)unprojectPoint:(CGPoint)screenPoint toU:(CGFloat *)u v:(CGFloat *)v {
    CGFloat dx = (screenPoint.x - _center.x) / _focal;
    CGFloat dy = -(screenPoint.y - _center.y) / _focal;
    CGFloat denom = _r02 * dx + _r12 * dy + _r22;   // 平面法线 = R*(0,0,1)
    if (fabs(denom) < 1e-6) return NO;
    CGFloat tt = _r22 * _dist / denom;
    if (tt <= 1.0) return NO;
    CGFloat px = dx * tt;
    CGFloat py = dy * tt;
    CGFloat pz = tt - _dist;
    CGFloat lx = _r00 * px + _r10 * py + _r20 * pz;
    CGFloat ly = _r01 * px + _r11 * py + _r21 * pz;
    if (u) *u = lx + _panelSize.width * 0.5;
    if (v) *v = _panelSize.height * 0.5 - ly;
    return YES;
}

- (CATransform3D)panelTransform3D {
    // 用 CATransform3D 复刻同一套 R = Rx(pitch)*Ry(yaw)。
    // CoreAnimation 的坐标系 y 向下，因此 pitch 符号取反以匹配 project: 里的 -wy。
    CATransform3D t = CATransform3DIdentity;
    t.m34 = -1.0 / _dist;                              // 透视：dist 越小越夸张
    t = CATransform3DRotate(t, _yaw, 0.0, 1.0, 0.0);    // Ry(yaw)
    t = CATransform3DRotate(t, -_pitch, 1.0, 0.0, 0.0); // Rx(pitch)
    return t;
}

- (NSString *)matrixDescription {
    return [NSString stringWithFormat:@"R=[[%.3f %.3f %.3f][%.3f %.3f %.3f][%.3f %.3f %.3f]] yaw=%.3f pitch=%.3f",
            _r00, _r01, _r02, _r10, _r11, _r12, _r20, _r21, _r22, _yaw, _pitch];
}

@end
