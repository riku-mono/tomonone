#!/bin/zsh
# Builds build/m0.noindex/M0Probe.app. Signed with a real identity so that the
# audio-capture permission survives rebuilds.
set -euo pipefail
cd "${0:A:h}"
unset SDKROOT
out=../../build/m0.noindex; app=$out/M0Probe.app
mkdir -p $app/Contents/MacOS
cp Info.plist $app/Contents/Info.plist
xcrun clang -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=27.0 -c rt.c -o $out/rt.o
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx27.0 \
  -import-objc-header rt.h HAL.swift Engine.swift Tone.swift App.swift $out/rt.o -o $app/Contents/MacOS/M0Probe
codesign --force --sign "${SIGN_IDENTITY:-Apple Development}" $app
echo "${app:A}"
