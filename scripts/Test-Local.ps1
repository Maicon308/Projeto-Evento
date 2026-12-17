$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Local-Processes.ps1')
$pythonPath = Join-Path $projectRoot '.venv\Scripts\python.exe'
$before = Get-LocalState
if (-not $before) { throw 'Inicie o sistema antes do teste local.' }
& $pythonPath (Join-Path $PSScriptRoot 'smoke_local.py')
if ($LASTEXITCODE -ne 0) { throw 'Falha no teste HTTP do ambiente local.' }
& (Join-Path $PSScriptRoot 'Start-Local.ps1') -NoBrowser -SkipInstall
$after = Get-LocalState
if ($before.backend.process_id -ne $after.backend.process_id -or $before.frontend.process_id -ne $after.frontend.process_id) {
    throw 'A segunda inicializacao criou processos duplicados.'
}
$unrelated = @{ process_id = $PID; start_time_utc = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o'); marker = (Join-Path $PSScriptRoot 'serve_local.py') }
if (Get-OwnedLocalProcess $unrelated) { throw 'O controle de processos aceitou um processo externo.' }
Write-Host 'Inicializacao repetida sem duplicacao e verificacao de propriedade aprovadas.'
