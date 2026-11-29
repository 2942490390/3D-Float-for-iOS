#!/usr/bin/env bash
#
#  在 Linux 上用 clang + theos iOS SDK 交叉编译出真实 Mach-O 产物：
#    - output/libFLW3DFloat.dylib   （越狱注入动态库）
#    - output/com.3dfloat.ios_0.0.1_iphoneos-arm.deb
#    - output/3D-Float-for-iOS_0.0.1.ipa
#
#  前置依赖（Ubuntu）：
#    sudo apt-get install -y clang lld libssl-dev libplist-dev dpkg-deb zip git-lfs
#    # iOS SDK（theos）：
#    git clone --depth 1 https://github.com/theos/sdks.git /tmp/theos-sdks
#    cd /tmp/theos-sdks && git lfs pull --include="iPhoneOS16.5.sdk/**"
#    # ldid（签名）：
#    git clone --depth 1 https://github.com/opa334/ldid.git /tmp/ldid-src
#    cd /tmp/ldid-src && make && sudo cp ldid /usr/local/bin/
#
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"; cd "$ROOT"
SDK="${SDK:-/tmp/theos-sdks/iPhoneOS16.5.sdk}"
LLVM="${LLVM:-/usr/lib/llvm-18/bin}"
export PATH="$LLVM:$PATH"
TARGET="arm64-apple-ios13.0"
CFLAGS=(-target "$TARGET" -isysroot "$SDK" -fobjc-arc -fobjc-runtime=ios-13.0
        -Iinclude -Isource -Isource/modules -Wno-unguarded-availability-new -Wno-objc-root-class -c)
mkdir -p output /tmp/flw_obj /tmp/flw_app_obj

info(){ echo -e "\033[36m[build]\033[0m $*"; }

COMPILE_SRC="source/FLW3DCamera.m source/FLWGlass.m source/FLWGlassSlider.m \
             source/FLWPanelView.m source/FLWFloatingWindow.m source/FLWBottomNavBar.m \
             source/modules/FLWDefaultModules.m"

info "编译核心模块 ..."
for f in $COMPILE_SRC; do
  clang "${CFLAGS[@]}" "$f" -o "/tmp/flw_obj/$(basename $f .m).o"
done
clang "${CFLAGS[@]}" Tweak.m -o /tmp/flw_obj/Tweak.o

info "链接 dylib ..."
clang -target "$TARGET" -isysroot "$SDK" -dynamiclib -fobjc-arc -fobjc-runtime=ios-13.0 -fuse-ld=lld \
  -Wl,-undefined,dynamic_lookup -Wl,-install_name,@rpath/libFLW3DFloat.dylib \
  /tmp/flw_obj/*.o -F"$SDK/System/Library/Frameworks" \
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
dpkg-deb --build /tmp/debbuild output/com.3dfloat.ios_0.0.1_iphoneos-arm.deb >/dev/null

info "编译 App 并打包 IPA ..."
for f in App/main.m App/AppDelegate.m App/FLWFullscreenVC.m $COMPILE_SRC; do
  clang "${CFLAGS[@]}" "$f" -o "/tmp/flw_app_obj/$(basename $f .m).o"
done
clang -target "$TARGET" -isysroot "$SDK" -fobjc-arc -fobjc-runtime=ios-13.0 -fuse-ld=lld \
  /tmp/flw_app_obj/*.o -L"$SDK/usr/lib" -lSystem -F"$SDK/System/Library/Frameworks" \
  -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
  -o /tmp/flw_app_obj/FLW3DFloat
rm -rf /tmp/ipabuild && mkdir -p /tmp/ipabuild/Payload/FLW3DFloat.app
cp /tmp/flw_app_obj/FLW3DFloat /tmp/ipabuild/Payload/FLW3DFloat.app/FLW3DFloat
cp App/Info.plist /tmp/ipabuild/Payload/FLW3DFloat.app/Info.plist
cp assets/AppIcon-1024.png /tmp/ipabuild/Payload/FLW3DFloat.app/AppIcon.png
ldid -S /tmp/ipabuild/Payload/FLW3DFloat.app/FLW3DFloat
(cd /tmp/ipabuild && zip -qry "$ROOT/output/3D-Float-for-iOS_0.0.1.ipa" Payload)

info "完成，产物："
ls -lh output/
