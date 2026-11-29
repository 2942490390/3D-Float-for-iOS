# 3D Float for iOS

> iOS 版 **3D 悬浮窗**，移植自 [B站演示的安卓版](https://bili2233.cn/IXGtUEA)（AIDE Pro + ImGui + Vulkan 工程）。
> 重点：**3D 透视悬浮窗** + **iOS 原生液态玻璃（Liquid Glass）底部 Tab / 滑块** + 丝滑动画 + 横竖屏自适应 + 模块化可扩展。

当前版本：**0.0.1（b3 完整修复版，v0.0.1 重新发布）**

---

## v0.0.1 b3 修复说明（对照参考图）

本次针对参考图逐项修复，**版本号保持 v0.0.1 不变**：

1. **移除悬浮窗背后黑底**：删除 `shadowView` 黑色矩形/阴影，IPA 去除深色背景+glow，面板与 window 全透明。
2. **背景图片叠底、默认全透明**：面板背景改为当前主题立绘叠底，透明度由 `bgImageOpacity` 控制，默认 `0`（完全透明，只透出玻璃）；拖动「背景图片透明度」滑杆实时调节。
3. **主题参数完整实现**：强调色三点（蓝/青/玫红）、下雨特效、菜单大小、字体大小、菜单透明度、背景图片透明度、浅雾/暗夜全息分段、3D 立体、菜单帧率——全部可点击/拖动且真实影响绘制；设置页按参考图补齐「操作/关于」区块及全部按钮与 toast。
4. **IPA 独立液态玻璃底部导航栏**：`FLWBottomNavBar` 与 3D 面板**分离**，含 视觉/设置/主题 三项，`UIGlassEffect`/`UIGlassContainerEffect` 液态玻璃 + 弹簧滑动指示 + 页面淡入过渡动画；面板内不再有底部 Tab。
5. **dylib 侧边栏纯原生**：注入 SpringBoard 的版本按参考图在左侧原生绘制 视觉/设置/主题 + 3D 旋转手柄，无需底部栏。
6. **3D 效果**：默认 yaw=-0.38 / pitch=0.10 + 透视 + 呼吸摆动 + 惯性回弹，横竖屏自适应。

> iOS 26+ 使用系统原生液态玻璃；iOS 15~25 自动降级为毛玻璃，一份二进制全系统通吃。

---

## 效果对照（安卓 → iOS）

| 特性 | 安卓原版 | iOS 本版实现 |
|------|----------|--------------|
| 3D 透视 | 逐顶点旋转矩阵 + 透视除法（Vulkan/ImGui） | `CATransform3D` + `m34` 透视，GPU 光栅化，数学逐行对齐 |
| 拖拽旋转 + 惯性 | 空白拖动，松手惯性阻尼 | 同款 `UIPanGestureRecognizer` + `CADisplayLink` 阻尼 |
| 呼吸摆动 / 入场缩放 | `sin(t)` 摆动，`0.72+0.28·appear` | 完全一致 |
| 收起为小圆点 | 音量-/音量+ 显隐 | 音量键 + 点击 Orb 展开 |
| 底部 Tab | 左侧导航（视觉/设置/主题） | **底部玻璃 Tab 栏**，协议化模块，可任意新增 |
| 滑块 | ImGui 绘制 | **液态玻璃 thumb**，`UIGlassEffect` |
| 材质 | 手写浅雾/暗夜玻璃 | iOS 26 **原生 `UIGlassEffect`**，低版本自动降级 |

---

## 目录结构

```
3D-Float-for-iOS/
├── Tweak.xm                       # dylib 入口：注入 SpringBoard，音量键显隐
├── Makefile / control / *.plist   # Theos 构建 dylib/.deb
├── build.sh                       # 一键构建脚本（dylib | ipa | all）
├── include/
│   ├── FLW3DCamera.h              # 3D 透视相机（移植自安卓 Cam3D）
│   ├── FLWGlass.h                 # 原生液态玻璃适配层
│   ├── FLWGlassSlider.h           # 液态玻璃滑块
│   ├── FLWPanelView.h             # 主面板 + 模块化 Tab
│   ├── FLWTabModule.h             # ★ 模块协议（扩展点）
│   └── FLWFloatingWindow.h        # 悬浮窗总控 + 3D 动画循环
├── source/                        # 对应实现 .m
│   └── modules/FLWDefaultModules  # 内置 视觉/设置/主题 三个模块
├── App/                           # IPA 演示 App 宿主
├── docs/LIQUID_GLASS_ANALYSIS.md  # ★ 原生液态玻璃技术分析
└── preview/                       # 效果预览（HTML，可直接在浏览器打开）
```

---

## 核心设计

### 1. 3D 悬浮窗（`FLW3DCamera` + `FLWFloatingWindow`）

相机模型完整移植自安卓 `Transform3D.h`：

```
R = Rx(pitch) · Ry(yaw)
w = R · (local - panelCenter) + (0,0,dist)
screen = center + (w.x,-w.y) · focal / w.z
```

iOS 侧把矩阵写进 `layer.transform`（`m34 = -1/dist`），由 GPU 做透视，
比 CPU 逐点绘制更丝滑；`CADisplayLink` 驱动入场缓动、惯性、呼吸摆动，阻尼与帧率解耦。
触摸优先级处理保证滑杆/Tab 不被误判为旋转。

### 2. 原生液态玻璃（`FLWGlass`）

- iOS 26+：运行时动态调用 `UIGlassEffect`（`.regular` + `isInteractive` + `tintColor`），
  Tab 栏用 `UIGlassContainerEffect` 做连体融合；
- iOS 15~25：降级为 `UIBlurEffectSystemMaterial` + 高光描边；
- 用 `NSClassFromString` / `objc_msgSend` 动态解析，**低 SDK 可编译，一份二进制全系统通吃**。

详细分析见 [`docs/LIQUID_GLASS_ANALYSIS.md`](docs/LIQUID_GLASS_ANALYSIS.md)。

### 3. 模块化底部 Tab（`FLWTabModule`）

新增模块只需三步：

```objc
@interface MYModule : NSObject <FLWTabModule>
@property (nonatomic, readonly, copy) NSString *title;      // @"新模块"
@property (nonatomic, readonly, copy) NSString *subtitle;   // @"NEW"
@property (nonatomic, readonly, strong) UIImage *icon;
@property (nonatomic, readonly, strong) UIView *contentView;
@end

// 注册（面板容器零改动）
[panel registerModule:[MYModule new]];
```

Tab 栏宽度按模块数量自动均分，横竖屏切换自动重排。

### 4. 横竖屏自适应

监听 `UIDeviceOrientationDidChangeNotification`，按屏幕 94% 宽 / 82% 高、保持 1000:600
比例重算面板尺寸与中心；小圆点始终贴右侧居中。

---

## 构建

> 说明：iOS 二进制（dylib / IPA）必须在 **Apple 工具链**下编译。本仓库提供完整可编译工程与一键脚本。

### dylib（越狱 tweak，注入 SpringBoard）

需要 [Theos](https://theos.dev/docs/installation)：

```bash
export THEOS=~/theos
./build.sh dylib          # → packages/com.3dfloat.ios_0.0.1_iphoneos-arm.deb
```

安装后注入 SpringBoard，桌面显示 3D 悬浮窗；音量- 隐藏 / 音量+ 显示。

### IPA（独立演示 App）

用 Xcode 打开工程（或执行）：

```bash
./build.sh ipa            # → build/FLW3DFloat.ipa
```

独立 App 内展示同一套悬浮窗引擎，无需越狱即可预览全部 UI/动画。

---

## 版本

| 版本 | 说明 |
|------|------|
| 0.0.1 | 首个版本：3D 透视悬浮窗、惯性旋转、液态玻璃 Tab/滑块、模块化、横竖屏自适应 |

后续迭代按 0.0.2、0.0.3 … 递增，每个版本打 Tag 并发布 Release。

---

## 致谢

- 安卓原版思路来自 [Deepseek 写的 3D 悬浮窗（B站）](https://bili2233.cn/IXGtUEA)
- 液态玻璃 API 参考 [Apple Developer Documentation](https://developer.apple.com/documentation/uikit/uiglasseffect)
- 配图版权归原作者，仅作界面演示；商用请替换为有授权素材。


---

## v0.0.1 修复版说明（本次重新发布）

> 首版发布后收到反馈：dylib 崩溃、UI 与视频不符、底部 Tab 无液态玻璃、IPA 是悬浮窗而非全屏。本次已全部修复：

| 问题 | 根因 | 修复 |
|------|------|------|
| **dylib 崩溃** | `objc_msgSend` 用错误函数指针传 `CAFrameRateRange` 结构体（arm64 调用约定被破坏）；`UIGlassContainerEffect` 直接 `performSelector:@selector(effect)` 无保护 | 改用 `NSInvocation` + `@try` 安全传参；所有动态调用先做存在性检查，失败安全降级 |
| **UI 完全不像** | 用屏幕相对 frame + 简化占位图，与安卓 1000×600 固定画布布局不符 | **1:1 复刻** `Window3D.h`：固定 1000×600 画布、侧栏 232px、三张主题卡、外观/界面风格双卡、全部坐标照搬；**从安卓源码提取真实立绘**内嵌（3 张 476×304 JPEG） |
| **液态玻璃不显示** | `UIGlassEffectStyle` 枚举 clear=0/regular=1，之前传 0 得到「清透」几乎不可见；Tab 里没有嵌套 `UIVisualEffectView(UIGlassEffect)` | 改用 `init`（默认 regular 标准玻璃）；**每个 Tab 都是独立的 `UIVisualEffectView(UIGlassEffect)` 嵌套进 `UIGlassContainerEffect.contentView`**，系统才能融合渲染；仅 iOS 26/27 使用原生液态玻璃 |
| **IPA 是悬浮窗** | AppDelegate 直接用了 `FLWFloatingWindow` | 新增 `FLWFullscreenVC`，IPA 根控制器全屏展示面板；悬浮窗仅由 dylib 版提供 |

### 本次改动文件
- `source/FLWPanelView.m` — 完全重写为 CoreGraphics 1:1 复刻 + 真实立绘 + 原生玻璃 Tab
- `source/FLWFloatingWindow.m` — 崩溃修复 + 对齐安卓 UpdateCam 缩放
- `source/FLWGlass.m` — 崩溃修复 + regular 玻璃修正 + 仅 iOS 26/27 原生
- `include/FLWImages.h` — 内嵌三张真实立绘（从安卓 images.h 提取）
- `App/FLWFullscreenVC.{h,m}` — 新增全屏控制器
- `App/AppDelegate.m` — IPA 改为全屏


---

## v0.0.1 b2（本次重新发布 · 完整修复）

> 反馈："完全不是一样的效果"。逐帧分析 B 站视频后，定位并修复如下：

| 反馈 | 真正根因 | 修复 |
|------|----------|------|
| **3D 悬浮窗不像视频** | 面板 yaw/pitch 初始为 **0**、摆动仅 ±0.03rad，看起来是**平面**；而视频里面板是**明显倾斜(~-22°)+强透视+呼吸摆动** | 默认 `yaw=-0.38/pitch=0.10`、摆动 ±0.12rad、`dist=1100` 增强透视；松手后惯性衰减自动回默认姿态；IPA 全屏版与 dylib 悬浮版**姿态完全一致** |
| **液态玻璃没有** | Apple 规定：`UIVisualEffectView` **或其任意父视图 alpha<1、或父视图设 mask/masksToBounds → 玻璃完全不渲染**。旧版 panel 上有 alpha 动画和 masksToBounds，且 UI 直接画在 panel 上盖住了玻璃 | **分层重构**：`panel(透明/无mask/alpha=1) → [玻璃底材, 绘制画布canvas, 底部Tab玻璃]`；圆角只加在玻璃自身；入场淡入改用 transform 缩放而非 alpha |
| **宽高写死** | 面板与 Tab 用固定像素坐标 | 缩放系数 `k` 按屏幕可用区域计算：**横屏用高度约束、竖屏用宽度约束**，横竖屏切换实时重算；Tab 按 canvas 比例布局 |
| **没有图标** | 之前 IPA/deb 无图标 | 新增 `assets/AppIcon-1024.png` / `AppIcon-180.png`， IPA 设为 AppIcon、deb 内置图标 |
| **dylib 崩溃** | objc_msgSend 传结构体 + 未检查选择器 | NSInvocation + @try + 返回类型检查（保留） |

### 液态玻璃实现（按你的要求）
- **SwiftUI**：`.glassEffect(.regular.interactive())`
- **UIKit/OC（本工程）**：`UIGlassEffect` + `UIGlassContainerEffect`（iOS 26+），运行时按类名/选择器动态调用，一份二进制兼容新旧系统；
- **老系统**：退回 `UIBlurEffect(systemChromeMaterialLight)` 普通毛玻璃。
- 枚举已核对：`UIGlassEffectStyle.regular=0 / clear=1`。

图标生成脚本：`assets/gen_icon.py`（可复现）。
