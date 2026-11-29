#
#  3D Float for iOS —— dylib (Theos tweak) 构建
#  在装有 Theos 的 macOS / Linux 上：make package
#  产物：packages/com.3dfloat.ios_0.0.1_iphoneos-arm.deb（含 dylib）
#

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FLW3DFloat

# 源码（核心引擎 + tweak 入口）
FLW3DFloat_FILES = Tweak.xm \
                   source/FLW3DCamera.m \
                   source/FLWGlass.m \
                   source/FLWGlassSlider.m \
                   source/FLWPanelView.m \
                   source/FLWFloatingWindow.m \
                   source/FLWBottomNavBar.m \
                   source/modules/FLWDefaultModules.m

# 搜索路径
FLW3DFloat_CFLAGS = -fobjc-arc -std=c++17 -Iinclude -Isource -Isource/modules
FLW3DFloat_CXXFLAGS = -fobjc-arc -std=c++17 -Iinclude

# 依赖框架
FLW3DFloat_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics

# 目标系统：越狱根 Ost
TARGET = iphone:clang:15.5:13.0

include $(THEOS_MAKE_PATH)/tweak.mk

after-install::
	install.exec "killall -9 SpringBoard" || true
