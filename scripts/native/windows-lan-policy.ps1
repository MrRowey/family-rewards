# Pure LAN scope policy for the native Windows installer. No system mutations.
function Get-LhvLanScope {
    param([Parameter(Mandatory=$true)][string]$Address,
          [Parameter(Mandatory=$true)][int]$PrefixLength,
          [Parameter(Mandatory=$true)][string]$NetworkCategory)
    if ($NetworkCategory -cne 'Private') { throw 'Private network profile required' }
    if ($Address -notmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}$') { throw 'Canonical IPv4 address required' }
    $ip = $null
    if (![Net.IPAddress]::TryParse($Address,[ref]$ip) -or $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or $ip.ToString() -cne $Address) { throw 'Canonical IPv4 address required' }
    $b = $ip.GetAddressBytes()
    $minimum = if ($b[0] -eq 10) { 8 } elseif ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) { 12 } elseif ($b[0] -eq 192 -and $b[1] -eq 168) { 16 } else { throw 'RFC1918 private IPv4 address required' }
    if ($PrefixLength -lt $minimum -or $PrefixLength -gt 30) { throw 'Subnet must stay within the private address range and have usable hosts' }
    $network = [byte[]]::new(4)
    $broadcast = [byte[]]::new(4)
    for ($i=0; $i -lt 4; $i++) {
        $bits = [Math]::Max(0,[Math]::Min(8,$PrefixLength - 8*$i))
        $mask = if ($bits -eq 0) { 0 } else { 256 - [Math]::Pow(2,8-$bits) }
        $network[$i] = $b[$i] -band [int]$mask
        $broadcast[$i] = $network[$i] -bor (255 - [int]$mask)
    }
    $networkAddress = [Net.IPAddress]::new($network).ToString()
    $broadcastAddress = [Net.IPAddress]::new($broadcast).ToString()
    if ($Address -eq $networkAddress -or $Address -eq $broadcastAddress) { throw 'Usable host address required' }
    [pscustomobject]@{ Address=$Address; RemoteSubnet="$networkAddress/$PrefixLength"; PrefixLength=$PrefixLength; Profile='Private' }
}

function Read-LhvLanPreference([string]$Path) {
    if (!(Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ Version=1; Requested=$false; Address=$null; PrefixLength=$null; InterfaceIndex=$null }
    }
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $stream = [IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,$share)
    try {
        if ($stream.Length -gt 4096) { throw 'LAN settings exceed size limit' }
        $reader = [IO.StreamReader]::new($stream,[Text.UTF8Encoding]::new($false,$true))
        try { $json = $reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $stream.Dispose() }
    if (!$json.TrimStart().StartsWith('{')) { throw 'Invalid LAN settings' }
    $saved = $json | ConvertFrom-Json
    $fields = @('Version','Requested','Address','PrefixLength','InterfaceIndex')
    $names = @($saved.PSObject.Properties.Name)
    if ($names.Count -ne $fields.Count -or @($names | Where-Object { $_ -cnotin $fields }).Count -or
        ($saved.Version -isnot [int] -and $saved.Version -isnot [long]) -or $saved.Version -ne 1 -or
        $saved.Requested -isnot [bool]) { throw 'Invalid LAN settings' }
    if ($saved.Requested) {
        if ($saved.Address -isnot [string] -or
            ($saved.PrefixLength -isnot [int] -and $saved.PrefixLength -isnot [long]) -or
            $saved.PrefixLength -lt 8 -or $saved.PrefixLength -gt 30 -or
            ($saved.InterfaceIndex -isnot [int] -and $saved.InterfaceIndex -isnot [long]) -or
            $saved.InterfaceIndex -le 0 -or $saved.InterfaceIndex -gt [int]::MaxValue) { throw 'Invalid saved network scope' }
        $null = Get-LhvLanScope -Address $saved.Address -PrefixLength $saved.PrefixLength -NetworkCategory Private
    } elseif ($null -ne $saved.Address -or $null -ne $saved.PrefixLength -or $null -ne $saved.InterfaceIndex) {
        throw 'Invalid disabled network scope'
    }
    return $saved
}

function Get-LhvAssignedLanScope([string]$Address) {
    $assignedAddresses = @(Get-NetIPAddress -AddressFamily IPv4 -IPAddress $Address -ErrorAction Stop | Where-Object { $_.AddressState -eq 'Preferred' -and !$_.SkipAsSource })
    if ($assignedAddresses.Count -ne 1) { throw 'Select one assigned, preferred IPv4 address' }
    $ip = $assignedAddresses[0]
    $profiles = @(Get-NetConnectionProfile -InterfaceIndex $ip.InterfaceIndex -ErrorAction Stop)
    if ($profiles.Count -ne 1) { throw 'Exactly one network profile required' }
    $scope = Get-LhvLanScope -Address $Address -PrefixLength $ip.PrefixLength -NetworkCategory ([string]$profiles[0].NetworkCategory)
    $scope | Add-Member -NotePropertyMembers @{ InterfaceAlias=[string]$ip.InterfaceAlias; InterfaceIndex=[int]$ip.InterfaceIndex }
    return $scope
}

function Get-LhvSavedLanScope($Preference) {
    if (!$Preference.Requested) { return }
    $scope = Get-LhvAssignedLanScope $Preference.Address
    if ($scope.InterfaceIndex -ne $Preference.InterfaceIndex -or $scope.PrefixLength -ne $Preference.PrefixLength) {
        throw 'Selected network interface or subnet has changed'
    }
    return $scope
}
