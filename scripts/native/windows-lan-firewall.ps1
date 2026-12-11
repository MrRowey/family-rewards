# Windows Firewall rules managed by the installed administrator command.
$LhvLanFirewallGroup = 'Little Heroes Village native LAN'

function Get-LhvLanFirewallNames([string]$InstallName) {
    "$InstallName-LanPrivateAllow"
    "$InstallName-LanNonPrivateBlock"
}

function Remove-LhvLanFirewall([string]$InstallName) {
    $names = Get-LhvLanFirewallNames $InstallName
    $rules = @(Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Name -in $names)
    if (@($rules | Where-Object Group -cne $LhvLanFirewallGroup).Count) { throw 'Windows Firewall rule name is already in use' }
    foreach ($name in $names) {
        if ($name -in $rules.Name) { Remove-NetFirewallRule -PolicyStore PersistentStore -Name $name }
    }
}

function Assert-LhvLanFirewallProfiles {
    $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -Name Private,Public,Domain)
    if ($profiles.Count -ne 3 -or @($profiles | Where-Object Enabled -ne 'True').Count) {
        throw 'Windows Firewall must be enabled for Private, Public and Domain profiles'
    }
    if (@($profiles | Where-Object { $_.AllowLocalFirewallRules -eq 'False' -or $_.DefaultInboundAction -eq 'Allow' }).Count) {
        throw 'Active Windows Firewall policy must block unsolicited inbound traffic and permit scoped local rules'
    }
    $private = $profiles | Where-Object Name -eq Private
    if ($private.AllowInboundRules -eq 'False') {
        throw 'Active Windows Firewall policy must permit local Private inbound rules'
    }
}

function Assert-LhvLanFirewall([string]$InstallName,$Scope,[string]$InterfaceAlias,[string]$Program,[int]$Port) {
    Assert-LhvLanFirewallProfiles
    $allow,$block = Get-LhvLanFirewallNames $InstallName
    $rules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Name $allow,$block)
    if ($rules.Count -ne 2) { throw 'Expected active Windows Firewall rules not found' }
    $maskBytes = [byte[]]::new(4)
    for ($i=0; $i -lt 4; $i++) {
        $bits = [Math]::Max(0,[Math]::Min(8,$Scope.PrefixLength - 8*$i))
        if ($bits) { $maskBytes[$i] = 256 - [Math]::Pow(2,8-$bits) }
    }
    $mask = [Net.IPAddress]::new($maskBytes).ToString()
    $remoteForms = @($Scope.RemoteSubnet,($Scope.RemoteSubnet -replace '/\d+$',"/$mask"))
    $localForms = @($Scope.Address,"$($Scope.Address)/32","$($Scope.Address)/255.255.255.255")
    foreach ($rule in $rules) {
        $expectedAction = if ($rule.Name -eq $allow) { 'Allow' } else { 'Block' }
        $expectedProfiles = if ($rule.Name -eq $allow) { 'Private' } else { 'Domain,Public' }
        $actualProfiles = (([string]$rule.Profile -split ',\s*') | Sort-Object) -join ','
        $addresses = $rule | Get-NetFirewallAddressFilter
        $ports = $rule | Get-NetFirewallPortFilter
        $application = $rule | Get-NetFirewallApplicationFilter
        $interface = $rule | Get-NetFirewallInterfaceFilter
        if ($rule.Group -cne $LhvLanFirewallGroup -or $rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or
            $rule.Action -ne $expectedAction -or $actualProfiles -ne $expectedProfiles -or $rule.EdgeTraversalPolicy -ne 'Block' -or
            ($addresses.LocalAddress -join ',') -notin $localForms -or ($addresses.RemoteAddress -join ',') -notin $remoteForms -or
            $ports.Protocol -notin @('TCP','6') -or ($ports.LocalPort -join ',') -ne [string]$Port -or
            $application.Program -ne $Program -or ($interface.InterfaceAlias -join ',') -ne $InterfaceAlias) {
            throw 'Active Windows Firewall rules differ from the selected LAN scope'
        }
    }
}

function Set-LhvLanFirewall([string]$InstallName,$Scope,[string]$InterfaceAlias,[string]$Program,[int]$Port) {
    if ([string]::IsNullOrWhiteSpace($InterfaceAlias) -or $InterfaceAlias -match '[*?\[\]]') { throw 'An exact network interface alias is required' }
    Assert-LhvLanFirewallProfiles
    $allow,$block = Get-LhvLanFirewallNames $InstallName
    $common = @{
        PolicyStore='PersistentStore'; Group=$LhvLanFirewallGroup; Enabled='True'; Direction='Inbound'
        EdgeTraversalPolicy='Block'; Protocol='TCP'; LocalPort=$Port; Program=$Program
        LocalAddress=$Scope.Address; RemoteAddress=$Scope.RemoteSubnet; InterfaceAlias=$InterfaceAlias
    }
    Remove-LhvLanFirewall $InstallName
    try {
        New-NetFirewallRule @common -Name $block -DisplayName "$InstallName scoped LAN block" -Profile Public,Domain -Action Block | Out-Null
        New-NetFirewallRule @common -Name $allow -DisplayName "$InstallName scoped LAN allow" -Profile Private -Action Allow | Out-Null
        Assert-LhvLanFirewall $InstallName $Scope $InterfaceAlias $Program $Port
    } catch {
        $failure = $_
        try { Remove-LhvLanFirewall $InstallName } catch { Write-Warning 'Could not remove partial LAN firewall rules' }
        throw $failure
    }
}
