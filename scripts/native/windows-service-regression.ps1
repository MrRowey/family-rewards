# Disposable elevated GitHub-hosted Windows runner only.
param([Parameter(Mandatory=$true)][string]$Bundle,[switch]$DatabaseFailure,[switch]$StartupInterruption)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$name = "LhvNativeCI$env:GITHUB_RUN_ID"
$target = Join-Path $env:ProgramFiles $name
$serviceDataRoot = Join-Path $env:ProgramData $name
$appPort = 33313
$dbPort = 55443
if ($DatabaseFailure -and $StartupInterruption) { throw 'Select one fixture mode' }
if ($DatabaseFailure -or $StartupInterruption) {
    $name += $(if ($StartupInterruption) { '3' } else { '2' })
    $target = Join-Path $env:ProgramFiles $name
    $serviceDataRoot = Join-Path $env:ProgramData $name
    $appPort = 33314
    $dbPort = 55444
    if ($StartupInterruption) { $appPort = 33315; $dbPort = 55445 }
}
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
$primaryFailure = $null
try {
    & "$target/install-service.ps1" -Name $name -AppPort $appPort -DbPort $dbPort -AcknowledgeUnsigned
    $registered = ServiceInfo
    if ($registered.StartMode -ne 'Auto' -or $registered.StartName -ne "NT SERVICE\$name") { throw 'Incorrect service configuration' }
    $serviceSid = ([Security.Principal.NTAccount]::new("NT SERVICE\$name")).Translate([Security.Principal.SecurityIdentifier]).Value
    function Assert-ServiceAcl([string]$path,[bool]$writable) {
        $acl = Get-Acl -LiteralPath $path
        $rules = @($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
        if (@($rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-19' -and $_.AccessControlType -eq 'Allow' }).Count) { throw 'Shared LocalService ACL grant remains' }
        $grant = @($rules | Where-Object { $_.IdentityReference.Value -eq $serviceSid -and $_.AccessControlType -eq 'Allow' })
        if (!$grant.Count) { throw 'Dedicated service SID ACL missing' }
        $writeMask = [Security.AccessControl.FileSystemRights]::WriteData
        if ([bool](@($grant | Where-Object { $_.FileSystemRights -band $writeMask }).Count) -ne $writable) { throw 'Unexpected dedicated service write access' }
    }
    Assert-ServiceAcl $target $false
    Assert-ServiceAcl $serviceDataRoot $true
    Write-Host 'PASS: dedicated service SID ACLs on installation and data roots'
    Write-Host 'PASS: SCM registration and automatic dedicated virtual account configuration'
    Start-Service -Name $name
    $first = Wait-Healthy
    $owner = Invoke-CimMethod -InputObject (Get-CimInstance Win32_Process -Filter "ProcessId=$($first.ProcessId)") -MethodName GetOwnerSid
    if ($owner.ReturnValue -ne 0 -or $owner.Sid -ne $serviceSid) { throw 'Service host logon SID differs' }
    Write-Host 'PASS: actual dedicated virtual account logon and ordered healthy startup'
    Stop-Service -Name $name
    Assert-NoListener $appPort
    Assert-NoListener $dbPort
    Write-Host 'PASS: controlled SCM stop releases both ports'
    Start-Service -Name $name
    $second = Wait-Healthy
    if ($StartupInterruption) {
        # Existing, fully initialised installation; never interrupt initdb.
        Stop-Service -Name $name
        Assert-NoListener $appPort
        Assert-NoListener $dbPort
        $data = Join-Path $serviceDataRoot 'data'
        $config = Join-Path $data 'poc-config.json'
        $runnerSid = 'S-1-5-32-544' # disposable elevated Administrators fixture access
        foreach ($path in @($data,$config)) {
            & takeown.exe /F $path /A
            if ($LASTEXITCODE -ne 0) { throw 'Fixture ownership failed' }
            if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Fixture reparse point refused' }
            & icacls.exe $path /grant ("*" + $runnerSid + ":R")
            if ($LASTEXITCODE -ne 0) { throw 'Fixture read access failed' }
        }
        $configHash = (Get-FileHash -LiteralPath $config).Hash
        # Request stop as soon as SCM reports Running, which precedes HTTP
        # readiness. Confirm readiness was not reached before the request.
        Start-Service -Name $name
        $starting = ServiceInfo
        if ($starting.State -ne 'Running' -or !$starting.ProcessId) { throw 'SCM did not enter startup state' }
        if (Get-NetTCPConnection -State Listen -LocalPort $appPort -ErrorAction SilentlyContinue) { throw 'Startup interruption window missed' }
        Stop-Service -Name $name
        Assert-NoListener $appPort
        Assert-NoListener $dbPort
        Start-Sleep -Seconds 35
        if ((Get-Service -Name $name).Status -ne 'Stopped') { throw 'Interrupted startup unexpectedly restarted' }
        Write-Host 'PASS: intentional stop during pre-readiness startup releases both ports and remains stopped'
        Start-Service -Name $name
        $restarted = Wait-Healthy
        if ($restarted.ProcessId -eq $starting.ProcessId) { throw 'Expected a fresh service host' }
        if ((Get-FileHash -LiteralPath $config).Hash -ne $configHash) { throw 'Startup interruption changed configuration' }
        Write-Host 'PASS: existing installation restarts healthy after interrupted startup'

        # Negative cases on this stopped disposable service only. Disable SCM
        # restart actions temporarily so each attempt is independent.
        Stop-Service -Name $name
        Assert-NoListener $appPort
        Assert-NoListener $dbPort
        & sc.exe failure $name reset= 0 actions= none/0/none/0/none/0
        if ($LASTEXITCODE -ne 0) { throw 'Fixture recovery override failed' }
        & icacls.exe $config /grant '*S-1-5-32-544:F'
        if ($LASTEXITCODE -ne 0) { throw 'Fixture config modification access failed' }
        $uploads = Join-Path $data 'uploads'
        & takeown.exe /F $uploads /A
        if ($LASTEXITCODE -ne 0) { throw 'Fixture upload ownership failed' }
        & icacls.exe $uploads /grant '*S-1-5-32-544:(OI)(CI)M'
        if ($LASTEXITCODE -ne 0) { throw 'Fixture upload access failed' }
        $sentinel = Join-Path $uploads 'security-regression.txt'
        [IO.File]::WriteAllText($sentinel,'preserve original upload')
        $sentinelHash = (Get-FileHash -LiteralPath $sentinel).Hash
        $original = [IO.File]::ReadAllBytes($config)
        $originalAcl = Get-Acl -LiteralPath $config
        $log = Join-Path $serviceDataRoot 'service.log'
        function Assert-Refused([string]$message) {
            $before = @(Get-Content -LiteralPath $log).Count
            $badHash = (Get-FileHash -LiteralPath $config).Hash
            try { Start-Service -Name $name -ErrorAction Stop } catch {
                # SCM may observe the worker exiting before Start-Service returns.
                # The fresh launcher log and stopped state below are mandatory.
            }
            $deadline = [DateTime]::UtcNow.AddSeconds(45)
            do {
                if (Get-NetTCPConnection -State Listen -LocalPort $appPort,$dbPort -ErrorAction SilentlyContinue) { throw 'Rejected service opened a listener' }
                $fresh = @(Get-Content -LiteralPath $log | Select-Object -Skip $before) -join "`n"
                if ((Get-Service -Name $name).Status -eq 'Stopped' -and $fresh.Contains($message) -and $fresh.Contains('Unexpected launcher exit:')) { break }
                Start-Sleep -Milliseconds 250
            } while ([DateTime]::UtcNow -lt $deadline)
            if ((Get-Service -Name $name).Status -ne 'Stopped' -or !$fresh.Contains($message) -or !$fresh.Contains('Unexpected launcher exit:')) { throw "Expected explicit startup refusal missing: $message" }
            Assert-NoListener $appPort
            Assert-NoListener $dbPort
            if ((Get-FileHash -LiteralPath $config).Hash -ne $badHash -or (Get-FileHash -LiteralPath $sentinel).Hash -ne $sentinelHash) { throw 'Rejected startup modified persistent evidence' }
        }
        function Test-BadConfig([string]$label,[string]$json,[string]$message) {
            try {
                [IO.File]::WriteAllText($config,$json)
                Assert-Refused $message
                Write-Host "PASS: $label refused without configuration or upload modification"
            } finally { [IO.File]::WriteAllBytes($config,$original) }
        }
        try {
            $envelope = [Text.Encoding]::UTF8.GetString($original) | ConvertFrom-Json
            Test-BadConfig 'malformed JSON' '{invalid' 'Invalid configuration JSON; refusing startup'
            Test-BadConfig 'unsupported configuration version' (@{version=2;dbPort=$dbPort;protectedCredentials=$envelope.protectedCredentials} | ConvertTo-Json -Compress) 'Protected service credentials required'
            Test-BadConfig 'wrong configured port' (@{version=1;dbPort=55446;protectedCredentials=$envelope.protectedCredentials} | ConvertTo-Json -Compress) 'Invalid configured database port'
            $cipher = [Convert]::FromBase64String($envelope.protectedCredentials)
            $cipher[$cipher.Length-1] = $cipher[$cipher.Length-1] -bxor 1
            Test-BadConfig 'corrupted DPAPI ciphertext' (@{version=1;dbPort=$dbPort;protectedCredentials=[Convert]::ToBase64String($cipher)} | ConvertTo-Json -Compress) 'Protected service credentials invalid or unavailable'
            # Encrypt a synthetic payload with the wrong installation entropy,
            # simulating a foreign machine-scope envelope on this same machine.
            $foreign = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes('{}'),[Text.Encoding]::UTF8.GetBytes('LHV/native/v1/foreign/55446'),[Security.Cryptography.DataProtectionScope]::LocalMachine)
            Test-BadConfig 'foreign DPAPI envelope' (@{version=1;dbPort=$dbPort;protectedCredentials=[Convert]::ToBase64String($foreign)} | ConvertTo-Json -Compress) 'Protected service credentials invalid or unavailable'
            try {
                & icacls.exe $config /grant '*S-1-5-32-545:R'
                if ($LASTEXITCODE -ne 0) { throw 'Fixture unexpected ACL injection failed' }
                Assert-Refused 'Unexpected installation filesystem ACL'
                Write-Host 'PASS: unexpected Users credential ACL refused without data modification'
            } finally { Set-Acl -LiteralPath $config -AclObject $originalAcl }

            # A real temporary local standard user, not the elevated runner.
            # Password is random, stays in memory and is never on a command line.
            $userName = 'lhvci' + ([Guid]::NewGuid().ToString('N').Substring(0,12))
            $secret = 'Aa1!' + [Guid]::NewGuid().ToString('N') + 'z9!'
            $secure = ConvertTo-SecureString $secret -AsPlainText -Force
            $probeRoot = Join-Path $env:ProgramData ($name + '-user-probe')
            if (Test-Path -LiteralPath $probeRoot) { throw 'User probe fixture already exists' }
            $createdUser = $false
            try {
                $user = New-LocalUser -Name $userName -Password $secure -Description 'Disposable LHV CI privilege fixture'
                $createdUser = $true
                $usersGroup = Get-LocalGroup -SID 'S-1-5-32-545'
                if (!(Get-LocalGroupMember -Group $usersGroup.Name | Where-Object { $_.SID -eq $user.SID })) {
                    Add-LocalGroupMember -Group $usersGroup.Name -Member $user
                }
                $adminGroup = Get-LocalGroup -SID 'S-1-5-32-544'
                if (Get-LocalGroupMember -Group $adminGroup.Name | Where-Object { $_.SID -eq $user.SID }) { throw 'Probe user is an administrator' }
                New-Item -ItemType Directory -Path $probeRoot | Out-Null
                & icacls.exe $probeRoot /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' ("*" + $user.SID.Value + ':(OI)(CI)RX')
                if ($LASTEXITCODE -ne 0) { throw 'Probe directory ACL failed' }
                $scriptPath = Join-Path $probeRoot 'probe.ps1'
                # Probe exits with a unique code only after all actual access
                # checks fail with access denied under the expected user token.
                @'
param([string]$ExpectedSid,[string]$Config,[string]$Package,[string]$Upload)
$ErrorActionPreference = 'Stop'
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($id)
if ($id.User.Value -ne $ExpectedSid -or $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 41 }
function Denied([string]$Path,[IO.FileAccess]$Access) {
    try {
        $handle = [IO.File]::Open($Path,[IO.FileMode]::Open,$Access,[IO.FileShare]::ReadWrite)
        $handle.Dispose()
        return $false
    } catch [UnauthorizedAccessException] { return $true }
}
if (!(Denied $Config Read)) { exit 42 }
if (!(Denied $Config Write)) { exit 43 }
if (!(Denied $Package Write)) { exit 44 }
if (!(Denied $Upload Read)) { exit 45 }
if (!(Denied $Upload Write)) { exit 46 }
exit 73
'@ | Set-Content -LiteralPath $scriptPath -Encoding UTF8
                $credential = [pscredential]::new("$env:COMPUTERNAME\$userName",$secure)
                $shell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
                $args = @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',('"' + $scriptPath + '"'),'-ExpectedSid',$user.SID.Value,'-Config',('"' + $config + '"'),'-Package',('"' + (Join-Path $target 'install-service.ps1') + '"'),'-Upload',('"' + $sentinel + '"'))
                $probe = Start-Process -FilePath $shell -ArgumentList $args -Credential $credential -WorkingDirectory $probeRoot -PassThru
                try {
                    if (!$probe.WaitForExit(30000)) { $probe.Kill(); throw 'Standard-user probe timed out' }
                    if ($probe.ExitCode -ne 73) { throw "Standard-user privilege probe failed: $($probe.ExitCode)" }
                } finally { $probe.Dispose() }
                Write-Host 'PASS: actual standard local user denied credential read/write, package write and private upload read/write'
            } finally {
                if ($createdUser) { Remove-LocalUser -Name $userName }
                if (Test-Path -LiteralPath $probeRoot) { Remove-Item -LiteralPath $probeRoot -Recurse -Force }
                $secure.Dispose()
                $secret = $null
            }
            # Incorrect identity: the real SCM host runs under LocalSystem,
            # with recovery disabled. The launcher must reject before data access.
            try {
                & sc.exe config $name obj= LocalSystem
                if ($LASTEXITCODE -ne 0) { throw 'Fixture identity substitution failed' }
                if ((ServiceInfo).StartName -ne 'LocalSystem') { throw 'Fixture identity not substituted' }
                Assert-Refused 'Dedicated virtual service logon identity required'
                Write-Host 'PASS: incorrect SCM logon identity refused without persistent modification'
            } finally {
                & sc.exe config $name obj= "NT SERVICE\$name"
                if ($LASTEXITCODE -ne 0 -or (ServiceInfo).StartName -ne "NT SERVICE\$name") { throw 'Fixture identity restoration failed' }
            }
            # Replace a critical directory with a junction to a separate
            # disposable target. Keep the original uploads directory intact.
            $savedUploads = Join-Path $data 'uploads-security-original'
            $external = Join-Path $serviceDataRoot 'security-junction-target'
            if ((Test-Path -LiteralPath $savedUploads) -or (Test-Path -LiteralPath $external)) { throw 'Junction fixture already exists' }
            New-Item -ItemType Directory -Path $external | Out-Null
            $externalSentinel = Join-Path $external 'security-regression.txt'
            [IO.File]::WriteAllText($externalSentinel,'preserve original upload')
            $externalHash = (Get-FileHash -LiteralPath $externalSentinel).Hash
            # Parent Modify alone did not reliably allow setting the reparse
            # attribute on the newly created directory. Explicitly grant the
            # trusted fixture administrator inheritable FullControl here only.
            $parentAcl = Get-Acl -LiteralPath $data
            $parentSddl = $parentAcl.Sddl
            try {
                & icacls.exe $data /grant '*S-1-5-32-544:(OI)(CI)F'
                if ($LASTEXITCODE -ne 0) { throw 'Fixture parent modification access failed' }
                [IO.Directory]::Move($uploads,$savedUploads)
                try {
                    & cmd.exe /d /c mklink /J $uploads $external
                    if ($LASTEXITCODE -ne 0) { throw 'Fixture junction creation failed' }
                    $junction = Get-Item -LiteralPath $uploads -Force
                    if (!($junction.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $junction.LinkType -ne 'Junction') { throw 'Fixture is not a junction' }
                    if ([IO.Path]::GetFullPath([string]$junction.Target) -ne [IO.Path]::GetFullPath($external)) { throw 'Fixture junction target mismatch' }
                    Write-Host 'PASS: upload junction fixture created and target verified'
                    Assert-Refused 'Installation reparse point refused'
                    if ((Get-FileHash -LiteralPath $externalSentinel).Hash -ne $externalHash -or (Get-FileHash -LiteralPath (Join-Path $savedUploads 'security-regression.txt')).Hash -ne $sentinelHash) { throw 'Junction target or original uploads modified' }
                    Write-Host 'PASS: service upload junction refused, external target and original uploads preserved'
                } catch {
                    Write-Host "Junction regression primary error: $($_.Exception.Message)"
                    throw
                } finally {
                    # Check actual filesystem state, including partially created
                    # junctions. Never recursively remove or delete real uploads.
                    $entry = Get-Item -LiteralPath $uploads -Force -ErrorAction SilentlyContinue
                    if ($entry) {
                        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                            if ($entry.LinkType -ne 'Junction' -or [IO.Path]::GetFullPath([string]$entry.Target) -ne [IO.Path]::GetFullPath($external)) { throw 'Unexpected reparse target; original uploads retained separately' }
                        } elseif (!$entry.PSIsContainer -or @(Get-ChildItem -LiteralPath $uploads -Force).Count -ne 0) {
                            throw 'Unexpected nonempty fixture path; original uploads retained separately'
                        }
                        [IO.Directory]::Delete($uploads,$false)
                    }
                    [IO.Directory]::Move($savedUploads,$uploads)
                    if ((Get-FileHash -LiteralPath $sentinel).Hash -ne $sentinelHash -or (Get-FileHash -LiteralPath $externalSentinel).Hash -ne $externalHash) { throw 'Junction cleanup changed evidence' }
                }
            } finally {
                Set-Acl -LiteralPath $data -AclObject $parentAcl
                if ((Get-Acl -LiteralPath $data).Sddl -ne $parentSddl) { throw 'Fixture parent ACL restoration mismatch' }
            }
            Write-Host 'PASS: original uploads restored and parent ACL restored'
        } finally {
            [IO.File]::WriteAllBytes($config,$original)
            Set-Acl -LiteralPath $config -AclObject $originalAcl
            & sc.exe failure $name reset= 86400 actions= restart/10000/restart/30000/none/0
            if ($LASTEXITCODE -ne 0) { throw 'Fixture recovery restoration failed' }
        }
        if ((Get-FileHash -LiteralPath $config).Hash -ne $configHash) { throw 'Original protected configuration restoration failed' }
        Start-Service -Name $name
        [void](Wait-Healthy)
        if ((Get-FileHash -LiteralPath $config).Hash -ne $configHash -or (Get-FileHash -LiteralPath $sentinel).Hash -ne $sentinelHash) { throw 'Recovery after tampering changed persistent files' }
        Write-Host 'PASS: original encrypted configuration and upload restored to healthy service after negative cases'

    } elseif ($DatabaseFailure) {
        # Separate fresh service: independent SCM recovery budget and cluster.
        $fixtureData = Join-Path $serviceDataRoot 'data'
        $configPath = Join-Path $fixtureData 'poc-config.json'
        $pidFile = Join-Path $fixtureData 'database\postmaster.pid'
        $runnerSid = 'S-1-5-32-544' # disposable elevated Administrators fixture access
        # Explicit fixture-only access, never recursively change database ACLs.
        foreach ($path in @($fixtureData,(Join-Path $fixtureData 'database'),$configPath,$pidFile)) {
            & takeown.exe /F $path /A
            if ($LASTEXITCODE -ne 0) { throw 'Fixture ownership failed' }
            if ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Fixture reparse point refused' }
            & icacls.exe $path /grant ("*" + $runnerSid + ":R")
            if ($LASTEXITCODE -ne 0) { throw 'Fixture read access failed' }
        }
        $psql = Join-Path $target 'postgres\bin\psql.exe'
        $priorPassword = [Environment]::GetEnvironmentVariable('PGPASSWORD','Process')
        function Sql([string]$statement) {
            $result = & $psql -X -h 127.0.0.1 -p $dbPort -U lhv_poc -d postgres -v ON_ERROR_STOP=1 -A -t -c $statement
            if ($LASTEXITCODE -ne 0) { throw 'Fixture SQL failed' }
            return $result
        }
        try {
            # Only this disposable, explicitly ACL-authorised admin fixture decrypts
            # machine-bound credentials to verify real authenticated SQL persistence.
            $raw = Get-Content -LiteralPath $configPath -Raw
            $stored = $raw | ConvertFrom-Json
            if ($stored.version -ne 1 -or $stored.dbPort -ne $dbPort -or
                $stored.PSObject.Properties['password'] -or $stored.PSObject.Properties['jwt']) { throw 'Protected credential envelope missing' }
            $entropy = [Text.Encoding]::UTF8.GetBytes("LHV/native/v1/$serviceSid/$dbPort")
            $clear = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($stored.protectedCredentials),$entropy,[Security.Cryptography.DataProtectionScope]::LocalMachine)
            try { $credentials = [Text.Encoding]::UTF8.GetString($clear) | ConvertFrom-Json }
            finally { [Array]::Clear($clear,0,$clear.Length) }
            if ($credentials.password -cnotmatch '^[a-f0-9]{64}$' -or $credentials.jwt -cnotmatch '^[a-f0-9]{64}$' -or $credentials.password -ceq $credentials.jwt -or
                $raw.Contains($credentials.password) -or $raw.Contains($credentials.jwt) -or (Test-Path -LiteralPath (Join-Path $fixtureData 'init-password.txt'))) { throw 'Credential generation or at-rest protection failed' }
            $env:PGPASSWORD = $credentials.password
            $credentials = $null
            Write-Host 'PASS: distinct 256-bit secrets, DPAPI envelope and temporary password cleanup'
            $configHash = (Get-FileHash -LiteralPath $configPath).Hash
            [void](Sql @'
INSERT INTO "Child" ("id","name","dob","stars") VALUES ('ci-db-child','Regression child','2018-01-01',17);
INSERT INTO "Task" ("id","title","starValue") VALUES ('ci-db-task','Regression task',3);
INSERT INTO "Reward" ("id","title","starCost") VALUES ('ci-db-reward','Regression reward',8);
INSERT INTO "TaskAssignment" ("id","childId","taskId","dayOfWeek") VALUES ('ci-db-assignment','ci-db-child','ci-db-task',1);
INSERT INTO "RewardAssignment" ("id","childId","rewardId") VALUES ('ci-db-reward-assignment','ci-db-child','ci-db-reward');
'@)
            $snapshotSql = @'
SELECT (SELECT count(*) FROM "Child" WHERE "id"='ci-db-child' AND "name"='Regression child' AND "stars"=17)
|| ':' || (SELECT count(*) FROM "Task" WHERE "id"='ci-db-task' AND "starValue"=3)
|| ':' || (SELECT count(*) FROM "Reward" WHERE "id"='ci-db-reward' AND "starCost"=8)
|| ':' || (SELECT count(*) FROM "TaskAssignment" WHERE "id"='ci-db-assignment' AND "childId"='ci-db-child' AND "taskId"='ci-db-task')
|| ':' || (SELECT count(*) FROM "RewardAssignment" WHERE "id"='ci-db-reward-assignment' AND "childId"='ci-db-child' AND "rewardId"='ci-db-reward');
'@
            if ((Sql $snapshotSql) -ne '1:1:1:1:1') { throw 'Fixture seed differs' }
            $lines = @(Get-Content -LiteralPath $pidFile -TotalCount 5)
            $dbPath = Join-Path $fixtureData 'database'
            if ($lines.Count -lt 5 -or $lines[0] -notmatch '^[1-9][0-9]*$' -or $lines[2] -notmatch '^[0-9]+$' -or $lines[3].Trim() -ne [string]$dbPort -or !([IO.Path]::GetFullPath($lines[1].Trim())).Equals($dbPath,[StringComparison]::OrdinalIgnoreCase)) { throw 'Fixture database PID evidence differs' }
            $dbProcess = Get-Process -Id ([int]$lines[0])
            try {
                [void]$dbProcess.Handle
                $cim = Get-CimInstance Win32_Process -Filter "ProcessId=$($dbProcess.Id)"
                $quoted = [regex]::Escape($dbPath)
                if (!$dbProcess.Path -or !$dbProcess.Path.Equals((Join-Path $target 'postgres\bin\postgres.exe'),[StringComparison]::OrdinalIgnoreCase) -or ([string]$cim.CommandLine).Replace('/','\') -notmatch ('(?i)(?:^|\s)-D\s+(?:"' + $quoted + '"|' + $quoted + '(?=\s|$))') -or [Math]::Abs(([DateTimeOffset]$dbProcess.StartTime).ToUnixTimeSeconds() - [long]$lines[2]) -gt 15) { throw 'Fixture database process ownership not proven' }
                $listener = @(Get-NetTCPConnection -State Listen -LocalPort $appPort)
                if ($listener.Count -ne 1) { throw 'Ambiguous fixture application listener' }
                $oldApp = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener[0].OwningProcess)"
                $oldLauncher = Get-CimInstance Win32_Process -Filter "ProcessId=$($oldApp.ParentProcessId)"
                if (!$oldApp.ExecutablePath -or !$oldApp.ExecutablePath.Equals((Join-Path $target 'runtime\node.exe'),[StringComparison]::OrdinalIgnoreCase) -or $oldLauncher.ParentProcessId -ne $second.ProcessId) { throw 'Fixture application ownership not proven' }
                $appHandle = Get-Process -Id $oldApp.ProcessId
                try {
                    [void]$appHandle.Handle
                    $dbProcess.Kill()
                    if (!$dbProcess.WaitForExit(10000)) { throw 'Fixture database did not exit' }
                    if (!$appHandle.WaitForExit(25000)) { throw 'Application did not stop after database failure' }
                    $recovered = Wait-Healthy -previousPid $second.ProcessId
                    if ((Sql $snapshotSql) -ne '1:1:1:1:1' -or (Get-FileHash -LiteralPath $configPath).Hash -ne $configHash) { throw 'Database failure changed committed fixture data' }
                    $newDb = Sql 'SELECT pg_postmaster_start_time()::text;'
                    if (!$newDb) { throw 'Recovered database SQL unavailable' }
                    Write-Host 'PASS: actual PostgreSQL process termination, application shutdown, SCM recovery and committed family data persistence'
                } finally { $appHandle.Dispose() }
            } finally { $dbProcess.Dispose() }
        } finally { [Environment]::SetEnvironmentVariable('PGPASSWORD',$priorPassword,'Process') }
    } else {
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
    $runnerSid = 'S-1-5-32-544' # disposable elevated Administrators fixture access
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
    }
    Stop-Service -Name $name
    Assert-NoListener $appPort
    Assert-NoListener $dbPort
    Start-Sleep -Seconds 35
    if ((Get-Service -Name $name).Status -ne 'Stopped') { throw 'Manual stop unexpectedly restarted service' }
    Write-Host 'PASS: intentional stop remains stopped'
 } catch {
    $primaryFailure = $_
    Write-Host ("PRIMARY SCM regression failure: " + $_.Exception.Message)
    Write-Host $_.ScriptStackTrace
    throw
} finally {
    try {
        if (Test-Path "$serviceDataRoot/service.log") { Get-Content "$serviceDataRoot/service.log" -Tail 80 }
        $fixture = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($fixture) {
            $clock = [Diagnostics.Stopwatch]::StartNew()
            Write-Host ("Cleanup initial state: " + (ServiceInfo | Select-Object State,ProcessId,ExitCode,ServiceSpecificExitCode,CheckPoint,WaitHint | ConvertTo-Json -Compress))
            if ($fixture.Status -ne 'Stopped' -and $fixture.Status -ne 'StopPending') {
                & sc.exe stop $name
                $stopCode = $LASTEXITCODE
                $fixture.Refresh()
                if ($stopCode -ne 0 -and $fixture.Status -notin @('Stopped','StopPending')) { throw "Fixture stop request failed: $stopCode" }
            }
            do {
                $fixture.Refresh()
                if ($fixture.Status -eq 'Stopped') { break }
                Write-Host ("Cleanup state: " + (ServiceInfo | Select-Object State,ProcessId,ExitCode,ServiceSpecificExitCode,CheckPoint,WaitHint | ConvertTo-Json -Compress))
                Start-Sleep -Seconds 5
            } while ($clock.Elapsed.TotalSeconds -lt 150)
            if ($fixture.Status -ne 'Stopped') { throw 'Fixture cleanup shutdown deadline exceeded' }
            Assert-NoListener $appPort
            Assert-NoListener $dbPort
            & sc.exe delete $name
            if ($LASTEXITCODE -ne 0) { throw 'Fixture service deletion failed' }
        }
    } catch {
        Write-Host ("SECONDARY cleanup failure: " + $_.Exception.Message)
        if (!$primaryFailure) { throw }
    }
    # Preserve fixture data until the disposable runner is destroyed.
}
Write-Host 'PASS: all SCM lifecycle assertions'
exit 0
