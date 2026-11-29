//
//  FLWPanelView.m
//  3D Float for iOS
//
//  1:1 复刻安卓 Window3D.h：固定 1000x600 画布 + CoreGraphics 逐图元绘制。
//

#import "FLWPanelView.h"
#import "FLWGlass.h"
#import "FLWImages.h"
#import "FLWDefaultModules.h"

#pragma mark - 控件 ID（与安卓一致）
enum {
    ID_NONE = 0,
    ID_CLOSE, ID_MIN, ID_RESET,
    ID_NAV0, ID_NAV1, ID_NAV2,
    ID_CARD0, ID_CARD1, ID_CARD2,
    ID_SEG0, ID_SEG1,
    ID_RAIN, ID_3D, ID_BLUR,
    ID_S0, ID_S1, ID_S2, ID_S3,
    ID_ROT, ID_EXIT, ID_ORB,
    ID_TAB0 = 100
};

#pragma mark - 主题定义（与安卓 ThemeDef 一致）
typedef struct { const char *name; const char *code; CGFloat c0[3]; CGFloat c1[3]; CGFloat dot[3]; } FLWThemeDef;

static FLWThemeDef FLWThemes[3] = {
    {"晴绿","SUNLIT", {0.50,0.78,0.63},{0.19,0.43,0.33},{0.20,0.78,0.48}},
    {"薄雾","MIST",   {0.60,0.67,0.79},{0.31,0.38,0.52},{0.38,0.55,0.79}},
    {"樱白","SAKURA", {0.92,0.78,0.82},{0.57,0.44,0.49},{0.93,0.46,0.61}}
};

#pragma mark - 颜色工具
static UIColor *FLWRGB(int r,int g,int b,CGFloat a){ return [UIColor colorWithRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:a]; }
static UIColor *FLWAccent(CGFloat a){ return FLWRGB(52,128,240,a); }
static UIColor *FLWInk(CGFloat a){ return FLWRGB(28,34,48,a); }
static UIColor *FLWMuted(CGFloat a){ return FLWRGB(112,124,144,a); }

#pragma mark - 绘制画布（纯 UIView，叠在玻璃之上）
// ★ 液态玻璃层级修正：面板 UI 必须画在玻璃视图【之上】的独立子视图里。
//  若直接画在面板自身 layer（drawRect），玻璃作为 subview 会盖住并模糊整个 UI；
//  而父视图若设 masksToBounds 又会让玻璃失效。故分层：
//    panel(root, 透明, 无 mask) -> [glassBg, canvas(绘制UI), tabGlass]
@interface FLWCanvasView : UIView
@property (nonatomic, copy) void (^drawBlock)(CGContextRef ctx);
@end
@implementation FLWCanvasView
- (void)drawRect:(CGRect)r {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx && self.drawBlock) self.drawBlock(ctx);
}
@end

@interface FLWPanelView ()
@property (nonatomic, strong) UIVisualEffectView *tabGlass;   // 底部液态玻璃
@property (nonatomic, strong) NSMutableArray<UIView *> *tabItems;
@property (nonatomic, strong) NSArray<UIImage *> *themeImages;
@property (nonatomic, strong) FLWCanvasView *canvas;          // 绘制 UI 的画布
@end

@implementation FLWPanelView {
    // 安卓布局常量
    CGFloat _CX0, _CX1, _CardY0, _CardH, _CardW, _LowY, _LowH, _LeftX1, _RightX0;
    BOOL _rain;
    BOOL _enable3d;
    BOOL _blurStyle;
}

- (instancetype)initWithFrame:(CGRect)frame {
    // 强制固定 1000x600 逻辑画布
    self = [super initWithFrame:CGRectMake(0, 0, 1000, 600)];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        // ★ 液态玻璃关键：面板自身绝不能 masksToBounds / 圆角裁剪，
        //   否则作为子视图的 UIVisualEffectView(液态玻璃) 会被系统判定失效而不渲染。
        //   圆角面板背景改由 drawRect 里自绘圆角矩形实现（见 drawWindowBg）。
        self.layer.masksToBounds = NO;
        self.layer.cornerRadius = 0;
        self.alpha = 1.0;   // 面板 alpha 必须保持 1
        _menuSize = 1.0; _fontScale = 1.0; _alpha = 1.0; _baseAlpha = 1.0;
        _lightGlass = YES; _spin = 0.35; _theme = 0;
        _rain = YES; _enable3d = YES; _blurStyle = YES; _enable3dSelf = YES;

        // 安卓布局常量
        _CX0=246; _CX1=982; _CardY0=96; _CardH=152;
        _CardW=(_CX1-_CX0-20)/3.0; _LowY=264; _LowH=320; _LeftX1=604; _RightX0=616;

        // 解码真实主题立绘（nil 安全：@[] 里不能放 nil，兜底用占位 view）
        NSMutableArray *imgs=[NSMutableArray array];
        NSArray *b64s=@[FLWImg_sunlit,FLWImg_mist,FLWImg_sakura];
        for (NSString *b in b64s) {
            NSData *d=[[NSData alloc] initWithBase64EncodedString:b options:0];
            UIImage *im=d?[UIImage imageWithData:d]:nil;
            [imgs addObject:im?:[UIImage new]];
        }
        self.themeImages=imgs;

        // 层级：0=玻璃底材, 1=绘制画布, 2=底部Tab玻璃
        [self buildGlassBackground];
        [self buildCanvas];
        [self buildBottomTab];

        self.modules = @[[FLWVisualModule new], [FLWSettingsModule new], [FLWThemeModule new]];
        [self rebuildTabs];
        _selectedIndex = 2;
    }
    return self;
}

