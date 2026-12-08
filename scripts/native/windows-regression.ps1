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

# A junction at the data root must be refused before creating a lock.
$outside = "$DataDirectory-outside"
$link = "$DataDirectory-junction"
New-Item -ItemType Directory -Path $outside | Out-Null
Set-Content -LiteralPath (Join-Path $outside 'sentinel.txt') -Value 'preserve'
New-Item -ItemType Junction -Path $link -Target $outside | Out-Null
$failed = $false
try { & $launcher -DataDirectory $link -AppPort 33311 -DbPort 55441 -AcknowledgeUnsigned -SmokeTest }
catch { $failed = $_.Exception.Message -match 'reparse point refused' }
if (!$failed -or (Test-Path -LiteralPath (Join-Path $outside 'run.lock')) -or (Get-Content -LiteralPath (Join-Path $outside 'sentinel.txt') -Raw).Trim() -ne 'preserve') { throw 'Junction guard failed or modified target' }
Write-Host 'PASS: data junction refused before lock or target modification'
# Existing synthetic incomplete cluster with malformed config must not start or overwrite.
$bad = "$DataDirectory-invalid-config"
New-Item -ItemType Directory -Path $bad | Out-Null
New-Item -ItemType Directory -Path (Join-Path $bad 'database'),(Join-Path $bad 'uploads') | Out-Null
Set-Content -LiteralPath (Join-Path $bad 'database/PG_VERSION') -Value '16'
$config = Join-Path $bad 'poc-config.json'
Set-Content -LiteralPath $config -Value '{"dbPort":55441,"password":"invalid","jwt":"invalid","unexpected":true}'
$hash = (Get-FileHash -LiteralPath $config).Hash
$failed = $false
try { & $launcher -DataDirectory $bad -AppPort 33311 -DbPort 55441 -AcknowledgeUnsigned -SmokeTest }
catch { $failed = $_.Exception.Message -match 'Unexpected configuration fields' }
if (!$failed -or (Get-FileHash -LiteralPath $config).Hash -ne $hash) { throw 'Configuration tamper guard failed' }
Write-Host 'PASS: unexpected configuration fields refused without overwrite'
