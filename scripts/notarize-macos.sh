#!/bin/zsh
set -euo pipefail

swift build -c release

app=dist/CookieDesktop.app
zip=dist/CookieDesktop.zip
resources=.build/release/CookieDesktop_CookieDesktop.bundle
identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' | head -n 1)

if [[ -z "$identity" ]]; then
    echo "No Developer ID Application signing identity found." >&2
    exit 1
fi

rm -rf dist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/ThirdPartyLicenses"

cp .build/release/CookieDesktop "$app/Contents/MacOS/"
cp Packaging/Info.plist "$app/Contents/"
cp Packaging/CookieDesktop.icns "$app/Contents/Resources/"
cp "$resources/MenuBarIconTemplate.png" "$app/Contents/Resources/"
cp -R "$resources/RuntimeAssets" "$app/Contents/Resources/"
cp ThirdParty/spine-c/LICENSE "$app/Contents/Resources/ThirdPartyLicenses/spine-c-LICENSE.txt"

codesign --force --timestamp --options runtime --sign "$identity" "$app"
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile CookieDesktop --wait
xcrun stapler staple "$app"
rm "$zip"
ditto -c -k --keepParent "$app" "$zip"
spctl --assess --type execute --verbose=4 "$app"
