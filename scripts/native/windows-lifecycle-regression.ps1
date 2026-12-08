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
    if ($LASTEXITCODE -ne 3) { throw 'Database did not stop cleanly' }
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
    # A PID belonging to the CI PowerShell process must never be adopted or killed.
    # The cluster is stopped, so only a synthetic PID file is created.
    $fake = @("$PID",$db,"$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())","$dbPort",'','127.0.0.1','','ready')
    [IO.File]::WriteAllLines($pidFile,[string[]]$fake)
    $fakeHash = (Get-FileHash -LiteralPath $pidFile).Hash
    $rejected = $false
    try { Boot } catch {
        $rejected = $_.Exception.Message -match 'Database executable does not belong|Command failed:'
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
