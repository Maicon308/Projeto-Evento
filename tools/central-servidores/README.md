# Nexus — central de servidores locais

Janela gráfica para iniciar, pausar e abrir os projetos locais do Windows. O
botão **Iniciar todos** executa os cinco projetos em paralelo; **Pausar todos**
encerra os processos iniciados pela central. Cada cartão também oferece controles
individuais, reinício e consulta aos logs.

## Usar

Copie somente `iniciar servidor.bat` desta pasta para `C:\Projetos` e abra-o com
dois cliques. Não execute a cópia dentro de `tools/central-servidores`: os projetos
precisam estar ao lado do `.bat`.

O arquivo usa o Windows PowerShell 5.1 e o WPF do Windows, sem instalar bibliotecas
para a interface. Os projetos continuam usando seus próprios ambientes e
iniciadores. A pasta `.central-servidores`, criada junto ao `.bat`, guarda o
código extraído, os logs e o estado dos processos; ela não deve ser versionada.

| Projeto | Pasta | Site | API |
| --- | --- | --- | --- |
| Barbearia | `Barbearia` | 3000 | 8001 |
| ERP Coopertinga | `ERP Coopertinga` | 3100 | 8100 |
| Flowork | `Projeto Evento` | 5187 | 8766 |
| SDV Reciclagem | `SDV Reciclagem` | 5186 | 8765 |
| Iris | `Sistema Oftalmologico` | 5173 | 8017 |

As portas do Flowork respeitam `Projeto Evento/.local/config.json`, quando esse
arquivo existe. A pasta de backups não aparece na central.

Um projeto iniciado fora da central é identificado pelas portas e pode ser aberto
no navegador. Para controlar sua pausa e reinício pela central, encerre primeiro
seu iniciador anterior. A central não encerra processos externos somente porque
ocupam uma porta. Fechar a janela mantém os servidores ativos; use **Pausar todos**
para encerrá-los.

## Gerar e validar

Execute nesta pasta, no Windows PowerShell:

```powershell
.\package.ps1
.\test-central.ps1
.\test-batch.ps1
.\test-ui.ps1
```

`package.ps1` reúne `core.ps1` e `dashboard.ps1` em `central.ps1` e gera o `.bat`
independente. Versione os fontes e o `.bat` gerado juntos.

Os testes precisam de Python no PATH e criam servidores HTTP temporários em
portas livres, sem usar os bancos dos projetos. Verificam o ciclo de vida,
conflitos de portas, processos externos, execução dos cinco projetos ao mesmo
tempo, pausa individual e os eventos dos botões da interface. Execute
`test-batch.ps1` antes de `test-ui.ps1` para preparar suas fixtures.

Para conferir os caminhos de uma instalação sem iniciar servidores:

```powershell
& 'C:\Projetos\iniciar servidor.bat' -Mode Check
```
