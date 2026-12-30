#!/bin/bash
# Called by build.sh after creating a fresh staging directory.
version=2.11.2
digest=5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528
archive="$PWD/build/Sparkle-$version.tar.xz"
if [[ ! -f "$archive" ]]; then
    curl -qfsSL --retry 3 "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$tmp/Sparkle.tar.xz"
    echo "$digest  $tmp/Sparkle.tar.xz" | shasum -a 256 -c -
    mv "$tmp/Sparkle.tar.xz" "$archive"
fi
echo "$digest  $archive" | shasum -a 256 -c -
mkdir "$tmp/dependency" "$app/Contents/Frameworks"
tar -xf "$archive" -C "$tmp/dependency" Sparkle.framework LICENSE
cmp "$tmp/dependency/LICENSE" Sparkle-LICENSE.txt
cp Sparkle-LICENSE.txt "$app/Contents/Resources/"
framework="$app/Contents/Frameworks/Sparkle.framework"
# Quota isn't sandboxed. The two optional XPC services aren't needed.
ditto "$tmp/dependency/Sparkle.framework" "$framework"
mv "$framework/Versions/B/XPCServices" "$framework/Versions/B/PrivateHeaders" "$tmp/dependency/"
sign_component() {
    if [[ -n "${QUOTA_SIGN_IDENTITY:-}" ]]; then
        codesign --force --options runtime --timestamp --sign "$QUOTA_SIGN_IDENTITY" "$1"
    else
        codesign --force --sign - "$1"
    fi
}
