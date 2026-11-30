//
//  FLWFloatingWindow.m
//  3D Float for iOS —— dylib 悬浮窗容器
//
//  ★ 稳定性优先：不 makeKeyAndVisible、不抢 keyWindow、不用 NSInvocation /
//    CADisplayLink 循环；所有 UI 操作主线程 + @try 保护。
//
//  ★ 交互：注入只显示悬浮球；点击球才懒加载 3D 玻璃面板；再点球/X 收起。
//    球常驻可拖贴边；面板拖非控件区旋转（带阈值，不吞点击）；无底栏。
//
//  ★ 本次修复：
//    1) 容器 FLW3DContainer 逆透视 hitTest —— 3D 倾斜下控件可点。
//    2) pan 位移阈值 —— 微小抖动不吞点击。
//    3) FLWMotion 传感器 -> 壁纸裸眼3D视差（与横竖屏旋转解耦）。
//    4) FLWLog 全程日志 -> tmp/FLW3DFloat.log。
//

#import "FLWFloatingWindow.h"
#import "FLWThemePanelView.h"
#import "FLWThemeStore.h"
#import "FLWImages.h"
#import "FLW3DContainer.h"
#import "FLWMotion.h"
#import "FLWLog.h"
#import <objc/runtime.h>
#import <objc/message.h>

// ★★ b27 修复①（严重）：注入后宿主 IPA 主界面完全无法点击。
//   根因：本 dylib 创建了一个【全屏透明 UIWindow】(windowLevel=Normal+1,
//   userInteractionEnabled=YES)，即使背景 clearColor，它也会吞掉整个屏幕的
//   触摸事件，导致下方宿主 App 主界面无法交互。
//   修复：重写 hitTest —— 只有落在悬浮球 / 面板容器内的触点才交给本 window，
//   其余一律返回 nil，让事件穿透到下层宿主 window。
//   例外：present 系统相册时（rootVC.presentedViewController 非空）放行系统命中，
//   否则相册自身无法点击。
@interface FLWEventWindow : UIWindow
@property (nonatomic, weak) UIView *orbRef;
@property (nonatomic, weak) UIView *containerRef;
@end
@implementation FLWEventWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIViewController *root = self.rootViewController;
    if (root.presentedViewController) {
        return [super hitTest:point withEvent:event];   // 相册弹出时正常响应
    }
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit) return nil;
    if (self.orbRef && (hit == self.orbRef || [hit isDescendantOfView:self.orbRef])) return hit;
    if (self.containerRef && !self.containerRef.hidden &&
        (hit == self.containerRef || [hit isDescendantOfView:self.containerRef])) return hit;
    return nil;   // 穿透到下层宿主 App
}
@end

static UIImage *FLWOrbThemeImage(void) {
    NSInteger th = [FLWThemeStore shared].theme;
    NSArray *b64 = @[FLWImg_sunlit, FLWImg_mist, FLWImg_sakura];
    NSInteger idx = MAX(0, MIN(2, th));
    NSData *d = [[NSData alloc] initWithBase64EncodedString:b64[idx] options:0];
    return d ? [UIImage imageWithData:d] : nil;
}

@interface FLWFloatingWindow () <UIGestureRecognizerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UIWindow *floatWindow;
@property (nonatomic, strong) FLW3DContainer *container;  // 面板容器（3D 倾斜 + 逆透视命中）
@property (nonatomic, strong) FLWThemePanelView *panel;
@property (nonatomic, strong) UIView *orb;
@property (nonatomic, strong) UIImageView *orbIcon;
@property (nonatomic, assign) BOOL panelVisible;
@property (nonatomic, assign) BOOL windowBuilt;
@property (nonatomic, assign) CGFloat yaw, pitch;
@property (nonatomic, assign) CGPoint lastPanelPan, lastOrbPan;
@property (nonatomic, assign) CGPoint panelPanStart;
@property (nonatomic, assign) CGFloat lastPanYaw, lastPanPitch;
@property (nonatomic, assign) BOOL panelPanActive;
@property (nonatomic, assign) CGFloat lastMenuSize;      // b27：检测菜单大小滑块实时变化
@property (nonatomic, assign) BOOL pickerPresenting;     // b27：相册 present 期间放行事件
// ★★ b32：相册 present 期间悬浮 UI 退场（球+面板隐藏、3D 归位），避免遮挡相册。
//   不再用 b31 的轮询方案（它遍历 [app windows] 且跳过 self.floatWindow，
//   而相册恰恰 present 在 self.floatWindow.rootViewController 上 → 永远检测不到）。
@property (nonatomic, assign) BOOL prePickerPanelVisible;  // present 前的面板开合状态
@end

