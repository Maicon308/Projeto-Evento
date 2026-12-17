# Implantação opcional com Docker

O uso local padrão está no [README principal](../README.md). Esta alternativa não é necessária para iniciar no Windows.

## Iniciar com Docker

Instale e inicie o Docker Desktop com Docker Compose. No Windows, execute explicitamente o script opcional:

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

