# Windows-only R9.3.1 negative tests. Never use a developer installation.
param([Parameter(Mandatory=$true)][string]$Bundle,
      [Parameter(Mandatory=$true)][string]$DataDirectory)
$ErrorActionPreference = 'Stop'
$launcher = Join-Path $Bundle 'run.ps1'
if (!(Test-Path -LiteralPath $launcher)) { throw 'Missing native launcher' }
if (Test-Path -LiteralPath $DataDirectory) { throw 'Test data directory already exists' }
[void](New-Item -ItemType Directory -Path $DataDirectory)
$exclusive = [IO.File]::Open((Join-Path $DataDirectory 'run.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    $failed = $false
    try {
        & $launcher -DataDirectory $DataDirectory -AppPort 33311 -DbPort 55441 -AcknowledgeUnsigned -SmokeTest
    } catch {
        $failed = $_.Exception.Message -match 'Another launcher already owns'
    }
    if (!$failed) { throw 'Concurrent launch was not refused' }
    if (Test-Path (Join-Path $DataDirectory 'poc-config.json')) { throw 'Lock rejection modified installation data' }
} finally { $exclusive.Dispose() }
# An interrupted initialization is not silently reset or overwritten.
$failed = $false
try {
    & $launcher -DataDirectory $DataDirectory -AppPort 33311 -DbPort 55441 -AcknowledgeUnsigned -SmokeTest
} catch {
    $failed = $_.Exception.Message -match 'Unknown or incomplete data directory'
}
if (!$failed) { throw 'Incomplete data directory was not refused' }
if (Test-Path (Join-Path $DataDirectory 'poc-config.json')) { throw 'Incomplete state was overwritten' }
Write-Host 'PASS: exclusive lock and interrupted-initialization guards'
