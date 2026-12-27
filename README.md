# iPad Control Center

Native SwiftUI controller for an iPad on a coding desk, with a macOS menu bar companion. Designed for the 9.7-inch iPad Pro in landscape, starting at iPadOS 16.0. The Mac handles commands, terminal discovery and usage data. No browser, cloud relay, Ulanzi software or Herdr Deck checkout is needed.

![Control page in the iPad simulator](design/simulator.png)

## Try it

Open **ControlCenter.xcodeproj** in full Xcode 16 or newer. Select the **ControlCenter** scheme and an iPad simulator. Run and tap **Explore with sample data**. Swipe left for the next page or right for the previous one. The seven dots indicate your position. Tap the connection status at the top to switch modes. Demo mode never sends commands.

## Connect a real iPad

**For the 9.7-inch iPad Pro on iPadOS 16.7.16**, use Xcode 26.6 on macOS 26.2–26.x for direct USB development. Xcode 27.3 can compile this app for iPadOS 16, but its device support begins at version 17. A connected older iPad can appear under USB and still be unavailable as a Run destination. Compare the Deployment Targets and Device Support columns in [Apple’s Xcode compatibility table](https://developer.apple.com/xcode/system-requirements).

You can sign and install the iPad app on a different compatible Mac. Keep Companion on the Mac you want to control. Only the iPad app needs to be built on the signing Mac.

1. Select the **Companion** scheme and **My Mac** (macOS 13 or later). Run the app. Click the landscape iPad icon in the menu bar and expand **Pair iPad**. Keep the QR code private.
2. In Xcode Settings, sign in with your Apple account. Select the **ControlCenter** target, open **Signing & Capabilities**, choose your team and enable automatic signing. If the identifier is unavailable, change it to a unique one. Select your connected iPad as the run destination, trust the Mac and enable Developer Mode if prompted. Run **ControlCenter**.
3. Put both devices on the same local network. Allow local network access and incoming connections when prompted. In the iPad app, tap **Scan pairing code**, allow camera access and scan the Mac code. The Mac name appears when the connection is ready. Use **Pair Mac** in the header to return to connection settings.
4. Open Herdr Desktop on the Mac and try **Switch workspace**. For window placement, allow Companion in **System Settings → Privacy & Security → Accessibility**. Screenshot selection may also require Screen Recording permission. Give only the permissions you need.

The iPad stays awake while charging by default. Change this in connection settings. Keep Companion running while using the controller. If you use launch at login, install a consistently signed build in Applications first.

### Company team USB installation

On macOS 27.3.1 we verified USB installation on iPadOS 16.7.16 using the Xcode 26.6 command-line tools. Apple does not officially support this combination. Leave the newer Xcode in place. The helper sets `DEVELOPER_DIR` only for its own process.

1. Keep Xcode 26.6 at `/Applications/Xcode-26.6.app`, with its iOS 26.5 platform installed. The helper uses a project-local copy of [ios-deploy](https://github.com/ios-control/ios-deploy) if present, otherwise it looks for `ios-deploy` on PATH.
2. Connect one unlocked 9.7-inch iPad Pro by USB. Trust the Mac and enable Developer Mode on the iPad.
3. Run [install-company.command](Tools/install-company.command) with an Xcode account that can sign for Essence Work LLC. The helper checks the profile’s team, app ID, device and expiration before installing. It prints the expiration date so you can rebuild before it expires.
4. Open **Control Center EW** from the Home Screen. The company build uses a separate app ID, so the first installation keeps the personal copy and requires fresh pairing. If prompted to trust the developer, go to Settings → General → VPN & Device Management and select your own developer account. Pair through Companion's menu bar icon.

On this machine, SDK build `23F81a` required an explicit match to the installed iOS 26.5 simulator build `23F73`. The override is specific to that SDK build. To inspect or undo it, run the following in a shell with Xcode 26.6 selected. Removing it can make the iPad destination unavailable again.

```sh
export DEVELOPER_DIR=/Applications/Xcode-26.6.app/Contents/Developer
xcrun simctl runtime match list
# Restore automatic selection only if needed
# xcrun simctl runtime match set iphoneos26.5 --default --sdkBuild 23F81a
```

[Apple's free provisioning profiles expire after seven days](https://developer.apple.com/help/account/basics/about-your-developer-account/). Run the helper again to renew the installation. Keep the same bundle identifier and signing team.

## Pages

| Page | Available controls |
| --- | --- |
| Control | Choose a terminal or jump to a waiting or finished agent. Toggle the sidebar, open Herdr’s Go to search, close a tab or open a new one. The second row moves to the previous or next Herdr workspace or tab. Zoom pane toggles between the focused pane and the full layout. Both close actions ask for confirmation. Close pane shows the target on the iPad. Companion runs Herdr’s `pane.close` only after you tap **Confirm close** and the tab, pane and terminal still match. Split right and Split down add panes. |
| Automation | Preview and edit prompts. The Mac verifies the focused terminal again and uses conditional idle submission. Run tests or Git checks in a new pane. Start dev launches a managed npm process in the local space folder. |
| Monitor | View local daily token estimates and recorded allowance windows. Refresh or open the daily breakdown. |
| Local AI | Read oMLX throughput, memory, queue, daily tokens and loaded models. Open the admin dashboard on the Mac. |
| Agents | Filter by state and tap a row to focus that exact session. |
| Mac | Open VS Code, Terminal, Safari or Herdr. Arrange the focused window, restore the last arrangement, select a screenshot to copy or control sound. |
| Custom | Start coding, review changes, or edit saved tiles. Each saved tile selects one predefined action. Use the grid editor to name, choose icons, reorder and delete tiles. |

### Integrations

- **Herdr** needs the Desktop and Core CLIs at `~/.local/bin/herdr-app` and `~/.local/bin/hc`. AI session buttons also need the relevant CLIs in the Herdr environment. Opening an agent does not answer a pending approval.
- **Development** expects npm on the Mac and a trusted project. Check the folder before confirming. Tests and dev scripts execute project code. Start coding opens VS Code, runs `npm run dev` and opens `http://localhost:3000`. Review changes runs `git diff` and `npm test`. End session opens Git status and interrupts only a server launched by this Companion for the current space. Project docs opens the local README. Focus mode runs a Mac shortcut named **Control Center Focus** that you configure in Shortcuts.
- **Usage** is estimated from recent JSONL files in `~/.claude/projects` and `~/.codex/sessions`. Cached tokens are included. Local records can be missing or duplicated. Codex limits come from recorded rate-limit events. A dash means unavailable or expired. No billing API is called.
- **Optional Claude limits** use [Tools/claude-status.sh](Tools/claude-status.sh). If you want this integration, configure Claude Code's status line command to invoke the script by absolute path. It reads the status JSON on standard input and saves only usage percentages and reset times to `~/.config/ipad-control-center/claude.json`. If you already use the Herdr Deck status line, keep it. Companion reads valid windows from its local numeric snapshot at `~/.config/herdr-deck/claude.json` when the corresponding native window is missing, invalid or expired. Nothing is written to the other project or to Claude settings.
- **oMLX** defaults to **This Mac**, reading the port and API key from `~/.omlx/settings.json` for requests to 127.0.0.1. Monitor and Local AI refresh only when selected.

### Choose another oMLX server

Open Companion in the Mac menu bar and expand **oMLX server**. Enter the server's base URL, such as `https://studio.local:8443`, and its API key if required. Omit `/admin` and `/v1`. Choose **Test & use**. The server must be reachable from the Mac and expose the oMLX admin stats API. A proxy prefix is supported. A server exposing only an OpenAI-compatible chat API will not work.

Companion keeps the current selection if the test fails. On success it saves the custom address and key in the Mac Keychain. Local AI and Open dashboard use that endpoint. The dashboard uses the Mac browser's own login. The key is never sent to the iPad. HTTP requires explicit confirmation and exposes the key in transit. Prefer HTTPS with a certificate trusted by the Mac. Redirects are rejected. **Use this Mac** clears the saved custom endpoint and key.

### Pairing and trust

Bonjour resolves a random service name. The QR code contains a 256-bit shared secret stored in Keychain. The apps use Network.framework with TLS-PSK and length-prefixed JSON. Anyone with the code can issue the supported commands, including prompts that can cause file changes. Pair only your own device on a trusted network. One active connection is supported. **Forget Mac** clears the iPad key. **Reset pairing** on the Mac disconnects clients and invalidates all prior codes. There is no remote shell input field. Disconnected commands are never queued for replay.

## Development

If Command Line Tools is the default, set the developer directory for this shell. No global toolchain change is necessary.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
xcodebuild -project ControlCenter.xcodeproj -scheme Companion -destination 'platform=macOS' CODE_SIGN_IDENTITY=- build
xcodebuild -project ControlCenter.xcodeproj -scheme ControlCenter -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

For the UI smoke test select ControlCenter and an installed iPad simulator in Xcode, then choose Product → Test. Tests use demo data. The Swift package contains only the shared code and its tests. Open the Xcode project to run the apps.

The [original screen designs](design/screens) and [button guide](design/iPad-Control-Center-Guide.pdf) document the concept. The table above describes the current implementation.
