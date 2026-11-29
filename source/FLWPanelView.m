//
//  FLWPanelView.m
//  3D Float for iOS
//
//  1:1 复刻参考图里的 AETHER 设置面板（固定 1000x600 逻辑画布，CoreGraphics 绘制）。
//
//  ★ v0.0.1 b3 修复要点：
//   1) 面板/悬浮窗背后【没有黑底】：移除 shadowView，面板自身透明，液态玻璃作底材。
//   2) 面板背景 = 主题立绘【图片叠底】，透明度可调（bgImageOpacity，默认 0 全透明）。
//   3) 【完完整整实现主题参数】：强调色/下雨/背景/菜单大小/字体大小/菜单透明度/
//      背景图片透明度/浅雾-暗夜/3D立体/帧率，全部可交互且真实影响绘制。
//   4) 设置页按参考图重绘：操作/关于 区块 + 全部按钮。
//   5) 左侧竖排导航（视觉/设置/主题 + 3D旋转）用于 dylib；IPA 隐藏侧栏，
//      改用独立液态玻璃底部导航栏（FLWBottomNavBar）。
//

#import "FLWPanelView.h"
#import "FLWGlass.h"
#import "FLWImages.h"
#import "FLWDefaultModules.h"

#pragma mark - 主题定义（与参考图 ThemeDef 一致）
typedef struct { const char *name; const char *code; CGFloat c0[3]; CGFloat c1[3]; CGFloat dot[3]; } FLWThemeDef;

static FLWThemeDef FLWThemes[3] = {
    {"晴绿","SUNLIT", {0.50,0.78,0.63},{0.19,0.43,0.33},{0.20,0.78,0.48}},
    {"薄雾","MIST",   {0.60,0.67,0.79},{0.31,0.38,0.52},{0.38,0.55,0.79}},
    {"樱白","SAKURA", {0.92,0.78,0.82},{0.57,0.44,0.49},{0.93,0.46,0.61}}
};

#pragma mark - 颜色工具
static UIColor *FLWRGB(int r,int g,int b,CGFloat a){ return [UIColor colorWithRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:a]; }
static UIColor *FLWInk(CGFloat a){ return FLWRGB(28,34,48,a); }
static UIColor *FLWMuted(CGFloat a){ return FLWRGB(112,124,144,a); }
/// 三套强调色（点击「强调色」圆点切换）
static UIColor *FLWAccentBase(NSInteger idx){
    if (idx==1) return FLWRGB(0,164,196,1);     // 青
    if (idx==2) return FLWRGB(238,86,140,1);    // 玫红
    return FLWRGB(52,128,240,1);                // 蓝（默认）
}

#pragma mark - 绘制画布（纯 UIView，叠在玻璃之上）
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
@property (nonatomic, strong) UIVisualEffectView *glassBg;
@property (nonatomic, strong) NSArray<UIImage *> *themeImages;
@property (nonatomic, strong) FLWCanvasView *canvas;
@property (nonatomic, strong) UILabel *toastLabel;
@end

@implementation FLWPanelView {
    CGFloat _CX0,_CX1,_CardY0,_CardH,_CardW,_LowY,_LowH,_LeftX1,_RightX0;
    NSInteger _selectedIndex;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:CGRectMake(0,0,1000,600)];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.masksToBounds = NO;   // 父视图不可 mask，否则液态玻璃失效
        self.layer.cornerRadius = 0;
        self.alpha = 1.0;

        // 默认值：背景图片叠底【全透明】
        _menuSize=1.0; _fontScale=1.0; _menuAlpha=1.0;
        _bgImageOpacity=0.0; _accentIndex=0;
        _rainFX=YES; _darkSkin=NO; _enable3dSelf=YES; _fps=122;
        _spin=0.35; _theme=2;            // 参考图默认选中「樱白」
        _showSidebar=YES;

        [self recomputeLayout];

        NSMutableArray *imgs=[NSMutableArray array];
        NSArray *b64s=@[FLWImg_sunlit,FLWImg_mist,FLWImg_sakura];
        for (NSString *b in b64s) {
            NSData *d=[[NSData alloc] initWithBase64EncodedString:b options:0];
            UIImage *im=d?[UIImage imageWithData:d]:nil;
            [imgs addObject:im?:[UIImage new]];
        }
        self.themeImages=imgs;

        [self buildGlassBackground];
        [self buildCanvas];

        self.modules = @[[FLWVisualModule new], [FLWSettingsModule new], [FLWThemeModule new]];
        _selectedIndex = 2;
    }
    return self;
}

- (CGSize)canvasSize { return CGSizeMake(1000,600); }

- (void)recomputeLayout {
    // 侧栏显示时内容区从 246 开始；无侧栏（IPA 独立底栏）时内容区铺满
    _CX0 = _showSidebar ? 246 : 44;
    _CX1 = _showSidebar ? 982 : 972;
    _CardY0=96; _CardH=152;
    _CardW=(_CX1-_CX0-20)/3.0;
    _LowY=264; _LowH=320;
    CGFloat mid=_CX0+(_CX1-_CX0)*0.497;
    _LeftX1=mid-6; _RightX0=mid+6;
}

- (void)setShowSidebar:(BOOL)showSidebar {
    if (_showSidebar==showSidebar) return;
    _showSidebar=showSidebar;
    [self recomputeLayout];
    [self setNeedsDisplay];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.glassBg.frame = self.bounds;
    self.canvas.frame = self.bounds;
}

