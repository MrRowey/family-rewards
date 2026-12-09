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
