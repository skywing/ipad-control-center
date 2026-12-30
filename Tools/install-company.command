#!/bin/zsh
# USB deployment for the Essence Work LLC development team.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${ICC_XCODE:-/Applications/Xcode-26.6.app}/Contents/Developer"
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] || { echo "Set ICC_XCODE to the Xcode 26.6 app path."; exit 1; }

installer="$PWD/.build/deploy-tools/ios-deploy/1.12.2/bin/ios-deploy"
if [[ ! -x "$installer" ]]; then
  installer=$(command -v ios-deploy) || { echo "Install ios-deploy with Homebrew first."; exit 1; }
fi
team=98ME3FWR4D
device=$(xcrun xcdevice list --timeout 5 | /usr/bin/python3 -c '
import sys, json
matches = [x for x in json.load(sys.stdin) if x.get("modelCode") in ("iPad6,3","iPad6,4")
           and not x.get("simulator") and x.get("interface") == "usb"]
if len(matches) != 1:
    sys.exit("Connect one unlocked 9.7-inch iPad Pro by USB and trust this Mac.")
x = matches[0]
if not x.get("available"):
    sys.exit(x.get("error",{}).get("description","iPad unavailable"))
print(x["identifier"])')

xcodebuild -quiet -project ControlCenter.xcodeproj -scheme ControlCenter \
  -configuration Release -destination "platform=iOS,id=$device" \
  -derivedDataPath .build/Xcode26Company -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$team" build
app=.build/Xcode26Company/Build/Products/Release-iphoneos/ControlCenter.app
codesign --verify --strict "$app"
/usr/bin/python3 Tools/verify-bundle.py "$app"
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
security cms -D -i "$app/embedded.mobileprovision" | /usr/bin/python3 -c '
import datetime, plistlib, sys
team, device, bundle = sys.argv[1:]
p = plistlib.loads(sys.stdin.buffer.read())
expiry = p["ExpirationDate"]
prefix = p["ApplicationIdentifierPrefix"][0]
allowed = p["Entitlements"]["application-identifier"]
if (p["TeamIdentifier"] != [team] or bundle != "com.essencework.ipadcc.ControlCenter"
        or allowed not in (prefix + "." + bundle, prefix + ".*")):
    sys.exit("Unexpected signing team or application identifier.")
if device not in p.get("ProvisionedDevices", []):
    sys.exit("This profile does not cover the connected iPad.")
if expiry <= datetime.datetime.utcnow() + datetime.timedelta(days=7):
    sys.exit("The profile expires within a week. Refresh company signing in Xcode.")
print("Verified", p["TeamName"], bundle, "profile expires", expiry, "UTC")
' "$team" "$device" "$bundle"
"$installer" --no-wifi --id "$device" --timeout 30 --bundle "$app"
"$installer" --no-wifi --id "$device" --timeout 15 --exists --bundle_id "$bundle"