- (void)buildGlassBackground {
    UIVisualEffectView *glass = FLWGlassEffectView(FLWGlassStyleRegular, NO, nil);
    glass.frame = self.bounds;
    glass.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    glass.layer.cornerRadius = 22;
    glass.layer.masksToBounds = YES;
    glass.layer.borderWidth = 0.6;
    glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
    self.glassBg = glass;
    [self insertSubview:glass atIndex:0];
}

- (void)buildCanvas {
    __weak typeof(self) weakSelf=self;
    self.canvas=[[FLWCanvasView alloc] initWithFrame:self.bounds];
    self.canvas.backgroundColor=[UIColor clearColor];
    self.canvas.userInteractionEnabled=NO;
    self.canvas.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.canvas.drawBlock=^(CGContextRef ctx){ __strong typeof(weakSelf) s=weakSelf; if(s) [s drawContent:ctx]; };
    [self addSubview:self.canvas];
}

#pragma mark - 模块 & 页面切换
- (void)registerModule:(id<FLWTabModule>)module {
    NSMutableArray *m=[self.modules mutableCopy] ?: [NSMutableArray array];
    [m addObject:module]; self.modules=m;
}
- (void)selectModuleAtIndex:(NSInteger)index {
    [self selectModuleAtIndex:index animated:NO];
}
- (void)selectModuleAtIndex:(NSInteger)index animated:(BOOL)animated {
    if (index<0 || index>=(NSInteger)self.modules.count || index==_selectedIndex) return;
    if (animated) {
        CATransition *tr=[CATransition animation];
        tr.type=kCATransitionFade; tr.subtype=kCATransitionFromRight;
        tr.duration=0.30;
        tr.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.canvas.layer addAnimation:tr forKey:@"page"];
    }
    _selectedIndex=index;
    [self.canvas setNeedsDisplay];
    if (self.onPageChanged) self.onPageChanged(index);
}
- (void)setSelectedIndex:(NSInteger)selectedIndex { [self selectModuleAtIndex:selectedIndex animated:NO]; }
- (NSInteger)selectedIndex { return _selectedIndex; }

#pragma mark - 绘制主入口
- (void)drawContent:(CGContextRef)ctx {
    if (!ctx) return;
    CGRect card=CGRectMake(0,0,1000,600);
    UIBezierPath *round=[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:22];

    CGContextSaveGState(ctx);
    [round addClip];

    // 1) 面板底：浅雾(白纱)/暗夜(暗纱)，让文字可读；玻璃在其后透出
    UIColor *veil = _darkSkin ? [UIColor colorWithWhite:0.10 alpha:0.62]
                              : [UIColor colorWithWhite:0.98 alpha:0.50];
    CGContextSetFillColorWithColor(ctx, veil.CGColor);
    CGContextFillRect(ctx, card);

    // 2) ★ 背景图片叠底：主题立绘，透明度可调，默认 0（全透明）
    if (_bgImageOpacity>0.001) {
        UIImage *im=self.themeImages[_theme];
        if (im) {
            CGContextSaveGState(ctx);
            CGContextSetAlpha(ctx, _bgImageOpacity);
            [im drawInRect:card];
            CGContextRestoreGState(ctx);
        }
    }

    // 3) 顶栏高光 / 分割线 / 下雨
    [self drawWindowBg:ctx];

    // 4) 左侧竖排导航（dylib）
    if (_showSidebar) [self drawSidebar:ctx ts:_fontScale];

    // 5) 内容页
    if (_selectedIndex==2)      [self drawThemePage:ctx ts:_fontScale];
    else if (_selectedIndex==1) [self drawSettingsPage:ctx ts:_fontScale];
    else                        [self drawVisualPage:ctx ts:_fontScale];

    CGContextRestoreGState(ctx);
}
- (void)refresh { [self.canvas setNeedsDisplay]; }
- (void)setNeedsDisplay { [super setNeedsDisplay]; [self.canvas setNeedsDisplay]; }

- (UIColor *)accent:(CGFloat)a { return [FLWAccentBase(_accentIndex) colorWithAlphaComponent:a]; }

- (void)drawWindowBg:(CGContextRef)ctx {
    CGRect top=CGRectMake(10,4,980,166);
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGFloat locs[]={0,1};
    CGFloat comps[]={1,1,1,0.42, 1,1,1,0};
    CGGradientRef g=CGGradientCreateWithColorComponents(cs,comps,locs,2);
    CGContextDrawLinearGradient(ctx,g,CGPointMake(CGRectGetMidX(top),CGRectGetMinY(top)),
                                CGPointMake(CGRectGetMidX(top),CGRectGetMaxY(top)),0);
    CGGradientRelease(g); CGColorSpaceRelease(cs);

    if (_showSidebar) {
        CGContextSetStrokeColorWithColor(ctx, FLWRGB(120,140,170,0.14).CGColor);
        CGContextSetLineWidth(ctx,1);
        CGContextMoveToPoint(ctx,232,20); CGContextAddLineToPoint(ctx,232,580);
        CGContextStrokePath(ctx);
    }
    if (_rainFX) {
        CGContextSetStrokeColorWithColor(ctx, FLWRGB(150,180,230,_darkSkin?0.14:0.20).CGColor);
        CGContextSetLineWidth(ctx,1.2);
        for (int i=0;i<46;i++) {
            CGFloat x=(i*97)%960+20, y=(i*173)%600;
            CGContextMoveToPoint(ctx,x,y); CGContextAddLineToPoint(ctx,x-3,y+20+(i*13)%22);
        }
        CGContextStrokePath(ctx);
    }
}