- (CGSize)canvasSize { return CGSizeMake(1000, 600); }

- (void)layoutSubviews {
    [super layoutSubviews];
    // 玻璃底材与画布都铺满面板（面板逻辑尺寸固定 1000x600，外部 transform 缩放）
    for (UIView *v in self.subviews) {
        if (v == self.tabGlass) continue;
        v.frame = self.bounds;
    }
}

- (void)buildGlassBackground {
    // iOS 26 原生液态玻璃作为面板底材（在画布之下）
    UIVisualEffectView *glass = FLWGlassEffectView(FLWGlassStyleRegular, NO, nil);
    glass.frame = self.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    // 圆角施加在玻璃自身（合法），不施加在父视图 panel
    glass.layer.cornerRadius = 22;
    glass.layer.masksToBounds = YES;
    glass.layer.borderWidth = 0.6;
    glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.5].CGColor;
    [self insertSubview:glass atIndex:0];
}

- (void)buildCanvas {
    __weak typeof(self) weakSelf = self;
    self.canvas = [[FLWCanvasView alloc] initWithFrame:self.bounds];
    self.canvas.backgroundColor = [UIColor clearColor];
    self.canvas.userInteractionEnabled = NO;   // 触摸由外层 pan 统一处理
    self.canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.canvas.drawBlock = ^(CGContextRef ctx) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        [s drawContent:ctx];
    };
    [self addSubview:self.canvas];
}

- (void)buildBottomTab {
    // 用 UIGlassContainerEffect 让多个 tab 融合为连续液态玻璃
    self.tabGlass = FLWGlassContainerView();
    self.tabGlass.frame = CGRectMake(0, 0, 0, 0);
    FLWApplyGlassHighlight(self.tabGlass, 26);
    [self addSubview:self.tabGlass];
    self.tabItems = [NSMutableArray array];
}

- (void)rebuildTabs {
    for (UIView *v in self.tabItems) [v removeFromSuperview];
    [self.tabItems removeAllObjects];
    NSInteger n = self.modules.count;
    CGFloat tabW = 380, tabH = 56;
    CGFloat x0 = (1000 - tabW)/2, y0 = 600 - tabH - 12;
    self.tabGlass.frame = CGRectMake(x0, y0, tabW, tabH);

    // ★ 液态玻璃关键：每个 tab 都是独立的 UIVisualEffectView(UIGlassEffect)，
    //   嵌套进 UIGlassContainerEffect 的 contentView，系统才会把它们融合渲染。
    //   iOS 26+ 才生效；低版本每个元素是干净的浅色胶囊。
    for (NSInteger i=0;i<n;i++) {
        id<FLWTabModule> m = self.modules[i];
        UIVisualEffectView *item = FLWGlassEffectView(FLWGlassStyleRegular, YES, nil);
        item.frame = CGRectMake(i*(tabW/n)+2, 3, tabW/n-4, tabH-6);
        item.layer.cornerRadius = (tabH-6)/2;
        item.layer.masksToBounds = YES;

        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(item.bounds.size.width/2-11, 6, 22, 22)];
        iv.image = m.icon; iv.tintColor = FLWAccent(1); iv.tag = 1;
        [item.contentView addSubview:iv];
        UILabel *lb = [[UILabel alloc] initWithFrame:CGRectMake(0, 31, item.bounds.size.width, 14)];
        lb.text = m.title; lb.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
        lb.textAlignment = NSTextAlignmentCenter; lb.textColor = FLWMuted(1); lb.tag = 2;
        [item.contentView addSubview:lb];

        [self.tabGlass.contentView addSubview:item];
        [self.tabItems addObject:item];
    }
    [self updateTabUI];
}

- (void)updateTabUI {
    for (NSInteger i=0;i<(NSInteger)self.tabItems.count;i++) {
        UIView *item = self.tabItems[i];
        BOOL on = (i==_selectedIndex);
        UIImageView *iv = [item viewWithTag:1];
        UILabel *lb = [item viewWithTag:2];
        iv.tintColor = on ? FLWAccent(1) : FLWMuted(1);
        lb.textColor = on ? FLWAccent(1) : FLWMuted(1);
    }
}

