# Windows package

The C# entry point embeds the Lua lobby SDZ, a manifest, seed engine metadata and a PowerShell bootstrap. It uses Windows PowerShell with a process-scoped execution policy; it does not change the machine's execution policy. The portable variant uses an existing installed BAR launcher. The installer variant includes a private copy of the reviewed launcher service, so players do not need an existing BAR installation.

## Installer build

The build machine needs Python 3.11+, the Windows .NET Framework compiler, Inno Setup 6, and the reviewed launcher files. Players need only the resulting Setup EXE and Windows 10/11 x64.

```powershell
python tools/build_installer.py --launcher 'C:\path\to\Beyond-All-Reason.exe' --content-config 'C:\path\to\data\config.json' --compiler 'C:\path\to\ISCC.exe'
```

The output is `dist/installer/BAR-Community-Lobby-Setup-0.3.0.exe` plus a SHA-256 checksum file. Staging copies an allowlist of launcher application directories and runtime binaries, excluding account/game data, the official uninstaller, default server files and official self-update configuration. Each release has its own staging directory to avoid leftover files. Do not copy an entire personal BAR install into a release.

The per-user installer creates Start menu shortcuts, an optional desktop shortcut, and an Installed apps entry. A nonempty install folder must already have this application's marker. The app defaults to `%LOCALAPPDATA%/Programs/BAR-lobby-test`; private mutable data defaults to `%LOCALAPPDATA%/BAR-lobby-test-data`. No junctions to an official install are created by this edition. The default official BAR client remains separate.

All bundled helper files have hashes in the embedded manifest. A missing helper never opens a file picker or falls back to another launcher. The service self-update flag is disabled and its update-provider file is omitted. Do not launch the internal `support` executable directly; only the community shortcut invokes the reviewed configuration. A separate official BAR launcher must be closed before starting this one because the underlying helper uses Electron's single-instance lock.

Installing a new community release in the same folder upgrades/repairs the program while preserving private data. Uninstall removes only installed application files/shortcuts; downloads, settings and local captures stay in the data directory. Extracted lobby bundles also remain available under `%LOCALAPPDATA%/BAR-lobby-test-bundles`.

Native installer testing should cover silent install to a temporary directory, the installed EXE's `--prepare-only --runtime <fresh-directory>` flow with no external launcher argument, missing-helper rejection, reinstall/repair, uninstall, and retained runtime data. Separately test the first engine/game download and a complete multiplayer match on a clean Windows PC. No account login is needed for packaging checks.

## Portable EXE runtime and updates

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