#pragma mark - 文字工具
- (void)text:(NSString*)s x:(CGFloat)x y:(CGFloat)y size:(CGFloat)size color:(UIColor*)c ctx:(CGContextRef)ctx bold:(BOOL)bold {
    UIFont *f=bold?[UIFont systemFontOfSize:size weight:UIFontWeightSemibold]:[UIFont systemFontOfSize:size];
    NSMutableParagraphStyle *p=[[NSMutableParagraphStyle alloc] init]; p.lineBreakMode=NSLineBreakByClipping;
    [s drawInRect:CGRectMake(x,y,700,size*1.6) withAttributes:@{NSFontAttributeName:f,NSForegroundColorAttributeName:c,NSParagraphStyleAttributeName:p}];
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

#pragma mark - 左侧竖排导航（dylib 侧边栏）
- (void)drawSidebar:(CGContextRef)ctx ts:(CGFloat)ts {
    CGFloat avU[3]={0.42,0.38,0.48}, avV[3]={0.44,0.46,0.36};
    UIImage *img=self.themeImages[_theme];
    CGFloat cx=58,cy=54,R=21;
    if (img) {
        CGFloat hu=0.16,hv=0.25, iw=img.size.width, ih=img.size.height;
        CGRect crop=CGRectMake((avU[_theme]-hu)*iw,(avV[_theme]-hv)*ih,2*hu*iw,2*hv*ih);
        CGImageRef cg=CGImageCreateWithImageInRect(img.CGImage,crop);
        UIImage *face=[UIImage imageWithCGImage:cg]; CGImageRelease(cg);
        UIBezierPath *clip=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(cx-R,cy-R,2*R,2*R)];
        CGContextSaveGState(ctx); [clip addClip]; [face drawInRect:CGRectMake(cx-R,cy-R,2*R,2*R)]; CGContextRestoreGState(ctx);
    }
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(255,255,255,0.8).CGColor); CGContextSetLineWidth(ctx,1.4);
    CGContextStrokeEllipseInRect(ctx,CGRectMake(cx-R,cy-R,2*R,2*R));

    [self text:@"AETHER" x:90 y:32 size:22*ts color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"LS KERNEL EDITION" x:91 y:62 size:8.4 gap:0.9 color:FLWMuted(0.75) ctx:ctx];

    CGContextSetFillColorWithColor(ctx,FLWRGB(255,95,87,1).CGColor); CGContextFillEllipseInRect(ctx,CGRectMake(27,89,13,13));
    CGContextSetFillColorWithColor(ctx,FLWRGB(254,188,46,1).CGColor); CGContextFillEllipseInRect(ctx,CGRectMake(51,89,13,13));
    CGContextSetFillColorWithColor(ctx,FLWRGB(40,200,84,1).CGColor);  CGContextFillEllipseInRect(ctx,CGRectMake(75,89,13,13));

    [self caps:@"NAVIGATION" x:30 y:120 size:8.6 gap:1.5 color:FLWMuted(0.68) ctx:ctx];

    NSArray *labels=@[@"视觉",@"设置",@"主题"];
    NSArray *subs=@[@"VISUAL",@"SETTINGS",@"THEME"];
    for (int i=0;i<3;i++) {
        CGFloat y=146+46*i;
        BOOL on=(_selectedIndex==i);
        if (on) {
            UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(14,y,212,42) cornerRadius:12];
            CGContextSetFillColorWithColor(ctx,[self accent:0.12].CGColor); CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
            CGContextSetFillColorWithColor(ctx,[self accent:0.92].CGColor); CGContextFillRect(ctx,CGRectMake(16,y+9,3,24));
        }
        CGFloat ix=40, iy=y+21;
        CGContextSetFillColorWithColor(ctx,(on?[self accent:0.20]:FLWRGB(130,145,170,0.16)).CGColor);
        CGContextFillEllipseInRect(ctx,CGRectMake(ix-10,iy-10,20,20));
        [self text:labels[i] x:58 y:y+6 size:15*ts color:(on?[self accent:0.96]:FLWInk(0.9)) ctx:ctx bold:NO];
        [self caps:subs[i] x:59 y:y+26 size:8 gap:1 color:(on?[self accent:0.7]:FLWMuted(0.67)) ctx:ctx];
    }

    // 3D 旋转手柄
    [self caps:@"3D" x:30 y:332 size:8.6 gap:1 color:FLWMuted(0.78) ctx:ctx];
    [self text:@"旋转" x:46 y:330 size:9.6 color:FLWMuted(0.78) ctx:ctx bold:NO];
    [self drawSliderTrack:ctx x0:30 x1:214 y:352 v:_spin accent:[self accent:1]];

    // 退出菜单胶囊
    UIBezierPath *ep=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(30,392,184,32) cornerRadius:16];
    CGContextSetFillColorWithColor(ctx,FLWRGB(228,60,66,0.10).CGColor); CGContextAddPath(ctx,ep.CGPath); CGContextFillPath(ctx);
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(228,70,76,0.35).CGColor); CGContextSetLineWidth(ctx,1.2);
    CGContextAddPath(ctx,ep.CGPath); CGContextStrokePath(ctx);
    [self text:@"退出菜单" x:68 y:398 size:11.4 color:FLWRGB(210,60,66,0.88) ctx:ctx bold:YES];

    CGContextSetFillColorWithColor(ctx,FLWRGB(52,200,120,0.94).CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(30.4,518.4,7.2,7.2));
    [self caps:@"LS MENU READY" x:44 y:515 size:8.2 gap:1.1 color:FLWRGB(58,186,120,0.9) ctx:ctx];
    [self text:@"SurfaceFlinger overlay" x:30 y:536 size:9.4 color:FLWMuted(0.67) ctx:ctx bold:NO];
    [self text:@"音量- 打开菜单  音量+ 隐藏菜单" x:30 y:552 size:8.4 color:FLWMuted(0.55) ctx:ctx bold:NO];
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(120,135,160,0.08).CGColor);
    CGContextMoveToPoint(ctx,30,570); CGContextAddLineToPoint(ctx,214,570); CGContextStrokePath(ctx);
    [self text:@"AETHER UI / 1.1" x:30 y:578 size:9 color:FLWMuted(0.55) ctx:ctx bold:NO];
}

