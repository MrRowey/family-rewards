# Run against the real, guarded full-installer fixture. Only Windows network discovery is simulated.
param([Parameter(Mandatory=$true)][ValidatePattern('^LhvNativeCI[0-9]+7$')][string]$Name)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $Name -ne "LhvNativeCI$($env:GITHUB_RUN_ID)7") { throw 'CI fixture required' }
$root = Join-Path $env:ProgramFiles $Name
$settings = Join-Path $root 'lan-settings.ps1'
$file = Join-Path $root 'lan-settings.json'
$lockPath = Join-Path $root 'lan-settings.lock'
$address = '192.168.23.14'
$networkCategory = 'Private'
$assigned = $true
# A hosted runner may also have Up virtual adapters that Firewall cannot
# scope by name. Use an IPv4-connected Windows profile for the rule fixture.
$fixtureProfile = Get-NetConnectionProfile | Where-Object IPv4Connectivity -in @('Internet','LocalNetwork','Subnet') |
    Sort-Object { if ($_.IPv4Connectivity -eq 'Internet') { 0 } else { 1 } } | Select-Object -First 1
if (!$fixtureProfile -or !$fixtureProfile.InterfaceAlias) { throw 'An IPv4-connected fixture interface is required' }
$interfaceAlias = [string]$fixtureProfile.InterfaceAlias
Write-Host "Windows Firewall fixture interface: $interfaceAlias"
$allowName = "$Name-LanPrivateAllow"
$blockName = "$Name-LanNonPrivateBlock"

function Get-NetIPAddress([string]$AddressFamily,[string]$IPAddress) {
    if ($AddressFamily -ne 'IPv4') { throw 'Unexpected address family lookup' }
    if ($assigned -and $IPAddress -eq $address) {
        [pscustomobject]@{ AddressState='Preferred'; SkipAsSource=$false; InterfaceIndex=42; PrefixLength=24; InterfaceAlias=$interfaceAlias }
    }
}
function Get-NetConnectionProfile([int]$InterfaceIndex) {
    if ($InterfaceIndex -ne 42) { throw 'Unexpected interface lookup' }
    [pscustomobject]@{ NetworkCategory=$networkCategory }
}
function Assert-State($State,[bool]$Requested) {
    if ($State.Version -ne 1 -or $State.Requested -isnot [bool] -or $State.Requested -ne $Requested -or $State.Effective -cne $false) {
        throw 'Unexpected requested or effective LAN status'
    }
    if ($Requested) {
        if ($State.Address -cne $address -or $State.PrefixLength -ne 24 -or $State.InterfaceIndex -ne 42) { throw 'Selected LAN scope was not persisted' }
    } elseif ($null -ne $State.Address -or $null -ne $State.PrefixLength -or $null -ne $State.InterfaceIndex) {
        throw 'Disabled LAN settings retained a selected scope'
    }
}
function Assert-Refused([scriptblock]$Attempt,[string]$Reason) {
    try { $null = & $Attempt } catch {
        if ($_.Exception.Message -notlike "*$Reason*") { throw }
        return
    }
    throw "LAN settings accepted a request that should fail: $Reason"
}
function Assert-Loopback {
    foreach ($port in @(33317,55447)) {
        $listeners = @(Get-NetTCPConnection -LocalPort $port -State Listen)
        if ($listeners.Count -lt 1 -or @($listeners | Where-Object LocalAddress -ne '127.0.0.1').Count) {
            throw "Fixture port $port is not loopback-only"
        }
    }
}
function Assert-NoFixtureFirewallRules {
    if (Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Name -in @($allowName,$blockName)) {
        throw 'Unexpected Windows Firewall rules for disabled fixture'
    }
}

if ((Test-Path -LiteralPath $file) -or (Test-Path -LiteralPath $lockPath)) { throw 'Fresh installer created LAN settings state' }
Assert-NoFixtureFirewallRules
Assert-State (& $settings -Name $Name -Action Status) $false
Assert-Refused { & $settings -Name $Name -Action Enable -Address $address } 'acknowledgement and address required'
Assert-Refused { & $settings -Name $Name -Action Enable -AcknowledgePrivateHttp } 'acknowledgement and address required'
Assert-Refused { & $settings -Name $Name -Action Status -Address $address } 'apply only to Enable'
Assert-Refused { & $settings -Name $Name -Action Disable -AcknowledgePrivateHttp } 'apply only to Enable'
if (Test-Path -LiteralPath $file) { throw 'Read or refused operation wrote settings' }
Assert-Loopback
Write-Host 'PASS: installed LAN preference defaults to disabled and requires explicit address and HTTP acknowledgement'

