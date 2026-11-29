//
//  FLWGlass.m
//  3D Float for iOS
//
//  实现说明：全部通过 NSClassFromString + performSelector / objc_msgSend 动态调用，
//  不引用 iOS 26 头文件的任何符号，因此可以用 iOS 15/16 SDK 编译，
//  同时在 iOS 26 真机上拿到原生液态玻璃效果。
//

#import "FLWGlass.h"
#import <objc/runtime.h>
#import <objc/message.h>

static BOOL FLWGlassUseNative(void) {
    static dispatch_once_t onceToken;
    static BOOL available = NO;
    dispatch_once(&onceToken, ^{
        Class glassClass = NSClassFromString(@"UIGlassEffect");
        available = (glassClass != Nil);
        if (available) {
            // 再确认 initWithStyle: 选择器存在，防止未来 API 变动导致崩溃
            available = [glassClass instancesRespondToSelector:NSSelectorFromString(@"initWithStyle:")];
        }
    });
    return available;
}

BOOL FLWGlassNativeAvailable(void) {
    return FLWGlassUseNative();
}

#pragma mark - 原生玻璃构造器

/// 动态创建 UIGlassEffect 实例。styleIndex: 0=regular, 1=clear。
/// 用 NSInvocation 传 NSInteger 原始值，避免编译器需要知道枚举类型。
static id FLWMakeNativeGlassEffect(NSInteger styleIndex, BOOL interactive, UIColor *tintColor) {
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (!glassClass) return nil;

    id effect = nil;
    SEL initSel = NSSelectorFromString(@"initWithStyle:");
    if ([glassClass instancesRespondToSelector:initSel]) {
        NSMethodSignature *sig = [glassClass instanceMethodSignatureForSelector:initSel];
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        [inv setSelector:initSel];
        NSInteger style = styleIndex;             // 0 = regular, 1 = clear
        [inv setArgument:&style atIndex:2];
        id instance = [glassClass alloc];
        [inv setTarget:instance];
        [inv invoke];
        effect = instance;
    } else {
        effect = [[glassClass alloc] init];
    }

    if (!effect) return nil;

    // isInteractive = YES 让玻璃对触摸产生折射/高光反馈
    SEL interactiveSel = NSSelectorFromString(@"setIsInteractive:");
    if ([effect respondsToSelector:interactiveSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(effect, interactiveSel, interactive);
    }
    // tintColor 可选
    if (tintColor) {
        SEL tintSel = NSSelectorFromString(@"setTintColor:");
        if ([effect respondsToSelector:tintSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(effect, tintSel, tintColor);
        }
    }
    return effect;
}

/// 动态创建 UIGlassContainerEffect，把多个玻璃元素融合为连续材质。
static id FLWMakeNativeGlassContainer(void) {
    Class containerClass = NSClassFromString(@"UIGlassContainerEffect");
    if (!containerClass) return nil;
    id effect = [containerClass performSelector:NSSelectorFromString(@"effect")];
    if (!effect) {
        effect = [[containerClass alloc] init];
    }
    return effect;
}

#pragma mark - 降级材质

static UIVisualEffect *FLWFallbackEffect(void) {
    // systemMaterial 是 iOS 13+ 的自适应毛玻璃（浅/深色自动切换），
    // 是最接近液态玻璃原生观感的降级方案。
    if (@available(iOS 13.0, *)) {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleLight];
}

#pragma mark - 公开 API

UIVisualEffectView *FLWGlassEffectView(FLWGlassStyle style,
                                       BOOL interactive,
                                       UIColor *tintColor) {
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) {
        NSInteger idx = (style == FLWGlassStyleClear) ? 1 : 0;
        effect = FLWMakeNativeGlassEffect(idx, interactive, tintColor);
    }
    if (!effect) effect = FLWFallbackEffect();

    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    view.layer.masksToBounds = YES;
    return view;
}

UIVisualEffectView *FLWGlassContainerView(void) {
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) {
        effect = FLWMakeNativeGlassContainer();
    }
    if (!effect) effect = FLWFallbackEffect();
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    view.layer.masksToBounds = YES;
    return view;
}

void FLWApplyGlassEffect(UIVisualEffectView *view,
                         FLWGlassStyle style,
                         BOOL interactive,
                         UIColor *tintColor) {
    if (!view) return;
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) {
        NSInteger idx = (style == FLWGlassStyleClear) ? 1 : 0;
        effect = FLWMakeNativeGlassEffect(idx, interactive, tintColor);
    }
    if (!effect) effect = FLWFallbackEffect();
    view.effect = effect;
}

void FLWApplyGlassHighlight(UIView *view, CGFloat cornerRadius) {
    if (!view) return;
    view.layer.cornerRadius = cornerRadius;
    view.layer.masksToBounds = YES;

    // 极淡的白色高光描边，模拟液态玻璃边缘的折射亮线
    view.layer.borderWidth = 0.6;
    view.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.45].CGColor;

    // 顶部高光：一条从上到下的白色渐变，让玻璃上缘更亮（增强立体质感）
    static NSString *const kHighlightKey = @"flw_glass_highlight";
    if (!objc_getAssociatedObject(view, (__bridge const void *)kHighlightKey)) {
        CAGradientLayer *gloss = [CAGradientLayer layer];
        gloss.colors = @[(__bridge id)[UIColor colorWithWhite:1.0 alpha:0.28].CGColor,
                         (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor];
        gloss.locations = @[@0.0, @0.5];
        gloss.frame = view.bounds;
        [view.layer insertSublayer:gloss atIndex:0];
        objc_setAssociatedObject(view, (__bridge const void *)kHighlightKey, gloss,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
