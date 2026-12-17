# Shared lifecycle helpers. Never stop a process identified only by its port.
$projectRoot = Split-Path $PSScriptRoot -Parent
$stateDirectory = Join-Path $projectRoot '.local'
$statePath = Join-Path $stateDirectory 'processes.json'

function Get-OwnedLocalProcess($record) {
    if (-not $record) { return $null }
    $processInfo = Get-CimInstance Win32_Process -Filter "ProcessId = $([int]$record.process_id)" -ErrorAction SilentlyContinue
    if (-not $processInfo -or -not $processInfo.CommandLine) { return $null }
    if ($processInfo.CommandLine.IndexOf([string]$record.marker, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $null }
    if (-not ([string]$record.marker).StartsWith($projectRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { return $null }
    $process = Get-Process -Id $record.process_id -ErrorAction SilentlyContinue
    if (-not $process -or $process.StartTime.ToUniversalTime().ToString('o') -ne $record.start_time_utc) { return $null }
    return $process
}

function Stop-OwnedLocalProcesses($state) {
    foreach ($record in @($state.backend, $state.frontend)) {
        $owned = Get-OwnedLocalProcess $record
        if ($owned) {
            # Include the owned Python launcher / esbuild children, after checking PID reuse.
            & taskkill.exe /PID $owned.Id /T /F 2>&1 | Out-Null
        }
    }
}

function Get-LocalState {
    if (Test-Path -LiteralPath $statePath) {
        try { return Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json }
        catch { throw 'Estado local invalido. Verifique .local/processes.json antes de continuar.' }
    }
    return $null
}

function New-ProcessRecord($process, $marker) {
    return @{
        process_id = $process.Id
        start_time_utc = $process.StartTime.ToUniversalTime().ToString('o')
        marker = $marker
    }
}

function Assert-FreeLocalPort([int]$port) {
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $port)
    try {
        $listener.Server.ExclusiveAddressUse = $true
        $listener.Start()
    } catch {
        throw "A porta $port esta ocupada ou indisponivel. Nenhum processo externo foi encerrado. Use outras portas com -FrontendPort e -BackendPort."
    } finally { $listener.Stop() }
}

function Test-LocalUrl([string]$url, [switch]$Health) {
    try {
        $response = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 2
        if ($Health) { return ($response.StatusCode -eq 200 -and ($response.Content | ConvertFrom-Json).status -eq 'ok') }
        return $response.StatusCode -eq 200
    } catch { return $false }
}
