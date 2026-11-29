//
//  FLWFloatingWindow.m
//  3D Float for iOS —— dylib(tweak) 悬浮窗版本
//
//  ★ v0.0.1 b3：
//   1) 悬浮窗背后【无黑底】：移除 shadowView，UIWindow/stage 全透明。
//   2) 侧边栏为原生绘制的 视觉/设置/主题 + 3D 旋转（showSidebar=YES 默认）。
//   3) 面板背景图片叠底透明度可调、默认全透明（由 panel 参数驱动）。
//   4) 拖拽旋转 + 惯性 + 呼吸摆动；横竖屏自适应。
//

#import "FLWFloatingWindow.h"
#import <string.h>
#import "FLW3DCamera.h"
#import "FLWPanelView.h"
#import "FLWGlass.h"

static const CGFloat kDefaultYaw   = -0.38;
static const CGFloat kDefaultPitch =  0.10;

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
@property (nonatomic, strong) UIView *container;
@property (nonatomic, strong) FLWPanelView *panel;
@property (nonatomic, strong) UIView *orb;
@property (nonatomic, strong) FLW3DCamera *cam;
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
    self.orb=nil; self.container=nil;
}
- (void)showPanel {
    _visible=YES; _appear=0; _vyaw=_vpitch=0;
    _yaw=kDefaultYaw; _pitch=kDefaultPitch;
    self.orb.hidden=YES; self.container.hidden=NO;
}
- (void)hidePanel { _visible=NO; self.container.hidden=YES; self.orb.hidden=NO; }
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

    // ★ 无黑底：不添加任何阴影/背景矩形，window 全透明
    self.container=[[UIView alloc] init];
    self.container.backgroundColor=[UIColor clearColor];
    [root.view addSubview:self.container];

    self.panel=[[FLWPanelView alloc] initWithFrame:CGRectZero];
    self.panel.layer.anchorPoint=CGPointMake(0.5,0.5);
    self.panel.alpha=1.0;
    // dylib 版本显示左侧原生侧边栏
    self.panel.showSidebar=YES;

    __weak typeof(self) weakSelf=self;
    self.panel.onExit=^{ __strong typeof(weakSelf) s=weakSelf; if(s) [s dismiss]; };
    self.panel.onReset=^{ __strong typeof(weakSelf) s=weakSelf; if(s) [s resetView]; };
    self.panel.onClose=^{ __strong typeof(weakSelf) s=weakSelf; if(s) [s hidePanel]; };

    [self.container addSubview:self.panel];

    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate=self; pan.cancelsTouchesInView=NO;
    [root.view addGestureRecognizer:pan];

    self.orb=[self buildOrb];
    [root.view addSubview:self.orb];

    [self layoutForScreen];
}

- (UIView *)buildOrb {
    CGFloat r=28;
    UIView *orb=[[UIView alloc] initWithFrame:CGRectMake(0,0,r*2,r*2)];
    orb.layer.cornerRadius=r;
    UIVisualEffectView *glass=FLWGlassEffectView(FLWGlassStyleRegular,YES,nil);
    glass.frame=orb.bounds;
    glass.layer.cornerRadius=r;
    glass.layer.masksToBounds=YES;
    [orb addSubview:glass];
    UIView *core=[[UIView alloc] initWithFrame:CGRectMake(r-6,r-6,12,12)];
    core.layer.cornerRadius=6;
    core.backgroundColor=[UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:1];
    [orb addSubview:core];
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(orbTapped)];
    [orb addGestureRecognizer:tap];
    orb.hidden=YES;
    return orb;
}

#pragma mark - 触摸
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
        if (!(_pressId==FLWCtrlRot||(_pressId>=FLWCtrlS0&&_pressId<=FLWCtrlS3)||_pressId==FLWCtrlFPS)) _pressId=FLWCtrlNone;
    }

    if (_pressing) {
        if (_pressId==FLWCtrlRot) {
            [self.panel applySpinAtLogicPoint:CGPointMake(u,v)];
        } else if ((_pressId>=FLWCtrlS0&&_pressId<=FLWCtrlS3)||_pressId==FLWCtrlFPS) {
            [self.panel dragSlider:_pressId atLogicPoint:CGPointMake(u,v)];
        } else if (_pressId==FLWCtrlNone) {
            CGFloat f=0.0035*(0.4+self.panel.spin);
            _yaw=MAX(-1.25,MIN(1.25,_yaw+delta.x*f));
            _pitch=MAX(-0.75,MIN(0.75,_pitch+delta.y*f));
            CGPoint vel=[g velocityInView:self.floatWindow];
            _vyaw=MAX(-6,MIN(6,vel.x*0.0035));
            _vpitch=MAX(-6,MIN(6,vel.y*0.0035));
        }
    }

    if (g.state==UIGestureRecognizerStateEnded || g.state==UIGestureRecognizerStateCancelled) {
        if (_pressing && !_movedFar && _pressId!=FLWCtrlNone) [self.panel activateControl:_pressId];
        _pressing=NO; _pressId=FLWCtrlNone;
    }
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
            } @catch (NSException *e) { }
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
        if (fabs(_vyaw)<0.02 && fabs(_vpitch)<0.02) {
            _yaw += (kDefaultYaw-_yaw)*MIN(1,dt*0.35);
            _pitch += (kDefaultPitch-_pitch)*MIN(1,dt*0.35);
        }
    }

    CGFloat amp=self.panel.enable3dSelf?(0.35+self.panel.spin):0;
    CGFloat wy=_yaw+sin(_time*0.55)*0.12*amp;
    CGFloat wp=_pitch+cos(_time*0.72)*0.05*amp;
    [self.cam updateYaw:wy pitch:wp];

    CGSize screen=self.floatWindow.bounds.size;
    self.cam.panelSize=CGSizeMake(1000,600);
    self.cam.dist=1100;
    CGFloat k=[self fitScaleForScreen:screen];
    self.cam.focal=self.cam.dist*k*(0.78+0.22*a);
    CGFloat bob=sin(_time*1.25)*4+(1-a)*40;
    // 侧边位置：略偏左，像参考图那样留出手势区域
    self.cam.center=CGPointMake(screen.width*0.5, screen.height*0.5+bob);

    CATransform3D t=[self.cam panelTransform3D];
    CGFloat s=k*(0.78+0.22*a);
    CATransform3D sc=CATransform3DMakeScale(s,s,1);
    self.panel.layer.transform=CATransform3DConcat(t,sc);
    self.panel.center=self.cam.center;
    self.panel.alpha=1.0;
}

- (CGFloat)fitScaleForScreen:(CGSize)screen {
    CGFloat landscape = screen.width >= screen.height ? 1 : 0;
    CGFloat availW = screen.width  * (landscape ? 0.80 : 0.94);
    CGFloat availH = screen.height * (landscape ? 0.84 : 0.64);
    return MIN(availW/1000.0, availH/600.0) * self.panel.menuSize;
}
- (CGFloat)easeOut:(CGFloat)x { CGFloat f=1-MAX(0,MIN(1,x)); return 1-f*f*f; }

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
