# No accounts, network requests or game processes. Uses tiny synthetic bundle files.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('bar-packaging-test-' + [Guid]::NewGuid().ToString('N'))
$script = Join-Path $PSScriptRoot '../tools/windows/launch-packaged.ps1'
$install = Join-Path $root 'install with spaces'
$bundle = Join-Path $root 'bundle'
$runtime = Join-Path $root 'player'
$utf8 = New-Object Text.UTF8Encoding($false)
function Json($Path,$Value) { [IO.File]::WriteAllText($Path,($Value | ConvertTo-Json -Depth 20),$utf8) }
function Check($Condition,$Message) { if (-not $Condition) { throw $Message }; $script:checks++ }
function Rejected($Action,$Message) {
    $failed = $false
    try { & $Action | Out-Null } catch { $failed = $true }
    Check $failed $Message
}
$checks = 0
New-Item -ItemType Directory -Force -Path $bundle,(Join-Path $install 'resources'),(Join-Path $install 'data/engine'),(Join-Path $install 'data/packages') | Out-Null
$launcher = Join-Path $install 'Beyond-All-Reason.exe'
[IO.File]::WriteAllText($launcher,'test fixture, never executed',$utf8)
$asar = Join-Path $install 'resources/app.asar'
[IO.File]::WriteAllText($asar,'reviewed launcher fixture',$utf8)
[IO.File]::WriteAllText((Join-Path $install 'data/packages/example.sdp'),'package fixture',$utf8)
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.IO.Compression
$archive = [IO.Compression.ZipFile]::Open((Join-Path $bundle 'lobby.sdz'),[IO.Compression.ZipArchiveMode]::Create)
$archive.Dispose()
$manifest = @{menuName='BAR-lobby-test fixture';archiveName='fixture.sdz';lobbySha256=(Get-FileHash (Join-Path $bundle 'lobby.sdz')).Hash;launcherSha256=(Get-FileHash $asar).Hash;launcherExeSha256=(Get-FileHash $launcher).Hash}
Json (Join-Path $bundle 'manifest.json') $manifest
$seed = @{launch=@{engine='recoil_2026.09.03';start_args=@('--menu','rapid://byar-chobby:test')};config_url='https://example.invalid/config';json_files=@{'injected.lua'='unsafe'};downloads=@{games=@('byar-chobby:test');resources=@(@{destination='engine/recoil_2026.09.03';url='https://github.com/beyond-all-reason/RecoilEngine/releases/download/2026.09.03/recoil_2026.09.03_amd64-windows.7z'})}}
Json (Join-Path $bundle 'content-seed.json') $seed
& $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly -Offline | Out-Null
$config = Get-Content (Join-Path $runtime 'custom-launcher.json') -Raw | ConvertFrom-Json
$setup = $config.setups[0]
Check ($setup.launch.start_args[1] -eq 'BAR-lobby-test fixture') 'Custom menu not selected'
Check ($null -eq $setup.config_url -and $null -eq $setup.log_upload_url) 'Remote replacement or log upload enabled'
Check ($setup.downloads.games.Count -eq 1 -and $setup.downloads.games[0] -eq 'byar:test') 'Stock lobby download inherited'
Check ($null -eq $setup.json_files.'injected.lua') 'Upstream file injection inherited'
Check ((Get-Content (Join-Path $runtime 'LuaMenu/Config/IGL_data.lua') -Raw) -match 'autoLogin=false') 'Automatic login enabled'
Check ($setup.json_files.'chobby_config.json'.server.address -eq 'server.solargang.bar') 'Wrong initial server'
Check (-not ((Get-Item (Join-Path $runtime 'packages')).Attributes -band [IO.FileAttributes]::ReparsePoint)) 'Package indexes shared'
Check ((Get-Content (Join-Path $runtime 'packages/example.sdp')) -eq 'package fixture') 'Package manifest not copied'
$settings = Join-Path $runtime 'LuaMenu/Config/IGL_data.lua'
[IO.File]::WriteAllText($settings,'existing user settings',$utf8)
& $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly -Offline | Out-Null
Check ((Get-Content $settings -Raw) -eq 'existing user settings') 'Existing settings overwritten'
[IO.File]::AppendAllText($asar,'updated')
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Changed launcher accepted'
[IO.File]::WriteAllText($asar,'reviewed launcher fixture',$utf8)
[IO.File]::AppendAllText($launcher,'updated')
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Changed launcher EXE accepted'
[IO.File]::WriteAllText($launcher,'test fixture, never executed',$utf8)
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime (Join-Path $install 'data') -PrepareOnly } 'Main install accepted as runtime'
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $bundle -PrepareOnly } 'Unrelated nonempty runtime accepted'
$serviceFile = Join-Path $install 'resources/dependency.dll'
[IO.File]::WriteAllText($serviceFile,'service fixture',$utf8)
$manifest.helperFiles = @(@{path='resources/dependency.dll';sha256=(Get-FileHash $serviceFile).Hash})
Json (Join-Path $bundle 'manifest.json') $manifest
& $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly | Out-Null
Check ($true) 'Intact bundled service rejected'
[IO.File]::AppendAllText($serviceFile,'changed')
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Changed bundled dependency accepted'
$manifest.helperFiles[0].path = 'resources/missing.dll'
Json (Join-Path $bundle 'manifest.json') $manifest
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Missing bundled dependency accepted'
$manifest.helperFiles[0].path = '../outside.dll'
Json (Join-Path $bundle 'manifest.json') $manifest
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Escaping service manifest path accepted'
$manifest.Remove('helperFiles')
Json (Join-Path $bundle 'manifest.json') $manifest
$seed.launch.engine = '../unexpected'
Json (Join-Path $bundle 'content-seed.json') $seed
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Unrecognized engine metadata accepted'
[IO.File]::AppendAllText((Join-Path $bundle 'lobby.sdz'),'tampered')
Rejected { & $script -Launcher $launcher -Bundle $bundle -Runtime $runtime -PrepareOnly } 'Changed payload accepted'
Write-Output "$checks packaged launcher assertions passed. Fixtures: $root"
