#!/bin/bash
# Builds AltLoadSignIn.dylib from SignIn.m. Needs Xcode; the result is committed, as
# altpair is built on Linux. Pass iphonesimulator and an output path to test it there.
set -euo pipefail
cd "$(dirname "$0")"
SDK="${1:-iphoneos}"
OUT="${2:-AltLoadSignIn.dylib}"
TARGET="arm64-apple-ios15.0"
[ "$SDK" = iphonesimulator ] && TARGET="$TARGET-simulator"
xcrun --sdk "$SDK" clang -target "$TARGET" -dynamiclib -fobjc-arc -Os -Wall \
    -framework Foundation -framework Security -framework CoreData \
    -install_name @rpath/AltLoadSignIn.dylib -Wl,-dead_strip \
    -o "$OUT" SignIn.m
strip -x "$OUT"
codesign --force --sign - "$OUT"
