//
//  FLWPanelView.m
//  3D Float for iOS
//

#import "FLWPanelView.h"
#import "FLWGlass.h"
#import "FLWGlassSlider.h"
#import "FLWDefaultModules.h"

// 前置声明（C 静态函数必须先声明后使用）
static UIColor *FLWInkColor(void);
static UIColor *FLWMutedColor(void);
static UIColor *FLWAccentColor(void);

@interface FLWPanelView ()

@property (nonatomic, strong) UIView *sidebar;
@property (nonatomic, strong) UIView *contentArea;
@property (nonatomic, strong) UIView *tabBar;
@property (nonatomic, strong) UIVisualEffectView *tabGlass;
@property (nonatomic, strong) NSMutableArray<UIView *> *tabItems;
@property (nonatomic, strong) FLWGlassSlider *spinSlider;
@property (nonatomic, strong) NSArray<UILabel *> *navLabels;

@end

@implementation FLWPanelView {
    CGFloat _sideW;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _sideW = 168.0;
        _menuSize = 1.0;
        _fontScale = 1.0;
        _alpha = 1.0;
        _baseAlpha = 1.0;
        _lightGlass = YES;
        _spin = 0.35;
        [self buildUI];
        [self installDefaultModules];
    }
    return self;
}

#pragma mark - 构建

- (void)buildUI {
    self.backgroundColor = [UIColor clearColor];
    self.layer.cornerRadius = 22.0;
    self.layer.masksToBounds = YES;

    // 面板底层玻璃（iOS 26 原生液态玻璃 / 低版本 systemMaterial）
    UIVisualEffectView *bgGlass = FLWGlassEffectView(FLWGlassStyleRegular, NO, nil);
    bgGlass.frame = self.bounds;
    bgGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self insertSubview:bgGlass atIndex:0];
    FLWApplyGlassHighlight(self, 22.0);

    // 侧栏
    _sidebar = [[UIView alloc] init];
    _sidebar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.28];
    [self addSubview:_sidebar];

    // 内容区
    _contentArea = [[UIView alloc] init];
    [self addSubview:_contentArea];

    [self buildSidebarContent];
    [self buildTabBar];
}

- (void)buildSidebarContent {
    // 头像占位圆 + 标题
    UIView *avatar = [[UIView alloc] initWithFrame:CGRectMake(18, 16, 38, 38)];
    avatar.layer.cornerRadius = 19;
    avatar.backgroundColor = [UIColor colorWithRed:0.30 green:0.72 blue:0.48 alpha:1.0];
    avatar.layer.borderWidth = 1.4;
    avatar.layer.borderColor = [UIColor whiteColor].CGColor;
    [_sidebar addSubview:avatar];

    UILabel *brand = [self label:@"AETHER" size:17 bold:YES];
    brand.frame = CGRectMake(64, 18, 100, 22);
    [_sidebar addSubview:brand];
    UILabel *brandSub = [self label:@"LS KERNEL EDITION" size:7 bold:NO];
    brandSub.frame = CGRectMake(64, 39, 100, 12);
    [_sidebar addSubview:brandSub];

    // 红黄绿三个圆点：收起 / 最小化 / 视角复位
    NSArray *dots = @[@[UIColor.redColor, @34], @[UIColor.yellowColor, @58], @[UIColor.greenColor, @82]];
    for (NSArray *d in dots) {
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake([d[1] floatValue], 64, 13, 13)];
        dot.layer.cornerRadius = 6.5;
        dot.backgroundColor = d[0];
        dot.tag = 200 + [d[1] integerValue];
        [_sidebar addSubview:dot];
    }

    // NAVIGATION 标题
    UILabel *navTitle = [self label:@"NAVIGATION" size:8 bold:NO];
    navTitle.frame = CGRectMake(14, 92, 140, 14);
    [_sidebar addSubview:navTitle];

    // 退出菜单胶囊
    UIView *exit = [[UIView alloc] init];
    exit.layer.cornerRadius = 14;
    exit.backgroundColor = [[UIColor colorWithRed:0.89 green:0.23 blue:0.26 alpha:1.0] colorWithAlphaComponent:0.18];
    exit.layer.borderWidth = 1.0;
    exit.layer.borderColor = [[UIColor colorWithRed:0.89 green:0.23 blue:0.26 alpha:1.0] colorWithAlphaComponent:0.5].CGColor;
    UILabel *exitL = [self label:@"退出菜单" size:11 bold:YES];
    exitL.textColor = [UIColor colorWithRed:0.82 green:0.23 blue:0.26 alpha:1.0];
    exitL.frame = CGRectMake(14, 0, 120, 28);
    exitL.tag = 300;
    [exit addSubview:exitL];
    exit.tag = 301;
    [_sidebar addSubview:exit];

    // 3D 旋转灵敏度滑杆
    FLWGlassSlider *spin = [[FLWGlassSlider alloc] init];
    spin.title = @"3D 旋转";
    spin.valueText = @"灵敏度";
    spin.value = _spin;
    [spin setValue:_spin animated:NO];
    spin.tag = 302;
    _spinSlider = spin;
    [_sidebar addSubview:spin];
}

- (void)buildTabBar {
    _tabBar = [[UIView alloc] init];
    _tabBar.backgroundColor = [UIColor clearColor];
    [self addSubview:_tabBar];

    // 底部 tab 用「玻璃容器」：iOS 26 上多个胶囊会融合成连续液态玻璃
    _tabGlass = FLWGlassContainerView();
    _tabGlass.layer.cornerRadius = 26.0;
    FLWApplyGlassHighlight(_tabBar, 26.0);
    [_tabBar addSubview:_tabGlass];

    _tabItems = [NSMutableArray array];
}

#pragma mark - 模块

