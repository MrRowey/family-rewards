param([Parameter(Mandatory=$true)][string]$Name,
      [Parameter(Mandatory=$true)][string]$Bundle,
      [Parameter(Mandatory=$true)][string]$Candidate,
      [Parameter(Mandatory=$true)][string]$Pin,
      [Parameter(Mandatory=$true)][scriptblock]$ReadFamily)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$' -or
    $Name -ne "LhvNativeCI$($env:GITHUB_RUN_ID)7") { throw 'CI fixture required' }
$target = Join-Path $env:ProgramFiles $Name
$data = Join-Path $env:ProgramData $Name
$programRecovery = Join-Path $env:ProgramFiles "$Name-maintenance"
$dataRecovery = Join-Path $env:ProgramData "$Name-maintenance"
$installExe = Join-Path $Candidate 'LhvInstall.exe'
$testRoot = Join-Path $env:RUNNER_TEMP "maintenance-$Name"
[void](New-Item -ItemType Directory -Path $testRoot)
$base = 'http://127.0.0.1:33317'
$expectedFamily = & $ReadFamily
$null = Invoke-WebRequest "$base/api/auth/verify-pin" -Method Post -ContentType 'application/json' -Body (@{pin=$Pin} | ConvertTo-Json -Compress) -SessionVariable originalSession -TimeoutSec 10
$settings = Join-Path $target 'lan-settings.json'
$expectedSettings = (Get-FileHash -LiteralPath $settings).Hash
$image = Join-Path $testRoot 'fixture.png'
[IO.File]::WriteAllBytes($image,[Convert]::FromBase64String('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jGxkAAAAASUVORK5CYII='))
$expectedUpload = (Get-FileHash -LiteralPath $image).Hash
$handler = [Net.Http.HttpClientHandler]::new()
$handler.CookieContainer = $originalSession.Cookies
$client = [Net.Http.HttpClient]::new($handler)
$form = [Net.Http.MultipartFormDataContent]::new()
try {
    $client.Timeout = [TimeSpan]::FromSeconds(10)
    $part = [Net.Http.ByteArrayContent]::new([IO.File]::ReadAllBytes($image))
    $part.Headers.ContentType = [Net.Http.Headers.MediaTypeHeaderValue]::new('image/png')
    $form.Add($part,'file','fixture.png')
    $response = $client.PostAsync("$base/api/upload",$form).GetAwaiter().GetResult()
    try {
        if (!$response.IsSuccessStatusCode) { throw "Synthetic upload failed ($($response.StatusCode))" }
        $upload = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
    } finally { $response.Dispose() }
} finally { $form.Dispose(); $client.Dispose() }
if ($upload.imageUrl -notmatch '^/api/uploads/[a-f0-9]{32}\.png$') { throw 'Synthetic upload was not created' }

function Assert-Family {
    if ((& $ReadFamily) -ne $expectedFamily) { throw 'Original family records changed during maintenance' }
    $children = @(Invoke-RestMethod "$base/api/parent/children" -WebSession $originalSession -TimeoutSec 10)
    if (!$children.Count) { throw 'Parent session signed before maintenance stopped working' }
    $download = Join-Path $testRoot 'download.png'
    Invoke-WebRequest "$base$($upload.imageUrl)" -OutFile $download -TimeoutSec 10
    if ((Get-FileHash -LiteralPath $download).Hash -ne $expectedUpload) { throw 'Synthetic upload bytes changed during maintenance' }
    if ((Get-FileHash -LiteralPath $settings).Hash -ne $expectedSettings) { throw 'Administrator LAN preference changed during maintenance' }
}

function Invoke-Maintenance([string]$Executable,[string]$Action,[int]$ExpectedExit) {
    $output = & $Executable $Action 2>&1
    $code = $LASTEXITCODE
    $output | Write-Host
    if ($code -ne $ExpectedExit) {
        foreach ($log in @(Get-ChildItem -LiteralPath $dataRecovery -Filter 'copy.log' -Recurse -ErrorAction SilentlyContinue)) {
            Get-Content -LiteralPath $log.FullName -Tail 15 | Write-Host
        }
        throw "Unexpected native maintenance result for $Action ($code, expected $ExpectedExit)"
    }
}

Invoke-Maintenance $installExe '--upgrade-unsigned' 0
Assert-Family
if (!(Get-ChildItem -LiteralPath $programRecovery -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'old-bundle') }) -or
    !(Get-ChildItem -LiteralPath $dataRecovery -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'old-data') })) {
    throw 'Upgrade did not retain its original bundle and data'
}
Write-Host 'PASS: actual native upgrade retains the original bundle, session, family records, uploaded bytes and LAN preference'

