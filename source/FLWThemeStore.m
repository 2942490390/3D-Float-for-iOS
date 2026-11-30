//
//  FLWThemeStore.m
//  3D Float for iOS
//
//  全局主题/参数状态单例。用 KVC 读写面板属性，避免对 FLWPanelView 的编译期类依赖
//  （这样 dylib/IPA 只需链接本文件，不会被旧面板类符号污染）。
//

#import "FLWThemeStore.h"
#import "FLWLog.h"
#import <UIKit/UIKit.h>

static NSString * const kFLWThemeKey = @"com.3dfloat.theme.v1";
static NSString * const kFLWCustomBgFile = @"flw_custom_bg.jpg";
static NSString * const kFLWCustomBgFlag = @"com.3dfloat.customBg";

@implementation FLWThemeStore

+ (instancetype)shared {
    static FLWThemeStore *inst=nil;
    static dispatch_once_t once;
    dispatch_once(&once,^{ inst=[[self alloc] init]; });
    return inst;
}

- (instancetype)init {
    self=[super init];
    if (self) {
        // 合理默认（原版：樱白主题、蓝色强调、背景壁纸半透明叠加可见）
        _theme=2; _accentIndex=0;
        _rainFX=NO; _darkSkin=NO; _enable3dSelf=YES;
        _tiltFollow=YES; _shadowFX=YES; _sidebarAvatar=YES;
        _menuSize=1.0; _fontScale=1.0; _menuAlpha=1.0;
        _bgImageOpacity=0.92; _fps=120; _spin=0.55;
        [self load];
        // 存档里缺失/为 0 的字段回退到默认（背景透明度允许 0，故不强行兜底）
        if (_menuSize<=0) _menuSize=1.0;
        _menuSize=MIN(_menuSize, 1.0);   // 100% = 最大值（屏宽 80%）
        if (_fontScale<=0) _fontScale=1.0;
        if (_menuAlpha<=0) _menuAlpha=1.0;
        if (_fps<=0) _fps=120;
        // ★ 老存档兜底：过往版本默认 0.35 导致壁纸几乎透明、发白模糊。
        //   低于 0.7 一律抬到 0.92，保证原图清晰铺满（用户可再用滑块调低）。
        if (_bgImageOpacity < 0.7) _bgImageOpacity = 0.92;
    }
    return self;
}

- (void)load {
    NSDictionary *d=[[NSUserDefaults standardUserDefaults] dictionaryForKey:kFLWThemeKey];
    if (!d) return;
    _theme       = [d[@"theme"] integerValue];
    _accentIndex = [d[@"accent"] integerValue];
    _rainFX      = [d[@"rain"] boolValue];
    _darkSkin    = [d[@"dark"] boolValue];
    _enable3dSelf= [d[@"d3"] boolValue];
    // 老存档缺省这三项时保持开启（视觉页 5 个开关默认全开，对齐设计稿）
    id tf=d[@"tilt"], sd=d[@"shadow"], av=d[@"avatar"];
    _tiltFollow  = tf ? [tf boolValue] : YES;
    _shadowFX    = sd ? [sd boolValue] : YES;
    _sidebarAvatar=av ? [av boolValue] : YES;
    _menuSize    = [d[@"menuSize"] floatValue];
    _fontScale   = [d[@"font"] floatValue];
    _menuAlpha   = [d[@"menuAlpha"] floatValue];
    _bgImageOpacity=[d[@"bgOpacity"] floatValue];
    _fps         = [d[@"fps"] floatValue];
    _spin        = [d[@"spin"] floatValue];
    // 默认值兜底（首次无存档时 load 直接 return，这里给合理默认）
    if (_menuSize<=0) _menuSize=1.0;
    _menuSize=MIN(_menuSize, 1.0);   // 100% = 最大值
    if (_fontScale<=0) _fontScale=1.0;
    if (_menuAlpha<=0) _menuAlpha=1.0;
    if (_fps<=0) _fps=120;
}

