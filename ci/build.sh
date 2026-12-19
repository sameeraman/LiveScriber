#!/bin/bash
set -euo pipefail
mkdir -p results
args=(-quiet -project livescriber.xcodeproj -scheme livescriber -derivedDataPath build
      -destination 'platform=macOS,arch=arm64' -onlyUsePackageVersionsFromResolvedFile)
if [[ ${1:-} == test ]]; then
    xcodebuild "${args[@]}" -configuration Debug -resultBundlePath results/Tests.xcresult \
        -enableCodeCoverage YES test
else
    xcodebuild "${args[@]}" -configuration Release build
    app=build/Build/Products/Release/livescriber.app
    codesign --verify --deep --strict "$app"
    plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" > results/version
    ditto -c -k --sequesterRsrc --keepParent "$app" results/LiveScriber.zip
fi
