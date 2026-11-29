# iOS 原生液态玻璃（Liquid Glass）技术分析

> 目标：让底部 Tab 与滑块使用 **iOS 原生液态玻璃**，并在 3D 变换下依然保持丝滑、
> 横竖屏自适应。本文档说明「是什么 / 怎么用 / 本项目如何落地 / 兼容性」。

---

## 1. 什么是液态玻璃

液态玻璃是 Apple 在 **iOS 26（WWDC 2025）** 引入的全新系统材质，特征是：

- **折射（refraction）**：材质会采样其后方内容并做光学折射，边缘弯曲明显；
- **动态高光**：随设备倾斜、手指交互产生流光；
- **连体融合**：相邻玻璃元素靠拢时会像水滴一样融合；
- **交互反馈**：`isInteractive = true` 时按压会产生形变与高光响应。

在 UIKit 里对应两个原生类（无需 SwiftUI 即可使用）：

| 类 | 作用 | 关键 API |
|----|------|----------|
| `UIGlassEffect` | 单个玻璃材质，继承自 `UIVisualEffect` | `init(style:)` → `.clear` / `.regular`；`isInteractive`；`tintColor` |
| `UIGlassContainerEffect` | 把多个玻璃元素合成一个连续效果 | 赋给 `UIVisualEffectView.effect` |

官方定义（Apple Developer Documentation）：
- `UIGlassEffect`：iOS 26.0+ / iPadOS 26.0+ / Mac Catalyst 26.0+ / tvOS 26.0+
- `UIGlassEffect.Style`：`clear`（清透）、`regular`（标准）
- 属性：`var isInteractive: Bool`、`var tintColor: UIColor?`

SwiftUI 侧对应的是 `.glassEffect(_:in:)` 与 `GlassEffectContainer`，本工程为兼容越狱
dylib（Objective-C / 低 SDK 编译）选用 **UIKit 方案**。

---

## 2. 原生用法（iOS 26 标准写法）

```objc
// 单个玻璃胶囊 / 滑块 thumb
UIGlassEffect *glass = [[UIGlassEffect alloc] initWithStyle:UIGlassEffectStyleRegular];
glass.isInteractive = YES;        // 交互形变
glass.tintColor = [UIColor colorWithRed:0.2 green:0.5 blue:1.0 alpha:0.15];

UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:glass];
v.layer.cornerRadius = 26;
v.layer.masksToBounds = YES;
```

```objc
// Tab 栏：多个玻璃元素连体融合
UIGlassContainerEffect *container = [[UIGlassContainerEffect alloc] init];
UIVisualEffectView *bar = [[UIVisualEffectView alloc] initWithEffect:container];
// 把每个 tab item 的玻璃加进 bar.contentView，系统自动融合
```

---

## 3. 本工程的落地方式：`FLWGlass` 适配层

越狱 tweak 有一个现实约束：**通常用较低 iOS SDK 编译**（本工程 target 用 iOS 15.5 SDK），
否则在老设备上会因链接了 iOS 26 符号而崩溃；但 iOS 26 的头文件在低 SDK 里根本不存在。

因此本项目在 `source/FLWGlass.m` 中采用 **运行时动态解析（runtime lookup）**：

```objc
Class glassClass = NSClassFromString(@"UIGlassEffect");   // 有类 = iOS 26+
if (glassClass && [glassClass instancesRespondToSelector:
                   NSSelectorFromString(@"initWithStyle:")]) {
    // 用 NSInvocation 传 style 原始整数（0=regular, 1=clear），
    // 再通过 objc_msgSend 设置 isInteractive / tintColor
}
```

这样做的好处：

1. **一份二进制通吃**：iOS 26 真机自动用原生液态玻璃；iOS 15~25 自动降级；
2. **低 SDK 可编译**：源码不出现任何 iOS 26 独有类型/选择器常量（用字符串代替）；
3. **安全降级**：任何一步拿不到类/方法都回退，绝不崩溃。

降级材质选用 `UIBlurEffectStyleSystemMaterial`（iOS 13+ 自适应浅/深色毛玻璃），
它是最接近液态玻璃观感的系统材质，并叠加 `FLWApplyGlassHighlight` 的白色高光描边 +
顶部渐变，尽量还原边缘折射亮线。

能力矩阵：

