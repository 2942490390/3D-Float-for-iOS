//
//  FLWSDKCompat.m
//  3D Float for iOS
//
//  iOS 26 SDK 的 @available(iOS 26,*) 会展开成对 __isPlatformVersionAtLeast
//  的调用，但 theos 裁剪版 SDK 的 libSystem.B.tbd 未导出该符号，静态链接
//  IPA 时 undefined。这里用 NSProcessInfo 提供一份等价实现：
//    - 直接读当前系统版本，行为与系统实现一致；
//    - 不依赖任何缺失的 dyld 符号，iOS 13~26 都能安全调用；
//    - platform 参数忽略（App 只在 iOS 上运行）。
//

#import <Foundation/Foundation.h>

bool __isPlatformVersionAtLeast(uint32_t platform,
                                uint32_t major,
                                uint32_t minor,
                                uint32_t patch) {
    (void)platform;
    NSOperatingSystemVersion v = [[NSProcessInfo processInfo] operatingSystemVersion];
    if (v.majorVersion != major) return v.majorVersion > major;
    if (v.minorVersion != minor) return v.minorVersion > minor;
    return v.patchVersion >= patch;
}