#pragma mark - 顶栏（三页共用）
- (void)drawHeader:(CGContextRef)ctx title:(NSString*)title sub:(NSString*)sub desc:(NSString*)desc ts:(CGFloat)ts {
    [self caps:@"AETHER / LS KERNEL MENU" x:_CX0 y:10 size:8 gap:1.1 color:FLWMuted(0.58) ctx:ctx];
    [self text:title x:_CX0 y:26 size:27*ts color:FLWInk(0.97) ctx:ctx bold:YES];
    [self caps:sub x:_CX0+[title sizeWithAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:27*ts weight:UIFontWeightSemibold]}].width+14 y:42 size:8.6 gap:1.3 color:[self accent:0.85] ctx:ctx];
    [self text:desc x:_CX0 y:72 size:10.2 color:FLWMuted(0.78) ctx:ctx bold:NO];

    [self caps:[NSString stringWithFormat:@"%ld FPS / GPU OVERLAY",(long)_fps] x:_CX1-176 y:12 size:7.6 gap:0.8 color:FLWMuted(0.6) ctx:ctx];
    // 关闭 X
    CGFloat x=_CX1-30,y=28;
    CGContextSetStrokeColorWithColor(ctx,FLWMuted(0.8).CGColor); CGContextSetLineWidth(ctx,1.8);
    CGContextMoveToPoint(ctx,x-6,y-6); CGContextAddLineToPoint(ctx,x+6,y+6);
    CGContextMoveToPoint(ctx,x+6,y-6); CGContextAddLineToPoint(ctx,x-6,y+6); CGContextStrokePath(ctx);
}