| 系统 | Tab 栏 / 滑块材质 | 连体融合 |
|------|------------------|----------|
| iOS 26+ | 原生 `UIGlassEffect`（regular + interactive + tint） | `UIGlassContainerEffect` |
| iOS 15~25 | `UIBlurEffectSystemMaterial` + 高光描边 | 单容器毛玻璃 |

---

## 4. 为什么这样设计能「丝滑」

1. **GPU 端 3D**：面板变换走 `CATransform3D`（含 `m34` 透视），由 GPU 光栅化，
   不是 CPU 逐点绘制，因此 120ProMotion 下依然稳定（`preferredFrameRateRange` 80~120）。
2. **每帧驱动**：`CADisplayLink` 统一推进入场缓动、惯性阻尼、呼吸摆动，
   阻尼系数 `pow(0.0015, dt)` 与帧率无关，快慢设备表现一致。
3. **触摸优先级**：`gestureRecognizer:shouldReceiveTouch:` 让滑杆/Tab 等控件优先响应，
   只有面板空白处才触发旋转，避免误触，交互手感与安卓版一致。
4. **惯性可调**：松手速度换算成角速度并衰减，带出「甩动后继续转」的顺滑感。

---

## 5. 3D 透视数学（与安卓版逐行对齐）

相机模型移植自安卓 `Transform3D.h` 的 `Cam3D`：

```
R = Rx(pitch) · Ry(yaw)
世界坐标 w = R · (局部坐标 - 面板中心) + (0,0,dist)
屏幕坐标   = center + (w.x, -w.y) · focal / w.z
```

- `m34 = -1/dist` 让 `CATransform3D` 具备同样的透视强度；
- `dist` 越小透视越夸张；`focal = dist · k · (0.72 + 0.28·appear)` 实现入场缩放；
- `Unproject` 用平面法线 `R·(0,0,1)` 反解命中点（预留给需要精确拾取的场景）。

---

## 6. 已知限制与建议

- 原生液态玻璃的**折射质量依赖系统**；越狱设备上若用了旧的 `UIGlassEffect` 私改版，
  表现可能与真机 iOS 26 略有差异，属正常。
- 低版本降级的毛玻璃**没有真实折射**，只是高斯模糊 + 高光，这是系统能力上限，非 bug。
- 若部署到 iOS 26 且希望 SwiftUI 原生融合，可把 `FLWGlassContainerView` 换成
  `GlassEffectContainer { ... .glassEffect(.regular.interactive()) }` 包装。

---

## 参考

- Apple: [UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect)
- Apple: [UIGlassEffect.Style](https://developer.apple.com/documentation/uikit/uiglasseffect/style)
- Apple: [UIGlassContainerEffect](https://developer.apple.com/documentation/uikit/uiglasscontainereffect)


---

## 7. v0.0.1 修复版：踩坑记录（重要）

本次修复了三个真实设备上暴露的问题，写在这里供后续迭代参考：

1. **`UIGlassEffectStyle` 枚举顺序**：Apple 文档列出 `.clear` 在前、`.regular` 在后，
   因此 ObjC 枚举 `clear=0, regular=1`。首版传 `0` 得到的是「清透」玻璃，几乎不可见，
   看起来像「没有液态玻璃」。修复：默认用 `[[UIGlassEffect alloc] init]`（即 regular）。

2. **连体玻璃必须有嵌套的玻璃子元素**：`UIGlassContainerEffect` 只负责把
   `UIVisualEffectView.contentView` 里**嵌套的、配置了 `UIGlassEffect` 的
   `UIVisualEffectView`** 融合渲染。首版在容器里放的是普通 UIView，所以什么都没融合。
   修复：每个 Tab item 改为独立 `UIVisualEffectView(UIGlassEffect)` 再嵌套进容器。

3. **动态调用 struct 参数会崩**：`setPreferredFrameRateRange:` 的参数是结构体，
   用 `objc_msgSend` 强转函数指针调用会破坏 arm64 的 struct 传参约定导致崩溃。
   修复：统一用 `NSInvocation`，并包 `@try/@catch`；所有运行时调用先
   `respondsToSelector:` / `instancesRespondToSelector:` 检查。

> 按需求，原生液态玻璃**只在 iOS 26 / 27** 上启用；更低版本用干净的浅色材质兜底，
> 不会出现首版那种「变灰发暗」的观感。
