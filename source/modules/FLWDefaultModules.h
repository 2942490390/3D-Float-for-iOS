//
//  FLWDefaultModules.h
//  3D Float for iOS
//
//  三个内置模块：视觉 / 设置 / 主题。均实现 <FLWTabModule> 协议。
//  它们是「如何新增模块」的参考范例 —— 照此写新类并注册即可扩展。
//

#import <UIKit/UIKit.h>
#import "FLWTabModule.h"

NS_ASSUME_NONNULL_BEGIN

@interface FLWVisualModule : NSObject <FLWTabModule>
@end

@interface FLWSettingsModule : NSObject <FLWTabModule>
@end

@interface FLWThemeModule : NSObject <FLWTabModule>
/// 选中的主题索引 0/1/2
@property (nonatomic, assign) NSInteger themeIndex;
@end

NS_ASSUME_NONNULL_END