@implementation FLWFloatingWindow

+ (instancetype)shared {
    static FLWFloatingWindow *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[self alloc] init]; });
    return inst;
}

- (instancetype)init {
    if (self = [super init]) {
        _panelVisible = NO;
        _yaw = -0.34; _pitch = 0.08;
    }
    return self;
}

#pragma mark - 构建轻量窗口（只放悬浮球）

- (void)buildWindowIfNeeded {
    if (self.windowBuilt) return;
    self.windowBuilt = YES;
    @try {
        CGRect scr = [UIScreen mainScreen].bounds;
        // ★★ b27 修复①：用点击穿透的 FLWEventWindow 替代普通 UIWindow。
        FLWEventWindow *ew = [[FLWEventWindow alloc] initWithFrame:scr];
        self.floatWindow = ew;
        self.floatWindow.windowLevel = UIWindowLevelNormal + 1;
        self.floatWindow.hidden = NO;
        self.floatWindow.userInteractionEnabled = YES;
        self.floatWindow.backgroundColor = [UIColor clearColor];
        if (@available(iOS 13.0, *)) self.floatWindow.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        // 给穿透 window 一个空 rootVC，作为相册 present 的可靠宿主（见 onPickImage）。
        // 该 rootVC.view 不拦截事件（hitTest 由 FLWEventWindow 全权控制）。
        UIViewController *host = [[UIViewController alloc] init];
        host.view.backgroundColor = [UIColor clearColor];
        host.view.userInteractionEnabled = NO;
        self.floatWindow.rootViewController = host;

        self.orb = [self buildOrb];
        self.orb.center = CGPointMake(scr.size.width - 40, scr.size.height * 0.42);
        [self.floatWindow addSubview:self.orb];
        ew.orbRef = self.orb;   // 绑定穿透命中目标

        [[NSNotificationCenter defaultCenter] addObserver:self
            selector:@selector(onRotate:) name:UIDeviceOrientationDidChangeNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
            selector:@selector(onThemeChanged:) name:@"FLWThemeWallpaperDidChange" object:nil];
        FLWLog(@"[dylib] 悬浮窗口已构建，仅显示悬浮球");
    } @catch (NSException *e) { FLWLog(@"[dylib] buildWindow 异常: %@", e); }
}

#pragma mark - 相册退场（b32：主动式，present 前退场 / 关闭后恢复）
// ★★ b32 根因与方案（替代失效的 b31 轮询）：
//   相册由本浮层 self.floatWindow.rootViewController present，是【同一 window 内】的
//   presented 视图。b31 遍历 [app windows] 时明确 `continue` 跳过 self.floatWindow，
//   因此永远检测不到相册 → 退场从未触发（这是 b31 无效的直接原因）。
//   而"3D 开才遮挡"的根因：applyTransform 给 container 设了带 m34 的 CATransform3D，
//   3D 变换会为 layer 建立独立合成层并按 zOrder 提升，压过同 window 内后 present 的
//   相册视图；3D 关时 container 是 2D 平面层级，相册正常盖在其上 → 不遮挡。
//   ★★ b33 修正：b32 用"隐藏球+面板"消除遮挡，但这违背用户预期——点击上传的瞬间
//   面板消失，露出底下 IPA 主界面壁纸（用户之前点过主题卡=theme2 樱白），视觉上
//   就像"背景被换成樱白"，且用户要求"点击时什么都不变，只有选完图才换"。
//   事实上壁纸根本没被改，只是面板被 hidden 了。
//   真正解法：无需隐藏任何 UI。遮挡根因只是 3D transform 提升了 container 的
//   合成层 zOrder。present 相册前只把 3D transform 归位(2D)，相册作为后 present
//   的模态视图自然盖住面板；面板/球保持显示、壁纸保持原图，点击零视觉变化。
//   相册关闭后恢复原来的 3D 状态。
- (void)retreatUIForPhotoPicker {
    self.prePickerPanelVisible = self.panelVisible;
    [[FLWMotion shared] stopForOwner:self];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (self.container) self.container.layer.transform = CATransform3DIdentity; // 仅 3D 归位
    [CATransaction commit];
    [self.panel setSceneYaw:0 pitch:0];
    FLWLog(@"[dylib] 相册退场：仅3D归位，UI保持显示 (panelWas=%d)", self.prePickerPanelVisible);
}