- (void)registerModule:(id<FLWTabModule>)module {
    NSMutableArray *m = [self.modules mutableCopy] ?: [NSMutableArray array];
    [m addObject:module];
    self.modules = m;
    [self rebuildTabs];
}

- (void)selectModuleAtIndex:(NSInteger)index {
    if (index<0 || index>=(NSInteger)self.modules.count) return;
    _selectedIndex = index;
    [self updateTabUI];
    [self setNeedsDisplay];
}

#pragma mark - 绘制（对齐安卓 BuildContent）
- (void)drawContent:(CGContextRef)ctx {
    if (!ctx) return;
    // 面板圆角背景：让玻璃透出，同时给内容一层极淡的浅雾（视频里是半透明白）
    CGRect card = CGRectMake(0, 0, 1000, 600);
    UIBezierPath *bp = [UIBezierPath bezierPathWithRoundedRect:card cornerRadius:22];
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0.98 alpha:0.42].CGColor);
    CGContextAddPath(ctx, bp.CGPath); CGContextFillPath(ctx);

    CGFloat ts = _fontScale;   // 字体缩放
    [self drawWindowBg:ctx];
    [self drawSidebar:ctx ts:ts];
    // 内容页：主题页或视觉/设置页
    if (_selectedIndex==2) [self drawThemePage:ctx ts:ts];
    else [self drawSimplePage:ctx ts:ts];
}

- (void)refresh {
    [self.canvas setNeedsDisplay];
}
- (void)setNeedsDisplay {
    [super setNeedsDisplay];
    [self.canvas setNeedsDisplay];
}

- (void)drawWindowBg:(CGContextRef)ctx {
    // 左上角高光渐变（安卓 DrawWindowBg 的 AddRectFilledMultiColor）
    CGRect top = CGRectMake(10,4,980,166);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat locs[]={0,1};
    CGFloat comps[]={1,1,1,0.55, 1,1,1,0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs,comps,locs,2);
    CGContextDrawLinearGradient(ctx,g,CGPointMake(CGRectGetMidX(top),CGRectGetMinY(top)),
                                CGPointMake(CGRectGetMidX(top),CGRectGetMaxY(top)),0);
    CGGradientRelease(g); CGColorSpaceRelease(cs);

    // 竖分割线 x=232
    CGContextSetStrokeColorWithColor(ctx, FLWRGB(120,140,170,0.12).CGColor);
    CGContextSetLineWidth(ctx,1);
    CGContextMoveToPoint(ctx,232,20); CGContextAddLineToPoint(ctx,232,580);
    CGContextStrokePath(ctx);

    // 雨丝特效
    if (_rain) {
        CGContextSetStrokeColorWithColor(ctx, FLWRGB(150,180,230,0.18).CGColor);
        CGContextSetLineWidth(ctx,1.2);
        for (int i=0;i<46;i++) {
            CGFloat x = (i*97)%960+20;
            CGFloat y = (i*173)%600;
            CGContextMoveToPoint(ctx,x,y); CGContextAddLineToPoint(ctx,x-3,y+20+(i*13)%22);
        }
        CGContextStrokePath(ctx);
    }
}

