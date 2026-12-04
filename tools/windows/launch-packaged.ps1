param(
    [Parameter(Mandatory=$true)][string]$Launcher,
    [Parameter(Mandatory=$true)][string]$Bundle,
    [string]$Runtime = (Join-Path $env:LOCALAPPDATA 'BAR-lobby-test-player'),
    [switch]$PrepareOnly,
    [switch]$Offline
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Write-Json($Path, $Value) { [IO.File]::WriteAllText($Path, ($Value | ConvertTo-Json -Depth 20), $utf8) }
function Assert-PlainPath([string]$Path) {
    $current = [IO.Path]::GetFullPath($Path)
    while ($current) {
        if ((Test-Path -LiteralPath $current) -and ((Get-Item -LiteralPath $current -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Refusing linked runtime path: $current"
        }
        $parent = Split-Path -Parent $current
        if ($parent -eq $current) { break }
        $current = $parent
    }
}
function Link-Content([string]$Name, [string]$Source) {
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { return }
    $target = Join-Path $Runtime $Name
    if (Test-Path -LiteralPath $target) {
        $item = Get-Item -LiteralPath $target -Force
        if (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            -not ([string]$item.Target).Equals($Source, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Existing content path has an unexpected target: $target"
        }
    } else { New-Item -ItemType Junction -Path $target -Target $Source | Out-Null }
}
$Launcher = (Resolve-Path -LiteralPath $Launcher).Path
$Bundle = (Resolve-Path -LiteralPath $Bundle).Path
$Runtime = [IO.Path]::GetFullPath($Runtime).TrimEnd('\','/')
if ($Runtime -eq [IO.Path]::GetPathRoot($Runtime).TrimEnd('\','/')) { throw 'Choose a dedicated runtime directory.' }
$install = Split-Path -Parent $Launcher
$gameData = Join-Path $install 'data'
if ($Runtime.Equals($gameData,[StringComparison]::OrdinalIgnoreCase) -or $Runtime.StartsWith($gameData + '\',[StringComparison]::OrdinalIgnoreCase)) {
    throw 'The packaged lobby must use its own runtime, outside the main BAR data folder.'
}
Assert-PlainPath $Runtime
$marker = Join-Path $Runtime 'bar-lobby-test-player.txt'
Assert-PlainPath $marker
if (Test-Path -LiteralPath $Runtime) {
    if (-not (Test-Path -LiteralPath $marker) -and (Get-ChildItem -LiteralPath $Runtime -Force | Select-Object -First 1)) {
        throw 'This runtime already contains unrelated files. Choose a new empty directory.'
    }
    if ((Test-Path -LiteralPath $marker) -and ([IO.File]::ReadAllText($marker).Trim() -ne 'BAR-lobby-test packaged runtime v1')) {
        throw 'Unexpected runtime marker.'
    }
}
$manifest = Get-Content -LiteralPath (Join-Path $Bundle 'manifest.json') -Raw | ConvertFrom-Json
$asar = Join-Path $install 'resources/app.asar'
if (-not (Test-Path -LiteralPath $asar) -or (Get-FileHash -LiteralPath $asar -Algorithm SHA256).Hash -ne $manifest.launcherSha256) {
    throw 'The installed BAR launcher differs from the version reviewed for this release. Update/rebuild the custom executable before using it. Stock Chobby will not be launched.'
}
if ((Get-FileHash -LiteralPath $Launcher -Algorithm SHA256).Hash -ne $manifest.launcherExeSha256) {
    throw 'The installed launcher executable changed. Rebuild the custom executable after reviewing the update.'
}
if ($manifest.PSObject.Properties.Name -contains 'helperFiles') {
    foreach ($file in $manifest.helperFiles) {
        $relative = [string]$file.path
        if ([IO.Path]::IsPathRooted($relative) -or $relative -match '(^|[/\\])\.\.([/\\]|$)') { throw 'Invalid bundled service manifest path.' }
        $path = Join-Path $install $relative
        Assert-PlainPath $path
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $file.sha256) {
            throw "Bundled launcher service is missing or changed: $relative. Run the community lobby installer again to repair it."
        }
    }
}
$payload = Join-Path $Bundle 'lobby.sdz'
if ((Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash -ne $manifest.lobbySha256) { throw 'Bundled lobby failed its integrity check.' }
if (@(Get-CimInstance Win32_Process -Filter "Name='spring.exe'" | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($Runtime) }).Count) {
    throw 'Close this packaged lobby before launching it again.'
}
New-Item -ItemType Directory -Force -Path $Runtime | Out-Null
[IO.File]::WriteAllText($marker, 'BAR-lobby-test packaged runtime v1', $utf8)
# Shared content receives normal BAR updates. Lobby code and settings are separate.
foreach ($name in @('engine','maps','pool')) { Link-Content $name (Join-Path $gameData $name) }
foreach ($name in @('games','fonts','packages','rapid','LuaMenu','LuaMenu/Config')) {
    $target = Join-Path $Runtime $name
    Assert-PlainPath $target
    New-Item -ItemType Directory -Force -Path $target | Out-Null
}
# Keep manifests/indexes private: Chobby's package cleanup must not prune the main install.
$sourcePackages = Join-Path $gameData 'packages'
if (Test-Path -LiteralPath $sourcePackages) {
    foreach ($package in Get-ChildItem -LiteralPath $sourcePackages -Filter '*.sdp' -File) {
        $destination = Join-Path $Runtime ('packages/' + $package.Name)
        Assert-PlainPath $destination
        if (-not (Test-Path -LiteralPath $destination)) { Copy-Item -LiteralPath $package.FullName -Destination $destination }
    }
}
$archive = Join-Path $Runtime ('games/' + $manifest.archiveName)
Assert-PlainPath $archive
if (-not (Test-Path -LiteralPath $archive) -or (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $manifest.lobbySha256) {
    Copy-Item -LiteralPath $payload -Destination $archive -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($payload)
try {
    foreach ($entry in $zip.Entries) {
        if ($entry.FullName -match '^fonts/[^/\\]+\.(otf|ttf)$') {
            $font = Join-Path $Runtime $entry.FullName
            Assert-PlainPath $font
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$font,$true)
        }
    }
} finally { $zip.Dispose() }
$seed = Get-Content -LiteralPath (Join-Path $Bundle 'content-seed.json') -Raw | ConvertFrom-Json
$content = $seed
if (-not $Offline -and -not $PrepareOnly) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $remote = Invoke-RestMethod -Uri 'https://launcher-config.beyondallreason.dev/config.json' -TimeoutSec 15
        $candidate = @($remote.setups | Where-Object { $_.package.id -eq 'manual-win' })
        if ($candidate.Count -ne 1) { throw 'No unique stable Windows setup' }
        $content = $candidate[0]
    } catch { Write-Output 'Content update check unavailable; using bundled engine metadata.' }
}
# Only accept the engine version and its validated archive URL from upstream.
# Never inherit upstream start_args, json_files, scripts or config_url.
$engine = [string]$content.launch.engine
if ($engine -notmatch '^recoil_[0-9]{4}\.[0-9]{2}\.[0-9]{2}$') { throw 'Unsupported engine metadata. No lobby was launched.' }
$engineResource = @($content.downloads.resources | Where-Object { $_.destination -eq "engine/$engine" })
if ($engineResource.Count -ne 1 -or $engineResource[0].url -notmatch '^https://github\.com/beyond-all-reason/RecoilEngine/releases/download/[0-9.]+/recoil_[0-9.]+_amd64-windows\.7z$') {
    throw 'Unsupported engine download metadata. No lobby was launched.'
}
$settingsPath = Join-Path $Runtime 'LuaMenu/Config/IGL_data.lua'
Assert-PlainPath $settingsPath
if (-not (Test-Path -LiteralPath $settingsPath)) {
    [IO.File]::WriteAllText($settingsPath, 'return { ["Chili lobby"] = {autoLogin=false, firstLoginEver=false, rememberPassword=false, wantAuthenticateWithSteam=false} }', $utf8)
}
$serverConfig = @{server=@{address='server.solargang.bar';port=8200;serverName='SolarGang';protocol='spring'};game='byar'}
$setup = @{
    package=@{id='bar-lobby-test';display='Community lobby';platform='win32'}
    config_url=$null; auto_download=$true; auto_start=$true; no_start_script=$true; isolation=$true
    log_upload_url=$null; disable_engine_folder_deletion=$true; load_dev_exts=$false
    env_variables=@{PRD_HTTP_SEARCH_URL='https://files-cdn.beyondallreason.dev/find';PRD_RAPID_USE_STREAMER='false';PRD_RAPID_REPO_MASTER='https://repos-cdn.beyondallreason.dev/repos.gz'}
    json_files=@{'chobby_config.json'=$serverConfig}
    downloads=@{games=@('byar:test');resources=@(@{url=$engineResource[0].url;destination="engine/$engine";extract=$true})}
    default_springsettings=@{LuaSocketEnabled=1;TCPAllowConnect='*';UDPAllowConnect='*';FontFile='fonts/Poppins-Regular.otf';SmallFontFile='fonts/Poppins-Regular.otf'}
    launch=@{engine=$engine;start_args=@('--menu',$manifest.menuName,'--fullscreen');springsettings=@{RapidTagResolutionOrder='repos-cdn.beyondallreason.dev;repos.beyondallreason.dev'}}
}
$configPath = Join-Path $Runtime 'custom-launcher.json'
Assert-PlainPath $configPath
Write-Json $configPath @{title='BAR-lobby-test';setups=@($setup)}
$serverPath = Join-Path $Runtime 'chobby_config.json'
Assert-PlainPath $serverPath
Write-Json $serverPath $serverConfig
Write-Output "Prepared $($manifest.menuName) in $Runtime"
if (-not $PrepareOnly) {
    # Electron's single-instance lock can otherwise silently activate a stock launcher.
    if (@(Get-CimInstance Win32_Process -Filter "Name='Beyond-All-Reason.exe'").Count) {
        throw 'Close the existing BAR launcher before starting the packaged lobby.'
    }
    $arguments = '--disable-launcher-update --config "' + $configPath + '" --write-path "' + $Runtime + '"'
    $process = Start-Process -FilePath $Launcher -ArgumentList $arguments -WorkingDirectory $Runtime -WindowStyle Normal -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "BAR launcher exited with code $($process.ExitCode)." }
}
