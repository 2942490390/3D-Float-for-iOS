//
//  FLWNativePageVC.m
//  3D Float for iOS (IPA 全屏版)
//
//  IPA 每个 tab 的宿主：把一个 3D 悬浮窗（FLWThemePanelView）放在页面中央。
//  与 dylib 版视觉一致 —— 悬浮窗占屏宽 80%、16:10 长方形、壁纸在悬浮窗内部、
//  滑动旋转立体；唯一区别是 IPA 底部多一条系统 UITabBar（系统自动液态玻璃）。
//
//  ★ 本次修复：
//   1) 容器改用 FLW3DContainer —— 逆透视 hitTest，3D 倾斜下控件可点（点击无反应根治）。
//   2) pan 加"位移阈值 + 起点必须在非控件区"，微小抖动不再吞掉点击。
//   3) 接入 FLWMotion 传感器 -> 裸眼3D视差（与横竖屏旋转解耦）。
//   4) 全部交互写 FLWLog。
//

#import "FLWNativePageVC.h"
#import "FLWThemePanelView.h"
#import "FLWThemeStore.h"
#import "FLW3DContainer.h"
#import "FLWMotion.h"
#import "FLWLog.h"

@interface FLWNativePageVC () <UIGestureRecognizerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) FLW3DContainer *floatCard;   // 悬浮窗容器（3D 倾斜 + 逆透视命中）
@property (nonatomic, strong) FLWThemePanelView *panel;
@property (nonatomic, assign) CGFloat yaw, pitch;
@property (nonatomic, assign) CGPoint panStart;            // 拖动起点
@property (nonatomic, assign) CGFloat lastPanYaw, lastPanPitch; // 拖动开始时角度
@property (nonatomic, assign) BOOL panActive;              // 是否已越过位移阈值
@end

@implementation FLWNativePageVC

- (instancetype)init {
    if (self = [super init]) {
        _pageIndex = 0;
        _yaw = -0.20; _pitch = 0.06;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    FLWLog(@"[IPA] page %ld viewDidLoad", (long)self.pageIndex);

    self.floatCard = [[FLW3DContainer alloc] initWithFrame:CGRectZero];
    self.floatCard.backgroundColor = [UIColor clearColor];
    self.floatCard.layer.cornerRadius = 20;
    self.floatCard.layer.cornerCurve = kCACornerCurveContinuous;
    self.floatCard.clipsToBounds = NO;   // 3D 透视不被裁切
    [self.view addSubview:self.floatCard];

    self.panel = [[FLWThemePanelView alloc] initWithFrame:CGRectZero];
    self.panel.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    self.panel.showsSidebar = YES;
    self.panel.showCloseButton = NO;
    self.panel.pageIndex = self.pageIndex;
    __weak typeof(self) ws = self;
    self.panel.onNavigate = ^(NSInteger page){ if (ws.onNavigate) ws.onNavigate(page); };
    // ★ 上传背景：present 系统相册；取消/非图片则不回调 panel，保持原样。
    self.panel.onPickImage = ^{
        __strong typeof(ws) s = ws; if (!s) return;
        if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
            return;
        }
        UIImagePickerController *pic = [[UIImagePickerController alloc] init];
        pic.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
        pic.mediaTypes = @[@"public.image"];        // 只允许图片，视频不会出现
        pic.allowsEditing = NO;
        pic.delegate = s;
        pic.modalPresentationStyle = UIModalPresentationPageSheet;
        [s presentViewController:pic animated:YES completion:nil];
    };
    self.panel.onConfigChanged = ^{
        __strong typeof(ws) s = ws; if (!s) return;
        // ★ b18：3D 开关(301)/菜单尺寸(401)变化后，面板本体 transform 必须
        //   立即同步。原实现只 setNeedsLayout —— bounds 未变时系统不会重排，
        //   viewDidLayoutSubviews 不触发 -> applyTransform 不执行 -> 3D 状态
        //   与开关不一致（表现为"3D 立体莫名其妙失效/切不回来"）。
        [s applyTransform];
        [s.view setNeedsLayout];
    };
    // ★ 3D旋转是只读进度条，无拖动回调；窗口倾斜只由拖动窗口 pan 手势驱动。
    [self.floatCard addSubview:self.panel];

    // ★ 位移阈值 pan：起点必须在非控件区，越过阈值才旋转，否则视为点击
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
    pan.delegate = self; pan.cancelsTouchesInView = NO;
    [self.floatCard addGestureRecognizer:pan];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize s = self.view.bounds.size;
    if (s.width < 1 || s.height < 1) return;
    CGFloat ms = [FLWThemeStore shared].menuSize; if (ms<=0) ms=1.0;
    BOOL land = s.width >= s.height;
    CGFloat w, h;
    // ★★ b29：修复横屏 80%-100% 滑动无变化。原实现 w=s.width*0.80*ms 再按
    //   高度钳制 `if(h>avail){h=avail; w=h*1000/620;}` —— 一旦触顶，w 被钳成
    //   与 ms 无关的定值，菜单大小滑块高位区间全程无效。改为：先算出各方向
    //   允许的【最大宽 maxW】，再用 w=maxW*ms，保证 ms 在全程线性生效且不溢出。
    if (land) {
        CGFloat maxW = MIN(s.width * 0.80, (s.height - 70) * 1000.0/620.0);
        w = maxW * ms;
        h = w * 620.0/1000.0;
    } else {
        CGFloat maxW = MIN(s.width * 0.86, (s.height - 90) * 620.0/1000.0);
        w = maxW * ms;
        h = w * 1000.0/620.0;
    }
    self.floatCard.frame = CGRectMake((s.width-w)/2, (s.height-h)/2 - 8, w, h);
    self.panel.frame = self.floatCard.bounds;
    [self applyTransform];
}

