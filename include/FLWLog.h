//
//  FLWLog.h
//  3D Float for iOS
//
//  轻量日志模块：把运行/点击/切换/异常追加写入 tmp 目录下的 FLW3DFloat.log，
//  便于真机排查。dylib 注入与 IPA 共用。线程安全，失败静默降级到 NSLog。
//

#import <Foundation/Foundation.h>

/// 初始化日志文件（幂等）。首行写入 session 起始时间与绝对路径。
void FLWLogInit(void);

/// 写一行日志。使用 FLWLog(...) 宏自动带文件名/行号。
void FLWLogWrite(const char *file, int line, NSString *fmt, ...);

#define FLWLog(fmt, ...) FLWLogWrite(__FILE__, __LINE__, fmt, ##__VA_ARGS__)

/// 当前日志文件绝对路径（便于在日志里打印 / 用文件和 AirDrop 取出）
NSString *FLWLogFilePath(void);
