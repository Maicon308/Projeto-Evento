$ErrorActionPreference='Stop'
$testBase=Join-Path $PSScriptRoot ('batch-test-'+[guid]::NewGuid().ToString('N'))
$testRuntime=Join-Path $testBase '.central-servidores'
New-Item -ItemType Directory -Force -Path $testRuntime | Out-Null
$testSource=Join-Path $testBase 'central-test.ps1'
$original=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'central.ps1'))
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($original,[ref]$tokens,[ref]$errors)
$assignment=$ast.Find({param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$script:Profiles'},$true)
function Assert($condition,$message) { if (-not $condition) { throw $message } }
function Free-Port {
    $listener=New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,0)
    $listener.Start(); $port=$listener.LocalEndpoint.Port; $listener.Stop(); return $port
}
$lines=@()
for ($n=1; $n -le 5; $n++) {
    $web=Free-Port; $api=Free-Port
    $folder='Fixture '+$n
    $project=Join-Path $testBase $folder
    New-Item -ItemType Directory -Force -Path $project | Out-Null
    @{ web=$web; api=$api } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $project 'ports.json')
    $lines+="[pscustomobject]@{ Key='fixture$n'; Name='Fixture $n'; Detail='Teste'; Folder='$folder'; Entry='start.ps1'; Web=$web; Api=$api; Page='/'; Health='/health'; Type='ps1' }"
    $starter=@'
$ErrorActionPreference='Stop'
$ports=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'ports.json') -Raw | ConvertFrom-Json
$python=(Get-Command python.exe).Source
$server=Join-Path (Split-Path $PSScriptRoot) 'http-fixture.py'
foreach ($port in @($ports.web,$ports.api)) {
    $null=Start-Process -FilePath $python -ArgumentList ('"{0}" {1}' -f $server,$port) -WindowStyle Hidden -PassThru
}
'@
    Set-Content -LiteralPath (Join-Path $project 'start.ps1') -Value $starter -Encoding UTF8
}
$declaration='$script:Profiles = @(' + "`r`n" + ($lines -join ",`r`n") + "`r`n)"
$changed=$original.Substring(0,$assignment.Extent.StartOffset)+$declaration+$original.Substring($assignment.Extent.EndOffset)
[IO.File]::WriteAllText($testSource,$changed,(New-Object Text.UTF8Encoding($true)))
$fixture=@'
from http.server import BaseHTTPRequestHandler, HTTPServer
import sys
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'{"status":"ok"}')
    def log_message(self, *args): pass
HTTPServer(('127.0.0.1', int(sys.argv[1])), Handler).serve_forever()
'@
Set-Content -LiteralPath (Join-Path $testBase 'http-fixture.py') -Value $fixture -Encoding ASCII
. $testSource -Mode Library -Root $testBase -Runtime $testRuntime
function Wait-AllStatus([string]$status,[int]$timeout=45) {
    $deadline=[DateTime]::UtcNow.AddSeconds($timeout)
    do {
        $states=Get-DashboardStates
        if (@($states.Values | Where-Object Status -eq $status).Count -eq 5) { return }
        $bad=@($states.Values | Where-Object Status -eq 'error')
        if ($bad.Count) { throw ($bad.Message -join '; ') }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $deadline)
    throw ('Timeout esperando cinco servidores '+$status)
}
try {
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $result=Request-StartAll
    $clock.Stop()
    Assert ($result.Started -eq 5) 'Iniciar todos não solicitou cinco projetos.'
    Assert ($clock.Elapsed.TotalSeconds -lt 10) 'Iniciar todos bloqueou aguardando o primeiro projeto.'
    Wait-AllStatus 'online'
    Write-Output 'PASS: Iniciar todos inicia 5 supervisores e 10 servidores simultaneos.'
    $again=Request-StartAll
    Assert ($again.Existing -eq 5 -and $again.Started -eq 0) 'Iniciar todos duplicou processos.'
    Write-Output 'PASS: clicar novamente preserva os cinco servidores existentes.'
    $first=$script:Profiles[0]
    $null=Request-Stop $first
    $deadline=[DateTime]::UtcNow.AddSeconds(20)
    do { Start-Sleep -Milliseconds 250; $states=Get-DashboardStates } while ($states[$first.Key].Status -ne 'paused' -and [DateTime]::UtcNow -lt $deadline)
    Assert ($states[$first.Key].Status -eq 'paused') 'Pausa individual falhou.'
    Assert (@($states.Values | Where-Object Status -eq 'online').Count -eq 4) 'Pausa individual afetou outro servidor.'
    Write-Output 'PASS: pausar um projeto mantem os outros quatro online.'
    $null=Request-Start $first
    Wait-AllStatus 'online'
    $count=Request-StopAll
    Assert ($count -eq 5) 'Pausar todos não solicitou cinco paradas.'
    Wait-AllStatus 'paused'
    foreach ($p in $script:Profiles) { Assert (-not (Test-Port $p.Web) -and -not (Test-Port $p.Api)) 'Uma porta permaneceu aberta.' }
    Write-Output 'PASS: Pausar todos encerra os 10 servidores e libera as portas.'
} finally {
    $null=Request-StopAll
    foreach ($p in $script:Profiles) {
        $worker=Get-Worker (Read-State $p)
        if ($worker -and -not $worker.WaitForExit(5000)) { Stop-Process -Id $worker.Id -ErrorAction SilentlyContinue }
    }
}
Write-Output ('Artefatos: '+$testBase)