#pragma mark - 文字工具
- (void)text:(NSString*)s x:(CGFloat)x y:(CGFloat)y size:(CGFloat)size color:(UIColor*)c ctx:(CGContextRef)ctx bold:(BOOL)bold {
    UIFont *f = bold ? [UIFont systemFontOfSize:size weight:UIFontWeightSemibold] : [UIFont systemFontOfSize:size];
    NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init]; p.lineBreakMode=NSLineBreakByClipping;
    [s drawInRect:CGRectMake(x,y,600,size*1.6) withAttributes:@{NSFontAttributeName:f,NSForegroundColorAttributeName:c,NSParagraphStyleAttributeName:p}];
}
- (void)caps:(NSString*)s x:(CGFloat)x y:(CGFloat)y size:(CGFloat)size gap:(CGFloat)gap color:(UIColor*)c ctx:(CGContextRef)ctx {
    UIFont *f=[UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    CGFloat cx=x;
    for (NSInteger i=0;i<s.length;i++) {
        NSString *ch=[s substringWithRange:NSMakeRange(i,1)];
        [ch drawAtPoint:CGPointMake(cx,y) withAttributes:@{NSFontAttributeName:f,NSForegroundColorAttributeName:c}];
        cx += [ch sizeWithAttributes:@{NSFontAttributeName:f}].width + gap;
    }
}

#pragma mark - 侧栏（对齐安卓 DrawSidebar）
- (void)drawSidebar:(CGContextRef)ctx ts:(CGFloat)ts {
    // 头像：从当前主题图裁人脸圆形（安卓 avU/avV）
    CGFloat avU[3]={0.42,0.38,0.48}, avV[3]={0.44,0.46,0.36};
    UIImage *img = self.themeImages[_theme];
    CGFloat cx=58,cy=54,R=21;
    if (img) {
        CGFloat hu=0.16,hv=0.25;
        CGFloat iw=img.size.width, ih=img.size.height;
        CGRect crop = CGRectMake((avU[_theme]-hu)*iw,(avV[_theme]-hv)*ih,2*hu*iw,2*hv*ih);
        CGImageRef cg = CGImageCreateWithImageInRect(img.CGImage,crop);
        UIImage *face = [UIImage imageWithCGImage:cg]; CGImageRelease(cg);
        UIBezierPath *clip=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(cx-R,cy-R,2*R,2*R)];
        CGContextSaveGState(ctx); [clip addClip];
        [face drawInRect:CGRectMake(cx-R,cy-R,2*R,2*R)]; CGContextRestoreGState(ctx);
    } else {
        CGContextSetFillColorWithColor(ctx, FLWRGB(128,200,160,1).CGColor);
        CGContextFillEllipseInRect(ctx,CGRectMake(cx-R,cy-R,2*R,2*R));
    }
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(255,255,255,0.75).CGColor); CGContextSetLineWidth(ctx,1.4);
    CGContextStrokeEllipseInRect(ctx,CGRectMake(cx-R,cy-R,2*R,2*R));

    [self text:@"AETHER" x:90 y:32 size:22*ts color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"LS KERNEL EDITION" x:91 y:62 size:8.4 gap:0.9 color:FLWMuted(0.75) ctx:ctx];

    // 红黄绿圆点
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,95,87,1).CGColor); CGContextFillEllipseInRect(ctx,CGRectMake(27,89,13,13));
    CGContextSetFillColorWithColor(ctx,FLWRGB(254,188,46,1).CGColor); CGContextFillEllipseInRect(ctx,CGRectMake(51,89,13,13));
    CGContextSetFillColorWithColor(ctx,FLWRGB(40,200,84,1).CGColor);  CGContextFillEllipseInRect(ctx,CGRectMake(75,89,13,13));

    [self caps:@"NAVIGATION" x:30 y:120 size:8.6 gap:1.5 color:FLWMuted(0.68) ctx:ctx];

    // 导航项（对齐 NavY=146+46i, SideX0=14 SideX1=226 NavH=42）
    NSArray *labels=@[@"视觉",@"设置",@"主题"];
    NSArray *subs=@[@"VISUAL",@"SETTINGS",@"THEME"];
    for (int i=0;i<3;i++) {
        CGFloat y=146+46*i;
        BOOL on=(_selectedIndex==i);
        if (on) {
            UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(14,y,212,42) cornerRadius:12];
            CGContextSetFillColorWithColor(ctx,FLWAccent(0.10).CGColor); CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
            CGContextSetFillColorWithColor(ctx,FLWAccent(0.9).CGColor);
            CGContextFillRect(ctx,CGRectMake(16,y+9,3,24));
        }
        CGFloat ix=40, iy=y+21;
        CGContextSetFillColorWithColor(ctx,(on?FLWAccent(0.18):FLWRGB(130,145,170,0.16)).CGColor);
        CGContextFillEllipseInRect(ctx,CGRectMake(ix-10,iy-10,20,20));
        [self text:labels[i] x:58 y:y+6 size:15*ts color:(on?FLWAccent(0.96):FLWInk(0.9)) ctx:ctx bold:NO];
        [self caps:subs[i] x:59 y:y+26 size:8 gap:1 color:(on?FLWAccent(0.7):FLWMuted(0.67)) ctx:ctx];
    }

    // 3D 旋转滑杆（sx0=30 sx1=214 sy=352）
    [self caps:@"3D" x:30 y:332 size:8.6 gap:1 color:FLWMuted(0.78) ctx:ctx];
    [self text:@"旋转" x:46 y:330 size:9.6 color:FLWMuted(0.78) ctx:ctx bold:NO];
    [self drawSliderTrack:ctx x0:30 x1:214 y:352 v:_spin];

    // 退出菜单胶囊（30,392 - 214,424）
    UIBezierPath *ep=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(30,392,184,32) cornerRadius:16];
    CGContextSetFillColorWithColor(ctx,FLWRGB(228,60,66,0.10).CGColor); CGContextAddPath(ctx,ep.CGPath); CGContextFillPath(ctx);
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(228,70,76,0.35).CGColor); CGContextSetLineWidth(ctx,1.2);
    CGContextAddPath(ctx,ep.CGPath); CGContextStrokePath(ctx);
    [self text:@"退出菜单" x:68 y:398 size:11.4 color:FLWRGB(210,60,66,0.88) ctx:ctx bold:YES];

    // 页脚
    CGContextSetFillColorWithColor(ctx,FLWRGB(52,200,120,0.94).CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(30.4,518.4,7.2,7.2));
    [self caps:@"LS MENU READY" x:44 y:515 size:8.2 gap:1.1 color:FLWRGB(58,186,120,0.9) ctx:ctx];
    [self text:@"SurfaceFlinger overlay" x:30 y:536 size:9.4 color:FLWMuted(0.67) ctx:ctx bold:NO];
    [self text:@"v6 EXTREME EDITION" x:30 y:552 size:8.4 color:FLWMuted(0.5) ctx:ctx bold:NO];
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(120,135,160,0.08).CGColor);
    CGContextMoveToPoint(ctx,30,570); CGContextAddLineToPoint(ctx,214,570); CGContextStrokePath(ctx);
    [self text:@"音量- 隐藏" x:30 y:578 size:9 color:FLWMuted(0.55) ctx:ctx bold:NO];
    [self text:@"音量+ 显示" x:124 y:578 size:9 color:FLWMuted(0.55) ctx:ctx bold:NO];
}

