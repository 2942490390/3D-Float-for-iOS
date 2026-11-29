//
//  FLWFloatingWindow.m
//  3D Float for iOS
//
//  3D 变换与动画核心。逐帧用 CADisplayLink 驱动，对齐安卓版 Window3D 的每帧逻辑。
//

#import "FLWFloatingWindow.h"
#import "FLW3DCamera.h"
#import "FLWPanelView.h"
#import "FLWGlass.h"
#import <objc/message.h>

// iOS 15+ 的帧率区间类型；低 SDK 下用等价结构体自行声明，避免依赖新头文件
typedef struct {
    double minimum;
    double maximum;
    double preferred;
} FLWFrameRateRange;

static inline FLWFrameRateRange FLWMakeFrameRateRange(double minF, double maxF, double pref) {
    FLWFrameRateRange r = {minF, maxF, pref};
    return r;
}

@interface FLWFloatingWindow () <UIGestureRecognizerDelegate> {
    // 视角状态（与安卓版同名）
    CGFloat _yaw, _pitch;
    CGFloat _vyaw, _vpitch;      // 角速度（惯性）
    CGFloat _appear;             // 入场进度 0->1
    CGFloat _time;               // 累计时间，用于呼吸摆动/雨滴
    BOOL    _visible;

    CADisplayLink *_displayLink;
    CFTimeInterval _lastTS;
}

@property (nonatomic, strong) UIWindow *floatWindow;
@property (nonatomic, strong) UIView *container;     // 承载透视的根容器
@property (nonatomic, strong) FLWPanelView *panel;
@property (nonatomic, strong) UIView *orb;           // 收起后的小圆点
@property (nonatomic, strong) FLW3DCamera *cam;
@property (nonatomic, strong) UIView *shadowView;    // 面板投影

@end

@implementation FLWFloatingWindow