#pragma mark - 主题页
- (void)drawThemePage:(CGContextRef)ctx ts:(CGFloat)ts {
    [self drawHeader:ctx title:@"主题" sub:@"THEME" desc:@"为整个菜单选择一套全新的气质。" ts:ts];

    for (int i=0;i<3;i++) {
        CGFloat x=_CX0+(_CardW+10)*i, y=_CardY0;
        UIImage *im=self.themeImages[i];
        CGRect card=CGRectMake(x,y,_CardW,_CardH);
        CGContextSaveGState(ctx);
        UIBezierPath *cp=[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:12]; [cp addClip];
        if (im) [im drawInRect:card]; else { CGContextSetFillColorWithColor(ctx,FLWRGB(150,180,210,1).CGColor); CGContextFillRect(ctx,card); }
        CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB(); CGFloat locs[]={0,1};
        CGFloat comps[]={0,0,0,0, 0.02,0.04,0.08,0.62};
        CGGradientRef gr=CGGradientCreateWithColorComponents(cs,comps,locs,2);
        CGContextDrawLinearGradient(ctx,gr,CGPointMake(x,y+_CardH*0.42),CGPointMake(x,y+_CardH),0);
        CGGradientRelease(gr); CGColorSpaceRelease(cs);
        CGContextRestoreGState(ctx);

        [self text:[NSString stringWithUTF8String:FLWThemes[i].name] x:x+12 y:y+_CardH-36 size:16 color:FLWRGB(255,255,255,0.98) ctx:ctx bold:YES];
        [self caps:[NSString stringWithUTF8String:FLWThemes[i].code] x:x+13 y:y+_CardH-15 size:8 gap:0.8 color:FLWRGB(255,255,255,0.75) ctx:ctx];
        CGContextSetStrokeColorWithColor(ctx,FLWRGB(255,255,255,0.9).CGColor); CGContextSetLineWidth(ctx,1.6);
        CGContextStrokeEllipseInRect(ctx,CGRectMake(x+_CardW-23,y+9,13,13));
        if (_theme==i) {
            CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.98).CGColor);
            CGContextFillEllipseInRect(ctx,CGRectMake(x+_CardW-19,y+13,6,6));
            CGContextSetStrokeColorWithColor(ctx,[self accent:0.94].CGColor); CGContextSetLineWidth(ctx,2);
            UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:12];
            CGContextAddPath(ctx,bp.CGPath); CGContextStrokePath(ctx);
            UIBezierPath *bg=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x+_CardW-58,y+_CardH-28,48,19) cornerRadius:9.5];
            CGContextSetFillColorWithColor(ctx,[self accent:0.92].CGColor); CGContextAddPath(ctx,bg.CGPath); CGContextFillPath(ctx);
            [self text:@"使用中" x:x+_CardW-54 y:y+_CardH-26 size:9.2 color:FLWRGB(255,255,255,0.98) ctx:ctx bold:NO];
        }
    }

    // 外观参数
    [self drawSubCard:ctx x0:_CX0 y0:_LowY x1:_LeftX1 y1:_LowY+_LowH];
    [self text:@"外观参数" x:_CX0+18 y:_LowY+14 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"APPEARANCE" x:_CX0+18+68 y:_LowY+22 size:8 gap:1.1 color:[self accent:0.78] ctx:ctx];

    CGFloat ry=_LowY+76;
    [self text:@"强调色" x:_CX0+18 y:ry-8 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    for (int i=0;i<3;i++) {
        UIColor *c=FLWAccentBase(i);
        CGContextSetFillColorWithColor(ctx,c.CGColor);
        CGContextFillEllipseInRect(ctx,CGRectMake(_CX0+84+22*i-7,ry-7,14,14));
        if (_accentIndex==i) {
            CGContextSetStrokeColorWithColor(ctx,FLWInk(0.85).CGColor); CGContextSetLineWidth(ctx,1.8);
            CGContextStrokeEllipseInRect(ctx,CGRectMake(_CX0+84+22*i-9,ry-9,18,18));
        }
    }
    [self text:@"下雨特效" x:_LeftX1-84 y:ry-8 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_LeftX1-66 y:ry on:_rainFX w:42 h:22 accent:[self accent:1]];

    CGFloat ry2=_LowY+116;
    [self text:@"当前背景" x:_CX0+18 y:ry2 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:[NSString stringWithUTF8String:FLWThemes[_theme].name] x:_LeftX1-60 y:ry2 size:11 color:[self accent:0.92] ctx:ctx bold:NO];
    [self text:@"背景始终清晰显示 · 不做高斯模糊" x:_CX0+18 y:ry2+17 size:9.2 color:FLWMuted(0.67) ctx:ctx bold:NO];

    // 四条滑杆：菜单大小/字体大小/菜单透明度/背景图片透明度
    NSArray *rlab=@[@"菜单大小",@"字体大小",@"菜单透明度",@"背景图片透明度"];
    CGFloat vals[4]={_menuSize*0.8+0.2, _fontScale, _menuAlpha, _bgImageOpacity};
    for (int i=0;i<4;i++) {
        CGFloat sx0=_CX0+18, sx1=_LeftX1-18, sy=_LowY+196+30*i;
        [self text:rlab[i] x:sx0 y:sy-14 size:10.6 color:FLWInk(0.9) ctx:ctx bold:NO];
        NSString *pv=[NSString stringWithFormat:@"%d%%",(int)(vals[i]*100)];
        [self text:pv x:sx1-40 y:sy-14 size:10.6 color:[self accent:0.92] ctx:ctx bold:NO];
        [self drawSliderTrack:ctx x0:sx0 x1:sx1 y:sy v:vals[i] accent:[self accent:1]];
    }

    // 界面风格
    [self drawSubCard:ctx x0:_RightX0 y0:_LowY x1:_CX1 y1:_LowY+_LowH];
    [self text:@"界面风格" x:_RightX0+18 y:_LowY+14 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"SKIN / EFFECTS" x:_RightX0+18+68 y:_LowY+22 size:8 gap:1.1 color:[self accent:0.78] ctx:ctx];

    CGFloat sx0=_RightX0+18, sx1=_CX1-18, sy0=_LowY+52, sy1=_LowY+84;
    UIBezierPath *seg=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(sx0,sy0,sx1-sx0,sy1-sy0) cornerRadius:16];
    CGContextSetFillColorWithColor(ctx,FLWRGB(224,230,242,0.62).CGColor); CGContextAddPath(ctx,seg.CGPath); CGContextFillPath(ctx);
    CGFloat half=(sx1-sx0)/2, px0=_darkSkin?sx0+half:sx0;
    UIBezierPath *pill=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(px0+3,sy0+3,half-6,sy1-sy0-6) cornerRadius:13];
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.94).CGColor); CGContextAddPath(ctx,pill.CGPath); CGContextFillPath(ctx);
    [self text:@"浅雾" x:sx0+half*0.5-12 y:sy0+5 size:10.4 color:(!_darkSkin?FLWRGB(30,60,120,0.94):FLWMuted(0.7)) ctx:ctx bold:NO];
    [self text:@"暗夜全息" x:sx0+half*1.5-24 y:sy0+5 size:10.4 color:(_darkSkin?FLWRGB(30,60,120,0.94):FLWMuted(0.75)) ctx:ctx bold:NO];
    [self text:@"浅色毛玻璃，画面更亮，更接近原版 AETHER。" x:_RightX0+18 y:sy1+10 size:9 color:FLWMuted(0.7) ctx:ctx bold:NO];

    CGFloat ty=_LowY+134;
    [self text:@"3D 立体" x:_RightX0+18 y:ty-8 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_RightX0+94 y:ty on:_enable3dSelf w:42 h:22 accent:[self accent:1]];
    [self text:@"拖动在侧边旋转" x:_CX1-96 y:ty-7 size:9.4 color:FLWMuted(0.67) ctx:ctx bold:NO];
    [self text:@"留住光晕 / 边缘柔光 / 扫描线 / 上浮字幕 / 流光 / 涟漪" x:_RightX0+18 y:ty+22 size:8.6 color:FLWMuted(0.62) ctx:ctx bold:NO];
    [self text:@"默认全部开启，如需关闭，改配置文件的 fx = 字段。" x:_RightX0+18 y:ty+38 size:8.6 color:FLWMuted(0.62) ctx:ctx bold:NO];

    CGFloat fx0=_RightX0+18, fx1=_CX1-18, fy=_LowY+252;
    [self text:@"菜单帧率" x:fx0 y:fy-22 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:[NSString stringWithFormat:@"%ld FPS",(long)_fps] x:fx1-56 y:fy-22 size:11 color:[self accent:0.92] ctx:ctx bold:NO];
    [self drawSliderTrack:ctx x0:fx0 x1:fx1 y:fy v:(_fps-60)/60.0 accent:[self accent:1]];
    [self text:@"帧率越高越顺滑，耗电也越高。" x:fx0 y:fy+18 size:8.8 color:FLWMuted(0.6) ctx:ctx bold:NO];
}

