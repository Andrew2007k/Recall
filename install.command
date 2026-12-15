#!/bin/zsh
# Build the checked-out source on this Mac. No downloads or administrator access.
set -euo pipefail
cd "${0:A:h}"
folder="${RECALL_INSTALL_DIR:-$HOME/Applications}"
dest="$folder/Recall.app"
if [[ -z "${RECALL_INSTALL_DIR:-}" && -e /Applications/Recall.app && ! -e "$dest" ]]; then
    echo 'Recall already exists in /Applications. To update, quit Recall and replace it with the latest release in Finder.' >&2
    exit 1
fi
check_target() {
    if [[ -L "$dest" ]]; then echo "Refusing to replace a symlink at $dest" >&2; exit 1; fi
    if [[ -e "$dest" ]]; then
        local identifier
        identifier=$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist" 2>/dev/null || true)
        if [[ "$identifier" != local.recallcards.mac ]]; then
            echo "Another app already occupies $dest. Choose a different RECALL_INSTALL_DIR." >&2
            exit 1
        fi
        if pgrep -x Recall >/dev/null; then echo 'Quit Recall before updating.' >&2; exit 1; fi
    fi
}
check_target
./build.command
mkdir -p "$folder"
stage=$(mktemp -d "$folder/.recall-install.XXXXXXXX")
ditto .build/Recall.app "$stage/Recall.app"
codesign --verify --strict "$stage/Recall.app"
check_target
if [[ -e "$dest" ]]; then mv "$dest" "$stage/previous"; fi
if ! mv "$stage/Recall.app" "$dest"; then
    if [[ -e "$stage/previous" ]]; then mv "$stage/previous" "$dest"; fi
    exit 1
fi
if [[ -d "$stage/previous" ]]; then
    mv "$stage/previous" ".build/previous-${stage:t}"
fi
rmdir "$stage"
echo "Installed $dest"
if [[ "${RECALL_NO_OPEN:-0}" != 1 ]]; then open "$dest"; fi
