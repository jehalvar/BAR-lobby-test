# Multi-server implementation

Chobby's widgets hold references to the singleton `WG.LibLobby.lobby`. Swapping that object would leave chat, battle controls and downloads attached to stale sessions. This implementation keeps the object and changes its endpoint during a deliberate handoff.

`model.lua` validates public endpoint profiles, namespaces room IDs by `host:port`, combines room listings and checks a room's identity after reconnecting. Display names do not determine credential routing.

`session_manager.lua` owns a record and in-memory credentials for each endpoint. The active singleton supplies one server's listing. Other records use independent `Interface` instances, with command filtering in `browser_session.lua`. These auxiliary instances handle login, queue heartbeats and room/user discovery, but cannot process game launch, forced join or private-chat commands. They do not inherit global Chobby event listeners.

The native Chili widget checks the combined records once per second unless a local selection or connection state changes. View signatures prevent rebuilding unchanged panels, and rebuilt lists retain their scroll position. It adds a button to the existing Multiplayer screen. Profiles are persisted as a versioned snapshot so edited or removed presets do not return on restart; background usernames and passwords are not. Preview constructs local sample records and disables account mutation and joining without opening sockets.

## Handoff sequence

1. Revalidate the selected room; reject unavailable, locked or custom-content rooms. Reject cross-server switching while in a game or room.
2. Save the selected room identity and close its auxiliary session.
3. Disconnect the active singleton and clear its old reconnect data, preventing a slow target connection from restoring the previous endpoint.
4. After three seconds, reset server-specific chat, apply transient account/endpoint settings and open Chobby's existing login flow.
5. After four seconds, reconnect the previous endpoint for browsing using that endpoint's session credentials. A failure is displayed and requires an explicit retry.
6. On the target's `LOGININFOEND`, compare room founder, endpoint, game and engine against the selection. Only then call the existing `TryToJoinBattle` path, including its password/content handling.

Credentials are keyed by endpoint, never server display name. Managed redirects are rejected. Configuration persistence retains the original account settings, and does not persist a foreign server's rejoin room ID. Channel/private-message tabs are cleared when switching; identities and messages are not federated.

## Boundaries

- This is a combined browser, not a federation or matchmaking service. Servers remain independent.
- Authentication is required to obtain lobby snapshots. There is no anonymous public game-list API assumed here.
- There is no automatic enumeration of every server, automatic credential reuse, TLS support, background registration or Steam login.
- Game/engine/map downloads still use upstream Chobby configuration. The known Modded BAR preset is browse-only until per-server content sources are implemented. Custom endpoints must be checked for compatible content.
- New connection state is independent, but existing primary UI behavior needs live verification across real servers. Friends, parties, matchmaking and moderation are not merged.
- The three-second reconnect gap follows Chobby's existing account-switch flow. A server may require a longer gap or reject background browsing; such behavior needs operator-specific testing.

## Follow-up work

Complete the manual matrix in TESTING.md, confirm official-server policy, add a reviewed per-server content/download configuration, and package a distinctly branded launcher with its own update channel. Profile edit/remove controls are available for disconnected servers. No production installer or upstream deployment is configured by this change.