- (void)restoreUIAfterPhotoPicker {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (self.container) self.container.layer.transform = CATransform3DIdentity;
    [CATransaction commit];
    if (self.prePickerPanelVisible) {
        [self applyTransform];                       // 恢复原来的 3D 倾斜
        __weak typeof(self) ws = self;
        [[FLWMotion shared] startWithParallax:^(CGFloat roll, CGFloat pitch) {
            __strong typeof(ws) s = ws; if (s) [s.panel setParallaxRoll:roll pitch:pitch];
        } owner:self];
    }
    FLWLog(@"[dylib] 相册关闭：3D 已恢复 (panel=%d)", self.prePickerPanelVisible);
}

- (void)applyOrbIconTo:(UIImageView *)icon {
    UIImage *img = FLWOrbThemeImage();
    if (!img) {
        icon.image = [UIImage systemImageNamed:@"cube.transparent"];
        icon.tintColor = [UIColor labelColor];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        return;
    }
    icon.image = img;
    icon.contentMode = UIViewContentModeScaleAspectFill;
}

- (void)onThemeChanged:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try { if (self.orbIcon) [self applyOrbIconTo:self.orbIcon]; }
        @catch (NSException *e) { FLWLog(@"[dylib] orbIcon 异常: %@", e); }
    });
}

- (UIView *)buildOrb {
    CGFloat r = 27;
    UIView *o = [[UIView alloc] initWithFrame:CGRectMake(0,0,r*2,r*2)];
    o.layer.cornerRadius = r;
    o.layer.cornerCurve = kCACornerCurveContinuous;
    o.layer.shadowColor = [UIColor blackColor].CGColor;
    o.layer.shadowOpacity = 0.28; o.layer.shadowRadius = 10; o.layer.shadowOffset = CGSizeMake(0,3);

    UIVisualEffect *eff = nil;
    // ★ b25 注入稳定性：原用 @available(iOS 26.0,*) ——它生成的运行时符号
    //   ___isPlatformVersionAtLeast 由宿主 SpringBoard 提供；宿主不导出该符号时
    //   在 buildOrb 处信号级崩溃（日志现象：show() 后立即重启、@catch 抓不到、
    //   第88行"悬浮窗口已构建"从未打印）。改用类存在性判断 + objc_msgSend，
    //   零外部符号依赖，效果与 iOS26 液态玻璃一致。
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (glassCls) {
        SEL effSel = NSSelectorFromString(@"effectWithStyle:");
        if ([glassCls respondsToSelector:effSel]) {
            id g = ((id (*)(id, SEL, NSInteger))objc_msgSend)(glassCls, effSel, 0); // Regular=0
            if (g) {
                SEL setInt = NSSelectorFromString(@"setInteractive:");
                if ([g respondsToSelector:setInt]) ((void (*)(id, SEL, BOOL))objc_msgSend)(g, setInt, YES);
                SEL setTint = NSSelectorFromString(@"setTintColor:");
                if ([g respondsToSelector:setTint]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(g, setTint,
                        [UIColor colorWithRed:0.18 green:0.50 blue:0.94 alpha:0.32]);
                }
                eff = (UIVisualEffect *)g;
            }
        }
    }
    if (!eff) {
        eff = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
    }
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:eff];
    glass.frame = o.bounds;
    glass.layer.cornerRadius = r; glass.layer.masksToBounds = YES;
    [o addSubview:glass];

    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(5, 5, r*2-10, r*2-10)];
    icon.contentMode = UIViewContentModeScaleAspectFill;
    icon.layer.cornerRadius = r-5; icon.layer.masksToBounds = YES;
    [self applyOrbIconTo:icon];
    [glass.contentView addSubview:icon];
    self.orbIcon = icon;

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(orbTapped)];
    tap.delegate = self;
    [o addGestureRecognizer:tap];
    UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(orbDragged:)];
    drag.delegate = self;
    [o addGestureRecognizer:drag];
    return o;
}

