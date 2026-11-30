//
//  FLWLog.m
//  3D Float for iOS
//
//  日志追加到 NSTemporaryDirectory()/FLW3DFloat.log。
//  注入环境写文件失败时静默忽略，绝不抛异常。
//

#import "FLWLog.h"
#import <pthread.h>

static NSString *const kLogName = @"FLW3DFloat.log";
static NSString *gLogPath = nil;
static NSFileHandle *gHandle = nil;
static pthread_mutex_t gLogLock;

@interface FLWLog : NSObject
@end
@implementation FLWLog
@end

void FLWLogInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pthread_mutex_init(&gLogLock, NULL);
        @try {
            NSString *tmp = NSTemporaryDirectory();
            gLogPath = [tmp stringByAppendingPathComponent:kLogName];
            if (![[NSFileManager defaultManager] fileExistsAtPath:gLogPath]) {
                [[NSFileManager defaultManager] createFileAtPath:gLogPath contents:nil attributes:nil];
            }
            gHandle = [NSFileHandle fileHandleForWritingAtPath:gLogPath];
            NSDateFormatter *df = [[NSDateFormatter alloc] init];
            df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
            NSString *head = [NSString stringWithFormat:
                @"\n==================================================\n"
                @" FLW3DFloat session START %@\n"
                @" log path: %@\n"
                @"==================================================\n",
                [df stringFromDate:[NSDate date]], gLogPath];
            [gHandle seekToEndOfFile];
            [gHandle writeData:[head dataUsingEncoding:NSUTF8StringEncoding]];
        } @catch (NSException *e) {
            gHandle = nil;
            NSLog(@"[FLW][log] init failed: %@", e);
        }
    });
}

NSString *FLWLogFilePath(void) {
    FLWLogInit();
    return gLogPath ?: @"(unavailable)";
}

void FLWLogWrite(const char *file, int line, NSString *fmt, ...) {
    FLWLogInit();
    if (!fmt) return;
    va_list args; va_start(args, fmt);
    NSString *body = [[NSString alloc] initWithFormat:fmt arguments:args];
    va_end(args);

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"HH:mm:ss.SSS";
    NSString *base = [[NSString alloc] initWithFormat:@"[%@] %@", [df stringFromDate:[NSDate date]], body];
    const char *fn = strrchr(file, '/') ? strrchr(file, '/') + 1 : file;
    NSString *lineStr = [NSString stringWithFormat:@"%@  {%s:%d}\n", base, fn ?: "?", line];

    pthread_mutex_lock(&gLogLock);
    @try {
        if (gHandle) {
            [gHandle seekToEndOfFile];
            [gHandle writeData:[lineStr dataUsingEncoding:NSUTF8StringEncoding]];
            [gHandle synchronizeFile];
        }
    } @catch (NSException *e) {
        gHandle = nil;
    }
    pthread_mutex_unlock(&gLogLock);

    NSLog(@"[FLW] %@", body);
}
