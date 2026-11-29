//
//  FLWGlass.m
//  3D Float for iOS
//
//  原生液态玻璃适配层（iOS 26 / 27）。
//
//  ★★ 本次修复：为什么之前"没有液态玻璃"★★
//  Apple 官方文档对 UIVisualEffectView 有两条硬性要求：
//   1) 若 UIVisualEffectView **或其任意父视图** 的 alpha < 1，
//      很多效果（尤其液态玻璃）会渲染错误或"完全不显示"。
//   2) 若其**父视图**设置了 mask / masksToBounds，效果同样失效。
//  旧版在 panel 上设置了 alpha 动画和 masksToBounds，而玻璃视图是 panel 的子视图，
//  因此玻璃被系统直接丢弃 —— 这才是"底部 tab 没有液态玻璃"的真正根因。
//  本次：panel / orb / tab 容器一律 alpha=1、不加 masksToBounds；
//        圆角只施加在 UIVisualEffectView 自身（Apple 允许）。
//
//  安全要点：
//   - 所有运行时调用先做类/方法存在性检查，用 NSInvocation + @try，绝不崩溃；
//   - UIGlassEffectStyle: regular=0 / clear=1（已核对官方枚举绑定）；
//   - iOS 26+ 用原生 UIGlassEffect / UIGlassContainerEffect；
//   - 老系统降级为干净的 UIBlurEffect(systemChromeMaterialLight)。
//

#import "FLWGlass.h"
#import <objc/runtime.h>
#import <string.h>

static BOOL FLWGlassUseNative(void) {
    static dispatch_once_t onceToken;
    static BOOL available = NO;
    dispatch_once(&onceToken, ^{
        Class glassClass = NSClassFromString(@"UIGlassEffect");
        if (!glassClass) { available = NO; return; }
        available = [glassClass instancesRespondToSelector:NSSelectorFromString(@"initWithStyle:")]
                 || [glassClass instancesRespondToSelector:NSSelectorFromString(@"init")];
    });
    return available;
}

BOOL FLWGlassNativeAvailable(void) { return FLWGlassUseNative(); }

#pragma mark - 原生材质构造（安全版）

/// style: 0 = regular（标准玻璃，肉眼明显），1 = clear（清透）
static id FLWMakeNativeGlass(NSInteger style, BOOL interactive, UIColor *tintColor) {
    Class cls = NSClassFromString(@"UIGlassEffect");
    if (!cls) return nil;

    id effect = nil;
    SEL initSel = NSSelectorFromString(@"initWithStyle:");
    if ([cls instancesRespondToSelector:initSel]) {
        NSMethodSignature *sig = [cls instanceMethodSignatureForSelector:initSel];
        // initWithStyle: 的参数是 NSInteger（枚举底层），numberOfArguments == 3
        if (sig && sig.numberOfArguments == 3) {
            @try {
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
                id instance = [cls alloc];
                [inv setTarget:instance];
                [inv setSelector:initSel];
                NSInteger s = (style == 1) ? 1 : 0;   // clear=1, regular=0
                [inv setArgument:&s atIndex:2];
                [inv invoke];
                effect = instance;
            } @catch (NSException *e) { effect = nil; }
        }
    }
    if (!effect && [cls instancesRespondToSelector:NSSelectorFromString(@"init")]) {
        @try { effect = [[cls alloc] init]; } @catch (NSException *e) { effect = nil; }
    }
    if (!effect) return nil;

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
    SEL effectSel = NSSelectorFromString(@"effect");
    if ([cls respondsToSelector:effectSel]) {
        NSMethodSignature *sig = [cls methodSignatureForSelector:effectSel];
        // 只有当返回类型是对象(@)时才 performSelector，避免结构体返回导致崩溃
        if (sig && strcmp(sig.methodReturnType, "@") == 0) {
            @try { effect = [cls performSelector:effectSel]; }
            @catch (NSException *e) { effect = nil; }
        }
    }
    if (!effect && [cls instancesRespondToSelector:NSSelectorFromString(@"init")]) {
        @try { effect = [[cls alloc] init]; } @catch (NSException *e) { effect = nil; }
    }
    return effect;
}

#pragma mark - 降级材质

static UIVisualEffect *FLWCleanEffect(void) {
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
        effect = FLWMakeNativeGlass((style == FLWGlassStyleClear) ? 1 : 0,
                                    interactive, tintColor);
    }
    if (!effect) effect = FLWCleanEffect();
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    // ★ 不在 view 自身设置 masksToBounds 之前调用方会设 cornerRadius；
    //   Apple 允许"在 effect view 自身"加 mask，禁止的是"在父视图"加 mask。
    view.backgroundColor = [UIColor clearColor];
    view.alpha = 1.0;   // 关键：alpha<1 会让液态玻璃失效
    return view;
}

UIVisualEffectView *FLWGlassContainerView(void) {
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) effect = FLWMakeNativeContainer();
    if (!effect) effect = FLWCleanEffect();
    UIVisualEffectView *view = [[UIVisualEffectView alloc] initWithEffect:effect];
    view.backgroundColor = [UIColor clearColor];
    view.alpha = 1.0;
    return view;
}

void FLWApplyGlassEffect(UIVisualEffectView *view,
                         FLWGlassStyle style,
                         BOOL interactive,
                         UIColor *tintColor) {
    if (!view) return;
    UIVisualEffect *effect = nil;
    if (FLWGlassUseNative()) {
        effect = FLWMakeNativeGlass((style == FLWGlassStyleClear) ? 1 : 0,
                                    interactive, tintColor);
    }
    if (!effect) effect = FLWCleanEffect();
    view.effect = effect;
    view.alpha = 1.0;
}

void FLWApplyGlassHighlight(UIView *view, CGFloat cornerRadius) {
    if (!view) return;
    view.layer.cornerRadius = cornerRadius;
    // 只对 effect view 自身 masksToBounds（合法）；调用方需保证其父视图无 mask。
    view.layer.masksToBounds = YES;
    view.layer.borderWidth = 0.6;
    view.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.5].CGColor;
}