#pragma mark - 懒加载 3D 面板

- (void)buildPanelIfNeeded {
    if (self.container) return;
    [self layoutPanelForCurrentOrientation];
}

- (void)layoutPanelForCurrentOrientation {
    // ★★ b27 修复③（竖屏右上角异常）：注入 SpringBoard 时 floatWindow.bounds 可能
    //   不是真实全屏（尤其刚启动/旋转瞬间），用它算 center 会把面板顶到右上角。
    //   统一改用 [UIScreen mainScreen].bounds 作为尺寸基准，并把 floatWindow 本身
    //   也校正到该 bounds，保证容器永远落在真实屏幕正中。
    CGRect scr = [UIScreen mainScreen].bounds;
    if (self.floatWindow && !CGRectEqualToRect(self.floatWindow.frame, scr)) {
        self.floatWindow.frame = scr;
    }
    BOOL land = scr.size.width >= scr.size.height;
    CGFloat ms = [FLWThemeStore shared].menuSize; if (ms<=0) ms=1.0;
    CGFloat w, h;
    // ★★ b29：同 IPA —— 先定各方向最大宽，再用 w=maxW*ms，避免高度钳制
    //   把 w 钳成与 ms 无关的定值导致菜单大小滑块高位区间失效。
    if (land) {
        CGFloat maxW = MIN(scr.size.width * 0.80, (scr.size.height*0.86) * 1000.0/620.0);
        w = maxW * ms;
        h = w * 620.0/1000.0;
    } else {
        CGFloat maxW = MIN(scr.size.width * 0.82, (scr.size.height*0.78) * 620.0/1000.0);
        w = maxW * ms;
        h = w * 1000.0/620.0;
    }
    CGRect frame = CGRectMake((scr.size.width-w)/2, (scr.size.height-h)/2, w, h);

    if (!self.container) {
        self.container = [[FLW3DContainer alloc] initWithFrame:frame];
        self.container.backgroundColor = [UIColor clearColor];
        self.container.layer.cornerRadius = 26;
        self.container.layer.cornerCurve = kCACornerCurveContinuous;
        self.container.clipsToBounds = NO;

        self.panel = [[FLWThemePanelView alloc] initWithFrame:self.container.bounds];
        self.panel.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        self.panel.showsSidebar = YES;
        self.panel.showCloseButton = YES;
        __weak typeof(self) ws = self;
        self.panel.onClose = ^{ [ws hidePanel]; };
        self.panel.onNavigate = ^(NSInteger page){};
        // ★ b27 修复②：菜单大小滑块(401)拖动时实时重算容器尺寸。
        //   原实现只 applyTransform，menuSize 改变的是【容器 frame】(外层)，
        //   只有横竖屏切换才走 layoutPanelForCurrentOrientation，导致滑块不实时。
        //   现在：检测 menuSize 变化 -> 立即重新布局；否则仅同步 transform。
        //   字体大小(402)/透明度(403)只影响面板内部，不重排容器。
        self.panel.onConfigChanged = ^{
            __strong typeof(ws) s = ws; if (!s) return;
            CGFloat ms = [FLWThemeStore shared].menuSize; if (ms<=0) ms=1.0;
            if (fabs(ms - s.lastMenuSize) > 0.001) {
                s.lastMenuSize = ms;
                [s layoutPanelForCurrentOrientation];
            } else {
                [s applyTransform];
            }
        };
        // ★ 上传背景：找最上层 rootViewController present 系统相册。
        //   用户取消/非图片时不回调 panel，保持原样。
        self.panel.onPickImage = ^{
            __strong typeof(ws) s = ws; if (!s) return;
            if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) return;
            // ★★ b27 修复④：原实现遍历 keyWindow.rootViewController，注入 SpringBoard /
            //   裸 window 场景 keyWindow.isKeyWindow 常为 NO 或 rootVC 为空 -> "找不到宿主 VC"。
            //   直接用自建 floatWindow 的 rootViewController 作为稳定宿主 present。
            UIViewController *host = s.floatWindow.rootViewController;
            while (host.presentedViewController) host = host.presentedViewController;
            if (!host) { FLWLog(@"[dylib] 上传背景：找不到宿主 VC"); return; }
            s.pickerPresenting = YES;
            [s retreatUIForPhotoPicker];              // ★ b32：present 前先让悬浮 UI 退场，避免 3D 面板遮挡相册
            host.view.userInteractionEnabled = YES;   // 相册 present 期间放行 rootVC 命中
            UIImagePickerController *pic = [[UIImagePickerController alloc] init];
            pic.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
            pic.mediaTypes = @[@"public.image"];
            pic.allowsEditing = NO;
            pic.delegate = s;
            pic.modalPresentationStyle = UIModalPresentationPageSheet;
            [host presentViewController:pic animated:YES completion:nil];
        };
        // ★ 3D旋转是只读进度条；窗口倾斜只由拖动窗口 pan 手势驱动。
        [self.container addSubview:self.panel];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panelPan:)];
        pan.delegate = self;
        pan.cancelsTouchesInView = NO;
        [self.container addGestureRecognizer:pan];

        [self.floatWindow insertSubview:self.container belowSubview:self.orb];
        if ([self.floatWindow isKindOfClass:[FLWEventWindow class]]) {
            ((FLWEventWindow *)self.floatWindow).containerRef = self.container;
        }
        self.lastMenuSize = ms;
        FLWLog(@"[dylib] 面板首次构建完成");
    } else {
        self.container.frame = frame;
    }
    self.panel.frame = self.container.bounds;

    // ★★ b26 关键修复（dylib 注入后面板看不到内容）：
    //   本面板挂在【没有 rootViewController 的裸 UIWindow】上，不像 IPA 挂在
    //   UIViewController.view（有完整 layout 周期）。裸 window 不保证在
    //   insertSubview / 改 frame 后主动跑子视图布局链，导致：
    //     _panelGlass(UIVisualEffectView) 靠 autoresizingMask 撑开，但 frame 仍是
    //     CGRectZero → 其 contentView 为 0 → 挂在 contentView 上的 _canvas/壁纸/
    //     所有卡片虽已创建，却被 masksToBounds 裁成不可见。
    //   日志铁证：showPanel 完成、能拖动面板(container 有 frame、alpha>0)，
    //   但面板内部控件交互日志一条都没有 —— 空玻璃底板。
    //   修复：frame 确定后【显式】驱动布局链，让 _panelGlass 被 autoresizing 撑开、
    //   panel.layoutSubviews 正确设置 _canvas.bounds/transform 并重建出卡片。
    [self.container setNeedsLayout];
    [self.container layoutIfNeeded];
    [self.panel setNeedsLayout];
    [self.panel layoutIfNeeded];
    FLWLog(@"[dylib] 面板显式布局完成 panel=%@ glass=%.0fx%.0f",
           NSStringFromCGRect(self.panel.bounds),
           self.panel.bounds.size.width, self.panel.bounds.size.height);

    [self applyTransform];
}

