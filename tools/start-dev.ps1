param(
    [Parameter(Mandatory = $true)][string]$Engine,
    [string]$DataDirectory = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'BAR-lobby-test-runtime')
)
$ErrorActionPreference = 'Stop'
$sourceDirectory = Split-Path -Parent $PSScriptRoot
$enginePath = (Resolve-Path -LiteralPath $Engine).Path
$runtimeDirectory = [IO.Path]::GetFullPath($DataDirectory)
if ($runtimeDirectory.StartsWith($sourceDirectory + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a runtime directory outside the source checkout.'
}
New-Item -ItemType Directory -Force -Path (Join-Path $runtimeDirectory 'games'), (Join-Path $runtimeDirectory 'LuaMenu/Config') | Out-Null
$link = Join-Path $runtimeDirectory 'games/BYAR-Chobby.sdd'
if (-not (Test-Path -LiteralPath $link)) {
    New-Item -ItemType Junction -Path $link -Target $sourceDirectory | Out-Null
} elseif ((Get-Item -LiteralPath $link).Target -ne $sourceDirectory) {
    throw "Existing lobby directory at $link does not point to this checkout. Choose another runtime directory."
}
$lobbyConfig = Join-Path $runtimeDirectory 'chobby_config.json'
if (-not (Test-Path -LiteralPath $lobbyConfig)) {
    @{server = @{address = 'server4.beyondallreason.info'; port = 8200; serverName = 'BAR'; protocol = 'spring'}; game = 'byar'} |
        ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $lobbyConfig -Encoding utf8
}
$settingsFile = Join-Path $runtimeDirectory 'LuaMenu/Config/IGL_data.lua'
if (-not (Test-Path -LiteralPath $settingsFile)) {
    'return { ["Chili lobby"] = {autoLogin=false, firstLoginEver=false, rememberPassword=false, wantAuthenticateWithSteam=false} }' |
        Set-Content -LiteralPath $settingsFile -Encoding utf8
}
$engineConfig = Join-Path $runtimeDirectory 'springsettings.cfg'
$baseSource = Join-Path (Split-Path -Parent $enginePath) 'base'
if (-not (Test-Path -LiteralPath (Join-Path $baseSource 'springcontent.sdz'))) {
    throw "Engine base content is missing from $baseSource. Choose an engine from a complete BAR installation."
}
$baseLink = Join-Path $runtimeDirectory 'base'
if (-not (Test-Path -LiteralPath $baseLink)) {
    New-Item -ItemType Junction -Path $baseLink -Target $baseSource | Out-Null
} elseif ((Get-Item -LiteralPath $baseLink).Target -ne $baseSource) {
    throw "Existing base directory at $baseLink does not point to this engine. Choose another runtime directory."
}
$fontsLink = Join-Path $runtimeDirectory 'fonts'
if (-not (Test-Path -LiteralPath $fontsLink)) {
    New-Item -ItemType Junction -Path $fontsLink -Target (Join-Path $sourceDirectory 'fonts') | Out-Null
}
if (-not (Test-Path -LiteralPath $engineConfig)) {
    @('Fullscreen = 0', 'WindowBorderless = 0', 'XResolutionWindowed = 1280', 'YResolutionWindowed = 800',
      'LuaSocketEnabled = 1', 'TCPAllowConnect = *', 'UDPAllowConnect = *',
      'FontFile = fonts/Poppins-Regular.otf', 'SmallFontFile = fonts/Poppins-Regular.otf') |
        Set-Content -LiteralPath $engineConfig -Encoding utf8
}
Write-Output "Starting isolated development lobby from $sourceDirectory"
Write-Output "Runtime data: $runtimeDirectory"
& $enginePath --window --isolation "--isolation-dir=$runtimeDirectory" "--write-dir=$runtimeDirectory" "--config=$engineConfig" '--menu=BYAR Chobby $VERSION'
