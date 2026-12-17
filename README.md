# Flowork · Gestão de eventos

Aplicação em português para organizar eventos e receber convidados. React no frontend, Django REST Framework no backend; sessões autenticadas, permissões de administração/recepção, busca, paginação, indicadores e check-in auditado.

## Iniciar com Docker

Instale e inicie o Docker Desktop com Docker Compose. No Windows, execute `SERVIDORES.bat` ou:

```powershell
./scripts/Start-Docker.ps1
docker compose exec backend python manage.py createsuperuser
```

O script cria `.env` com segredos aleatórios quando o arquivo ainda não existe. Acesse **http://localhost:8080**. Não há conta ou senha padrão. O primeiro comando compila a interface, aplica as migrações e aguarda os serviços ficarem saudáveis.

Em Linux/macOS: copie `.env.example` para `.env`, preencha `DJANGO_SECRET_KEY`, `DB_PASSWORD` e `POSTGRES_ADMIN_PASSWORD` com valores aleatórios independentes e execute `docker compose up -d --build --wait`. Para gerar cada valor: `python -c "import secrets; print(secrets.token_urlsafe(48))"`.

```text
Navegador → Caddy → React estático
                 → Gunicorn / Django → PostgreSQL
                                     → Redis
```

Apenas o Caddy publica portas, restritas a `127.0.0.1` por padrão. Banco e cache ficam em uma rede interna. Migrações rodam em um serviço separado antes da API. Aplicação e proxy rodam sem root, com filesystem somente leitura; o PostgreSQL e os certificados usam volumes persistentes. A API usa um usuário PostgreSQL sem privilégios de superusuário; a senha administrativa não é repassada à API. As senhas de inicialização do PostgreSQL só se aplicam na criação do volume: em instalações existentes, faça a rotação no banco antes de alterar `.env`.

## Usuários e operação

- Acesse `/admin/` (com barra final) com um superusuário para administrar contas. A rota `/admin` sem barra é a agenda do frontend.
- Conta ativa sem `is_staff`: consulta eventos/convidados e registra/desfaz presença.
- Conta com `is_staff`: também cadastra/edita/exclui eventos e convidados pela API. No painel Django, atribua permissões de modelo conforme necessário.
- Todos os usuários ativos compartilham os eventos deste espaço; não há isolamento por organização.
- Cada alteração via API registra autor, ação, tipo e ID do registro. O painel Django possui seu próprio histórico. A auditoria não copia nomes de convidados e não é um registro inviolável contra administradores do banco.
- Após cinco falhas, o login é bloqueado por usuário **ou** IP durante 15 minutos; a proteção também cobre o painel Django. Desbloqueio administrativo: `docker compose exec backend python manage.py axes_reset`.
- A presença só muda pelo endpoint de check-in, que preserva a primeira chegada em requisições repetidas. Horários de início/fim são do mesmo dia. O PostgreSQL serializa a validação de conflitos de agenda na API.

## Comandos úteis

```sh
docker compose ps
docker compose logs --tail=100 backend web
docker compose stop
docker compose up -d --build --wait
docker compose exec backend python manage.py check
```

`docker compose down` preserva volumes. **`down --volumes` apaga os dados**; use apenas em ambientes descartáveis.

## Preparar hospedagem e HTTPS

Nenhum provedor é contratado por esta configuração. Em um servidor com Docker, configure DNS e portas 80/443 e ajuste `.env`:

```dotenv
DJANGO_ENV=production
DJANGO_ALLOWED_HOSTS=eventos.exemplo.com,localhost,127.0.0.1
CORS_ALLOWED_ORIGINS=https://eventos.exemplo.com
SITE_ADDRESS=eventos.exemplo.com
BIND_ADDRESS=0.0.0.0
HTTP_PORT=80
HTTPS_PORT=443
```

Mantenha segredos exclusivos da instalação. Execute `docker compose up -d --build --wait` e `docker compose exec backend python manage.py check --deploy --fail-level WARNING`. Caddy provisiona HTTPS quando o domínio resolve para o servidor. Em produção, Django exige chave longa, PostgreSQL e Redis, desativa debug e aplica cookies seguros, redirecionamento HTTPS e HSTS. Preserve `localhost,127.0.0.1` na lista para a verificação interna de saúde. `TRUST_PROXY` só deve ser ativado quando a API é acessível exclusivamente pelo proxy que reescreve os cabeçalhos.