#pragma mark - 交互

- (void)orbTapped {
    @try {
        FLWLog(@"[dylib] 悬浮球点击, 当前 panelVisible=%@", self.panelVisible?@"YES":@"NO");
        if (self.panelVisible) [self hidePanel];
        else [self showPanel];
    } @catch (NSException *e) { FLWLog(@"[dylib] orbTapped 异常: %@", e); }
}

- (void)orbDragged:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.floatWindow];
    if (g.state == UIGestureRecognizerStateBegan) {
        self.lastOrbPan = p;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        self.orb.center = p;
    } else if (g.state == UIGestureRecognizerStateEnded) {
        CGRect s = self.floatWindow.bounds;
        CGFloat x = MAX(30, MIN(s.size.width-30, self.orb.center.x));
        CGFloat y = MAX(60, MIN(s.size.height-60, self.orb.center.y));
        [UIView animateWithDuration:0.22 animations:^{ self.orb.center = CGPointMake(x,y); }];
    }
}

- (void)panelPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.floatWindow];
    if (g.state == UIGestureRecognizerStateBegan) {
        self.panelPanStart = p;
        self.lastPanYaw = _yaw; self.lastPanPitch = _pitch;
        self.panelPanActive = NO;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGFloat dx = p.x - self.panelPanStart.x, dy = p.y - self.panelPanStart.y;
        if (!self.panelPanActive) {
            if (fabs(dx) + fabs(dy) < 8) return;
            self.panelPanActive = YES;
            FLWLog(@"[dylib] 面板拖动旋转开始");
        }
        if (![FLWThemeStore shared].enable3dSelf) return;
        _yaw   = MAX(-1.05, MIN(1.05, self.lastPanYaw   + dx*0.006));
        _pitch = MAX(-0.7,  MIN(0.7,  self.lastPanPitch - dy*0.005));
        [self applyTransform];
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        if (self.panelPanActive) FLWLog(@"[dylib] 面板拖动结束 yaw=%.2f pitch=%.2f", _yaw, _pitch);
        self.panelPanActive = NO;
    }
}

