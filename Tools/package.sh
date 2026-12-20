#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/dist/public"
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
name="BrewShelf-$version"
app="$out/麦芽商店.app"
test -f "$out/$name-macOS-universal.zip" || { echo '请先执行 ./build.sh' >&2; exit 1; }
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
codesign --verify --deep --strict "$app"
stage=$(mktemp -d "$PWD/.build/export.XXXXXX")
mkdir -p "$stage/dmg" "$stage/source/$name" "$stage/verify"
ditto --norsrc --noextattr "$app" "$stage/dmg/麦芽商店.app"
ditto --norsrc --noextattr README.md "$stage/dmg/使用说明.md"
ln -s /Applications "$stage/dmg/Applications"
hdiutil create -quiet -fs HFS+ -volname "麦芽商店" -srcfolder "$stage/dmg" -format UDZO "$stage/$name-macOS-universal.dmg"
hdiutil verify "$stage/$name-macOS-universal.dmg" | tail -3
for item in Artwork Resources Sources Tests Tools README.md Info.plist Package.swift build.sh .gitignore; do
    ditto --norsrc --noextattr "$item" "$stage/source/$name/$item"
done
python3 Tools/archive.py "$stage/source/$name" "$stage/$name-source.zip"
for f in "$stage/$name-source.zip" "$out/$name-macOS-universal.zip"; do /usr/bin/unzip -tq "$f" | tail -1; done
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$stage/verify" "$stage/$name-macOS-universal.dmg"
trap 'hdiutil detach -quiet "$stage/verify"' EXIT
codesign --verify --deep --strict --verbose=2 "$stage/verify/麦芽商店.app"
test "$(readlink "$stage/verify/Applications")" = /Applications
cmp "$app/Contents/MacOS/BrewShelf" "$stage/verify/麦芽商店.app/Contents/MacOS/BrewShelf"
hdiutil detach -quiet "$stage/verify"
trap - EXIT
mv "$stage/$name-macOS-universal.dmg" "$stage/$name-source.zip" "$out/"
(cd "$out"; shasum -a 256 "$name-macOS-universal.dmg" "$name-macOS-universal.zip" "$name-source.zip" > SHA256.txt; shasum -a 256 -c SHA256.txt)
if [[ -x /usr/bin/trash ]]; then /usr/bin/trash "$stage"; fi
