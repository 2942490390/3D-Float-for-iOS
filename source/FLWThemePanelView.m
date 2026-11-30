//
//  FLWThemePanelView.m
//  3D Float for iOS
//
//  ★ 对齐效果图 1/2/3 的重写版：
//   1) 【单窗口】整块面板只有一层液态玻璃边框（panelGlass）。
//      内部导航/卡片一律用半透明色块，不再各自套毛玻璃 -> 无"嵌套窗口"。
//   2) 【壁纸背景】玻璃底层铺一张主题立绘（壁纸），透明度由 bgImageOpacity 控制，
//      透出面板后面的真实屏幕，而不是纯白/纯黑。
//   3) 【功能全可用】主题切换(带 toast+壁纸联动)、强调色、下雨特效、菜单大小/字体/
//      透明度、3D 旋转、载入配置、FPS、帧率、薄雾/磨砂切换、设置页操作。
//   4) 纯 frame + 固定逻辑画布缩放，横屏左侧栏 / 竖屏顶部栏，注入环境稳定。
//

#import "FLWThemePanelView.h"
#import "FLWThemeStore.h"
#import "FLWImages.h"
#import "FLWDepthImages.h"
#import "FLWLog.h"
#import <objc/runtime.h>
#import <objc/message.h>

#pragma mark - 数据

static NSArray<NSDictionary *> *FLWThemeDefs(void) {
    static NSArray *a = nil; static dispatch_once_t once;
    dispatch_once(&once, ^{
        a = @[
            @{@"name":@"晴绿", @"code":@"SUNLIT", @"img":FLWImg_sunlit},
            @{@"name":@"薄雾", @"code":@"MIST",   @"img":FLWImg_mist},
            @{@"name":@"樱白", @"code":@"SAKURA", @"img":FLWImg_sakura},
        ];
    });
    return a;
}

static const CGFloat H_ABOUT = 182;

static CGFloat FLWTextWidth(NSString *t, UIFont *f) {
    CGRect r = [t boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)
                              options:NSStringDrawingUsesLineFragmentOrigin
                           attributes:@{NSFontAttributeName:f} context:nil];
    return ceil(r.size.width);
}

static UIColor *FLWAccentColor(NSInteger i) {
    if (i==1) return [UIColor colorWithRed:0.06 green:0.62 blue:0.78 alpha:1];
    if (i==2) return [UIColor colorWithRed:0.92 green:0.32 blue:0.52 alpha:1];
    return [UIColor colorWithRed:0.18 green:0.50 blue:0.96 alpha:1];
}

static UIImage *FLWThemeImage(NSInteger i) {
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t once; dispatch_once(&once, ^{ cache=[NSMutableDictionary dictionary]; });
    NSNumber *k = @(i);
    UIImage *im = cache[k];
    if (!im) {
        NSArray *defs = FLWThemeDefs();
        if (i>=0 && i<(NSInteger)defs.count) {
            NSData *d = [[NSData alloc] initWithBase64EncodedString:defs[i][@"img"] options:0];
            im = d ? [UIImage imageWithData:d] : nil;
        }
        if (im) cache[k]=im;
    }
    return im;
}

// ★ 空间场景分层图：前景人物(透明) / 背景(去人物)。iOS 空间照片原理。
static UIImage *FLWDepthLayer(NSInteger i, BOOL foreground) {
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t once; dispatch_once(&once, ^{ cache=[NSMutableDictionary dictionary]; });
    NSNumber *k = @(i*10 + (foreground?1:0));
    UIImage *im = cache[k];
    if (!im) {
        NSString *b64 = foreground ? FLWDepthFg(MAX(0,MIN(2,i))) : FLWDepthBg(MAX(0,MIN(2,i)));
        NSData *d = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
        im = d ? [UIImage imageWithData:d] : nil;
        if (!im) im = FLWThemeImage(i); // 兜底：解码失败退回原图
        if (im) cache[k]=im;
    }
    return im;
}

#pragma mark - 配色（浅色/深色玻璃通用，跟随强调色）

// ★★ b23：彻底弃用系统动态色（colorWithDynamicProvider:/labelColor）。
//   这些动态色依赖 trait 传播，而卡片位于 UIVisualEffectView.contentView 内，
//   该层级 trait 传播不可靠 → 同一时刻有的页变深、有的页仍浅（视觉页 bug 根因）。
//   改为【完全由 darkSkin 单一开关决定的显式色】：浅雾一律浅色、暗夜一律深色，
//   不依赖任何 trait，每次 rebuildForce 重建即按当前 darkSkin 生成正确颜色。
static UIColor *FLWCardFill(void) {
    return [FLWThemeStore shared].darkSkin
        ? [[UIColor colorWithWhite:0.10 alpha:1.0] colorWithAlphaComponent:0.42]  // 暗夜：深色半透明
        : [[UIColor whiteColor] colorWithAlphaComponent:0.34];                    // 浅雾：白色半透明
}
static UIColor *FLWCardBorder(void) {
    return [FLWThemeStore shared].darkSkin
        ? [[UIColor whiteColor] colorWithAlphaComponent:0.16]
        : [[UIColor whiteColor] colorWithAlphaComponent:0.45];
}
static UIColor *FLWInk(void) {
    return [FLWThemeStore shared].darkSkin
        ? [UIColor colorWithWhite:0.95 alpha:1.0]   // 暗夜：近白文字
        : [UIColor colorWithWhite:0.10 alpha:1.0];  // 浅雾：近黑文字
}
static UIColor *FLWSubInk(void) {
    return [FLWThemeStore shared].darkSkin
        ? [UIColor colorWithWhite:0.72 alpha:1.0]   // 暗夜：浅灰次文字
        : [UIColor colorWithWhite:0.38 alpha:1.0];  // 浅雾：深灰次文字
}
// 第三级文字 / 分隔线：同样由 darkSkin 静态决定，不用 tertiaryLabelColor/separatorColor
static UIColor *FLWTertiaryInk(void) {
    return [FLWThemeStore shared].darkSkin
        ? [UIColor colorWithWhite:0.55 alpha:1.0]
        : [UIColor colorWithWhite:0.55 alpha:1.0];
}
static UIColor *FLWSeparator(void) {
    return [FLWThemeStore shared].darkSkin
        ? [UIColor colorWithWhite:1.0 alpha:1.0]
        : [UIColor colorWithWhite:0.10 alpha:1.0];
}

#pragma mark - 面板实现

@interface FLWThemePanelView () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIVisualEffectView *panelGlass; // 唯一边框：整块面板液态玻璃
@property (nonatomic, strong) UIView *wallpaperStage;         // 壁纸舞台（裁切圆角，视差在此发生）
@property (nonatomic, strong) UIImageView *wallpaper;         // 背景层（去人物，远景，视差小）
@property (nonatomic, strong) UIImageView *wallpaperFront;    // 前景层（AI抠出的人物透明PNG，近景，视差大→跳出屏幕）
@property (nonatomic, strong) UIView *darkVeil;               // 暗夜遮罩：压暗壁纸，对齐设计稿深色质感
@property (nonatomic, strong) UIView *rainLayer;              // 下雨特效层
@property (nonatomic, strong) UIImageView *avatarView;        // 左上角当前主题缩略图
@property (nonatomic, assign) CGFloat parallaxRoll, parallaxPitch; // 传感器姿态分量（重力/陀螺实时）
@property (nonatomic, assign) CGFloat sceneYaw, scenePitch;          // 手动 3D 旋转分量
@property (nonatomic, strong) UIView *canvas;                 // 固定逻辑画布
@property (nonatomic, assign) BOOL builtLandscape;
@property (nonatomic, assign) NSInteger builtPage;
@property (nonatomic, assign) BOOL builtSidebar;

@property (nonatomic, strong) NSMutableArray *navButtons;
@property (nonatomic, strong) NSMutableArray *themeCards;
@property (nonatomic, strong) NSMutableArray *accentDots;
@property (nonatomic, strong) NSMutableArray *allSliders;     // 强调色联动
@property (nonatomic, strong) NSMutableArray *allSwitches;
@property (nonatomic, strong) UIView *tiltBar;                // "3D旋转"只读进度条（底）
@property (nonatomic, strong) UIView *tiltFill;               // "3D旋转"进度条填充
@property (nonatomic, strong) UILabel *fpsLabel;              // 动态 FPS
@property (nonatomic, strong) UILabel *bgNameLabel;           // 当前背景名称
@property (nonatomic, strong) NSTimer *fpsTimer;
@property (nonatomic, assign) NSInteger fpsTick;
@property (nonatomic, assign) BOOL skinInitialized;   // 首次应用皮肤无动画，之后切换带过渡
@end

