//
//  FLWMotion.m
//  3D Float for iOS
//
//  CoreMotion 姿态采样 -> 空间场景观察角。全程 @try 保护，注入环境安全降级。
//
//  ★ 注入安全（关键）：绝不引用任何编译期 CoreMotion 类符号（如
//    _OBJC_CLASS_$_CMMotionManager）—— 那会在 dlopen 时因符号找不到而崩溃。
//    改用 NSClassFromString + KVC + performSelector 纯运行时访问。
//
//  ★ 多订阅者（本次修复）：每个页面/悬浮窗按 owner 注册自己的 parallax block。
//    硬件只在"第一个订阅者"时启动、"最后一个订阅者移除"时才延迟停止；
//    IPA 切页时旧页 stop、新页 start 落在同一窗口内，硬件不再被反复启停
//    （这正是日志里"启动成功/已停止"成对刷屏的根因）。
//

#import "FLWMotion.h"
#import "FLWLog.h"

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"

@interface FLWMotion ()
@property (nonatomic, strong) id mgr;              // CMMotionManager（运行时类）
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, strong) NSMapTable *subscribers; // owner(weak) -> block(copy)
@property (nonatomic, assign) BOOL running;
@property (nonatomic, assign) double baseRoll;
@property (nonatomic, assign) double basePitch;
@property (nonatomic, assign) BOOL hasBase;
@end

@implementation FLWMotion

+ (instancetype)shared {
    static FLWMotion *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[self alloc] init]; });
    return inst;
}

- (instancetype)init {
    if (self = [super init]) {
        _subscribers = [NSMapTable weakToStrongObjectsMapTable];
    }
    return self;
}

- (BOOL)available {
    return self.running && self.mgr != nil;
}

#pragma mark - 订阅管理

- (void)startWithParallax:(void (^)(CGFloat, CGFloat))parallax owner:(id)owner {
    if (!parallax || !owner) return;
    // 切页期间先取消挂起的延迟停止：新订阅者一到，硬件保持运行
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(delayedStop) object:nil];
    @synchronized (self) { [_subscribers setObject:[parallax copy] forKey:owner]; }
    if (self.running) return;   // 已有硬件在运行，只登记订阅者

    @try {
        Class cls = NSClassFromString(@"CMMotionManager");
        if (!cls) {
            FLWLog(@"[motion] 运行时无 CMMotionManager 类，空间场景降级为仅旋转驱动");
            return;
        }
        id m = [[cls alloc] init];
        NSNumber *avail = nil;
        @try { avail = [m valueForKey:@"deviceMotionAvailable"]; } @catch (NSException *e) { avail = @NO; }
        if (!avail || ![avail boolValue]) {
            FLWLog(@"[motion] deviceMotion 不可用，空间场景降级为仅旋转驱动");
            return;
        }
        @try { [m setValue:@(1.0/30.0) forKey:@"deviceMotionUpdateInterval"]; } @catch (NSException *e) {}
        self.mgr = m;
        self.hasBase = NO;

        SEL start = NSSelectorFromString(@"startDeviceMotionUpdates");
        if ([m respondsToSelector:start]) {
            [m performSelector:start];
        } else {
            FLWLog(@"[motion] 无 startDeviceMotionUpdates，降级");
            self.mgr = nil;
            return;
        }

        self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:1.0/30.0
            target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [[NSRunLoop mainRunLoop] addTimer:self.pollTimer forMode:NSRunLoopCommonModes];

        self.running = YES;
        FLWLog(@"[motion] 传感器启动成功，%lu 个订阅者，空间场景可用",
               (unsigned long)_subscribers.count);
    } @catch (NSException *e) {
        self.running = NO;
        FLWLog(@"[motion] 启动异常，降级: %@", e);
    }
}

- (void)startWithParallax:(void (^)(CGFloat, CGFloat))parallax {
    [self startWithParallax:parallax owner:self];
}

- (void)stopForOwner:(id)owner {
    if (!owner) return;
    @synchronized (self) { [_subscribers removeObjectForKey:owner]; }
    if (_subscribers.count > 0) return;    // 还有其他订阅者，硬件继续
    // 最后一个订阅者移除：延迟停止，给切页期间的新订阅一个取消窗口
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(delayedStop) object:nil];
    [self performSelector:@selector(delayedStop) withObject:nil afterDelay:0.4];
}

- (void)stop {
    @synchronized (self) { [_subscribers removeAllObjects]; }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(delayedStop) object:nil];
    [self performSelector:@selector(delayedStop) withObject:nil afterDelay:0.4];
}

#pragma mark - 采样

- (void)tick:(NSTimer *)t {
    if (!self.mgr) return;
    @try {
        id motion = [self.mgr valueForKey:@"deviceMotion"];
        if (!motion) return;
        id attitude = [motion valueForKey:@"attitude"];
        if (!attitude) return;
        double roll = [[attitude valueForKey:@"roll"] doubleValue];
        double pitch = [[attitude valueForKey:@"pitch"] doubleValue];
        @synchronized (self) {
            if (!self.hasBase) { self.baseRoll = roll; self.basePitch = pitch; self.hasBase = YES; }
        }
        // 相对基准增量，限幅；避免横竖屏方向变化导致的常值跳变
        CGFloat dr = (CGFloat)(roll - self.baseRoll);
        CGFloat dp = (CGFloat)(pitch - self.basePitch);
        dr = MAX(-1.0, MIN(1.0, dr / 0.45));
        dp = MAX(-1.0, MIN(1.0, dp / 0.45));

        NSMutableArray *blocks = [NSMutableArray array];
        @synchronized (self) {
            NSEnumerator *e = [_subscribers objectEnumerator];
            id cb = nil;
            while ((cb = [e nextObject])) [blocks addObject:cb];
        }
        for (void (^cb)(CGFloat, CGFloat) in blocks) {
            @try { if (cb) cb(dr, dp); } @catch (NSException *e) { FLWLog(@"[motion] callback 异常: %@", e); }
        }
    } @catch (NSException *e) {
        // 静默降级，绝不因传感器读取异常影响主流程
    }
}

#pragma mark - 硬件启停（内部）

- (void)stopNow {
    @try {
        if (self.mgr) {
            SEL stop = NSSelectorFromString(@"stopDeviceMotionUpdates");
            if ([self.mgr respondsToSelector:stop]) [self.mgr performSelector:stop];
            self.mgr = nil;
        }
        if (self.pollTimer) { [self.pollTimer invalidate]; self.pollTimer = nil; }
        self.running = NO;
        self.hasBase = NO;
        FLWLog(@"[motion] 传感器已停止（无订阅者）");
    } @catch (NSException *e) {
        FLWLog(@"[motion] stop 异常: %@", e);
    }
}

- (void)delayedStop {
    if (_subscribers.count > 0) return;   // 延迟窗口内又有新订阅者，取消停止
    [self stopNow];
}

- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(delayedStop) object:nil];
    [self stopNow];
}

@end

#pragma clang diagnostic pop
