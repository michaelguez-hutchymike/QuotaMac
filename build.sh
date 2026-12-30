#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
tmp=$(mktemp -d "$PWD/build/stage.XXXXXX")
app="$tmp/disk/Quota.app"
bin="$app/Contents/MacOS/Quota"
mkdir -p "$app/Contents/"{MacOS,Resources} "$tmp/Quota.iconset"
source Tools/sparkle.sh
cp Info.plist "$app/Contents/"
export SWIFT_MODULECACHE_PATH="$PWD/build/cache"
swift -module-cache-path "$SWIFT_MODULECACHE_PATH" Tools/Icon.swift "$tmp/Quota.iconset"
iconutil -c icns "$tmp/Quota.iconset" -o "$app/Contents/Resources/Quota.icns"
for cpu in arm64 x86_64; do
    swiftc -module-cache-path "$SWIFT_MODULECACHE_PATH" -O -F "$tmp/dependency" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -target "$cpu-apple-macos13.0" main.swift Tests.swift -o "$tmp/$cpu"
done
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$bin"
mv "$framework/Versions/B/Headers" "$framework/Versions/B/Modules" "$tmp/dependency/"
for link in Headers Modules PrivateHeaders XPCServices; do
    if [[ -L "$framework/$link" ]]; then unlink "$framework/$link"; fi
done
sign_component "$framework/Versions/B/Autoupdate"
sign_component "$framework/Versions/B/Updater.app"
sign_component "$framework"
sign_component "$app"
codesign --verify --strict --deep "$app"
"$bin" --self-test
"$bin" --self-test -AppleLanguages '(en)'
"$bin" --self-test -AppleLanguages '(fr)'
cp Installation.txt Installation-fr.txt LICENSE "$tmp/disk/"
if [[ "${1:-}" == "--app" ]]; then echo "$app"; exit; fi
hdiutil create -quiet -format UDZO -fs HFS+ -volname "Quota" -srcfolder "$tmp/disk" "$tmp/Quota.dmg"
hdiutil verify "$tmp/Quota.dmg"
cp "$tmp/Quota.dmg" build/Quota.dmg
shasum -a 256 build/Quota.dmg
