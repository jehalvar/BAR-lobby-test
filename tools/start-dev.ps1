param(
    [Parameter(Mandatory = $true)][string]$Engine,
    [string]$DataDirectory = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'BAR-lobby-test-runtime'),
    [switch]$CaptureTelemetry
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$sourceDirectory = (Resolve-Path -LiteralPath (Split-Path -Parent $PSScriptRoot)).Path
$enginePath = (Resolve-Path -LiteralPath $Engine).Path
$runtimeDirectory = [IO.Path]::GetFullPath($DataDirectory)
if ($runtimeDirectory -eq [IO.Path]::GetPathRoot($runtimeDirectory)) {
    throw 'Choose a dedicated runtime directory, not a drive root.'
}
$runtimeDirectory = $runtimeDirectory.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
if ($runtimeDirectory.Equals($sourceDirectory, [StringComparison]::OrdinalIgnoreCase) -or
    $runtimeDirectory.StartsWith($sourceDirectory + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a runtime directory outside the source checkout.'
}
$link = Join-Path $runtimeDirectory 'games/BYAR-Chobby.sdd'
$marker = Join-Path $runtimeDirectory 'bar-lobby-test-runtime.txt'
if (Test-Path -LiteralPath $runtimeDirectory) {
    $runtimeInfo = Get-Item -LiteralPath $runtimeDirectory
    if (-not $runtimeInfo.PSIsContainer -or ($runtimeInfo.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Choose a dedicated runtime directory, not a file or directory link.'
    }
    # Older versions of this helper did not create a marker. Recognize their
    # exact development junction, but never adopt an unrelated BAR data folder.
    $knownCheckout = (Test-Path -LiteralPath $link) -and ((Get-Item -LiteralPath $link).Target -eq $sourceDirectory)
    if (-not (Test-Path -LiteralPath $marker) -and -not $knownCheckout -and
        (Get-ChildItem -LiteralPath $runtimeDirectory -Force | Select-Object -First 1)) {
        throw 'This directory already contains unrelated files. Choose a new empty runtime directory; do not use your main BAR data directory.'
    }
}
$baseSource = Join-Path (Split-Path -Parent $enginePath) 'base'
if (-not (Test-Path -LiteralPath (Join-Path $baseSource 'springcontent.sdz'))) {
    throw "Engine base content is missing from $baseSource. Choose an engine from a complete BAR installation."
}
New-Item -ItemType Directory -Force -Path (Join-Path $runtimeDirectory 'games'), (Join-Path $runtimeDirectory 'LuaMenu/Config') | Out-Null
if (-not (Test-Path -LiteralPath $link)) {
    New-Item -ItemType Junction -Path $link -Target $sourceDirectory | Out-Null
} elseif ((Get-Item -LiteralPath $link).Target -ne $sourceDirectory) {
    throw "Existing lobby directory at $link does not point to this checkout. Choose another runtime directory."
}
$lobbyConfig = Join-Path $runtimeDirectory 'chobby_config.json'
if (-not (Test-Path -LiteralPath $lobbyConfig)) {
    $initialConfig = @{server = @{address = 'server4.beyondallreason.info'; port = 8200; serverName = 'BAR'; protocol = 'spring'}; game = 'byar'}
    [IO.File]::WriteAllText($lobbyConfig, ($initialConfig | ConvertTo-Json -Depth 3), $utf8)
}
$settingsFile = Join-Path $runtimeDirectory 'LuaMenu/Config/IGL_data.lua'
if (-not (Test-Path -LiteralPath $settingsFile)) {
    [IO.File]::WriteAllText($settingsFile, 'return { ["Chili lobby"] = {autoLogin=false, firstLoginEver=false, rememberPassword=false, wantAuthenticateWithSteam=false} }', $utf8)
}
$engineConfig = Join-Path $runtimeDirectory 'springsettings.cfg'
$baseLink = Join-Path $runtimeDirectory 'base'
if (-not (Test-Path -LiteralPath $baseLink)) {
    New-Item -ItemType Junction -Path $baseLink -Target $baseSource | Out-Null
} elseif ((Get-Item -LiteralPath $baseLink).Target -ne $baseSource) {
    throw "Existing base directory at $baseLink does not point to this engine. Choose another runtime directory."
}
$fontsLink = Join-Path $runtimeDirectory 'fonts'
if (-not (Test-Path -LiteralPath $fontsLink)) {
    New-Item -ItemType Junction -Path $fontsLink -Target (Join-Path $sourceDirectory 'fonts') | Out-Null
} elseif ((Get-Item -LiteralPath $fontsLink).Target -ne (Join-Path $sourceDirectory 'fonts')) {
    throw "Existing fonts directory at $fontsLink does not point to this checkout. Choose another runtime directory."
}
if (-not (Test-Path -LiteralPath $engineConfig)) {
    $initialSettings = @('Fullscreen = 0', 'WindowBorderless = 0', 'XResolutionWindowed = 1280', 'YResolutionWindowed = 800',
      'LuaSocketEnabled = 1', 'TCPAllowConnect = *', 'UDPAllowConnect = *',
      'FontFile = fonts/Poppins-Regular.otf', 'SmallFontFile = fonts/Poppins-Regular.otf')
    [IO.File]::WriteAllLines($engineConfig, $initialSettings, $utf8)
}
'Isolated BAR-lobby-test development runtime.' | Set-Content -LiteralPath $marker -Encoding utf8
if ($CaptureTelemetry) {
    'Local diagnostics only. Telemetry uploads remain disabled.' |
        Set-Content -LiteralPath (Join-Path $runtimeDirectory 'local-telemetry.enabled') -Encoding ascii
}
Write-Output "Starting isolated development lobby from $sourceDirectory"
Write-Output "Runtime data: $runtimeDirectory"
& $enginePath --window --isolation "--isolation-dir=$runtimeDirectory" "--write-dir=$runtimeDirectory" "--config=$engineConfig" '--menu=BYAR Chobby $VERSION'
