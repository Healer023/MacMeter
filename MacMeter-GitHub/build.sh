#!/bin/bash
# MacMeter 构建脚本：编译 Universal 双架构 → 组装 .app → ad-hoc 签名
# 在 Intel Mac 与 Apple Silicon（M1/M2/M3/M4）上均可直接执行。
set -e
cd "$(dirname "$0")"

APP_NAME="MacMeter"
BUILD="build"
APP="$BUILD/$APP_NAME.app"
SOURCES="Sources/main.swift Sources/SMC.swift Sources/Stats.swift Sources/Prefs.swift Sources/CacheCleaner.swift Sources/App.swift Sources/UI.swift Sources/Details.swift"
FRAMEWORKS="-framework AppKit -framework SwiftUI -framework Combine -framework IOKit"

mkdir -p "$BUILD"

echo "[0/4] 编译风扇控制辅助工具 (Universal)..."
clang -O2 -arch x86_64 -arch arm64 -framework IOKit Tools/fanctl.c -o "$BUILD/macmeter-fanctl"

echo "[1/4] 编译 x86_64 (Intel)..."
swiftc -O -target x86_64-apple-macos12.0 $SOURCES $FRAMEWORKS -o "$BUILD/${APP_NAME}_x86"

echo "[2/4] 编译 arm64 (Apple Silicon)..."
swiftc -O -target arm64-apple-macos12.0 $SOURCES $FRAMEWORKS -o "$BUILD/${APP_NAME}_arm"

echo "[3/4] 合并 Universal 二进制..."
lipo -create "$BUILD/${APP_NAME}_x86" "$BUILD/${APP_NAME}_arm" -output "$BUILD/$APP_NAME"
lipo -info "$BUILD/$APP_NAME"

echo "[4/4] 组装 .app bundle 并签名..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/zh-Hans.lproj"
cp "$BUILD/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Tools/AppIcon.icns "$APP/Contents/Resources/"
cp "$BUILD/macmeter-fanctl" "$APP/Contents/Resources/"
cp Resources/en.lproj/Localizable.strings "$APP/Contents/Resources/en.lproj/"
cp Resources/zh-Hans.lproj/Localizable.strings "$APP/Contents/Resources/zh-Hans.lproj/"
codesign --force -s - "$APP"

echo "完成：$APP"
