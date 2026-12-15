#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
if [[ "$(uname -s)" != Darwin ]] || ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Use macOS with Apple Command Line Tools. Run xcode-select --install and retry." >&2
    exit 1
fi
archs=("$(uname -m)")
case "${1:-}" in
    --universal) archs=(arm64 x86_64) ;;
    "") ;;
    *) echo "Usage: ./build.command [--universal]" >&2; exit 2 ;;
esac
base="$PWD/.build"
mkdir -p "$base/modules"
out=$(mktemp -d "$base/stage.XXXXXXXX")
app="$out/Recall.app"
mkdir -p "$out/Recall.iconset" "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -module-cache-path "$base/modules" Icon.swift -o "$out/icon"
"$out/icon" "$out/Recall.iconset" "$app/Contents/Resources/Recall.icns"
cp Info.plist "$app/Contents/Info.plist"
cp Vendor/LICENSE-zstd "$app/Contents/Resources/"
bins=()
for arch in "${archs[@]}"; do
    echo "Compiling for $arch…"
    target="$arch-apple-macosx15.0"
    xcrun clang -target "$target" -O2 -c Vendor/zstddeclib.c -o "$out/zstd-$arch.o"
    xcrun swiftc -target "$target" -module-name Recall -module-cache-path "$base/modules" \
        -file-prefix-map "$PWD"=. -enable-bare-slash-regex -O -whole-module-optimization \
        -import-objc-header Vendor/Bridge.h Sources/*.swift UI/*.swift "$out/zstd-$arch.o" \
        -larchive -o "$out/Recall-$arch"
    bins+=("$out/Recall-$arch")
done
exe="$app/Contents/MacOS/Recall"
if (( ${#bins} > 1 )); then
    xcrun lipo -create "${bins[@]}" -output "$exe"
else
    cp "${bins[1]}" "$exe"
fi
xcrun strip -x "$exe"
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
if [[ -e "$base/Recall.app" ]]; then mv "$base/Recall.app" "$out/previous.app"; fi
mv "$app" "$base/Recall.app"
echo "Built $base/Recall.app"