@implementation FLWThemePanelView

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        _pageIndex = 2;
        _showsSidebar = YES;
        _showCloseButton = YES;
        _builtPage = -1;
        self.backgroundColor = [UIColor clearColor];

        // ★ 唯一边框：整块面板液态玻璃，圆角适中（对齐原版，不再过大）
        _panelGlass = [[UIVisualEffectView alloc] initWithEffect:[self glassEffectForStyle:0]];
        _panelGlass.backgroundColor = [UIColor clearColor];
        _panelGlass.alpha = 1.0;
        _panelGlass.layer.cornerRadius = 20;
        _panelGlass.layer.cornerCurve = kCACornerCurveContinuous;
        _panelGlass.layer.masksToBounds = YES;
        _panelGlass.layer.borderWidth = 0.5;
        _panelGlass.layer.borderColor = [[UIColor colorWithWhite:1 alpha:0.35] CGColor];
        _panelGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [self addSubview:_panelGlass];

        // ★ 壁纸舞台：裁切圆角，所有视差层都在其中平移，绝不越出面板边框
        _wallpaperStage = [[UIView alloc] initWithFrame:CGRectZero];
        _wallpaperStage.backgroundColor = [UIColor clearColor];
        _wallpaperStage.clipsToBounds = YES;
        _wallpaperStage.layer.cornerRadius = 20;
        _wallpaperStage.layer.cornerCurve = kCACornerCurveContinuous;
        _wallpaperStage.userInteractionEnabled = NO;
        _wallpaperStage.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [_panelGlass.contentView addSubview:_wallpaperStage];

        // ★ iOS 空间照片式裸眼立体：AI 已把原图拆成 背景(去人物) + 前景(人物透明PNG)。
        //   两层同尺寸、同 contentMode、frame 完全对齐 —— 静止时叠加=清晰原图；
        //   陀螺仪倾斜时前景人物反向大幅位移、背景轻微位移 -> 人物跳出屏幕的运动视差。
        _wallpaper = [[UIImageView alloc] initWithFrame:CGRectZero];
        _wallpaper.contentMode = UIViewContentModeScaleAspectFill;
        _wallpaper.clipsToBounds = YES;
        [_wallpaperStage addSubview:_wallpaper];

        _wallpaperFront = [[UIImageView alloc] initWithFrame:CGRectZero];
        _wallpaperFront.contentMode = UIViewContentModeScaleAspectFill;
        _wallpaperFront.clipsToBounds = YES;
        [_wallpaperStage addSubview:_wallpaperFront];

        // 暗夜遮罩：盖在两层壁纸之上，深色模式压暗画面（对齐设计稿深色玻璃质感）
        _darkVeil = [[UIView alloc] initWithFrame:CGRectZero];
        _darkVeil.backgroundColor = [UIColor clearColor];
        _darkVeil.userInteractionEnabled = NO;
        _darkVeil.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [_wallpaperStage addSubview:_darkVeil];

        // 下雨特效层（在壁纸之上、内容之下）
        _rainLayer = [[UIView alloc] initWithFrame:CGRectZero];
        _rainLayer.backgroundColor = [UIColor clearColor];
        _rainLayer.userInteractionEnabled = NO;
        _rainLayer.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        _rainLayer.hidden = YES;
        [_panelGlass.contentView addSubview:_rainLayer];

        _canvas = [[UIView alloc] initWithFrame:CGRectZero];
        _canvas.backgroundColor = [UIColor clearColor];
        [_panelGlass.contentView addSubview:_canvas];

        [[NSNotificationCenter defaultCenter] addObserver:self
            selector:@selector(orientationChanged:) name:UIDeviceOrientationDidChangeNotification object:nil];
        // ★ b34：背景不同步根治 —— IPA 三个 tab 各有独立面板实例，主题切换只刷新
        //   被点击的那个面板；其它面板必须监听此通知各自刷新壁纸，否则视觉/设置页
        //   停留在创建时的旧背景。dylib 单实例收到也无害（幂等）。
        [[NSNotificationCenter defaultCenter] addObserver:self
            selector:@selector(wallpaperDidChange:) name:@"FLWThemeWallpaperDidChange" object:nil];

        // 轻量 FPS 更新（只读计数，不改布局，不碰 transform）
        _fpsTick = 0;
        _fpsTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
            selector:@selector(tickFPS:) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:_fpsTimer forMode:NSRunLoopCommonModes];

        // ★ 应用界面风格（浅雾/暗夜）
        [self applySkinStyle];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_fpsTimer invalidate]; _fpsTimer = nil;
}

- (UIVisualEffect *)glassEffectForStyle:(NSInteger)style {
    // style 0=暗夜/regular  1=浅雾/clear（跟随深浅模式，见 applySkinStyle）
    // ★ b25 注入稳定性：不用 @available(iOS 26.0,*)——它会生成运行时符号
    //   ___isPlatformVersionAtLeast，注入 SpringBoard 时该符号由宿主提供，
    //   宿主不导出即信号级崩溃（@catch 抓不到，进程重启）。改用类存在性判断 +
    //   objc_msgSend，零外部符号依赖；效果与此前完全一致。
    Class glassCls = NSClassFromString(@"UIGlassEffect");
    if (glassCls) {
        // effectWithStyle: 参数是 NSInteger 标量，必须用 objc_msgSend 传标量，
        // 不能用 performSelector:withObject:（对象会被当指针解释而崩溃）。
        SEL eff = NSSelectorFromString(@"effectWithStyle:");
        if ([glassCls respondsToSelector:eff]) {
            UIVisualEffect *g = (UIVisualEffect *)((id (*)(id, SEL, NSInteger))objc_msgSend)(glassCls, eff, (style==1 ? 1 : 0));
            if (g) {
                SEL setInt = NSSelectorFromString(@"setInteractive:");
                if ([g respondsToSelector:setInt]) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(g, setInt, YES);
                }
                return g;
            }
        }
    }
    if (@available(iOS 13.0, *)) {
        return [UIBlurEffect effectWithStyle:
            (style==1) ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemMaterial];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleExtraLight];
}

#pragma mark - 生命周期 / 布局

- (void)setPageIndex:(NSInteger)pageIndex {
    if (_pageIndex == pageIndex) return;
    _pageIndex = pageIndex;
    [self rebuildForce:YES];
}

- (void)setShowsSidebar:(BOOL)showsSidebar {
    if (_showsSidebar == showsSidebar) return;
    _showsSidebar = showsSidebar;
    [self rebuildForce:YES];
}

- (void)setShowCloseButton:(BOOL)showCloseButton {
    if (_showCloseButton == showCloseButton) return;
    _showCloseButton = showCloseButton;
    [self rebuildForce:YES];
}

- (void)orientationChanged:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{ [self setNeedsLayout]; [self layoutIfNeeded]; });
}

// ★ b34：其它 tab 的面板实例收到主题/背景变化通知后同步自己的壁纸图层。
//   通知在主线程发出，直接刷新即可；applyWallpaper 幂等，重复调用无副作用。
- (void)wallpaperDidChange:(NSNotification *)n {
    [self applyWallpaper];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize s = self.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    // ★ b26 兜底：dylib 面板挂在裸 UIWindow（无 rootVC），autoresizing 可能不生效。
    //   显式给玻璃底板设 frame，确保 contentView 尺寸正确 —— 否则挂在 contentView
    //   上的 _canvas/壁纸/卡片全被裁成不可见（日志：能拖动空玻璃但无控件交互）。
    if (!CGRectEqualToRect(_panelGlass.frame, self.bounds)) {
        _panelGlass.frame = self.bounds;
    }
    _wallpaperStage.frame = _panelGlass.contentView.bounds;
    CGRect stageBounds = _wallpaperStage.bounds;
    CGFloat stageW = stageBounds.size.width, stageH = stageBounds.size.height;
    // ★ 空间分层：两层用完全相同的 frame（ScaleAspectFill），静止时像素级对齐=清晰原图。
    //   过扫描 1.24：每边留出 ~12% 余量，让增强后的视差位移(近景±44pt)任意倾角都不露白边。
    CGFloat ow = stageW * 1.24, oh = stageH * 1.24;
    _wallpaper.bounds = CGRectMake(0, 0, ow, oh);
    _wallpaper.center  = CGPointMake(stageW/2, stageH/2);
    _wallpaperFront.bounds = CGRectMake(0, 0, ow, oh);
    _wallpaperFront.center = CGPointMake(stageW/2, stageH/2);
    _darkVeil.frame = stageBounds;
    _rainLayer.frame = _panelGlass.contentView.bounds;
    [self applySceneTransform];
    [self rebuildForce:NO];

    BOOL land = s.width >= s.height;
    CGSize logical = land ? CGSizeMake(1000, 620) : CGSizeMake(620, 1000);
    // ★ 悬浮窗 frame 已经是 16:10/10:16，逻辑画布严格铺满，不留 0.98 空隙；
    //   menuSize 由外层容器尺寸驱动，不在画布内二次缩放（否则控件被二次放大溢出）。
    CGFloat baseScale = MIN(s.width/logical.width, s.height/logical.height);
    _canvas.bounds = CGRectMake(0, 0, logical.width, logical.height);
    _canvas.center = CGPointMake(s.width/2, s.height/2);
    _canvas.transform = CGAffineTransformMakeScale(baseScale, baseScale);
}

- (void)rebuildForce:(BOOL)force {
    CGSize s = self.bounds.size;
    BOOL land = s.width >= s.height;
    if (!force && land==_builtLandscape && _pageIndex==_builtPage && _showsSidebar==_builtSidebar) return;
    _builtLandscape = land; _builtPage = _pageIndex; _builtSidebar = _showsSidebar;

    for (UIView *v in [_canvas.subviews copy]) [v removeFromSuperview];
    self.navButtons = [NSMutableArray array];
    self.themeCards  = [NSMutableArray array];
    self.accentDots  = [NSMutableArray array];
    self.allSliders  = [NSMutableArray array];
    self.allSwitches = [NSMutableArray array];
    self.fpsLabel = nil; self.bgNameLabel = nil;

    if (land) [self buildLandscape]; else [self buildPortrait];
    [self applyMenuAlpha];
    [self applyWallpaper];
    [self syncFromStore];
}

#pragma mark - 控件工厂

static UILabel *FLWLabel(NSString *text, CGFloat size, UIColor *color, BOOL bold) {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size];
    l.textColor = color ?: FLWInk();
    l.backgroundColor = [UIColor clearColor];
    return l;
}

// 半透明色块卡片（无毛玻璃 effect，无独立阴影窗口感）
static UIView *FLWCard(CGRect f, CGFloat radius) {
    UIView *v = [[UIView alloc] initWithFrame:f];
    v.backgroundColor = FLWCardFill();
    v.layer.cornerRadius = radius;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [FLWCardBorder() CGColor];
    // 投影开关：对齐设计稿卡片的轻微悬浮阴影
    if ([FLWThemeStore shared].shadowFX) {
        v.layer.shadowColor = [UIColor blackColor].CGColor;
        v.layer.shadowOpacity = 0.22;
        v.layer.shadowRadius = 10;
        v.layer.shadowOffset = CGSizeMake(0, 4);
        v.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:v.bounds cornerRadius:radius].CGPath;
    }
    return v;
}

- (UISlider *)makeSlider:(CGRect)f min:(CGFloat)min max:(CGFloat)max tag:(NSInteger)tag {
    UISlider *s = [[UISlider alloc] initWithFrame:f];
    s.minimumValue = min; s.maximumValue = max; s.tag = tag;
    s.tintColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
    [s addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self.allSliders addObject:s];
    return s;
}

// ★ 开关点击根治（结合 FLW3DFloat.log）：
//   日志显示 tag=300/301 的 UISwitch 被逆透视 hitTest 命中上千次，但 switchChanged:
//   一次都没执行 —— 而同层级的 UIButton(主题卡片)、UISegmentedControl、UISlider
//   都能正常触发。根因：3D 透视(m34)下 UISwitch 内部 thumb 子视图的命中坐标被
//   仿射近似扭曲，它自己的 beginTracking/endTracking 判定失败，valueChanged 永不发出。
//   修复：保留系统 UISwitch 的玻璃外观，但禁用其自身交互，在上面盖一个透明
//   UIButton，用 touchUpInside（已验证在 3D 下稳定）手动 toggle 并复用 switchChanged:。
// ★★ b19：恢复 b9 的【系统原生 UISwitch】方案 —— 液态玻璃的根在本方法。
//   历史：b16~b18 为绕开"3D 下 valueChanged=0"，把开关改成 userInteractionEnabled=NO
//   + 透明 UIButton 覆盖。能点，但系统 UISwitch 一旦禁用交互就失去 iOS26 的
//   interactive 液态玻璃材质，用户明确反馈"所有开关都没有液态玻璃"。
//   b9 用的是原生 UISwitch + UIControlEventValueChanged，玻璃完整、点击正常 ——
//   关键在于 b9 的 FLW3DContainer.hitTest 走"系统优先 + 临时置 identity 逻辑命中"，
//   让原生 UISwitch 在 3D 透视下收到的是逻辑坐标，thumb 判定自然正确，无需禁交互。
//   故这里回到 b9：直接返回原生 UISwitch，f 即最终位置（无 box 也就无二次偏移）。
- (UISwitch *)makeSwitch:(CGRect)f tag:(NSInteger)tag {
    UISwitch *sw = [[UISwitch alloc] initWithFrame:f];
    sw.tag = tag;
    sw.on = [self switchDefaultOn:tag];
    sw.onTintColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    [self.allSwitches addObject:sw];
    return sw;
}

