$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Local-Processes.ps1')
New-Item -ItemType Directory -Force -Path $stateDirectory | Out-Null
$controlLock = $null
try {
    $controlLock = [IO.File]::Open((Join-Path $stateDirectory 'control.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $state = Get-LocalState
    if ($state) {
        Stop-OwnedLocalProcesses $state
        Remove-Item -LiteralPath $statePath -Force
        Write-Host 'Servidores locais do Flowork encerrados. Dados preservados.'
    } else { Write-Host 'Nenhum servidor local registrado para encerrar.' }
} finally {
    if ($controlLock) { $controlLock.Dispose() }
}
