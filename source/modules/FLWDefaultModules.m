//
//  FLWDefaultModules.m
//  3D Float for iOS
//

#import "FLWDefaultModules.h"
#import "FLWGlass.h"
#import "FLWGlassSlider.h"

#pragma mark - 小工具

static UIColor *FLWInk(void) { return [UIColor colorWithRed:0.11 green:0.13 blue:0.19 alpha:1.0]; }
static UIColor *FLWMuted(void) { return [UIColor colorWithRed:0.44 green:0.49 blue:0.57 alpha:1.0]; }
static UIColor *FLWAccent(void) { return [UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:1.0]; }

static UIImage *FLWTemplateImage(NSString *name) {
    UIImage *img = [UIImage imageNamed:name];
    if (img) return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    // 无资源时用系统符号兜底（iOS 13+）
    if (@available(iOS 13.0, *)) {
        NSString *sym = @"circle";
        if ([name isEqualToString:@"visual"]) sym = @"eye";
        else if ([name isEqualToString:@"settings"]) sym = @"gearshape";
        else if ([name isEqualToString:@"theme"]) sym = @"paintbrush";
        UIImage *s = [UIImage systemImageNamed:sym];
        if (s) return [s imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    return [UIImage new];
}

#pragma mark - 通用卡片

static UIView *FLWCard(void) {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.62];
    card.layer.cornerRadius = 14.0;
    card.layer.borderWidth = 0.6;
    card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.85].CGColor;
    return card;
}

static UILabel *FLWLabel(NSString *text, CGFloat size, UIColor *color, BOOL bold) {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = bold ? [UIFont systemFontOfSize:size weight:UIFontWeightSemibold]
                  : [UIFont systemFontOfSize:size];
    l.textColor = color;
    return l;
}

#pragma mark - 视觉模块

@implementation FLWVisualModule {
    UIView *_view;
}

- (NSString *)title { return @"视觉"; }
- (NSString *)subtitle { return @"VISUAL"; }
- (UIImage *)icon { return FLWTemplateImage(@"visual"); }
- (UIView *)contentView {
    if (!_view) {
        _view = [[UIView alloc] init];
        [_view addSubview:FLWCard()]; // 占位，真实布局见 layout 方法（下方分类处理）
    }
    return _view;
}
@end

#pragma mark - 设置模块

@implementation FLWSettingsModule {
    UIView *_view;
}
- (NSString *)title { return @"设置"; }
- (NSString *)subtitle { return @"SETTINGS"; }
- (UIImage *)icon { return FLWTemplateImage(@"settings"); }
- (UIView *)contentView {
    if (!_view) {
        _view = [[UIView alloc] init];
    }
    return _view;
}
@end

#pragma mark - 主题模块

@implementation FLWThemeModule {
    UIView *_view;
    NSArray<UIView *> *_cards;
}
- (instancetype)init {
    self = [super init];
    if (self) { _themeIndex = 0; }
    return self;
}
- (NSString *)title { return @"主题"; }
- (NSString *)subtitle { return @"THEME"; }
- (UIImage *)icon { return FLWTemplateImage(@"theme"); }
- (UIView *)contentView {
    if (!_view) {
        _view = [[UIView alloc] init];

        UILabel *h = FLWLabel(@"主题", 27, FLWInk(), YES);
        h.frame = CGRectMake(16, 10, 200, 34);
        [_view addSubview:h];

        UILabel *sub = FLWLabel(@"THEME  ·  为整个菜单选择一套全新的气质", 11, FLWMuted(), NO);
        sub.frame = CGRectMake(16, 44, 420, 20);
        [_view addSubview:sub];

        NSArray *names = @[@"晴绿", @"薄雾", @"樱白"];
        NSArray *codes = @[@"SUNLIT", @"MIST", @"SAKURA"];
        NSArray *colors = @[
            [UIColor colorWithRed:0.30 green:0.72 blue:0.48 alpha:1.0],
            [UIColor colorWithRed:0.52 green:0.62 blue:0.78 alpha:1.0],
            [UIColor colorWithRed:0.92 green:0.68 blue:0.74 alpha:1.0]
        ];

        NSMutableArray *cards = [NSMutableArray array];
        CGFloat cardW = 150.0, cardH = 96.0, gap = 10.0, y = 74.0;
        for (int i = 0; i < 3; i++) {
            UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16 + (cardW + gap) * i, y, cardW, cardH)];
            card.layer.cornerRadius = 12;
            card.layer.masksToBounds = YES;
            CAGradientLayer *g = [CAGradientLayer layer];
            g.frame = card.bounds;
            UIColor *c = colors[i];
            g.colors = @[(__bridge id)[c colorWithAlphaComponent:0.95].CGColor,
                         (__bridge id)[c colorWithAlphaComponent:0.55].CGColor];
            [card.layer insertSublayer:g atIndex:0];

            UILabel *nm = FLWLabel(names[i], 15, [UIColor whiteColor], YES);
            nm.frame = CGRectMake(10, cardH - 34, cardW - 20, 20);
            [card addSubview:nm];
            UILabel *cd = FLWLabel(codes[i], 9, [[UIColor whiteColor] colorWithAlphaComponent:0.85], NO);
            cd.frame = CGRectMake(10, cardH - 16, cardW - 20, 14);
            [card addSubview:cd];

            UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(cardW - 22, 10, 12, 12)];
            dot.layer.cornerRadius = 6;
            dot.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.9];
            dot.tag = 100 + i;
            [card addSubview:dot];

            [_view addSubview:card];
            [cards addObject:card];
        }
        _cards = cards;

        // 外观参数区（液态玻璃滑块）
        UIView *panel = FLWCard();
        panel.frame = CGRectMake(16, y + cardH + 16, 470, 174);
        [_view addSubview:panel];
        NSArray *labels = @[@"菜单大小", @"字体大小", @"菜单透明度"];
        for (int i = 0; i < 3; i++) {
            FLWGlassSlider *s = [[FLWGlassSlider alloc] initWithFrame:CGRectMake(16, 30 + i * 48, 438, 40)];
            s.title = labels[i];
            s.valueText = @"100%";
            s.value = 0.7 + i * 0.05;
            [s setValue:s.value animated:NO];
            [panel addSubview:s];
        }
    }
    return _view;
}
@end