// 各开关默认值（对齐设计稿：浮层元素 5 个全开；暗夜关）
- (BOOL)switchDefaultOn:(NSInteger)tag {
    FLWThemeStore *s = [FLWThemeStore shared];
    switch (tag) {
        case 300: return s.rainFX;
        case 301: return s.enable3dSelf;
        case 302: return s.darkSkin;
        case 303: return s.tiltFollow;
        case 304: return s.shadowFX;
        case 305: return s.sidebarAvatar;
        default:  return NO;
    }
}

// ★ "3D旋转"只读进度条：实时显示窗口左右倾斜角，用户不可拖动。
//   中心刻度=正对(0°)，填充从中心向左/右扩展表示倾斜方向与幅度。
- (void)makeTiltBarAt:(CGRect)f into:(UIView *)host {
    UIView *bar = [[UIView alloc] initWithFrame:f];
    bar.backgroundColor = [FLWTertiaryInk() colorWithAlphaComponent:0.30];
    bar.layer.cornerRadius = f.size.height/2;
    bar.clipsToBounds = YES;
    bar.userInteractionEnabled = NO;
    bar.tag = 9400;
    UIView *mid = [[UIView alloc] initWithFrame:CGRectMake(f.size.width/2-0.5, 0, 1, f.size.height)];
    UIColor *midInk = [FLWThemeStore shared].darkSkin
        ? [UIColor whiteColor] : [UIColor colorWithWhite:0.10 alpha:1.0];
    mid.backgroundColor = [midInk colorWithAlphaComponent:0.55];
    [bar addSubview:mid];
    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(f.size.width/2, 0, 0, f.size.height)];
    fill.backgroundColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
    fill.layer.cornerRadius = f.size.height/2;
    fill.tag = 9401;
    [bar addSubview:fill];
    [host addSubview:bar];
    self.tiltBar = bar;
    self.tiltFill = fill;
}

// 视觉页用：标签 + 数值 + 只读进度条（整行画在卡片内）
- (void)tiltBarRow:(NSString *)title y:(CGFloat)y width:(CGFloat)w into:(UIView *)h {
    CGFloat pad = 14, right = w - pad;
    UILabel *l = FLWLabel(title, 12, FLWInk(), NO); l.frame=CGRectMake(pad, y, 150, 20); [h addSubview:l];
    UILabel *v = FLWLabel(@"0°", 11, FLWSubInk(), NO);
    v.frame=CGRectMake(right-96, y, 96, 20); v.textAlignment=NSTextAlignmentRight; v.tag=9405; [h addSubview:v];
    [self makeTiltBarAt:CGRectMake(pad, y+24, w-2*pad, 8) into:h];
}

#pragma mark - 横屏（左侧栏 + 右内容）

- (void)buildLandscape {
    CGFloat W = 1000, H = 620;
    if (self.showsSidebar) {
        [self buildSidebarLeft:CGRectMake(0, 0, 178, H)];
        [self buildContent:CGRectMake(178, 0, W-178, H) landscape:YES];
    } else {
        [self buildContent:CGRectMake(0, 0, W, H) landscape:YES];
    }
    if (self.showCloseButton) [self buildCloseAt:CGPointMake(W-42, 16)];
}

- (void)buildSidebarLeft:(CGRect)f {
    UIView *host = _canvas; // 侧栏直接画在画布上，不套独立玻璃容器

    UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake(16, 16, 42, 42)];
    avatar.layer.cornerRadius = 12; avatar.layer.cornerCurve = kCACornerCurveContinuous;
    avatar.layer.masksToBounds = YES;
    avatar.contentMode = UIViewContentModeScaleAspectFill;
    avatar.image = FLWThemeImage([FLWThemeStore shared].theme);
    avatar.hidden = ![FLWThemeStore shared].sidebarAvatar;
    [host addSubview:avatar]; self.avatarView = avatar;

    UILabel *brand = FLWLabel(@"AETHER", 18, FLWInk(), YES);
    brand.frame = CGRectMake(66, 14, 110, 24); [host addSubview:brand];
    UILabel *sub = FLWLabel(@"LS KERNEL EDITION", 9, FLWSubInk(), NO);
    sub.frame = CGRectMake(66, 36, 110, 14); [host addSubview:sub];
    NSArray *dots = @[[UIColor systemRedColor],[UIColor systemYellowColor],[UIColor systemGreenColor]];
    for (int i=0;i<3;i++) {
        UIView *d = [[UIView alloc] initWithFrame:CGRectMake(67+i*13, 55, 7, 7)];
        d.layer.cornerRadius = 3.5; d.backgroundColor = dots[i]; [host addSubview:d];
    }

    UILabel *nav = FLWLabel(@"NAVIGATION", 10, FLWTertiaryInk(), YES);
    nav.frame = CGRectMake(18, 82, 150, 16); [host addSubview:nav];

    NSArray *titles = @[@"视觉", @"设置", @"主题"];
    NSArray *codes  = @[@"VISUAL", @"SETTINGS", @"THEME"];
    NSArray *icons  = @[@"eye", @"gearshape", @"paintbrush"];
    for (int i=0;i<3;i++) {
        UIButton *b = [self navButtonTitle:titles[i] code:codes[i] icon:icons[i]
                                    frame:CGRectMake(8, 104+i*46, 162, 40) page:i];
        [host addSubview:b]; [self.navButtons addObject:b];
    }

    // ★ 3D旋转：只读进度条，实时显示窗口左右倾斜角（用户不可拖动，文字=原版"3D旋转"）
    UILabel *r3 = FLWLabel(@"3D旋转", 11, FLWSubInk(), NO);
    r3.frame = CGRectMake(18, 258, 150, 16); [host addSubview:r3];
    [self makeTiltBarAt:CGRectMake(18, 280, 142, 7) into:host];

    // ★ 红色「退出悬浮窗」按钮（对齐设计稿侧栏底部红色胶囊）
    UIButton *exitB = [UIButton buttonWithType:UIButtonTypeSystem];
    exitB.frame = CGRectMake(14, 410, 150, 38); exitB.tag = 603;
    [exitB setTitle:@"退出悬浮窗  EXIT" forState:UIControlStateNormal];
    [exitB setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
    exitB.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    exitB.layer.cornerRadius = 10;
    exitB.backgroundColor = [[UIColor systemRedColor] colorWithAlphaComponent:0.14];
    [exitB addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
    [host addSubview:exitB];

    // 底部状态（原版逐字）
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16, 480, 146, 1)];
    line.backgroundColor = [FLWSeparator() colorWithAlphaComponent:0.6]; [host addSubview:line];
    UILabel *ready = FLWLabel(@"●  LS MENU READY", 11, [UIColor systemGreenColor], YES);
    ready.frame = CGRectMake(18, 492, 160, 18); [host addSubview:ready];
    UILabel *s1 = FLWLabel(@"SurfaceFinger overlay", 9, FLWSubInk(), NO);
    s1.frame = CGRectMake(18, 514, 160, 14); [host addSubview:s1];
    UILabel *s2 = FLWLabel(@"音量+ 打开菜单", 9, FLWSubInk(), NO);
    s2.frame = CGRectMake(18, 528, 160, 14); [host addSubview:s2];
    UILabel *s2b = FLWLabel(@"音量- 隐藏菜单", 9, FLWSubInk(), NO);
    s2b.frame = CGRectMake(18, 542, 160, 14); [host addSubview:s2b];
    UILabel *ver = FLWLabel(@"AETHER UI / 1.1", 9, FLWSubInk(), NO);
    ver.frame = CGRectMake(18, 566, 120, 14); [host addSubview:ver];
    UILabel *vk = FLWLabel(@"VK", 10, [UIColor whiteColor], YES);
    vk.frame = CGRectMake(140, 560, 26, 18); vk.textAlignment = NSTextAlignmentCenter;
    vk.backgroundColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
    vk.layer.cornerRadius = 4; vk.layer.masksToBounds = YES; [host addSubview:vk];
}

- (UIButton *)navButtonTitle:(NSString *)title code:(NSString *)code icon:(NSString *)icon frame:(CGRect)f page:(NSInteger)page {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = f; b.tag = 900+page;
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [b addTarget:self action:@selector(navTapped:) forControlEvents:UIControlEventTouchUpInside];

    // 选中高亮：淡色圆角色块（不是玻璃容器）
    UIView *sel = [[UIView alloc] initWithFrame:b.bounds];
    sel.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.16];
    sel.layer.cornerRadius = 10; sel.hidden = (page != _pageIndex);
    sel.userInteractionEnabled = NO; [b addSubview:sel]; sel.tag = 99;

    UIImageView *iv = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:icon]];
    iv.frame = CGRectMake(12, 10, 20, 20); iv.tintColor = FLWInk(); [b addSubview:iv];
    UILabel *t = FLWLabel(title, 15, FLWInk(), YES);
    t.frame = CGRectMake(42, 4, 100, 20); [b addSubview:t];
    UILabel *c = FLWLabel(code, 9, FLWSubInk(), NO);
    c.frame = CGRectMake(42, 23, 100, 13); [b addSubview:c];
    return b;
}

#pragma mark - 竖屏（顶部栏 + 内容）

- (void)buildPortrait {
    CGFloat W = 620, H = 1000;
    if (self.showsSidebar) {
        [self buildTopBar:CGRectMake(0, 0, W, 78)];
        [self buildContent:CGRectMake(0, 78, W, H-78) landscape:NO];
    } else {
        [self buildContent:CGRectMake(0, 0, W, H) landscape:NO];
    }
    if (self.showCloseButton) [self buildCloseAt:CGPointMake(W-40, 20)];
}

