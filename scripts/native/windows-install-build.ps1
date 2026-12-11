# Internal candidate only. No upload, release or public redistribution.
param([Parameter(Mandatory=$true)][string]$Bundle,[Parameter(Mandatory=$true)][string]$Output,[switch]$CiFixture)
$ErrorActionPreference = 'Stop'
if ($CiFixture -and ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$')) { throw 'CI fixture reserved' }
$Bundle = (Resolve-Path -LiteralPath $Bundle).Path
$Output = [IO.Path]::GetFullPath($Output)
if (Test-Path -LiteralPath $Output) { throw 'Output already exists' }
if ($Output.StartsWith($Bundle.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Output must be outside bundle' }
if ((Get-Item -LiteralPath $Bundle).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Bundle reparse point refused' }
if (Get-ChildItem -LiteralPath $Bundle -Recurse -Force -Attributes ReparsePoint | Select-Object -First 1) { throw 'Bundle contains reparse point' }
foreach ($file in @('runtime/node.exe','postgres/bin/postgres.exe','app/server.js','install-service.ps1','run.ps1','LhvService.exe')) {
    if (!(Test-Path -LiteralPath (Join-Path $Bundle $file) -PathType Leaf)) { throw "Required bundle file missing: $file" }
}
New-Item -ItemType Directory -Path $Output | Out-Null
$zip = Join-Path $Output 'lhv-payload.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($Bundle,$zip,[IO.Compression.CompressionLevel]::Fastest,$false)
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
$name = 'LhvNative'; $app = 3301; $db = 55432; $ci = 'false'
if ($CiFixture) { $name = "LhvNativeCI$($env:GITHUB_RUN_ID)7"; $app = 33317; $db = 55447; $ci = 'true' }
$build = Join-Path $Output 'InstallBuild.cs'
Set-Content -LiteralPath $build -Value ('internal static class InstallBuild {{ internal const string Name = "{0}", Hash = "{1}"; internal const int AppPort = {2}, DbPort = {3}; internal const bool CiFixture = {4}, StartService = true; }}' -f $name,$hash,$app,$db,$ci)
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$exe = Join-Path $Output 'LhvInstall.exe'
& $csc /nologo /target:exe /platform:x64 /optimize+ /define:INTEGRATED /main:LittleHeroesVillage.Setup.Program /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.ServiceProcess.dll "/out:$exe" (Join-Path $PSScriptRoot 'windows-install-backend.cs') (Join-Path $PSScriptRoot 'windows-install-maintenance.cs') (Join-Path $PSScriptRoot 'windows-setup.cs') $build
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $exe)) { throw 'Candidate compilation failed' }
Remove-Item -LiteralPath $build
@("$( (Get-FileHash -LiteralPath $exe).Hash.ToLowerInvariant())  LhvInstall.exe","$hash  lhv-payload.zip") | Set-Content -LiteralPath (Join-Path $Output 'SHA256SUMS.txt') -Encoding ascii
Write-Host 'Internal native candidate generated; not cleared for redistribution'
