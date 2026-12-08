# CI-only independent SCM suites, shared immutable local bundle, distinct ports and data.
param([Parameter(Mandatory=$true)][string]$Bundle)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:GITHUB_RUN_ID -notmatch '^[0-9]+$') { throw 'CI only' }
$script = Join-Path $PSScriptRoot 'windows-service-regression.ps1'
$shell = (Get-Command pwsh.exe -CommandType Application | Select-Object -First 1).Source
$logRoot = Join-Path $env:RUNNER_TEMP 'lhv-parallel-logs'
if (Test-Path $logRoot) { throw 'Parallel fixture logs exist' }
New-Item -ItemType Directory -Path $logRoot | Out-Null
$workers = @()
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
    foreach ($mode in @('Lifecycle','DatabaseFailure','StartupInterruption')) {
        $stdout = Join-Path $logRoot "$mode.stdout.log"
        $stderr = Join-Path $logRoot "$mode.stderr.log"
        $args = @('-NoProfile','-NonInteractive','-File',('"' + $script + '"'),'-Bundle',('"' + $Bundle + '"'))
        if ($mode -ne 'Lifecycle') { $args += "-$mode" }
        $process = Start-Process -FilePath $shell -ArgumentList $args -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru
        $workers += [pscustomobject]@{ Mode=$mode; Process=$process; Stdout=$stdout; Stderr=$stderr; Clock=[Diagnostics.Stopwatch]::StartNew(); Done=$false; Seconds=0 }
    }
    $deadline = [DateTime]::UtcNow.AddMinutes(18)
    do {
        foreach ($worker in $workers) {
            if (!$worker.Done -and $worker.Process.HasExited) {
                $worker.Seconds = $worker.Clock.Elapsed.TotalSeconds
                $worker.Done = $true
            }
        }
        if (!($workers | Where-Object { !$_.Done })) { break }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    $failed = @()
    foreach ($worker in $workers) {
        Write-Host "===== $($worker.Mode) ====="
        Get-Content -LiteralPath $worker.Stdout
        Get-Content -LiteralPath $worker.Stderr
        if (!$worker.Done -or $worker.Process.ExitCode -ne 0 -or !(Select-String -LiteralPath $worker.Stdout -SimpleMatch 'PASS: all SCM lifecycle assertions' -Quiet)) {
            $failed += $worker.Mode
        }
        Write-Host ("TIMING {0} seconds: {1:F1}" -f $worker.Mode,$worker.Seconds)
    }
    if ($failed.Count) { throw "SCM regression failed or incomplete: $($failed -join ', ')" }
    Write-Host 'PASS: all three independent SCM regression suites'
} finally {
    foreach ($worker in $workers) {
        if (!$worker.Process.HasExited) { $worker.Process.Kill(); [void]$worker.Process.WaitForExit(10000) }
        $worker.Process.Dispose()
    }
    Write-Host ("TIMING parallel SCM wall seconds: {0:F1}" -f $clock.Elapsed.TotalSeconds)
}