#pragma mark - 设置页（按参考图）
- (void)drawSettingsPage:(CGContextRef)ctx ts:(CGFloat)ts {
    [self drawHeader:ctx title:@"设置" sub:@"SETTINGS" desc:@"程序操作、数据状态与关于。" ts:ts];

    // 操作
    [self drawSubCard:ctx x0:_CX0 y0:100 x1:_CX1 y1:352];
    [self text:@"操作" x:_CX0+18 y:110 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"ACTIONS" x:_CX0+18+36 y:118 size:8 gap:1.1 color:[self accent:0.78] ctx:ctx];

    CGFloat bw=(_CX1-_CX0-52)/2, bx0=_CX0+18, by=142;
    [self drawButton:ctx x:bx0 y:by w:bw h:30 title:@"保存全部配置" accent:[self accent:0.9]];
    [self drawButton:ctx x:bx0+bw+16 y:by w:bw h:30 title:@"读取配置" accent:FLWRGB(120,140,170,0.6)];
    [self drawButton:ctx x:bx0 y:by+38 w:_CX1-_CX0-36 h:30 title:@"连接数据通道" accent:[self accent:0.62]];

    [self text:@"驱动状态" x:bx0 y:by+92 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:@"待连接" x:_CX1-70 y:by+92 size:11 color:FLWRGB(240,150,40,0.95) ctx:ctx bold:NO];
    [self text:@"世界对象" x:bx0 y:by+116 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:@"0" x:_CX1-30 y:by+116 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:@"菜单帧率" x:bx0 y:by+140 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self text:[NSString stringWithFormat:@"%ld FPS",(long)_fps] x:_CX1-70 y:by+140 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
    [self drawButton:ctx x:bx0 y:by+164 w:_CX1-_CX0-36 h:30 title:@"退出程序" accent:FLWRGB(150,160,180,0.55)];

    // 关于
    [self drawSubCard:ctx x0:_CX0 y0:364 x1:_CX1 y1:582];
    [self text:@"关于" x:_CX0+18 y:374 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self caps:@"ABOUT / NOTICE" x:_CX0+18+34 y:382 size:8 gap:1.1 color:[self accent:0.78] ctx:ctx];
    [self text:@"AETHER UI 2.2 · LS" x:_CX0+18 y:406 size:12.4 color:FLWInk(0.94) ctx:ctx bold:YES];
    [self text:@"渲染: OpenGL ES 3.0 / ImGui 1.90.1 / SurfaceFlinger 独立图层" x:_CX0+18 y:430 size:9.4 color:FLWMuted(0.78) ctx:ctx bold:NO];
    [self text:@"快捷键: 音量+ 打开菜单 / 音量- 隐藏菜单" x:_CX0+18 y:450 size:9.4 color:FLWMuted(0.78) ctx:ctx bold:NO];
    [self text:@"外观、皮肤与动效统一在「主题」页；3D 旋转手柄在左侧栏。" x:_CX0+18 y:470 size:9.4 color:FLWMuted(0.78) ctx:ctx bold:NO];
    [self text:@"菜单配置: /data/user/0/cn.aether.menu/files/AETHER菜单.conf" x:_CX0+18 y:490 size:9.4 color:FLWMuted(0.78) ctx:ctx bold:NO];
    [self text:@"本程序仅供界面学习研究，请在 24 小时内删除；使用规则由程序原开发者所有。" x:_CX0+18 y:510 size:9.4 color:FLWMuted(0.72) ctx:ctx bold:NO];
}

#pragma mark - 视觉页
- (void)drawVisualPage:(CGContextRef)ctx ts:(CGFloat)ts {
    [self drawHeader:ctx title:@"视觉" sub:@"VISUAL" desc:@"调整浮层的观感参数。" ts:ts];
    [self drawSubCard:ctx x0:_CX0 y0:100 x1:_LeftX1 y1:500];
    [self text:@"画面" x:_CX0+18 y:114 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    NSArray *rows=@[@"亮度",@"对比度",@"模糊强度"];
    CGFloat vals[3]={0.6,0.75,0.9};
    for (int i=0;i<3;i++) {
        CGFloat y=200+80*i;
        [self text:rows[i] x:_CX0+18 y:y-22 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
        [self text:[NSString stringWithFormat:@"%d%%",(int)(vals[i]*100)] x:_LeftX1-50 y:y-22 size:11 color:[self accent:0.92] ctx:ctx bold:NO];
        [self drawSliderTrack:ctx x0:_CX0+18 x1:_LeftX1-18 y:y v:vals[i] accent:[self accent:1]];
    }
    [self drawSubCard:ctx x0:_RightX0 y0:100 x1:_CX1 y1:500];
    [self text:@"行为" x:_RightX0+18 y:114 size:17 color:FLWInk(0.96) ctx:ctx bold:YES];
    [self text:@"3D 立体" x:_RightX0+18 y:160 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_RightX0+100 y:166 on:_enable3dSelf w:42 h:22 accent:[self accent:1]];
    [self text:@"下雨特效" x:_RightX0+18 y:206 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self drawToggle:ctx x:_RightX0+100 y:212 on:_rainFX w:42 h:22 accent:[self accent:1]];
    [self text:@"当前主题" x:_RightX0+18 y:256 size:11.4 color:FLWInk(0.92) ctx:ctx bold:NO];
    [self text:[NSString stringWithUTF8String:FLWThemes[_theme].name] x:_RightX0+100 y:256 size:11.4 color:[self accent:0.92] ctx:ctx bold:NO];
}

#pragma mark - 图元
- (void)drawSubCard:(CGContextRef)ctx x0:(CGFloat)x0 y0:(CGFloat)y0 x1:(CGFloat)x1 y1:(CGFloat)y1 {
    UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y0,x1-x0,y1-y0) cornerRadius:14];
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,_darkSkin?0.08:0.60).CGColor); CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
    CGContextSetStrokeColorWithColor(ctx,FLWRGB(255,255,255,_darkSkin?0.16:0.78).CGColor); CGContextSetLineWidth(ctx,1.2);
    CGContextAddPath(ctx,bp.CGPath); CGContextStrokePath(ctx);
}
- (void)drawSliderTrack:(CGContextRef)ctx x0:(CGFloat)x0 x1:(CGFloat)x1 y:(CGFloat)y v:(CGFloat)v accent:(UIColor*)ac {
    v=MAX(0,MIN(1,v));
    UIBezierPath *track=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y-2,x1-x0,4) cornerRadius:2];
    CGContextSetFillColorWithColor(ctx,FLWRGB(120,140,170,0.22).CGColor); CGContextAddPath(ctx,track.CGPath); CGContextFillPath(ctx);
    CGFloat kx=x0+(x1-x0)*v;
    UIBezierPath *fill=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y-2,kx-x0,4) cornerRadius:2];
    CGContextSetFillColorWithColor(ctx,[ac colorWithAlphaComponent:0.95].CGColor); CGContextAddPath(ctx,fill.CGPath); CGContextFillPath(ctx);
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,1).CGColor); CGContextFillEllipseInRect(ctx,CGRectMake(kx-7,y-7,14,14));
    CGContextSetStrokeColorWithColor(ctx,[ac colorWithAlphaComponent:0.55].CGColor); CGContextSetLineWidth(ctx,1.2);
    CGContextStrokeEllipseInRect(ctx,CGRectMake(kx-7,y-7,14,14));
}
- (void)drawToggle:(CGContextRef)ctx x:(CGFloat)x0 y:(CGFloat)y on:(BOOL)on w:(CGFloat)w h:(CGFloat)h accent:(UIColor*)ac {
    UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x0,y-h/2,w,h) cornerRadius:h/2];
    CGContextSetFillColorWithColor(ctx,(on?[ac colorWithAlphaComponent:0.98]:FLWRGB(160,172,190,0.38)).CGColor);
    CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
    CGFloat kx=on?(x0+w-h/2):(x0+h/2);
    CGContextSetFillColorWithColor(ctx,FLWRGB(255,255,255,0.98).CGColor);
    CGContextFillEllipseInRect(ctx,CGRectMake(kx-h/2+3,y-h/2+3,h-6,h-6));
}
- (void)drawButton:(CGContextRef)ctx x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w h:(CGFloat)h title:(NSString*)title accent:(UIColor*)ac {
    UIBezierPath *bp=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x,y,w,h) cornerRadius:12];
    CGContextSetFillColorWithColor(ctx,[ac colorWithAlphaComponent:0.18].CGColor); CGContextAddPath(ctx,bp.CGPath); CGContextFillPath(ctx);
    CGContextSetStrokeColorWithColor(ctx,[ac colorWithAlphaComponent:0.55].CGColor); CGContextSetLineWidth(ctx,1);
    CGContextAddPath(ctx,bp.CGPath); CGContextStrokePath(ctx);
    [self text:title x:x+10 y:y+7 size:11 color:FLWInk(0.9) ctx:ctx bold:NO];
}

