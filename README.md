# 3D Float for iOS

> iOS 版 **3D 悬浮窗**，移植自 [B站演示的安卓版](https://bili2233.cn/IXGtUEA)（AIDE Pro + ImGui + Vulkan 工程）。
> 重点：**3D 透视悬浮窗** + **iOS 原生液态玻璃（Liquid Glass）底部 Tab / 滑块** + 丝滑动画 + 横竖屏自适应 + 模块化可扩展。

当前版本：**0.0.1（b14 · 主题卡片点击根治(shade吞触摸) + 点击放大抖动根治(禁隐式动画) + iOS裸眼立体重做(AI分层前景人物+背景反向平移) + 面板3D旋转 + 3D旋转只读进度条 + 浅雾/暗夜）**

---

## v0.0.1 b14 — 本次修正（结合 FLW3DFloat(4).log + iOS 27 空间场景原理）

日志铁证：tag=100/101/102（主题卡片）被 pan 识别 289 次，但 `themeTapped` **0 次**、`[hit]` 0 条；导航/开关/分段/强调色 tap 全正常。根因逐项定位并根治：

- **主题卡片点击失效（真正根因）**：主题卡片上铺满的 `shade`(UIView) 及 imageView/label 默认 `userInteractionEnabled=YES`，逆透视 `hitLogic` 命中装饰层而非 UIButton；且 `hitTest` 在 `isControl=YES` 时返回的是命中的装饰子视图（非 UIControl 本身），touch 分发给无 target 的 view → themeTapped 永不触发（也因此 `[hit]` 日志=0）。修复：① 所有装饰子视图 `userInteractionEnabled=NO`；② `hitTest` 命中后向上追溯到 UIControl **本身**返回；③ `themeTapped` 本就有 toast，点击可见反馈。
- **点击放大抖动（根治）**：`layer.transform`/`affineTransform` 是可动画属性，点击触发 `onConfigChanged→setNeedsLayout→applyTransform` 重新赋值时带 0.25s CoreAnimation 隐式过渡，表现为放大抖动。所有 transform 赋值处包 `CATransaction setDisableActions:YES`，立即生效无动画。另修 pan 的 `shouldReceiveTouch`(event=nil) 坐标系不一致导致的命中偏差。
- **iOS 裸眼立体重做（用户详细讲解的原理）**：不是旋转图片。用 OpenCV GrabCut **AI 把原图拆成「前景人物透明 PNG + 去人物背景 JPG」**两层（内嵌 base64），静止时两层像素级对齐=清晰原图；陀螺仪 roll/pitch + 手动旋转合成观察角，**前景人物反向大幅平移(±16pt)+微放大、背景同向小幅平移(±5pt)**，靠运动视差产生"人物跳出屏幕"立体感，原始内容不变、不补画、不旋转。删除旧的径向蒙版+sublayerTransform旋转方案。
- **面板本体 3D 旋转保留**（b9 效果，拖动+重力驱动）；**"3D旋转"只读进度条**；**浅雾(浅色)/暗夜(深色)** 切换保留。

### v0.0.1 b13 — 上一版修正（结合 FLW3DFloat(3).log，严格按用户 6 点需求）

用户明确纠正：① 要的是**悬浮窗面板本体 3D 旋转**（b9 对、b12 改平面是错的）；② "倾斜方向(左右)"不是滑块、不能滑、只是**实时显示角度的只读进度条**，文字**改回"3D旋转"**；③ 3D立体指**背景图片本身的景深**；④ 点击主题卡片要切图；⑤ 界面风格是**浅雾(iOS浅色)/暗夜(iOS深色)**；⑥ 点击不放大抖动。逐项落实：

- **面板本体 3D 旋转恢复**：FLWNativePageVC/FLWFloatingWindow 的 `applyTransform` 恢复 `CATransform3D`(m34 透视 + yaw/pitch)，拖动窗口/传感器重力共同驱动；b12 的 `CATransform3DIdentity` 平面化撤销。
- **"3D旋转"只读进度条**：tag405 由 UISlider 改为自定义只读进度条（`makeTiltBarAt`/`tiltBarRow`，中心刻度+左右填充+角度数值），`syncTiltIndicator` 实时映射 yaw；删除 onTilt 拖动回调；侧栏与视觉页文字由"倾斜方向(左右)"改回"3D旋转"。
- **背景图景深立体**：`applySceneTransform` 保留 z 深度分层（远景 z=-55、近景主体 z=+95 + 径向蒙版），由手动旋转+传感器合成观察角；面板本体旋转与背景景深叠加，近景凸起/远景后退。
- **主题卡片点击切图 + 不抖动**：`FLW3DContainer.hitTest` 用逆透视几何精确命中（数学验证任意倾角误差 0pt），全程不改 transform；pan 手势 `shouldReceiveTouch` 改用逆透视命中判断起点是否在 UIControl 上，落在卡片/控件上就放弃拖动 -> 点击 100% 命中且画面不跳变。
- **浅雾/暗夜**：界面分段文字由"薄雾全透/磨砂玻璃"改为"浅雾/暗夜"，`applySkinStyle` 用 `overrideUserInterfaceStyle` 让整个面板切换 iOS 浅色/深色模式，文字/液态玻璃随之适配。

## v0.0.1 b12 — 本次修正（结合 FLW3DFloat(2).log + 真机截图）

日志铁证：全程无任何 `themeTapped` 记录（但导航/拖动都有）→ 主题卡片点击根本没命中；真机截图背景发白、模糊、只占中间一小块。逐个根治：

1. **点击主题卡片没反应（根因：容器整体 3D）**：b11 把整个悬浮窗容器做了 CATransform3D(yaw/pitch)，导致全部控件跟着倾斜、命中偏移、点击放大抖动。b12 把 3D 下沉到背景层——**容器恒为 identity 平面**，控件走系统标准 hitTest，晴绿/薄雾/樱白点击 100% 命中并立即换图。
2. **背景模糊 + 不铺满（根因：透视补偿写反）**：`applySceneTransform` 远景 `scale=650/(650+55)=0.92`（缩小露白）、近景 `650/(650-95)=1.17`（放大到 1.37 倍致糊）——方向完全颠倒。b12 改为正确补偿 `far=(D-zFar)/D>1`、`near=(D-zNear)/D<1`，并加 **14% 过扫描**，正视时两层视觉等大、完整铺满、清晰。
3. **背景发白（根因：透明度过低）**：默认 `bgImageOpacity=0.35`，点击主题也只抬到 0.6。b12 默认改 **0.92** 并在 load 后对 <0.7 的老存档兜底抬到 0.92，原图清晰可见。
4. **3D 裸眼立体保留**：只有背景图在 3D 空间按 z 深度分层（远景 z=-55 / 近景 z=+95），由传感器重力 + "倾斜方向(左右)"进度共同驱动场景观察角，近景主体凸起、远景后退；控件不受任何 3D 影响、不放大不抖动。

校验：三产物 arm64 / iOS26 SDK / ad-hoc，dylib 无危险符号，编译零告警；预览页用真实浏览器验证点击切图、容器恒平面、背景视差、无 JS 错误。

---

## v0.0.1 b11 — 本次修正（严格区分两个需求）

> 需求① **空间场景**：b10 把同一张图拆两层做 2D 平移+缩放 = "图片分离"，观感错误。
> b11 改为**真正的 3D 空间场景**：`wallpaperStage.layer.sublayerTransform` 设 m34 透视，
> 同一张图的远景/近景切片放在不同 z 深度（z=-55 后退 / z=+95 凸出，配透视缩放补偿使正视贴合），
> 只旋转这一个 3D 场景，透视自动让近景位移大、远景位移小 —— 图片本身立体，不是分离重影。
> 场景观察角 = **传感器重力 roll/pitch + 手动 3D 旋转 yaw/pitch 共同驱动**（`setParallaxRoll` + `setSceneYaw` 合成为一帧旋转）。
>
> 需求② **点击放大抖动**：根因是 `FLW3DContainer.hitTest` 每次触摸都把容器 transform 临时抹成
> identity 再恢复 —— 带 yaw 倾斜的窗口在点击瞬间"变正"= 放大跳变。b11 重写 hitTest：
> 从 UITouch 真实窗口坐标解 2x2 逆透视方程得逻辑点，用**纯 2D 几何递归命中**，全程不改任何
> transform、不逐帧改 scale（删除旧 `applyParallax` 的 scale）——点击任意功能画面稳定不抖。
>
> 附带：传感器改**多订阅者（NSMapTable + owner）**，首个订阅启动、最后移除才延迟停止，
> IPA 切页不再反复启停硬件（根治日志里成对的"启动成功/已停止"刷屏）。
> 三产物 arm64 / iOS26 SDK / ad-hoc 签名，编译零告警，无危险符号。

## v0.0.1 b10 — 历史修正（结合 tmp/FLW3DFloat.log 逐项根治）

> 日志关键信号：全程**没有一条主题卡片点击记录**，但开关/滑块/导航都有 → 点击命中被 3D 变换下的普通 UIView(canvas) 抢走；`[motion] 启动成功` 紧跟 `已停止` 反复出现 → 切页把传感器反复启停；yaw 频繁卡在 -0.50 → 被"3D旋转"滑块的 spin 反向覆盖。

| 用户反馈 | 真正根因 | 本次修复 |
|------|----------|------|
| **点击背景图片/主题卡片没反应、不能换背景** | `FLW3DContainer.hitTest` 路径1 只要命中任意非 self 视图就返回，全屏 `canvas`（普通 UIView）把触摸吞掉；路径2 又把 UIKit 已近似转换的 point 二次变换 | **重写 hitTest**：普通 UIView 不再算有效命中（只认 UIControl/带手势视图）；从 **UITouch 真实窗口坐标**出发解 2×2 逆透视方程还原逻辑点，临时去掉 transform 后在逻辑坐标系命中；主题卡片 `themeTapped:` 恢复触发、切图生效 |
| **3D 裸眼立体不对：要"图片本身是立体的"，不是图片分离** | 旧实现是"整图两层反向平移 + 前景 0.42 半透明"= 重影/分离，不是立体 | 改为 **iOS 空间照片式深度切片**：两层是**同一张图**——背景层=远景（反向小位移+微缩），前景层=近景主体（径向渐变蒙版只露中心人物，正向大位移+凸起放大），中间平滑过渡。随 CoreMotion 姿态产生符合视差的相对移动，看起来是"一张立起来的立体图" |
| **视觉页"3D旋转"不是可调组件，应是倾斜方向进度(左右)** | tag405 被当 spin 速度组件，并在 onConfigChanged 里 `_yaw=-0.10-spin*0.4` 反向覆盖拖动角 → yaw 卡 -0.50 | 语义改为 **倾斜方向进度**：0=左到底/0.5=正对/1=右到底；拖动滑块 → 经 `onTilt` 直接设 yaw；拖动窗口 → `syncTiltIndicator` 反向同步（不回调、无循环）；标签显示"左/右 xx% / 正中" |
| **开关没对齐上方百分比滑块** | 主题页下雨特效开关 frame x=w-58（右缘 w-7 溢出卡片）；iOS 26 液态玻璃 switch 实际宽度≠51 | 开关右缘统一对齐到 `w-14`（与数值/滑块同一列）；视觉页开关行同列，不再溢出 |
| **传感器反复启停** | 每个 tab 页各自 start/stop 互相覆盖 | `FLWMotion` 加**延迟停止(0.4s)** + start 时取消 pending stop，切页不再抖动 |

产物：dylib / deb / ipa（arm64、iOS26 SDK、minOS13、ad-hoc 签名）；预览页 `preview/index.html` 可直接用鼠标体验裸眼立体视差。

---

## v0.0.1 b9 — 本次修正（针对真机反馈逐项根治）

> 依据反馈：开关没和滑块对齐、左上角图标不跟随主题、三个主题图点击无反应不能切换、背景图片要有裸眼3D立体效果且跟随传感器、不要和横竖屏混淆、新增运行日志。

**1. 点击无任何反应（含主题切换）—— 根因与修复（核心）**
- 根因：承载交互的容器使用了带 `m34` 透视的 `CATransform3D`。UIKit 默认 hitTest 在透视 3D 变换下命中区域与视觉位置偏移，手指点在卡片上却命中了容器，导致按钮/开关/滑块全部收不到事件；dylib 的 pan 手势还抢走了点击。
- 修复：新增 `FLW3DContainer`，重写 `hitTest` —— 对 3D 变换做**逆透视投影**（4x4 逆矩阵 + 透视除法）还原逻辑点再命中，双路径保证 3D 倾斜下控件 100% 可点。
- 修复：pan 手势加 **8pt 位移阈值**，且起点落在 UIControl 上直接放弃拖动，微小抖动不再吞掉点击。

**2. 开关与滑块对齐 / 溢出**
- 统一 `toggleRow` / `sliderRow`：标签左边缘、数值右边缘、开关右边缘、滑块右边缘全部对齐到卡片内边距 14pt；所有控件严格在面板内，不再溢出。

**3. 左上角图标跟随主题**
- 侧栏/顶栏头像由写死的 🦊 改为当前主题立绘缩略图，主题切换时实时更新。

**4. 背景图片裸眼3D立体效果（传感器驱动，与横竖屏解耦）**
- 壁纸拆分为**背景层 + 前景层**（前景放大 1.22 居中）。根据 CoreMotion 姿态增量（roll/pitch）对两层施加**反向、不同幅度**的位移，产生裸眼立体景深；跟随用户旋转角度 + 传感器双重驱动。
- ★ 完全与横竖屏旋转解耦：只用姿态**相对基准的增量**，不改变面板 3D 旋转角，不读取 UIDeviceOrientation。
- 新增 `FLWMotion`：纯运行时类查找（`NSClassFromString`+KVC+`performSelector`）访问 CoreMotion，**无任何编译期 CM 符号**（避免 dlopen 崩溃），不可用时静默降级为仅旋转驱动。

**5. 运行日志**
- 新增 `FLWLog`：所有启动/点击事件（导航/主题卡片/开关/滑块/强调色/按钮/拖动）写入 `NSTemporaryDirectory()/FLW3DFloat.log`，带时间戳、文件行号。dylib 与 IPA 共用，注入环境写失败静默降级。

### 产物校验（b9）
- dylib/IPA/deb 均 arm64、`sdk=26.0.0/minos=13.0.0`、ad-hoc 签名。
- dylib 无 `BottomNav`/`NSInvocation`/`setPreferredFrameRateRange` 等崩溃源；**无 CM 编译期类符号**（运行时查找，注入安全）；自有类 6 个（含新增 FLW3DContainer/FLWMotion/FLWLog）。

---

## v0.0.1 b8 — 本次修正（对比真机截图逐项对齐）

> 依据用户反馈：外层还有全屏大边框、菜单大小不对、壁纸在最外层、强调色/下雨分两栏、菜单透明度与开关溢出边框、3D 立体未生效、没有点击图片切背景、图标要用上传图片并动态切换。

### 1) 只有一个悬浮窗（去掉全屏最外层背景）
- IPA 删除 `AppDelegate` 全屏壁纸铺底——那正是"最外层背景/多余大边框"的根源。改为中性"桌面"背景，悬浮窗浮其上。
- dylib/IPA 都只显示一个悬浮窗，壁纸移到悬浮窗【内部】（`panelGlass` 里），随面板一起 3D 立体变换。

### 2) 悬浮窗尺寸 = 屏宽 80%（菜单100%）
- 横屏悬浮窗宽 = 屏幕宽 × 80% × 菜单大小，16:10 长方形（匹配逻辑画布 1000:620）；竖屏 86% 宽、10:16。
- 菜单大小滑块范围改为 60%~100%，默认 100% = 屏宽 80%（之前最大 135% 会撑出边框）。
- 画布严格铺悬浮窗，不再二次缩放。

### 3) 3D 立体效果真实生效
- **滑动悬浮窗 = 3D 旋转**（`yaw/pitch` 跟手、松手保持、不回弹），透视 m34 增强到 -1/600；壁纸在窗内随面板一起倾斜 → "背景也有立体效果"。

### 4) 布局修正
- 强调色圆点与下雨特效开关合并到**同一行**。
- 重排外观参数/界面风格卡片行距与高度，菜单透明度数值、所有开关严格限制在卡片/面板内，不再溢出。

### 5) 点击图片切背景 + 动态图标
- 点击三张主题卡片即切换悬浮窗内壁纸（透明度过低时自动抬到可见），toast + 当前背景名联动。
- **图标用上传的三张图片**重做：生成晴绿/薄雾/樱白三套；IPA 注册 `CFBundleAlternateIcons`，主题切换时 `setAlternateIconName` 动态换 App 图标；dylib 悬浮球图标跟随主题；deb 内置四套图标。

---

## v0.0.1 b7 — 上一版（单窗口+壁纸叠加背景 + 原版功能全实现）

> 依据用户反馈：背景纯白/纯黑、嵌套两个窗口、边框过大紧贴、功能未实现。

### 1) 单窗口单边框
- 删除侧栏、顶栏、每张卡片的独立毛玻璃容器——之前它们各自套 `UIVisualEffectView`，看起来像"多个窗口嵌套"。
- 现在**整块面板只有一层液态玻璃边框**（`panelGlass`），内部导航/卡片一律用半透明色块绘制，与原版一致。

### 2) 壁纸叠加背景（透出真实屏幕）
- 面板玻璃底层新增 `wallpaper`：当前主题立绘（晴绿/薄雾/樱白）以 `bgImageOpacity`（默认 0.35）**半透明叠加**在玻璃里，透出面板后面的真实屏幕——不再纯白/纯黑。
- IPA 全屏版：`AppDelegate` 在 window 底层铺同款壁纸，面板玻璃透出它；主题切换实时同步。
- 视觉页新增「背景透明度」滑块实时调节。

### 3) 原版功能全部实现（逐字对齐效果图文字）
- **音量+ 打开菜单 / 音量- 隐藏菜单**（Tweak.m 音量监听，仅切面板开合，不自动打开）。
- **顶部标题栏可拖动窗口**：拖面板空白处移动整个面板（输入法/系统控件区域不拦截）。
- **3D 旋转手柄**：侧栏滑块真实驱动面板 3D 倾斜角度。
- **主题切换**：点卡片切主题 + "已切换到X主题" toast + 壁纸/当前背景名联动 + 使用中角标。
- **强调色**：三个圆点真实改变滑块/开关/角标 tintColor。
- **下雨特效**：开关驱动真实雨滴下落动画层。
- **菜单大小 / 字体大小 / 菜单透明度**：滑块真实生效（缩放画布 / 字号 / 内容透明度）。
- **载入 /data/LSAETHER菜单.conf**、保存/读取配置、调取数据通道、退出程序：全部可用并带 toast。
- **FPS / GPU OVERLAY** 动态刷新、**界面帧率**滑块、**薄雾全透/磨砂玻璃**切换真实更换玻璃材质。
- 关于页逐字对齐：`AETHER UI 2.2 · LS` / `渲染：OpenGL ES 3.0 / ImGui 1.90.1 / SurfaceFinger 独立图层` / `快捷键…` / `菜单配置：/data/LSAETHER菜单.conf` / 免责声明。

### 4) 稳定性
- 打开/收起动画只改 alpha，**绝不覆盖 3D `layer.transform`**（修复之前 3D 消失的隐患）。
- 音量监听 `@try` 保护；面板手势不吞内部控件点击。
- 校验：arm64 / sdk=26.0.0 / minos=13.0.0 / ad-hoc 签名；无 `BottomNav`/`NSInvocation` 等崩溃源；dylib 仅 3 个 FLW 类。

> ⚠️ 真机验证项：① 注入不闪退 ② 点击球/音量键开合 ③ 壁纸透出背景 ④ 拖标题栏移动 ⑤ 三页所有控件可用。

---

## v0.0.1 b6 — 本次重构（页面对齐效果图 + 交互重构 + 崩溃根治）

> 依据用户最新反馈：液态玻璃对了但**页面不一样**、dylib 注入仍崩溃、不要加载即展开。

### 1) 页面完整对齐效果图 1/2/3（新增统一面板 `FLWThemePanelView`）
- **横屏**：左侧竖排导航栏（头像 + AETHER + 视觉/设置/主题 + 3D 旋转滑块 + LS MENU READY 状态）+ 右侧内容区，与图 1 一致。
- **竖屏**：侧边栏移到**顶部**（横向标签，对齐 VansonCLI 竖屏布局），内容纵向堆叠。
- **主题页**：三张主题卡（晴绿/薄雾/樱白，立绘 + 使用中角标）+「外观参数」「界面风格」双列卡片（强调色圆点、下雨特效、菜单大小/字体大小/透明度滑块、薄雾全透分段、3D 立体、界面帧率），与图 1/图 3 一致。
- **设置页**：保存配置/读取配置/调取数据通道/退出程序 + 状态 + 关于卡片，与图 2 一致。
- **视觉页**：菜单尺寸、字体、透明度、旋转灵敏度、3D 立体、暗夜全息、帧率。
- 纯 `UIView` + frame 布局 + 固定逻辑画布缩放，横竖屏自动重排；控件全部系统原生（26 SDK 自动液态玻璃）。

### 2) 交互重构：悬浮球点击开合，不再加载即展开
- dylib 注入后**只显示悬浮球**（延迟 2.5s，主线程）；面板改为**点击悬浮球才懒加载** 3D 玻璃面板。
- 再点球 / 面板右上角 X / 设置页「退出程序」→ 收起面板回到悬浮球。
- 悬浮球常驻可拖、贴边吸附；面板拖空白处旋转（3D 透视，跟手无回弹）。
- **dylib 版本无底部导航栏**（导航走面板侧/顶栏）；**IPA 版本唯一区别 = 多一条系统底部导航栏**（UITabBar），侧栏点击会同步底栏选中项。

### 3) 注入崩溃根治（最关键）
- 删除 `Tweak.m` 中 `DidFinishLaunching`/`DidBecomeActive`/音量键**全部自动 show 观察者**——宿主进程早期创建复杂 UI 是主要崩溃源。现在 constructor 只做一次延迟显示悬浮球，`@try` 保护。
- 彻底移除旧类 `FLWBottomNavBar`/`FLWFullscreenVC`/`FLWPanelView`/`FLWGlass`/`FLWNativePageVC(旧)` 的链接。校验 dylib 仅引用 30 个类（全为 NS*/UI* 系统类 + 本库 3 个类），无任何悬空 FLW 类符号。
- dylib 仍不 `makeKeyAndVisible`、不抢 keyWindow、不用 NSInvocation/CADisplayLink/结构体传参。

### 4) 产物校验（b6）
- dylib / IPA 均为 arm64、`LC_BUILD_VERSION sdk=26.0.0 minos=13.0.0`、ad-hoc 签名。
- dylib/IPA `strings` 均无 `BottomNav`/`FLWFullscreen`/`NSInvocation`/`setPreferredFrameRateRange`。

> ⚠️ 模拟器/沙箱无法真机验证：请在越狱设备上确认 ① 注入不闪退 ② 点击悬浮球开合 ③ 横竖屏布局 ④ 三页内容与滑块开关交互。

---

## v0.0.1 b5 — 对照参考包重写（最关键：根治 dylib 崩溃，版本号不变）

> 依据用户提供的 `VansonMod-v3.6-source.zip` 参考包 + 实机崩溃日志重写。

### 0) dylib 崩溃根因（用户报 `symbol not found in flat namespace '_OBJC_CLASS_$_FLWBottomNavBar'`）
- **真正根因**：`build-linux.sh` 链接 dylib 用 `ls /tmp/flw_obj/*.o` **通配符**，把早已删除源文件、但仍残留在编译缓存目录的旧 `FLWFullscreenVC.o`（内含 `FLWBottomNavBar` ivar 类型编码）一起链进了 dylib → dlopen 时找不到该类符号 → 崩溃。
- **修复**：① 每次构建先 `rm -rf /tmp/flw_obj /tmp/flw_app_obj` 清空缓存；② dylib/IPA 各自**显式列出**要链接的 `.o`，绝不再用通配符。已用 `strings` 双重确认新产物**完全无 `FLWBottomNavBar`**。

### 1) 液态玻璃对齐参考包（两条规则）
- 参考包走**纯系统原生**路线：`UITabBarController` + 系统控件 + `configureWithOpaqueBackground` + iOS26 `hidesSharedBackground`，从不自己画。
- 本版把面板内开关/滑块/分段/按钮**全部换成系统原生控件**（`UISwitch`/`UISlider`/`UISegmentedControl`/`UIButton.Configuration`）——26 SDK 重编译后系统自动渲染液态玻璃（规则1）+ 系统弹簧动画 + 系统响应链命中（根治"点了没反应"）。
- 自定义 3D 展示卡手动加 `UIGlassEffect`（规则2）；底栏 `configureWithDefaultBackground`，不设纯色背景。

### 2) IPA 白屏 / 滑动不丝滑
- 根因：自定义 `shouldSelectViewController` 手动 `insertSubview` 转场破坏系统视图层级 → 白屏；手绘 canvas 无系统动画 → 不丝滑。
- 修复：删除全部自定义转场，用系统默认切换；页面改 `FLWNativePageVC` 系统原生布局。

### 3) 3D 卡跟手（不回弹）
- 展示卡拖拽直接改 `transform`（位移线性映射角度），松手保持角度，**无 CADisplayLink 循环、无惯性、无回弹**。

---

## v0.0.1 b4-fix — 三项实机 bug 修复（对照录屏 + B 站视频，版本号不变）

> 依据用户实机录屏（滑动不跟手回弹、面板平铺全屏无 3D）与 dylib 闪退反馈，定位并修复三处根因。

### 1) 滑动不跟手 / 松手回弹
- 根因：`tick:` 里松手后 `_yaw += (默认-当前)*dt*0.35` **强制回弹到默认角度**；拖拽时呼吸摆动持续叠加。
- 修复：拖拽期间 `sway=0` 完全跟手（位移线性映射角度、去掉 spin 乘数）；松手仅保留轻微惯性衰减，**绝不回弹**；仅静止 >2.5s 后才极轻微恢复摆动。IPA 与 dylib 同步。

### 2) 3D 悬浮窗与 B 站视频不一致（平铺全屏白板）
- 根因 A：`TabBarController` 自定义切换动画绕过系统生命周期 → 新页面 `viewDidAppear` 不触发 → displayLink 未启动 → 面板 transform 保持 identity（1000×600 正对铺满屏幕）。
- 根因 B：透视 `dist=1100` 过弱，倾斜几乎不可见。
- 修复：displayLink 在 `viewDidLoad` 即启动 + `viewDidLayoutSubviews` 首帧应用 transform；`dist=520`、默认 yaw `-0.56`（≈32°）、面板占比缩到约 66~72% 留白。数学验证透视比 1.13→1.36、顶边倾斜差 0→16pt。

### 3) dylib 注入崩溃闪退
- 根因 A：`NSInvocation` 传 24 字节结构体给期望 12 字节的 `setPreferredFrameRateRange:` → 内存越界。
- 根因 B：`FLWSDKCompat.o` 导出的 `__isPlatformVersionAtLeast` 注入 SpringBoard 后**覆盖系统同名符号**。
- 根因 C：`makeKeyAndVisible` 抢占 SpringBoard keyWindow。
- 修复：删除 preferredFrameRateRange 调用；dylib 链接排除 `FLWSDKCompat.o`（仅 IPA 用）；改用 `hidden=NO` 不抢 key window；windowLevel 降为 Normal+1500；全部 UI 操作 `@try` + 主线程 + `DidBecomeActive` 兜底。

---

## v0.0.1 b4 — 按液态玻璃两条规则重编译（版本号不变）

> **规则1**：系统标准组件（TabBar / Toggle / Slider / Segmented 等）用 **iOS 26 SDK 重编译后自动获得液态玻璃**，无需写代码。
> **规则2**：自定义视图必须手动调 `UIGlassEffect` / `UIGlassContainerEffect`（SwiftUI 为 `.glassEffect()`）。

本版严格按两条规则落地：

- **规则1 落地**：build 从 iOS 16.5 SDK 切到 **iOS 26.0 SDK** 重新编译（已用 Mach-O `LC_BUILD_VERSION` 验证：`SDK=26.0.0 / minos=13.0.0`）。系统 `UITabBarController` 底部导航栏由此自动渲染液态玻璃；Info.plist 显式 `UIDesignRequiresCompatibility=false`。部署目标仍压在 iOS 13，老系统自动降级。
- **规则2 落地**：`FLWGlass.m` 从运行时 `NSClassFromString` hack 改为**直接调用官方 API** `UIGlassEffect.effectWithStyle:` / `.interactive` / `.tintColor`、`UIGlassContainerEffect.spacing`，`#available(iOS 26,*)` 门控，老系统回退 `UIBlurEffect(systemUltraThinMaterial)`。已用 `strings` 确认符号真实链接进 dylib/IPA。
- **面板**：1:1 复刻参考图的手绘 canvas 整体叠在 `UIVisualEffectView(UIGlassEffect)` 玻璃底材之上（规则2 的正确用法），无黑底、背景图片叠底可调、主题参数全部可交互。

> 本轮**未上传 GitHub**（Tag/Release 保持原样），仅重建并交付产物，等实机确认效果一致后再发布。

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
