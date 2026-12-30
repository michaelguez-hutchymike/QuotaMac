#!/bin/bash
# Run only after stapling the notarization ticket, then commit the signed XML.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SPARKLE_BIN:?Set SPARKLE_BIN to the absolute path of the Sparkle tool directory}"
dmg=${1:?Pass the absolute path to the final notarized disk image}
read_key() { plutil -extract "$1" raw Info.plist; }
account=$(read_key CFBundleIdentifier)
version=$(read_key CFBundleShortVersionString)
build=$(read_key CFBundleVersion)
minimum=$(read_key LSMinimumSystemVersion)
test "$(basename "$dmg")" = "Quota-$version.dmg"
test "$("$SPARKLE_BIN/generate_keys" --account "$account" -p)" = "$(read_key SUPublicEDKey)"
xcrun stapler validate "$dmg"
sign() { "$SPARKLE_BIN/sign_update" --account "$account" "$@"; }
sig=$(sign -p "$dmg")
sign --verify "$dmg" "$sig"
size=$(stat -f %z "$dmg")
url="https://github.com/michaelguez-hutchymike/QuotaMac/releases/download/v$version/Quota-$version.dmg"
mkdir -p build
stage=$(mktemp -d "$PWD/build/feed.XXXXXX")
feed="$stage/appcast.xml"
cat > "$feed" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Quota for Mac</title>
    <sparkle:bundleIdentifier>$account</sparkle:bundleIdentifier>
    <item>
      <title>Quota $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <enclosure url="$url" length="$size" type="application/octet-stream" sparkle:edSignature="$sig"/>
    </item>
  </channel>
</rss>
XML
sign "$feed"
sign --verify "$feed"
cp "$feed" appcast.xml
