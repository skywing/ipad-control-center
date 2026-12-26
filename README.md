# iPad Control Center

Native SwiftUI controller for an iPad on a coding desk, with a macOS menu bar companion. Designed for the 9.7-inch iPad Pro in landscape, starting at iPadOS 16.0. The Mac handles commands, terminal discovery and usage data. No browser, cloud relay, Ulanzi software or Herdr Deck checkout is needed.

![Control page in the iPad simulator](design/simulator.png)


## Try it

Open **ControlCenter.xcodeproj** in full Xcode 16 or newer. Select the **ControlCenter** scheme and an iPad simulator. Run and tap **Explore with sample data**. Swipe left for the next page or right for the previous one. The seven dots indicate your position. Tap the connection status at the top to switch modes. Demo mode never sends commands.

## Connect a real iPad

1. Select the **Companion** scheme and **My Mac** (macOS 13 or later). Run the app. Click the landscape iPad icon in the menu bar and expand **Pair iPad**. Keep the QR code private.
2. In Xcode Settings, sign in with your Apple account. Select the **ControlCenter** target, open **Signing & Capabilities**, choose your team and enable automatic signing. If the identifier is unavailable, change it to a unique one. Select your connected iPad as the run destination, trust the Mac and enable Developer Mode if prompted. Run **ControlCenter**.
3. Put both devices on the same local network. Allow local network access and incoming connections when prompted. In the iPad app, tap **Scan pairing code**, allow camera access and scan the Mac code. The Mac name appears when the connection is ready. Use **Pair Mac** in the header to return to connection settings.
4. Open Herdr Desktop on the Mac and try **Switch workspace**. For window placement, allow Companion in **System Settings → Privacy & Security → Accessibility**. Screenshot selection may also require Screen Recording permission. Give only the permissions you need.

The iPad stays awake while charging by default. Change this in connection settings. Keep Companion running while using the controller. If you use launch at login, install a consistently signed build in Applications first.

## Pages

| Page | Available controls |
| --- | --- |
| Control | Choose a terminal across spaces and tabs, jump to waiting or finished agents, split or zoom panes, toggle the sidebar, start Claude Code, Codex, a shell or a tab. Waiting only changes focus. |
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
- **Optional Claude limits** use [Tools/claude-status.sh](Tools/claude-status.sh). If you want this integration, configure Claude Code's status line command to invoke the script by absolute path. It reads the status JSON on standard input and saves only usage percentages and reset times to `~/.config/ipad-control-center/claude.json`. Preserve any existing status line. The app makes no settings changes.
- **oMLX** uses the configured port and API key from `~/.omlx/settings.json` for local HTTP GET requests to the stats and daily usage endpoints on 127.0.0.1. Credentials stay on the Mac. Monitor and Local AI refresh only when selected.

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
