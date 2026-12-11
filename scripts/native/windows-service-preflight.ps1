# CI-only real SCM registration and host launch, without app or database provisioning.
param([Parameter(Mandatory=$true)][string]$HostExecutable)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$name = "LhvNativeCI$($env:GITHUB_RUN_ID)9"
$target = Join-Path $env:ProgramFiles $name
$root = Join-Path $env:ProgramData $name
if ((Test-Path $target) -or (Test-Path $root) -or (Get-Service $name -ErrorAction SilentlyContinue)) { throw 'Preflight fixture exists' }
$clock = [Diagnostics.Stopwatch]::StartNew()
New-Item -ItemType Directory -Path $target | Out-Null
Copy-Item -LiteralPath $HostExecutable -Destination (Join-Path $target 'LhvService.exe')
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'windows-service-install.ps1') -Destination (Join-Path $target 'install-service.ps1')
# The production host and installer are real; only the worker is a minimal
# fixture. Verify PowerShell execution, actual virtual identity and stop event.
@'
param([string]$DataDirectory,[int]$AppPort,[int]$DbPort,[switch]$AcknowledgeUnsigned,[string]$ServiceStopEvent,[int]$ServiceHostPid,[long]$ServiceHostStartTicks)
$ErrorActionPreference = 'Stop'
$name = Split-Path (Split-Path $DataDirectory -Parent) -Leaf
$sid = ([Security.Principal.NTAccount]::new("NT SERVICE\$name")).Translate([Security.Principal.SecurityIdentifier]).Value
if ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -ne $sid) { throw 'Wrong virtual logon identity' }
$event = [Threading.EventWaitHandle]::OpenExisting($ServiceStopEvent)
try {
    # Actual service token, not an administrator's interpretation of the ACL.
    $exe = Join-Path $PSScriptRoot 'install-service.ps1'
    $denied = $false
    try {
        $probe = [IO.File]::Open($exe,[IO.FileMode]::Open,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite)
        $probe.Dispose()
    } catch [UnauthorizedAccessException] { $denied = $true }
    if (!$denied) { throw 'Service identity unexpectedly has executable write access' }
    # Creation in the immutable directory must also be denied (no binary modification).
    $denied = $false
    try {
        $probe = [IO.File]::Open((Join-Path $PSScriptRoot 'privilege-probe.tmp'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        $probe.Dispose()
    } catch [UnauthorizedAccessException] { $denied = $true }
    if (!$denied) { throw 'Service identity unexpectedly has package creation access' }
    $probe = Join-Path (Split-Path $DataDirectory -Parent) 'privilege-probe.tmp'
    [IO.File]::WriteAllText($probe,'service data write')
    if ([IO.File]::ReadAllText($probe) -ne 'service data write') { throw 'Service data write/read failed' }
    [IO.File]::Delete($probe)
    Write-Host 'PREFLIGHT_PRIVILEGE_PASS'
    $null = Get-NetIPAddress -AddressFamily IPv4
    $null = Get-NetConnectionProfile
    $null = Get-NetFirewallProfile -PolicyStore ActiveStore -Name Private,Public,Domain
    $rule = Get-NetFirewallRule -PolicyStore ActiveStore | Select-Object -First 1
    if (!$rule) { throw 'The service token could not read an active firewall rule' }
    $null = $rule | Get-NetFirewallAddressFilter
    $null = $rule | Get-NetFirewallPortFilter
    $null = $rule | Get-NetFirewallApplicationFilter
    $null = $rule | Get-NetFirewallInterfaceFilter
    Write-Host 'PREFLIGHT_LAN_READ_PASS'
    Write-Host 'PREFLIGHT_READY'
    if (!$event.WaitOne(90000)) { throw 'Preflight stop not received' }
    Write-Host 'PREFLIGHT_STOP'
} finally { $event.Dispose() }
'@ | Set-Content -LiteralPath (Join-Path $target 'run.ps1') -Encoding UTF8
try {
    & "$target/install-service.ps1" -Name $name -AppPort 33319 -DbPort 55449 -AcknowledgeUnsigned
    Start-Service -Name $name
    $log = Join-Path $root 'service.log'
    $deadline = [DateTime]::UtcNow.AddSeconds(25)
    do {
        if ((Test-Path $log) -and (Select-String -LiteralPath $log -SimpleMatch 'PREFLIGHT_READY' -Quiet)) { break }
        Start-Sleep -Milliseconds 300
    } while ([DateTime]::UtcNow -lt $deadline)
    if (!(Test-Path $log) -or !(Select-String -LiteralPath $log -SimpleMatch 'PREFLIGHT_READY' -Quiet)) { throw 'SCM preflight worker failed to start' }
    Stop-Service -Name $name
    if (!(Select-String -LiteralPath $log -SimpleMatch 'PREFLIGHT_STOP' -Quiet)) { throw 'SCM preflight worker failed to stop' }
    if (!(Select-String -LiteralPath $log -SimpleMatch 'PREFLIGHT_PRIVILEGE_PASS' -Quiet)) { throw 'Actual service token privilege probe missing' }
    if (!(Select-String -LiteralPath $log -SimpleMatch 'PREFLIGHT_LAN_READ_PASS' -Quiet)) { throw 'Actual service token LAN policy read probe missing' }
    # Exercise actual SCM start/stop repeatedly, including a prompt stop
    # before the worker reports readiness. Every clean stop must join and drain.
    for ($i=0; $i -lt 5; $i++) {
        $before = @(Select-String -LiteralPath $log -SimpleMatch 'Launcher stopped; monitor joined and streams drained.').Count
        Start-Service -Name $name
        Stop-Service -Name $name
        $after = @(Select-String -LiteralPath $log -SimpleMatch 'Launcher stopped; monitor joined and streams drained.').Count
        if ($after -ne ($before+1)) { throw 'Shutdown monitor join/drain marker missing' }
        if ((Get-Service $name).Status -ne 'Stopped') { throw 'Service not stopped' }
    }
    Write-Host 'PASS: repeated actual SCM shutdown joins monitor and drains launcher streams'
    Write-Host 'PASS: actual service identity denied package write and creation, permitted private data write'
    Write-Host 'PASS: dedicated SCM service token reads IPv4, network profile and active firewall filter state'
    Write-Host 'PASS: native SCM virtual account registration, PowerShell execution, actual identity and stop signal preflight'
} finally {
    if (Test-Path (Join-Path $root 'service.log')) { Get-Content (Join-Path $root 'service.log') -Tail 40 }
    if (Get-Service $name -ErrorAction SilentlyContinue) {
        Stop-Service -Name $name -ErrorAction Stop
        & sc.exe delete $name
        if ($LASTEXITCODE -ne 0) { throw 'Preflight service deletion failed' }
    }
    Write-Host ("TIMING preflight seconds: {0:F1}" -f $clock.Elapsed.TotalSeconds)
}
