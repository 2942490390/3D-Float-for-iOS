//
//  FLWFullscreenVC.m
//  3D Float for iOS (IPA 全屏版)
//
//  全屏承载 3D 面板：
//   - 面板以明显 3D 角度倾斜 + 透视 + 呼吸摆动（与视频一致）
//   - 尺寸按屏幕自适应，横竖屏切换实时重算
//   - 液态玻璃：panel alpha 恒 1，玻璃视图父级无 mask
//

#import "FLWFullscreenVC.h"
#import "FLWPanelView.h"
#import "FLW3DCamera.h"
#import "FLWGlass.h"

static const CGFloat kDefaultYaw   = -0.38;
static const CGFloat kDefaultPitch =  0.10;

@interface FLWFullscreenVC () <UIGestureRecognizerDelegate> {
    CGFloat _yaw,_pitch,_vyaw,_vpitch,_appear,_time;
    BOOL _pressing,_movedFar;
    CGPoint _pressAt,_lastMouse;
    NSInteger _pressId;
    CADisplayLink *_link;
    CFTimeInterval _lastTS;
}
@property (nonatomic,strong) FLWPanelView *panel;
@property (nonatomic,strong) UIView *stage;
@property (nonatomic,strong) FLW3DCamera *cam;
@end

@implementation FLWFullscreenVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=[UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:1.0];

    [self addGlowAt:CGPointMake(0.2,0.15) color:[UIColor colorWithRed:0.23 green:0.48 blue:0.94 alpha:0.25] radius:180];
    [self addGlowAt:CGPointMake(0.85,0.85) color:[UIColor colorWithRed:0.54 green:0.36 blue:0.94 alpha:0.20] radius:160];

    _cam=[[FLW3DCamera alloc] init];
    _appear=0; _time=0;
    _yaw=kDefaultYaw; _pitch=kDefaultPitch; _vyaw=_vpitch=0;

    self.stage=[[UIView alloc] initWithFrame:self.view.bounds];
    self.stage.backgroundColor=[UIColor clearColor];
    [self.view addSubview:self.stage];

    UIView *shadow=[[UIView alloc] init];
    shadow.backgroundColor=[[UIColor blackColor] colorWithAlphaComponent:0.22];
    shadow.layer.cornerRadius=28;
    shadow.layer.shadowColor=[UIColor blackColor].CGColor;
    shadow.layer.shadowOpacity=0.4; shadow.layer.shadowRadius=30;
    shadow.userInteractionEnabled=NO;
    shadow.tag=99;
    [self.stage addSubview:shadow];

    self.panel=[[FLWPanelView alloc] initWithFrame:CGRectZero];
    self.panel.layer.anchorPoint=CGPointMake(0.5,0.5);
    self.panel.alpha=1.0;   // 保护液态玻璃
    [self.stage addSubview:self.panel];

    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate=self; pan.cancelsTouchesInView=NO;
    [self.stage addGestureRecognizer:pan];

    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(orientationChanged:) name:UIDeviceOrientationDidChangeNotification object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)addGlowAt:(CGPoint)pos color:(UIColor*)c radius:(CGFloat)r {
    UIView *g=[[UIView alloc] initWithFrame:CGRectMake(pos.x*self.view.bounds.size.width-r,
        pos.y*self.view.bounds.size.height-r,2*r,2*r)];
    g.layer.cornerRadius=r;
    g.backgroundColor=[c colorWithAlphaComponent:0.35];
    g.alpha=0.6;
    [self.view insertSubview:g atIndex:0];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self startLoop];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_link invalidate]; _link=nil;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.stage.frame=self.view.bounds;
}
- (void)orientationChanged:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(),^{ [self.view setNeedsLayout]; });
}

