#!/bin/zsh
# Builds the touchable prototype. --selftest drives it with events inside its own process.
set -euo pipefail
cd "${0:A:h}"; unset SDKROOT
app=../../build/d0.noindex/D0Prototype.app; mkdir -p $app/Contents/MacOS
cat > $app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>me.riku-mono.d0prototype</string>
<key>CFBundleName</key><string>D0 Prototype</string>
<key>CFBundleExecutable</key><string>D0Prototype</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>27.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
xcrun swiftc -O -swift-version 6 -default-isolation MainActor -parse-as-library -target arm64-apple-macosx27.0 \
  DesignTokens.swift Model.swift PanelView.swift Prototype.swift -o $app/Contents/MacOS/D0Prototype
codesign --force --sign "${SIGN_IDENTITY:-Apple Development}" $app
echo "${app:A}"
