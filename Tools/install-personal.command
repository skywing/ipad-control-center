#!/bin/zsh
# USB deployment for a personal 9.7-inch iPad Pro. Never select a company team.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${ICC_XCODE:-/Applications/Xcode-26.6.app}/Contents/Developer"
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] || { echo "Set ICC_XCODE to the Xcode 26.6 app path."; exit 1; }

installer="$PWD/.build/deploy-tools/ios-deploy/1.12.2/bin/ios-deploy"
if [[ ! -x "$installer" ]]; then
  installer=$(command -v ios-deploy) || { echo "Install ios-deploy with Homebrew first."; exit 1; }
fi
team=$(defaults export com.apple.dt.Xcode - | /usr/bin/python3 -c '
import sys, plistlib
groups = plistlib.loads(sys.stdin.buffer.read()).get("IDEProvisioningTeamByIdentifier", {})
teams = {x["teamID"] for group in groups.values() for x in group
         if isinstance(x, dict) and x.get("isFreeProvisioningTeam") is True and x.get("teamID")}
if len(teams) != 1:
    sys.exit("Sign into a single Personal Team in Xcode before using this helper.")
print(teams.pop())')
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
  -derivedDataPath .build/Xcode26 -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$team" build
app=.build/Xcode26/Build/Products/Release-iphoneos/ControlCenter.app
codesign --verify --strict "$app"
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
"$installer" --no-wifi --id "$device" --timeout 30 --bundle "$app"
"$installer" --no-wifi --id "$device" --timeout 15 --exists --bundle_id "$bundle"
