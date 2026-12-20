#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build --configuration release --arch arm64 --arch x86_64
bin="$(swift build --configuration release --arch arm64 --arch x86_64 --show-bin-path)/BrewShelf"
out="$PWD/dist/public"
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
mkdir -p .build "$out"
stage="$(mktemp -d "$PWD/.build/bundle.XXXXXX")"
trap 'if [[ -d "$stage" && -x /usr/bin/trash ]]; then /usr/bin/trash "$stage"; fi' EXIT
icons="$stage/AppIcon.iconset"
app="$stage/麦芽商店.app"
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp "$bin" "$app/Contents/MacOS/BrewShelf"
xcrun strip -S -x "$app/Contents/MacOS/BrewShelf"
ditto --norsrc --noextattr Resources "$app/Contents/Resources"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Resources/Bag.png --out "$icons/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" Resources/Bag.png --out "$icons/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
if [[ -e "$out/麦芽商店.app" ]]; then
  test "$(plutil -extract CFBundleIdentifier raw "$out/麦芽商店.app/Contents/Info.plist")" = "$(plutil -extract CFBundleIdentifier raw Info.plist)"
  mv "$out/麦芽商店.app" "$stage/previous.app"
fi
archive="BrewShelf-$version-macOS-universal.zip"
python3 Tools/archive.py "$app" "$stage/$archive"
mv "$app" "$stage/$archive" "$out/"
echo "$out/麦芽商店.app"