- (void)applyTransform {
    if (!self.container) return;
    // ★ 恢复 b9：悬浮窗【面板本体】做 3D 透视旋转。命中由 FLW3DContainer 逆透视保证。
    [self.panel syncTiltIndicator:_yaw];
    if (![FLWThemeStore shared].enable3dSelf) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        self.container.layer.transform = CATransform3DIdentity;
        [CATransaction commit];
        [self.panel setSceneYaw:0 pitch:0];
        return;
    }
    CATransform3D t = CATransform3DIdentity;
    t.m34 = -1.0/600.0;
    t = CATransform3DRotate(t, _yaw, 0, 1, 0);
    t = CATransform3DRotate(t, _pitch, 1, 0, 0);
    // ★ 禁用隐式动画：transform 立即生效，点击/切页不放大抖动。
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.container.layer.transform = t;
    [CATransaction commit];
    [self.panel setSceneYaw:_yaw pitch:_pitch];
}

// 手势冲突：球手势只给球；面板拖动起点落在 UIControl 上则放弃（配合 FLW3DContainer 命中）
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    UIView *tv = touch.view;
    if (tv == self.orb || [tv isDescendantOfView:self.orb]) {
        return gr.view == self.orb;
    }
    if (gr.view == self.container) {
        // ★ 用逆透视命中判断起点是否在控件上（touch.view 在 3D 下会偏移）
        CGPoint p = [touch locationInView:self.container];
        UIView *v = [self.container hitTest:p withEvent:nil];
        if (!v) v = tv;
        while (v && v != self.container) {
            if ([v isKindOfClass:[UIControl class]]) {
                FLWLog(@"[dylib][pan] 起点在控件(tag=%ld)，放弃拖动", (long)v.tag);
                return NO;
            }
            v = v.superview;
        }
        return YES;
    }
    return NO;
}