Antes de mudar o domínio de produção, confirme acesso HTTPS e restauração de backup. HSTS inclui subdomínios: não use um domínio cujos subdomínios precisem servir HTTP.

## Backup e migração de dados

O stack inicia um **novo PostgreSQL**. Ele não importa automaticamente um SQLite/MySQL existente. Faça backup do banco antigo e mantenha o serviço anterior disponível até validar a migração.

Backup sem redirecionamento binário do PowerShell:

```sh
docker compose exec db pg_dump -U flowork -d flowork -Fc -f /tmp/flowork.dump
docker compose cp db:/tmp/flowork.dump ./backups/flowork.dump
```

Crie `backups/` antes de copiar; armazene cópias criptografadas fora do servidor e defina retenção. Para testar restauração, use **uma instalação descartável**, copie o dump para o contêiner do banco e execute `pg_restore -U flowork -d flowork --clean --if-exists /tmp/flowork.dump`. Isso substitui dados no banco de destino.

Para dados legados: faça backup, aplique as migrações no ambiente antigo, exporte com `manage.py dumpdata --natural-foreign --natural-primary --exclude contenttypes --exclude auth.permission --exclude sessions.session --output dados.json`, copie o arquivo para o novo ambiente e importe com `manage.py loaddata dados.json`. Conserve esse arquivo fora do Git: contém dados pessoais e hashes de senhas. Confira totais de eventos/convidados, contas e presenças antes de mudar o tráfego. Se usar MySQL como origem, instale seu driver `mysqlclient` separadamente.

Eventos antigos mantêm seu início; o término desconhecido permanece nulo até ser informado ao editar. A migração de consistência recusa convidados presentes sem hora de chegada, ou ausentes com hora de chegada. Revise esses registros no banco de origem antes de migrar, sem inventar horários. Sessões antigas não são exportadas: usuários precisam entrar novamente.

## Desenvolvimento sem Docker

Requisitos: Python 3.13 e Node.js 24. Crie um ambiente virtual `.venv`, instale `Backend/requirements.lock` e copie `Backend/.env.example` para `Backend/.env`. Em dois terminais:

```powershell
cd Backend
../.venv/Scripts/python.exe manage.py migrate
../.venv/Scripts/python.exe manage.py createsuperuser
../.venv/Scripts/python.exe manage.py runserver 127.0.0.1:8000
```

```powershell
cd Frontend
npm ci
npm run dev
```

Acesse http://127.0.0.1:5173. O Vite encaminha `/api` para Django, sem IP de rede fixo e sem tokens em localStorage. SQLite é apenas uma opção local; os testes de concorrência exigem PostgreSQL. `runserver` e Vite são ferramentas de desenvolvimento.

## Verificação

```powershell
cd Backend
../.venv/Scripts/python.exe manage.py test eventos
../.venv/Scripts/python.exe manage.py makemigrations --check --dry-run
cd ../Frontend
npm run lint
npm run build
npx playwright install chromium
npm run test:e2e
```

Os testes de navegador usam banco descartável `.artifacts/flowork-e2e.sqlite3` e portas 18765/15731. Nunca usam o banco configurado da aplicação. No Linux, use `.venv/bin/python`, ou defina `E2E_PYTHON`. Não exponha o servidor de testes: ele cria contas fictícias conhecidas.

O GitHub Actions verifica PostgreSQL, Redis, concorrência, CSRF, permissões, login, migrações, build, lint, auditoria de dependências, fluxos de navegador e inicialização dos contêineres. Dependabot propõe atualizações para `dev`; mantenha `requirements.txt` e `requirements.lock` coerentes. Os limites de requisições complementam o bloqueio de login; não substituem proteção de infraestrutura contra DDoS.

Referências: [checklist de implantação do Django](https://docs.djangoproject.com/en/5.2/howto/deployment/checklist/), [versões suportadas](https://www.djangoproject.com/download/), [ordem de inicialização do Compose](https://docs.docker.com/compose/how-tos/startup-order/).
