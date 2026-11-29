//
//  FLWFloatingWindow.m
//  3D Float for iOS
//
//  3D 变换与交互核心。对齐安卓 Window3D::Frame / UpdateCam / HandlePanel。
//
//  ★★ 本次修复（v0.0.1 b2）★★
//   1) 3D 悬浮窗 = 面板以明显角度倾斜 + 透视 + 呼吸摆动。旧版 yaw/pitch 初始为 0、
//      摆动仅 ±0.03rad，看起来完全是平面 —— 与视频严重不符。
//      本版默认 yaw=-0.38rad(≈-22°)、pitch=0.10rad，摆动 ±0.12rad，透视 dist≈1100。
//   2) 液态玻璃失效根因：panel.alpha<1 / 父视图 masksToBounds 会让 UIVisualEffectView
//      的玻璃"完全不渲染"。本版 panel.alpha 恒为 1，入场改用 transform 缩放淡入，
//      且 panel 不再 masksToBounds；圆角由面板内部自绘实现。
//   3) 尺寸自适应：scale k 按屏幕方向与可用区域计算，横竖屏切换实时重算。
//   4) 崩溃修复保留：帧率区间用 NSInvocation，所有动态调用做存在性检查 + @try。
//

#import "FLWFloatingWindow.h"
#import <string.h>
#import "FLW3DCamera.h"
#import "FLWPanelView.h"
#import "FLWGlass.h"

// 默认 3D 姿态（视频里面板明显向右倾斜、略微后仰）
static const CGFloat kDefaultYaw   = -0.38;   // ≈ -22°，绕 Y，右侧靠近观察者
static const CGFloat kDefaultPitch =  0.10;   // ≈  6°，绕 X，微微后仰

@interface FLWFloatingWindow () <UIGestureRecognizerDelegate> {
    CGFloat _yaw, _pitch;
    CGFloat _vyaw, _vpitch;
    CGFloat _appear;
    CGFloat _time;
    BOOL    _visible;
    BOOL    _pressing;
    BOOL    _movedFar;
    CGPoint _pressAt, _lastMouse;
    NSInteger _pressId;
    CADisplayLink *_displayLink;
    CFTimeInterval _lastTS;
}
@property (nonatomic, strong) UIWindow *floatWindow;
@property (nonatomic, strong) UIView *container;      // 透视容器（承载面板）
@property (nonatomic, strong) FLWPanelView *panel;
@property (nonatomic, strong) UIView *orb;
@property (nonatomic, strong) FLW3DCamera *cam;
@property (nonatomic, strong) UIView *shadowView;
@end

@implementation FLWFloatingWindow

+ (instancetype)shared {
    static FLWFloatingWindow *inst=nil;
    static dispatch_once_t once;
    dispatch_once(&once,^{ inst=[[self alloc] init]; });
    return inst;
}

