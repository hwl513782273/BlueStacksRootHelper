#!/bin/bash
# 用途：把 build 里的 .app 打成带 Applications 快捷方式的 UDZO 磁盘映像
# 调用时机：build.sh 成功后执行 ./make_dmg.sh
# 命名规则：16-BlueStacksRoot助手-<版本>-universal.dmg；同名已存在时按 additive 规则拒绝覆盖
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_NAME="BlueStacks Root 助手"
BUNDLE="$ROOT/build/$APP_NAME.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
DMG="$ROOT/16-BlueStacksRoot助手-$VERSION-universal.dmg"

if [ ! -d "$BUNDLE" ]; then
    echo "缺少 $BUNDLE，先跑 ./build.sh" >&2
    exit 1
fi
if [ -e "$DMG" ]; then
    echo "同名 DMG 已存在，按 additive 规则不覆盖：$DMG" >&2
    echo "如确需重建，请手动改名或升版本号。" >&2
    exit 1
fi

# 每次全新临时目录，避免 cp -R 嵌套
STAGING=$(mktemp -d "$TMPDIR/bsroot-dmg.XXXXXX")
cp -R "$BUNDLE" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

echo "==> 打包 DMG：$(basename "$DMG")"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" > /dev/null

# 临时目录走废纸篓收尾（不硬删）
mv "$STAGING" "$HOME/.Trash/bsroot-dmg-staging-$(date +%s)" 2>/dev/null || true

echo ""
echo "DMG 已生成：$DMG"
ls -lh "$DMG"
hdiutil imageinfo "$DMG" | grep -E "Format:|Size Information" -A2 | head -8