#pragma mark - 触摸
- (void)handlePan:(UIPanGestureRecognizer *)g {
    CGPoint loc=[g locationInView:self.stage];
    CGFloat u=0,v=0;
    BOOL onPlane=[self.cam unprojectPoint:loc toU:&u v:&v];
    BOOL inside=onPlane&&u>=0&&u<=1000&&v>=0&&v<=600;
    if (g.state==UIGestureRecognizerStateBegan) {
        _pressing=YES; _movedFar=NO; _pressAt=loc; _lastMouse=loc;
        _pressId=inside?[self.panel hitTestAtLogicPoint:CGPointMake(u,v)]:-1;
        _vyaw=_vpitch=0;
    }
    CGPoint d=CGPointMake(loc.x-_lastMouse.x,loc.y-_lastMouse.y);
    _lastMouse=loc;
    if (_pressing&&!_movedFar&&fabs(loc.x-_pressAt.x)+fabs(loc.y-_pressAt.y)>16) {
        _movedFar=YES;
        if (!(_pressId==FLWCtrlRot||(_pressId>=FLWCtrlS0&&_pressId<=FLWCtrlS3))) _pressId=-1;
    }
    if (_pressing) {
        if (_pressId==FLWCtrlRot) {
            [self.panel applySpinAtLogicPoint:CGPointMake(u,v)];
        } else if (_pressId>=FLWCtrlS0&&_pressId<=FLWCtrlS3) {
            [self applySlider:_pressId u:u];
        } else if (_pressId==-1) {
            CGFloat f=0.0035*(0.4+self.panel.spin);
            _yaw=MAX(-1.25,MIN(1.25,_yaw+d.x*f));
            _pitch=MAX(-0.75,MIN(0.75,_pitch+d.y*f));
            CGPoint vel=[g velocityInView:self.stage];
            _vyaw=MAX(-6,MIN(6,vel.x*0.0035));
            _vpitch=MAX(-6,MIN(6,vel.y*0.0035));
        }
    }
    if (g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled) {
        if (_pressing&&!_movedFar&&_pressId!=-1) [self.panel activateControl:_pressId];
        _pressing=NO; _pressId=-1;
    }
}
- (void)applySlider:(NSInteger)pid u:(CGFloat)u {
    if (pid<FLWCtrlS0||pid>FLWCtrlS2) return;
    CGFloat x0=246+18,x1=604-18;
    CGFloat t=MAX(0,MIN(1,(u-x0)/(x1-x0)));
    if (pid==FLWCtrlS0) self.panel.menuSize=0.80+0.35*t;
    if (pid==FLWCtrlS1) self.panel.fontScale=0.85+0.60*t;
    if (pid==FLWCtrlS2) { self.panel.alpha=0.35+0.65*t; self.panel.baseAlpha=self.panel.alpha; }
    [self.panel setNeedsDisplay];
}

#pragma mark - 循环
- (void)startLoop {
    if (_link) return;
    _link=[CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)tick:(CADisplayLink *)link {
    CFTimeInterval ts=link.timestamp;
    CGFloat dt=(CGFloat)(ts-_lastTS); _lastTS=ts;
    if (dt<=0) dt=1.0/120; if (dt>0.1) dt=0.1;
    _time+=dt;
    if (_appear<1) _appear=MIN(1,_appear+dt*2.6);
    CGFloat a=1-pow(1-_appear,3);

    if (!_pressing && self.panel.enable3dSelf) {
        _yaw+=_vyaw*dt; _pitch+=_vpitch*dt;
        CGFloat damp=pow(0.0015,dt);
        _vyaw*=damp; _vpitch*=damp;
        _yaw=MAX(-1.25,MIN(1.25,_yaw)); _pitch=MAX(-0.75,MIN(0.75,_pitch));
        if (fabs(_vyaw)<0.02 && fabs(_vpitch)<0.02) {
            _yaw += (kDefaultYaw-_yaw)*MIN(1,dt*0.35);
            _pitch += (kDefaultPitch-_pitch)*MIN(1,dt*0.35);
        }
    }

    CGFloat amp=self.panel.enable3dSelf?(0.35+self.panel.spin):0;
    CGFloat wy=_yaw+sin(_time*0.55)*0.12*amp;
    CGFloat wp=_pitch+cos(_time*0.72)*0.05*amp;
    [self.cam updateYaw:wy pitch:wp];

    CGSize sz=self.stage.bounds.size;
    // 全屏自适应：横屏用高度约束，竖屏用宽度约束
    CGFloat landscape = sz.width >= sz.height ? 1 : 0;
    CGFloat availW = sz.width  * (landscape ? 0.78 : 0.96);
    CGFloat availH = sz.height * (landscape ? 0.84 : 0.62);
    CGFloat k=MIN(availW/1000.0, availH/600.0)*self.panel.menuSize;
    self.cam.panelSize=CGSizeMake(1000,600);
    self.cam.dist=1100;
    self.cam.focal=self.cam.dist*k*(0.78+0.22*a);
    self.cam.center=CGPointMake(sz.width*0.5, sz.height*0.5+sin(_time*1.25)*4);

    CATransform3D t=[self.cam panelTransform3D];
    CGFloat s=k*(0.78+0.22*a);
    CATransform3D sc=CATransform3DMakeScale(s,s,1);
    self.panel.layer.transform=CATransform3DConcat(t,sc);
    self.panel.center=self.cam.center;
    self.panel.alpha=1.0;   // ★ 保护液态玻璃

    UIView *shadow=[self.stage viewWithTag:99];
    shadow.center=CGPointMake(self.cam.center.x,self.cam.center.y+26*s);
    shadow.bounds=CGRectMake(0,0,1000*s*0.92,600*s*0.86);
    shadow.alpha=0.5*a;
}
@end
