#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-release}"
swift build --build-system native -c "$configuration" --product IPInfo
binary_dir="$(swift build --build-system native -c "$configuration" --show-bin-path)"
app="dist/RouteLens.app"
rm -rf "$app" "dist/IP Info.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/tools"
cp "$binary_dir/IPInfo" "$app/Contents/MacOS/RouteLens"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon/RouteLens.icns "$app/Contents/Resources/RouteLens.icns"
cp Resources/AppIcon/MenuBar/RouteLensStatus.imageset/status.png "$app/Contents/Resources/RouteLensStatusTemplate.png"
cp Resources/AppIcon/MenuBar/RouteLensStatus.imageset/status@2x.png "$app/Contents/Resources/RouteLensStatusTemplate@2x.png"
for localization in Resources/*.lproj; do
  cp -R "$localization" "$app/Contents/Resources/"
  for strings in "$app/Contents/Resources/$(basename "$localization")"/*.strings; do
    plutil -lint -s "$strings"
  done
done
cp tools/net_common.py "$app/Contents/Resources/tools/net_common.py"
cp tools/net-env "$app/Contents/Resources/tools/net-env"
cp tools/trace-domain "$app/Contents/Resources/tools/trace-domain"
chmod +x "$app/Contents/Resources/tools/net-env" "$app/Contents/Resources/tools/trace-domain"
codesign --force --deep --sign - "$app"
echo "Built $app"

rm -f "dist/routelens-macos.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "dist/routelens-macos.zip"
