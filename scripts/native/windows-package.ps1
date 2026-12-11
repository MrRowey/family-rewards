# Experimental, internal-only Windows x64 package. Run from repository root.
param([Parameter(Mandatory=$true)][string]$PostgresRoot,
      [Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows required' }
$node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
if ((& $node -p "process.arch + ':' + process.versions.node.split('.')[0]") -ne 'x64:24') { throw 'Node 24 x64 required' }
$Output = [IO.Path]::GetFullPath($Output)
if (Test-Path $Output) { throw 'Output must not exist' }
foreach ($file in @('postgres.exe','initdb.exe','pg_ctl.exe','psql.exe','pg_dump.exe','pg_restore.exe')) {
    if (!(Test-Path (Join-Path $PostgresRoot "bin/$file"))) { throw "Missing PostgreSQL binary: $file" }
}
if ((& (Join-Path $PostgresRoot 'bin/postgres.exe') --version) -notmatch 'PostgreSQL\) 16\.') { throw 'PostgreSQL 16 required' }
foreach ($dir in @('.next/standalone','.next/static','public','node_modules','prisma')) {
    if (!(Test-Path $dir)) { throw "Build prerequisite missing: $dir" }
}
New-Item -ItemType Directory -Path $Output | Out-Null
foreach ($dir in @('runtime','app','migration')) { New-Item -ItemType Directory -Path (Join-Path $Output $dir) | Out-Null }
Copy-Item $node "$Output/runtime/node.exe"
New-Item -ItemType Directory "$Output/postgres" | Out-Null
# Never copy the build host database cluster or its credentials.
foreach ($dir in @("bin","lib","share")) {
    Copy-Item (Join-Path $PostgresRoot $dir) "$Output/postgres" -Recurse -Force
}
Copy-Item '.next/standalone/*' "$Output/app" -Recurse -Force
Copy-Item '.next/static' "$Output/app/.next/static" -Recurse -Force
Copy-Item 'public' "$Output/app/public" -Recurse -Force
Copy-Item 'node_modules' "$Output/migration/node_modules" -Recurse -Force
Copy-Item 'prisma' "$Output/migration/prisma" -Recurse
Copy-Item 'prisma.config.ts','package.json','package-lock.json' "$Output/migration"
New-Item -ItemType Directory "$Output/migration/scripts" | Out-Null
Copy-Item 'scripts/migrate-safe.mjs' "$Output/migration/scripts"
Copy-Item 'scripts/native/windows-run.ps1' "$Output/run.ps1"
Copy-Item 'scripts/native/windows-lan-policy.ps1' "$Output/lan-policy.ps1"
Copy-Item 'scripts/native/windows-lan-settings.ps1' "$Output/lan-settings.ps1"
Copy-Item 'scripts/native/windows-lan-firewall.ps1' "$Output/lan-firewall.ps1"
Copy-Item 'scripts/native/windows-lan-runtime.ps1' "$Output/lan-runtime.ps1"
Copy-Item 'scripts/native/windows-lan-proxy.mjs','scripts/native/windows-lan-entry.mjs' -Destination $Output
$csc = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
if (!(Test-Path -LiteralPath $csc)) { throw 'Installed .NET Framework compiler required' }
$source = Join-Path $PSScriptRoot 'windows-service-host.cs'
$serviceExe = Join-Path $Output 'LhvService.exe'
& $csc /nologo /target:exe /platform:x64 /optimize+ /r:System.ServiceProcess.dll "/out:$serviceExe" $source
if ($LASTEXITCODE -ne 0) { throw 'Service host compilation failed' }
Copy-Item 'scripts/native/windows-service-install.ps1' "$Output/install-service.ps1"
Copy-Item 'docs/26.12.0-native-windows-poc.md' "$Output/README.md"
Write-Host 'Internal proof-of-concept bundle created. Not cleared for public redistribution.'