Assert-State (& $settings -Name $Name -Action Enable -Address $address -AcknowledgePrivateHttp) $true
Assert-State (& $settings -Name $Name -Action Status) $true
$installedAllow = Get-NetFirewallRule -PolicyStore ActiveStore -Name $allowName
$installedBlock = Get-NetFirewallRule -PolicyStore ActiveStore -Name $blockName
if ($installedAllow.Profile -ne 'Private' -or $installedAllow.Action -ne 'Allow' -or
    $installedBlock.Profile -notin @('Domain, Public','Domain,Public','Public, Domain','Public,Domain') -or $installedBlock.Action -ne 'Block') {
    throw 'Installed firewall profile or action differs from the fixture policy'
}
foreach ($rule in @($installedAllow,$installedBlock)) {
    $installedPorts = $rule | Get-NetFirewallPortFilter
    $installedAddresses = $rule | Get-NetFirewallAddressFilter
    $installedProgram = $rule | Get-NetFirewallApplicationFilter
    $installedInterface = $rule | Get-NetFirewallInterfaceFilter
    if ($rule.Direction -ne 'Inbound' -or $rule.EdgeTraversalPolicy -ne 'Block' -or
        ($installedPorts.LocalPort -join ',') -ne '33317' -or $installedPorts.Protocol -notin @('TCP','6') -or
        ($installedAddresses.LocalAddress -join ',') -notin @($address,"$address/32","$address/255.255.255.255") -or
        ($installedAddresses.RemoteAddress -join ',') -notin @('192.168.23.0/24','192.168.23.0/255.255.255.0') -or
        $installedProgram.Program -ne (Join-Path $root 'runtime\node.exe') -or ($installedInterface.InterfaceAlias -join ',') -ne $interfaceAlias) {
        throw 'Installed firewall filters differ from the fixture policy'
    }
}
Write-Host 'PASS: opt-in installs scoped Private allow and Public and Domain block rules with interface, address, subnet, program and app port filters'
Assert-Loopback
$enabledHash = (Get-FileHash -LiteralPath $file).Hash
foreach ($networkCategory in @('Public','DomainAuthenticated')) {
    Assert-Refused { & $settings -Name $Name -Action Enable -Address $address -AcknowledgePrivateHttp } 'Private network profile required'
}
$networkCategory = 'Private'
$assigned = $false
Assert-Refused { & $settings -Name $Name -Action Enable -Address $address -AcknowledgePrivateHttp } 'one assigned, preferred IPv4 address'
$assigned = $true
$lock = [IO.File]::Open($lockPath,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    Assert-Refused { & $settings -Name $Name -Action Disable } 'being used by another process'
} finally { $lock.Dispose() }
if ((Get-FileHash -LiteralPath $file).Hash -ne $enabledHash) { throw 'Refused operation changed the enabled preference' }
Write-Host 'PASS: installed LAN preference validates selected network and refuses concurrent changes without modifying saved settings'

$acl = Get-Acl -LiteralPath $file
$untrustedAcl = Get-Acl -LiteralPath $file
$users = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
$untrustedAcl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($users,'ReadData','Allow'))
Set-Acl -LiteralPath $file -AclObject $untrustedAcl
try {
    Assert-Refused { & $settings -Name $Name -Action Status } 'Untrusted LAN settings ACL'
    Assert-Refused { & $settings -Name $Name -Action Disable } 'Untrusted LAN settings ACL'
} finally { Set-Acl -LiteralPath $file -AclObject $acl }
if ((Get-FileHash -LiteralPath $file).Hash -ne $enabledHash) { throw 'ACL refusal changed saved settings' }
[IO.File]::WriteAllText($file,'{"Version":1,"Requested":"true","Address":null,"PrefixLength":null,"InterfaceIndex":null}')
Assert-Refused { & $settings -Name $Name -Action Status } 'Invalid LAN settings'
foreach ($invalid in @(
    '{"Version":"1","Requested":false,"Address":null,"PrefixLength":null,"InterfaceIndex":null}',
    '{"Version":1,"Requested":true,"Address":"192.168.23.14","PrefixLength":"24","InterfaceIndex":42}',
    '{"Version":1,"Requested":true,"Address":"192.168.23.14","PrefixLength":24.5,"InterfaceIndex":42}',
    '{"Version":1,"Requested":true,"Address":"192.168.23.14","PrefixLength":24,"InterfaceIndex":2147483648}'
)) {
    [IO.File]::WriteAllText($file,$invalid)
    Assert-Refused { & $settings -Name $Name -Action Status } 'Invalid '
}
Write-Host 'PASS: installed LAN preference rejects an untrusted ACL and malformed stored values'

for ($transition=0; $transition -lt 2; $transition++) {
    Assert-State (& $settings -Name $Name -Action Disable) $false
    Assert-State (& $settings -Name $Name -Action Status) $false
    Assert-State (& $settings -Name $Name -Action Enable -Address $address -AcknowledgePrivateHttp) $true
    Assert-State (& $settings -Name $Name -Action Status) $true
}
Assert-State (& $settings -Name $Name -Action Disable) $false
Assert-State (& $settings -Name $Name -Action Status) $false
Assert-NoFixtureFirewallRules
Write-Host 'PASS: disable removes both scoped firewall rules and a fresh installation creates neither'
$foreignGroup = "$Name collision test"
New-NetFirewallRule -PolicyStore PersistentStore -Name $allowName -DisplayName "$Name disabled collision fixture" -Group $foreignGroup -Enabled False -Direction Inbound -Action Block -Profile Private -Protocol TCP -LocalPort 33317 -LocalAddress $address -RemoteAddress '192.168.23.0/24' -InterfaceAlias $interfaceAlias | Out-Null
try {
    Assert-Refused { & $settings -Name $Name -Action Enable -Address $address -AcknowledgePrivateHttp } 'rule name is already in use'
    $foreign = Get-NetFirewallRule -PolicyStore PersistentStore -Name $allowName
    if ($foreign.Group -cne $foreignGroup -or $foreign.Enabled -ne 'False') { throw 'Unrelated fixture rule changed' }
    Assert-State (& $settings -Name $Name -Action Status) $false
} finally { Remove-NetFirewallRule -PolicyStore PersistentStore -Name $allowName }
Assert-NoFixtureFirewallRules
Write-Host 'PASS: a colliding foreign firewall rule is preserved and opt-in stays disabled'
if (Get-ChildItem -LiteralPath $root -Filter 'lan-settings-*.tmp') { throw 'Temporary LAN settings remained after update' }
Assert-Loopback
Write-Host 'PASS: installed LAN preference persists repeated enable and disable transitions while app and database stay on loopback'
