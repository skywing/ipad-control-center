#!/bin/zsh
# Use a scratch copy so real credentials never enter these regression fixtures.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p .build
work=$(mktemp -d "$root/.build/test-bundles.XXXXXX")
git ls-files --cached --others --exclude-standard -z -- Shared Mac iPad Configuration ControlCenter.xcodeproj UITests |
  tar -cf - --null -T - | tar xf - -C "$work"
cd "$work"
for folder in Shared Mac iPad; do
  mkdir -p "$folder/Fixtures"
  for file in rootCA.pem rootCA-key.pem public.crt sample.der uppercase.PEM; do
    echo 'NONSECRET TEST MARKER' > "$folder/Fixtures/$folder-$file"
  done
done
echo 'NONSECRET TEST MARKER' > Shared/rootCA-key.pem
for scheme in Companion ControlCenter; do
  platform=macOS
  if [[ $scheme = ControlCenter ]]; then platform=iOS; fi
  xcodebuild -quiet -project ControlCenter.xcodeproj -scheme "$scheme" -configuration Release \
    -destination "generic/platform=$platform" -derivedDataPath dd CODE_SIGNING_ALLOWED=NO build
done
for app in dd/Build/Products/Release/Companion.app dd/Build/Products/Release-iphoneos/ControlCenter.app; do
  /usr/bin/python3 "$root/Tools/verify-bundle.py" "$app"
  if grep -rl 'NONSECRET TEST MARKER' "$app"; then exit 1; fi
done
mkdir Negative.app
cp Shared/rootCA-key.pem Negative.app/example.PEM
if /usr/bin/python3 "$root/Tools/verify-bundle.py" Negative.app 2>/dev/null; then exit 1; fi
echo 'Bundle exclusions passed for both apps. The verifier rejected the negative fixture.'