#pragma mark - 主题页（对齐安卓 DrawThemePage）
- (void)drawThemePage:(CGContextRef)ctx ts:(CGFloat)ts {
    [self caps:@"AETHER / LS KERNEL MENU" x:_CX0 y:10 size:8 gap:1.1 color:FLWMuted(0.58) ctx:ctx];
    [self text:@"主题" x:_CX0 y:26 size:27*ts color:FLWInk(0.97) ctx:ctx bold:YES];
    [self caps:@"THEME" x:_CX0+72 y:42 size:8.6 gap:1.3 color:FLWAccent(0.78) ctx:ctx];
    [self text:@"为整个菜单选择一套全新的气质。" x:_CX0 y:72 size:10.2 color:FLWMuted(0.78) ctx:ctx bold:NO];

    // 三张主题卡（真实立绘）
    for (int i=0;i<3;i++) {
        CGFloat x=_CX0+(_CardW+10)*i, y=_CardY0;
        UIImage *im=self.themeImages[i];
        CGRect card=CGRectMake(x,y,_CardW,_CardH);
        if (im) {
            CGContextSaveGState(ctx);
            UIBezierPath *cp=[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:12]; [cp addClip];
            [im drawInRect:card];
            CGContextRestoreGState(ctx);
        } else {
            CGContextSetFillColorWithColor(ctx,FLWRGB(150,180,210,1).CGColor); CGContextFillRect(ctx,card);
        }
        // 底部暗化渐变
        CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB(); CGFloat locs[]={0,1};
        CGFloat comps[]={0,0,0,0, 0.02,0.04,0.08,0.6};
        CGGradientRef gr=CGGradientCreateWithColorComponents(cs,comps,locs,2);
        CGContextSaveGState(ctx);
        UIBezierPath *cp=[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:12]; [cp addClip];
        CGContextDrawLinearGradient(ctx,gr,CGPointMake(x,y+_CardH*0.42),CGPointMake(x,y+_CardH),0);
        CGContextRestoreGState(ctx); CGGradientRelease(gr); CGColorSpaceRelease(cs);

        [self text:[NSString stringWithUTF8String:FLWThemes[i].name] x:x+12 y:y+_CardH-36 size:16 color:FLWRGB(255,255,255,0.98) ctx:ctx bold:YES];
        [self caps:[NSString stringWithUTF8String:FLWThemes[i].code] x:x+13 y:y+_CardH-15 size:8 gap:0.8 color:FLWRGB(255,255,255,0.75) ctx:ctx];
        // 右上角圆点
        CGContextSetStrokeColorWithColor(ctx,FLWRGB(255,255,255,0.9).CGColor); CGContextSetLineWidth(ctx,1.6);
        CGContextStrokeEllipseInRect(ctx,CGRectMake(x+_CardW-23,y+9,13,13));
        if (_theme==i) {
            CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.98).CGColor);
            CGContextFillEllipseInRect(ctx,CGRectMake(x+_CardW-19,y+13,6,6));
            CGContextSetStrokeColorWithColor(ctx,FLWAccent(0.94).CGColor); CGContextSetLineWidth(ctx,2);
            UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:12];
            CGContextAddPath(ctx,bp.CGPath); CGContextStrokePath(ctx);
            // 使用中角标
            UIBezierPath *bg=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x+_CardW-58,y+_CardH-28,48,19) cornerRadius:9.5];
            CGContextSetFillColorWithColor(ctx,FLWAccent(0.92).CGColor); CGContextAddPath(ctx,bg.CGPath); CGContextFillPath(ctx);
            [self text:@"使用中" x:x+_CardW-54 y:y+_CardH-26 size:9.2 color:FLWRGB(255,255,255,0.98) ctx:ctx bold:NO];
        }
    }

    // 外观参数卡
    [self drawSubCard:ctx x0:_CX0 y0:_LowY x1:_LeftX1 y1:_LowY+_LowH];
    [self text:@"外观参数" x:_CX0+18 y:_LowY+14 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"APPEARANCE" x:_CX0+18+68 y:_LowY+22 size:8 gap:1.1 color:FLWAccent(0.75) ctx:ctx];

    CGFloat ry=_LowY+76;
    [self text:@"强调色" x:_CX0+18 y:ry-8 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    UIColor *cols[3]={FLWRGB(96,170,255,1),FLWAccent(1),FLWRGB(30,86,190,1)};
    for (int i=0;i<3;i++) {
        CGContextSetFillColorWithColor(ctx,cols[i].CGColor);
        CGContextFillEllipseInRect(ctx,CGRectMake(_CX0+84+22*i-7,ry-7,14,14));
    }
    [self text:@"下雨特效" x:_LeftX1-84 y:ry-8 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_LeftX1-66 y:ry on:_rain w:42 h:22];

    CGFloat ry2=_LowY+120;
    [self text:@"当前背景" x:_CX0+18 y:ry2 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:[NSString stringWithUTF8String:FLWThemes[_theme].name] x:_LeftX1-60 y:ry2 size:11 color:FLWAccent(0.92) ctx:ctx bold:NO];
    [self text:@"背景始终清晰显示 · 不做高斯模糊" x:_CX0+18 y:ry2+19 size:9.2 color:FLWMuted(0.67) ctx:ctx bold:NO];

    // 三条滑杆
    NSArray *rlab=@[@"菜单大小",@"字体大小",@"菜单透明度"];
    CGFloat vals[3]={_menuSize*0.8+0.2, _fontScale, _alpha};
    for (int i=0;i<3;i++) {
        CGFloat sx0=_CX0+18, sx1=_LeftX1-18, sy=_LowY+206+46*i;
        [self text:rlab[i] x:sx0 y:sy-22 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
        NSString *pv=[NSString stringWithFormat:@"%d%%",(int)(vals[i]*100)];
        [self text:pv x:sx1-40 y:sy-22 size:11 color:FLWAccent(0.92) ctx:ctx bold:NO];
        [self drawSliderTrack:ctx x0:sx0 x1:sx1 y:sy v:vals[i]];
    }

    // 界面风格卡
    [self drawSubCard:ctx x0:_RightX0 y0:_LowY x1:_CX1 y1:_LowY+_LowH];
    [self text:@"界面风格" x:_RightX0+18 y:_LowY+14 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"SKIN / EFFECTS" x:_RightX0+18+68 y:_LowY+22 size:8 gap:1.1 color:FLWAccent(0.75) ctx:ctx];

    // 分段切换
    CGFloat sx0=_RightX0+18, sx1=_CX1-18, sy0=_LowY+52, sy1=_LowY+84;
    UIBezierPath *seg=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(sx0,sy0,sx1-sx0,sy1-sy0) cornerRadius:16];
    CGContextSetFillColorWithColor(ctx,FLWRGB(224,230,242,0.62).CGColor); CGContextAddPath(ctx,seg.CGPath); CGContextFillPath(ctx);
    CGFloat half=(sx1-sx0)/2;
    CGFloat px0=_blurStyle?sx0:sx0+half;
    UIBezierPath *pill=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(px0+3,sy0+3,half-6,sy1-sy0-6) cornerRadius:13];
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.92).CGColor); CGContextAddPath(ctx,pill.CGPath); CGContextFillPath(ctx);
    [self text:@"浅雾" x:sx0+half*0.5-12 y:sy0+5 size:10.4 color:(_blurStyle?FLWRGB(30,60,120,0.94):FLWMuted(0.7)) ctx:ctx bold:NO];
    [self text:@"暗夜全息" x:sx0+half*1.5-24 y:sy0+5 size:10.4 color:(_blurStyle?FLWMuted(0.75):FLWRGB(30,60,120,0.94)) ctx:ctx bold:NO];
    [self text:@"浅色毛玻璃，画面更亮，更接近原版 AETHER。" x:_RightX0+18 y:sy1+10 size:9 color:FLWMuted(0.7) ctx:ctx bold:NO];

    CGFloat ty=_LowY+130;
    [self text:@"3D 立体" x:_RightX0+18 y:ty-8 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_RightX0+94 y:ty on:_enable3d w:42 h:22];
    [self text:@"拖动面板旋转" x:_CX1-94 y:ty-7 size:9.4 color:FLWMuted(0.67) ctx:ctx bold:NO];

    // FPS 滑杆
    CGFloat fx0=_RightX0+18, fx1=_CX1-18, fy=_LowY+244;
    [self text:@"菜单帧率" x:fx0 y:fy-22 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:@"120 FPS" x:fx1-50 y:fy-22 size:11 color:FLWAccent(0.92) ctx:ctx bold:NO];
    [self drawSliderTrack:ctx x0:fx0 x1:fx1 y:fy v:1.0];
}