- (void)installDefaultModules {
    self.modules = @[[FLWVisualModule new], [FLWSettingsModule new], [FLWThemeModule new]];
    [self rebuildTabs];
    [self selectModuleAtIndex:2]; // 默认主题页，与安卓版一致
}

- (void)registerModule:(id<FLWTabModule>)module {
    NSMutableArray *m = [self.modules mutableCopy] ?: [NSMutableArray array];
    [m addObject:module];
    self.modules = m;
    [self rebuildTabs];
}

- (void)rebuildTabs {
    for (UIView *v in _tabItems) [v removeFromSuperview];
    [_tabItems removeAllObjects];

    for (NSInteger i = 0; i < self.modules.count; i++) {
        id<FLWTabModule> mod = self.modules[i];
        UIView *item = [[UIView alloc] init];
        item.backgroundColor = [UIColor clearColor];
        item.tag = 400 + i;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tabTapped:)];
        [item addGestureRecognizer:tap];

        UIImageView *icon = [[UIImageView alloc] initWithImage:mod.icon];
        icon.tintColor = FLWAccentColor();
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.tag = 1;
        [item addSubview:icon];

        UILabel *label = [self label:mod.title size:9 bold:NO];
        label.textAlignment = NSTextAlignmentCenter;
        label.tag = 2;
        [item addSubview:label];

        [_tabGlass.contentView addSubview:item];
        [_tabItems addObject:item];
    }
    [self setNeedsLayout];
}

- (void)tabTapped:(UITapGestureRecognizer *)g {
    [self selectModuleAtIndex:g.view.tag - 400];
}

- (void)selectModuleAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.modules.count) return;
    id<FLWTabModule> old = (self.selectedIndex >= 0 && self.selectedIndex < (NSInteger)self.modules.count)
        ? self.modules[self.selectedIndex] : nil;
    if ([old respondsToSelector:@selector(moduleWillDisappear)]) [old moduleWillDisappear];

    _selectedIndex = index;
    id<FLWTabModule> mod = self.modules[index];
    if ([mod respondsToSelector:@selector(moduleWillAppear)]) [mod moduleWillAppear];

    for (UIView *v in _contentArea.subviews) [v removeFromSuperview];
    UIView *content = mod.contentView;
    content.frame = _contentArea.bounds;
    content.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_contentArea addSubview:content];

    if ([mod respondsToSelector:@selector(moduleDidAppear)]) [mod moduleDidAppear];
    [self updateTabSelectionUI];
}

- (void)updateTabSelectionUI {
    for (NSInteger i = 0; i < (NSInteger)_tabItems.count; i++) {
        UIView *item = _tabItems[i];
        BOOL on = (i == _selectedIndex);
        UIImageView *icon = [item viewWithTag:1];
        UILabel *label = [item viewWithTag:2];
        icon.tintColor = on ? FLWAccentColor() : FLWMutedColor();
        label.textColor = on ? FLWAccentColor() : FLWMutedColor();
        item.alpha = on ? 1.0 : 0.7;
    }
}

#pragma mark - 布局（横竖屏自适应）

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;

    _sidebar.frame = CGRectMake(0, 0, _sideW, h);
    _contentArea.frame = CGRectMake(_sideW + 8, 8, w - _sideW - 16, h - 74);

    // 侧栏内部
    for (NSArray *d in @[@[UIColor.redColor, @34], @[UIColor.yellowColor, @58], @[UIColor.greenColor, @82]]) {
        UIView *dot = [_sidebar viewWithTag:200 + [d[1] integerValue]];
        dot.frame = CGRectMake([d[1] floatValue], 64, 13, 13);
    }
    UIView *exit = [_sidebar viewWithTag:301];
    exit.frame = CGRectMake(14, h - 96, 140, 28);
    _spinSlider.frame = CGRectMake(14, h - 140, 140, 40);

    // 底部 tab：水平居中，等宽分布（模块数量可变，宽度自动均分）
    CGFloat tabW = MIN(w - 40, 320);
    CGFloat tabH = 52.0;
    CGFloat tabX = (w - tabW) * 0.5;
    CGFloat tabY = h - tabH - 10;
    _tabBar.frame = CGRectMake(tabX, tabY, tabW, tabH);
    _tabGlass.frame = _tabBar.bounds;
    FLWApplyGlassHighlight(_tabBar, 26.0);

    NSInteger n = MAX(1, (NSInteger)_tabItems.count);
    CGFloat itemW = tabW / n;
    for (NSInteger i = 0; i < (NSInteger)_tabItems.count; i++) {
        UIView *item = _tabItems[i];
        item.frame = CGRectMake(i * itemW, 0, itemW, tabH);
        UIImageView *icon = [item viewWithTag:1];
        UILabel *label = [item viewWithTag:2];
        icon.frame = CGRectMake(itemW * 0.5 - 11, 6, 22, 22);
        label.frame = CGRectMake(0, 31, itemW, 14);
    }

    for (UIView *v in _contentArea.subviews) {
        v.frame = _contentArea.bounds;
    }
}

#pragma mark - 工具

- (UILabel *)label:(NSString *)text size:(CGFloat)size bold:(BOOL)bold {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = bold ? [UIFont systemFontOfSize:size weight:UIFontWeightSemibold] : [UIFont systemFontOfSize:size];
    l.textColor = FLWInkColor();
    return l;
}

static UIColor *FLWInkColor(void) { return [UIColor colorWithRed:0.11 green:0.13 blue:0.19 alpha:1.0]; }
static UIColor *FLWMutedColor(void) { return [UIColor colorWithRed:0.44 green:0.49 blue:0.57 alpha:1.0]; }
static UIColor *FLWAccentColor(void) { return [UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:1.0]; }

@end
