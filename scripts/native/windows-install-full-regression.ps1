param([Parameter(Mandatory=$true)][string]$Bundle)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$name = "LhvNativeCI$($env:GITHUB_RUN_ID)7"
$target = Join-Path $env:ProgramFiles $name
$data = Join-Path $env:ProgramData $name
$out = Join-Path $env:RUNNER_TEMP "candidate-$name"
if ((Test-Path $target) -or (Test-Path $data) -or (Get-Service $name -ErrorAction SilentlyContinue)) { throw 'Fixture exists' }
try {
    & (Join-Path $PSScriptRoot 'windows-install-build.ps1') -Bundle $Bundle -Output $out -CiFixture
    & (Join-Path $out 'LhvInstall.exe') --integration-test
    if ($LASTEXITCODE -ne 0) { throw 'Integrated wizard regression failed' }
    Write-Host 'PASS: integrated wizard consent, duplicate UI guard, cancellation result and fixed same-executable UAC launch contract'
    $lock = [IO.File]::Open((Join-Path $env:ProgramFiles "$name.install.lock"),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        & (Join-Path $out 'LhvInstall.exe') --install-unsigned
        if ($LASTEXITCODE -ne 1) { throw 'Concurrent installer not refused' }
        if ((Test-Path $target) -or (Test-Path $data) -or (Get-Service $name -ErrorAction SilentlyContinue)) { throw 'Concurrent installer created state' }
    } finally { $lock.Dispose() }
    Write-Host 'PASS: concurrent elevated installation refused without creating installation state'
    & (Join-Path $out 'LhvInstall.exe') --install-unsigned
    if ($LASTEXITCODE -ne 0) { throw 'Full payload installation failed' }
    $svc = Get-CimInstance Win32_Service -Filter "Name='$name'"
    if ($svc.StartName -ne "NT SERVICE\$name" -or $svc.State -ne 'Running' -or $svc.StartMode -ne 'Auto') { throw 'Installed service state differs' }
    if ((Invoke-WebRequest 'http://127.0.0.1:33317/api/health' -TimeoutSec 5).StatusCode -ne 200) { throw 'Installed health failed' }
    if (!(Get-NetTCPConnection -LocalPort 55447 -State Listen -ErrorAction SilentlyContinue)) { throw 'Installed database listener missing' }
    Stop-Service -Name $name
    Start-Service -Name $name
    $deadline = [DateTime]::UtcNow.AddMinutes(4)
    $ready = $false
    do {
        try { $ready = (Invoke-WebRequest 'http://127.0.0.1:33317/api/health' -TimeoutSec 2).StatusCode -eq 200 } catch {}
        if (!$ready) { Start-Sleep -Seconds 1 }
    } while (!$ready -and [DateTime]::UtcNow -lt $deadline)
    if (!$ready) { throw 'Installed restart health failed' }
    Write-Host 'PASS: actual native bundle compiled, hash-bound, installed, healthy and restarted'
} finally {
    if (Get-Service $name -ErrorAction SilentlyContinue) {
        Stop-Service -Name $name
        & sc.exe delete $name
        if ($LASTEXITCODE -ne 0) { throw 'Fixture deletion failed' }
    }
    # Keep disposable data and installation for diagnosis; hosted runner expires.
}
