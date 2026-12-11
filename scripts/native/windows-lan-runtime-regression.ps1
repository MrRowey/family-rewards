$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-lan-policy.ps1')
. (Join-Path $PSScriptRoot 'windows-lan-runtime.ps1')

$address = '192.168.23.14'
$assigned = $true
$category = 'Private'
$index = 42
$prefix = 24
$firewallValid = $true
$starts = [Collections.Generic.List[string]]::new()
$stops = [Collections.Generic.List[string]]::new()

function Get-NetIPAddress($AddressFamily,$IPAddress) {
    if ($assigned -and $AddressFamily -eq 'IPv4' -and $IPAddress -eq $address) {
        [pscustomobject]@{ AddressState='Preferred'; SkipAsSource=$false; InterfaceIndex=$index; PrefixLength=$prefix; InterfaceAlias='Fixture' }
    }
}
function Get-NetConnectionProfile($InterfaceIndex) {
    if ($InterfaceIndex -eq $index) { [pscustomobject]@{ NetworkCategory=$category } }
}
function Assert-LhvLanFirewall {
    if (!$firewallValid) { throw 'Simulated missing firewall scope' }
}
function Assert-PlainPath { param($Path,[switch]$AllowMissing,[switch]$File) }
function Assert-ServicePathAcl { param($Path,[switch]$ReadOnlyService) }
function Start-LhvLanRelay($Scope) {
    $starts.Add($Scope.Address)
    [pscustomobject]@{ HasExited=$false; StandardInput=[IO.StringWriter]::new() }
}
function Stop-LhvLanRelay($Relay) {
    if ($Relay.Process) {
        $stops.Add($Relay.ScopeKey)
        $Relay.Process.StandardInput.Dispose()
        $Relay.Process = $null
        $Relay.ScopeKey = $null
    }
}

$root = Join-Path ([IO.Path]::GetTempPath()) ('lhv-lan-runtime-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
$file = Join-Path $root 'lan-settings.json'
$relay = [pscustomobject]@{ Process=$null; ScopeKey=$null; NextPoll=[DateTime]::MinValue; Suspended=$false }
function Update-Fixture {
    $relay.NextPoll = [DateTime]::MinValue
    Update-LhvLanRelay $relay 'LhvNativeCI1' $root 'fixture-node.exe' 33317 $null
}
function Assert-Fixture([bool]$Active,[int]$Starts,[int]$Stops) {
    if (($null -ne $relay.Process) -ne $Active -or $script:starts.Count -ne $Starts -or $script:stops.Count -ne $Stops) {
        throw 'Unexpected LAN relay state after simulated network change'
    }
}
try {
    Update-Fixture
    Assert-Fixture $false 0 0
    [IO.File]::WriteAllText($file,'{"Version":1,"Requested":true,"Address":"192.168.23.14","PrefixLength":24,"InterfaceIndex":42}')
    Update-Fixture
    Assert-Fixture $true 1 0
    Update-Fixture
    if (!$relay.Process.StandardInput.ToString().Contains('continue')) { throw 'Lease was not renewed for the selected scope' }
    $category = 'Public'
    Update-Fixture
    Assert-Fixture $false 1 1
    $category = 'DomainAuthenticated'
    Update-Fixture
    Assert-Fixture $false 1 1
    $category = 'Private'
    $index = 43
    Update-Fixture
    Assert-Fixture $false 1 1
    $index = 42
    $prefix = 25
    Update-Fixture
    Assert-Fixture $false 1 1
    $prefix = 24
    $assigned = $false
    Update-Fixture
    Assert-Fixture $false 1 1
    $assigned = $true
    Update-Fixture
    Assert-Fixture $true 2 1
    $firewallValid = $false
    Update-Fixture
    Assert-Fixture $false 2 2
    $firewallValid = $true
    Update-Fixture
    Assert-Fixture $true 3 2
    [IO.File]::WriteAllText($file,'{"Version":1,"Requested":false,"Address":null,"PrefixLength":null,"InterfaceIndex":null}')
    Update-Fixture
    Assert-Fixture $false 3 3
    Write-Host 'PASS: LAN service withdraws its lease on profile, interface, subnet, address, firewall and administrator changes'
} finally {
    Stop-LhvLanRelay $relay
    [IO.File]::Delete($file)
    [IO.Directory]::Delete($root)
}
