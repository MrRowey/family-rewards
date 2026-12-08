# Disposable elevated GitHub-hosted Windows runner only.
param([Parameter(Mandatory=$true)][string]$Bundle)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$name = "LhvNativeCI$env:GITHUB_RUN_ID"
$target = Join-Path $env:ProgramFiles $name
$serviceDataRoot = Join-Path $env:ProgramData $name
$appPort = 33313
$dbPort = 55443
if ((Test-Path $target) -or (Test-Path $serviceDataRoot) -or (Get-Service -Name $name -ErrorAction SilentlyContinue)) { throw 'Fixture exists' }
Copy-Item -LiteralPath $Bundle -Destination $target -Recurse
function ServiceInfo { Get-CimInstance Win32_Service -Filter "Name='$name'" }
function Wait-Healthy([int]$previousPid=0) {
    $deadline = [DateTime]::UtcNow.AddMinutes(4)
    do {
        $service = ServiceInfo
        if ($service.State -eq 'Running' -and $service.ProcessId -ne $previousPid) {
            try {
                if ((Invoke-WebRequest "http://127.0.0.1:$appPort/api/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { return $service }
            } catch {}
        }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Service did not become healthy'
}
function Assert-NoListener([int]$port) {
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        if (!(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) { return }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Port $port remains occupied after stop"
}
try {
    & "$target/install-service.ps1" -Name $name -AppPort $appPort -DbPort $dbPort -AcknowledgeUnsigned
    $registered = ServiceInfo
    if ($registered.StartMode -ne 'Auto' -or $registered.StartName -notmatch 'LocalService$') { throw 'Incorrect service configuration' }
    Write-Host 'PASS: SCM registration and automatic LocalService configuration'
    Start-Service -Name $name
    $first = Wait-Healthy
    Write-Host 'PASS: automatic LocalService registration and ordered healthy startup'
    Stop-Service -Name $name
    Assert-NoListener $appPort
    Assert-NoListener $dbPort
    Write-Host 'PASS: controlled SCM stop releases both ports'
    Start-Service -Name $name
    $second = Wait-Healthy
    # Kill only the application process bound to this fixture's unique port,
    # after checking executable and direct parent launcher.
    $listener = @(Get-NetTCPConnection -State Listen -LocalPort $appPort)
    if ($listener.Count -ne 1) { throw 'Ambiguous fixture listener' }
    $app = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener[0].OwningProcess)"
    $launcher = Get-CimInstance Win32_Process -Filter "ProcessId=$($app.ParentProcessId)"
    if (!$app.ExecutablePath -or !($app.ExecutablePath.Equals((Join-Path $target 'runtime\node.exe'),[StringComparison]::OrdinalIgnoreCase)) -or $launcher.ParentProcessId -ne $second.ProcessId) { throw 'Fixture process ownership not proven' }
    Stop-Process -Id $app.ProcessId -Force
    $recovered = Wait-Healthy -previousPid $second.ProcessId
    if ($recovered.ProcessId -eq $second.ProcessId) { throw 'SCM did not restart service' }
    Write-Host 'PASS: unexpected app exit triggers SCM recovery'
    # Check the newly running application's ancestry before terminating only
    # this fixture's SCM host. Hold the process handle to avoid PID reuse.
    $hostProcess = Get-Process -Id $recovered.ProcessId
    [void]$hostProcess.Handle
    if (!$hostProcess.Path -or !$hostProcess.Path.Equals((Join-Path $target 'LhvService.exe'),[StringComparison]::OrdinalIgnoreCase)) { throw 'Service host executable differs' }
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $appPort)
    if ($listeners.Count -ne 1) { throw 'Ambiguous recovered app listener' }
    $oldApp = Get-CimInstance Win32_Process -Filter "ProcessId=$($listeners[0].OwningProcess)"
    $oldLauncher = Get-CimInstance Win32_Process -Filter "ProcessId=$($oldApp.ParentProcessId)"
    if (!$oldApp.ExecutablePath -or !$oldApp.ExecutablePath.Equals((Join-Path $target 'runtime\node.exe'),[StringComparison]::OrdinalIgnoreCase) -or $oldLauncher.ParentProcessId -ne $hostProcess.Id) { throw 'Recovered launcher ancestry differs' }
    $launcherProcess = Get-Process -Id $oldLauncher.ProcessId
    $appProcess = Get-Process -Id $oldApp.ProcessId
    [void]$launcherProcess.Handle
    [void]$appProcess.Handle
    # Only the disposable CI fixture gets runner access for persistence checks.
    $fixtureData = Join-Path $serviceDataRoot 'data'
    if ((Get-Item -LiteralPath $fixtureData -Force -ErrorAction SilentlyContinue).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Fixture data reparse point refused' }
    & takeown.exe /F $fixtureData /A
    if ($LASTEXITCODE -ne 0) { throw 'CI fixture ownership failed' }
    $runnerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls.exe $fixtureData /grant ("*${runnerSid}:(OI)(CI)M")
    if ($LASTEXITCODE -ne 0) { throw 'CI fixture access failed' }
    $configPath = Join-Path $serviceDataRoot 'data\poc-config.json'
    # Existing child ACLs may not inherit a newly added parent ACE. Grant
    # access explicitly to the two fixture objects, without touching the DB.
    $fixtureUploads = Join-Path $fixtureData 'uploads'
    foreach ($fixtureObject in @($configPath,$fixtureUploads)) {
        & takeown.exe /F $fixtureObject /A
        if ($LASTEXITCODE -ne 0) { throw 'CI fixture object ownership failed' }
        if ((Get-Item -LiteralPath $fixtureObject -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Fixture object reparse point refused' }
        $grant = if ($fixtureObject -eq $fixtureUploads) { "*${runnerSid}:(OI)(CI)M" } else { "*${runnerSid}:R" }
        & icacls.exe $fixtureObject /grant $grant
        if ($LASTEXITCODE -ne 0) { throw 'CI fixture object access failed' }
    }
    $uploadPath = Join-Path $serviceDataRoot 'data\uploads\service-crash-fixture.txt'
    Set-Content -LiteralPath $uploadPath -Value 'service crash persistence fixture'
    $configHash = (Get-FileHash -LiteralPath $configPath).Hash
    $uploadHash = (Get-FileHash -LiteralPath $uploadPath).Hash
    try {
        $hostProcess.Kill()
        if (!$hostProcess.WaitForExit(10000)) { throw 'Fixture host did not exit' }
        if (!$launcherProcess.WaitForExit(25000)) { throw 'Orphan launcher did not exit after host failure' }
        if (!$appProcess.WaitForExit(5000)) { throw 'Orphan application did not exit after host failure' }
        $afterCrash = Wait-Healthy -previousPid $recovered.ProcessId
        $newListener = @(Get-NetTCPConnection -State Listen -LocalPort $appPort)
        if ($newListener.Count -ne 1) { throw 'Ambiguous post-crash listener' }
        $newApp = Get-CimInstance Win32_Process -Filter "ProcessId=$($newListener[0].OwningProcess)"
        $newLauncher = Get-CimInstance Win32_Process -Filter "ProcessId=$($newApp.ParentProcessId)"
        if ($newLauncher.ParentProcessId -ne $afterCrash.ProcessId) { throw 'Healthy listener is not owned by restarted service' }
        if ((Get-FileHash -LiteralPath $configPath).Hash -ne $configHash -or (Get-FileHash -LiteralPath $uploadPath).Hash -ne $uploadHash) { throw 'Service crash altered persistent fixture' }
        Write-Host 'PASS: actual service-host termination, orphan launcher cleanup, SCM restart and configuration/upload persistence'
    } finally {
        $hostProcess.Dispose()
        $launcherProcess.Dispose()
        $appProcess.Dispose()
    }
    Stop-Service -Name $name
    Assert-NoListener $appPort
    Assert-NoListener $dbPort
    Start-Sleep -Seconds 35
    if ((Get-Service -Name $name).Status -ne 'Stopped') { throw 'Manual stop unexpectedly restarted service' }
    Write-Host 'PASS: intentional stop remains stopped'
} finally {
    if (Test-Path "$serviceDataRoot/service.log") { Get-Content "$serviceDataRoot/service.log" -Tail 80 }
    if (Get-Service -Name $name -ErrorAction SilentlyContinue) {
        Stop-Service -Name $name -ErrorAction Stop
        & sc.exe delete $name
        if ($LASTEXITCODE -ne 0) { throw 'Fixture service deletion failed' }
    }
    # Preserve fixture data until the disposable runner is destroyed.
}
Write-Host 'PASS: all SCM lifecycle assertions'
exit 0