- (void)persist {
    NSDictionary *d=@{
        @"theme":@(_theme), @"accent":@(_accentIndex),
        @"rain":@(_rainFX), @"dark":@(_darkSkin), @"d3":@(_enable3dSelf),
        @"tilt":@(_tiltFollow), @"shadow":@(_shadowFX), @"avatar":@(_sidebarAvatar),
        @"menuSize":@(_menuSize), @"font":@(_fontScale), @"menuAlpha":@(_menuAlpha),
        @"bgOpacity":@(_bgImageOpacity), @"fps":@(_fps), @"spin":@(_spin)
    };
    [[NSUserDefaults standardUserDefaults] setObject:d forKey:kFLWThemeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - 自定义背景图（系统相册上传）
// 保存到沙箱 Documents，压缩为 JPEG，避免 NSUserDefaults 存大图。
- (NSString *)customBgPath {
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *doc = dirs.firstObject ?: NSTemporaryDirectory();
    return [doc stringByAppendingPathComponent:kFLWCustomBgFile];
}

- (void)setCustomBackgroundImage:(UIImage *)image {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = [self customBgPath];
    if (image == nil) {
        if ([fm fileExistsAtPath:path]) [fm removeItemAtPath:path error:nil];
        [[NSUserDefaults standardUserDefaults] setBool:NO forKey:kFLWCustomBgFlag];
    } else {
        NSData *data = UIImageJPEGRepresentation(image, 0.9);
        if (data) [data writeToFile:path atomically:YES];
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:kFLWCustomBgFlag];
    }
    // ★★ b27 修复⑧（tmp 缓存图片太多）：只保留【当前上传的一张】自定义背景，
    //   清理历史遗留（旧版本可能用时间戳文件名 flw_custom_bg_<ts>.jpg / .png）。
    //   三张内置主题壁纸是 base64 内嵌资源，不落盘，天然不受影响。
    [self cleanupStaleBackgroundCachesKeeping:path];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

// 清理沙箱里多余的自定义背景缓存，只保留 keepPath 指向的当前文件。
- (void)cleanupStaleBackgroundCachesKeeping:(NSString *)keepPath {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *dirs = @[
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: @"",
        NSTemporaryDirectory()
    ];
    for (NSString *dir in dirs) {
        if (![dir length]) continue;
        NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *f in files) {
            // 只处理自定义背景缓存家族，绝不碰日志/配置/其它文件
            if (!([f hasPrefix:@"flw_custom_bg"] || [f hasPrefix:@"custom_bg"])) continue;
            NSString *full = [dir stringByAppendingPathComponent:f];
            if ([full isEqualToString:keepPath]) continue;
            if ([fm fileExistsAtPath:full]) {
                [fm removeItemAtPath:full error:nil];
                FLWLog(@"[cache] 清理旧背景缓存: %@", f);
            }
        }
    }
}

- (UIImage *)customBackgroundImage {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:kFLWCustomBgFlag]) return nil;
    NSString *path = [self customBgPath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [UIImage imageWithData:data] : nil;
}

- (BOOL)hasCustomBackground {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kFLWCustomBgFlag]
           && [[NSFileManager defaultManager] fileExistsAtPath:[self customBgPath]];
}

// 用 KVC，避免 #import FLWPanelView.h 带来的类符号依赖
- (void)saveFromPanel:(id)panel {
    if (!panel) return;
    _theme        = [[panel valueForKey:@"theme"] integerValue];
    _accentIndex  = [[panel valueForKey:@"accentIndex"] integerValue];
    _rainFX       = [[panel valueForKey:@"rainFX"] boolValue];
    _darkSkin     = [[panel valueForKey:@"darkSkin"] boolValue];
    _enable3dSelf = [[panel valueForKey:@"enable3dSelf"] boolValue];
    _menuSize     = [[panel valueForKey:@"menuSize"] floatValue];
    _fontScale    = [[panel valueForKey:@"fontScale"] floatValue];
    _menuAlpha    = [[panel valueForKey:@"menuAlpha"] floatValue];
    _bgImageOpacity=[[panel valueForKey:@"bgImageOpacity"] floatValue];
    _fps          = [[panel valueForKey:@"fps"] floatValue];
    _spin         = [[panel valueForKey:@"spin"] floatValue];
    [self persist];
}

- (void)applyToPanel:(id)panel {
    if (!panel) return;
    [panel setValue:@(_theme) forKey:@"theme"];
    [panel setValue:@(_accentIndex) forKey:@"accentIndex"];
    [panel setValue:@(_rainFX) forKey:@"rainFX"];
    [panel setValue:@(_darkSkin) forKey:@"darkSkin"];
    [panel setValue:@(_enable3dSelf) forKey:@"enable3dSelf"];
    [panel setValue:@(_menuSize) forKey:@"menuSize"];
    [panel setValue:@(_fontScale) forKey:@"fontScale"];
    [panel setValue:@(_menuAlpha) forKey:@"menuAlpha"];
    [panel setValue:@(_bgImageOpacity) forKey:@"bgImageOpacity"];
    [panel setValue:@(_fps) forKey:@"fps"];
    [panel setValue:@(_spin) forKey:@"spin"];
    if ([panel respondsToSelector:@selector(setNeedsDisplay)]) [panel performSelector:@selector(setNeedsDisplay)];
}

@end
