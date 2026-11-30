# 3D Float for iOS

> 把安卓端「3D 悬浮窗」移植到 iOS 的完整工程，使用 Objective-C 编写。
> 安卓原版基于 AIDE Pro + ImGui + Vulkan；本项目用 UIKit / CoreAnimation 重新实现，保留 3D 透视交互，并按 iOS 原生控件习惯重做界面。

## 这是什么

一个悬浮在桌面 / 其他 App 之上的 **3D 透视面板**。可拖拽旋转、带惯性阻尼与呼吸摆动，收起后是一个小圆点。面板内集成了 **视觉 / 设置 / 主题** 三个模块，所有开关、滑块、主题切换都真实生效。界面采用 iOS 原生液态玻璃材质，横竖屏自适应。

同一套引擎提供两种交付形态：

| 形态 | 说明 | 底栏 |
| --- | --- | --- |
| **dylib**（`libFLW3DFloat.dylib`） | 注入 SpringBoard / 宿主 App，桌面显示悬浮球；悬浮窗只在球与面板区域响应触摸，其余点击穿透给宿主 | 无底栏，用面板自带侧栏 / 顶栏 |
| **IPA**（`3D-Float-for-iOS_0.0.1.ipa`） | 独立演示 App，无需越狱即可体验全部功能 | 系统原生 `UITabBarController`（iOS 26+ 自动渲染液态玻璃） |
| **deb**（`com.3dfloat.ios_0.0.1_iphoneos-arm.deb`） | 打包好的越狱安装包，注入 SpringBoard | 同 dylib |

## 核心特性

- **3D 透视面板**：`CATransform3D` + `m34` 透视投影，拖空白处旋转（yaw / pitch），松手惯性衰减，空闲时轻微自动摆动，入场缩放淡入；绿色按钮视角复位。
- **裸眼 3D 空间场景**：前景人物与背景分层放置在不同 z 深度，由 `CoreMotion` 陀螺仪姿态 + 手动旋转共同驱动视差，产生景深；传感器不可用时静默降级，不影响主流程。面板本体 3D 旋转保留，「3D旋转」为只读角度指示。
- **主题系统**：晴绿 / 薄雾 / 樱白三套主题；应用图标与主题背景一一对应（由主题立绘裁切生成）。支持上传自定义背景图——**仅在选择图片后才生效，取消无任何变化**。
- **原生液态玻璃**：iOS 26+ 运行时动态调用 `UIGlassEffect` / `UIGlassContainerEffect`；低版本自动降级为系统材质。动态解析符号，一份二进制兼容多系统版本。
- **完整交互**：强调色、下雨特效、菜单大小 / 字体 / 透明度、背景叠底、浅雾 / 暗夜、载入配置、帧率显示——均可操作且真实影响绘制。
- **模块化 Tab**：`FLWTabModule` 协议定义扩展点，新增功能页只需实现一个类并注册，面板容器零改动。
- **全局状态同步**：`FLWThemeStore` 单例让 dylib 悬浮窗与 IPA 三个 tab 共享同一份主题 / 参数状态，任意页面切换即时同步并持久化到 `NSUserDefaults`。
- **横竖屏自适应**：按屏幕比例重算面板尺寸与中心，横屏侧栏 / 竖屏顶栏自动切换。

## 目录结构

```
3D-Float-for-iOS/
├── Tweak.m                      # dylib 入口：注入后仅显示悬浮球，音量键显隐
├── Makefile / control / com.3dfloat.ios.plist   # Theos / deb 打包配置
├── build.sh / build-linux.sh    # 一键构建脚本（dylib | ipa | all）
├── App/                         # IPA 演示 App 宿主
│   ├── main.m / AppDelegate     # 应用入口，调用 [FLWFloatingWindow show]
│   ├── FLWTabBarController      # 系统原生底栏（视觉 / 设置 / 主题）
│   └── Info.plist               # 动态图标配置
├── include/                     # 对外头文件
│   ├── FLWFloatingWindow.h      # 悬浮窗总控 + 3D 动画循环
│   ├── FLWThemePanelView.h      # 统一 AETHER 面板视图
│   ├── FLWNativePageVC.h        # IPA 每个 tab 的宿主控制器
│   ├── FLWThemeStore.h          # 全局主题 / 参数单例
│   ├── FLWMotion.h              # 陀螺仪视差
│   ├── FLWTabModule.h           # 模块协议（扩展点）
│   ├── FLW3DContainer.h         # 3D 容器 + 逆透视命中
│   ├── FLWImages.h / FLWDepthImages.h  # 内嵌图片资源
│   └── ...
├── source/                      # 对应实现 .m
├── assets/                      # 主题立绘、图标、图标生成脚本
└── 修复说明_b27.md ~ b33.md     # 迭代修复记录
```

> 编译产物（IPA / deb / dylib）不在源码仓库内，统一从 [Releases](../../releases) 下载。

## 关键实现说明

### 悬浮窗与事件穿透（dylib）

`FLWFloatingWindow` 用一个高 `windowLevel` 的 `UIWindow` 承载面板。自定义窗口的 `hitTest:` 只让悬浮球与面板区域响应触摸，其余区域返回 `nil`，事件透传给宿主主界面——因此注入后不会挡住桌面 / 宿主 App 的正常操作。

### 面板单窗口单边框

`FLWThemePanelView` 整块面板只有一层液态玻璃边框，内部导航与卡片用半透明色块，避免「嵌套多个窗口」的观感；玻璃底层铺当前主题立绘壁纸（透明度可调），透出后面的屏幕。

### 3D 命中

`FLW3DContainer` 用逆透视几何计算把屏幕触摸点映射回面板平面，任意倾角下都能精确命中控件；落在控件上的手势放弃拖动，因此点击不会误触发旋转、画面也不跳变。

### 状态持久化

`FLWThemeStore` 用 `NSUserDefaults` 保存主题、开关、滑块等参数。dylib 悬浮窗与 IPA 各页面读写同一单例，保证跨页面一致。

## 构建

> 二进制（dylib / IPA）必须在 Apple 工具链下编译；本仓库提供完整可编译工程。

```bash
./build.sh dylib     # 构建动态库 / deb
./build.sh ipa       # 构建独立演示 App
./build.sh all       # 全部构建
```

`build-linux.sh` 为适配 linux 环境的构建入口，产物结构一致。

## 安装与使用

- **越狱设备**：安装 deb 包（或注入 dylib 到 SpringBoard），桌面出现悬浮球；音量 + 展开 / 音量 − 收起。
- **未越狱设备**：安装 IPA 演示 App，用系统底栏在视觉 / 设置 / 主题三页间切换。
- 点击绿色按钮复位视角；在设置页可切换浅雾 / 暗夜、调节各项参数；主题页点击卡片换主题，也可上传自定义背景图。

## 版本与下载

当前版本 **v0.0.1**（tag `v0.0.1`）。编译产物请到 [Releases](../../releases) 下载；迭代修复细节见仓库内 `修复说明_b27.md` ~ `修复说明_b33.md`。

## 来源

移植自 B 站演示的安卓版 3D 悬浮窗（AIDE Pro + ImGui + Vulkan 工程）。iOS 侧为独立重写实现。
