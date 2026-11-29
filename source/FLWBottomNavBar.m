//
//  FLWBottomNavBar.m
//  3D Float for iOS (IPA 全屏版)
//
//  独立液态玻璃底部导航栏：容器 UIGlassContainerEffect + 三个 UIGlassEffect item。
//

#import "FLWBottomNavBar.h"
#import "FLWGlass.h"

@interface FLWBottomNavBar ()
@property (nonatomic, strong) UIVisualEffectView *container;
@property (nonatomic, strong) UIView *indicator;
@property (nonatomic, strong) NSMutableArray<UIView *> *items;
@property (nonatomic, strong) NSMutableArray<UIImageView *> *icons;
@property (nonatomic, strong) NSMutableArray<UILabel *> *labels;
@end

static UIColor *FLWNavAccent(CGFloat a){ return [UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:a]; }

@implementation FLWBottomNavBar {
    NSInteger _sel;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self=[super initWithFrame:frame];
    if (self) [self build];
    return self;
}
- (instancetype)init {
    self=[super initWithFrame:CGRectMake(0,0,420,64)];
    if (self) [self build];
    return self;
}

- (void)build {
    self.backgroundColor=[UIColor clearColor];
    self.layer.masksToBounds=NO;   // 保护玻璃
    _sel=2;

    // 容器：UIGlassContainerEffect 让相邻玻璃融合
    self.container=FLWGlassContainerView();
    self.container.frame=self.bounds;
    FLWApplyGlassHighlight(self.container, 26);
    [self addSubview:self.container];

    // 滑动指示胶囊（选中项高亮，带过渡动画）
    self.indicator=[[UIView alloc] initWithFrame:CGRectZero];
    self.indicator.backgroundColor=[UIColor colorWithWhite:1.0 alpha:0.42];
    self.indicator.layer.cornerRadius=20;
    self.indicator.layer.masksToBounds=YES;
    [self.container.contentView insertSubview:self.indicator atIndex:0];

    self.items=[NSMutableArray array];
    self.icons=[NSMutableArray array];
    self.labels=[NSMutableArray array];

    NSArray *titles=@[@"视觉",@"设置",@"主题"];
    NSArray *subs=@[@"VISUAL",@"SETTINGS",@"THEME"];
    NSArray *syms=@[@"eye",@"gearshape",@"paintbrush"];
    for (int i=0;i<3;i++) {
        UIVisualEffectView *item=FLWGlassEffectView(FLWGlassStyleClear, YES, nil);
        item.layer.cornerRadius=20;
        item.layer.masksToBounds=YES;
        item.tag=i;
        UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(itemTapped:)];
        [item addGestureRecognizer:tap];

        UIImageView *iv=[[UIImageView alloc] initWithFrame:CGRectMake(0,7,22,22)];
        if (@available(iOS 13.0,*)) iv.image=[[UIImage systemImageNamed:syms[i]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        iv.tintColor=FLWNavAccent(1);
        iv.contentMode=UIViewContentModeScaleAspectFit;
        iv.tag=1;
        [item.contentView addSubview:iv];

        UILabel *lb=[[UILabel alloc] initWithFrame:CGRectMake(0,31,70,13)];
        lb.text=titles[i]; lb.font=[UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
        lb.textAlignment=NSTextAlignmentCenter; lb.tag=2;
        [item.contentView addSubview:lb];

        [self.container.contentView addSubview:item];
        [self.items addObject:item];
        [self.icons addObject:iv];
        [self.labels addObject:lb];
    }
    [self setSelectedIndex:_sel animated:NO];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.container.frame=self.bounds;
    CGFloat w=self.bounds.size.width, h=self.bounds.size.height;
    CGFloat iw=(w-10)/3.0;
    for (int i=0;i<3;i++) {
        UIView *item=self.items[i];
        item.frame=CGRectMake(5+i*iw, 5, iw-2, h-10);
        UIImageView *iv=self.icons[i];
        iv.center=CGPointMake(item.bounds.size.width/2, iv.center.y);
        UILabel *lb=self.labels[i];
        lb.frame=CGRectMake(0, item.bounds.size.height-16, item.bounds.size.width, 13);
    }
    [self positionIndicatorAnimated:NO];
}

- (void)positionIndicatorAnimated:(BOOL)animated {
    if (self.items.count==0) return;
    UIView *target=self.items[_sel];
    CGRect f=CGRectMake(target.frame.origin.x, target.frame.origin.y,
                        target.frame.size.width, target.frame.size.height);
    if (animated) {
        [UIView animateWithDuration:0.32 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.4
                            options:UIViewAnimationOptionCurveEaseInOut animations:^{ self.indicator.frame=f; }
                         completion:nil];
    } else {
        self.indicator.frame=f;
    }
}

- (void)setSelectedIndex:(NSInteger)index animated:(BOOL)animated {
    _sel=MAX(0,MIN(2,index));
    for (int i=0;i<3;i++) {
        BOOL on=(i==_sel);
        self.icons[i].tintColor=on?FLWNavAccent(1):[UIColor colorWithWhite:0.45 alpha:1.0];
        self.labels[i].textColor=on?FLWNavAccent(1):[UIColor colorWithWhite:0.48 alpha:1.0];
    }
    [self positionIndicatorAnimated:animated];
}

- (void)itemTapped:(UITapGestureRecognizer *)g {
    NSInteger idx=g.view.tag;
    [self setSelectedIndex:idx animated:YES];
    if (self.onSelect) self.onSelect(idx);
}

@end
