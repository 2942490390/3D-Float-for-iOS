//
//  FLWFloatingWindow.m
//  3D Float for iOS
//
//  3D 变换与交互核心。对齐安卓 Window3D::Frame/UpdateCam/HandlePanel。
//  ★ v0.0.1 崩溃修复：
//    - 不再用 objc_msgSend 传结构体（NSInvocation 安全传递 preferredFrameRateRange）
//    - 所有动态调用做存在性检查 + @try 保护
//    - 面板用固定 1000x600 画布，由 transform.scale 缩放（对齐安卓 focal 缩放）
//

#import "FLWFloatingWindow.h"
#import <string.h>
#import "FLW3DCamera.h"
#import "FLWPanelView.h"
#import "FLWGlass.h"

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
        _yaw=_pitch=_vyaw=_vpitch=0;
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
    self.orb.hidden=YES; self.container.hidden=NO;
}
- (void)hidePanel {
    _visible=NO; self.container.hidden=YES; self.orb.hidden=NO;
}
- (void)resetView { _yaw=_pitch=_vyaw=_vpitch=0; }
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

    // 投影阴影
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

    // 面板（固定 1000x600）
    self.panel=[[FLWPanelView alloc] initWithFrame:CGRectZero];
    self.panel.layer.anchorPoint=CGPointMake(0.5,0.5);
    [self.container addSubview:self.panel];

    // 触摸：用 pan 手势驱动旋转与控件交互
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
    UIVisualEffectView *glass=FLWGlassEffectView(FLWGlassStyleRegular,YES,nil);
    glass.frame=orb.bounds; glass.layer.cornerRadius=r; glass.layer.masksToBounds=YES;
    [orb addSubview:glass]; FLWApplyGlassHighlight(orb,r);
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
    // 反投影到面板逻辑坐标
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
        // 拖过滑杆继续当作滑杆（对齐安卓），其它转为旋转
        if (!(_pressId==FLWCtrlRot||_pressId>=FLWCtrlS0&&_pressId<=FLWCtrlS3)) _pressId=FLWCtrlNone;
    }

    if (_pressing) {
        if (_pressId==FLWCtrlRot) {
            [self.panel applySpinAtLogicPoint:CGPointMake(u,v)];
        } else if (_pressId>=FLWCtrlS0 && _pressId<=FLWCtrlS3) {
            [self applySlider:_pressId u:u];
        } else if (_pressId==FLWCtrlNone) {
            // 空白拖动旋转
            CGFloat f=0.0030*(0.4+self.panel.spin);
            _yaw=MAX(-0.95,MIN(0.95,_yaw+delta.x*f));
            _pitch=MAX(-0.55,MIN(0.55,_pitch+delta.y*f));
            CGPoint vel=[g velocityInView:self.floatWindow];
            _vyaw=MAX(-5,MIN(5,vel.x*0.0030));
            _vpitch=MAX(-5,MIN(5,vel.y*0.0030));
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
        if (pid==FLWCtrlS2) self.panel.alpha=0.35+0.65*t;
        self.panel.baseAlpha=self.panel.alpha;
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
    // 小圆点自己处理
    if (touch.view==self.orb || [touch.view isDescendantOfView:self.orb]) return NO;
    return YES;
}

#pragma mark - 动画循环
- (void)startLoop {
    if (_displayLink) return;
    _displayLink=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    // ★ 崩溃修复：NSInvocation 安全设置 preferredFrameRateRange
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
        _yaw=MAX(-0.95,MIN(0.95,_yaw));
        _pitch=MAX(-0.55,MIN(0.55,_pitch));
    }

    // 相机（对齐安卓 UpdateCam）
    CGFloat amp=self.panel.enable3dSelf?(0.3+self.panel.spin):0;
    CGFloat wy=_yaw+sin(_time*0.55)*0.045*amp;
    CGFloat wp=_pitch+cos(_time*0.72)*0.020*amp;
    [self.cam updateYaw:wy pitch:wp];

    // 尺寸缩放：安卓 k = min(sw*0.96/W, sh*0.80/H) * size_pct
    CGSize screen=self.floatWindow.bounds.size;
    CGFloat k=MIN(screen.width*0.96/1000, screen.height*0.80/600)*self.panel.menuSize;
    self.cam.panelSize=CGSizeMake(1000,600);
    self.cam.dist=1700;
    self.cam.focal=self.cam.dist*k*(0.72+0.28*a);
    CGFloat bob=sin(_time*1.25)*5+(1-a)*60;
    self.cam.center=CGPointMake(screen.width*0.5, screen.height*0.46+bob);

    // 用 CATransform3D 施加透视旋转，缩放通过 focal/投影体现在 layer.transform
    CATransform3D t=[self.cam panelTransform3D];
    // 面板逻辑尺寸 1000x600，缩放到屏幕：scale = focal/dist / k 的倒数关系，
    // 直接用安卓投影比例 k 作为 layer 缩放
    CGFloat scale=k*(0.72+0.28*a);
    CATransform3D sc=CATransform3DMakeScale(scale,scale,1);
    self.panel.layer.transform=CATransform3DConcat(t,sc);
    self.panel.center=self.cam.center;
    self.panel.alpha=a*self.panel.baseAlpha;

    // 阴影跟随
    self.shadowView.center=CGPointMake(self.cam.center.x,self.cam.center.y+26*scale);
    self.shadowView.bounds=CGRectMake(0,0,1000*scale*0.92,600*scale*0.86);
    self.shadowView.alpha=0.5*a;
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
