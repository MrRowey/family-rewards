# Compile and test the first-party graphical preview, without installing anything.
param([Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$source = Join-Path $PSScriptRoot 'windows-setup.cs'
$Output = [IO.Path]::GetFullPath($Output)
if (Test-Path -LiteralPath $Output) { throw 'Setup output already exists' }
& $csc /nologo /target:winexe /platform:x64 /optimize+ /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.ServiceProcess.dll "/out:$Output" $source
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $Output -PathType Leaf)) { throw 'Graphical setup compilation failed' }
$probe = Start-Process -FilePath $Output -ArgumentList '--self-test' -PassThru
try {
    if (!$probe.WaitForExit(30000)) { $probe.Kill(); throw 'Graphical setup self-test timed out' }
    if ($probe.ExitCode -ne 0) { throw "Graphical setup self-test failed: $($probe.ExitCode)" }
} finally { $probe.Dispose() }
Write-Host 'PASS: first-party graphical setup compiled; acknowledgement, navigation, blocked and failed checks, Windows support policy, actual read-only probes and disabled installation verified'