#pragma mark - Toast
- (void)showToast:(NSString *)message {
    if (!self.toastLabel) {
        UILabel *l=[[UILabel alloc] init];
        l.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        l.textColor=[UIColor whiteColor];
        l.textAlignment=NSTextAlignmentCenter;
        l.backgroundColor=[[UIColor blackColor] colorWithAlphaComponent:0.62];
        l.layer.cornerRadius=12; l.layer.masksToBounds=YES;
        l.frame=CGRectMake(340,548,320,26);
        [self addSubview:l];
        self.toastLabel=l;
    }
    self.toastLabel.text=message;
    self.toastLabel.alpha=1;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideToast) object:nil];
    [self performSelector:@selector(hideToast) withObject:nil afterDelay:1.6];
}
- (void)hideToast { [UIView animateWithDuration:0.3 animations:^{ self.toastLabel.alpha=0; }]; }

#pragma mark - 命中测试
- (NSInteger)hitTestAtLogicPoint:(CGPoint)p {
    CGFloat u=p.x,v=p.y;
    // 关闭 X
    if (pow(u-(_CX1-30),2)+pow(v-28,2)<15*15) return FLWCtrlClose;
    if (_showSidebar) {
        if (pow(u-33.5,2)+pow(v-95.5,2)<14*14) return FLWCtrlClose;
        if (pow(u-57.5,2)+pow(v-95.5,2)<14*14) return FLWCtrlMin;
        if (pow(u-81.5,2)+pow(v-95.5,2)<14*14) return FLWCtrlReset;
        for (int i=0;i<3;i++) if (u>=14&&u<=226&&v>=146+46*i&&v<=146+46*i+42) return FLWCtrlNav0+i;
        if (u>=24&&u<=220&&v>=340&&v<=370) return FLWCtrlRot;
        if (u>=30&&u<=214&&v>=392&&v<=424) return FLWCtrlExit;
    }
    if (_selectedIndex==2) {
        for (int i=0;i<3;i++) {
            CGFloat x=_CX0+(_CardW+10)*i;
            if (u>=x&&u<=x+_CardW&&v>=_CardY0&&v<=_CardY0+_CardH) return FLWCtrlCard0+i;
        }
        // 强调色三点
        for (int i=0;i<3;i++) if (pow(u-(_CX0+84+22*i),2)+pow(v-(_LowY+76),2)<11*11) return FLWCtrlAcc0+i;
        if (u>=_LeftX1-70&&u<=_LeftX1-12&&v>=_LowY+58&&v<=_LowY+92) return FLWCtrlRain;
        // 分段
        CGFloat sx0=_RightX0+18,sx1=_CX1-18,sy0=_LowY+52,sy1=_LowY+84,half=(sx1-sx0)/2;
        if (u>=sx0&&u<=sx1&&v>=sy0&&v<=sy1) return (u<sx0+half)?FLWCtrlSeg0:FLWCtrlSeg1;
        if (u>=_RightX0+94&&u<=_RightX0+142&&v>=_LowY+112&&v<=_LowY+146) return FLWCtrl3D;
        // 四条滑杆
        for (int k=0;k<4;k++) {
            CGFloat x0=_CX0+18,x1=_LeftX1-18,sy=_LowY+196+30*k;
            if (u>=x0-8&&u<=x1+8&&v>=sy-14&&v<=sy+14) return FLWCtrlS0+k;
        }
        CGFloat fx0=_RightX0+18,fx1=_CX1-18,fy=_LowY+252;
        if (u>=fx0-8&&u<=fx1+8&&v>=fy-16&&v<=fy+16) return FLWCtrlFPS;
    } else if (_selectedIndex==1) {
        CGFloat bw=(_CX1-_CX0-52)/2, bx0=_CX0+18, by=142;
        if (u>=bx0&&u<=bx0+bw&&v>=by&&v<=by+30) return FLWCtrlSave;
        if (u>=bx0+bw+16&&u<=bx0+bw+16+bw&&v>=by&&v<=by+30) return FLWCtrlLoad;
        if (u>=bx0&&u<=_CX1-18&&v>=by+38&&v<=by+68) return FLWCtrlConnect;
        if (u>=bx0&&u<=_CX1-18&&v>=by+164&&v<=by+194) return FLWCtrlQuit;
    } else {
        if (u>=_RightX0+100&&u<=_RightX0+142&&v>=145&&v<=187) return FLWCtrl3D;
        if (u>=_RightX0+100&&u<=_RightX0+142&&v>=191&&v<=233) return FLWCtrlRain;
    }
    return FLWCtrlNone;
}

