//
//  FLWGlass.m
//  3D Float for iOS
//
//  原生液态玻璃适配层（仅面向 iOS 26 / 27）。
//
//  ★ 崩溃修复要点（v0.0.1 崩溃根因）：
//   1) 不使用 objc_msgSend 强制转换 struct 参数（CAFrameRateRange 是结构体，
//      用错误的函数指针调用会破坏 arm64 调用约定 -> 崩溃）。改用 NSInvocation。
//   2) UIGlassContainerEffect 的创建不再用 performSelector:@selector(effect)
//      （该方法在部分系统版本不存在 -> unrecognized selector 崩溃）。
//      改为先 respondsToSelector 检查，失败则直接 alloc/init。
//   3) 所有动态调用前都做类/方法存在性检查，任何一步失败安全降级，绝不崩溃。
//
//  设计取舍：按用户要求「只考虑 iOS 26/27 才有液态玻璃」。
//    - iOS 26+：使用原生 UIGlassEffect / UIGlassContainerEffect。
//    - 更低版本：不使用假玻璃（那会让 UI 变灰、不像视频），而是用干净的
//      半透明浅色材质 + 高斯模糊，保证界面依旧是「浅雾」观感，不会变灰发暗。
//

#import "FLWGlass.h"
#import <objc/runtime.h>

static BOOL FLWGlassUseNative(void) {
    static dispatch_once_t onceToken;
    static BOOL available = NO;
    dispatch_once(&onceToken, ^{
        Class glassClass = NSClassFromString(@"UIGlassEffect");
        if (!glassClass) { available = NO; return; }
        // 确认能用原生初始化器
        available = [glassClass instancesRespondToSelector:NSSelectorFromString(@"initWithStyle:")]
                 || [glassClass instancesRespondToSelector:NSSelectorFromString(@"init")];
    });
    return available;
}

BOOL FLWGlassNativeAvailable(void) { return FLWGlassUseNative(); }

#pragma mark - 原生材质构造（安全版）

static id FLWMakeNativeGlass(NSInteger styleIndex, BOOL interactive, UIColor *tintColor) {
    Class cls = NSClassFromString(@"UIGlassEffect");
    if (!cls) return nil;

    id effect = nil;
    // ★ 修复「液态玻璃不显示」根因：
    //   UIGlassEffectStyle 枚举里 clear=0、regular=1（Apple 文档顺序），
    //   之前传 0 得到的是「清透」玻璃，几乎看不见。
    //   最稳妥：优先用 init（默认即 regular 标准玻璃），确保一定可见；
    //   只有明确要 clear 时才 initWithStyle:0。
    if (styleIndex == 1 /* clear */ && [cls instancesRespondToSelector:NSSelectorFromString(@"initWithStyle:")]) {
        NSMethodSignature *sig = [cls instanceMethodSignatureForSelector:NSSelectorFromString(@"initWithStyle:")];
        if (sig && sig.numberOfArguments >= 3) {
            @try {
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                id instance = [cls alloc];
                [inv setTarget:instance];
                [inv setSelector:NSSelectorFromString(@"initWithStyle:")];
                NSInteger style = 0;   // clear = 0
                [inv setArgument:&style atIndex:2];
                [inv invoke];
                effect = instance;
            } @catch (NSException *e) { effect = nil; }
        }
    }
    if (!effect && [cls instancesRespondToSelector:NSSelectorFromString(@"init")]) {
        effect = [[cls alloc] init];   // 默认 regular —— 标准可见玻璃
    }
    if (!effect) return nil;

    // isInteractive：安全 KVC 方式，不用 objc_msgSend 强转
    if (interactive) {
        @try { [effect setValue:@YES forKey:@"isInteractive"]; }
        @catch (NSException *e) { /* 属性不存在则忽略 */ }
    }
    if (tintColor) {
        @try { [effect setValue:tintColor forKey:@"tintColor"]; }
        @catch (NSException *e) { /* 属性不存在则忽略 */ }
    }
    return effect;
}

static id FLWMakeNativeContainer(void) {
    Class cls = NSClassFromString(@"UIGlassContainerEffect");
    if (!cls) return nil;
    id effect = nil;
    // ★ 修复：不再直接 performSelector:@"effect"（部分系统崩溃），先检查
    SEL classEffectSel = NSSelectorFromString(@"effect");
    if ([cls respondsToSelector:classEffectSel]) {
        effect = [cls performSelector:classEffectSel];
    }
    if (!effect && [cls instancesRespondToSelector:NSSelectorFromString(@"init")]) {
        effect = [[cls alloc] init];
    }
    return effect;
}

#pragma mark - 降级材质（干净的浅色，不发灰）

static UIVisualEffect *FLWCleanEffect(void) {
    // 用 extraLight/light 保持浅色通透，避免 systemMaterial 在深色壁纸下变灰发暗
    if (@available(iOS 13.0, *)) {
        return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialLight];
    }
    return [UIBlurEffect effectWithStyle:UIBlurEffectStyleExtraLight];
}

#pragma mark - 公开 API

UIVisualEffectView *FLWGlassEffectView(FLWGlassStyle style,
                                       BOOL interactive,
                                       UIColor *tintColor) {
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) {
        NSInteger idx = (style == FLWGlassStyleClear) ? 1 : 0;
        effect = FLWMakeNativeGlass(idx, interactive, tintColor);
    }
    if (!effect) effect = FLWCleanEffect();
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    view.layer.masksToBounds = YES;
    return view;
}

UIVisualEffectView *FLWGlassContainerView(void) {
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) effect = FLWMakeNativeContainer();
    if (!effect) effect = FLWCleanEffect();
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
        effect = FLWMakeNativeGlass(idx, interactive, tintColor);
    }
    if (!effect) effect = FLWCleanEffect();
    view.effect = effect;
}

void FLWApplyGlassHighlight(UIView *view, CGFloat cornerRadius) {
    if (!view) return;
    view.layer.cornerRadius = cornerRadius;
    view.layer.masksToBounds = YES;
    view.layer.borderWidth = 0.6;
    view.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
}