- (void)applyTransform {
    // ★ 恢复 b9：悬浮窗【面板本体】做 3D 透视旋转（用户明确要的效果，b12 改成平面是错的）。
    //   命中由 FLW3DContainer 的逆透视几何算法保证，全程不改 transform -> 点击不放大抖动。
    //   3D旋转进度条实时反映当前 yaw。
    [self.panel syncTiltIndicator:_yaw];
    if (![FLWThemeStore shared].enable3dSelf) {
        self.floatCard.layer.transform = CATransform3DIdentity;
        [self.panel setSceneYaw:0 pitch:0];
        return;
    }
    CATransform3D t = CATransform3DIdentity;
    t.m34 = -1.0/650.0;
    t = CATransform3DRotate(t, _yaw, 0, 1, 0);
    t = CATransform3DRotate(t, _pitch, 1, 0, 0);
    // ★ 禁用隐式动画：layer.transform 是可动画属性，点击触发 onConfigChanged->
    //   setNeedsLayout->applyTransform 重新赋值时会带 0.25s 隐式过渡，表现为"放大抖动"。
    //   这里要求 transform 立即生效、绝无动画。
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.floatCard.layer.transform = t;
    [CATransaction commit];
    // 背景图独立景深立体：同一视角驱动背景 z 分层视差
    [self.panel setSceneYaw:_yaw pitch:_pitch];
}

- (void)pan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.view];
    if (g.state == UIGestureRecognizerStateBegan) {
        self.panStart = p;
        self.lastPanYaw = _yaw; self.lastPanPitch = _pitch;
        self.panActive = NO;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        CGFloat dx = p.x - self.panStart.x, dy = p.y - self.panStart.y;
        if (!self.panActive) {
            // 位移阈值：超过 8pt 才认定为旋转拖动，避免吞掉点击
            if (fabs(dx) + fabs(dy) < 8) return;
            self.panActive = YES;
            FLWLog(@"[IPA] 拖动旋转开始 page=%ld", (long)self.pageIndex);
        }
        if (![FLWThemeStore shared].enable3dSelf) return;
        _yaw   = MAX(-1.05, MIN(1.05, self.lastPanYaw   + dx*0.006));
        _pitch = MAX(-0.7,  MIN(0.7,  self.lastPanPitch - dy*0.005));
        [self applyTransform];
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        if (self.panActive) FLWLog(@"[IPA] 拖动旋转结束 yaw=%.2f pitch=%.2f", _yaw, _pitch);
        self.panActive = NO;
    }
}

// 起点在 UIControl 上时不允许 pan 接管 -> 保证按钮/开关/主题卡片点击。
// ★ 不能只看 touch.view（3D 下系统命中会偏移到 canvas）；用容器逆透视命中
//   floatCard.hitTest 得到真实逻辑命中视图，再判断是否为 UIControl。
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    if (gr.view != self.floatCard) return NO;
    CGPoint p = [touch locationInView:self.floatCard];
    UIView *v = [self.floatCard hitTest:p withEvent:nil];
    if (!v) v = touch.view;
    while (v && v != self.floatCard) {
        if ([v isKindOfClass:[UIControl class]]) {
            FLWLog(@"[pan] 起点在控件(tag=%ld)，放弃拖动", (long)v.tag);
            return NO;
        }
        v = v.superview;
    }
    return YES;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.panel.pageIndex = self.pageIndex;
    [self.panel syncFromStore];
    // ★ b27：切 tab 回来时重建下雨动画（离屏期间 CABasicAnimation 会被暂停）
    [self.panel refreshRain];
    [self applyTransform];
    // ★ 注册传感器订阅者 -> 空间场景观察角（与手动旋转共同驱动）
    //   按 self 作为 owner，切页时旧页移除、新页加入，硬件不反复启停。
    __weak typeof(self) ws = self;
    [[FLWMotion shared] startWithParallax:^(CGFloat roll, CGFloat pitch) {
        __strong typeof(ws) s = ws; if (!s) return;
        [s.panel setParallaxRoll:roll pitch:pitch];
    } owner:self];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [[FLWMotion shared] stopForOwner:self];
}

- (void)setPageIndex:(NSInteger)pageIndex {
    _pageIndex = pageIndex;
    if (self.panel) self.panel.pageIndex = pageIndex;
}

#pragma mark - 系统相册选择（上传背景）
- (void)imagePickerController:(UIImagePickerController *)picker
didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    // 只接受图片；非图片或取不到则什么都不做，保持原样
    UIImage *img = info[UIImagePickerControllerEditedImage] ?: info[UIImagePickerControllerOriginalImage];
    if (!img) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    [self.panel setCustomBackgroundImage:img];
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    // 用户取消：不做任何改动
    [picker dismissViewControllerAnimated:YES completion:nil];
}

@end
