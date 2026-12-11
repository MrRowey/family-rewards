param([Parameter(Mandatory=$true)][ValidateSet('Prepare','Remove')][string]$Action)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or
    $env:GITHUB_RUN_ID -notmatch '^[0-9]+$' -or !$env:RUNNER_TEMP) { throw 'Disposable hosted Windows CI only' }
$fixture = Join-Path $env:RUNNER_TEMP "lhv-lan-network-$($env:GITHUB_RUN_ID).json"

if ($Action -eq 'Remove') {
    if (!(Test-Path -LiteralPath $fixture)) { return }
    $saved = Get-Content -LiteralPath $fixture -Raw | ConvertFrom-Json
    if ($saved.Device -notmatch '^ROOT\\(?:NET|\*MSLOOP)\\[0-9A-F]{4}$') { throw 'Unexpected fixture device identity' }
    & pnputil.exe /remove-device $saved.Device
    if ($LASTEXITCODE -ne 0) { throw 'Failed to remove the isolated LAN device' }
    Remove-Item -LiteralPath $fixture
    return
}

if (Test-Path -LiteralPath $fixture) { throw 'LAN network fixture already exists' }
if (Get-PnpDevice -Class Net | Where-Object FriendlyName -like '*KM-TEST Loopback Adapter*') {
    throw 'Existing KM-TEST device found before fixture creation'
}
if (Get-NetIPAddress -AddressFamily IPv4 | Where-Object IPAddress -like '192.168.254.*') { throw 'LAN fixture address range is in use' }
$inf = Join-Path $env:WINDIR 'INF\netloop.inf'
if (!(Test-Path -LiteralPath $inf)) { throw 'Windows inbox loopback driver is unavailable' }
Add-Type -Path (Join-Path $PSScriptRoot 'windows-lan-fixture-device.cs')
$device = [LhvLanFixtureDevice]::Create($inf)
if ($device -notmatch '^ROOT\\(?:NET|\*MSLOOP)\\[0-9A-F]{4}$') { throw 'Unexpected new fixture device identity' }
@{ Device=$device } | ConvertTo-Json -Compress | Set-Content -LiteralPath $fixture
$deadline = [DateTime]::UtcNow.AddSeconds(40)
do {
    $adapter = @(Get-CimInstance Win32_NetworkAdapter | Where-Object PNPDeviceID -eq $device)
    if ($adapter.Count -eq 1 -and $adapter[0].InterfaceIndex -gt 0 -and $adapter[0].NetEnabled) { break }
    Start-Sleep -Milliseconds 500
} while ([DateTime]::UtcNow -lt $deadline)
if ($adapter.Count -ne 1 -or !$adapter[0].NetEnabled -or $adapter[0].InterfaceIndex -le 0) { throw 'Isolated LAN adapter did not start' }
$index = $adapter[0].InterfaceIndex
$address = '192.168.254.97'
New-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4 -IPAddress $address -PrefixLength 30 | Out-Null
New-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4 -IPAddress '192.168.254.98' -PrefixLength 30 -SkipAsSource $true | Out-Null
$deadline = [DateTime]::UtcNow.AddSeconds(45)
do {
    $profile = @(Get-NetConnectionProfile -InterfaceIndex $index -ErrorAction SilentlyContinue)
    $ip = Get-NetIPAddress -InterfaceIndex $index -IPAddress $address -ErrorAction SilentlyContinue
    if ($profile.Count -eq 1 -and $ip.AddressState -eq 'Preferred') { break }
    Start-Sleep -Milliseconds 500
} while ([DateTime]::UtcNow -lt $deadline)
if ($profile.Count -ne 1 -or $ip.AddressState -ne 'Preferred') { throw 'Isolated adapter did not get a Windows connection profile and preferred IPv4 address' }
Set-NetConnectionProfile -InterfaceIndex $index -NetworkCategory Private
if ((Get-NetConnectionProfile -InterfaceIndex $index).NetworkCategory -ne 'Private') { throw 'Isolated LAN profile is not Private' }
@{ Device=$device; InterfaceIndex=$index; Address=$address; Peer='192.168.254.98' } |
    ConvertTo-Json -Compress | Set-Content -LiteralPath $fixture
Write-Host 'PASS: disposable Windows LAN adapter has a real Private profile and isolated IPv4 addresses'
