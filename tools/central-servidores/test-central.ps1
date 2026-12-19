$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'central.ps1'
$testRoot=Join-Path $PSScriptRoot ('test-' + [guid]::NewGuid().ToString('N'))
$project=Join-Path $testRoot 'Projeto Evento'
$runtime=Join-Path $testRoot '.central-servidores'
New-Item -ItemType Directory -Force -Path (Join-Path $project 'scripts'),(Join-Path $project '.local'),$runtime | Out-Null
function Assert($condition,$message) { if (-not $condition) { throw $message } }
function Wait-State($status) {
    $deadline=[DateTime]::UtcNow.AddSeconds(35)
    do {
        Start-Sleep -Milliseconds 200
        $statePath=Join-Path $runtime 'evento.json'
        if (Test-Path -LiteralPath $statePath) {
            try { $state=Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json } catch { continue }
            if ($state.status -eq $status) { return $state }
            if ($state.status -eq 'error' -and $status -ne 'error') { throw $state.message }
        }
    } while ([DateTime]::UtcNow -lt $deadline)
    throw ('Timeout esperando ' + $status)
}
function Start-TestWorker {
    $stateFile=Join-Path $runtime 'evento.json'
    if (Test-Path -LiteralPath $stateFile) { Remove-Item -LiteralPath $stateFile -Force }
    Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -Runtime "{2}" -Mode Worker -Key evento' -f $source,$testRoot,$runtime) -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runtime 'test-out.log') -RedirectStandardError (Join-Path $runtime 'test-error.log')
}
function Get-FreePort {
    $listener=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,0)
    $listener.Start(); $port=$listener.LocalEndpoint.Port; $listener.Stop(); return $port
}
$web=Get-FreePort; $api=Get-FreePort
@{frontend_port=$web;backend_port=$api} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $project '.local\config.json')
$python=(Get-Command python.exe).Source
$fixture=@'
import http.server, sys
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"status":"ok"}')
    def log_message(self, *args): pass
http.server.HTTPServer(('127.0.0.1',int(sys.argv[1])),Handler).serve_forever()
'@
$httpScript=Join-Path $testRoot 'fixture.py'
Set-Content -LiteralPath $httpScript -Value $fixture -Encoding ASCII
$starter=@'
param([switch]$NoBrowser)
$ErrorActionPreference='Stop'
$p=Get-Content -LiteralPath (Join-Path (Split-Path $PSScriptRoot) '.local\config.json') -Raw | ConvertFrom-Json
$py=(Get-Command python.exe).Source
$fixture=Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'fixture.py'
$ids=@()
foreach ($port in @($p.frontend_port,$p.backend_port)) {
    $child=Start-Process -FilePath $py -ArgumentList ('"{0}" {1}' -f $fixture,$port) -WindowStyle Hidden -PassThru
    $ids += $child.Id
}
$ids | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'children.json')
'@
$entry=Join-Path $project 'scripts\Start-Local.ps1'
Set-Content -LiteralPath $entry -Value $starter -Encoding UTF8
$worker=$null; $external=$null
try {
    $worker=Start-TestWorker
    $state=Wait-State 'ready'
    $ids=Get-Content -LiteralPath (Join-Path $project 'scripts\children.json') -Raw | ConvertFrom-Json
    Assert ($ids.Count -eq 2) 'Os dois servidores nao foram registrados.'
    Assert (-not $worker.HasExited) 'Supervisor encerrou antes do menu.'
    Write-Output 'PASS: site + API iniciam, permanecem ativos apos o launcher sair e ficam ONLINE.'
    $before=$state.pid
    $duplicate=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -Runtime "{2}" -Mode Worker -Key evento' -f $source,$testRoot,$runtime) -WindowStyle Hidden -PassThru
    Assert ($duplicate.WaitForExit(10000)) 'Supervisor duplicado nao encerrou.'
    $state=Get-Content -LiteralPath (Join-Path $runtime 'evento.json') -Raw | ConvertFrom-Json
    Assert ($state.pid -eq $before) 'Segundo supervisor sobrescreveu o estado.'
    Write-Output 'PASS: segundo inicio nao duplica servidores.'
    $check=& $source -Root $testRoot -Mode Check | Out-String
    Assert ($check -match 'ONLINE') 'Outra instancia nao reconheceu o servidor.'
    Write-Output 'PASS: nova instancia reconhece servidor ja ativo.'
    Set-Content -LiteralPath (Join-Path $runtime 'evento.stop') -Value stop
    $null=Wait-State 'paused'
    Assert ($worker.WaitForExit(10000)) 'Supervisor nao encerrou.'
    Start-Sleep -Milliseconds 400
    foreach ($processId in $ids) { Assert (-not (Get-Process -Id $processId -ErrorAction SilentlyContinue)) 'Processo descendente sobreviveu a pausa.' }
    Write-Output 'PASS: pausar encerra ambos os descendentes e libera o servidor.'
    $worker=Start-TestWorker; $null=Wait-State 'ready'
    Set-Content -LiteralPath (Join-Path $runtime 'evento.stop') -Value stop
    $null=Wait-State 'paused'; Assert ($worker.WaitForExit(10000)) 'Reinicio nao encerrou.'
    Write-Output 'PASS: reinicio funciona apos pausar.'
    $external=Start-Process -FilePath $python -ArgumentList ('"{0}" {1}' -f $httpScript,$web) -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 1
    $worker=Start-TestWorker; $state=Wait-State 'error'
    Assert ($state.message -match 'ocupada') 'Conflito de porta nao foi reconhecido.'
    Assert (-not $external.HasExited) 'Processo externo foi encerrado.'
    Assert ($worker.WaitForExit(10000)) 'Supervisor com erro nao encerrou.'
    Write-Output 'PASS: conflito bloqueia inicio e preserva processo externo.'
    Stop-Process -Id $external.Id; $external=$null
    Set-Content -LiteralPath $entry -Value 'exit 7' -Encoding ASCII
    $worker=Start-TestWorker; $state=Wait-State 'error'
    Assert ($state.message -match 'erro 7|encerrou antes') 'Falha de inicializacao nao foi informada.'
    Assert ($worker.WaitForExit(10000)) 'Supervisor com falha nao encerrou.'
    Write-Output 'PASS: falha do launcher aparece no estado e limpa os processos.'
} finally {
    if ($worker -and -not $worker.HasExited) { Stop-Process -Id $worker.Id -ErrorAction SilentlyContinue }
    if ($external -and -not $external.HasExited) { Stop-Process -Id $external.Id -ErrorAction SilentlyContinue }
}
Write-Output ('Artefatos de teste: ' + $testRoot)
