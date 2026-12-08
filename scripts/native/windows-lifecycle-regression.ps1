# Disposable Windows CI only. Uses an isolated cluster and synthetic family.
param([Parameter(Mandatory=$true)][string]$Bundle,
      [Parameter(Mandatory=$true)][string]$DataDirectory)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true') { throw 'This regression is restricted to GitHub Actions' }
if (Test-Path -LiteralPath $DataDirectory) { throw 'Test data directory must not exist' }
$launcher = Join-Path $Bundle 'run.ps1'
$ctl = Join-Path $Bundle 'postgres/bin/pg_ctl.exe'
$psql = Join-Path $Bundle 'postgres/bin/psql.exe'
$db = Join-Path $DataDirectory 'database'
$pidFile = Join-Path $db 'postmaster.pid'
$appPort = 33312
$dbPort = 55442
function Boot {
    & $launcher -DataDirectory $DataDirectory -AppPort $appPort -DbPort $dbPort -AcknowledgeUnsigned -SmokeTest
}
function Start-TestDatabase {
    & $ctl -D $db -l (Join-Path $DataDirectory 'regression-postgres.log') -o "-h 127.0.0.1 -p $dbPort" -w start
    if ($LASTEXITCODE -ne 0) { throw 'Test database startup failed' }
}
function Assert-Stopped {
    & $ctl -D $db status *> $null
    if ($LASTEXITCODE -ne 3) { throw 'Database did not stop cleanly (pg_ctl status exit code: ' + $LASTEXITCODE + ')' }
    # pg_ctl status 3 is the expected stopped state, not a test failure.
    # Normalize only after explicitly validating the native exit code.
    $global:LASTEXITCODE = 0
    $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$appPort)
    try { $probe.Start() } finally { $probe.Stop() }
}
function Sql([string]$statement) {
    $result = & $psql -X -h 127.0.0.1 -p $dbPort -U lhv_poc -d postgres -v ON_ERROR_STOP=1 -A -t -c $statement
    if ($LASTEXITCODE -ne 0) { throw 'Regression SQL failed' }
    return $result
}
$priorPassword = [Environment]::GetEnvironmentVariable('PGPASSWORD','Process')
try {
    Boot
    Assert-Stopped
    $configPath = Join-Path $DataDirectory 'poc-config.json'
    $configHash = (Get-FileHash -LiteralPath $configPath).Hash
    $env:PGPASSWORD = (Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).password
    $upload = Join-Path $DataDirectory 'uploads/regression-marker.txt'
    [IO.File]::WriteAllText($upload,'persistent synthetic upload')
    $uploadHash = (Get-FileHash -LiteralPath $upload).Hash
    Start-TestDatabase
    [void](Sql @'
INSERT INTO "Child" ("id","name","dob","stars") VALUES ('ci-child','Regression child','2018-01-01',17);
INSERT INTO "Task" ("id","title","starValue") VALUES ('ci-task','Regression task',3);
INSERT INTO "Reward" ("id","title","starCost") VALUES ('ci-reward','Regression reward',8);
INSERT INTO "TaskAssignment" ("id","childId","taskId","dayOfWeek") VALUES ('ci-assignment','ci-child','ci-task',1);
INSERT INTO "RewardAssignment" ("id","childId","rewardId") VALUES ('ci-reward-assignment','ci-child','ci-reward');
'@)
    # The live database without a launcher models interruption after pg_ctl
    # startup but before the application has launched.
    Boot
    Assert-Stopped
    Write-Host 'PASS: recovered previously running owned database'
    # Kill the exact launcher process we start, not a discovered PID or name.
    # Healthy HTTP proves the app has started and has been assigned to its job.
    $shell = (Get-Process -Id $PID).Path
    $arguments = "-NoProfile -NonInteractive -File ""$launcher"" -DataDirectory ""$DataDirectory"" -AppPort $appPort -DbPort $dbPort -AcknowledgeUnsigned"
    $child = Start-Process -FilePath $shell -ArgumentList $arguments -PassThru -RedirectStandardOutput (Join-Path $DataDirectory 'launcher-crash.stdout.log') -RedirectStandardError (Join-Path $DataDirectory 'launcher-crash.stderr.log')
    try {
        $healthy = $false
        for ($i=0; $i -lt 120; $i++) {
            if ($child.HasExited) { throw 'Crash test launcher exited before becoming healthy' }
            try {
                if ((Invoke-WebRequest "http://127.0.0.1:$appPort/api/health" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200) { $healthy = $true; break }
            } catch {}
            Start-Sleep -Seconds 1
        }
        if (!$healthy) { throw 'Crash test launcher did not become healthy' }
        $child.Kill()
        if (!$child.WaitForExit(15000)) { throw 'Interrupted launcher did not exit' }
        $released = $false
        for ($i=0; $i -lt 30; $i++) {
            $probe = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$appPort)
            $probe.Server.ExclusiveAddressUse = $true
            try { $probe.Start(); $released = $true; break } catch {} finally { $probe.Stop() }
            Start-Sleep -Seconds 1
        }
        if (!$released) { throw 'Orphan app still owns the application port' }
    } finally {
        if (!$child.HasExited) { $child.Kill(); $child.WaitForExit() }
        $child.Dispose()
    }
    & $ctl -D $db status *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Expected owned database to survive launcher interruption' }
    Boot
    Assert-Stopped
    Write-Host 'PASS: actual launcher termination, app job cleanup and database recovery'
    # Capture a real PID file, stop its own database, and restore the captured
    # bytes to simulate the residue left by an unclean stop. The PID is dead.
    Start-TestDatabase
    $stale = [IO.File]::ReadAllBytes($pidFile)
    $deadPid = [int](Get-Content -LiteralPath $pidFile -TotalCount 1)
    & $ctl -D $db -m fast -w stop
    if ($LASTEXITCODE -ne 0) { throw 'Stale PID fixture shutdown failed' }
    Assert-Stopped
    if (Get-Process -Id $deadPid -ErrorAction SilentlyContinue) { throw 'Fixture PID is still live or reused' }
    if (Test-Path -LiteralPath $pidFile) { throw 'Expected clean stop to remove PID file' }
    [IO.File]::WriteAllBytes($pidFile,$stale)
    Boot
    Assert-Stopped
    if (Test-Path -LiteralPath $pidFile) { throw 'Database did not clean up its PID file' }
    Write-Host 'PASS: PostgreSQL recovered a dead stale PID file without launcher deletion'
    # A PID belonging to the CI PowerShell process must never be adopted or killed.
    # The cluster is stopped, so only a synthetic PID file is created.
    $fake = @("$PID",$db,"$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())","$dbPort",'','127.0.0.1','','ready')
    [IO.File]::WriteAllLines($pidFile,[string[]]$fake)
    $fakeHash = (Get-FileHash -LiteralPath $pidFile).Hash
    $rejected = $false
    try { Boot } catch {
        $rejected = $_.Exception.Message -match 'Live unrelated PID|Database executable does not belong'
        if (!$rejected) { throw }
    }
    if (!$rejected) { throw 'Live unrelated PID was not safely refused' }
    if (!(Test-Path -LiteralPath $pidFile) -or (Get-FileHash -LiteralPath $pidFile).Hash -ne $fakeHash) { throw 'Unrelated PID evidence was changed' }
    # Only the test harness removes the file it just created, never the launcher.
    Remove-Item -LiteralPath $pidFile
    Write-Host 'PASS: unrelated live PID refused without modifying evidence'
    # A listening unrelated socket must remain intact when startup is rejected.
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$dbPort)
    $listener.Server.ExclusiveAddressUse = $true
    $listener.Start()
    try {
        $refused = $false
        try { Boot } catch { $refused = $_.Exception.Message -match 'port|address|socket|Start' }
        if (!$refused) { throw 'Occupied database port was not rejected' }
        $client = [Net.Sockets.TcpClient]::new()
        try { $client.Connect('127.0.0.1',$dbPort) } finally { $client.Dispose() }
    } finally { $listener.Stop() }
    Write-Host 'PASS: unrelated listening socket preserved'
    Boot
    Assert-Stopped
    Start-TestDatabase
    $snapshot = Sql @'
SELECT (SELECT count(*) FROM "Child" WHERE "id"='ci-child' AND "name"='Regression child' AND "stars"=17)
|| ':' || (SELECT count(*) FROM "Task" WHERE "id"='ci-task' AND "starValue"=3)
|| ':' || (SELECT count(*) FROM "Reward" WHERE "id"='ci-reward' AND "starCost"=8)
|| ':' || (SELECT count(*) FROM "TaskAssignment" WHERE "id"='ci-assignment' AND "childId"='ci-child' AND "taskId"='ci-task')
|| ':' || (SELECT count(*) FROM "RewardAssignment" WHERE "id"='ci-reward-assignment' AND "childId"='ci-child' AND "rewardId"='ci-reward');
'@
    if ($snapshot -ne '1:1:1:1:1') { throw 'Synthetic family records were lost or changed' }
    if ((Get-FileHash -LiteralPath $upload).Hash -ne $uploadHash -or (Get-FileHash -LiteralPath $configPath).Hash -ne $configHash) { throw 'Uploads or configuration changed' }
    Write-Host 'PASS: child, task, reward, assignments, configuration and uploads persisted'
    & $ctl -D $db -m fast -w stop
    if ($LASTEXITCODE -ne 0) { throw 'Final test database shutdown failed' }
    Assert-Stopped
} finally {
    [Environment]::SetEnvironmentVariable('PGPASSWORD',$priorPassword,'Process')
    # No PID-based cleanup here; runner disposal handles a failed test.
}

# Reached only if every assertion and the finally block completed successfully.
Write-Host 'PASS: final shutdown and all Windows lifecycle regression assertions'
exit 0
