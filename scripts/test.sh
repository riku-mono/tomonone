#!/bin/zsh
# Builds a Debug app and runs the unit tests. Prints only what matters.
set -uo pipefail
cd "${0:A:h:h}"; unset SDKROOT
result=build/test.xcresult; rm -rf $result; mkdir -p build
xcodebuild -project Tomonone.xcodeproj -scheme Tomonone -configuration Debug -derivedDataPath build/DerivedData.noindex \
  -resultBundlePath $result test > build/test.log 2>&1
code=$?
grep -E '(error|warning): |recorded an issue' build/test.log | grep -vE 'xcodebuild\[|appintents|Details:' | sort -u
[[ -d $result ]] && xcrun xcresulttool get test-results summary --path $result 2>/dev/null | grep -E '"(passedTests|failedTests|skippedTests)"'
exit $code