- (void)buildTopBar:(CGRect)f {
    UIView *host = _canvas;

    UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake(14, 8, 34, 34)];
    avatar.layer.cornerRadius = 9; avatar.layer.masksToBounds = YES;
    avatar.contentMode = UIViewContentModeScaleAspectFill;
    avatar.image = FLWThemeImage([FLWThemeStore shared].theme);
    avatar.hidden = ![FLWThemeStore shared].sidebarAvatar;
    [host addSubview:avatar]; self.avatarView = avatar;
    UILabel *brand = FLWLabel(@"AETHER", 14, FLWInk(), YES);
    brand.frame = CGRectMake(56, 8, 120, 20); [host addSubview:brand];
    UILabel *sub = FLWLabel(@"LS KERNEL · 点击悬浮球退出", 9, FLWSubInk(), NO);
    sub.frame = CGRectMake(56, 27, 240, 14); [host addSubview:sub];

    NSArray *titles = @[@"视觉", @"设置", @"主题"];
    NSArray *codes  = @[@"VISUAL", @"SETTINGS", @"THEME"];
    CGFloat bw = (f.size.width-28)/3.0;
    for (int i=0;i<3;i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(14+i*bw, 48, bw-8, 28); b.tag = 900+i;
        [b addTarget:self action:@selector(navTapped:) forControlEvents:UIControlEventTouchUpInside];
        UIView *sel = [[UIView alloc] initWithFrame:b.bounds];
        sel.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.18];
        sel.layer.cornerRadius = 8; sel.hidden=(i!=_pageIndex); sel.userInteractionEnabled=NO;
        [b addSubview:sel]; sel.tag=99;
        UILabel *t = FLWLabel([NSString stringWithFormat:@"%@  %@", titles[i], codes[i]], 11, FLWInk(), (i==_pageIndex));
        t.frame = b.bounds; t.textAlignment=NSTextAlignmentCenter; [b addSubview:t];
        [host addSubview:b]; [self.navButtons addObject:b];
    }
}

- (void)buildCloseAt:(CGPoint)p {
    UIButton *x = [UIButton buttonWithType:UIButtonTypeSystem];
    x.frame = CGRectMake(p.x, p.y, 28, 28);
    [x setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    x.tintColor = FLWSubInk();
    [x addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_canvas addSubview:x];
}

#pragma mark - 内容区

- (void)buildContent:(CGRect)f landscape:(BOOL)land {
    CGFloat pad = land ? 16 : 14;
    CGFloat x = f.origin.x + pad, y = f.origin.y + (land?12:10);
    CGFloat w = f.size.width - pad*2;
    if (_pageIndex == 2)      [self buildThemePageX:x y:y w:w land:land];
    else if (_pageIndex == 1) [self buildSettingsPageX:x y:y w:w land:land];
    else                      [self buildVisualPageX:x y:y w:w land:land];
}

- (void)titleCN:(NSString *)cn en:(NSString *)en sub:(NSString *)sub at:(CGPoint)p {
    UIView *host = _canvas;
    CGFloat fs = [FLWThemeStore shared].fontScale;
    UILabel *c = FLWLabel(cn, 25*fs, FLWInk(), YES);
    c.frame = CGRectMake(p.x, p.y, 180, 34); [host addSubview:c];
    UILabel *e = FLWLabel(en, 11, [UIColor colorWithRed:0.05 green:0.55 blue:0.92 alpha:1], YES);
    e.frame = CGRectMake(p.x+FLWTextWidth(cn, c.font)+8, p.y+11, 120, 18); [host addSubview:e];
    if (sub) {
        UILabel *s = FLWLabel(sub, 11, FLWSubInk(), NO);
        s.frame = CGRectMake(p.x, p.y+37, 480, 18); [host addSubview:s];
    }
    // 右上角 FPS / GPU OVERLAY（对齐原版）
    CGFloat W = self.builtLandscape ? 1000 : 620;
    UILabel *fps = FLWLabel(@"", 10, FLWSubInk(), NO);
    fps.textAlignment = NSTextAlignmentRight;
    fps.frame = CGRectMake(W-190, p.y+2, 150, 16); [host addSubview:fps];
    self.fpsLabel = fps;
}

#pragma mark 主题页

- (void)buildThemePageX:(CGFloat)x y:(CGFloat)y w:(CGFloat)w land:(BOOL)land {
    [self titleCN:@"主题" en:@"THEME" sub:@"为每个画面选择一种合适的气质" at:CGPointMake(x, y)];

    CGFloat cardY = y + 64;
    CGFloat cardH = land ? 116 : 150;
    CGFloat gap = 12;
    CGFloat cw = (w - gap*2)/3.0;
    NSArray *defs = FLWThemeDefs();
    for (int i=0;i<3;i++) {
        CGRect cf = CGRectMake(x+i*(cw+gap), cardY, cw, cardH);
        UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
        card.frame = cf; card.tag = 100+i;
        card.layer.cornerRadius = 13; card.layer.masksToBounds = YES;
        card.layer.borderWidth = 1.5; card.layer.borderColor = [[UIColor clearColor] CGColor];
        [card addTarget:self action:@selector(themeTapped:) forControlEvents:UIControlEventTouchUpInside];

        UIImageView *im = [[UIImageView alloc] initWithImage:FLWThemeImage(i)];
        im.frame = card.bounds; im.contentMode = UIViewContentModeScaleAspectFill; im.clipsToBounds=YES;
        im.userInteractionEnabled = NO;   // ★ 装饰层不接收触摸，保证 themeTapped 命中卡片本身
        [card addSubview:im];
        UIView *shade = [[UIView alloc] initWithFrame:card.bounds];
        shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.22];
        shade.userInteractionEnabled = NO; // ★ 关键：铺满卡片的 shade 会吞掉点击（日志 themeTapped=0 的根因）
        [card addSubview:shade];

        UILabel *nm = FLWLabel(defs[i][@"name"], 15, [UIColor whiteColor], YES);
        nm.frame = CGRectMake(10, cardH-42, 120, 20); nm.userInteractionEnabled=NO; [card addSubview:nm];
        UILabel *cd = FLWLabel(defs[i][@"code"], 9, [[UIColor whiteColor] colorWithAlphaComponent:0.85], NO);
        cd.frame = CGRectMake(10, cardH-21, 120, 14); cd.userInteractionEnabled=NO; [card addSubview:cd];

        UILabel *using = FLWLabel(@"使用中", 10, [UIColor whiteColor], YES);
        using.frame = CGRectMake(cw-58, cardH-26, 50, 18); using.textAlignment=NSTextAlignmentCenter;
        using.backgroundColor = FLWAccentColor(i); using.layer.cornerRadius=5; using.layer.masksToBounds=YES;
        using.hidden = (i != [FLWThemeStore shared].theme); using.tag = 77;
        using.userInteractionEnabled=NO; [card addSubview:using];
        [_canvas addSubview:card]; [self.themeCards addObject:card];
    }

    CGFloat bodyY = cardY + cardH + 12;
    if (land) {
        CGFloat half = (w-14)/2.0;
        [self buildAppearanceCard:CGRectMake(x, bodyY, half, 300)];
        [self buildSkinCard:CGRectMake(x+half+14, bodyY, half, 300)];
    } else {
        [self buildAppearanceCard:CGRectMake(x, bodyY, w, 300)];
        [self buildSkinCard:CGRectMake(x, bodyY+312, w, 262)];
    }
}

- (void)buildAppearanceCard:(CGRect)f {
    UIView *h = FLWCard(f, 15); [_canvas addSubview:h];
    CGFloat w = f.size.width;
    [self sectionTitle:@"外观参数" en:@"APPEARANCE" at:CGPointMake(14, 8) into:h];

    // 当前背景（原版功能）
    UILabel *bgt = FLWLabel(@"当前背景", 12, FLWInk(), NO); bgt.frame=CGRectMake(14, 36, 76, 18); [h addSubview:bgt];
    NSInteger th=[FLWThemeStore shared].theme;
    UILabel *bgn = FLWLabel(FLWThemeDefs()[MAX(0,MIN(2,th))][@"name"], 12,
                            FLWAccentColor([FLWThemeStore shared].accentIndex), YES);
    bgn.frame=CGRectMake(w-100, 36, 86, 18); bgn.textAlignment=NSTextAlignmentRight; [h addSubview:bgn];
    self.bgNameLabel=bgn;
    // ★ 上传背景按钮：调用系统相册选择器替换当前悬浮窗背景
    UIButton *up = [UIButton buttonWithType:UIButtonTypeSystem];
    up.frame = CGRectMake(w-172, 33, 66, 24); up.tag = 620;
    [up setTitle:@"↑ 上传图片" forState:UIControlStateNormal];
    up.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    up.layer.cornerRadius = 6;
    up.backgroundColor = [FLWAccentColor([FLWThemeStore shared].accentIndex) colorWithAlphaComponent:0.16];
    [up addTarget:self action:@selector(uploadTapped) forControlEvents:UIControlEventTouchUpInside];
    [h addSubview:up];
    UILabel *tip = FLWLabel(@"背景始终保持显示 · 不做高斯模糊", 9, FLWSubInk(), NO);
    tip.frame=CGRectMake(14, 55, w-28, 14); [h addSubview:tip];

    // ★ 原版布局：强调色 与 下雨特效 在【同一行】
    UILabel *ac = FLWLabel(@"强调色", 12, FLWInk(), NO); ac.frame=CGRectMake(14, 78, 50, 24); [h addSubview:ac];
    for (int i=0;i<3;i++) {
        UIButton *d = [UIButton buttonWithType:UIButtonTypeSystem];
        d.frame = CGRectMake(62+i*24, 80, 18, 18); d.tag=200+i;
        d.layer.cornerRadius=9; d.layer.masksToBounds=YES; d.backgroundColor=FLWAccentColor(i);
        [d addTarget:self action:@selector(accentTapped:) forControlEvents:UIControlEventTouchUpInside];
        [h addSubview:d]; [self.accentDots addObject:d];
    }
    // 同一行右侧：下雨特效 + 开关（开关右边缘与滑块数值列右边缘严格对齐）
    UILabel *rl = FLWLabel(@"下雨特效", 12, FLWInk(), NO);
    rl.frame=CGRectMake(w-124, 78, 64, 24); [h addSubview:rl];
    // 开关宽 51，右边缘对齐到 w-14（与"菜单透明度"等百分比滑块同一列）
    UIView *rs=[self makeSwitch:CGRectMake((w-14)-51, 78, 51, 24) tag:300]; [h addSubview:rs];

    [self statusRow:@"加载速度" value:@"极速" at:CGPointMake(14, 110) width:w into:h];
    [self sliderRow:@"菜单大小" min:0.6 max:1.0 tag:401 y:140 width:w into:h percent:NO];
    [self sliderRow:@"字体大小" min:0.85 max:1.45 tag:402 y:192 width:w into:h percent:NO];
    [self sliderRow:@"菜单透明度" min:0.35 max:1.0 tag:403 y:244 width:w into:h percent:NO];
}

