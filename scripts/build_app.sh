#!/bin/bash
set -e

APP_NAME="MLXPad"
BUILD_DIR=".build/release"
APP_BUNDLE="${APP_NAME}.app"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${REPO_ROOT}"

echo "🎨 앱 아이콘 생성 중..."
swift scripts/make_icon.swift
iconutil -c icns AppIcon.iconset -o AppIcon.icns
rm -rf AppIcon.iconset

echo "🔨 Release 빌드 중..."
swift build -c release

echo "📦 ${APP_BUNDLE} 번들 생성 중..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BUILD_DIR}/${APP_NAME}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
cp "Resources/request_logger_proxy.py" "${APP_BUNDLE}/Contents/Resources/"

cat > "${APP_BUNDLE}/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>MLXPad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>kr.me.deskon.MLXPad</string>
    <key>CFBundleName</key>
    <string>MLXPad</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 SweetSpread. All rights reserved.</string>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>ko</string>
    </array>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "🔏 Ad-hoc 코드 서명 갱신 중..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "🚀 /Applications 로 복사 중..."
rm -rf "/Applications/${APP_BUNDLE}"
cp -R "${APP_BUNDLE}" "/Applications/${APP_BUNDLE}"
touch "/Applications/${APP_BUNDLE}"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/${APP_BUNDLE}"
killall Finder Dock 2>/dev/null || true

echo "✅ 완료! Spotlight(Cmd+Space)에서 MLXPad 아이콘을 확인하세요."
