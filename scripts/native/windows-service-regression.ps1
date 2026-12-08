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
    Stop-Service -Name $name
    Assert-NoListener $appPort
    Assert-NoListener $dbPort
    Start-Sleep -Seconds 12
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
