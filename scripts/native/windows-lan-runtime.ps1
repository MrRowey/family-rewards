function Stop-LhvLanRelay($Relay) {
    if (!$Relay.Process) { return }
    $process = $Relay.Process
    try {
        if (!$process.HasExited) {
            try { $process.StandardInput.Close() } catch [IO.IOException] {}
            if (!$process.WaitForExit(1000)) {
                $process.Kill()
                if (!$process.WaitForExit(3000)) { throw 'LAN relay shutdown timed out' }
            }
        }
    } finally {
        $process.Dispose()
        $Relay.Process = $null
        $Relay.ScopeKey = $null
    }
}

function Start-LhvLanRelay($Scope,[string]$InstallRoot,[string]$Program,[int]$Port,$Job) {
    $info = [Diagnostics.ProcessStartInfo]::new($Program,'windows-lan-entry.mjs')
    $info.WorkingDirectory = $InstallRoot
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    foreach ($name in @('DATABASE_URL','JWT_SECRET','UPLOAD_DIR','HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','NODE_USE_ENV_PROXY','NODE_OPTIONS')) {
        $info.EnvironmentVariables.Remove($name)
    }
    $process = [Diagnostics.Process]::Start($info)
    try {
        # The worker cannot listen before the pipe supplies a scope. Assign
        # it to the launcher job before giving it that scope.
        [Lhv.Native.AppJob]::Assign($Job,$process.Handle)
        $process.StandardInput.AutoFlush = $true
        $configuration = @{ address=$Scope.Address; prefixLength=$Scope.PrefixLength; listenPort=$Port; appPort=$Port }
        $process.StandardInput.WriteLine(($configuration | ConvertTo-Json -Compress))
        return $process
    } catch {
        try { $process.StandardInput.Close() } finally { $process.Dispose() }
        throw
    }
}

function Update-LhvLanRelay($Relay,[string]$InstallName,[string]$InstallRoot,[string]$Program,[int]$Port,$Job) {
    if ([DateTime]::UtcNow -lt $Relay.NextPoll) { return }
    $Relay.NextPoll = [DateTime]::UtcNow.AddSeconds(2)
    $file = Join-Path $InstallRoot 'lan-settings.json'
    try {
        Assert-PlainPath $file -AllowMissing -File
        if (Test-Path -LiteralPath $file) { Assert-ServicePathAcl $file -ReadOnlyService }
        $scope = Get-LhvSavedLanScope (Read-LhvLanPreference $file)
        if (!$scope) {
            Stop-LhvLanRelay $Relay
            $Relay.Suspended = $false
            return
        }
        Assert-LhvLanFirewall $InstallName $scope $scope.InterfaceAlias $Program $Port
        $key = "$($scope.Address)/$($scope.PrefixLength)/$($scope.InterfaceIndex)/$($scope.InterfaceAlias)"
        if ($Relay.Process -and ($Relay.ScopeKey -cne $key -or $Relay.Process.HasExited)) { Stop-LhvLanRelay $Relay }
        if (!$Relay.Process) {
            $Relay.Process = Start-LhvLanRelay $scope $InstallRoot $Program $Port $Job
            $Relay.ScopeKey = $key
        } else {
            $Relay.Process.StandardInput.WriteLine('continue')
        }
        $Relay.Suspended = $false
    } catch {
        # Close the pipe and stop the listener on any unreadable or changed
        # network or firewall state. An expired lease also closes a stuck relay.
        try { Stop-LhvLanRelay $Relay } catch { Write-Host 'Could not confirm LAN relay shutdown. Its lease has been withdrawn.' }
        if (!$Relay.Suspended) { Write-Host 'LAN relay suspended. Check the selected private network and its Windows Firewall rules.' }
        $Relay.Suspended = $true
    }
}
