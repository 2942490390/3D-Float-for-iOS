//
//  FLWFullscreenVC.m
//  3D Float for iOS (IPA 全屏版)
//
//  IPA 全屏版：
//   · 悬浮面板以明显 3D 倾斜 + 透视 + 呼吸摆动展示（与参考图一致）
//   · ★ 悬浮窗背后没有黑色背景：全透明，无 glow、无阴影矩形
//   · ★ 底部导航栏是【独立】的液态玻璃控件 FLWBottomNavBar（视觉/设置/主题），
//     与 3D 面板分离，点击带淡入过渡动画切换页面
//   · 面板背景图片叠底透明度可调（默认全透明）
//   · 横竖屏自适应
//

#import "FLWFullscreenVC.h"
#import "FLWPanelView.h"
#import "FLW3DCamera.h"
#import "FLWGlass.h"
#import "FLWBottomNavBar.h"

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
@property (nonatomic,strong) FLWBottomNavBar *navBar;
@end

@implementation FLWFullscreenVC

- (void)viewDidLoad {
    [super viewDidLoad];
    // ★ 背后无黑色背景：全透明
    self.view.backgroundColor=[UIColor clearColor];

    _cam=[[FLW3DCamera alloc] init];
    _appear=0; _time=0;
    _yaw=kDefaultYaw; _pitch=kDefaultPitch; _vyaw=_vpitch=0;

    self.stage=[[UIView alloc] initWithFrame:self.view.bounds];
    self.stage.backgroundColor=[UIColor clearColor];
    [self.view addSubview:self.stage];

    self.panel=[[FLWPanelView alloc] initWithFrame:CGRectZero];
    self.panel.layer.anchorPoint=CGPointMake(0.5,0.5);
    self.panel.alpha=1.0;
    // IPA 版隐藏侧栏，用独立底部导航栏
    self.panel.showSidebar=NO;
    [self.stage addSubview:self.panel];

    __weak typeof(self) weakSelf=self;
    self.panel.onPageChanged=^(NSInteger idx){ __strong typeof(weakSelf) s=weakSelf; if(s){ [s.navBar setSelectedIndex:idx animated:YES]; } };
    self.panel.onClose=^{ __strong typeof(weakSelf) s=weakSelf; if(s){ [s navHide]; } };
    self.panel.onExit=^{ __strong typeof(weakSelf) s=weakSelf; if(s){ [s navExit]; } };
    self.panel.onReset=^{ __strong typeof(weakSelf) s=weakSelf; if(s){ s->_yaw=kDefaultYaw; s->_pitch=kDefaultPitch; s->_vyaw=s->_vpitch=0; } };

    UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.delegate=self; pan.cancelsTouchesInView=NO;
    [self.stage addGestureRecognizer:pan];

    // 独立液态玻璃底部导航栏（与悬浮面板分离）
    self.navBar=[[FLWBottomNavBar alloc] init];
    self.navBar.onSelect=^(NSInteger idx){ __strong typeof(weakSelf) s=weakSelf; if(s){ [s.panel selectModuleAtIndex:idx animated:YES]; } };
    [self.view addSubview:self.navBar];

    [[NSNotificationCenter defaultCenter] addObserver:self
        selector:@selector(orientationChanged:) name:UIDeviceOrientationDidChangeNotification object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)navHide {
    [UIView animateWithDuration:0.28 animations:^{ self.panel.alpha=0; self.navBar.alpha=0; }
                     completion:^(BOOL f){ dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                         [UIView animateWithDuration:0.28 animations:^{ self.panel.alpha=1; self.navBar.alpha=1; }]; }); }];
}
- (void)navExit {
    UIAlertController *ac=[UIAlertController alertControllerWithTitle:@"退出菜单" message:@"确定要退出 3D Float 吗？" preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [ac addAction:[UIAlertAction actionWithTitle:@"退出" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){ exit(0); }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self startLoop]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_link invalidate]; _link=nil; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.stage.frame=self.view.bounds;
    // 底部导航栏：宽度自适应，安全区适配
    CGFloat w=MIN(self.view.bounds.size.width-32,420);
    CGFloat h=64;
    CGFloat bottom=MAX(24, self.view.safeAreaInsets.bottom+12);
    self.navBar.frame=CGRectMake((self.view.bounds.size.width-w)/2,
                                 self.view.bounds.size.height-bottom-h, w, h);
}

#pragma mark - 触摸
- (void)handlePan:(UIPanGestureRecognizer *)g {
    CGPoint loc=[g locationInView:self.stage];
    CGFloat u=0,v=0;
    BOOL onPlane=[self.cam unprojectPoint:loc toU:&u v:&v];
    BOOL inside=onPlane&&u>=0&&u<=1000&&v>=0&&v<=600;
    if (g.state==UIGestureRecognizerStateBegan) {
        _pressing=YES; _movedFar=NO; _pressAt=loc; _lastMouse=loc;
        _pressId=inside?[self.panel hitTestAtLogicPoint:CGPointMake(u,v)]:FLWCtrlNone;
        _vyaw=_vpitch=0;
    }
    CGPoint d=CGPointMake(loc.x-_lastMouse.x,loc.y-_lastMouse.y);
    _lastMouse=loc;
    if (_pressing&&!_movedFar&&fabs(loc.x-_pressAt.x)+fabs(loc.y-_pressAt.y)>16) {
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
            _yaw=MAX(-1.25,MIN(1.25,_yaw+d.x*f));
            _pitch=MAX(-0.75,MIN(0.75,_pitch+d.y*f));
            CGPoint vel=[g velocityInView:self.stage];
            _vyaw=MAX(-6,MIN(6,vel.x*0.0035));
            _vpitch=MAX(-6,MIN(6,vel.y*0.0035));
        }
    }
    if (g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled) {
        if (_pressing&&!_movedFar&&_pressId!=FLWCtrlNone) [self.panel activateControl:_pressId];
        _pressing=NO; _pressId=FLWCtrlNone;
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    if ([touch.view isDescendantOfView:self.navBar]) return NO;
    return YES;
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
    CGFloat landscape = sz.width >= sz.height ? 1 : 0;
    CGFloat availW = sz.width  * (landscape ? 0.80 : 0.96);
    CGFloat availH = sz.height * (landscape ? 0.80 : 0.60);
    CGFloat k=MIN(availW/1000.0, availH/600.0)*self.panel.menuSize;
    self.cam.panelSize=CGSizeMake(1000,600);
    self.cam.dist=1100;
    self.cam.focal=self.cam.dist*k*(0.78+0.22*a);
    CGFloat centerY=sz.height*0.5+sin(_time*1.25)*4;
    // 给底部导航栏留出空间
    centerY -= (self.navBar.bounds.size.height+30)*0.5;
    self.cam.center=CGPointMake(sz.width*0.5, centerY);

    CATransform3D t=[self.cam panelTransform3D];
    CGFloat s=k*(0.78+0.22*a);
    CATransform3D sc=CATransform3DMakeScale(s,s,1);
    self.panel.layer.transform=CATransform3DConcat(t,sc);
    self.panel.center=self.cam.center;
    self.panel.alpha=1.0;   // 保护液态玻璃
}
- (void)orientationChanged:(NSNotification *)n { dispatch_async(dispatch_get_main_queue(),^{ [self.view setNeedsLayout]; }); }
@end
