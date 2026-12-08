# Internal proof of concept only; no services, firewall changes or Docker access.
param([Parameter(Mandatory=$true)][string]$DataDirectory,
      [ValidateRange(1024,65535)][int]$AppPort=3301,
      [ValidateRange(1024,65535)][int]$DbPort=55432,
      [switch]$AcknowledgeUnsigned,
      [switch]$SmokeTest)
$ErrorActionPreference = 'Stop'
if (!$AcknowledgeUnsigned) { throw 'Unsigned experimental software. Verify source and acknowledge explicitly before running.' }
if ($AppPort -eq $DbPort) { throw 'Ports must differ' }
$root = $PSScriptRoot
$DataDirectory = [IO.Path]::GetFullPath($DataDirectory)
if ($DataDirectory.TrimEnd('\','/').Equals($root.TrimEnd('\','/'),[StringComparison]::OrdinalIgnoreCase) -or $DataDirectory.StartsWith($root + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw 'Data must be outside package' }
$node = "$root/runtime/node.exe"
$bin = "$root/postgres/bin"
function Invoke-Checked([string]$Exe,[string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Command failed: $Exe" }
}
function New-Secret { (& $node -e "process.stdout.write(require('crypto').randomBytes(32).toString('hex'))") }
function Assert-PortFree([int]$Port) {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$Port)
    try { $listener.Start() } finally { $listener.Stop() }
}
# Take the exclusive installation lock before any initialisation or migrations.
$preExisting = Test-Path -LiteralPath $DataDirectory
if (!$preExisting) { [void](New-Item -ItemType Directory -Path $DataDirectory) }
try {
    $lock = [IO.File]::Open((Join-Path $DataDirectory 'run.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
} catch [IO.IOException] {
    throw 'Another launcher already owns this installation (exclusive lock unavailable).'
}
try {
Assert-PortFree $AppPort
$state = Join-Path $DataDirectory 'poc-config.json'
$db = Join-Path $DataDirectory 'database'
if (!$preExisting) {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    Invoke-Checked 'icacls.exe' @($DataDirectory,'/inheritance:r','/grant:r',("*${sid}:(OI)(CI)F"),'*S-1-5-18:(OI)(CI)F')
    $cfg = @{ password=(New-Secret); jwt=(New-Secret); dbPort=$DbPort }
    $cfg | ConvertTo-Json | Set-Content -LiteralPath $state -Encoding UTF8
    $pw = Join-Path $DataDirectory 'init-password.txt'
    try {
        [IO.File]::WriteAllText($pw,$cfg.password)
        Invoke-Checked "$bin/initdb.exe" @('-D',$db,'-U','lhv_poc','--auth-host=scram-sha-256','--auth-local=scram-sha-256',"--pwfile=$pw",'--encoding=UTF8')
    } finally { Remove-Item -LiteralPath $pw -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory "$DataDirectory/uploads" | Out-Null
} else {
    if (!(Test-Path -LiteralPath $state) -or !(Test-Path -LiteralPath "$db/PG_VERSION")) { throw 'Unknown or incomplete data directory; refusing reuse' }
    $cfg = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json
    if ($cfg.dbPort -ne $DbPort) { throw 'Database port must match original configuration' }
}
if ($cfg.password -notmatch '^[a-f0-9]{64}$' -or $cfg.jwt -notmatch '^[a-f0-9]{64}$') { throw 'Invalid configuration' }
# PostgreSQL PID files are diagnostic information only, never deleted by launcher.
function Get-DatabaseStatus {
    & "$bin/pg_ctl.exe" -D $db status *> $null
    $result = $LASTEXITCODE
    if ($result -notin @(0,3)) { throw "Unexpected PostgreSQL status: $result" }
    return $result
}
function Assert-DatabaseOwnership {
    if ((Get-DatabaseStatus) -ne 0) { throw 'Database is not running; cannot establish ownership.' }
    $pidFile = Join-Path $db 'postmaster.pid'
    if (!(Test-Path -LiteralPath $pidFile)) { throw 'Database PID file missing; refusing to stop an unverified server.' }
    $lines = @(Get-Content -LiteralPath $pidFile -TotalCount 5)
    if ($lines.Count -lt 5 -or $lines[0] -notmatch '^[0-9]+
$started = $false
$app = $null
$previousEnv = @{}
foreach ($name in @('DATABASE_URL','JWT_SECRET','UPLOAD_DIR','COOKIE_SECURE','NODE_ENV','NEXT_TELEMETRY_DISABLED','HOSTNAME','PORT')) {
    $previousEnv[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
}
try {
    $status = Get-DatabaseStatus
    if ($status -eq 0) {
        # An interrupted launcher may have left its own database running.
        # Adopt only after verifying its binary, data directory and port.
        Assert-DatabaseOwnership
        Write-Host 'Recovering verified database after interrupted launcher.'
    } else {
        Assert-PortFree $DbPort
        Invoke-Checked "$bin/pg_ctl.exe" @('-D',$db,'-l',"$DataDirectory/postgres.log",'-o',"-h 127.0.0.1 -p $DbPort",'-w','start')
        Assert-DatabaseOwnership
    }
    $started = $true
    $env:DATABASE_URL = "postgresql://lhv_poc:$($cfg.password)@127.0.0.1:${DbPort}/postgres?schema=public"
    $env:JWT_SECRET = $cfg.jwt
    $env:UPLOAD_DIR = "$DataDirectory/uploads"
    $env:COOKIE_SECURE = 'false'
    $env:NODE_ENV = 'production'
    $env:NEXT_TELEMETRY_DISABLED = '1'
    $env:HOSTNAME = '127.0.0.1'
    $env:PORT = "$AppPort"
    Push-Location "$root/migration"
    try { Invoke-Checked $node @('scripts/migrate-safe.mjs') } finally { Pop-Location }
    $app = Start-Process -FilePath $node -ArgumentList 'server.js' -WorkingDirectory "$root/app" -PassThru -NoNewWindow
    $healthy = $false
    for ($i=0; $i -lt 60; $i++) {
        if ($app.HasExited) { throw 'Application exited' }
        try { if ((Invoke-WebRequest "http://127.0.0.1:$AppPort/api/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { $healthy=$true; break } } catch {}
        Start-Sleep -Seconds 1
    }
    if (!$healthy) { throw 'Health check failed' }
    Write-Host "Healthy at http://127.0.0.1:$AppPort"
    if (!$SmokeTest) { $app.WaitForExit(); if ($app.ExitCode -ne 0) { throw 'Application failed' } }
} finally {
    try {
        if ($app -and !$app.HasExited) { $app.Kill(); $app.WaitForExit() }
    } finally {
        try {
            if ($started) {
                if ((Get-DatabaseStatus) -eq 0) {
                    Assert-DatabaseOwnership
                    Invoke-Checked "$bin/pg_ctl.exe" @('-D',$db,'-m','fast','-w','stop')
                }
            }
        } finally {
            foreach ($name in $previousEnv.Keys) {
                [Environment]::SetEnvironmentVariable($name,$previousEnv[$name],'Process')
            }
            # Outer finally always releases the installation lock.
        }
    }
}
) { throw 'Malformed PID file; refusing unverified process.' }
    $serverPid = [int]$lines[0]
    $server = Get-CimInstance Win32_Process -Filter "ProcessId=$serverPid"
    $expectedExe = [IO.Path]::GetFullPath((Join-Path $bin 'postgres.exe'))
    if (!$server -or !$server.ExecutablePath -or !([IO.Path]::GetFullPath($server.ExecutablePath)).Equals($expectedExe,[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Running database executable does not belong to this installation.'
    }
    $reportedData = [IO.Path]::GetFullPath($lines[1].Trim())
    if (!$reportedData.TrimEnd('\\','/').Equals($db.TrimEnd('\\','/'),[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Database PID file points to another installation.'
    }
    if ($lines[3].Trim() -ne [string]$DbPort) { throw 'Database port differs from configured installation.' }
}
$started = $false
$app = $null
$previousEnv = @{}
foreach ($name in @('DATABASE_URL','JWT_SECRET','UPLOAD_DIR','COOKIE_SECURE','NODE_ENV','NEXT_TELEMETRY_DISABLED','HOSTNAME','PORT')) {
    $previousEnv[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
}
try {
    Invoke-Checked "$bin/pg_ctl.exe" @('-D',$db,'-l',"$DataDirectory/postgres.log",'-o',"-h 127.0.0.1 -p $DbPort",'-w','start')
    $started = $true
    $env:DATABASE_URL = "postgresql://lhv_poc:$($cfg.password)@127.0.0.1:${DbPort}/postgres?schema=public"
    $env:JWT_SECRET = $cfg.jwt
    $env:UPLOAD_DIR = "$DataDirectory/uploads"
    $env:COOKIE_SECURE = 'false'
    $env:NODE_ENV = 'production'
    $env:NEXT_TELEMETRY_DISABLED = '1'
    $env:HOSTNAME = '127.0.0.1'
    $env:PORT = "$AppPort"
    Push-Location "$root/migration"
    try { Invoke-Checked $node @('scripts/migrate-safe.mjs') } finally { Pop-Location }
    $app = Start-Process -FilePath $node -ArgumentList 'server.js' -WorkingDirectory "$root/app" -PassThru -NoNewWindow
    $healthy = $false
    for ($i=0; $i -lt 60; $i++) {
        if ($app.HasExited) { throw 'Application exited' }
        try { if ((Invoke-WebRequest "http://127.0.0.1:$AppPort/api/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { $healthy=$true; break } } catch {}
        Start-Sleep -Seconds 1
    }
    if (!$healthy) { throw 'Health check failed' }
    Write-Host "Healthy at http://127.0.0.1:$AppPort"
    if (!$SmokeTest) { $app.WaitForExit(); if ($app.ExitCode -ne 0) { throw 'Application failed' } }
} finally {
    try {
        if ($app -and !$app.HasExited) { $app.Kill(); $app.WaitForExit() }
    } finally {
        try {
            if ($started) {
                & "$bin/pg_ctl.exe" -D $db status
                $status = $LASTEXITCODE
                if ($status -eq 0) {
                    Invoke-Checked "$bin/pg_ctl.exe" @('-D',$db,'-m','fast','-w','stop')
                } elseif ($status -ne 3) {
                    throw "Unexpected PostgreSQL status: $status"
                }
            }
        } finally {
            foreach ($name in $previousEnv.Keys) {
                [Environment]::SetEnvironmentVariable($name,$previousEnv[$name],'Process')
            }
            $lock.Dispose()
        }
    }
}
} finally {
    $lock.Dispose()
}
