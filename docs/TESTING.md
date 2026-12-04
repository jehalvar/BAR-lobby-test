# Validation status

Checked on 4 December 2026.

## Automated

`python tests/run_lua_tests.py` passes Lua 5.1 syntax checks for 18 production files, 68 protocol/session assertions, 40 browser UI assertions, 18 account/chat/cache assertions, 123 diagnostic-recorder assertions and 33 telemetry integration assertions. The UI suite runs the production widget against mock Chili controls and real LCS session objects; it checks behavior and control lifetime, not pixel layout. Sockets are simulated; no real accounts are used. `tests/launch_validation.ps1` adds 5 Windows launcher rejection checks. Total: 287 assertions.

Coverage includes endpoint validation, duplicate room IDs, query/server/waiting filters, account isolation, discovery restrictions, handoff delays, a room ID reused by a different host, old-primary reconnection, rejection/redirect/agreement handling, login queue heartbeats, timeouts, custom-content join restrictions, persisted settings, shutdown cleanup, and a menu Update call without a delta-time argument.

GitHub Actions runs all five Lua suites plus a Windows launcher-validation job. The Python runner additionally compiles modified Lua production files.

The packaged EXE adds 19 Windows preparation checks in `tests/packaged_launcher_validation.ps1`: explicit custom-menu selection, no upstream config/log-upload destination, no stock lobby download, rejection of injected upstream file settings, logged-out SolarGang defaults, private package indexes, preserved settings, changed launcher EXE/application archive rejection, protected runtime paths, invalid engine metadata rejection, changed payload rejection, and intact/changed/missing/escaping bundled-service files. These use synthetic files without network or account access. Together with the existing Lua and launcher suites, 306 assertions pass locally. `python tests/test_installer_build.py` additionally checks the staged application inventory and hashes, including exclusion of account data, captures, maps, the official uninstaller and self-update configuration.

## Native installer checks

The Inno Setup package installed successfully into a separate test folder and created its Start menu shortcuts. Its installed EXE prepared a fresh runtime with no external launcher argument and selected the custom archive, SolarGang and disabled automatic login. No engine/content junction to the existing BAR install was created. Removing the bundled service and changing a bundled dependency each produced exit code 1, with no external-launcher fallback. Reinstall restored the altered dependency. Uninstall succeeded, removed the installed EXE/shortcuts and retained a sentinel file in the separate player-data directory. These tests did not launch a game or log into an account.

The installer still needs first-download and full-match testing on a separate clean Windows PC. The earlier portable EXE's native rendering test below is separate evidence; it does not constitute a clean-machine test of the installer.

Telemetry tests run the production analytics widget, recorder and LOGIN implementation with simulated files/sockets. They cover destination attribution for active and background sessions, suppressed official roster reports, secret omission, crash metadata without bodies, persisted opt-in, Stop, write failures, safe denial context after session cleanup, and continued normal login when diagnostics fails. No telemetry socket or command is permitted in those tests.

## Native Windows smoke test

The packaged EXE also passed its real `--prepare-only` run, then launched through installed BAR launcher 1.2988.0 with the local download bridge available. The engine log selected the explicit `BAR-lobby-test` archive and the launcher logged that application updates were disabled. The lobby rendered at 3440 × 1440 in borderless fullscreen and showed **Offline**. No account login or multiplayer match was performed. Normal downloader HTTP activity occurred as expected. This verifies startup and configuration boundaries, not complete network isolation or full match compatibility.

Launched the source checkout using Recoil 2026.09.03 and an isolated runtime. Observed the Multiplayer entry button, combined browser empty state, server presets, scrollable server list and Add server form at 1280 × 800. No live server login or match was attempted. The initial native launch exposed a missing Update delta-time argument; that defect is fixed and covered by the suite.

The 0.2 audit fixes the Rapid Pool Cache divide-by-zero warning and covers empty-cache shutdown with regression checks.

A subsequent logged-in browser crash was reproduced from the native log: stringifying an LCS session after garbage collection caused a C stack overflow and widget removal. The browser now compares session references directly. Regression tests force garbage collection, select the connected server, then close/reopen the browser. The new test failed on the previous code and passes with the fix; no live account login was used.

For the revised 0.2 interface, the widget loaded in the isolated native runtime without its own startup error, but desktop testing was interrupted with Escape before a completed visual verification. The new room cards, forms and sample-preview layout still require a human visual check. No live server login was performed.

Local diagnostics was then enabled in the isolated runtime and tested through a native fullscreen startup with automatic login disabled. The engine created a JSONL capture containing startup analytics and an offline session snapshot; no login-attempt record or matching analytics/diagnostics startup error was found. This verifies native local file creation, not live server outcomes or all HTTP traffic. The new diagnostics dialog is covered with mock Chili controls; its visual layout still needs a human check.

## Manual checks still required

Use accounts you own and servers whose rules permit the test. Do not run another client with the same account on the same endpoint during the test.

1. Sign in to two permitted servers with different accounts. Check room titles, maps, counts and running state against each server's regular lobby.
2. Confirm search, waiting-only and server filters; observe room creation, closure and player-count updates.
3. Join a room on the current active server. Leave it, then join a room on the other server. Confirm the intended account/endpoint, room password flow and download behavior.
4. Start and finish a real match. Confirm that background rooms remain browsable and that a switch is blocked while in a game or room.
5. Test a refused password, missing account, required agreement/email verification, login queue and network interruption. Confirm recovery through the intended server's login window.
6. Close or replace the selected room during a handoff. Confirm that the client does not join a replacement room.
7. Check that old private/channel conversations disappear after switching and that friends/parties/moderation UI shows only the active server's state.
8. Exit/restart. Confirm that the original account settings are preserved, extra accounts are disconnected and no background credentials appear in saved widget settings.
9. Check additional screen sizes and long server/room names. Test custom endpoint addition and persisted profiles.
10. Obtain human code review and a decision from official operators about official-server access before public distribution.

Automated parser tests and native rendering checks do not establish end-to-end multiplayer compatibility or official-server permission.