+ (instancetype)shared {
    static FLWFloatingWindow *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [[self alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cam = [[FLW3DCamera alloc] init];
        _appear = 0.0;
        _visible = YES;
        _yaw = 0.0; _pitch = 0.0;
        _vyaw = 0.0; _vpitch = 0.0;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(orientationChanged:)
                                                     name:UIDeviceOrientationDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - 生命周期

- (void)show {
    if (!self.floatWindow) [self buildWindow];
    self.floatWindow.hidden = NO;
    if (!_visible) [self showPanel];
    [self startLoop];
}

- (void)hide { [self hidePanel]; }

- (void)dismiss {
    [self stopLoop];
    self.floatWindow.hidden = YES;
    self.floatWindow = nil;
    self.panel = nil;
    self.orb = nil;
    self.container = nil;
}

- (void)showPanel {
    _visible = YES;
    _appear = 0.0;
    _vyaw = _vpitch = 0.0;
    self.orb.hidden = YES;
    self.container.hidden = NO;
}

- (void)hidePanel {
    _visible = NO;
    self.container.hidden = YES;
    self.orb.hidden = NO;
}

- (void)resetView {
    _yaw = 0.0; _pitch = 0.0; _vyaw = 0.0; _vpitch = 0.0;
}

#pragma mark - 构建窗口

- (void)buildWindow {
    CGRect screen = [UIScreen mainScreen].bounds;

    self.floatWindow = [[UIWindow alloc] initWithFrame:screen];
    // 高 windowLevel：浮在所有 App 与系统弹窗之上（越狱 dylib 场景尤其关键）
    self.floatWindow.windowLevel = UIWindowLevelAlert + 1000.0;
    self.floatWindow.backgroundColor = [UIColor clearColor];
    self.floatWindow.userInteractionEnabled = YES;
    [self.floatWindow makeKeyAndVisible];

    // 根容器：透明，吃掉背景点击但不拦截状态栏手势
    UIViewController *root = [[UIViewController alloc] init];
    root.view.backgroundColor = [UIColor clearColor];
    self.floatWindow.rootViewController = root;

    // 投影层（面板下方的柔和阴影）
    self.shadowView = [[UIView alloc] init];
    self.shadowView.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.28];
    self.shadowView.layer.cornerRadius = 28.0;
    self.shadowView.layer.shadowColor = [UIColor blackColor].CGColor;
    self.shadowView.layer.shadowOpacity = 0.35;
    self.shadowView.layer.shadowRadius = 30.0;
    self.shadowView.userInteractionEnabled = NO;
    [root.view addSubview:self.shadowView];

    // 面板容器：施加 CATransform3D 的物体
    self.container = [[UIView alloc] init];
    self.container.backgroundColor = [UIColor clearColor];
    self.container.layer.masksToBounds = NO;
    [root.view addSubview:self.container];

    // 主面板
    self.panel = [[FLWPanelView alloc] initWithFrame:CGRectZero];
    self.panel.layer.anchorPoint = CGPointMake(0.5, 0.5);
    [self.container addSubview:self.panel];

    // 拖拽手势：在 panel 空白处拖动旋转
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate = self;
    [self.container addGestureRecognizer:pan];

    // 收起后的小圆点
    self.orb = [self buildOrb];
    [root.view addSubview:self.orb];

    [self layoutForScreen];
}

- (UIView *)buildOrb {
    CGFloat r = 28.0;
    UIView *orb = [[UIView alloc] initWithFrame:CGRectMake(0, 0, r * 2, r * 2)];
    orb.layer.cornerRadius = r;
    UIVisualEffectView *glass = FLWGlassEffectView(FLWGlassStyleRegular, YES, nil);
    glass.frame = orb.bounds;
    glass.layer.cornerRadius = r;
    glass.layer.masksToBounds = YES;
    [orb addSubview:glass];
    FLWApplyGlassHighlight(orb, r);

    // 中心蓝色小点
    UIView *core = [[UIView alloc] initWithFrame:CGRectMake(r - 6, r - 6, 12, 12)];
    core.layer.cornerRadius = 6;
    core.backgroundColor = [UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:1.0];
    [orb addSubview:core];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(orbTapped)];
    [orb addGestureRecognizer:tap];
    orb.hidden = YES;
    return orb;
}

#pragma mark - 手势

- (void)handlePan:(UIPanGestureRecognizer *)g {
    if (!_visible) return;

    CGPoint translation = [g translationInView:self.floatWindow];
    CGPoint velocity = [g velocityInView:self.floatWindow];

    if (g.state == UIGestureRecognizerStateBegan) {
        _vyaw = _vpitch = 0.0;
    }

    // 灵敏度：与安卓版一致，spin 越大转得越多
    CGFloat spin = self.panel.spin;
    CGFloat factor = 0.0030 * (0.4 + spin);
    _yaw   = [self clamp:_yaw   + translation.x * factor min:-0.95 max:0.95];
    _pitch = [self clamp:_pitch + translation.y * factor min:-0.55 max:0.55];

    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        _vyaw   = [self clamp:velocity.x * 0.0030 min:-5.0 max:5.0];
        _vpitch = [self clamp:velocity.y * 0.0030 min:-5.0 max:5.0];
        [g setTranslation:CGPointZero inView:self.floatWindow];
    } else {
        [g setTranslation:CGPointZero inView:self.floatWindow];
    }
}

- (void)orbTapped { [self showPanel]; }

/// 让子控件（滑杆/tab）优先吃触摸，只有落在面板空白才轮到容器拖拽旋转
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldReceiveTouch:(UITouch *)touch {
    UIView *v = touch.view;
    while (v && v != self.container) {
        if ([v isKindOfClass:[UIControl class]] || v.gestureRecognizers.count > 0) {
            return NO; // 控件区域不触发面板旋转
        }
        v = v.superview;
    }
    return YES;
}

#pragma mark - 每帧循环

