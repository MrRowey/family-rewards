# Internal proof of concept; foreground or SCM-supervised, no firewall changes or Docker access.
param([Parameter(Mandatory=$true)][string]$DataDirectory,
      [ValidateRange(1024,65535)][int]$AppPort=3301,
      [ValidateRange(1024,65535)][int]$DbPort=55432,
      [switch]$AcknowledgeUnsigned,
      [switch]$SmokeTest,
      [string]$ServiceStopEvent,
      [int]$ServiceHostPid=0,
      [long]$ServiceHostStartTicks=0)
$ErrorActionPreference = 'Stop'
$stopSignal = $null
$serviceHostProcess = $null
if ($ServiceStopEvent) {
    if ($SmokeTest -or $ServiceStopEvent -notmatch '^Local\\LhvStop-[a-f0-9]{32}$') { throw 'Invalid service stop event' }
    if ($ServiceHostPid -le 0 -or $ServiceHostStartTicks -le 0) { throw 'Service host identity required' }
    $serviceHostProcess = [Diagnostics.Process]::GetProcessById($ServiceHostPid)
    # Open and retain the handle before checking identity; PID reuse cannot
    # change the process referenced by this handle.
    [void]$serviceHostProcess.Handle
    if ($serviceHostProcess.StartTime.ToUniversalTime().Ticks -ne $ServiceHostStartTicks -or $serviceHostProcess.HasExited) { throw 'Service host identity differs or has exited' }
    $stopSignal = [Threading.EventWaitHandle]::OpenExisting($ServiceStopEvent)
}
function Test-ServiceStop {
    if ($null -eq $stopSignal) { return $false }
    if ($serviceHostProcess.HasExited) {
        Write-Host 'Service host exited; shutting down owned application and database.'
        return $true
    }
    return $stopSignal.WaitOne(0)
}
if (!$AcknowledgeUnsigned) { throw 'Unsigned experimental software. Verify source and acknowledge explicitly before running.' }
if ($AppPort -eq $DbPort) { throw 'Ports must differ' }
$root = $PSScriptRoot
$DataDirectory = [IO.Path]::GetFullPath($DataDirectory).TrimEnd('\','/')
if ($DataDirectory -match '^[A-Za-z]:$' -or !$DataDirectory) { throw 'Data directory must not be a drive root' }
if ($DataDirectory.TrimEnd('\','/').Equals($root.TrimEnd('\','/'),[StringComparison]::OrdinalIgnoreCase) -or $DataDirectory.StartsWith($root + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw 'Data must be outside package' }
$node = Join-Path $root 'runtime\node.exe'
$bin = "$root/postgres/bin"
function Invoke-Checked([string]$Exe,[string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Command failed: $Exe" }
}
# Reject junctions, symlinks and other reparse points in critical paths,
# including existing ancestors. A missing leaf is permitted only when asked.
function Assert-PlainPath([string]$Path,[switch]$AllowMissing,[switch]$File) {
    $full = [IO.Path]::GetFullPath($Path)
    $cursor = $full
    $leaf = $true
    while ($cursor) {
        $item = Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
        if (!$item) {
            if (!$leaf -or !$AllowMissing) { throw 'Required installation path missing or inaccessible' }
        } else {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Installation reparse point refused' }
            if ($leaf -and $File -and $item.PSIsContainer) { throw 'Expected installation file' }
            if ((!$leaf -or !$File) -and !$item.PSIsContainer) { throw 'Expected installation directory' }
        }
        $leaf = $false
        $cursor = [IO.Path]::GetDirectoryName($cursor)
    }
}
function Assert-ServicePathAcl([string]$Path,[switch]$ReadOnlyService) {
    $acl = Get-Acl -LiteralPath $Path
    $trusted = @($identity.User.Value,'S-1-5-18','S-1-5-32-544')
    $owner = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    if ($owner -notin $trusted -or ($ReadOnlyService -and $owner -eq $identity.User.Value)) { throw 'Unexpected installation filesystem owner' }
    $rules = @($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
    $serviceGrant = $false
    $writeMask = [Security.AccessControl.FileSystemRights]::WriteData -bor [Security.AccessControl.FileSystemRights]::AppendData -bor [Security.AccessControl.FileSystemRights]::WriteAttributes -bor [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor [Security.AccessControl.FileSystemRights]::Delete -bor [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor [Security.AccessControl.FileSystemRights]::ChangePermissions -bor [Security.AccessControl.FileSystemRights]::TakeOwnership
    foreach ($rule in $rules) {
        if ($rule.AccessControlType -ne 'Allow' -or $rule.IdentityReference.Value -notin $trusted) { throw 'Unexpected installation filesystem ACL' }
        if ($rule.IdentityReference.Value -eq $identity.User.Value) {
            $serviceGrant = $true
            if ($ReadOnlyService -and ($rule.FileSystemRights -band $writeMask)) { throw 'Service executable path is writable' }
        }
    }
    if (!$serviceGrant) { throw 'Dedicated service filesystem grant missing' }
}
function Assert-ConfigShape($value,[string[]]$fields) {
    if ($null -eq $value -or $value -isnot [pscustomobject]) { throw 'Invalid configuration object' }
    $names = @($value.PSObject.Properties.Name)
    if ($names.Count -ne $fields.Count -or @($names | Where-Object { $_ -cnotin $fields }).Count) { throw 'Unexpected configuration fields' }
    if (($value.dbPort -isnot [int] -and $value.dbPort -isnot [long]) -or $value.dbPort -ne $DbPort) { throw 'Invalid configured database port' }
}
# Independent 256-bit secrets, without subprocess output or command-line secrets.
function New-Secret {
    $bytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
        return [BitConverter]::ToString($bytes).Replace('-','').ToLowerInvariant()
    } finally { $rng.Dispose(); [Array]::Clear($bytes,0,$bytes.Length) }
}
function Assert-Credentials($value) {
    if ($value.password -isnot [string] -or $value.jwt -isnot [string] -or
        $value.password -cnotmatch '^[a-f0-9]{64}$' -or $value.jwt -cnotmatch '^[a-f0-9]{64}$' -or
        $value.password -ceq $value.jwt) { throw 'Invalid installation credentials' }
}
# DPAPI machine scope protects at rest; private service ACLs remain essential.
# Bind the ciphertext to this installation identity and database port.
function Get-CredentialEntropy {
    return ,([Text.Encoding]::UTF8.GetBytes("LHV/native/v1/$($identity.User.Value)/$DbPort"))
}
function Save-Credentials($value) {
    Assert-Credentials $value
    $stored = $value
    if ($stopSignal) {
        Add-Type -AssemblyName System.Security
        $bytes = [Text.Encoding]::UTF8.GetBytes(($value | ConvertTo-Json -Compress))
        try {
            $protected = [Security.Cryptography.ProtectedData]::Protect($bytes,(Get-CredentialEntropy),[Security.Cryptography.DataProtectionScope]::LocalMachine)
            $stored = @{ version=1; dbPort=$DbPort; protectedCredentials=[Convert]::ToBase64String($protected) }
        } finally { [Array]::Clear($bytes,0,$bytes.Length) }
    }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($stored | ConvertTo-Json -Compress))
    try {
        $file = [IO.File]::Open($state,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try { $file.Write($bytes,0,$bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
    } finally { [Array]::Clear($bytes,0,$bytes.Length) }
}
function Read-Credentials {
    Assert-PlainPath $state -File
    if ((Get-Item -LiteralPath $state -Force).Length -gt 16384) { throw 'Configuration exceeds size limit' }
    try { $stored = Get-Content -LiteralPath $state -Raw | ConvertFrom-Json -ErrorAction Stop }
    catch { throw 'Invalid configuration JSON; refusing startup' }
    if (!$stopSignal) { Assert-ConfigShape $stored @('password','jwt','dbPort'); Assert-Credentials $stored; return $stored }
    Assert-ConfigShape $stored @('version','dbPort','protectedCredentials')
    if (($stored.version -isnot [int] -and $stored.version -isnot [long]) -or $stored.version -ne 1 -or $stored.protectedCredentials -isnot [string] -or
        $stored.PSObject.Properties['password'] -or $stored.PSObject.Properties['jwt']) { throw 'Protected service credentials required; legacy service data needs explicit recovery' }
    Add-Type -AssemblyName System.Security
    $bytes = $null
    try {
        $bytes = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($stored.protectedCredentials),(Get-CredentialEntropy),[Security.Cryptography.DataProtectionScope]::LocalMachine)
        $value = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        Assert-ConfigShape $value @('password','jwt','dbPort')
        Assert-Credentials $value
        return $value
    } catch { throw 'Protected service credentials invalid or unavailable; refusing startup' }
    finally { if ($null -ne $bytes) { [Array]::Clear($bytes,0,$bytes.Length) } }
}
function Assert-PortFree([int]$Port) {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$Port)
    $listener.Server.ExclusiveAddressUse = $true
    try { $listener.Start() } finally { $listener.Stop() }
}
# Verify the actual logon identity on every service startup, before data access.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if ($stopSignal) {
    $serviceName = Split-Path (Split-Path $DataDirectory -Parent) -Leaf
    if ($serviceName -notmatch '^LhvNative(?:CI[0-9]+)?$') { throw 'Invalid service data root' }
    $expectedData = Join-Path (Join-Path $env:ProgramData $serviceName) 'data'
    if (!$DataDirectory.Equals($expectedData,[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected service data directory' }
    $expectedSid = ([Security.Principal.NTAccount]::new("NT SERVICE\$serviceName")).Translate([Security.Principal.SecurityIdentifier]).Value
    if ($identity.User.Value -ne $expectedSid) { throw 'Dedicated virtual service logon identity required' }
}
# Check before opening locks or reading configuration. The protected service
# parent cannot be replaced by an ordinary local user.
Assert-PlainPath $root
Assert-PlainPath $DataDirectory -AllowMissing
if ($stopSignal) {
    $expectedRoot = Join-Path $env:ProgramFiles $serviceName
    if (!$root.Equals($expectedRoot,[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected service installation directory' }
    Assert-ServicePathAcl $root -ReadOnlyService
    Assert-ServicePathAcl (Split-Path $DataDirectory -Parent)
}
# Create the directory only once; an existing incomplete directory is never reset.
$preExisting = Test-Path -LiteralPath $DataDirectory
if (!$preExisting) {
    [void](New-Item -ItemType Directory -Path $DataDirectory)
}
Assert-PlainPath $DataDirectory
if ($stopSignal -and $preExisting) { Assert-ServicePathAcl $DataDirectory }
foreach ($name in @('run.lock','poc-config.json','init-password.txt','postgres.log')) {
    Assert-PlainPath (Join-Path $DataDirectory $name) -AllowMissing -File
}
foreach ($name in @('database','uploads','jiti-cache')) {
    Assert-PlainPath (Join-Path $DataDirectory $name) -AllowMissing
}
try {
    $lock = [IO.File]::Open((Join-Path $DataDirectory 'run.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
} catch [IO.IOException] {
    throw 'Another launcher already owns this installation (exclusive lock unavailable).'
}
try {
if (Test-ServiceStop) { return }
Assert-PortFree $AppPort
$state = Join-Path $DataDirectory 'poc-config.json'
$db = Join-Path $DataDirectory 'database'
if (!$preExisting) {
    Assert-PortFree $DbPort
    $sid = $identity.User.Value
    Invoke-Checked 'icacls.exe' @($DataDirectory,'/inheritance:r','/grant:r',("*${sid}:(OI)(CI)F"),'*S-1-5-18:(OI)(CI)F')
    $cfg = @{ password=(New-Secret); jwt=(New-Secret); dbPort=$DbPort }
    Save-Credentials $cfg
    $pw = Join-Path $DataDirectory 'init-password.txt'
    try {
        $pwBytes = [Text.Encoding]::UTF8.GetBytes($cfg.password)
        try {
            $pwFile = [IO.File]::Open($pw,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try { $pwFile.Write($pwBytes,0,$pwBytes.Length); $pwFile.Flush($true) } finally { $pwFile.Dispose() }
        } finally { [Array]::Clear($pwBytes,0,$pwBytes.Length) }
        Invoke-Checked "$bin/initdb.exe" @('-D',$db,'-U','lhv_poc','--auth-host=scram-sha-256','--auth-local=scram-sha-256',"--pwfile=$pw",'--encoding=UTF8')
    } finally { if (Test-Path -LiteralPath $pw) { Remove-Item -LiteralPath $pw -ErrorAction Stop } }
    New-Item -ItemType Directory "$DataDirectory/uploads" | Out-Null
} else {
    if (!(Test-Path -LiteralPath $state) -or !(Test-Path -LiteralPath "$db/PG_VERSION")) { throw 'Unknown or incomplete data directory; refusing reuse' }
    foreach ($name in @('PG_VERSION','postgresql.conf','postgresql.auto.conf','pg_hba.conf','pg_ident.conf','postmaster.pid','postmaster.opts')) {
        Assert-PlainPath (Join-Path $db $name) -AllowMissing -File
    }
    Assert-PlainPath (Join-Path $DataDirectory 'uploads')
    if ($stopSignal) {
        Assert-ServicePathAcl $state
        Assert-ServicePathAcl (Join-Path $DataDirectory 'uploads')
    }
    if (Test-Path -LiteralPath (Join-Path $DataDirectory 'init-password.txt')) { throw 'Interrupted credential initialization; refusing reuse' }
    $cfg = Read-Credentials
}
Assert-Credentials $cfg
# A PID file alone is not proof of process ownership.
function Get-DatabaseStatus {
    & "$bin/pg_ctl.exe" -D $db status *> $null
    $result = $LASTEXITCODE
    if ($result -notin @(0,3)) { throw "Unexpected PostgreSQL status: $result" }
    return $result
}
# pg_ctl on Windows can report "not running" for a PID owned by another
# executable. Inspect the file independently before allowing PostgreSQL to
# replace it. Never delete or rewrite the file in the launcher.
function Assert-SafeDatabasePid {
    $file = Join-Path $db 'postmaster.pid'
    if (!(Test-Path -LiteralPath $file)) { return }
    $lines = @(Get-Content -LiteralPath $file -TotalCount 5)
    if ($lines.Count -lt 5 -or $lines[0] -notmatch '^[1-9][0-9]*$' -or $lines[2] -notmatch '^[0-9]+$') {
        throw 'Malformed PostgreSQL PID file; refusing startup.'
    }
    $candidate = [int]$lines[0]
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId=$candidate"
    if ($proc) {
        # Fail closed for any live process that is not positively identified
        # as this installation's running database.
        if ((Get-DatabaseStatus) -ne 0) { throw 'Live unrelated PID in PostgreSQL PID file; refusing startup.' }
        [void](Get-OwnedDatabaseProcess)
    } else {
        # A dead PID is left for PostgreSQL's own stale-lock recovery.
        Write-Host 'Dead PostgreSQL PID detected; allowing PostgreSQL to recover its own lock.'
    }
}
function Wait-OwnedDatabaseProcess {
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        if ((Get-DatabaseStatus) -eq 0) {
            return (Get-OwnedDatabaseProcess)
        }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'PostgreSQL did not become a verified running process after startup; inspect postgres.log.'
}
function Get-OwnedDatabaseProcess {
    if ((Get-DatabaseStatus) -ne 0) { throw 'Database is not running; ownership cannot be established.' }
    $lines = @(Get-Content -LiteralPath (Join-Path $db 'postmaster.pid') -TotalCount 5)
    if ($lines.Count -lt 5 -or $lines[0] -notmatch '^[0-9]+$' -or $lines[2] -notmatch '^[0-9]+$') { throw 'Malformed PostgreSQL PID file; refusing process management.' }
    $serverPid = [int]$lines[0]
    $server = Get-CimInstance Win32_Process -Filter "ProcessId=$serverPid"
    $expectedExe = [IO.Path]::GetFullPath((Join-Path $bin 'postgres.exe'))
    if (!$server -or !$server.ExecutablePath -or !([IO.Path]::GetFullPath($server.ExecutablePath)).Equals($expectedExe,[StringComparison]::OrdinalIgnoreCase)) { throw 'Database executable does not belong to this installation.' }
    $reportedData = [IO.Path]::GetFullPath($lines[1].Trim())
    if (!$reportedData.TrimEnd('\','/').Equals($db.TrimEnd('\','/'),[StringComparison]::OrdinalIgnoreCase)) { throw 'Database data directory differs.' }
    if ($lines[3].Trim() -ne [string]$DbPort) { throw 'Database port differs.' }
    # Require the real process command line to name this data directory.
    $quoted = [regex]::Escape($db.Replace('/','\'))
    $command = ([string]$server.CommandLine).Replace('/','\')
    if ($command -notmatch ('(?i)(?:^|\s)-D\s+(?:"' + $quoted + '"|' + $quoted + '(?=\s|$))')) { throw 'Database process command line does not identify this installation.' }
    $created = ([DateTimeOffset]$server.CreationDate).ToUnixTimeSeconds()
    if ([Math]::Abs($created - [long]$lines[2]) -gt 15) { throw 'Database PID appears to have been reused.' }
    return $serverPid
}
# A non-inheritable Windows job handle ties the app tree to this launcher.
# PostgreSQL deliberately remains outside the job so it can be recovered.
if (!('Lhv.Native.AppJob' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace Lhv.Native {
    public static class AppJob {
        [StructLayout(LayoutKind.Sequential)]
        struct BasicLimits {
            public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass, SchedulingClass;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct IoCounters {
            public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount;
            public ulong ReadTransferCount, WriteTransferCount, OtherTransferCount;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct ExtendedLimits {
            public BasicLimits BasicLimitInformation;
            public IoCounters IoInfo;
            public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
        }
        [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
        static extern SafeFileHandle CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool SetInformationJobObject(SafeFileHandle job, int kind, ref ExtendedLimits info, uint length);
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool AssignProcessToJobObject(SafeFileHandle job, IntPtr process);
        public static SafeFileHandle Create() {
            var job = CreateJobObject(IntPtr.Zero, null);
            if (job.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
            var limits = new ExtendedLimits();
            limits.BasicLimitInformation.LimitFlags = 0x2000; // KILL_ON_JOB_CLOSE
            if (!SetInformationJobObject(job, 9, ref limits, (uint)Marshal.SizeOf(typeof(ExtendedLimits)))) {
                int error = Marshal.GetLastWin32Error();
                job.Dispose();
                throw new Win32Exception(error);
            }
            return job;
        }
        public static void Assign(SafeFileHandle job, IntPtr process) {
            if (!AssignProcessToJobObject(job, process)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
    }
}
'@
}
$appJob = $null
$ownedPid = $null
$started = $false
$app = $null
$lanRelay = $null
$previousEnv = @{}
foreach ($name in @('DATABASE_URL','JWT_SECRET','UPLOAD_DIR','COOKIE_SECURE','NODE_ENV','NEXT_TELEMETRY_DISABLED','HOSTNAME','PORT','JITI_FS_CACHE','JITI_CACHE_DIR','LHV_NATIVE_SETUP_LOCAL_ONLY')) {
    $previousEnv[$name] = [Environment]::GetEnvironmentVariable($name,'Process')
}
try {
    if (Test-ServiceStop) { return }
    Assert-SafeDatabasePid
    if ((Get-DatabaseStatus) -eq 0) {
        $ownedPid = Get-OwnedDatabaseProcess
        Write-Host 'Recovering verified database after interrupted launcher.'
    } else {
        Assert-PortFree $DbPort
        # pg_ctl -w may observe the old ready marker before the new process
        # replaces a stale PID file. Require a verified live database too.
        Invoke-Checked "$bin/pg_ctl.exe" @('-D',$db,'-l',"$DataDirectory/postgres.log",'-o',"-h 127.0.0.1 -p $DbPort",'-w','start')
        $ownedPid = Wait-OwnedDatabaseProcess
    }
    $started = $true
    if (Test-ServiceStop) { return }
    $env:DATABASE_URL = "postgresql://lhv_poc:$($cfg.password)@127.0.0.1:${DbPort}/postgres?schema=public"
    $env:JWT_SECRET = $cfg.jwt
    $env:UPLOAD_DIR = "$DataDirectory/uploads"
    $env:COOKIE_SECURE = 'false'
    $env:NODE_ENV = 'production'
    $env:NEXT_TELEMETRY_DISABLED = '1'
    # Prisma loads its TypeScript config through jiti. Never write generated
    # code into the immutable Program Files bundle under the service identity.
    $env:JITI_FS_CACHE = 'false'
    $env:JITI_CACHE_DIR = Join-Path $DataDirectory 'jiti-cache'
    $env:HOSTNAME = '127.0.0.1'
    $env:PORT = "$AppPort"
    $env:LHV_NATIVE_SETUP_LOCAL_ONLY = '1'
    Push-Location "$root/migration"
    try { Invoke-Checked $node @('scripts/migrate-safe.mjs') } finally { Pop-Location }
    if (Test-ServiceStop) { return }
    $appJob = [Lhv.Native.AppJob]::Create()
    $app = Start-Process -FilePath $node -ArgumentList 'server.js' -WorkingDirectory "$root/app" -PassThru -NoNewWindow
    [Lhv.Native.AppJob]::Assign($appJob,$app.Handle)
    $healthy = $false
    for ($i=0; $i -lt 60; $i++) {
        if (Test-ServiceStop) { return }
        if ($app.HasExited) { throw 'Application exited' }
        try { if ((Invoke-WebRequest "http://127.0.0.1:$AppPort/api/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { $healthy=$true; break } } catch {}
        Start-Sleep -Seconds 1
    }
    if (!$healthy) { throw 'Health check failed' }
    Write-Host "Healthy at http://127.0.0.1:$AppPort"
    if ($stopSignal) {
        try {
            foreach ($leaf in @('lan-policy.ps1','lan-firewall.ps1','lan-runtime.ps1','windows-lan-entry.mjs','windows-lan-proxy.mjs','runtime\node.exe')) {
                $protectedPath = Join-Path $root $leaf
                Assert-PlainPath $protectedPath -File
                Assert-ServicePathAcl $protectedPath -ReadOnlyService
            }
            . (Join-Path $root 'lan-policy.ps1')
            . (Join-Path $root 'lan-firewall.ps1')
            . (Join-Path $root 'lan-runtime.ps1')
            $lanRelay = [pscustomobject]@{ Process=$null; ScopeKey=$null; NextPoll=[DateTime]::MinValue; Suspended=$false }
            Write-Host 'LAN relay policy monitor ready.'
        } catch {
            Write-Host 'LAN relay unavailable. The application remains on loopback.'
        }
        $misses = 0
        while (!(Test-ServiceStop)) {
            if ($app.WaitForExit(1000)) { throw 'Service application exited unexpectedly' }
            if (Test-ServiceStop) { break }
            if ($lanRelay) { Update-LhvLanRelay $lanRelay $serviceName $root $node $AppPort $appJob }
            # Recover a failed database even if Node is still alive.
            if ((Get-DatabaseStatus) -ne 0) { throw 'Service database exited unexpectedly' }
            try {
                if ((Invoke-WebRequest "http://127.0.0.1:$AppPort/api/health" -UseBasicParsing -TimeoutSec 2).StatusCode -ne 200) { throw 'Unhealthy response' }
                $misses = 0
            } catch {
                $misses++
                if ($misses -ge 5) { throw 'Service health checks repeatedly failed' }
            }
        }
    } elseif (!$SmokeTest) {
        $app.WaitForExit()
        if ($app.ExitCode -ne 0) { throw 'Application failed' }
    }
} finally {
    try {
        try {
            try {
                if ($lanRelay) { Stop-LhvLanRelay $lanRelay }
            } finally {
                if ($appJob) { $appJob.Dispose() }
            }
        } finally {
            # Also handles an app that started but could not be assigned.
            if ($app -and !$app.HasExited) { $app.Kill(); $app.WaitForExit() }
            if ($app) { $app.Dispose() }
        }
    } finally {
        try {
            if ($started) {
                if ((Get-DatabaseStatus) -eq 0) {
                    if ((Get-OwnedDatabaseProcess) -ne $ownedPid) { throw 'Database process changed; refusing shutdown.' }
                    Invoke-Checked "$bin/pg_ctl.exe" @('-D',$db,'-m','fast','-w','stop')
                }
            }
        } finally {
            foreach ($name in $previousEnv.Keys) {
                [Environment]::SetEnvironmentVariable($name,$previousEnv[$name],'Process')
            }
            # Outer finally releases the lock.
        }
    }
}
} finally {
    $lock.Dispose()
    if ($stopSignal) { $stopSignal.Dispose() }
    if ($serviceHostProcess) { $serviceHostProcess.Dispose() }
}