#pragma mark - 视觉/设置页（对齐安卓 DrawSimplePage）
- (void)drawSimplePage:(CGContextRef)ctx ts:(CGFloat)ts {
    [self caps:@"AETHER / LS KERNEL MENU" x:_CX0 y:10 size:8 gap:1.1 color:FLWMuted(0.58) ctx:ctx];
    BOOL v=(_selectedIndex==0);
    NSString *title=v?@"视觉":@"设置";
    [self text:title x:_CX0 y:26 size:27*ts color:FLWInk(0.97) ctx:ctx bold:YES];
    [self caps:(v?@"VISUAL":@"SETTINGS") x:_CX0+72 y:42 size:8.6 gap:1.3 color:FLWAccent(0.78) ctx:ctx];
    [self text:(v?@"调整浮层的观感参数。":@"浮层的行为与性能。") x:_CX0 y:72 size:10.2 color:FLWMuted(0.78) ctx:ctx bold:NO];

    [self drawSubCard:ctx x0:_CX0 y0:100 x1:_LeftX1 y1:420];
    [self text:(v?@"画面":@"浮层") x:_CX0+18 y:114 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    NSArray *rows=@[@"亮度",@"对比度",@"模糊强度"];
    for (int i=0;i<3;i++) {
        CGFloat y=178+66*i;
        [self text:rows[i] x:_CX0+18 y:y-22 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
        [self text:[NSString stringWithFormat:@"%d%%",60+i*15] x:_LeftX1-50 y:y-22 size:11 color:FLWAccent(0.92) ctx:ctx bold:NO];
        [self drawSliderTrack:ctx x0:_CX0+18 x1:_LeftX1-18 y:y v:0.6+0.15*i];
    }
    [self text:@"以上参数只是演示界面，不影响系统画面。" x:_CX0+18 y:380 size:9.2 color:FLWMuted(0.62) ctx:ctx bold:NO];

    [self drawSubCard:ctx x0:_RightX0 y0:100 x1:_CX1 y1:420];
    [self text:@"行为" x:_RightX0+18 y:114 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self text:@"3D 立体" x:_RightX0+18 y:154 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_RightX0+94 y:162 on:_enable3d w:42 h:22];
    [self text:@"下雨特效" x:_RightX0+18 y:198 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_RightX0+94 y:206 on:_rain w:42 h:22];
    UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(_RightX0+94,236,100,30) cornerRadius:13];
    CGContextSetFillColorWithColor(ctx,FLWAccent(0.8).CGColor); CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
    [self text:@"切换主题" x:_RightX0+108 y:244 size:10 color:FLWRGB(255,255,255,0.98) ctx:ctx bold:NO];
    [self text:@"当前版本 v1.0 · 纯界面演示" x:_RightX0+18 y:314 size:9.2 color:FLWMuted(0.62) ctx:ctx bold:NO];
}

#pragma mark - 图元
- (void)drawSubCard:(CGContextRef)ctx x0:(CGFloat)x0 y0:(CGFloat)y0 x1:(CGFloat)x1 y1:(CGFloat)y1 {
    UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y0,x1-x0,y1-y0) cornerRadius:14];
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.58).CGColor); CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(255,255,255,0.78).CGColor); CGContextSetLineWidth(ctx,1.2);
    CGContextAddPath(ctx,bp.CGPath); CGContextStrokePath(ctx);
}
- (void)drawSliderTrack:(CGContextRef)ctx x0:(CGFloat)x0 x1:(CGFloat)x1 y:(CGFloat)y v:(CGFloat)v {
    v=MAX(0,MIN(1,v));
    UIBezierPath *track=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y-2,x1-x0,4) cornerRadius:2];
    CGContextSetFillColorWithColor(ctx,FLWRGB(120,140,170,0.18).CGColor); CGContextAddPath(ctx,track.CGPath); CGContextFillPath(ctx);
    CGFloat kx=x0+(x1-x0)*v;
    UIBezierPath *fill=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y-2,kx-x0,4) cornerRadius:2];
    CGContextSetFillColorWithColor(ctx,FLWAccent(0.92).CGColor); CGContextAddPath(ctx,fill.CGPath); CGContextFillPath(ctx);
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,1).CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(kx-7,y-7,14,14));
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(60,120,220,0.47).CGColor); CGContextSetLineWidth(ctx,1.2);
    CGContextStrokeEllipseInRect(ctx,CGRectMake(kx-7,y-7,14,14));
}
- (void)drawToggle:(CGContextRef)ctx x:(CGFloat)x0 y:(CGFloat)y on:(BOOL)on w:(CGFloat)w h:(CGFloat)h {
    UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y-h/2,w,h) cornerRadius:h/2];
    CGContextSetFillColorWithColor(ctx,(on?FLWAccent(0.96):FLWRGB(160,172,190,0.35)).CGColor);
    CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
    CGFloat kx=on?(x0+w-h/2):(x0+h/2);
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.98).CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(kx-h/2+3,y-h/2+3,h-6,h-6));
}

