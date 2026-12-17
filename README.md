# Flowork · Gestão de eventos

Sistema em português para organizar eventos, cadastrar convidados e registrar presenças. **Roda localmente no Windows sem Docker**, com inicialização semelhante ao projeto SDV.

## Iniciar

Requisitos: **Python 3.13** e **Node.js 24 ou superior** instalados no Windows. A primeira preparação precisa de internet para baixar as dependências.

Abra **`SERVIDORES.bat`** com dois cliques ou execute na pasta do projeto:

```powershell
.\SERVIDORES.bat
```

O inicializador prepara `.venv`, instala as dependências necessárias, aplica migrações, coleta os arquivos do painel e inicia os serviços em segundo plano. Depois abre **http://127.0.0.1:5187**. Ao iniciar novamente, reutiliza os processos saudáveis e as dependências já instaladas.

| Serviço | Endereço |
| --- | --- |
| Site e recepção | http://127.0.0.1:5187 |
| Agenda administrativa | http://127.0.0.1:5187/admin |
| Contas e painel Django | http://127.0.0.1:5187/admin/ |
| API local | http://127.0.0.1:8766/api/ |

As portas são diferentes das portas do SDV (5186/8765). Os serviços escutam apenas no próprio computador. O Vite encaminha API, painel e arquivos estáticos para o backend, mantendo uma única origem no navegador.

## Primeiro acesso

Quando ainda não existe um administrador ativo, a preparação cria **`admin-local` com senha aleatória** e grava o acesso em:

```text
.local/ACESSO-LOCAL.txt
```

Abra esse arquivo no seu computador para consultar a senha. Não há senha fixa no código ou nos logs. Contas existentes são preservadas; o arquivo é criado apenas quando uma nova conta local é necessária. Depois de trocar sua senha no painel, use a nova senha em vez do valor antigo desse arquivo.

O SQLite fica em `Backend/db.sqlite3`. A chave da instalação e as portas ficam em `.local/config.json`. Esses arquivos, as credenciais e os logs são ignorados pelo Git. Guarde o arquivo de configuração junto com os backups e não o publique.

## Encerrar e reiniciar

```powershell
.\PARAR_SERVIDORES.bat
.\SERVIDORES.bat
```

Encerrar preserva todos os dados. Os scripts verificam comando, caminho do projeto e horário de criação de cada processo antes de encerrá-lo, evitando atingir outro sistema ou um PID reutilizado. Uma porta ocupada por outro programa produz uma mensagem; o inicializador não encerra esse programa.

Opções úteis:

```powershell
# Iniciar sem abrir o navegador
.\scripts\Start-Local.ps1 -NoBrowser

# Somente preparar dependências, banco e acesso
.\scripts\Start-Local.ps1 -PrepareOnly

# Trocar as portas, após encerrar os serviços
.\scripts\Start-Local.ps1 -FrontendPort 5188 -BackendPort 8767
```

O frontend atualiza alterações de código automaticamente. Após editar código Python, encerre e inicie novamente. Atualizações no lock de dependências do frontend disparam uma nova instalação; as versões Python são verificadas contra `requirements-local.lock`.

## Banco, backup e manutenção

O modo local usa **SQLite + cache em memória + Waitress**. Não exige PostgreSQL, Redis, Docker ou um servidor instalado à parte. Waitress usa um worker para serializar o acesso local ao SQLite. A preparação faz backup antes de aplicar migrações pendentes a um banco existente e nunca recria ou limpa o banco.

Faça um backup manual consistente:

```powershell
.\.venv\Scripts\python.exe scripts/setup_local.py --backup
```

Os backups ficam em `.local/backups/`; copie-os para um destino protegido fora do computador. Para restaurar, encerre os servidores, preserve o banco atual com outro nome e copie o backup escolhido para `Backend/db.sqlite3`. Inicie novamente e confira seus eventos e convidados. Não substitua o banco enquanto ele estiver aberto.

Use `manage_local.py` para executar comandos no **mesmo banco e configuração do inicializador**:

```powershell
# Criar outra conta administrativa interativamente
.\.venv\Scripts\python.exe scripts/manage_local.py createsuperuser

# Trocar a senha de uma conta
.\.venv\Scripts\python.exe scripts/manage_local.py changepassword admin-local

# Desbloquear tentativas de login
.\.venv\Scripts\python.exe scripts/manage_local.py axes_reset

# Verificação do Django
.\.venv\Scripts\python.exe scripts/manage_local.py check
```

Os comandos locais ignoram configurações externas de PostgreSQL/Redis e selecionam explicitamente o SQLite do projeto. Um banco remoto antigo não é importado automaticamente. Caso existam dados legados de presença inconsistentes, a migração interrompe e informa a necessidade de revisão, sem inventar horários.

## Permissões e segurança

- Conta ativa sem `is_staff`: consulta eventos e convidados, confirma e desfaz presenças.
- Conta com `is_staff`: também gerencia cadastros pela API e pela interface. Para gerenciar contas no painel Django, use superusuário ou atribua as permissões necessárias.
- Sessão em cookie HttpOnly, proteção CSRF inclusive no login, bloqueio após cinco falhas por usuário ou IP e auditoria das alterações via API.
- Todas as contas compartilham os eventos deste espaço; não há isolamento por organização.
- O acesso local usa HTTP em loopback. Para hospedagem pública, use a configuração de produção com HTTPS descrita em [docs/DOCKER.md](docs/DOCKER.md). Os scripts locais não são destinados à exposição na internet.

Mais detalhes em [SECURITY.md](SECURITY.md).

## Diagnóstico

Consulte `.local/backend-error.log`, `.local/frontend-error.log` e os arquivos `.log` correspondentes. Os scripts mostram erros de dependências, migração ou porta ocupada antes de anunciar sucesso. Encerre os serviços antes de mover a pasta do projeto; os atalhos resolvem os caminhos a partir da própria localização.

Se uma atualização falhar, corrija a causa indicada e abra `SERVIDORES.bat` novamente. Para confirmar o fluxo local em uma instalação com as credenciais iniciais válidas:

```powershell
.\scripts\Test-Local.ps1
```

Esse teste verifica o site, a API, CSRF, login/logout, o painel administrativo, seus arquivos estáticos e a inicialização repetida sem duplicar processos. Não altera seus eventos nem convidados.

## Verificações de desenvolvimento

```powershell
.\.venv\Scripts\python.exe scripts/manage_local.py test eventos
.\.venv\Scripts\python.exe scripts/manage_local.py makemigrations --check --dry-run
cd Frontend
npm run lint
npm run build
npx playwright install chromium
npm run test:e2e
```

Os testes de navegador usam banco descartável `.artifacts/flowork-e2e.sqlite3` e portas 18765/15731, separados dos dados locais. A pipeline verifica o modo nativo no Windows, o backend em PostgreSQL, os fluxos de navegador, as dependências e a implantação opcional em contêineres. Os testes específicos de concorrência PostgreSQL são ignorados na execução SQLite local.

Os requisitos locais ficam em `Backend/requirements-local.txt` e `requirements-local.lock`. Os arquivos `requirements.txt` e `requirements.lock` acrescentam drivers e servidor para a alternativa de produção. Não é necessário instalar esses componentes adicionais para usar `SERVIDORES.bat`.
