# Validation status

Checked on 4 December 2026.

## Automated

`python tests/run_lua_tests.py` passes Lua 5.1 syntax checks for 14 production files and 47 assertions using Chobby's actual protocol parser, configuration methods and menu widget initialization. Sockets are simulated; no real accounts are used.

Coverage includes endpoint validation, duplicate room IDs, query/server/waiting filters, account isolation, discovery restrictions, handoff delays, a room ID reused by a different host, old-primary reconnection, rejection/redirect/agreement handling, login queue heartbeats, timeouts, custom-content join restrictions, persisted settings, shutdown cleanup, and a menu Update call without a delta-time argument.

GitHub Actions runs the same Lua assertion suite. The Python runner additionally compiles modified Lua production files.

## Native Windows smoke test

Launched the source checkout using Recoil 2026.09.03 and an isolated runtime. Observed the Multiplayer entry button, combined browser empty state, server presets, scrollable server list and Add server form at 1280 × 800. No live server login or match was attempted. The initial native launch exposed a missing Update delta-time argument; that defect is fixed and covered by the suite.

The upstream Rapid Pool Cache widget logs a divide-by-zero warning on an empty rapid cache. This is outside the multi-server code and remains unresolved in this initial fork.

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
