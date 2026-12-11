# Internal administrator-only LAN preference and Windows Firewall management.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][ValidateSet('Status','Enable','Disable')][string]$Action,
      [string]$Address,
      [switch]$AcknowledgePrivateHttp,
      [ValidatePattern('^LhvNative(?:CI[0-9]+)?$')][string]$Name='LhvNative')
$ErrorActionPreference = 'Stop'
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Elevated administrator required' }
if ($Name -ne 'LhvNative' -and ($env:GITHUB_ACTIONS -ne 'true' -or $Name -ne "LhvNativeCI$($env:GITHUB_RUN_ID)7")) { throw 'CI fixture identity refused' }
$root = Join-Path $env:ProgramFiles $Name
if (![IO.Path]::GetFullPath($PSScriptRoot).Equals($root,[StringComparison]::OrdinalIgnoreCase)) { throw 'Run only from the installed bundle' }
$service = Get-CimInstance Win32_Service -Filter "Name='$Name'"
$exe = Join-Path $root 'LhvService.exe'
$serviceData = Join-Path (Join-Path $env:ProgramData $Name) 'data'
$appPort = if ($Name -eq 'LhvNative') { 3301 } else { 33317 }
$dbPort = if ($Name -eq 'LhvNative') { 55432 } else { 55447 }
$expectedImage = '"{0}" {1} "{2}" {3} {4}' -f $exe,$Name,$serviceData,$appPort,$dbPort
if (!$service -or $service.StartName -ne "NT SERVICE\$Name" -or $service.PathName -cne $expectedImage) { throw 'Expected dedicated installation identity not found' }
$sid = ([Security.Principal.NTAccount]::new("NT SERVICE\$Name")).Translate([Security.Principal.SecurityIdentifier]).Value
function Assert-Protected([string]$Path,[bool]$Directory) {
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer -ne $Directory -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected protected installation path' }
    $acl = Get-Acl -LiteralPath $Path
    $admins = @('S-1-5-18','S-1-5-32-544')
    if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $admins) { throw 'Untrusted LAN settings owner' }
    $mask = [Security.AccessControl.FileSystemRights]::WriteData -bor [Security.AccessControl.FileSystemRights]::AppendData -bor [Security.AccessControl.FileSystemRights]::WriteAttributes -bor [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor [Security.AccessControl.FileSystemRights]::Delete -bor [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor [Security.AccessControl.FileSystemRights]::ChangePermissions -bor [Security.AccessControl.FileSystemRights]::TakeOwnership
    foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        $who = $rule.IdentityReference.Value
        if ($rule.AccessControlType -ne 'Allow' -or $who -notin ($admins + $sid) -or ($who -eq $sid -and ($rule.FileSystemRights -band $mask))) { throw 'Untrusted LAN settings ACL' }
    }
}
# The installation root is administrator-controlled; do not store policy in writable family data.
Assert-Protected $root $true
$policy = Join-Path $root 'lan-policy.ps1'
$firewall = Join-Path $root 'lan-firewall.ps1'
Assert-Protected $policy $false
Assert-Protected $firewall $false
. $policy
. $firewall
$file = Join-Path $root 'lan-settings.json'
$lockPath = Join-Path $root 'lan-settings.lock'
# Reject links before opening any existing leaf, under the protected root.
foreach ($p in @($file,$lockPath)) {
    if (Test-Path -LiteralPath $p) { Assert-Protected $p $false }
}
$lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    & icacls.exe $lockPath /setowner '*S-1-5-32-544' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Cannot secure LAN settings lock' }
    if ($Action -ne 'Enable' -and ($Address -or $AcknowledgePrivateHttp)) { throw 'Address and acknowledgement apply only to Enable' }
    if ($Action -eq 'Status') {
        if (!(Test-Path -LiteralPath $file)) { return [pscustomobject]@{ Version=1; Requested=$false; Address=$null; PrefixLength=$null; InterfaceIndex=$null; Effective=$false } }
        if ((Get-Item -LiteralPath $file).Length -gt 4096) { throw 'LAN settings exceed size limit' }
        $saved = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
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
        } elseif ($null -ne $saved.Address -or $null -ne $saved.PrefixLength -or $null -ne $saved.InterfaceIndex) { throw 'Invalid disabled network scope' }
        $saved | Add-Member -NotePropertyName Effective -NotePropertyValue $false
        return $saved
    }
    $next = [ordered]@{Version=1;Requested=$false;Address=$null;PrefixLength=$null;InterfaceIndex=$null}
    if ($Action -eq 'Enable') {
        if (!$AcknowledgePrivateHttp -or !$Address) { throw 'Explicit private-network HTTP acknowledgement and address required' }
        $assignedAddresses = @(Get-NetIPAddress -AddressFamily IPv4 -IPAddress $Address -ErrorAction Stop | Where-Object { $_.AddressState -eq 'Preferred' -and !$_.SkipAsSource })
        if ($assignedAddresses.Count -ne 1) { throw 'Select one assigned, preferred IPv4 address' }
        $ip = $assignedAddresses[0]
        $profiles = @(Get-NetConnectionProfile -InterfaceIndex $ip.InterfaceIndex -ErrorAction Stop)
        if ($profiles.Count -ne 1) { throw 'Exactly one network profile required' }
        $scope = Get-LhvLanScope -Address $Address -PrefixLength $ip.PrefixLength -NetworkCategory ([string]$profiles[0].NetworkCategory)
        $next.Requested = $true
        $next.Address = $scope.Address
        $next.PrefixLength = [int]$scope.PrefixLength
        $next.InterfaceIndex = [int]$ip.InterfaceIndex
    }
    $tmp = Join-Path $root ('lan-settings-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $firewallUpdated = $false
    try {
        $stream = [IO.File]::Open($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes(($next | ConvertTo-Json -Compress))
            $stream.Write($bytes,0,$bytes.Length)
            $stream.Flush($true)
        } finally { $stream.Dispose() }
        & icacls.exe $tmp /setowner '*S-1-5-32-544' | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Cannot secure LAN settings owner' }
        Assert-Protected $tmp $false
        if ($Action -eq 'Enable') {
            $program = Join-Path $root 'runtime\node.exe'
            Assert-Protected $program $false
            Set-LhvLanFirewall $Name $scope $ip.InterfaceAlias $program $appPort
            $firewallUpdated = $true
        }
        if (Test-Path -LiteralPath $file) { [IO.File]::Replace($tmp,$file,[NullString]::Value) } else { [IO.File]::Move($tmp,$file) }
    } catch {
        if ($firewallUpdated) { Remove-LhvLanFirewall $Name }
        throw
    } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp } }
    Assert-Protected $file $false
    if ($Action -eq 'Disable') { Remove-LhvLanFirewall $Name }
    $result = [pscustomobject]$next
    $result | Add-Member -NotePropertyName Effective -NotePropertyValue $false
    $result
} finally { $lock.Dispose() }
