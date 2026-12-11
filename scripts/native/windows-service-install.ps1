# Internal fresh-install service registration. No reuse, upgrade or data removal.
param([ValidatePattern('^LhvNative(?:CI[0-9]+)?$')][string]$Name='LhvNative',
      [ValidateRange(1024,65535)][int]$AppPort=3301,
      [ValidateRange(1024,65535)][int]$DbPort=55432,
      [switch]$AcknowledgeUnsigned)
$ErrorActionPreference = 'Stop'
if (!$AcknowledgeUnsigned) { throw 'Explicit unsigned prototype acknowledgement required' }
if ($AppPort -eq $DbPort) { throw 'Ports must differ' }
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Elevated administrator required' }
if ($Name -ne 'LhvNative' -and $env:GITHUB_ACTIONS -ne 'true') { throw 'CI service names reserved' }
$expected = Join-Path $env:ProgramFiles $Name
if (![IO.Path]::GetFullPath($PSScriptRoot).Equals($expected,[StringComparison]::OrdinalIgnoreCase)) { throw "Stage the bundle in $expected first" }
if ((Get-Item -LiteralPath $expected).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Reparse point bundle refused' }
$exe = Join-Path $expected 'LhvService.exe'
if (!(Test-Path -LiteralPath $exe)) { throw 'Service executable missing' }
if (Get-Service -Name $Name -ErrorAction SilentlyContinue) { throw 'Existing service refused' }
$serviceDataRoot = Join-Path $env:ProgramData $Name
if (Test-Path -LiteralPath $serviceDataRoot) { throw 'Existing service data refused; upgrade is not implemented' }
# Require a fresh protected bundle. Only administrators and SYSTEM can write it;
# the low-privilege service account receives read/execute access.
function Checked([string]$program,[string[]]$arguments) {
    & $program @arguments
    if ($LASTEXITCODE -ne 0) { throw "$program failed ($LASTEXITCODE)" }
}
# Program Files is the trusted root; reject nested junctions/symlinks before ACL operations.
if (Get-ChildItem -LiteralPath $expected -Recurse -Force -Attributes ReparsePoint | Select-Object -First 1) { throw 'Bundle contains a reparse point' }
Checked 'icacls.exe' @($expected,'/inheritance:r','/grant:r','*S-1-5-32-544:(OI)(CI)F','*S-1-5-18:(OI)(CI)F','*S-1-5-19:(OI)(CI)RX')
[void](New-Item -ItemType Directory -Path $serviceDataRoot)
Checked 'icacls.exe' @($serviceDataRoot,'/inheritance:r','/grant:r','*S-1-5-32-544:(OI)(CI)F','*S-1-5-18:(OI)(CI)F','*S-1-5-19:(OI)(CI)M')
$data = Join-Path $serviceDataRoot 'data'
# Registry ImagePath is fully quoted; no credentials or shell interpolation.
$image = '"{0}" {1} "{2}" {3} {4}' -f $exe,$Name,$data,$AppPort,$DbPort
# WMI Create rejected the virtual account with return code 22. Register
# the service initially as LocalService, then configure the virtual logon
# through SCM itself before any start. No password is supplied.
$result = Invoke-CimMethod -ClassName Win32_Service -MethodName Create -Arguments @{
    Name=$Name; DisplayName="Little Heroes Village ($Name)"; PathName=$image
    ServiceType=[byte]16; ErrorControl=[byte]1; StartMode='Manual'
    DesktopInteract=$false; StartName='NT AUTHORITY\LocalService'
}
if ($result.ReturnValue -ne 0) { throw "SCM registration failed: $($result.ReturnValue)" }
try {
    Checked 'sc.exe' @('sidtype',$Name,'unrestricted')
    Checked 'sc.exe' @('config',$Name,'obj=',"NT SERVICE\$Name")
    $configured = Get-CimInstance Win32_Service -Filter "Name='$Name'"
    if ($configured.StartName -ne "NT SERVICE\$Name" -or $configured.State -ne 'Stopped') { throw 'Virtual service account configuration differs' }
    # A passwordless virtual account has its own user SID. Do not use a
    # write-restricted token: Windows PowerShell refused script execution
    # under that token in the previous CI run.
    $serviceSid = ([Security.Principal.NTAccount]::new("NT SERVICE\$Name")).Translate([Security.Principal.SecurityIdentifier]).Value
    # Replace the shared LocalService grants with the dedicated SID.
    Checked 'icacls.exe' @($expected,'/remove:g','*S-1-5-19','/grant:r',("*"+$serviceSid+":(OI)(CI)RX"))
    Checked 'icacls.exe' @("$expected\*",'/reset','/T','/Q')
    Checked 'icacls.exe' @($serviceDataRoot,'/remove:g','*S-1-5-19','/grant:r',("*"+$serviceSid+":(OI)(CI)M"))
    # Root ownership must be a trusted administrator group, not an individual installer.
    Checked 'icacls.exe' @($expected,'/setowner','*S-1-5-32-544')
    Checked 'icacls.exe' @($serviceDataRoot,'/setowner','*S-1-5-32-544')
    foreach ($relative in @('lan-policy.ps1','lan-firewall.ps1','lan-runtime.ps1','windows-lan-entry.mjs','windows-lan-proxy.mjs','runtime\node.exe')) {
        $path = Join-Path $expected $relative
        if (Test-Path -LiteralPath $path) { Checked 'icacls.exe' @($path,'/setowner','*S-1-5-32-544') }
    }
    # Two recovery attempts, then stop rather than loop forever on broken data.
    Checked 'sc.exe' @('failure',$Name,'reset=','86400','actions=','restart/10000/restart/30000/none/0')
    Checked 'sc.exe' @('failureflag',$Name,'1')
    Set-Service -Name $Name -StartupType Automatic
} catch {
    # We created this previously nonexistent service and have not started it.
    & sc.exe delete $Name
    throw
}
Write-Host "Registered $Name (Automatic, dedicated virtual service account). Start explicitly with Start-Service."
Write-Host "Data will be initialised at $data; no existing family was imported."
