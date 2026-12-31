#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
xcodebuild -project 7z4darwin.xcodeproj -scheme 7-Zip -configuration Debug -derivedDataPath .build build
bundle=.build/Checks.app/Contents
mkdir -p "$bundle/Frameworks" "$bundle/MacOS" "$bundle/Resources"
cp -R .build/Build/Products/Debug/7-Zip.app/Contents/Resources/ "$bundle/Resources/"
cp .build/Build/Products/Debug/7-Zip.app/Contents/Frameworks/lib7zip.dylib "$bundle/Frameworks/"
xcrun clang -L"$bundle/Frameworks" -l7zip -Wl,-rpath,@executable_path/../Frameworks -IShared -framework Cocoa Tests/RoundTrip.m Tests/Engine.m Shared/Language.m Shared/Integration.m Shared/Archive*.m 7zFM/*.m -o "$bundle/MacOS/Checks"
PATH=/usr/bin:/bin:/usr/sbin:/sbin "$bundle/MacOS/Checks"