- (instancetype)init {
    self=[super init];
    if (self) {
        _cam=[[FLW3DCamera alloc] init];
        _appear=0; _visible=YES; _time=0;
        // 默认就是明显倾斜的 3D 姿态
        _yaw=kDefaultYaw; _pitch=kDefaultPitch; _vyaw=_vpitch=0;
        [[NSNotificationCenter defaultCenter] addObserver:self
            selector:@selector(orientationChanged:) name:UIDeviceOrientationDidChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

#pragma mark - 生命周期
- (void)show {
    if (!self.floatWindow) [self buildWindow];
    self.floatWindow.hidden=NO;
    if (!_visible) [self showPanel];
    [self startLoop];
}
- (void)hide { [self hidePanel]; }
- (void)dismiss {
    [self stopLoop];
    self.floatWindow.hidden=YES; self.floatWindow=nil; self.panel=nil;
    self.orb=nil; self.container=nil; self.shadowView=nil;
}
- (void)showPanel {
    _visible=YES; _appear=0; _vyaw=_vpitch=0;
    _yaw=kDefaultYaw; _pitch=kDefaultPitch;
    self.orb.hidden=YES; self.container.hidden=NO;
}
- (void)hidePanel {
    _visible=NO; self.container.hidden=YES; self.orb.hidden=NO;
}
- (void)resetView { _yaw=kDefaultYaw; _pitch=kDefaultPitch; _vyaw=_vpitch=0; }
- (void)showPanelFromVolume { [self showPanel]; }
- (void)hidePanelFromVolume { [self hidePanel]; }

#pragma mark - 构建窗口
- (void)buildWindow {
    CGRect screen=[UIScreen mainScreen].bounds;
    self.floatWindow=[[UIWindow alloc] initWithFrame:screen];
    self.floatWindow.windowLevel=UIWindowLevelAlert+1000;
    self.floatWindow.backgroundColor=[UIColor clearColor];
    UIViewController *root=[[UIViewController alloc] init];
    root.view.backgroundColor=[UIColor clearColor];
    self.floatWindow.rootViewController=root;
    [self.floatWindow makeKeyAndVisible];

    // 投影阴影（在玻璃下方，独立视图）
    self.shadowView=[[UIView alloc] init];
    self.shadowView.backgroundColor=FLWShadowColor();
    self.shadowView.layer.cornerRadius=28;
    self.shadowView.layer.shadowColor=[UIColor blackColor].CGColor;
    self.shadowView.layer.shadowOpacity=0.4;
    self.shadowView.layer.shadowRadius=30;
    self.shadowView.userInteractionEnabled=NO;
    [root.view addSubview:self.shadowView];

    // 透视容器
    self.container=[[UIView alloc] init];
    self.container.backgroundColor=[UIColor clearColor];
    [root.view addSubview:self.container];

    // 面板（设计画布 1000x600，由 transform 缩放；不设 alpha/mask，保证玻璃可见）
    self.panel=[[FLWPanelView alloc] initWithFrame:CGRectZero];
    self.panel.layer.anchorPoint=CGPointMake(0.5,0.5);
    self.panel.alpha=1.0;
    [self.container addSubview:self.panel];

    // 触摸：pan 手势驱动旋转与控件交互
    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate=self;
    pan.cancelsTouchesInView=NO;
    [root.view addGestureRecognizer:pan];

    // 收起圆点
    self.orb=[self buildOrb];
    [root.view addSubview:self.orb];

    [self layoutForScreen];
}

static UIColor *FLWShadowColor(void){ return [[UIColor blackColor] colorWithAlphaComponent:0.22]; }

- (UIView *)buildOrb {
    CGFloat r=28;
    UIView *orb=[[UIView alloc] initWithFrame:CGRectMake(0,0,r*2,r*2)];
    orb.layer.cornerRadius=r;
    // ★ 不在 orb 上 masksToBounds（玻璃是子视图，父视图 mask 会让玻璃失效）
    UIVisualEffectView *glass=FLWGlassEffectView(FLWGlassStyleRegular,YES,nil);
    glass.frame=orb.bounds;
    glass.layer.cornerRadius=r;
    glass.layer.masksToBounds=YES;   // 玻璃视图自身圆角，合法
    [orb addSubview:glass];
    UIView *core=[[UIView alloc] initWithFrame:CGRectMake(r-6,r-6,12,12)];
    core.layer.cornerRadius=6; core.backgroundColor=FLWAccentColor();
    [orb addSubview:core];
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(orbTapped)];
    [orb addGestureRecognizer:tap];
    orb.hidden=YES;
    return orb;
}
static UIColor *FLWAccentColor(void){ return [UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:1.0]; }

#pragma mark - 触摸（对齐安卓 HandlePanel）
- (void)handlePan:(UIPanGestureRecognizer *)g {
    CGPoint loc=[g locationInView:self.floatWindow];
    CGFloat u=0,v=0;
    BOOL onPlane=[self.cam unprojectPoint:loc toU:&u v:&v];
    BOOL inside=onPlane&&u>=0&&u<=1000&&v>=0&&v<=600;

    if (g.state==UIGestureRecognizerStateBegan) {
        _pressing=YES; _movedFar=NO;
        _pressAt=loc; _lastMouse=loc;
        _pressId=inside?[self.panel hitTestAtLogicPoint:CGPointMake(u,v)]:FLWCtrlNone;
        _vyaw=_vpitch=0;
    }

    CGPoint delta=CGPointMake(loc.x-_lastMouse.x,loc.y-_lastMouse.y);
    _lastMouse=loc;
    if (_pressing && !_movedFar &&
        fabs(loc.x-_pressAt.x)+fabs(loc.y-_pressAt.y)>16) {
        _movedFar=YES;
        if (!(_pressId==FLWCtrlRot||(_pressId>=FLWCtrlS0&&_pressId<=FLWCtrlS3))) _pressId=FLWCtrlNone;
    }

    if (_pressing) {
        if (_pressId==FLWCtrlRot) {
            [self.panel applySpinAtLogicPoint:CGPointMake(u,v)];
        } else if (_pressId>=FLWCtrlS0 && _pressId<=FLWCtrlS3) {
            [self applySlider:_pressId u:u];
        } else if (_pressId==FLWCtrlNone) {
            // 空白拖动旋转
            CGFloat f=0.0035*(0.4+self.panel.spin);
            _yaw=MAX(-1.25,MIN(1.25,_yaw+delta.x*f));
            _pitch=MAX(-0.75,MIN(0.75,_pitch+delta.y*f));
            CGPoint vel=[g velocityInView:self.floatWindow];
            _vyaw=MAX(-6,MIN(6,vel.x*0.0035));
            _vpitch=MAX(-6,MIN(6,vel.y*0.0035));
        }
    }

    if (g.state==UIGestureRecognizerStateEnded || g.state==UIGestureRecognizerStateCancelled) {
        if (_pressing && !_movedFar && _pressId!=FLWCtrlNone) [self activate:_pressId];
        _pressing=NO; _pressId=FLWCtrlNone;
    }
}

- (void)applySlider:(NSInteger)pid u:(CGFloat)u {
    if (pid==FLWCtrlRot) return;
    if (pid>=FLWCtrlS0 && pid<=FLWCtrlS2) {
        CGFloat x0=246+18, x1=604-18;
        CGFloat t=MAX(0,MIN(1,(u-x0)/(x1-x0)));
        if (pid==FLWCtrlS0) self.panel.menuSize=0.80+0.35*t;
        if (pid==FLWCtrlS1) self.panel.fontScale=0.85+0.60*t;
        if (pid==FLWCtrlS2) { self.panel.alpha=0.35+0.65*t; self.panel.baseAlpha=self.panel.alpha; }
        [self.panel setNeedsDisplay];
    }
    // S3 帧率仅展示
}

- (void)activate:(NSInteger)pid {
    if (pid==FLWCtrlClose || pid==FLWCtrlMin) { [self hidePanel]; return; }
    if (pid==FLWCtrlReset) { [self resetView]; return; }
    [self.panel activateControl:pid];
}

- (void)orbTapped { [self showPanel]; }

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    if (touch.view==self.orb || [touch.view isDescendantOfView:self.orb]) return NO;
    return YES;
}

#pragma mark - 动画循环
- (void)startLoop {
    if (_displayLink) return;
    _displayLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    SEL sel=NSSelectorFromString(@"setPreferredFrameRateRange:");
    if ([_displayLink respondsToSelector:sel]) {
        NSMethodSignature *sig=[_displayLink methodSignatureForSelector:sel];
        if (sig && sig.numberOfArguments==3) {
            @try {
                struct { double minimum; double maximum; double preferred; } range={80,120,120};
                NSInvocation *inv=[NSInvocation invocationWithMethodSignature:sig];
                [inv setTarget:_displayLink]; [inv setSelector:sel];
                [inv setArgument:&range atIndex:2];
                [inv invoke];
            } @catch (NSException *e) { /* 忽略 */ }
        }
    }
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)stopLoop { [_displayLink invalidate]; _displayLink=nil; }

- (void)tick:(CADisplayLink *)link {
    CFTimeInterval ts=link.timestamp;
    CGFloat dt=(CGFloat)(ts-_lastTS); _lastTS=ts;
    if (dt<=0) dt=1.0/120.0;
    if (dt>0.1) dt=0.1;
    _time+=dt;

    if (_appear<1) _appear=MIN(1,_appear+dt*2.6);
    CGFloat a=[self easeOut:_appear];

    if (_visible && !_pressing) {
        _yaw+=_vyaw*dt; _pitch+=_vpitch*dt;
        CGFloat damp=pow(0.0015,dt);
        _vyaw*=damp; _vpitch*=damp;
        _yaw=MAX(-1.25,MIN(1.25,_yaw));
        _pitch=MAX(-0.75,MIN(0.75,_pitch));
        // 惯性衰减后缓慢回到默认姿态（视频里会回到初始倾斜）
        if (fabs(_vyaw)<0.02 && fabs(_vpitch)<0.02) {
            _yaw += (kDefaultYaw-_yaw)*MIN(1,dt*0.35);
            _pitch += (kDefaultPitch-_pitch)*MIN(1,dt*0.35);
        }
    }

    // 相机：明显且持续的呼吸摆动（幅度比旧版大 3 倍）
    CGFloat amp=self.panel.enable3dSelf?(0.35+self.panel.spin):0;
    CGFloat wy=_yaw+sin(_time*0.55)*0.12*amp;
    CGFloat wp=_pitch+cos(_time*0.72)*0.05*amp;
    [self.cam updateYaw:wy pitch:wp];

    // 尺寸自适应：按屏幕可用区域计算缩放，横竖屏不同
    CGSize screen=self.floatWindow.bounds.size;
    self.cam.panelSize=CGSizeMake(1000,600);
    self.cam.dist=1100;                     // 更强透视（旧版 1700 太平）
    CGFloat k=[self fitScaleForScreen:screen];
    self.cam.focal=self.cam.dist*k*(0.78+0.22*a);
    CGFloat bob=sin(_time*1.25)*4+(1-a)*40;
    self.cam.center=CGPointMake(screen.width*0.5, screen.height*0.5+bob);

    // 3D 透视旋转 + 入场缩放（alpha 恒 1，保护液态玻璃）
    CATransform3D t=[self.cam panelTransform3D];
    CGFloat s=k*(0.78+0.22*a);
    CATransform3D sc=CATransform3DMakeScale(s,s,1);
    self.panel.layer.transform=CATransform3DConcat(t,sc);
    self.panel.center=self.cam.center;
    self.panel.alpha=1.0;   // ★ 关键：绝不 <1

    // 阴影跟随
    self.shadowView.center=CGPointMake(self.cam.center.x,self.cam.center.y+26*s);
    self.shadowView.bounds=CGRectMake(0,0,1000*s*0.92,600*s*0.86);
    self.shadowView.alpha=0.5*a;
}

/// 面板适配屏幕：横屏用高度约束，竖屏用宽度约束，留出边距
- (CGFloat)fitScaleForScreen:(CGSize)screen {
    CGFloat landscape = screen.width >= screen.height ? 1 : 0;
    CGFloat availW = screen.width  * (landscape ? 0.78 : 0.94);
    CGFloat availH = screen.height * (landscape ? 0.82 : 0.62);
    return MIN(availW/1000.0, availH/600.0) * self.panel.menuSize;
}

- (CGFloat)easeOut:(CGFloat)x {
    CGFloat f=1-MAX(0,MIN(1,x));
    return 1-f*f*f;
}

#pragma mark - 横竖屏
- (void)orientationChanged:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(),^{ [self layoutForScreen]; });
}
- (void)layoutForScreen {
    CGRect screen=[UIScreen mainScreen].bounds;
    self.floatWindow.frame=screen;
    CGFloat orbX=screen.size.width-64, orbY=screen.size.height*0.5;
    self.orb.center=CGPointMake(orbX,orbY);
}

@end