- (void)onRotate:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (!self.windowBuilt) return;
            CGRect scr = [UIScreen mainScreen].bounds;
            self.floatWindow.frame = scr;
            CGFloat x = MAX(30, MIN(scr.size.width-30, self.orb.center.x));
            CGFloat y = MAX(60, MIN(scr.size.height-60, self.orb.center.y));
            self.orb.center = CGPointMake(x,y);
            if (self.panelVisible) [self layoutPanelForCurrentOrientation];
        } @catch (NSException *e) { FLWLog(@"[dylib] rotate 异常: %@", e); }
    });
}

#pragma mark - 公共 API

- (void)show {
    FLWLogInit();
    FLWLog(@"[dylib] show() 注入调用");
    @try {
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                [self buildWindowIfNeeded];
                self.floatWindow.hidden = NO;
            } @catch (NSException *e) { FLWLog(@"[dylib] show 异常: %@", e); }
        });
    } @catch (NSException *e) { FLWLog(@"[dylib] show outer 异常: %@", e); }
}

- (void)hide {
    dispatch_async(dispatch_get_main_queue(), ^{ self.floatWindow.hidden = YES; });
}

- (void)dismiss {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[FLWMotion shared] stop];
        self.floatWindow.hidden = YES;
        [[NSNotificationCenter defaultCenter] removeObserver:self];
        self.floatWindow = nil; self.container = nil; self.orb = nil; self.panel = nil;
        self.windowBuilt = NO; self.panelVisible = NO;
    });
}

- (void)showPanel {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [self buildWindowIfNeeded];
            [self buildPanelIfNeeded];
            // ★ b27：显示前按真实屏幕重算一次，彻底避免竖屏落在右上角。
            [self layoutPanelForCurrentOrientation];
            self.panelVisible = YES;
            self.container.hidden = NO;
            // ★ b27：重新显示时重建下雨动画（hidePanel 离屏期间动画被暂停）
            [self.panel refreshRain];
            self.container.alpha = 0;
            // 3D旋转进度条只读：窗口默认轻微左倾，之后只由拖动窗口改变
            _yaw = -0.20; _pitch = 0.06;
            [self applyTransform];
            [UIView animateWithDuration:0.30 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
                self.container.alpha = 1;
            } completion:nil];
            // 传感器 -> 空间场景观察角（与手动旋转共同驱动），以本悬浮窗为 owner
            __weak typeof(self) ws = self;
            [[FLWMotion shared] startWithParallax:^(CGFloat roll, CGFloat pitch) {
                __strong typeof(ws) s = ws; if (!s) return;
                [s.panel setParallaxRoll:roll pitch:pitch];
            } owner:self];
            FLWLog(@"[dylib] showPanel 完成");
        } @catch (NSException *e) { FLWLog(@"[dylib] showPanel 异常: %@", e); }
    });
}

- (void)hidePanel {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.panelVisible = NO;
        [[FLWMotion shared] stopForOwner:self];
        [UIView animateWithDuration:0.20 animations:^{
            self.container.alpha = 0;
        } completion:^(BOOL f){ self.container.hidden = YES; }];
        FLWLog(@"[dylib] hidePanel 完成");
    });
}

- (void)resetView { _yaw = -0.30; _pitch = 0.05; [self applyTransform]; }

#pragma mark - 系统相册选择（上传背景）
- (void)imagePickerController:(UIImagePickerController *)picker
didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    UIImage *img = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    if (img) [self.panel setCustomBackgroundImage:img];
    __weak typeof(self) ws = self;
    [picker dismissViewControllerAnimated:YES completion:^{
        __strong typeof(ws) s = ws; if (s) {
            s.pickerPresenting = NO;
            s.floatWindow.rootViewController.view.userInteractionEnabled = NO;
            [s restoreUIAfterPhotoPicker];            // ★ b32：相册关闭后恢复悬浮 UI
        }
    }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    __weak typeof(self) ws = self;
    [picker dismissViewControllerAnimated:YES completion:^{
        __strong typeof(ws) s = ws; if (s) {
            s.pickerPresenting = NO;
            s.floatWindow.rootViewController.view.userInteractionEnabled = NO;
            [s restoreUIAfterPhotoPicker];            // ★ b32：相册关闭后恢复悬浮 UI
        }
    }];
}

@end
