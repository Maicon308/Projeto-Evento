$ErrorActionPreference='Stop'
$fixtureRoot=Get-ChildItem -LiteralPath $PSScriptRoot -Directory | Where-Object Name -like 'batch-test-*' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $fixtureRoot) { throw 'Execute test-batch.ps1 primeiro.' }
$fixtureScript=Join-Path $fixtureRoot.FullName 'central-test.ps1'
$fixtureRuntime=Join-Path $fixtureRoot.FullName '.central-servidores'
. $fixtureScript -Mode Library -Root $fixtureRoot.FullName -Runtime $fixtureRuntime
$Mode='Render'
$PreviewPath=Join-Path $fixtureRoot.FullName 'ui-test.png'
Show-Dashboard
function Wait-Ui($expectedCount,$status) {
    $deadline=[DateTime]::UtcNow.AddSeconds(45)
    do {
        Update-Dashboard
        if (@($script:ViewStates.Values | Where-Object Status -eq $status).Count -eq $expectedCount) { return }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $deadline)
    throw ('Evento da interface não produziu o estado '+$status)
}
try {
    $script:Window.FindName('StartAllButton').RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent)))
    Wait-Ui 5 'online'
    if ($script:Window.FindName('OnlineCount').Text -ne '05') { throw 'Contador visual incorreto.' }
    Write-Output 'PASS: clique real no botao Iniciar todos inicia os cinco projetos e atualiza o contador.'
    $script:Cards['fixture1'].Toggle.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent)))
    Wait-Ui 1 'paused'
    if ($script:ViewStates['fixture1'].Status -ne 'paused') { throw 'O cartao acionou o projeto errado.' }
    Write-Output 'PASS: botao do cartao pausa apenas o projeto correto.'
    $script:Window.FindName('PauseAllButton').RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent)))
    Wait-Ui 5 'paused'
    Write-Output 'PASS: botao Pausar todos encerra os projetos restantes.'
} finally { $null=Request-StopAll }
