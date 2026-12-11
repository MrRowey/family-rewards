# Internal CI fixture: compile the backend against an exact, synthetic payload.
param([Parameter(Mandatory=$true)][string]$HostExecutable)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$name = "LhvNativeCI$($env:GITHUB_RUN_ID)8"
$target = Join-Path $env:ProgramFiles $name
$data = Join-Path $env:ProgramData $name
$work = Join-Path $env:RUNNER_TEMP "lhv-setup-$name"
New-Item -ItemType Directory -Path $work | Out-Null
$payload = New-Item -ItemType Directory -Path (Join-Path $work 'payload')
Copy-Item -LiteralPath $HostExecutable -Destination (Join-Path $payload.FullName 'LhvService.exe')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'windows-service-install.ps1') -Destination (Join-Path $payload.FullName 'install-service.ps1')
@'

# Exercise the inbox modules through the installer child process before provisioning.
$null = Get-Acl -LiteralPath $PSScriptRoot
$null = Get-NetFirewallProfile -PolicyStore ActiveStore -Name Private
Write-Host 'PASS: trusted elevated Windows PowerShell child resolves inbox security and firewall modules'
'@ | Add-Content -LiteralPath (Join-Path $payload.FullName 'install-service.ps1')
# Actual SCM registration; no worker startup in this initial increment.
Set-Content -LiteralPath (Join-Path $payload.FullName 'run.ps1') -Value 'throw "CI fixture must not start"'
$zip = Join-Path $work 'lhv-payload.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($payload.FullName,$zip)
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
$build = Join-Path $work 'InstallBuild.cs'
Set-Content -LiteralPath $build -Value ('internal static class InstallBuild {{ internal const string Name = "{0}", Hash = "{1}"; internal const int AppPort = 33318, DbPort = 55448; internal const bool CiFixture = true, StartService = false; }}' -f $name,$hash)
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$exe = Join-Path $work 'LhvInstall.exe'
& $csc /nologo /target:exe /platform:x64 /optimize+ /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.ServiceProcess.dll "/out:$exe" (Join-Path $PSScriptRoot 'windows-install-backend.cs') (Join-Path $PSScriptRoot 'windows-install-maintenance.cs') $build
if ($LASTEXITCODE -ne 0) { throw 'Installer backend compilation failed' }
$archiveExe = Join-Path $work 'ArchiveRegression.exe'
& $csc /nologo /target:exe /platform:x64 /main:ArchiveRegression /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.ServiceProcess.dll "/out:$archiveExe" (Join-Path $PSScriptRoot 'windows-install-backend.cs') (Join-Path $PSScriptRoot 'windows-install-maintenance.cs') (Join-Path $PSScriptRoot 'windows-install-archive-regression.cs') $build
if ($LASTEXITCODE -ne 0) { throw 'Archive regression compilation failed' }
& $archiveExe
if ($LASTEXITCODE -ne 0) { throw 'Archive regression failed' }
function Invoke-Backend([int]$expected,[string]$marker) {
    $output = & $exe --install-unsigned 2>&1 | Out-String
    $code = $LASTEXITCODE
    if ($code -ne $expected -or !$output.Contains($marker)) { throw "Backend unexpected exit $code : $output" }
}
try {
    $original = [IO.File]::ReadAllBytes($zip)
    $changed = [byte[]]$original.Clone()
    $changed[0] = $changed[0] -bxor 1
    [IO.File]::WriteAllBytes($zip,$changed)
    Invoke-Backend 13 'Payload SHA-256 mismatch'
    if ((Test-Path $target) -or (Test-Path $data) -or (Get-Service $name -ErrorAction SilentlyContinue)) { throw 'Tampered payload created installation' }
    Write-Host 'PASS: modified payload rejected before installation'
    [IO.File]::WriteAllBytes($zip,$original)
    Invoke-Backend 0 'PASS: pinned payload staged and native service registered'
    $svc = Get-CimInstance Win32_Service -Filter "Name='$name'"
    if ($svc.StartName -ne "NT SERVICE\$name" -or $svc.State -ne 'Stopped') { throw 'Registered service state differs' }
    $before = (Get-FileHash -LiteralPath (Join-Path $target 'run.ps1')).Hash
    Invoke-Backend 12 'Existing installation or data refused'
    if ((Get-FileHash -LiteralPath (Join-Path $target 'run.ps1')).Hash -ne $before) { throw 'Existing installation changed' }
    Write-Host 'PASS: protected staging, dedicated SCM registration and existing installation refusal'
} finally {
    if (Get-Service $name -ErrorAction SilentlyContinue) {
        & sc.exe delete $name
        if ($LASTEXITCODE -ne 0) { throw 'Fixture SCM deletion failed' }
    }
}
