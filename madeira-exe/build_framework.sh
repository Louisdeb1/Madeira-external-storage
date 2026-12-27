#!/bin/bash
# usage: build_framework.sh <iphoneos|iphonesimulator> <folder>    builds <folder>/MadeiraExe.framework
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; out="$2/MadeiraExe.framework"
target=arm64-apple-ios18.0; [ "$1" = iphonesimulator ] && target+=-simulator
mkdir -p "$out"; cp "$here/Framework-Info.plist" "$out/Info.plist"
xcrun --sdk "$1" clang -target "$target" -isysroot "$(xcrun --sdk "$1" --show-sdk-path)" -dynamiclib -O2 \
  -fobjc-arc -fmodules -Wall -Wextra -Werror -Wno-unused-parameter -I "$here" \
  -install_name @rpath/MadeiraExe.framework/MadeiraExe "$here"/MadeiraExe.m "$here"/MXStage.m "$here"/MXTuya.m "$here"/MXCodes.m "$here"/MXLights.m "$here"/mx_core.c -o "$out/MadeiraExe"
codesign --force --sign - "$out"
