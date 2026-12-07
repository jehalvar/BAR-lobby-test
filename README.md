# BAR-lobby-test

Experimental Chobby client with a combined browser for independent BAR lobby servers. This is a community development fork, not an official BAR release.

The client opens on **Discover**, with a featured match, map cards and server filters. **Play** holds the current-server browser, skirmishes, scenarios and replays. **Social** opens chat, friends and parties. The dark grid, cyan accents and technical typography take inspiration from [BAR Fight](https://bar-fight.com/). Use **Preview** on Discover to try the gallery with sample rooms while signed out, and **Lobby animations** in Settings to control tab and featured map transitions.

**Profile** shows available rank and OpenSkill for your current lobby account. Local history comes from recent saved replays and can also be searched by player name while signed out. A local replay can match a name without identifying its server. **Load BAR history** requests the signed-in official account's public matches when clicked. Community server usernames are not sent to that service.

## What works in this first version

The 0.2 development update improves the browser layout and audits server switching. It adds server editing/removal, a clearly labelled **Preview** with local sample rooms, stable list refreshes, connection-data information, and fixes for account/chat isolation. See the [audit findings and validation](docs/AUDIT.md).

- **Browse all servers** opens a native Chobby window with server filters, room/map search, waiting-only filtering and room details.
- Connect separate accounts to several configured servers and view their rooms together. Each room retains its server identity, even when two servers use the same room ID.
- Joining a room on another server switches Chobby's active gameplay connection, checks that the room still exists, then uses the existing join/download flow. Leave your current room or game before switching.
- The previous server reconnects as a background browsing session. Background sessions cannot join rooms, launch games or execute private-message commands.
- Add, edit and remove hostname/IPv4 + port profiles while disconnected. Removed presets stay removed after restarting. Background credentials stay in memory and are discarded on disconnect or exit; public endpoint profiles are saved.

This remains a development build. Automated checks and native startup tests do not establish end-to-end match compatibility. Local diagnostic captures have recorded user-operated server logins and handoffs; a complete multiplayer match still needs testing.

## Server presets

The community endpoints were checked against [beyondallreason.bar's directory](https://beyondallreason.bar/servers/) on 4 December 2026. That website is a directory and launcher project, not a lobby endpoint itself.

| Preset | Lobby endpoint | Initial support |
| --- | --- | --- |
| Official BAR | `server4.beyondallreason.info:8200` | Browse and active-session handoff; operator permission unconfirmed |
| SolarGang BAR Server | `server.solargang.bar:8200` | Browse and active-session handoff |
| BARcn | `38.76.194.60:8200` | Browse and active-session handoff; content compatibility unverified |
| Modded BAR | `moddedbar.duckdns.org:8200` | Browse only; its separate content sources are not integrated |

Presets are a checked-in snapshot, not an automatically refreshed global directory. There is no universal discovery protocol for every BAR server. The launcher-selected server is included on initial setup. No extra server connects until you select a server and choose **Connect**. Accounts, moderation, ratings and friends remain server-specific.

## Run on Windows

### Installer for other players

Share `BAR-Community-Lobby-Setup-0.3.0.exe` from `dist/installer`. Players run Setup, then open **BAR Community Lobby** from the Start menu (an optional desktop shortcut is available). **No existing BAR installation, Git, Python or command-line setup is required.** Setup runs for the current Windows user without administrator access.

The installer includes the custom lobby and its own reviewed launcher service. Engine, game and maps download on demand, so the first launch needs internet access and several GB of space. SolarGang is selected initially; automatic login starts disabled. Other servers are available through **Multiplayer → Browse all servers**.

The installed edition keeps settings, downloads and diagnostics in `%LOCALAPPDATA%\BAR-lobby-test-data`; it does not import anyone's account or use a preinstalled official launcher. Official BAR updates cannot replace its lobby or bundled launcher service. Game/engine downloads still update; lobby/service updates require a new community installer. All bundled service files are checked before startup, and missing/changed files cause a repair error. Use the community shortcut for these protections.

Windows **Installed apps** lists an uninstaller. Uninstall removes program files and shortcuts while preserving game downloads, account settings and diagnostic files. The installer remains an unsigned test release; testing a full match and a separate clean PC is still required. Source/build instructions are in [Windows packaging](docs/WINDOWS_PACKAGE.md).

### Packaged EXE

The earlier portable `dist/windows/BAR-lobby-test.exe` embeds this fork and launches it through an existing BAR installation. Double-click it and select your installed `Beyond-All-Reason.exe` on first run. This portable variant differs from the installer above, which carries its own service. Use the custom EXE as your entry point. The original BAR shortcut still launches its normal client; the custom EXE does not overwrite that executable.

The packaged lobby starts fullscreen with SolarGang selected. Its new account settings have automatic login and Steam authentication disabled; no credentials are imported. Its private settings and logs live in `%LOCALAPPDATA%\BAR-lobby-test-player`. Normal map, engine and game-content downloads remain available through the installed launcher's download service.

**The custom lobby does not auto-update.** It has a unique archive name and is selected explicitly. The launcher configuration never selects or downloads the official Chobby package and cannot be replaced by the upstream configuration feed. Engine metadata is read separately, accepting only the expected engine version and official engine download URL. Launcher self-updating is disabled for this entry point. If the installed launcher EXE or its application archive changes, this build refuses to launch until a reviewed replacement EXE is built. It never falls back to stock Chobby.

To update the custom client, review and merge upstream changes, run the tests, then build and distribute a new EXE. This keeps the telemetry changes under this fork's control without freezing game/map downloads. This is not a permanent update strategy for an unmaintained fork: launcher and lobby security fixes still need review and new releases.

The analytics, roster-report and crash-report blocks apply to this lobby. Ordinary login/download/game traffic, optional community widgets, and other running clients are separate. Launching the original BAR shortcut is outside these protections. This is not a system-wide network blocker.

Build on Windows with Python 3.11+ and the Windows .NET Framework compiler:

```powershell
python tools/build_windows.py --launcher 'C:\path\to\Beyond-All-Reason.exe' --content-config 'C:\path\to\data\config.json'
```

Output: `dist/windows/BAR-lobby-test.exe`. It embeds the tracked lobby assets, so it is large (approximately 400 MiB). Build outputs are excluded from Git. The EXE is unsigned and currently tied to the reviewed installed launcher binaries; it is a test release, not a universal BAR installer. Distribute the corresponding source revision alongside a release and retain the upstream asset/source notices. See [packaging details](docs/WINDOWS_PACKAGE.md).

### Source development launcher

Requires an installed BAR/Recoil engine with its `base` directory and LuaSocket support. No Node/npm build is needed for this Lua client.

From this checkout in PowerShell, replace the example engine path with your installation:

```powershell
.\tools\start-dev.ps1 -Engine 'E:\Beyond all reason\Beyond-All-Reason\data\engine\recoil_2026.09.03\spring.exe'
```

The helper creates an isolated runtime at `$HOME\Documents\BAR-lobby-test-runtime`, links the checkout as a development lobby, and starts it in a window. It does not import your normal account settings. Use `-DataDirectory 'D:\BAR-lobby-test-runtime'` to choose another runtime outside the checkout. Run one instance per runtime directory. The helper is for Windows and needs a local filesystem supporting directory junctions.

1. Open **Multiplayer → Browse all servers**.
2. Select a server in the left column and choose **Connect**, then enter the account belonging to that server. To explore the interface without logging in, choose **Preview** instead; sample rooms cannot be joined.
3. Connect another server to combine its rooms in the list.
4. Select a room and choose **Join room** or **Join / spectate**. For another server, confirm the active-server switch.

Registration, email verification, agreement acceptance and Steam authentication are not provided by background connections. Complete any required account setup through that server's regular launcher first. The discovery browser currently uses username/password login.

A clean isolated runtime may need to download games, maps and engine versions before a match can start. The helper is a development launcher, not a complete offline game installation. Some resource downloads require the regular launcher's download service, which this standalone helper does not provide.

## Connection and account behavior

This version uses Chobby's existing **legacy TCP transport, without TLS**. Password hashes used by the legacy protocol are not a substitute for transport encryption. TLS-only servers are unsupported. Redirects from background sessions or a managed active-session handoff are rejected; add the target endpoint explicitly instead.

Only one connection is the active gameplay session. Chat is cleared on a server handoff and stored chat histories are scoped by endpoint and account so same-named accounts and channels are not mixed. Older unscoped chat log files remain on disk but are no longer loaded automatically. A handoff's account, account ID and Steam-link metadata are not written over the original saved account; closing the client returns to the original launcher/account configuration on the next launch. Explicitly enabling account persistence in the original stock login still follows upstream Chobby behavior.

Upstream analytics, lobby-roster reporting and crash-report transmission are disabled in this fork. Existing login metadata and ordinary server/game/download traffic remain. Upstream publishing workflows are guarded so this repository cannot deploy to BAR's release/CDN infrastructure.

## Local telemetry diagnostics

To inspect what happens when you sign in to different servers, open **Browse all servers → Connection info → Local diagnostics → Start local capture**. You can also launch with `tools/start-dev.ps1 -Engine 'C:\path\to\spring.exe' -CaptureTelemetry`. Capture is off by default; enabling it saves a `local-telemetry.enabled` marker in the isolated runtime, so it remains enabled on future launches until you choose **Stop capture** (or remove that marker).

Each capture creates a readable JSON Lines file in the runtime's `diagnostics` directory. The dialog shows the current path, event count and any write error. Each capture stops at 10 MiB; starting again creates a new file. Logs contain identifying data and are excluded from Git when using the checkout as a runtime.

The records distinguish these cases:

- `login_attempt` and `login_status`: actual primary/background login attempts and outcomes, with the selected endpoint, username, client version and hardware-derived identifiers. This does not claim that every attempted write reached the server.
- `suppressed_telemetry`: locally captured analytics that **are not transmitted**. Ordinary upstream events would use the active lobby connection, which can be a community server. The separate community `lobby:info` report would target the official telemetry endpoint and can contain the community username and visible player roster.
- `session_snapshot`: the sessions already present when capture begins, not a new login. Background sessions do not gain additional analytics or roster transmissions.
- `download_requested`: requests passed to the local launcher, including the resource host/path and query-key names. Query values, URL credentials and local destination paths are omitted. The external downloader's HTTP headers and cookies are outside this capture.
- `suppressed_crash_report`: metadata and body size when a crash-report event occurs. Raw/compressed crash logs are omitted, and diagnostic mode does not start the old automatic crash-log scanning/upload prompts.

Login records omit passwords, password hashes and authentication tokens; raw crash-log bodies are excluded. Recognized credential fields and known session secrets are redacted from captured values. This is not a general-purpose scrubber for arbitrary text. Usernames, hardware hashes and roster entries are intentionally retained locally for this inspection. This is application-level diagnostics, not a complete network capture, and it does not determine what a server stores or how it makes moderation decisions. Actual login/game/download traffic still follows the server you select; **no telemetry upload switch is provided**.

## Tests

```sh
lua5.1 tests/multiserver_spec.lua
lua5.1 tests/integration_spec.lua
lua5.1 tests/browser_ui_spec.lua
```

On Windows, the same checks plus syntax validation can run using Python and Lupa:

```powershell
python -m pip install lupa
python tests/run_lua_tests.py
.\tests\launch_validation.ps1
```

GitHub Actions runs the Lua suite on pushes and pull requests. See [testing status and manual checks](docs/TESTING.md) and [implementation notes](docs/ARCHITECTURE.md).

## Upstream and official-server use

Imported from [beyond-all-reason/BYAR-Chobby](https://github.com/beyond-all-reason/BYAR-Chobby) at commit [`227fc8bc6930f7564d6005611c957efc5958e7ef`](https://github.com/beyond-all-reason/BYAR-Chobby/commit/227fc8bc6930f7564d6005611c957efc5958e7ef). This repository starts from a source snapshot rather than preserving upstream Git history. Existing source/asset notices are retained; new multi-server Lua modules use GPL-2.0-or-later. See the [original development README](docs/UPSTREAM_README.md) for upstream-specific instructions. Those release instructions are not a publishing setup for this fork.

The client identifies itself as `BAR-lobby-test/0.2` in its login client identifier. Public documentation reviewed so far does not establish explicit permission for this multi-server design on official servers. This repository does not claim BAR endorsement or approval. Confirm the intended usage with the official operators before a public rollout; this client does not bypass bans, server restrictions or account requirements.

The initial multi-server implementation, tests and documentation were generated and checked with OpenAI Codex. Human review and live account testing remain outstanding. The inherited [AI usage policy](AI_POLICY.md) is retained for contributor reference; disclose AI assistance in pull requests.