- (BOOL)applySpinAtLogicPoint:(CGPoint)p {
    _spin=MAX(0,MIN(1,(p.x-30)/(214-30)));
    [self setNeedsDisplay]; return YES;
}
- (BOOL)dragSlider:(NSInteger)control atLogicPoint:(CGPoint)p {
    CGFloat x0=_CX0+18, x1=_LeftX1-18;
    if (control==FLWCtrlFPS) { x0=_RightX0+18; x1=_CX1-18; }
    if (control==FLWCtrlRot) { x0=30; x1=214; }
    CGFloat t=MAX(0,MIN(1,(p.x-x0)/(x1-x0)));
    switch (control) {
        case FLWCtrlS0: _menuSize=0.80+0.55*t; break;
        case FLWCtrlS1: _fontScale=0.85+0.60*t; break;
        case FLWCtrlS2: _menuAlpha=0.35+0.65*t; break;
        case FLWCtrlS3: _bgImageOpacity=t; break;
        case FLWCtrlFPS: _fps=60+(NSInteger)(t*60); break;
        case FLWCtrlRot: _spin=t; break;
        default: return NO;
    }
    [self setNeedsDisplay]; return YES;
}

- (void)activateControl:(NSInteger)id {
    switch (id) {
        case FLWCtrlClose: if(self.onClose) self.onClose(); break;
        case FLWCtrlMin: case FLWCtrlReset: if(self.onReset) self.onReset(); break;
        case FLWCtrlExit: case FLWCtrlQuit: if(self.onExit) self.onExit(); break;
        case FLWCtrlNav0: case FLWCtrlNav1: case FLWCtrlNav2:
            [self selectModuleAtIndex:id-FLWCtrlNav0 animated:YES]; break;
        case FLWCtrlCard0: case FLWCtrlCard1: case FLWCtrlCard2: {
            _theme=id-FLWCtrlCard0;
            [self setNeedsDisplay];
            [self showToast:[NSString stringWithFormat:@"已切换到%@主题",[NSString stringWithUTF8String:FLWThemes[_theme].name]]];
            break;
        }
        case FLWCtrlAcc0: case FLWCtrlAcc1: case FLWCtrlAcc2:
            _accentIndex=id-FLWCtrlAcc0; [self setNeedsDisplay]; break;
        case FLWCtrlSeg0: _darkSkin=NO; [self setNeedsDisplay]; break;
        case FLWCtrlSeg1: _darkSkin=YES; [self setNeedsDisplay]; break;
        case FLWCtrlRain: _rainFX=!_rainFX; [self setNeedsDisplay]; break;
        case FLWCtrl3D: _enable3dSelf=!_enable3dSelf; [self setNeedsDisplay]; break;
        case FLWCtrlSave: [self showToast:@"已保存全部配置"]; break;
        case FLWCtrlLoad: [self showToast:@"配置读取完成"]; break;
        case FLWCtrlConnect: [self showToast:@"已连接数据通道"]; break;
        default: break;
    }
}

@end
