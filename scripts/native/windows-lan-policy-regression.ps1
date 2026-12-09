$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-lan-policy.ps1')
foreach ($case in @(
    @{Address='192.168.1.55';Prefix=24;Subnet='192.168.1.0/24'},
    @{Address='10.34.19.100';Prefix=20;Subnet='10.34.16.0/20'},
    @{Address='172.31.4.5';Prefix=12;Subnet='172.16.0.0/12'},
    @{Address='192.168.2.5';Prefix=30;Subnet='192.168.2.4/30'}
)) {
    $scope = Get-LhvLanScope -Address $case.Address -PrefixLength $case.Prefix -NetworkCategory Private
    if ($scope.Address -cne $case.Address -or $scope.RemoteSubnet -cne $case.Subnet -or $scope.Profile -cne 'Private') { throw 'Private subnet calculation differs' }
}
foreach ($case in @(
    @{Address='192.168.1.55';Prefix=24;Category='Public'},
    @{Address='192.168.1.55';Prefix=24;Category='DomainAuthenticated'},
    @{Address='192.168.1.55';Prefix=24;Category='Unknown'},
    @{Address='192.168.1.55';Prefix=15;Category='Private'},
    @{Address='192.168.1.55';Prefix=31;Category='Private'},
    @{Address='10.1.2.3';Prefix=7;Category='Private'},
    @{Address='172.16.1.1';Prefix=11;Category='Private'},
    @{Address='192.168.1.0';Prefix=24;Category='Private'},
    @{Address='192.168.1.255';Prefix=24;Category='Private'},
    @{Address='127.0.0.1';Prefix=8;Category='Private'},
    @{Address='0.0.0.0';Prefix=24;Category='Private'},
    @{Address='8.8.8.8';Prefix=24;Category='Private'},
    @{Address='172.32.0.1';Prefix=24;Category='Private'},
    @{Address='169.254.1.2';Prefix=24;Category='Private'},
    @{Address='100.64.1.2';Prefix=24;Category='Private'},
    @{Address='::1';Prefix=24;Category='Private'},
    @{Address='192.168.1.999';Prefix=24;Category='Private'},
    @{Address='192.168.001.5';Prefix=24;Category='Private'}
)) {
    $rejected = $false
    try { $null = Get-LhvLanScope -Address $case.Address -PrefixLength $case.Prefix -NetworkCategory $case.Category } catch { $rejected = $true }
    if (!$rejected) { throw "Unsafe LAN scope accepted: $($case.Address)/$($case.Prefix) $($case.Category)" }
}
Write-Host 'PASS: private IPv4 subnet calculation and unsafe network/profile refusal; no firewall or listener changes'
