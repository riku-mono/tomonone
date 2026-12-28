#!/bin/zsh
# Renders the mock-ups to docs/design/*.png.
set -euo pipefail
cd "${0:A:h}"; unset SDKROOT
out=../../build/d0.noindex; mkdir -p $out ../../docs/design
xcrun swiftc -swift-version 6 -default-isolation MainActor -parse-as-library -target arm64-apple-macosx27.0 DesignTokens.swift Model.swift PanelView.swift Render.swift -o $out/render
$out/render ../../docs/design
