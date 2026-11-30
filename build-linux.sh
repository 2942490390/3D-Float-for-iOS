#!/usr/bin/env bash
#
#  在 Linux 上用 clang + iOS 26 SDK 交叉编译出真实 Mach-O 产物：
#    - output/libFLW3DFloat.dylib   （越狱注入动态库）
#    - output/com.3dfloat.ios_0.0.1_iphoneos-arm.deb
#    - output/3D-Float-for-iOS_0.0.1.ipa
#
#  ★ 关键（液态玻璃规则1）：必须用 iOS 26 SDK 编译，系统标准组件
#    （UITabBarController / UISwitch / UISlider / UISegmentedControl 等）
#    才会自动获得液态玻璃外观。部署目标仍可压低到 ios13，运行时
#    用 @available(iOS 26,*) 门控，老系统走 UIBlurEffect 回退。
#
#  前置依赖（Ubuntu）：
#    sudo apt-get install -y clang lld libssl-dev libplist-dev dpkg-deb zip git-lfs
#    # iOS 26 SDK（含 UIKit 官方 UIGlassEffect.h）：
#    git clone --depth 1 --filter=blob:none --sparse https://github.com/timursavchenko/iOS-SDKs.git /tmp/ios26-sdk-src
#    cd /tmp/ios26-sdk-src && git sparse-checkout set iPhoneOS26.0.sdk && git lfs pull --include="iPhoneOS26.0.sdk/**"
#    cp -a /tmp/ios26-sdk-src/iPhoneOS26.0.sdk /tmp/theos-sdks/iPhoneOS26.0.sdk
#    # ldid（签名）：
#    git clone --depth 1 https://github.com/opa334/ldid.git /tmp/ldid-src
#    cd /tmp/ldid-src && make && sudo cp ldid /usr/local/bin/
#
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"; cd "$ROOT"
SDK="${SDK:-/tmp/theos-sdks/iPhoneOS26.0.sdk}"
LLVM="${LLVM:-/usr/lib/llvm-18/bin}"
export PATH="$LLVM:$PATH"
TARGET="arm64-apple-ios13.0"
SUBFW="$SDK/System/Library/SubFrameworks"
FW="$SDK/System/Library/Frameworks"
# 26 SDK 的 UIKit 公开头依赖 UIUtilities/UIDefines.h，必须加 SubFrameworks 搜索路径
CFLAGS=(-target "$TARGET" -isysroot "$SDK" -fobjc-arc -fobjc-runtime=ios-13.0
        -F"$SUBFW" -F"$FW"
        -Iinclude -Isource -Isource/modules -Wno-unguarded-availability-new -Wno-objc-root-class -c)
mkdir -p output

info(){ echo -e "\033[36m[build]\033[0m $*"; }

# ★★★ 关键修复：每次构建先彻底清空对象目录，杜绝旧 .o（如早已删除的
#     FLWBottomNavBar.o / FLWFullscreenVC.o）被通配符链接进 dylib 导致
#     "symbol not found in flat namespace '_OBJC_CLASS_$_FLWBottomNavBar'" 崩溃。
rm -rf /tmp/flw_obj /tmp/flw_app_obj
mkdir -p /tmp/flw_obj /tmp/flw_app_obj

# dylib 源（显式列出，绝不通配符）。排除 FLWSDKCompat.m —— 它定义的
# __isPlatformVersionAtLeast 会覆盖宿主 SpringBoard 同名符号导致崩溃；dylib 用
# dynamic_lookup，该符号运行时由宿主提供。
# 新架构：FLWFloatingWindow(悬浮球/3D) + FLWThemePanelView(统一面板) + FLWThemeStore(状态)。
# 不再链接已废弃的 FLWGlass / FLWNativePageVC / FLWPanelView / FLWBottomNavBar。
DYLIB_SRC="source/FLWThemePanelView.m source/FLWFloatingWindow.m \
           source/FLWThemeStore.m source/FLW3DContainer.m source/FLWMotion.m \
           source/FLWLog.m Tweak.m"
