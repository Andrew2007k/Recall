#!/bin/zsh
# Package an ad-hoc signed universal app on a Mac.
set -euo pipefail
cd "${0:A:h}"
./build.command --universal
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="Recall-$version-macOS-universal.dmg"
mkdir -p dist
stage=$(mktemp -d "$PWD/.build/dmg.XXXXXXXX")
ditto .build/Recall.app "$stage/Recall.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname Recall -srcfolder "$stage" -fs HFS+ -format UDZO -ov "dist/$name"
cd dist
hdiutil verify "$name"
shasum -a 256 "$name" > SHA256SUMS.txt
cat SHA256SUMS.txt
