#!/bin/bash
# 用途：编译 BlueStacks Root 助手为 universal（arm64 + x86_64，最低 macOS 12）并组装 .app
#       内含：主程序、图标、内置 adb（arm64）、magisk 素材、补丁脚本
# 调用时机：每次改完源码后执行 ./build.sh；make_dmg.sh 会先调用它
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_NAME="BlueStacks Root 助手"
EXEC="BlueStacksRoot助手"
BUNDLE="$ROOT/build/$APP_NAME.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
PY="/opt/homebrew/bin/python3"
[ -x "$PY" ] || PY="python3"

rm -rf "$ROOT/build/arm64" "$ROOT/build/x86_64" "$BUNDLE"
mkdir -p "$ROOT/build/arm64" "$ROOT/build/x86_64"

echo "==> [1/5] 编译 arm64（macOS 12.0+）"
swiftc -O -target arm64-apple-macosx12.0 \
    -framework SwiftUI -framework AppKit \
    -o "$ROOT/build/arm64/$EXEC" Sources/*.swift

echo "==> [2/5] 编译 x86_64（macOS 12.0+，Intel 兼容）"
swiftc -O -target x86_64-apple-macosx12.0 \
    -framework SwiftUI -framework AppKit \
    -o "$ROOT/build/x86_64/$EXEC" Sources/*.swift

echo "==> [3/5] 合成 universal 并组装 bundle"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
lipo -create -output "$BUNDLE/Contents/MacOS/$EXEC" \
    "$ROOT/build/arm64/$EXEC" "$ROOT/build/x86_64/$EXEC"
chmod +x "$BUNDLE/Contents/MacOS/$EXEC"
cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"

echo "==> [4/5] 拷入内置资源（adb / magisk 素材 / 补丁脚本）"
cp -R Resources/bin     "$BUNDLE/Contents/Resources/bin"
cp -R Resources/payload "$BUNDLE/Contents/Resources/payload"
cp -R Resources/scripts "$BUNDLE/Contents/Resources/scripts"
chmod +x "$BUNDLE/Contents/Resources/bin/adb"
chmod +x "$BUNDLE/Contents/Resources/scripts/patch_initrd.sh"

echo "==> [5/5] 生成图标并签名"
"$PY" scripts/make_icon.py "$ROOT/build" > /dev/null
iconutil -c icns -o "$ROOT/build/AppIcon.icns" "$ROOT/build/AppIcon.iconset"
cp "$ROOT/build/AppIcon.icns" "$BUNDLE/Contents/Resources/AppIcon.icns"

# --deep 会把内置的 adb 一起签上，否则运行时会被 Gatekeeper 拦
codesign --force --deep --sign - "$BUNDLE" 2>/dev/null

echo ""
echo "构建完成：$BUNDLE"
echo "版本：$VERSION"
file "$BUNDLE/Contents/MacOS/$EXEC"
lipo -archs "$BUNDLE/Contents/MacOS/$EXEC"
echo "bundle 体积：$(du -sh "$BUNDLE" | awk '{print $1}')"