# IPA 源（显式列出）。IPA 需要 FLWSDKCompat.m 提供 __isPlatformVersionAtLeast。
# 每个 tab = FLWNativePageVC 宿主 -> FLWThemePanelView 统一面板；底栏系统 UITabBar。
IPA_SRC="App/main.m App/AppDelegate.m App/FLWTabBarController.m \
         source/FLWNativePageVC.m source/FLWThemePanelView.m source/FLW3DContainer.m \
         source/FLWMotion.m source/FLWLog.m \
         source/FLWThemeStore.m source/FLWSDKCompat.m"

info "使用 SDK: $SDK"
info "编译 dylib 模块 ..."
DYLIB_OBJS=""
for f in $DYLIB_SRC; do
  o="/tmp/flw_obj/$(basename $f .m).o"
  clang "${CFLAGS[@]}" "$f" -o "$o"
  DYLIB_OBJS="$DYLIB_OBJS $o"
done

info "链接 dylib ..."
clang -target "$TARGET" -isysroot "$SDK" -dynamiclib -fobjc-arc -fobjc-runtime=ios-13.0 -fuse-ld=lld \
  -Wl,-undefined,dynamic_lookup -Wl,-install_name,@rpath/libFLW3DFloat.dylib \
  $DYLIB_OBJS -F"$FW" -F"$SUBFW" \
  -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
  -o output/libFLW3DFloat.dylib
ldid -S output/libFLW3DFloat.dylib

info "打包 deb ..."
rm -rf /tmp/debbuild && mkdir -p /tmp/debbuild/DEBIAN /tmp/debbuild/Library/MobileSubstrate/DynamicLibraries
cp control /tmp/debbuild/DEBIAN/control
cp com.3dfloat.ios.plist /tmp/debbuild/Library/MobileSubstrate/DynamicLibraries/FLW3DFloat.plist
cp output/libFLW3DFloat.dylib /tmp/debbuild/Library/MobileSubstrate/DynamicLibraries/FLW3DFloat.dylib
mkdir -p /tmp/debbuild/Library/Application\ Support/FLW3DFloat
cp assets/AppIcon-1024.png "/tmp/debbuild/Library/Application Support/FLW3DFloat/AppIcon.png"
# 三套主题图标一并内置（悬浮球图标按当前主题动态取用）
for k in Sunlit Mist Sakura; do
  cp "assets/Icon-$k-1024.png" "/tmp/debbuild/Library/Application Support/FLW3DFloat/Icon-$k.png"
done
dpkg-deb --build /tmp/debbuild output/com.3dfloat.ios_0.0.1_iphoneos-arm.deb >/dev/null

info "编译 App 并打包 IPA ..."
IPA_OBJS=""
for f in $IPA_SRC; do
  o="/tmp/flw_app_obj/$(basename $f .m).o"
  clang "${CFLAGS[@]}" "$f" -o "$o"
  IPA_OBJS="$IPA_OBJS $o"
done
clang -target "$TARGET" -isysroot "$SDK" -fobjc-arc -fobjc-runtime=ios-13.0 -fuse-ld=lld \
  $IPA_OBJS -L"$SDK/usr/lib" -lSystem -F"$FW" -F"$SUBFW" \
  -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
  -o /tmp/flw_app_obj/FLW3DFloat
rm -rf /tmp/ipabuild && mkdir -p /tmp/ipabuild/Payload/FLW3DFloat.app
cp /tmp/flw_app_obj/FLW3DFloat /tmp/ipabuild/Payload/FLW3DFloat.app/FLW3DFloat
cp App/Info.plist /tmp/ipabuild/Payload/FLW3DFloat.app/Info.plist
cp assets/AppIcon-1024.png /tmp/ipabuild/Payload/FLW3DFloat.app/AppIcon.png
# 三套备用图标（主题切换时通过 setAlternateIconName 动态更换）
for k in Sunlit Mist Sakura; do
  cp "assets/Icon-$k-180.png" "/tmp/ipabuild/Payload/FLW3DFloat.app/Icon-$k-180.png"
  cp "assets/Icon-$k-1024.png" "/tmp/ipabuild/Payload/FLW3DFloat.app/Icon-$k-1024.png"
done
ldid -S /tmp/ipabuild/Payload/FLW3DFloat.app/FLW3DFloat
(cd /tmp/ipabuild && zip -qry "$ROOT/output/3D-Float-for-iOS_0.0.1.ipa" Payload)

info "完成，产物："
ls -lh output/
