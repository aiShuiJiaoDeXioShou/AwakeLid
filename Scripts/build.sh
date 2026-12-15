#!/bin/zsh
# 构建 AwakeLid.app
#
#   Scripts/build.sh              构建 build/AwakeLid.app（通用二进制 arm64 + x86_64）
#   Scripts/build.sh --install    构建并安装到 ~/Applications，然后重新启动
#   Scripts/build.sh --dist       构建并打包 dist/AwakeLid-<版本>.zip / .dmg / SHA256SUMS.txt
#
# 环境变量：
#   VERSION   版本号（默认取 git tag，例如 v1.2.0 → 1.2.0；没有 tag 时为 0.0.0-dev）
#   ARCHS     目标架构（默认 "arm64 x86_64"）
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0; DIST=0
for arg in "$@"; do
  case $arg in
    --install) INSTALL=1 ;;
    --dist) DIST=1 ;;
    *) echo "未知参数: $arg" >&2; exit 2 ;;
  esac
done

if [[ -z "${VERSION:-}" ]]; then
  VERSION=$(git describe --tags --abbrev=0 2>/dev/null || echo "v0.0.0-dev")
fi
VERSION=${VERSION#v}
BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo 1)
ARCHS=(${=ARCHS:-arm64 x86_64})
MIN_OS=14.0

APP=build/AwakeLid.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj build/AppIcon.iconset

echo "==> 编译 AwakeLid $VERSION ($BUILD_NUMBER) [$ARCHS]"
BINS=()
for arch in $ARCHS; do
  swiftc -O -parse-as-library -swift-version 5 -suppress-warnings \
    -target "$arch-apple-macos$MIN_OS" \
    -o "build/obj/AwakeLid-$arch" Sources/AwakeLid/*.swift
  BINS+=("build/obj/AwakeLid-$arch")
done
lipo -create -output "$APP/Contents/MacOS/AwakeLid" $BINS

echo "==> 生成图标"
swift Scripts/make_icon.swift build/icon_1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon_1024.png --out build/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon_1024.png --out build/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.aishuijiaodexioshou.awakelid</string>
  <key>CFBundleName</key><string>AwakeLid</string>
  <key>CFBundleDisplayName</key><string>AwakeLid</string>
  <key>CFBundleExecutable</key><string>AwakeLid</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict></plist>
EOF

# 默认 ad-hoc 签名；设置 CODESIGN_IDENTITY 可使用 Developer ID 证书签名
codesign --force --options runtime --timestamp=none --sign "${CODESIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
echo "==> 已生成 $APP（$(lipo -archs "$APP/Contents/MacOS/AwakeLid")）"

if (( DIST )); then
  echo "==> 打包"
  mkdir -p dist
  NAME="AwakeLid-$VERSION"
  rm -f "dist/$NAME.zip" "dist/$NAME.dmg"
  ditto -c -k --keepParent "$APP" "dist/$NAME.zip"

  STAGE=build/dmg
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  for i in 1 2 3; do   # hdiutil 在 CI 上偶尔报 "Resource busy"，重试几次
    hdiutil create -volname "AwakeLid $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO \
      -ov "dist/$NAME.dmg" >/dev/null && break
    echo "hdiutil 失败，重试 $i…"; sleep 3
  done
  [[ -f "dist/$NAME.dmg" ]]

  (cd dist && shasum -a 256 "$NAME.zip" "$NAME.dmg" > SHA256SUMS.txt)
  ls -lh dist
fi

if (( INSTALL )); then
  echo "==> 安装到 ~/Applications"
  pkill -x AwakeLid 2>/dev/null && sleep 1 || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/AwakeLid.app
  cp -R "$APP" ~/Applications/
  open ~/Applications/AwakeLid.app
fi