# A hash-bound replacement with a genuine launcher startup failure.
$brokenBundle = Join-Path $testRoot 'broken-bundle'
foreach ($relative in @('runtime','postgres/bin','app')) {
    [void](New-Item -ItemType Directory -Path (Join-Path $brokenBundle $relative) -Force)
}
foreach ($relative in @('install-service.ps1','LhvService.exe','runtime/node.exe','postgres/bin/postgres.exe')) {
    Copy-Item -LiteralPath (Join-Path $Bundle $relative) -Destination (Join-Path $brokenBundle $relative)
}
Set-Content -LiteralPath (Join-Path $brokenBundle 'run.ps1') -Value 'throw "Intentional upgrade startup failure in isolated CI fixture"'
Set-Content -LiteralPath (Join-Path $brokenBundle 'app/server.js') -Value 'throw new Error("Isolated negative upgrade fixture")'
$brokenCandidate = Join-Path $testRoot 'broken-candidate'
& (Join-Path $PSScriptRoot 'windows-install-build.ps1') -Bundle $brokenBundle -Output $brokenCandidate -CiFixture
Invoke-Maintenance (Join-Path $brokenCandidate 'LhvInstall.exe') '--upgrade-unsigned' 16
Assert-Family
if (Test-Path -LiteralPath (Join-Path $programRecovery 'active')) { throw 'Successful automatic rollback left an active transaction' }
Write-Host 'PASS: failed native service startup restores the original program and unchanged family data'

# Simulate interruption after parking both live roots, with no replacement started.
$id = [Guid]::NewGuid().ToString('N')
$codeTransaction = Join-Path $programRecovery $id
$dataTransaction = Join-Path $dataRecovery $id
[void](New-Item -ItemType Directory -Path $codeTransaction)
[void](New-Item -ItemType Directory -Path $dataTransaction)
Set-Content -LiteralPath (Join-Path $programRecovery 'active') -Value $id -Encoding ascii -NoNewline
$service = Get-CimInstance Win32_Service -Filter "Name='$Name'"
$ownedHost = [Diagnostics.Process]::GetProcessById([int]$service.ProcessId)
try {
    [void]$ownedHost.Handle
    Set-Service -Name $Name -StartupType Disabled
    Stop-Service -Name $Name
    if (!$ownedHost.WaitForExit(15000)) { throw 'Isolated service host still holds the program directory' }
} finally { $ownedHost.Dispose() }
function Move-FixtureRoot([string]$Source,[string]$Destination) {
    for ($retry=0; ; $retry++) {
        try { [IO.Directory]::Move($Source,$Destination); return } catch {
            if ($retry -eq 20 -or !(Test-Path -LiteralPath $Source) -or (Test-Path -LiteralPath $Destination)) { throw }
        }
        Start-Sleep -Milliseconds 250
    }
}
Move-FixtureRoot $target (Join-Path $codeTransaction 'old-bundle')
Move-FixtureRoot $data (Join-Path $dataTransaction 'old-data')
Invoke-Maintenance $installExe '--recover-unsigned' 0
Assert-Family
if (Test-Path -LiteralPath (Join-Path $programRecovery 'active')) { throw 'Explicit recovery left an active transaction' }
Write-Host 'PASS: explicit native recovery restores both parked roots after a simulated interrupted upgrade'

function Read-FixtureDataHashes([string]$SnapshotName) {
    $dest = Join-Path $testRoot $SnapshotName
    $source = Join-Path $data 'data'
    # Robocopy returns 1 when it successfully copies files. Read its own exit
    # code without leaking it through LASTEXITCODE to the Actions step wrapper.
    $info = [Diagnostics.ProcessStartInfo]::new((Join-Path $env:WINDIR 'System32\robocopy.exe'))
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    foreach ($argument in @($source,$dest,'/B','/E','/COPY:DAT','/DCOPY:DAT','/SL','/SJ','/R:0','/W:0','/NFL','/NDL','/NJH','/NJS','/NP')) {
        $info.ArgumentList.Add($argument)
    }
    $copy = [Diagnostics.Process]::Start($info)
    try {
        if (!$copy.WaitForExit(60000)) { $copy.Kill(); throw 'Synthetic data hash snapshot timed out' }
        if ($copy.ExitCode -notin @(0,1)) { throw "Could not read synthetic private data in backup mode ($($copy.ExitCode))" }
    } finally { $copy.Dispose() }
    $files = @(Get-ChildItem -LiteralPath $dest -File -Recurse -Force)
    if (!$files.Count -or !(Test-Path -LiteralPath (Join-Path $dest 'poc-config.json')) -or
        !(Test-Path -LiteralPath (Join-Path $dest 'database/PG_VERSION'))) { throw 'Synthetic database, credential or upload snapshot is missing' }
    return ($files | Sort-Object FullName | ForEach-Object {
        "$($_.FullName.Substring($dest.Length)) $((Get-FileHash -LiteralPath $_.FullName).Hash)"
    }) -join "\n"
}

Stop-Service -Name $Name
$beforeUninstall = Read-FixtureDataHashes 'before-uninstall'
Invoke-Maintenance $installExe '--uninstall-preserve-data' 0
if ((Get-Service $Name -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $target)) { throw 'Native program or SCM registration remained after uninstall' }
if ((Read-FixtureDataHashes 'after-uninstall') -cne $beforeUninstall) { throw 'Uninstall changed private credentials, database files or uploads' }
Write-Host 'PASS: actual uninstall removes the SCM registration and program while preserving all private data hashes'