#pragma mark - 命中测试（对齐安卓 HitTest）
- (NSInteger)hitTestAtLogicPoint:(CGPoint)p {
    CGFloat u=p.x,v=p.y;
    // 底部 Tab
    CGFloat tabW=360,tabH=54,tabX=(1000-tabW)/2,tabY=600-tabH-12;
    if (u>=tabX&&u<=tabX+tabW&&v>=tabY&&v<=tabY+tabH) return ID_TAB0+(NSInteger)((u-tabX)/(tabW/self.modules.count));
    // 三圆点
    if (pow(u-33.5,2)+pow(v-95.5,2)<14*14) return ID_CLOSE;
    if (pow(u-57.5,2)+pow(v-95.5,2)<14*14) return ID_MIN;
    if (pow(u-81.5,2)+pow(v-95.5,2)<14*14) return ID_RESET;
    // 导航
    for (int i=0;i<3;i++) if (u>=14&&u<=226&&v>=146+46*i&&v<=146+46*i+42) return ID_NAV0+i;
    if (u>=24&&u<=220&&v>=340&&v<=370) return ID_ROT;
    if (u>=30&&u<=214&&v>=392&&v<=424) return ID_EXIT;
    if (_selectedIndex==2) {
        for (int i=0;i<3;i++) {
            CGFloat x=_CX0+(_CardW+10)*i;
            if (u>=x&&u<=x+_CardW&&v>=_CardY0&&v<=_CardY0+_CardH) return ID_CARD0+i;
        }
        // 分段
        CGFloat sx0=_RightX0+18,sx1=_CX1-18,sy0=_LowY+52,sy1=_LowY+84,half=(sx1-sx0)/2;
        if (u>=sx0&&u<=sx1&&v>=sy0&&v<=sy1) return (u<sx0+half)?ID_SEG0:ID_SEG1;
        if (u>=_LeftX1-70&&u<=_LeftX1-12&&v>=_LowY+58&&v<=_LowY+92) return ID_RAIN;
        if (u>=_RightX0+94&&u<=_RightX0+142&&v>=_LowY+112&&v<=_LowY+146) return ID_3D;
        // 外观滑杆 S0-S2
        for (int k=0;k<3;k++) {
            CGFloat x0=_CX0+18,x1=_LeftX1-18,sy=_LowY+206+46*k;
            if (u>=x0-8&&u<=x1+8&&v>=sy-20&&v<=sy+20) return ID_S0+k;
        }
        CGFloat fx0=_RightX0+18,fx1=_CX1-18,fy=_LowY+244;
        if (u>=fx0-8&&u<=fx1+8&&v>=fy-20&&v<=fy+20) return ID_S3;
    } else {
        if (u>=_RightX0+94&&u<=_RightX0+142&&v>=151&&v<=173) return ID_3D;
        if (u>=_RightX0+94&&u<=_RightX0+142&&v>=195&&v<=217) return ID_RAIN;
        if (u>=_RightX0+94&&u<=_RightX0+194&&v>=236&&v<=266) return ID_BLUR;
    }
    return ID_NONE;
}

