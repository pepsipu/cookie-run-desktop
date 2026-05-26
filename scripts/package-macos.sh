#!/bin/zsh
set -euo pipefail

swift build -c release

app=dist/CookieDesktop.app
resources=.build/release/CookieDesktop_CookieDesktop.bundle

rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/ThirdPartyLicenses"

cp .build/release/CookieDesktop "$app/Contents/MacOS/"
cp Packaging/Info.plist "$app/Contents/"
cp Packaging/CookieDesktop.icns "$app/Contents/Resources/"
cp "$resources/MenuBarIconTemplate.png" "$app/Contents/Resources/"
cp -R "$resources/RuntimeAssets" "$app/Contents/Resources/"
cp ThirdParty/spine-c/LICENSE "$app/Contents/Resources/ThirdPartyLicenses/spine-c-LICENSE.txt"

codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" dist/CookieDesktop.zip
