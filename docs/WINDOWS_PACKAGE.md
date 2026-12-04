# Windows package

The C# entry point embeds the Lua lobby SDZ, a manifest, seed engine metadata and a PowerShell bootstrap. It uses Windows PowerShell with a process-scoped execution policy; it does not change the machine's execution policy. The installed BAR launcher remains necessary for its download service and engine startup.

## Runtime and updates

- Bundles extract under `%LOCALAPPDATA%/BAR-lobby-test-bundles/<build-id>`.
- The default runtime is `%LOCALAPPDATA%/BAR-lobby-test-player`. `--runtime` selects another dedicated empty directory. Main BAR data folders and unrelated nonempty directories are rejected.
- `engine`, `maps` and `pool` content folders are shared by NTFS junctions when present. Downloads may add content to the main installation. Package manifests are copied into a private folder; Rapid indexes, caches, lobby archives and account settings are private.
- The selected menu is `BAR-lobby-test <build-id>`, never a moving official Rapid tag. Normal game downloads use `byar:test`. No upstream config can override our menu, account settings, upload destination or arbitrary files.
- Each run verifies the installed launcher EXE/application archive and embedded lobby hashes. A changed launcher blocks startup. These are compatibility/integrity checks, not protection against an administrator or modified executable.
- `--disable-launcher-update` disables the installed helper's self-update flow for this launch. Running the official launcher separately can still update it, causing this custom build to require review and rebuilding.
- Engine metadata is refreshed from the official launcher-config service. Only a dated Recoil engine version and the matching destination with an allowlisted GitHub release URL are used. Missing network falls back to the bundled metadata; unsupported metadata stops startup.
- `--offline` skips that metadata fetch only; it is **not** an offline-network switch. Downloader, game and lobby traffic can still occur.
- `--prepare-only` prepares and validates files without launching a process or fetching metadata. Use `--launcher` to supply the installed EXE when testing noninteractively.
- Only one packaged launcher can run at a time. An already-running official launcher must be closed first because Electron otherwise reuses its existing instance.

## Release workflow

1. Review upstream changes and keep `UPSTREAM_TELEMETRY_ENABLED = false`, crash upload suppression and the local diagnostics behavior covered by tests.
2. Audit the installed helper version before building against its hashes. Hashing an unknown version is not a substitute for review. The initial local build reviewed launcher 1.2988.0.
3. Run `python tests/run_lua_tests.py`, `tests/launch_validation.ps1` and `tests/packaged_launcher_validation.ps1`.
4. Build using `tools/build_windows.py`. Native-test the resulting EXE without login, then verify downloads and a multiplayer match with authorized test accounts before calling a release production-ready.
5. Publish the exact source revision and corresponding unsigned binary together. Do not commit generated binaries to the source repository. A future signed installer/update feed should distribute only reviewed fork releases and verify signatures before replacing the custom package.

No telemetry is enabled by packaging. Startup and successful download requests still reveal normal request metadata to their destinations. The application-level telemetry blocks do not constrain arbitrary game/engine code, plugins, or third-party clients.