- (BOOL)applySpinAtLogicPoint:(CGPoint)p {
    CGFloat x0=30,x1=214;
    _spin=MAX(0,MIN(1,(p.x-x0)/(x1-x0)));
    [self setNeedsDisplay];
    return YES;
}
- (BOOL)applySliderAtLogicPoint:(CGPoint)p {
    // 由 FLWFloatingWindow 根据控制 ID 计算值后调用 setNeedsDisplay
    [self setNeedsDisplay];
    return YES;
}
- (void)activateControl:(NSInteger)id {
    switch (id) {
        case ID_CLOSE: case ID_MIN: break;      // 由外层处理隐藏
        case ID_RESET: break;                   // 由外层处理复位
        case ID_NAV0: case ID_NAV1: case ID_NAV2:
            [self selectModuleAtIndex:id-ID_NAV0]; break;
        case ID_CARD0: case ID_CARD1: case ID_CARD2:
            _theme=id-ID_CARD0; [self setNeedsDisplay]; break;
        case ID_SEG0: _blurStyle=YES; [self setNeedsDisplay]; break;
        case ID_SEG1: _blurStyle=NO; [self setNeedsDisplay]; break;
        case ID_RAIN: _rain=!_rain; [self setNeedsDisplay]; break;
        case ID_3D: _enable3d=!_enable3d; self.enable3dSelf=_enable3d; [self setNeedsDisplay]; break;
        case ID_BLUR: _theme=(_theme+1)%3; [self setNeedsDisplay]; break;
        case ID_TAB0 ... ID_TAB0+20:
            [self selectModuleAtIndex:id-ID_TAB0]; break;
        default: break;
    }
}

@end
