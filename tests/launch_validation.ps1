# Validate rejection paths without starting an engine or touching BAR settings.
$ErrorActionPreference = 'Stop'
$repoDirectory = (Resolve-Path -LiteralPath (Split-Path -Parent $PSScriptRoot)).Path
$launcherScript = Join-Path $repoDirectory 'tools/start-dev.ps1'
$scratchDirectory = Join-Path ([IO.Path]::GetTempPath()) ('bar-lobby-launch-check-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratchDirectory | Out-Null
$sentinel = Join-Path $scratchDirectory 'existing-settings.txt'
'preserve me' | Set-Content -LiteralPath $sentinel
$checks = 0
function Expect-Rejected([string]$Runtime, [string]$Reason) {
    $failure = $null
    try {
        # A harmless existing file stands in for Engine; every test must reject
        # before invoking it or writing runtime files.
        & $launcherScript -Engine $PSCommandPath -DataDirectory $Runtime | Out-Null
    } catch { $failure = $_.Exception.Message }
    if (-not $failure -or -not $failure.Contains($Reason)) {
        throw "Expected rejection containing '$Reason'; got '$failure'"
    }
    $script:checks++
}
try {
    Expect-Rejected $repoDirectory 'outside the source checkout'
    Expect-Rejected (Join-Path $repoDirectory 'runtime') 'outside the source checkout'
    Expect-Rejected ([IO.Path]::GetPathRoot($repoDirectory)) 'not a drive root'
    Expect-Rejected $scratchDirectory 'already contains unrelated files'
    $newRuntime = Join-Path $scratchDirectory 'fresh-runtime'
    Expect-Rejected $newRuntime 'Engine base content is missing'
    if ((Test-Path -LiteralPath (Join-Path $scratchDirectory 'games')) -or (Test-Path -LiteralPath $newRuntime)) {
        throw 'A rejected launch created runtime files'
    }
    if ((Get-Content -LiteralPath $sentinel -Raw).Trim() -ne 'preserve me') { throw 'Existing settings changed' }
    'PASS: {0} launch validation checks; existing files preserved' -f $checks
} finally {
    # Delete only the two exact temporary paths this test created, non-recursively.
    Remove-Item -LiteralPath $sentinel
    Remove-Item -LiteralPath $scratchDirectory
}