- (void)startLoop {
    if (_displayLink) return;
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    // 运行时探测 preferredFrameRateRange（iOS 15+），避免 @available 引入私有符号，
    // 从而可用低 SDK 交叉编译；支持时锁定 80~120fps 保证丝滑。
    if ([_displayLink respondsToSelector:NSSelectorFromString(@"setPreferredFrameRateRange:")]) {
        FLWFrameRateRange range = FLWMakeFrameRateRange(80, 120, 120);
        ((void (*)(id, SEL, FLWFrameRateRange))objc_msgSend)(_displayLink,
            NSSelectorFromString(@"setPreferredFrameRateRange:"), range);
    }
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopLoop {
    [_displayLink invalidate];
    _displayLink = nil;
}

- (void)tick:(CADisplayLink *)link {
    CFTimeInterval ts = link.timestamp;
    CGFloat dt = (CGFloat)(ts - _lastTS);
    _lastTS = ts;
    if (dt <= 0.0) dt = 1.0/120.0;
    if (dt > 0.1) dt = 0.1;
    _time += dt;

    if (_appear < 1.0) _appear = MIN(1.0, _appear + dt * 2.6);
    CGFloat a = [self easeOut:_appear];

    // 惯性 + 阻尼（对齐安卓版 powf(0.0015, dt)）
    if (_visible && self.panel.userInteractionEnabled) {
        _yaw   += _vyaw * dt;
        _pitch += _vpitch * dt;
        CGFloat damp = pow(0.0015, dt);
        _vyaw *= damp;
        _vpitch *= damp;
        _yaw   = [self clamp:_yaw min:-0.95 max:0.95];
        _pitch = [self clamp:_pitch min:-0.55 max:0.55];
    }

    // 空闲自动摆动（呼吸感）
    CGFloat amp = 0.3 + self.panel.spin;
    CGFloat wy = _yaw   + sin(_time * 0.55) * 0.045 * amp;
    CGFloat wp = _pitch + cos(_time * 0.72) * 0.020 * amp;

    // 更新相机矩阵
    CGSize ps = self.panel.bounds.size;
    self.cam.panelSize = ps;
    CGFloat bob = sin(_time * 1.25) * 5.0 + (1.0 - a) * 60.0;
    self.cam.center = CGPointMake(self.floatWindow.bounds.size.width * 0.5,
                                  self.floatWindow.bounds.size.height * 0.46 + bob);
    [self.cam updateYaw:wy pitch:wp];

    // 施加 3D 变换
    CATransform3D t = [self.cam panelTransform3D];
    self.container.layer.sublayerTransform = CATransform3DIdentity;

    // 面板 position = 相机中心，anchor 居中；缩放做入场
    CGFloat scale = (0.72 + 0.28 * a) * self.panel.menuSize;
    CATransform3D panelT = CATransform3DScale(t, scale, scale, scale);
    self.panel.layer.transform = panelT;
    self.panel.center = self.cam.center;
    self.panel.alpha = a * self.panel.baseAlpha;

    // 阴影跟随（略微下沉 + 放大）
    self.shadowView.center = CGPointMake(self.cam.center.x, self.cam.center.y + 26);
    self.shadowView.bounds = CGRectMake(0, 0, ps.width * scale * 0.92, ps.height * scale * 0.86);
    self.shadowView.alpha = 0.5 * a;
}

#pragma mark - 横竖屏 / 布局

- (void)orientationChanged:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self layoutForScreen];
    });
}

- (void)layoutForScreen {
    CGRect screen = [UIScreen mainScreen].bounds;
    self.floatWindow.frame = screen;

    // 自适应：取屏幕 94% 宽 / 82% 高的较小值，保持面板比例 ~ 1000:600
    CGFloat maxW = screen.size.width * 0.94;
    CGFloat maxH = screen.size.height * 0.82;
    CGFloat ratio = 1000.0 / 600.0;
    CGFloat pw = MIN(maxW, maxH * ratio);
    CGFloat ph = pw / ratio;
    if (ph > maxH) { ph = maxH; pw = ph * ratio; }

    CGRect pr = CGRectMake(0, 0, pw, ph);
    self.panel.frame = pr;
    self.shadowView.frame = pr;

    // 小圆点：右侧居中
    CGFloat orbX = screen.size.width - 64;
    CGFloat orbY = screen.size.height * 0.5;
    self.orb.center = CGPointMake(orbX, orbY);
}

#pragma mark - 工具

- (CGFloat)clamp:(CGFloat)v min:(CGFloat)lo max:(CGFloat)hi {
    return v < lo ? lo : (v > hi ? hi : v);
}

- (CGFloat)easeOut:(CGFloat)x {
    CGFloat f = 1.0 - [self clamp:x min:0 max:1];
    return 1.0 - f * f * f;
}

@end
