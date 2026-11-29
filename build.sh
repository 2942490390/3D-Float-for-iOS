#!/usr/bin/env bash
#
#  3D Float for iOS —— 一键构建脚本
#
#  两种产物：
#    1) dylib / .deb（越狱 tweak，注入 SpringBoard）—— 需要 Theos
#    2) .ipa（独立演示 App）—— 需要 Xcode（xcodebuild）
#
#  在本机（macOS）执行：
#     chmod +x build.sh
#     ./build.sh dylib     # 产出 packages/*.deb（含 dylib）
#     ./build.sh ipa       # 产出 build/*.ipa
#     ./build.sh all       # 全部
#
#  若在 Linux 且已自行安装 Theos SDK，可用 THEOS 环境变量指向 theos 目录。
#  脚本会自动探测本机环境，缺依赖时给出清晰提示而不是静默失败。
#
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

VERSION="0.0.1"
TARGET="${1:-all}"

info() { echo -e "\033[36m[3D-Float]\033[0m $*"; }
warn() { echo -e "\033[33m[3D-Float]\033[0m $*"; }
err()  { echo -e "\033[31m[3D-Float]\033[0m $*" >&2; }

detect_theos() {
    if [ -n "${THEOS:-}" ] && [ -d "$THEOS" ]; then echo "$THEOS"; return 0; fi
    for d in "$HOME/theos" /opt/theos /var/theos /usr/local/theos; do
        [ -d "$d" ] && { echo "$d"; return 0; }
    done
    return 1
}

build_dylib() {
    info "构建 dylib / .deb (v$VERSION) ..."
    local theos
    if ! theos=$(detect_theos); then
        err "未找到 Theos。请先安装 Theos（https://theos.dev/docs/installation）并设置 THEOS 环境变量。"
        err "跳过 dylib 构建；在装有 Theos 的 macOS/越狱开发机上执行本脚本即可产出。"
        return 1
    fi
    export THEOS="$theos"
    make clean >/dev/null 2>&1 || true
    make -j"$(sysctl -n hw.ncpu 2>/dev/null || nproc)" package
    info "dylib/.deb 构建完成："
    ls -lh packages/*.deb 2>/dev/null || true
}

build_ipa() {
    info "构建 IPA (v$VERSION) ..."
    if ! command -v xcodebuild >/dev/null 2>&1; then
        err "未找到 xcodebuild。IPA 需要在 macOS + Xcode 下构建。"
        err "请用 Xcode 打开 ios/FLW3DFloat.xcodeproj 选择设备/模拟器构建归档，或安装 Xcode 命令行工具后重试。"
        return 1
    fi
    # 若存在工程文件则走 xcodebuild；否则用脚本内嵌的工程生成
    if [ -d "ios/FLW3DFloat.xcodeproj" ]; then
        xcodebuild -project ios/FLW3DFloat.xcodeproj -scheme FLW3DFloat \
            -configuration Release -sdk iphoneos \
            CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO \
            -archivePath build/FLW3DFloat.xcarchive archive
        xcodebuild -exportArchive -archivePath build/FLW3DFloat.xcarchive \
            -exportPath build -exportOptionsPlist ios/exportOptions.plist
    else
        err "缺少 Xcode 工程 ios/FLW3DFloat.xcodeproj（见 README「构建 IPA」章节）。"
        return 1
    fi
    info "IPA 构建完成："
    ls -lh build/*.ipa 2>/dev/null || true
}

case "$TARGET" in
    dylib) build_dylib ;;
    ipa)   build_ipa ;;
    all)   build_dylib || true; build_ipa || true ;;
    *)     info "用法: $0 {dylib|ipa|all}"; exit 1 ;;
esac
