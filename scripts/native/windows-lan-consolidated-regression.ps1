param([Parameter(Mandatory=$true)][ValidatePattern('^LhvNativeCI[0-9]+7$')][string]$Name)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or
    $env:GITHUB_RUN_ID -notmatch '^[0-9]+$' -or $Name -ne "LhvNativeCI$($env:GITHUB_RUN_ID)7") { throw 'Disposable hosted Windows CI only' }
$fixture = Get-Content -LiteralPath (Join-Path $env:RUNNER_TEMP "lhv-lan-network-$($env:GITHUB_RUN_ID).json") -Raw | ConvertFrom-Json
$address = $fixture.Address
$index = $fixture.InterfaceIndex
if ($address -ne '192.168.254.97' -or $fixture.Peer -ne '192.168.254.98' -or $index -le 0 -or
    !(Get-CimInstance Win32_NetworkAdapter | Where-Object { $_.PNPDeviceID -eq $fixture.Device -and $_.InterfaceIndex -eq $index })) {
    throw 'Expected isolated LAN fixture device and addresses not found'
}
$settings = Join-Path (Join-Path $env:ProgramFiles $Name) 'lan-settings.ps1'
$localHealth = 'http://127.0.0.1:33317/api/health'
$lanHost = "http://${address}:33317"

function Assert-Listeners([bool]$Lan) {
    $expected = if ($Lan) { '127.0.0.1,192.168.254.97' } else { '127.0.0.1' }
    $deadline = [DateTime]::UtcNow.AddSeconds(40)
    do {
        $actual = ((Get-NetTCPConnection -LocalPort 33317 -State Listen -ErrorAction SilentlyContinue).LocalAddress | Sort-Object) -join ','
        if ($actual -eq $expected) { break }
        Start-Sleep -Milliseconds 400
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($actual -ne $expected) {
        Get-Content -LiteralPath (Join-Path (Join-Path $env:ProgramData $Name) 'service.log') -Tail 35 | Write-Host
        throw "Listener scope differs. Expected $expected, observed $actual"
    }
    $database = @(Get-NetTCPConnection -LocalPort 55447 -State Listen)
    if (!$database.Count -or @($database | Where-Object LocalAddress -ne '127.0.0.1').Count) { throw 'PostgreSQL escaped IPv4 loopback' }
    if ((Invoke-WebRequest $localHealth -NoProxy -TimeoutSec 5).StatusCode -ne 200) { throw 'Loopback application availability failed' }
}

function Assert-PeerHealth {
    $result = & curl.exe --interface $fixture.Peer --noproxy '*' --fail --silent --show-error --max-time 8 "$lanHost/api/health"
    if ($LASTEXITCODE -ne 0 -or ($result | ConvertFrom-Json).status -ne 'ok') { throw 'Scoped peer request failed' }
}

try {
    Assert-Listeners $false
    $null = & $settings -Name $Name -Action Enable -Address $address -AcknowledgePrivateHttp
    Assert-Listeners $true
    Assert-PeerHealth
    if (!(& $settings -Name $Name -Action Status).Effective) { throw 'Live private LAN listener was not reported as effective' }
    $statusCode = & curl.exe --interface $fixture.Peer --noproxy '*' --silent --show-error --max-time 8 --output NUL --write-out '%{http_code}' --request POST "$lanHost/api/setup"
    if ($LASTEXITCODE -ne 0 -or $statusCode -ne '403') { throw 'The installed LAN listener did not protect onboarding' }
    Write-Host 'PASS: real private IPv4 opt-in serves a same-subnet source, keeps PostgreSQL local and refuses LAN onboarding'

    Set-NetConnectionProfile -InterfaceIndex $index -NetworkCategory Public
    if ((Get-NetConnectionProfile -InterfaceIndex $index).NetworkCategory -ne 'Public') { throw 'LAN fixture did not enter Public profile' }
    Assert-Listeners $false
    $status = & $settings -Name $Name -Action Status
    if (!$status.Requested -or $status.Effective) { throw 'Public network was reported as effective' }
    Set-NetConnectionProfile -InterfaceIndex $index -NetworkCategory Private
    Assert-Listeners $true
    Assert-PeerHealth
    Write-Host 'PASS: real Public profile withdraws the LAN listener and the original Private profile restores it'

    Remove-NetIPAddress -InterfaceIndex $index -IPAddress $address -Confirm:$false
    Assert-Listeners $false
    $status = & $settings -Name $Name -Action Status
    if (!$status.Requested -or $status.Effective) { throw 'Unassigned LAN address was reported as effective' }
    New-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4 -IPAddress $address -PrefixLength 30 | Out-Null
    Assert-Listeners $true
    Assert-PeerHealth
    $null = & $settings -Name $Name -Action Disable
    Assert-Listeners $false
    $status = & $settings -Name $Name -Action Status
    if ($status.Requested -or $status.Effective) { throw 'Administrator disable did not close LAN access' }
    Write-Host 'PASS: real address removal and administrator disable close only the LAN listener and preserve loopback service'
} finally {
    $null = & $settings -Name $Name -Action Disable
}
