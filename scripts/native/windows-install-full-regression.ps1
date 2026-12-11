param([Parameter(Mandatory=$true)][string]$Bundle)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$name = "LhvNativeCI$($env:GITHUB_RUN_ID)7"
$target = Join-Path $env:ProgramFiles $name
$data = Join-Path $env:ProgramData $name
$out = Join-Path $env:RUNNER_TEMP "candidate-$name"
if ((Test-Path $target) -or (Test-Path $data) -or (Get-Service $name -ErrorAction SilentlyContinue)) { throw 'Fixture exists' }
try {
    & (Join-Path $PSScriptRoot 'windows-install-build.ps1') -Bundle $Bundle -Output $out -CiFixture
    & (Join-Path $out 'LhvInstall.exe') --integration-test
    if ($LASTEXITCODE -ne 0) { throw "Integrated wizard regression failed (assertion exit code: $LASTEXITCODE)" }
    Write-Host 'PASS: integrated wizard consent, duplicate UI guard, cancellation result and fixed same-executable UAC launch contract'
    $lock = [IO.File]::Open((Join-Path $env:ProgramFiles "$name.install.lock"),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try {
        & (Join-Path $out 'LhvInstall.exe') --install-unsigned
        if ($LASTEXITCODE -ne 11) { throw 'Concurrent installer not refused' }
        if ((Test-Path $target) -or (Test-Path $data) -or (Get-Service $name -ErrorAction SilentlyContinue)) { throw 'Concurrent installer created state' }
    } finally { $lock.Dispose() }
    Write-Host 'PASS: concurrent elevated installation refused without creating installation state'
    $output = & (Join-Path $out 'LhvInstall.exe') --install-unsigned
    $code = $LASTEXITCODE
    $output | Write-Host
    if ($code -ne 0) { throw "Full payload installation failed: $code" }
    $stages = @($output | Where-Object { $_ -match '^INSTALL_STAGE [1-7]$' })
    if (($stages -join ',') -ne ((1..7 | ForEach-Object { "INSTALL_STAGE $_" }) -join ',')) { throw 'Actual installer stage order differs' }
    $journalRoot = Join-Path $env:ProgramFiles "$name-installer-logs"
    $journal = Get-ChildItem -LiteralPath $journalRoot -Filter '*.log' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (!$journal) { throw 'Installer journal missing' }
    $records = @(Get-Content -LiteralPath $journal.FullName)
    $recordStages = @($records | ForEach-Object { if ($_ -match ' stage=([2-7])$') { $Matches[1] } else { throw 'Unexpected journal record' } })
    if (($recordStages -join ',') -ne '2,3,4,5,6,7') { throw 'Installer journal stage records differ' }
    $acl = Get-Acl -LiteralPath $journalRoot
    if (!$acl.AreAccessRulesProtected -or @($acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]) | Where-Object { $_.IdentityReference.Value -notin @('S-1-5-32-544','S-1-5-18') }).Count) { throw 'Installer journal ACL differs' }
    Write-Host 'PASS: real installer stage sequence and protected diagnostic journal verified'
    $svc = Get-CimInstance Win32_Service -Filter "Name='$name'"
    if ($svc.StartName -ne "NT SERVICE\$name" -or $svc.State -ne 'Running' -or $svc.StartMode -ne 'Auto') { throw 'Installed service state differs' }
    if ((Invoke-WebRequest 'http://127.0.0.1:33317/api/health' -TimeoutSec 5).StatusCode -ne 200) { throw 'Installed health failed' }
    if (!(Get-NetTCPConnection -LocalPort 55447 -State Listen -ErrorAction SilentlyContinue)) { throw 'Installed database listener missing' }
    $serviceLog = Join-Path $data 'service.log'
    $monitorDeadline = [DateTime]::UtcNow.AddSeconds(10)
    do {
        $monitorReady = Select-String -LiteralPath $serviceLog -SimpleMatch 'LAN relay policy monitor ready.' -Quiet
        if (!$monitorReady) { Start-Sleep -Milliseconds 200 }
    } while (!$monitorReady -and [DateTime]::UtcNow -lt $monitorDeadline)
    if (!$monitorReady) { throw 'Installed service did not load the protected LAN runtime' }
    Write-Host 'PASS: actual installed service loads the protected LAN policy monitor while fresh listeners stay on loopback'
    & (Join-Path $PSScriptRoot 'windows-lan-settings-regression.ps1') -Name $name
    # Exercise the same HTTP contract used by the six-stage web wizard.
    # Only this CI-only, freshly installed fixture and fixed loopback port are used.
    $base = 'http://127.0.0.1:33317'
    $config = Invoke-RestMethod "$base/api/config" -TimeoutSec 10
    if ($config.isConfigured -ne $false -or $null -ne $config.parentPinLength) { throw 'Fresh fixture unexpectedly configured' }
    $homeResponse = Invoke-WebRequest "$base/" -TimeoutSec 10
    $wizard = Invoke-WebRequest "$base/setup" -TimeoutSec 10
    if ($homeResponse.StatusCode -ne 200 -or $wizard.StatusCode -ne 200 -or $wizard.Content -notmatch 'Little Heroes Village') { throw 'Existing web onboarding page unavailable' }
    Write-Host 'PASS: fresh native configuration and existing web setup page available'
    $proxyTest = Join-Path $PSScriptRoot 'windows-lan-proxy-installed-regression.mjs'
    $proxyModule = Join-Path $target 'windows-lan-proxy.mjs'
    $installedNode = Join-Path $target 'runtime/node.exe'
    & $installedNode $proxyTest $proxyModule 33317 fresh
    if ($LASTEXITCODE -ne 0) { throw 'Fresh installed HTTP relay regression failed' }
    $pin = '864275'
    $payload = @{
        acknowledged = $true
        pin = $pin
        children = @(@{name='CI Junior';dob='2022-05-01'},@{name='CI Explorer';dob='2017-06-01'})
        chores = @(@{title='CI Tidy';icon='star';starValue=3;minAge=0;maxAge=18;subSteps=@('Put toys away','Check floor')})
        rewards = @(1..4 | ForEach-Object { @{title="CI Reward $_";starCost=($_ * 5);monthlyStock=$_} })
    }
    $json = $payload | ConvertTo-Json -Depth 8 -Compress
    foreach ($headers in @(@{'X-Lhv-Native-Lan'='1'},@{'Origin'='http://fixture.invalid'})) {
        $refused = Invoke-WebRequest "$base/api/setup" -Method Post -Headers $headers -ContentType 'application/json' -Body $json -SkipHttpErrorCheck -TimeoutSec 20
        if ($refused.StatusCode -ne 403 -or $refused.Content -notlike '*on the Windows host*') { throw 'Native setup route accepted a remote request' }
    }
    if ((Invoke-RestMethod "$base/api/config" -TimeoutSec 5).isConfigured) { throw 'Refused native request configured the family' }
    Write-Host 'PASS: native setup route refuses relay-origin and foreign-origin submissions without configuring the family'
    $invalid = Invoke-WebRequest "$base/api/setup" -Method Post -ContentType 'application/json' -Body '{}' -SkipHttpErrorCheck -TimeoutSec 20
    if ($invalid.StatusCode -ne 400 -or (Invoke-RestMethod "$base/api/config" -TimeoutSec 10).isConfigured -ne $false) { throw 'Invalid setup changed fresh configuration' }
    # Start both requests before awaiting either: exactly one must commit.
    $client = [System.Net.Http.HttpClient]::new()
    $client.Timeout = [TimeSpan]::FromSeconds(40)
    try {
        $one = $client.PostAsync("$base/api/setup",[System.Net.Http.StringContent]::new($json,[Text.Encoding]::UTF8,'application/json'))
        $two = $client.PostAsync("$base/api/setup",[System.Net.Http.StringContent]::new($json,[Text.Encoding]::UTF8,'application/json'))
        $first = $one.GetAwaiter().GetResult()
        $second = $two.GetAwaiter().GetResult()
        try {
            $codes = @([int]$first.StatusCode,[int]$second.StatusCode) | Sort-Object
            if (($codes -join ',') -notin @('200,403','200,409')) { throw "Concurrent setup results differ: $($codes -join ',')" }
        } finally { $first.Dispose(); $second.Dispose() }
    } finally { $client.Dispose() }
    Write-Host 'PASS: concurrent native onboarding submits commit exactly once'
    function Read-OnboardedFamily {
        $cfg = Invoke-RestMethod "$base/api/config" -TimeoutSec 10
        if ($cfg.isConfigured -ne $true -or $cfg.parentPinLength -ne $pin.Length) { throw 'Configured state or PIN length differs' }
        $anonymous = Invoke-WebRequest "$base/api/parent/children" -SkipHttpErrorCheck -TimeoutSec 10
        if ($anonymous.StatusCode -ne 401) { throw 'Anonymous parent read not refused' }
        $login = Invoke-WebRequest "$base/api/auth/verify-pin" -Method Post -ContentType 'application/json' -Body (@{pin=$pin} | ConvertTo-Json -Compress) -SessionVariable parentSession -TimeoutSec 20
        if ($login.StatusCode -ne 200 -or !(($parentSession.Cookies.GetCookies([uri]$base) | Where-Object Name -eq 'parent_session'))) { throw 'Synthetic parent PIN login failed' }
        $children = @((Invoke-RestMethod "$base/api/parent/children" -WebSession $parentSession -TimeoutSec 10) | ForEach-Object { $_ })
        $chores = @((Invoke-RestMethod "$base/api/parent/tasks" -WebSession $parentSession -TimeoutSec 10) | ForEach-Object { $_ })
        $rewards = @((Invoke-RestMethod "$base/api/parent/rewards" -WebSession $parentSession -TimeoutSec 10) | ForEach-Object { $_ })
        if ($children.Count -ne 2 -or $chores.Count -ne 1 -or $rewards.Count -ne 4) { throw 'Onboarding record counts differ' }
        foreach ($expected in $payload.children) {
            $child = @($children | Where-Object name -eq $expected.name)
            if ($child.Count -ne 1 -or ([DateTime]$child[0].dob).ToString('yyyy-MM-dd') -ne $expected.dob -or $child[0].stars -ne 0) { throw 'Child profile differs' }
        }
        if ($chores[0].title -ne 'CI Tidy' -or $chores[0].starValue -ne 3 -or $chores[0].minAge -ne 0 -or $chores[0].maxAge -ne 18 -or (($chores[0].subSteps | ForEach-Object title) -join ',') -ne 'Put toys away,Check floor') { throw 'Starter chore differs' }
        foreach ($expected in $payload.rewards) {
            $reward = @($rewards | Where-Object title -eq $expected.title)
            if ($reward.Count -ne 1 -or $reward[0].starCost -ne $expected.starCost -or $reward[0].monthlyStock -ne $expected.monthlyStock -or $reward[0].currentStock -ne $expected.monthlyStock) { throw 'Starter reward differs' }
        }
        return (@($children.id) + @($chores.id) + @($rewards.id) | Sort-Object) -join ','
    }
    $before = Read-OnboardedFamily
    $again = Invoke-WebRequest "$base/api/setup" -Method Post -ContentType 'application/json' -Body $json -SkipHttpErrorCheck -TimeoutSec 20
    if ($again.StatusCode -ne 403 -or (Read-OnboardedFamily) -ne $before) { throw 'Existing-family setup refusal or preservation failed' }
    Write-Host 'PASS: parent PIN, children, starter chores and rewards verified; existing family setup refused without duplicates'
    Stop-Service -Name $name
    Start-Service -Name $name
    $deadline = [DateTime]::UtcNow.AddMinutes(4)
    $ready = $false
    do {
        try { $ready = (Invoke-WebRequest 'http://127.0.0.1:33317/api/health' -TimeoutSec 2).StatusCode -eq 200 } catch {}
        if (!$ready) { Start-Sleep -Seconds 1 }
    } while (!$ready -and [DateTime]::UtcNow -lt $deadline)
    if (!$ready) { throw 'Installed restart health failed' }
    if ((Read-OnboardedFamily) -ne $before) { throw 'Onboarding identifiers changed after service restart' }
    $again = Invoke-WebRequest "$base/api/setup" -Method Post -ContentType 'application/json' -Body $json -SkipHttpErrorCheck -TimeoutSec 20
    if ($again.StatusCode -ne 403 -or (Read-OnboardedFamily) -ne $before) { throw 'Restarted family setup protection failed' }
    Write-Host 'PASS: onboarded family, original identifiers, PIN, chores and rewards persist after actual SCM restart'
    & $installedNode $proxyTest $proxyModule 33317 configured
    if ($LASTEXITCODE -ne 0) { throw 'Installed HTTP relay regression failed' }
    & (Join-Path $PSScriptRoot 'windows-lan-consolidated-regression.ps1') -Name $name
    if ((Read-OnboardedFamily) -ne $before) { throw 'LAN regression changed family identifiers' }
    Write-Host 'PASS: actual native bundle compiled, hash-bound, installed, healthy and restarted'
    & (Join-Path $PSScriptRoot 'windows-install-maintenance-regression.ps1') -Name $name -Bundle $Bundle -Candidate $out -Pin $pin -ReadFamily { Read-OnboardedFamily }
} finally {
    if (Get-Service $name -ErrorAction SilentlyContinue) {
        try {
            $lanFirewall = Join-Path $target 'lan-firewall.ps1'
            if (Test-Path -LiteralPath $lanFirewall) {
                . $lanFirewall
                Remove-LhvLanFirewall $name
            }
        } finally {
            Stop-Service -Name $name
            & sc.exe delete $name
            if ($LASTEXITCODE -ne 0) { throw 'Fixture deletion failed' }
        }
    }
    # Keep disposable data and installation for diagnosis; hosted runner expires.
}
