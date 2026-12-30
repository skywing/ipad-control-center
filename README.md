# iPad Control Center

Turn an iPad into a desk controller for your Mac. Jump to a waiting Claude Code or Codex session, split a Herdr pane, check token usage, or arrange Mac windows with a tap.

The native SwiftUI app runs in landscape on **iPadOS 16 or later**. Its **macOS 13+** menu bar companion runs commands and reads usage data on the Mac. The two apps pair over your local network. This project runs independently of Herdr Deck.

[Try the demo](#try-the-demo) · [Pair your iPad](#pair-your-ipad) · [Configure integrations](#configure-integrations) · [Build and test](#build-and-test)

## Screenshots

Swipe left or right to move through **Control → Monitor → Local AI → Agents → Mac**. These screenshots show the current app in the iPad simulator using sample data. Select any image to see it at full size.

### Control

[![Control page showing the focused Codex pane, waiting and completed sessions, and twelve Herdr controls](design/simulator.png)](design/simulator.png)

Tap **Switch workspace** to pick a terminal across Herdr workspaces and tabs. **Waiting** and **Done** cycle through matching sessions. Focusing a waiting agent leaves its approval request unanswered.

| Row | What you can do |
| --- | --- |
| Tabs and search | Toggle the sidebar, open Herdr’s **Go to** search, close the active tab or create a tab. |
| Navigation | Move to the previous or next workspace with the double chevrons, or the previous or next tab with the single chevrons. |
| Panes | Toggle **Zoom pane** to expand the focused pane or restore the layout. Close the pane, split right or split down. |

**Close pane** ends one terminal. **Close tab** ends every terminal in that tab. Both show the target and ask for confirmation. Companion checks the target again before closing it.

| Monitor | Local AI |
| --- | --- |
| [![Monitor with Claude and Codex allowances, a three-day chart and today’s token breakdown](design/monitor.png)](design/monitor.png) | [![Local AI with oMLX generation speed, memory, queue, daily tokens and loaded models](design/local-ai.png)](design/local-ai.png) |
| Compare three days of Claude and Codex totals alongside today’s input, output and cached tokens. **Usage details** shows seven days. | Check oMLX throughput, model memory, queue depth and loaded models. **Open dashboard** opens the selected server in the Mac browser. |

| Agents | Mac |
| --- | --- |
| [![Agents with status filters and the current session highlighted](design/agents.png)](design/agents.png) | [![Mac app launchers, window layout controls, screenshot and volume buttons](design/mac.png)](design/mac.png) |
| Filter by **Waiting**, **Working**, **Done** or **Idle**. Tap a session to focus its terminal on the Mac. | Open VS Code, Terminal, Safari or Herdr. Tile or maximize the focused window, restore its last position, copy a selected screen area or adjust audio. |

## Try the demo

1. Open [ControlCenter.xcodeproj](ControlCenter.xcodeproj) in Xcode. Select the **ControlCenter** scheme and an iPad simulator.
2. Run the app in landscape. Tap **Explore with sample data** in the connection sheet.
3. Swipe through the five pages. Demo mode sends no commands. Tap **Demo mode** in the header and choose **Exit demo** when finished.

## Pair your iPad

1. **Start Companion.** Select the **Companion** scheme and **My Mac** in Xcode, then run it. Click the iPad icon in the Mac menu bar and expand **Pair iPad**.
2. **Install the iPad app.** The project defaults to Essence Work LLC signing. For the 9.7-inch iPad Pro, see [USB installation](#usb-installation). For a different team, select **ControlCenter → Signing & Capabilities**, enable automatic signing, choose your team and use a unique bundle identifier. Run the scheme on your connected iPad.
3. **Connect both devices to the same local network.** Open **Control Center EW** on the iPad. Tap **Scan pairing code** and scan the Mac’s QR code. Allow camera and local network access on the iPad and incoming connections on the Mac when prompted.
4. **Check the connection.** The iPad header shows the Mac name when connected. Try **Mac → Safari** to test the link, or open Herdr Desktop and tap **Control → Switch workspace**.

Tap the connection status to change **Stay awake while charging** or manage pairing. Keep Companion running on the Mac. To start it automatically, install a consistently signed build in Applications and enable **Launch at login** in the menu bar panel.

### Switch between Macs

Your existing pairing carries over automatically. To add another Mac, open **Pair iPad** in its Companion menu. Tap the connection status on any iPad page, choose **Add Mac** and scan the QR code. The iPad saves the pairing in Keychain and connects to that Mac. Scanning the same code again selects the saved entry.

Tap the connection status and choose a computer under **Saved Macs** to switch. The iPad remembers your selection across launches. If the selected Mac goes offline, controls stay disabled until it reconnects or you choose another Mac. Use **… → Rename** to give a Mac a nickname on this iPad.

Switching changes the Mac that receives commands and supplies Monitor data. **Local** means the selected Mac. **Remote** and **Combined** use that Mac’s [usage sharing settings](#encrypted-remote-usage). Adding a control pairing does not enable usage sharing.

### USB installation

The company installer has been tested with a **9.7-inch iPad Pro running iPadOS 16.7.16**, Xcode 26.6 command-line tools and macOS 27.3.1. It selects Xcode for its own process only. If an older iPad is missing as a run destination, compare device support and deployment targets in [Apple’s Xcode compatibility table](https://developer.apple.com/xcode/system-requirements).

1. Sign in to Xcode with an account authorized to sign for Essence Work LLC. Install Xcode 26.6 at `/Applications/Xcode-26.6.app` or set `ICC_XCODE` to its app path. Install [ios-deploy](https://github.com/ios-control/ios-deploy) on your PATH if the project-local copy is absent.
2. Connect one unlocked 9.7-inch iPad Pro over USB. Trust the Mac and enable Developer Mode on the iPad.
3. Run [Tools/install-company.command](Tools/install-company.command) from the repository root.

```sh
./Tools/install-company.command
```

The helper allows Xcode to register the device and update provisioning. It checks the signature, team, app ID, device and profile expiration, then installs and verifies the app. Rebuild before the printed expiration date. The helper rejects profiles with seven days or less remaining.

The company build uses a separate app ID from the earlier personal build. If both are installed, open **Control Center EW** and pair it once.

<details>
<summary>Xcode 26.6 runtime troubleshooting</summary>

The original development Mac needed SDK build `23F81a` matched to the installed iOS 26.5 simulator build `23F73`. Inspect the current match before changing it. Restoring automatic selection can make the iPad unavailable again.

```sh
export DEVELOPER_DIR=/Applications/Xcode-26.6.app/Contents/Developer
xcrun simctl runtime match list
# Restore automatic selection only if needed
# xcrun simctl runtime match set iphoneos26.5 --default --sdkBuild 23F81a
```

</details>

## Configure integrations

### Herdr and Mac controls

- **Control and Agents** use Herdr Desktop and its CLI at `~/.local/bin/herdr-app`. Open a terminal in Herdr to enable pane controls.
- **Window placement** requires Accessibility access for Companion. Choose **Window control permissions** in the menu bar panel. **Restore** applies to the last window arranged by Companion while that window is focused.
- **Screenshot** starts an interactive selection on the Mac and copies it to the clipboard. macOS may ask for screen recording permission.

### Claude Code and Codex

Each Companion reads its own session logs from `~/.claude/projects` and `~/.codex/sessions`. Monitor refreshes about once a minute while visible. Tap **Refresh** for a new reading. The iPad receives aggregate estimates. Missing or duplicate records can affect the totals.

- **Claude** reports cache reads and writes separately from input. **Cached** combines both.
- **Codex** includes cached tokens in input and reasoning tokens in output. Adding the cached row to the total would double-count those tokens.
- **5 hours** and **7 days** show the remaining allowance and reset time from recorded usage events. A dash means the reading is unavailable or expired.

If Claude totals appear but its allowance bars are empty, configure Claude Code’s status line to run [Tools/claude-status.sh](Tools/claude-status.sh) by absolute path. The script reads JSON from standard input and stores only percentages and reset times in `~/.config/ipad-control-center/claude.json`. If you already use the Herdr Deck status line, you can keep it. Companion reads missing or expired windows from `~/.config/herdr-deck/claude.json` when available.

### Encrypted remote usage

Run the updated Companion on both Macs. Keep the iPad paired with the Mac you want to control. Sharing is off by default.

1. On the **remote Mac**, open **Companion → Usage sharing…**. Under **Share this Mac’s usage**, enter a name for the receiving Mac, choose **Create code**, wait for **Listening**, then choose **Copy code**.
2. Transfer the code privately, for example via Universal Clipboard. On the **iPad-paired Mac**, open **Companion → Usage sharing… → Read usage from another Mac**. Paste the code and choose **Test & connect**. If the remote name does not resolve, paste the code again and enter the remote Mac’s LAN IPv4 address under **Host override**.
3. On **Monitor**, choose **Local** for the paired Mac, **Remote** for all reachable remote Macs, or **Combined** for both. The choice applies to allowances, the chart, today’s breakdown and seven-day details. Offline Macs are listed and excluded from totals.

For each provider and day, matching log filenames count once using the larger total. Renamed copies can count twice. Each Mac uses its own local day, so use the same time zone for consistent comparisons. Allowances show the freshest unexpired reading per window and assume the same provider accounts across Macs. Percentages are never added.

Each code contains a private 256-bit TLS pre-shared key. Companion marks copied codes as sensitive and temporary and clears the unchanged clipboard after 90 seconds while running. Clipboard managers can ignore these markers. The code remains valid until revoked.

Companion stores the pairing in Keychain. Anyone with the code can read seven days of token counts grouped by hashed log filename, allowance readings and timestamps. The connection cannot issue commands or retrieve prompts, raw logs, credentials or another Mac’s reports. Keep the Macs on a trusted network and allow the publishing Mac’s single usage-sharing TCP port through its firewall. The default is **14335**. oMLX on 18443 and the iPad control connection are independent.

**Upgrading existing pairings** — Update Companion on both Macs, preferably the receiving Mac first. Each grant keeps its existing identifier and secret. Saved sources and freshly imported v1.1 codes using 14336–14342 retain their original port as a fallback until an authenticated reading succeeds on 14335. If the publisher has already upgraded, Companion can also recover a stale invitation by testing the shared port. A modern publisher can still deliberately use a port in the old range. Once upgraded, the publisher listens only on the selected port. A receiver still running an older build on a former port must be updated or given a fresh copy of its existing code.

**Changing the port** — In **Share this Mac’s usage**, enter a TCP port from 1024 to 65535 (except 18443) and choose **Apply**. All grants use that one port. If sharing is active and the new port is unavailable, Companion restores the old listener. On each receiving Mac, choose **Edit port** beside the source, enter the new port, then choose **Test & save**. The address changes only after successful authentication. No new key is required.

Use **Remove** to stop reading a source. Use **Revoke** on the remote Mac to invalidate a code. Revoking all codes stops sharing.

### oMLX

**This Mac** reads `~/.omlx/settings.json`. When `tls.enabled` is true, Companion uses the Mac’s Bonjour hostname and `tls.port` (default **18443**) for both statistics and the dashboard. The server certificate must cover that hostname. If TLS fails, Companion does not retry over HTTP. Installations with TLS disabled or no TLS settings keep using the local loopback HTTP port.

1. Open **Companion → oMLX server…** on each Mac that reads oMLX. Enter the HTTPS base URL, for example `https://studio.local:18443`, without `/admin` or `/v1`. Enter the API key if required. You can reuse the existing key for the same address. Editing the address clears the credential and certificate selection.
2. Leave **System default** selected if macOS trusts the server. Otherwise choose **Custom root CA → Import certificate…**. Select a single public root certificate in PEM or DER format and compare its SHA-256 fingerprint with a trusted copy. For mkcert, use `rootCA.pem` from `mkcert -CAROOT`. Never copy the private key. Keep certificates outside the project.
3. Choose **Test & use**. A successful test saves the custom URL, API key and optional certificate in this Mac’s Keychain. A failed test leaves the active configuration unchanged. To change trust, choose **Replace…** or **System default**, then test again. **Use this Mac** removes the entire custom configuration.

Custom trust applies only to Companion’s oMLX requests. The certificate and API key stay on the Mac. The iPad’s **Local AI** page shows the connection type while online. **Open dashboard** uses the Mac browser, which needs its own trust configuration. Redirects are blocked. Manually configuring HTTP requires confirmation and exposes the key and readings in transit.

## Pairing and privacy

Keep the pairing QR code private. Anyone with it can issue commands on the Mac. The apps use Bonjour for discovery, TLS with a shared key for communication and Keychain for stored pairing data. Companion accepts one active iPad connection at a time.

- **… → Forget Mac** removes only that pairing from the iPad after confirmation. If you forget the active Mac, choose another one explicitly.
- **Reset pairing** in Companion disconnects the iPad, invalidates the old code and prevents queued commands from the previous connection from starting. Scan the new code to reconnect.
- Keep signing files, local settings, credentials and pairing screenshots out of Git. See [.gitignore](.gitignore) for the excluded file patterns.

## Build and test

Run these checks from the repository root with full Xcode installed. The iPad build below skips signing.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
xcodebuild -project ControlCenter.xcodeproj -scheme Companion -destination 'platform=macOS' CODE_SIGN_IDENTITY=- build
xcodebuild -project ControlCenter.xcodeproj -scheme ControlCenter -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

To prepare a local, ad-hoc signed universal Companion ZIP and SHA-256 checksum under `dist/`, run `Tools/package-companion.command`. The script checks the original and extracted app for certificate and key files, verifies both architectures and validates the signature. The USB installer runs the same bundle check before installing the iPad app.

Xcode includes only Swift sources and asset catalogs from the synchronized folders. Keep private files outside the project. Run `Tools/test-bundle-exclusions.command` to build isolated copies of both targets with dummy certificate files and verify they stay out of the apps. If adding new resource types, update the project inclusion list deliberately.

For the UI smoke test, select **ControlCenter** and an iPad simulator in Xcode, then choose **Product → Test**. The test uses demo data and checks the five-page swipe order, close confirmations and Monitor layout.

The [original mockups](design/screens) and [early button guide](design/iPad-Control-Center-Guide.pdf) are archived design references. They include pages that have since been removed.