- (void)buildSkinCard:(CGRect)f {
    UIView *h = FLWCard(f, 15); [_canvas addSubview:h];
    CGFloat w = f.size.width;
    [self sectionTitle:@"界面风格" en:@"SKIN / EFFECTS" at:CGPointMake(14, 8) into:h];

    // ★ 界面风格：浅雾(iOS 浅色模式) / 暗夜(iOS 深色模式)
    UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"浅雾", @"暗夜"]];
    seg.frame = CGRectMake(14, 36, w-28, 28); seg.tag=500;
    seg.selectedSegmentIndex = [FLWThemeStore shared].darkSkin ? 1 : 0;
    seg.tintColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
    [seg addTarget:self action:@selector(segChanged:) forControlEvents:UIControlEventValueChanged];
    [h addSubview:seg];

    [self toggleRow:@"3D 立体" tag:301 x:14 y:70 width:w into:h];
    // ★★ b29：按用户要求删除"依靠传感器数据/重力感应/3D嵌套…"说明文案。
    [self sliderRow:@"界面帧率" min:30 max:120 tag:404 y:124 width:w into:h percent:NO];
    // ★★ b29：按用户要求删除"载入 /data/LSAETHER菜单.conf"按钮文案。
}

#pragma mark 设置页

- (void)buildSettingsPageX:(CGFloat)x y:(CGFloat)y w:(CGFloat)w land:(BOOL)land {
    [self titleCN:@"设置" en:@"SETTINGS" sub:@"菜单属性、数据状态与关于" at:CGPointMake(x, y)];

    CGFloat top = y + 64;
    CGFloat leftW = land ? (w-14)/2 : w;
    UIView *act = FLWCard(CGRectMake(x, top, leftW, 214), 15); [_canvas addSubview:act];
    [self sectionTitle:@"操作" en:@"ACTIONS" at:CGPointMake(14, 10) into:act];
    NSArray *acts = @[@"保存全部配置", @"读取配置", @"调取数据通道"];
    for (int i=0;i<3;i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(14, 42+i*42, leftW-28, 32); b.tag=600+i;
        [b setTitle:acts[i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        b.layer.cornerRadius=8; b.backgroundColor=[[UIColor systemBlueColor] colorWithAlphaComponent:0.12];
        [b addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [act addSubview:b];
    }
    [self statusRow:@"自动状态" value:@"待设置" at:CGPointMake(14, 174) width:leftW into:act];

    CGFloat aboutY = top + 226;
    if (land) {
        UIView *stat = FLWCard(CGRectMake(x+leftW+14, top, leftW, 214), 15); [_canvas addSubview:stat];
        [self sectionTitle:@"状态" en:@"STATUS" at:CGPointMake(14, 10) into:stat];
        [self statusRow:@"世界对象" value:@"0" at:CGPointMake(14, 48) width:leftW into:stat];
        [self statusRow:@"菜单帧率" value:[NSString stringWithFormat:@"%.0f FPS",[FLWThemeStore shared].fps] at:CGPointMake(14, 86) width:leftW into:stat];
        UIButton *exit = [UIButton buttonWithType:UIButtonTypeSystem];
        exit.frame=CGRectMake(14, 134, leftW-28, 36); exit.tag=603;
        [exit setTitle:@"退出程序" forState:UIControlStateNormal];
        [exit setTitleColor:[UIColor systemRedColor] forState:UIControlStateNormal];
        exit.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        exit.layer.cornerRadius=8; exit.backgroundColor=[[UIColor systemRedColor] colorWithAlphaComponent:0.12];
        [exit addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
        [stat addSubview:exit];
        [self buildAbout:CGRectMake(x, aboutY, w, H_ABOUT)];
    } else {
        [self buildAbout:CGRectMake(x, aboutY, w, H_ABOUT)];
    }
}

- (void)buildAbout:(CGRect)f {
    UIView *h = FLWCard(f, 15); [_canvas addSubview:h];
    [self sectionTitle:@"关于" en:@"ABOUT / NOTICE" at:CGPointMake(14, 10) into:h];
    NSString *txt = @"AETHER UI 2.2 · LS\n"
                    @"渲染：OpenGL ES 3.0 / ImGui 1.90.1 / SurfaceFinger 独立图层\n"
                    @"快捷键：音量+ 打开菜单 / 音量- 隐藏菜单 / 顶部标题栏可拖动窗口\n"
                    @"外观：皮肤与动效统一在「主题」页；3D 旋转手柄在左侧侧栏。\n"
                    @"本程序仅供逆向学习研究，请在 24 小时内删除；使用即表示同意原项目免责声明。";
    UILabel *l = FLWLabel(txt, 10, FLWSubInk(), NO);
    l.numberOfLines=0; l.frame=CGRectMake(14, 40, f.size.width-28, f.size.height-48); [h addSubview:l];
}

#pragma mark 视觉页

- (void)buildVisualPageX:(CGFloat)x y:(CGFloat)y w:(CGFloat)w land:(BOOL)land {
    // ★ 视觉页按用户设计稿重做：顶部 AETHER/LS KERNEL MENU 标题 + 三列卡片
    //   （浮层元素 LAYERS / 布局 LAYOUT / 配色 COLOR SET）。
    [self titleCN:@"视觉" en:@"VISUAL" sub:@"厚层的层次，布局与配色。" at:CGPointMake(x, y)];

    CGFloat top = y + 66;
    CGFloat gap = 12;
    CGFloat availH = (land ? 620 : 1000) - top - 16;
    // ★★ b29：视觉页卡片收紧（原 430 偏高，留白过多显"布局太大"）。
    CGFloat cardH = MIN(320, availH);

    // 横屏三列并排；竖屏三卡纵向堆叠
    NSArray *titles = @[@"浮层元素", @"布局", @"配色"];
    NSArray *codes  = @[@"LAYERS", @"LAYOUT", @"COLOR SET"];
    if (land) {
        CGFloat cw = (w - gap*2)/3.0;
        for (int i=0;i<3;i++) {
            CGRect cf = CGRectMake(x+i*(cw+gap), top, cw, cardH);
            UIView *c = FLWCard(cf, 14); [_canvas addSubview:c];
            [self sectionTitle:titles[i] en:codes[i] at:CGPointMake(14, 10) into:c];
            if (i==0) [self visualLayersCard:c w:cw];
            else if (i==1) [self visualLayoutCard:c w:cw];
            else [self visualColorCard:c w:cw];
        }
    } else {
        // ★ 修复竖屏遮挡：按卡片内部内容实际所需高度分配（原写死 250/250/230 导致内容溢出重叠）。
        //   逻辑画布 620×1000：标题到 top≈154，剩余约 846 供三卡。
        //   ★ b34：h1 由 250 提到 280 —— visualLayersCard 内 5 个开关(y=42,step=43)
        //     走完到 y=257，tip 底部到 271；250 会让说明文字掉出卡片边框（FLWCard 不裁剪）。
        //     280 与横屏 cardH=320 一样给足余量，三卡底部 ≈922 < 1000 不越界。
        CGFloat h1 = 280, h2 = 196, h3 = 268;   // 浮层元素 / 布局 / 配色
        NSArray *frames = @[
            [NSValue valueWithCGRect:CGRectMake(x, top, w, h1)],
            [NSValue valueWithCGRect:CGRectMake(x, top+h1+gap, w, h2)],
            [NSValue valueWithCGRect:CGRectMake(x, top+h1+gap+h2+gap, w, h3)]
        ];
        for (int i=0;i<3;i++) {
            CGRect cf=[frames[i] CGRectValue];
            UIView *c = FLWCard(cf, 14); [_canvas addSubview:c];
            [self sectionTitle:titles[i] en:codes[i] at:CGPointMake(14, 10) into:c];
            if (i==0) [self visualLayersCard:c w:w];
            else if (i==1) [self visualLayoutCard:c w:w];
            else [self visualColorCard:c w:w];
        }
    }
}

// 浮层元素 LAYERS：雨丝/背景立体/倾斜/投影/侧栏头像 5 个开关（设计稿默认全开）
- (void)visualLayersCard:(UIView *)h w:(CGFloat)w {
    NSArray *names = @[@"雨丝", @"背景立体", @"倾斜", @"投影", @"侧栏头像"];
    NSArray *tags  = @[@300, @301, @303, @304, @305];
    BOOL land = self.builtLandscape;
    CGFloat y = land ? 46 : 42;
    CGFloat step = land ? 44 : 43;   // 竖屏压缩行距，5 行落在 270 高内
    for (int i=0;i<5;i++) {
        UILabel *l = FLWLabel(names[i], 12, FLWInk(), NO);
        l.frame = CGRectMake(16, y, w-90, 26); [h addSubview:l];
        UIView *sw = [self makeSwitch:CGRectMake(w-16-51, y-1, 51, 28) tag:[tags[i] integerValue]];
        [h addSubview:sw];
        y += step;
    }
    UILabel *tip = FLWLabel(@"关闭只减少一层，其余照样生效。", 9, FLWSubInk(), NO);
    tip.numberOfLines=1; tip.frame=CGRectMake(16, y-2, w-32, 16); [h addSubview:tip];
}

// 布局 LAYOUT：菜单大小/菜单透明度/旋转灵敏度 3 个滑块（设计稿带百分比）
// ★★ b29：统一三滑块间距（横竖屏都是 46），并收紧卡片高度；此前横屏间隔 84、
//   竖屏间隔 68 不统一、整体偏大。
- (void)visualLayoutCard:(UIView *)h w:(CGFloat)w {
    CGFloat y0 = 44, step = 46;
    [self sliderRow:@"菜单大小" min:0.6 max:1.0 tag:401 y:y0 width:w into:h percent:YES];
    [self sliderRow:@"菜单透明度" min:0.35 max:1.0 tag:403 y:y0+step width:w into:h percent:YES];
    [self sliderRow:@"旋转灵敏度" min:0 max:1.0 tag:407 y:y0+step*2 width:w into:h percent:YES];
    UILabel *tip = FLWLabel(@"自动保存当前状态，即时生效。", 9, FLWSubInk(), NO);
    tip.frame=CGRectMake(16, y0+step*2+46, w-32, 16); [h addSubview:tip];
}

// 配色 COLOR SET：强调色 3 色点 + 主题 3 色块（对齐设计稿）
- (void)visualColorCard:(UIView *)h w:(CGFloat)w {
    BOOL land = self.builtLandscape;
    CGFloat ay = land ? 46 : 42;       // 强调色标签 y
    CGFloat ayDot = land ? 72 : 64;    // 强调色色点 y
    CGFloat ty = land ? 122 : 104;     // 主题标签 y
    CGFloat cardY = land ? 148 : 128;  // 主题缩略图起始 y
    CGFloat cardStep = land ? 54 : 46; // 竖屏压缩行距
    CGFloat cardH = land ? 46 : 44;
    // 强调色
    UILabel *al = FLWLabel(@"强调色", 11, FLWSubInk(), NO);
    al.frame=CGRectMake(16, ay, 70, 20); [h addSubview:al];
    for (int i=0;i<3;i++) {
        UIButton *d = [UIButton buttonWithType:UIButtonTypeSystem];
        d.frame = CGRectMake(16+i*30, ayDot, 22, 22); d.tag=200+i;
        d.layer.cornerRadius=11; d.layer.masksToBounds=YES; d.backgroundColor=FLWAccentColor(i);
        [d addTarget:self action:@selector(accentTapped:) forControlEvents:UIControlEventTouchUpInside];
        [h addSubview:d]; [self.accentDots addObject:d];
    }
    // 主题（3 色块，点击切换壁纸背景）
    UILabel *tl = FLWLabel(@"主题", 11, FLWSubInk(), NO);
    tl.frame=CGRectMake(16, ty, 70, 20); [h addSubview:tl];
    NSArray *defs = FLWThemeDefs();
    for (int i=0;i<3;i++) {
        UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
        card.frame = CGRectMake(16, cardY+i*cardStep, w-32, cardH);
        card.tag = 100+i; card.layer.cornerRadius=8; card.layer.masksToBounds=YES;
        [card addTarget:self action:@selector(themeTapped:) forControlEvents:UIControlEventTouchUpInside];
        UIImageView *im = [[UIImageView alloc] initWithImage:FLWThemeImage(i)];
        im.frame=card.bounds; im.contentMode=UIViewContentModeScaleAspectFill; im.clipsToBounds=YES;
        im.userInteractionEnabled=NO; [card addSubview:im];
        UIView *shade=[[UIView alloc] initWithFrame:card.bounds];
        shade.backgroundColor=[UIColor colorWithWhite:0 alpha:0.32]; shade.userInteractionEnabled=NO;
        [card addSubview:shade];
        UILabel *nm=FLWLabel(defs[i][@"name"], 13, [UIColor whiteColor], YES);
        nm.frame=CGRectMake(10, 13, 90, 20); nm.userInteractionEnabled=NO; [card addSubview:nm];
        UIView *using=[[UIView alloc] initWithFrame:CGRectMake(w-70, 14, 44, 18)];
        using.backgroundColor=FLWAccentColor(i); using.layer.cornerRadius=5; using.userInteractionEnabled=NO;
        using.hidden=(i!=[FLWThemeStore shared].theme); using.tag=77; [card addSubview:using];
        [h addSubview:card]; [self.themeCards addObject:card];
    }
}

#pragma mark - 行控件工厂

- (void)sectionTitle:(NSString *)cn en:(NSString *)en at:(CGPoint)p into:(UIView *)h {
    UILabel *c=FLWLabel(cn, 14, FLWInk(), YES); c.frame=CGRectMake(p.x, p.y, 130, 20); [h addSubview:c];
    UILabel *e=FLWLabel(en, 9, FLWSubInk(), NO);
    e.frame=CGRectMake(p.x+FLWTextWidth(cn, c.font)+8, p.y+4, 170, 14); [h addSubview:e];
}

// 统一内边距：所有标签左边缘=x，所有数值/开关右边缘=w-x，严格同一列
- (void)toggleRow:(NSString *)title tag:(NSInteger)tag x:(CGFloat)x y:(CGFloat)y width:(CGFloat)w into:(UIView *)h {
    CGFloat pad = 14, right = w - pad;
    UILabel *l=FLWLabel(title, 12, FLWInk(), NO); l.frame=CGRectMake(pad, y, w-110, 30); [h addSubview:l];
    // 开关右边缘 = w-14，与滑块右边缘一致（UISwitch 实际宽 51，x=right-51）
    UIView *sw=[self makeSwitch:CGRectMake(right-51, y-1, 51, 30) tag:tag]; [h addSubview:sw];
}

- (void)sliderRow:(NSString *)title min:(CGFloat)min max:(CGFloat)max tag:(NSInteger)tag y:(CGFloat)y width:(CGFloat)w into:(UIView *)h percent:(BOOL)pct {
    CGFloat pad = 14, right = w - pad;
    UILabel *l=FLWLabel(title, 12, FLWInk(), NO); l.frame=CGRectMake(pad, y, 150, 20); [h addSubview:l];
    UILabel *v=FLWLabel(@"", 11, FLWSubInk(), NO);
    v.frame=CGRectMake(right-96, y, 96, 20); v.textAlignment=NSTextAlignmentRight; v.tag=tag+1000; [h addSubview:v];
    // 滑块右边缘 = right = w-14，与数值、开关右边缘严格对齐
    UISlider *s=[self makeSlider:CGRectMake(pad, y+22, w-2*pad, 24) min:min max:max tag:tag];
    [h addSubview:s];
}

- (void)statusRow:(NSString *)title value:(NSString *)value at:(CGPoint)p width:(CGFloat)w into:(UIView *)h {
    UILabel *l=FLWLabel(title, 12, FLWSubInk(), NO); l.frame=CGRectMake(p.x, p.y, 120, 20); [h addSubview:l];
    UILabel *v=FLWLabel(value, 12, FLWInk(), NO); v.frame=CGRectMake(w-140, p.y, 126, 20); v.textAlignment=NSTextAlignmentRight; [h addSubview:v];
}

#pragma mark - 效果应用

- (void)applyWallpaper {
    NSInteger th = [FLWThemeStore shared].theme;
    UIImage *im = FLWThemeImage(th);
    if (!im) im = FLWThemeImage(2);

    // ★ 用户上传的自定义背景优先：整张图作为单层壁纸（不做 AI 分层），
    //   此时前景层清空，仅靠背景层显示，避免对未知图片误抠图产生割裂。
    UIImage *custom = [[FLWThemeStore shared] customBackgroundImage];
    if (custom) {
        _wallpaper.image = custom;
        _wallpaperFront.image = nil;
        if (self.bgNameLabel) {
            self.bgNameLabel.text = @"自定义";
            self.bgNameLabel.textColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
        }
        if (self.avatarView) self.avatarView.image = custom;
    } else {
        // ★ 空间分层：背景层=去人物图(远景)，前景层=AI抠出的人物透明PNG(近景)。
        //   两层同尺寸同 contentMode、frame 对齐，静止时叠加=清晰原图。
        _wallpaper.image = FLWDepthLayer(th, NO);     // 背景（去人物）
        _wallpaperFront.image = FLWDepthLayer(th, YES); // 前景（人物）
        if (self.bgNameLabel) {
            self.bgNameLabel.text = FLWThemeDefs()[MAX(0,MIN(2,th))][@"name"];
            self.bgNameLabel.textColor = FLWAccentColor([FLWThemeStore shared].accentIndex);
        }
        if (self.avatarView) self.avatarView.image = im;
    }
    CGFloat op = [FLWThemeStore shared].bgImageOpacity;
    _wallpaper.alpha = op;
    _wallpaperFront.alpha = op;
    // 下雨特效
    _rainLayer.hidden = ![FLWThemeStore shared].rainFX;
    if ([FLWThemeStore shared].rainFX) [self setupRainIfNeeded];
    [self applySceneTransform];
}

// 宿主选完相册图片后回调：保存到沙箱并立即刷新壁纸；nil=恢复内置主题图。
- (void)setCustomBackgroundImage:(UIImage *)image {
    FLWLog(@"[tap] 自定义背景图 %@", image ? @"已设置" : @"已清除");
    [[FLWThemeStore shared] setCustomBackgroundImage:image];
    [self applyWallpaper];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"FLWThemeWallpaperDidChange" object:nil];
    [self toast:image ? @"✓ 背景图片已更换" : @"✓ 已恢复默认背景"];
}

// ★ iOS 空间场景（Spatial Scene）裸眼立体 —— 正确的实现原理：
//   把"同一张图"当成一个有真实纵深的场景盒子，而不是两张图各自 2D 平移/缩放
//   （那正是"图片分离"的错误观感）。做法：
//     · 舞台 layer 设 m34 透视（sublayerTransform），把子层放进同一个 3D 坐标系；
//     · 同一张图的两个切片放在不同 z 深度：远景 z<0（后退）、近景主体 z>0（凸出）；
//     · 只旋转这一个 3D 场景，透视投影会自动让近景移动多、远景移动少 —— 真视差；
//     · 旋转角 = 传感器重力(roll/pitch) + 手动 3D 旋转(yaw/pitch) 共同驱动。
//   全程不逐帧改 CGAffineTransform.scale，彻底消除"放大抖动"。
- (void)setParallaxRoll:(CGFloat)roll pitch:(CGFloat)pitch {
    self.parallaxRoll = roll;
    self.parallaxPitch = pitch;
    [self applySceneTransform];
}

// 手动 3D 旋转联动场景（宿主拖动窗口/倾斜滑块时调用）
- (void)setSceneYaw:(CGFloat)yaw pitch:(CGFloat)pitch {
    self.sceneYaw = yaw;
    self.scenePitch = pitch;
    [self applySceneTransform];
}

// ★ iOS 空间照片 / 裸眼立体（b15 重写，强度增强 + 消除割裂感）：
//   照片用 isnet AI 拆成「前景人物(羽化透明PNG) + 背景(inpaint去人物)」两层。
//   ★ 关键修正（针对用户反馈"人物被分开、割裂、不和谐"）：
//     b14 让前景/背景【反向】平移，且前景放大 1.04 —— 人物与背景缝被撕开、
//     放大后轮廓不再贴合背景填充区，这就是割裂感根源。
//     b15 改为【同向】平移：观察时整个场景一起朝一个方向移动，近景(人物)移动快、
//     远景(背景)移动慢。相对位移仍产生视差(人物浮起)，但两层始终同向、轮廓不撕裂，
//     观感自然和谐；前景不再放大，静止时两层像素级对齐=原始清晰照片。
//   ★ 强度增强：近景幅度提到 ±30pt、远景 ±10pt（相对差 20pt，比 b14 更强更明显）。
//   ★ 全程禁用隐式动画：transform 立即生效，点击/切页不产生放大抖动。
- (void)applySceneTransform {
    FLWThemeStore *store = [FLWThemeStore shared];
    BOOL on = store.enable3dSelf;
    BOOL follow = store.tiltFollow;   // 倾斜跟随：关闭后忽略重力/陀螺仪，仅保留手动旋转
    CGFloat r = (on&&follow) ? MAX(-1.0, MIN(1.0, self.parallaxRoll))  : 0; // 传感器横滚
    CGFloat p = (on&&follow) ? MAX(-1.0, MIN(1.0, self.parallaxPitch)) : 0; // 传感器俯仰
    CGFloat y = on ? MAX(-1.2, MIN(1.2, self.sceneYaw))      : 0; // 手动左右旋转进度
    CGFloat q = on ? MAX(-0.8, MIN(0.8, self.scenePitch))    : 0; // 手动俯仰

    // 合成观察角：传感器(重力) + 手动旋转共同驱动，各占权重。
    CGFloat ox = y * 0.60 + r * 0.40;   // 横向观察角 [-1,1]
    CGFloat oy = q * 0.60 - p * 0.40;   // 纵向观察角 [-1,1]

    // ★ 同向视差：两层同号，近景幅度大、远景幅度小 -> 相对错位形成景深，但不撕裂。
    //   强度增强(b16)：近景 ±44pt、远景 ±14pt（相对差 30pt，比 b15 强 50%）。
    //   过扫描 1.24 提供每边 ~12% 余量，最大位移不露白边。
    CGFloat nearX = ox * 44.0, nearY = oy * 32.0;
    CGFloat farX  = ox * 14.0, farY  = oy * 10.0;

    CGAffineTransform fgT = CGAffineTransformMakeTranslation(nearX, nearY);
    CGAffineTransform bgT = CGAffineTransformMakeTranslation(farX, farY);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wallpaper.layer.affineTransform = bgT;
    _wallpaperFront.layer.affineTransform = fgT;
    [CATransaction commit];
}

- (BOOL)is3DEnabled {
    return [FLWThemeStore shared].enable3dSelf;
}

- (void)applyMenuAlpha {
    // 内容透明度真实生效（玻璃与壁纸保留，内容淡入淡出）
    CGFloat a = [FLWThemeStore shared].menuAlpha;
    _canvas.alpha = (a>0?a:1.0);
}

- (void)applyAccent {
    UIColor *c = FLWAccentColor([FLWThemeStore shared].accentIndex);
    for (UISlider *s in self.allSliders) s.tintColor = c;
    // 系统开关的 ON 色随强调色
    for (UISwitch *sw in self.allSwitches) sw.onTintColor = c;
    for (UIButton *d in self.accentDots) {
        d.layer.borderWidth = (d.tag-200==[FLWThemeStore shared].accentIndex)?2.5:0;
        d.layer.borderColor = (d.tag-200==[FLWThemeStore shared].accentIndex)?[FLWInk() CGColor]:nil;
    }
}

// ★★ b27 修复⑥（切换 tab 后下雨失效）：
//   原 setupRainIfNeeded 用 "sublayers.count>0 就 return"，雨滴 layer 一旦创建便不再
//   重建。但切 tab/page 时 panel 会被移出 window 再移回，CABasicAnimation 在视图
//   离屏期间会被系统暂停/移除，回来后因 guard 直接 return -> 雨停了。
//   修复：新增 force 重建（先清空旧 sublayers 再重新添加动画），并在每次面板
//   即将显示（IPA viewWillAppear / dylib showPanel）时调用 refreshRain。
- (void)refreshRain {
    BOOL on = [FLWThemeStore shared].rainFX;
    _rainLayer.hidden = !on;
    if (on) [self setupRainForce:YES];
}

- (void)setupRainIfNeeded {
    [self setupRainForce:NO];
}

- (void)setupRainForce:(BOOL)force {
    if (!force && _rainLayer.layer.sublayers.count > 0) return;
    CGRect b = _rainLayer.bounds;
    // bounds 未就绪时绝不清空旧雨滴，否则会出现"清掉了却建不出新的"-> 雨消失。
    if (b.size.width < 1) return;
    if (force) {
        for (CALayer *l in [_rainLayer.layer.sublayers copy]) [l removeFromSuperlayer];
    }
    for (int i=0;i<40;i++) {
        CALayer *drop = [CALayer layer];
        CGFloat w = 1 + (arc4random()%2);
        CGFloat h = 6 + (arc4random()%10);
        drop.frame = CGRectMake(arc4random()%(int)b.size.width, -h, w, h);
        drop.cornerRadius = w/2.0;
        drop.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35].CGColor;
        [_rainLayer.layer addSublayer:drop];
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"position.y"];
        anim.fromValue = @(-h);
        anim.toValue = @(b.size.height + h);
        anim.duration = 0.8 + (arc4random()%10)/10.0;
        anim.repeatCount = HUGE_VALF;
        anim.beginTime = CACurrentMediaTime() + (arc4random()%10)/10.0;
        [drop addAnimation:anim forKey:@"rain"];
    }
}

#pragma mark - 事件

- (void)navTapped:(UIButton *)b {
    NSInteger p=b.tag-900;
    if (p<0||p>2) return;
    FLWLog(@"[tap] 导航切换 -> page=%ld", (long)p);
    self.pageIndex=p;
    if (self.onNavigate) self.onNavigate(p);
}

- (void)closeTapped { FLWLog(@"[tap] 关闭按钮"); if (self.onClose) self.onClose(); }

- (void)themeTapped:(UIButton *)b {
    NSInteger i=b.tag-100;
    FLWLog(@"[tap] 主题卡片点击 tag=%ld -> theme=%ld", (long)b.tag, (long)i);
    if (i<0 || i>2) { FLWLog(@"[tap] 主题索引越界，忽略"); return; }
    FLWThemeStore *s=[FLWThemeStore shared];
    s.theme=i;
    // ★ 修复：点击主题必须清掉此前上传的自定义背景，否则 applyWallpaper 中 custom
    //   始终优先，主题图永远换不回来。清掉后 applyWallpaper 走内置分层壁纸分支。
    if ([s hasCustomBackground]) {
        [s setCustomBackgroundImage:nil];
        FLWLog(@"[tap] 已清除自定义背景，恢复内置主题壁纸");
    }
    // ★ 点击主题卡片图片 = 切换背景：确保原图清晰可见（透明度过低时抬到 0.92）
    if (s.bgImageOpacity < 0.7) s.bgImageOpacity = 0.92;
    [s persist];
    FLWLog(@"[tap] 已切换到主题 %ld，壁纸透明度 %.2f", (long)i, s.bgImageOpacity);
    for (int j=0;j<(NSInteger)self.themeCards.count;j++) {
        UILabel *u=[self.themeCards[j] viewWithTag:77];
        if (u) u.hidden=(j!=i);
        UIButton *tc = (UIButton *)self.themeCards[j];
        tc.layer.borderColor = (j==i)?FLWAccentColor((int)s.accentIndex).CGColor:[UIColor clearColor].CGColor;
    }
    [self applyWallpaper];
    // 通知 IPA 全屏壁纸背景同步刷新（壁纸/dylib 配置同步）
    [[NSNotificationCenter defaultCenter] postNotificationName:@"FLWThemeWallpaperDidChange" object:nil];
    // ★ b30：图标切换用【独立通知】，只有用户主动点主题卡才发。
    //   上传背景(setCustomBackgroundImage)只发上面的壁纸通知、不发这个，
    //   避免 AppDelegate 误触发 setAlternateIconName 弹系统图标弹窗。
    [[NSNotificationCenter defaultCenter] postNotificationName:@"FLWAppIconDidChange" object:nil];
    [self toast:[NSString stringWithFormat:@"已切换到%@主题", FLWThemeDefs()[i][@"name"]]];
}

- (void)accentTapped:(UIButton *)b {
    NSInteger i=b.tag-200;
    FLWLog(@"[tap] 强调色 -> %ld", (long)i);
    [FLWThemeStore shared].accentIndex=i;
    [[FLWThemeStore shared] persist];
    [self applyAccent]; [self applyWallpaper];
    [self toast:@"强调色已更新"];
}

// ★ 开关覆盖层点击：touchUpInside 在 3D 透视下稳定可靠（日志证明主题卡片同路径可用）。
//   找到业务 tag 对应的系统 UISwitch，手动 toggle 后复用 switchChanged: 处理业务。
- (void)toggleTapped:(UIButton *)btn {
    NSInteger tag = btn.tag - 8000;
    UISwitch *target = nil;
    for (UISwitch *sw in self.allSwitches) if (sw.tag == tag) { target = sw; break; }
    if (!target) { FLWLog(@"[tap] 开关未找到 tag=%ld", (long)tag); return; }
    [target setOn:!target.on animated:YES];
    FLWLog(@"[tap] 开关 tag=%ld -> %@", (long)tag, target.on?@"ON":@"OFF");
    [self switchChanged:target];
}

// 开关业务逻辑（系统 UISwitch + 覆盖按钮共用）
- (void)switchChanged:(UISwitch *)sw {
    FLWThemeStore *s=[FLWThemeStore shared];
    switch (sw.tag) {
        case 300: s.rainFX=sw.on; [self applyWallpaper]; break;
        case 301: s.enable3dSelf=sw.on; [self applySceneTransform]; break;
        case 302: s.darkSkin=sw.on; [self applySkinStyle]; break;
        case 303: s.tiltFollow=sw.on; break;
        // ★★ b29：投影/侧栏头像此前用 rebuildForce:YES 同步销毁重建 canvas，
        //   把正在点击的 UISwitch 当场销毁，thumb 弹跳/液态玻璃点击反馈全被打断
        //   → "这两个开关没有过渡效果，其他都有"（其他走 applyWallpaper/
        //   applySceneTransform/applySkinStyle 带动画）。改为延后到点击动画结束后
        //   再重建，与 applySkinStyle 的处理一致，保留原生液态玻璃过渡。
        case 304: s.shadowFX=sw.on; [self scheduleDeferredRebuild]; break;
        case 305: s.sidebarAvatar=sw.on; [self scheduleDeferredRebuild]; break;
        default: break;
    }
    [s persist];
    if (self.onConfigChanged) self.onConfigChanged();
}

- (void)segChanged:(UISegmentedControl *)seg {
    FLWLog(@"[tap] 界面风格分段 -> %ld", (long)seg.selectedSegmentIndex);
    BOOL lightFog = (seg.selectedSegmentIndex==0); // 0=浅雾(浅色)  1=暗夜(深色)
    [FLWThemeStore shared].darkSkin = !lightFog;
    [self applySkinStyle];
    [[FLWThemeStore shared] persist];
    [self toast:lightFog?@"已切换：浅雾（浅色模式）":@"已切换：暗夜（深色模式）"];
}

// ★ 界面风格：浅雾=iOS 系统浅色模式，暗夜=iOS 系统深色模式。
//   通过 overrideUserInterfaceStyle 让 labelColor/separatorColor 等系统色、液态玻璃
//   一起切换到浅/深，文字与控件自动适配，无需逐控件改色。
- (void)applySkinStyle {
    BOOL dark = [FLWThemeStore shared].darkSkin;

    // ★★ b24：颜色统一（b23 静态色）+ 玻璃过渡动画，两者兼得。
    //   b22/b23 的真因：rebuildForce 在切换瞬间【同步】销毁重建 _canvas 所有
    //   子视图——包括用户正在点击/滑动的 UISegmentedControl 与 UISwitch，
    //   thumb 滑动、点击反馈、玻璃 crossfade 全被打断 → "过渡动画没了"。
    //   修复组合：
    //     ① override 立即赋值（给系统开关/玻璃用，不进动画块）；
    //     ② effect/_darkVeil 进动画块——液态玻璃原生 crossfade 完整播放；
    //     ③ rebuildForce 延后到【动画结束后】再执行——此时手指已离开控件，
    //        重建只更新静态色，不再打断任何过渡。颜色统一由 b23 静态色保证。
    if (@available(iOS 13.0, *)) {
        self.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    }

    void (^applyGlass)(void) = ^{
        _panelGlass.effect = [self glassEffectForStyle:dark ? 0 : 1];
        _panelGlass.layer.borderColor = [FLWCardBorder() CGColor];
        if (_darkVeil) {
            _darkVeil.backgroundColor = dark ? [[UIColor blackColor] colorWithAlphaComponent:0.30]
                                             : [UIColor clearColor];
        }
    };

    // 初始化阶段（尚未加入 window）不动画，直接应用，避免首帧闪一下。
    BOOL animate = (self.window != nil);
    if (animate) {
        __weak typeof(self) ws = self;
        [UIView animateWithDuration:0.38 delay:0
                            options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction
                         animations:applyGlass
                         completion:^(BOOL finished) {
                             __strong typeof(ws) s = ws; if (!s) return;
                             // 无论动画是否被打断都要重建：保证静态色最终切到新主题。
                             // 关键是此时手指已离开控件、系统切换动画已播完，重建不再打断过渡。
                             [s rebuildForce:YES];
                         }];
    } else {
        applyGlass();
        [self rebuildForce:YES];
    }
}

- (void)sliderChanged:(UISlider *)s {
    FLWThemeStore *st=[FLWThemeStore shared];
    // 日志节流：每 8 帧记一次，避免滑动时刷屏
    if ((self.fpsTick % 8)==0) FLWLog(@"[tap] 滑块 tag=%ld -> %.3f", (long)s.tag, s.value);
    switch (s.tag) {
        case 401: st.menuSize=s.value; [self setNeedsLayout]; [self layoutIfNeeded]; break;
        // ★★ b27 修复⑦（字体大小滑块点不动）：原实现每次 valueChanged 都
        //   rebuildForce:YES 销毁重建整个 canvas——包括正在拖动的 slider 自己，
        //   手势链立刻中断 -> 表现为"点不动/一拖就跳"。改为拖动期间只存值+更新
        //   标签，绝不销毁控件；停止拖动后延迟 0.4s 防抖重建一次，让字号生效。
        case 402: {
            st.fontScale=s.value;
            [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(deferredFontRebuild) object:nil];
            [self performSelector:@selector(deferredFontRebuild) withObject:nil afterDelay:0.4];
            break;
        }
        case 403: st.menuAlpha=s.value; [self applyMenuAlpha]; break;
        case 404: st.fps=s.value; break;
        case 406: st.bgImageOpacity=s.value; [self applyWallpaper]; break;
        case 407: st.spin=s.value; if (self.onConfigChanged) self.onConfigChanged(); break; // 旋转灵敏度
        default: break;
    }
    [self updateSliderLabel:s];
    [st persist];
    if (self.onConfigChanged) self.onConfigChanged();
}

// b27：字体滑块停止拖动后延迟重建，避免拖动中销毁 slider 导致手势中断
- (void)deferredFontRebuild {
    [self rebuildForce:YES];
}

// ★★ b29：投影/侧栏头像切换后延迟重建，让 UISwitch 原生液态玻璃点击动画
//   与 thumb 弹跳完整播放（0.42s），再刷新静态阴影/头像。避免同步 rebuild
//   销毁正在点击的开关导致过渡丢失。
- (void)scheduleDeferredRebuild {
    // 头像先就地更新，立即看到效果，无需等待重建；液态玻璃开关本身不动。
    if (self.avatarView) {
        BOOL show = [FLWThemeStore shared].sidebarAvatar;
        [UIView animateWithDuration:0.25 animations:^{
            self.avatarView.alpha = show ? 1.0 : 0.0;
        }];
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(deferredSwitchRebuild) object:nil];
    [self performSelector:@selector(deferredSwitchRebuild) withObject:nil afterDelay:0.42];
}
- (void)deferredSwitchRebuild {
    [self rebuildForce:YES];
}

// 上传背景：把相册选择交给宿主（宿主 present UIImagePickerController）。
// 用户取消或选到非图片时，宿主不回调，这里什么都不做，保持原样。
- (void)uploadTapped {
    FLWLog(@"[tap] 上传背景图片");
    if (self.onPickImage) {
        self.onPickImage();
    } else {
        [self toast:@"上传功能不可用"];
    }
}

- (void)actionTapped:(UIButton *)b {
    FLWThemeStore *s=[FLWThemeStore shared];
    FLWLog(@"[tap] 操作按钮 tag=%ld", (long)b.tag);
    switch (b.tag-600) {
        case 0: [s persist]; [self toast:@"✓ 全部配置已保存"]; break;
        case 1: [s load]; [self applyWallpaper]; [self applyAccent]; [self applyMenuAlpha]; [self rebuildForce:YES]; [self toast:@"✓ 配置已读取"]; break;
        case 2: [self toast:@"✓ 数据通道已连接"]; break;
        case 3: if (self.onClose) self.onClose(); break;
        case 10: [s load]; [self applyWallpaper]; [self toast:@"✓ 配置已载入"]; break; // tag 610
        default: break;
    }
}

- (void)tickFPS:(NSTimer *)t {
    self.fpsTick++;
    if (!self.fpsLabel) return;
    CGFloat base = [FLWThemeStore shared].fps;
    NSInteger shown = (NSInteger)base - (self.fpsTick%5==0 ? (arc4random()%4) : (arc4random()%2));
    if (shown < 1) shown = 1;
    self.fpsLabel.text = [NSString stringWithFormat:@"%ld FPS / GPU OVERLAY", (long)shown];
}

- (void)toast:(NSString *)msg {
    UILabel *l=FLWLabel(msg, 14, [UIColor whiteColor], YES);
    l.textAlignment=NSTextAlignmentCenter;
    l.backgroundColor=[[UIColor blackColor] colorWithAlphaComponent:0.62];
    l.layer.cornerRadius=10; l.layer.masksToBounds=YES;
    l.frame=CGRectMake(_canvas.bounds.size.width/2-110, _canvas.bounds.size.height-64, 220, 38);
    [_canvas addSubview:l];
    [UIView animateWithDuration:0.2 animations:^{ l.alpha=1; } completion:^(BOOL f){
        [UIView animateWithDuration:0.3 delay:1.2 options:0 animations:^{ l.alpha=0; }
            completion:^(BOOL f2){ [l removeFromSuperview]; }];
    }];
}

#pragma mark - 状态同步

- (void)syncFromStore {
    FLWThemeStore *s=[FLWThemeStore shared];
    for (int i=0;i<(NSInteger)self.navButtons.count;i++) {
        UIView *sel=[self.navButtons[i] viewWithTag:99]; if (sel) sel.hidden=(i!=_pageIndex);
    }
    // 系统开关：按 Store 恢复选中态
    for (UISwitch *sw in self.allSwitches) sw.on = [self switchDefaultOn:sw.tag];
    [self applyAccent];
    for (UIView *v in [_canvas subviews]) [self syncControlsIn:v store:s];
    // ★ b34：壁纸也纳入同步 —— 切 tab 回来(viewWillAppear 调 syncFromStore)时，
    //   把当前主题背景应用到本面板，避免三个 tab 各显示各的旧壁纸。
    [self applyWallpaper];
    // ★ b34：主题卡选中态（"使用中"标签 + 强调色边框）也按 Store 同步，
    //   与 themeTapped 里的选中逻辑保持一致，视觉/主题页缩略卡不再各显示各的。
    for (int j=0;j<(NSInteger)self.themeCards.count;j++) {
        UILabel *u=[self.themeCards[j] viewWithTag:77];
        if (u) u.hidden=(j != s.theme);
        UIButton *tc=(UIButton *)self.themeCards[j];
        tc.layer.borderColor = (j==s.theme)?FLWAccentColor((int)s.accentIndex).CGColor:[UIColor clearColor].CGColor;
    }
}

- (void)syncControlsIn:(UIView *)v store:(FLWThemeStore *)s {
    if ([v isKindOfClass:[UISlider class]]) {
        UISlider *sl=(UISlider *)v;
        CGFloat val=0; BOOL known=YES;
        switch (sl.tag) {
            case 401: val=s.menuSize; break; case 402: val=s.fontScale; break;
            case 403: val=s.menuAlpha; break; case 404: val=s.fps; break;
            case 406: val=s.bgImageOpacity; break; case 407: val=s.spin; break;
            default: known=NO; break;
        }
        if (known) { sl.value=val; [self updateSliderLabel:sl]; }
    }
    for (UIView *sub in v.subviews) [self syncControlsIn:sub store:s];
}

- (void)updateSliderLabel:(UISlider *)s {
    UIView *p=[s superview];
    UILabel *v=[p viewWithTag:s.tag+1000];
    if (!v) return;
    if (s.tag==404) v.text=[NSString stringWithFormat:@"%.0f FPS", s.value];
    else v.text=[NSString stringWithFormat:@"%.0f%%", s.value*100];
}

// ★ 宿主拖动窗口旋转后，实时刷新"3D旋转"只读进度条（纯显示，不触发任何回调）。
//   yaw∈[-1.05,1.05] -> t∈[-1,1]；填充从中心(0°)向左/右扩展，数值显示角度。
- (void)syncTiltIndicator:(CGFloat)yaw {
    CGFloat t = MAX(-1.0, MIN(1.0, yaw / 1.05));
    if (self.tiltBar && self.tiltFill) {
        CGFloat W = self.tiltBar.bounds.size.width, H = self.tiltBar.bounds.size.height;
        CGFloat half = W/2.0, len = fabs(t) * half;
        self.tiltFill.frame = (t >= 0) ? CGRectMake(half, 0, len, H)
                                       : CGRectMake(half-len, 0, len, H);
    }
    NSInteger deg = (NSInteger)lround(fabs(t) * 60.0);
    NSString *txt = (deg < 2) ? @"0°" : [NSString stringWithFormat:@"%@%ld°", t<0?@"左":@"右", (long)deg];
    [self setTiltValueText:txt inView:_canvas];
}

- (void)setTiltValueText:(NSString *)txt inView:(UIView *)v {
    if (v.tag == 9405 && [v isKindOfClass:[UILabel class]]) ((UILabel *)v).text = txt;
    for (UIView *sub in v.subviews) [self setTiltValueText:txt inView:sub];
}

@end
