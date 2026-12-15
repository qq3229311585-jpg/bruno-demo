#!/bin/zsh
# 编译并组装 build/Bruno Demo.app（会发真实请求，数据只存在自己的文件夹）
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Bruno Demo.app"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/bruno.svg Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/Fonts "$APP/Contents/Resources/"
cp -R Licenses "$APP/Contents/Resources/"
xcrun -sdk macosx metal -target air64-apple-macos26.0 Sources/Lens.metal -o "$APP/Contents/Resources/default.metallib"
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos26.0 Sources/*.swift -o "$APP/Contents/MacOS/BrunoPreview"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Bruno Demo</string>
  <key>CFBundleDisplayName</key><string>Bruno Demo</string>
  <key>CFBundleExecutable</key><string>BrunoPreview</string>
  <key>CFBundleIdentifier</key><string>local.bruno-ui-preview</string>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
  <key>CFBundleLocalizations</key><array><string>zh-Hans</string></array>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key><string>用来访问你在局域网里的接口</string>
</dict></plist>
P
strip -x "$APP/Contents/MacOS/BrunoPreview"
# 发给别人的包：./build.sh release，不带任何个人签名
if [[ "${1:-}" == release ]]; then
  codesign --force -s - "$APP"; V=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
  ditto -c -k --keepParent --norsrc "$APP" "build/Bruno-Demo-$V-macOS26-arm64.zip"; echo "OK → build/Bruno-Demo-$V-macOS26-arm64.zip"; exit
fi
# 有开发者证书就用它签，这样重新编译后钥匙串里的 AI 密码还能直接读
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force -s "${ID:--}" "$APP" 2>/dev/null || codesign --force -s - "$APP" 2>/dev/null
echo "OK → $(pwd)/$APP"
