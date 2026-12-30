#!/bin/zsh
# Build, sign and verify the app before replacing the local release candidate.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
xcodebuild -quiet -project ControlCenter.xcodeproj -scheme Companion \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$work/derived" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build
app="$work/derived/Build/Products/Release/Companion.app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
archive="Companion-v${version}-macOS-universal.zip"
verify_companion() {
  /usr/bin/python3 Tools/verify-bundle.py "$1"
  codesign --verify --deep --strict --all-architectures "$1"
  lipo "$1/Contents/MacOS/Companion" -verify_arch arm64 x86_64
}
verify_companion "$app"
ditto -c -k --keepParent "$app" "$work/$archive"
ditto -x -k "$work/$archive" "$work/extracted"
verify_companion "$work/extracted/Companion.app"
(cd "$work" && shasum -a 256 "$archive" > "$archive.sha256")
mv "$work/$archive" "$work/$archive.sha256" dist/
(cd dist && shasum -a 256 -c "$archive.sha256")
