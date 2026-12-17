param(
    [switch]$NoBrowser,
    [switch]$PrepareOnly,
    [switch]$SkipInstall,
    [int]$FrontendPort = 0,
    [int]$BackendPort = 0
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'Local-Processes.ps1')
Set-Location $projectRoot
New-Item -ItemType Directory -Force -Path $stateDirectory | Out-Null
$controlLock = $null
$started = $null
try {
    $controlLock = [IO.File]::Open((Join-Path $stateDirectory 'control.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $existing = Get-LocalState
    if ($existing) {
        $apiAlive = Get-OwnedLocalProcess $existing.backend
        $webAlive = Get-OwnedLocalProcess $existing.frontend
        if ($apiAlive -and $webAlive -and (Test-LocalUrl ($existing.backend_url + '/api/health/') -Health) -and (Test-LocalUrl $existing.frontend_url)) {
            if (($FrontendPort -and $FrontendPort -ne ([uri]$existing.frontend_url).Port) -or ($BackendPort -and $BackendPort -ne ([uri]$existing.backend_url).Port)) {
                throw 'Encerre com PARAR_SERVIDORES.bat antes de trocar as portas.'
            }
            Write-Host "Flowork ja esta rodando: $($existing.frontend_url)"
            if (-not $NoBrowser -and -not $PrepareOnly) { Start-Process $existing.frontend_url }
            return
        }
        Stop-OwnedLocalProcesses $existing
        Remove-Item -LiteralPath $statePath -Force
    }

    $pythonPath = Join-Path $projectRoot '.venv\Scripts\python.exe'
    if (-not (Test-Path -LiteralPath $pythonPath)) {
        if (Get-Command py -ErrorAction SilentlyContinue) {
            & py -3.13 -m venv (Join-Path $projectRoot '.venv')
        } elseif (Get-Command python -ErrorAction SilentlyContinue) {
            & python -m venv (Join-Path $projectRoot '.venv')
        } else { throw 'Instale Python 3.13 e Node.js 24 para iniciar.' }
        if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel criar .venv. Verifique a instalacao do Python 3.13.' }
    }
    & $pythonPath -c 'import sys; sys.exit(0 if sys.version_info[:2] == (3, 13) else 1)'
    if ($LASTEXITCODE -ne 0) { throw 'Este projeto usa Python 3.13. Ajuste o ambiente .venv antes de iniciar.' }
    $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
    $npmCommand = Get-Command npm.cmd -ErrorAction SilentlyContinue
    if (-not $nodeCommand -or -not $npmCommand) { throw 'Instale Node.js 24 com npm para iniciar.' }
    $nodeVersion = & $nodeCommand.Source --version
    if ($LASTEXITCODE -ne 0 -or [int]($nodeVersion.TrimStart('v').Split('.')[0]) -lt 24) { throw 'Use Node.js 24 ou superior.' }

    $setupScript = Join-Path $PSScriptRoot 'setup_local.py'
    $configureArguments = @($setupScript, '--configure-only')
    if ($FrontendPort) { $configureArguments += @('--frontend-port', $FrontendPort) }
    if ($BackendPort) { $configureArguments += @('--backend-port', $BackendPort) }
    $portsJson = & $pythonPath @configureArguments
    if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel configurar o ambiente local.' }
    $ports = $portsJson | ConvertFrom-Json
    Assert-FreeLocalPort $ports.frontend_port
    Assert-FreeLocalPort $ports.backend_port

    & $pythonPath $setupScript --check-dependencies
    if ($LASTEXITCODE -ne 0) {
        if ($SkipInstall) { throw 'Dependencias Python ausentes ou desatualizadas. Inicie sem -SkipInstall.' }
        Write-Host 'Instalando dependencias Python locais...'
        & $pythonPath -m pip install -r (Join-Path $projectRoot 'Backend\requirements-local.lock')
        if ($LASTEXITCODE -ne 0) { throw 'A instalacao Python falhou. Verifique a conexao e tente novamente.' }
    }
    $frontendDirectory = Join-Path $projectRoot 'Frontend'
    $vitePath = Join-Path $frontendDirectory 'node_modules\vite\bin\vite.js'
    $lockHash = (Get-FileHash -LiteralPath (Join-Path $frontendDirectory 'package-lock.json') -Algorithm SHA256).Hash
    $stampPath = Join-Path $stateDirectory 'frontend-lock.sha256'
    $installedHash = if (Test-Path -LiteralPath $stampPath) { (Get-Content -LiteralPath $stampPath -Raw).Trim() } else { '' }
    if (-not $SkipInstall -and ($installedHash -ne $lockHash -or -not (Test-Path -LiteralPath $vitePath))) {
        Write-Host 'Instalando dependencias da interface...'
        & $npmCommand.Source ci --prefix $frontendDirectory
        if ($LASTEXITCODE -ne 0) { throw 'A instalacao da interface falhou. Verifique a conexao e tente novamente.' }
        Set-Content -LiteralPath $stampPath -Value $lockHash -Encoding ASCII
    }
    if (-not (Test-Path -LiteralPath $vitePath)) { throw 'Vite nao encontrado. Inicie sem -SkipInstall.' }
    & $pythonPath $setupScript
    if ($LASTEXITCODE -ne 0) { throw 'A preparacao do banco falhou. Consulte a mensagem acima; nenhum servidor foi iniciado.' }
    if ($PrepareOnly) { Write-Host 'Ambiente local preparado.'; return }

    $backendUrl = "http://127.0.0.1:$($ports.backend_port)"
    $frontendUrl = "http://127.0.0.1:$($ports.frontend_port)"
    $serveScript = Join-Path $PSScriptRoot 'serve_local.py'
    $started = @{ backend_url = $backendUrl; frontend_url = $frontendUrl }
    $apiProcess = Start-Process -FilePath $pythonPath -ArgumentList @('-u', "`"$serveScript`"") -WorkingDirectory $projectRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $stateDirectory 'backend.log') -RedirectStandardError (Join-Path $stateDirectory 'backend-error.log')
    $started.backend = New-ProcessRecord $apiProcess $serveScript
    $env:API_PROXY_TARGET = $backendUrl
    $webProcess = Start-Process -FilePath $nodeCommand.Source -ArgumentList @("`"$vitePath`"", '--host', '127.0.0.1', '--port', $ports.frontend_port, '--strictPort') -WorkingDirectory $frontendDirectory -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $stateDirectory 'frontend.log') -RedirectStandardError (Join-Path $stateDirectory 'frontend-error.log')
    $started.frontend = New-ProcessRecord $webProcess $vitePath
    $started | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $statePath -Encoding UTF8

    $deadline = (Get-Date).AddSeconds(45)
    $ready = $false
    while ((Get-Date) -lt $deadline) {
        if (-not (Get-OwnedLocalProcess $started.backend) -or -not (Get-OwnedLocalProcess $started.frontend)) { break }
        if ((Test-LocalUrl ($backendUrl + '/api/health/') -Health) -and (Test-LocalUrl $frontendUrl)) { $ready = $true; break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) { throw 'Os servidores nao ficaram prontos. Consulte .local/backend-error.log e .local/frontend-error.log.' }
    Write-Host "Flowork iniciado: $frontendUrl"
    Write-Host 'Acesso inicial: .local/ACESSO-LOCAL.txt (se criado nesta instalacao).'
    Write-Host 'Para encerrar: PARAR_SERVIDORES.bat. Logs na pasta .local.'
    $started = $null
    if (-not $NoBrowser) { Start-Process $frontendUrl }
} catch {
    if ($started) {
        Stop-OwnedLocalProcesses $started
        if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force }
    }
    Write-Error $_
    exit 1
} finally {
    if ($controlLock) { $controlLock.Dispose() }
}
