#!/bin/zsh
set -euo pipefail
SRC="${0:A:h}"
RUN="${RECALL_BUILD:-$SRC/.build/tests}"
mkdir -p "$RUN/modules" "$RUN/work"
RUN="${RUN:A}"
ARGS=()
for item in "$@"; do ARGS+=("${item:A}"); done
cd "$RUN"
TARGET="$(uname -m)-apple-macosx15.0"
clang -target "$TARGET" -O2 -c "$SRC/Vendor/zstddeclib.c" -o zstd.o
FLAGS=(-target "$TARGET" -module-cache-path "$RUN/modules" -enable-bare-slash-regex -import-objc-header "$SRC/Vendor/Bridge.h" "$SRC"/Sources/*.swift zstd.o -larchive)
swiftc "${FLAGS[@]}" "$SRC/Tests/Checks.swift" -o check
./check "$SRC/Examples/Spanish.tsv" "${ARGS[@]}"
swiftc "${FLAGS[@]}" -D CHECKS "$SRC"/UI/*.swift "$SRC/Tests/Views.swift" -o views
./views "$SRC/Examples/Spanish.tsv"
