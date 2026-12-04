# Development audit: 0.2

Scope: multi-server discovery, handoff lifecycle, native browser usability, account/chat persistence, and isolated Windows startup. This is not a full security audit of the engine, launcher, game, or upstream Chobby codebase.

## Findings addressed

| Finding | Change |
| --- | --- |
| A background login could duplicate a primary connection still authenticating or reconnecting | Detect busy primary endpoints before connecting, editing or removing them |
| A manual endpoint change left an old record pointing to the same primary session | Detach old records when the new primary login is accepted |
| A suspended app could run delayed handoff actions after the deadline | Expire pending handoffs before executing queued actions; cancel obsolete callbacks |
| An old Join button or open confirmation could refer to a closed/reused room ID | Compare the displayed room identity against the current room before requesting a join |
| Engine rejection could be overwritten by a misleading success message | Propagate the join hook's failure to the browser |
| Original account ID and Steam-link metadata could be overwritten by another server | Preserve the complete original account metadata during transient handoffs |
| Recreated same-named channels could reload another server/account's history | Scope chat log filenames by endpoint, account and conversation; retain old files without loading them |
| Detached chat frames, unsent drafts and channel dialogs survived switches | Dispose the old controls and clear pending focus/input state |
| Rebuilding every room/server control every second disturbed interaction | Rebuild only changed views and preserve scroll positions |
| Connected-server views could crash and remove the browser widget after garbage collection | Compare LCS session references directly instead of stringifying them; reproduce with real LCS objects in the UI tests |
| Users could add addresses but could not edit/remove them persistently | Add disconnected-server management and a complete saved profile snapshot |
| Empty rapid caches raised an invalid numeric-format warning during shutdown | Guard zero elapsed time and test the actual cache lifecycle |
| Development data directory could overlap the source or an unrelated installation | Reject unsafe locations before creating runtime files |

## Interface changes

The browser now has compact server cards, a selected-server connection area, room cards with separate player counts and status, a room-detail panel, and fixed search/clear controls. Locked and browse-only rooms explain why joining is unavailable. Disconnected servers offer Edit and Remove. Forms support Tab/Shift+Tab and cancellation through Chobby's popup handling.

Preview uses local sample rooms with an explicit banner, disabled join controls, and no new server connection. Existing live sessions, if present, remain unchanged. Connection info explains the login metadata and legacy TCP transport; it does not promise network isolation or official approval.

## Evidence and limits

121 offline assertions pass: 68 protocol/session, 30 browser controls, 18 account/chat/cache and 5 launcher checks. Syntax validation covers 16 Lua production files. See TESTING.md for commands and the remaining manual matrix.

The revised interface has not completed native visual verification: desktop interaction was stopped with Escape. Real accounts, live handoffs and completed matches were not tested. Official-server acceptance remains unconfirmed. Modded BAR remains browse-only, TLS is not implemented, and standalone development startup does not provide the normal launcher's resource-download service.

This update was generated, audited and tested with OpenAI Codex. Human review and live multiplayer validation remain outstanding.
