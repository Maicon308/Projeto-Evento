# Segurança

Não publique credenciais, dumps, dados de convidados ou detalhes de uma vulnerabilidade ainda não corrigida em issues públicas. Use a opção privada **Report a vulnerability** do GitHub quando habilitada, ou entre em contato privado com o mantenedor.

O sistema usa sessão Django em cookie HttpOnly, proteção CSRF inclusive no login, bloqueio de autenticação com django-axes e autorização no servidor. Contas da recepção não podem editar cadastros. HTTPS e cookies seguros dependem de `DJANGO_ENV=production` e do domínio configurado. O ambiente Docker local usa HTTP apenas em loopback.

`SERVIDORES.bat` usa o modo nativo local: Vite e Waitress escutam somente em `127.0.0.1`, com SQLite e cache em memória. `.local/config.json` contém uma chave aleatória e `.local/ACESSO-LOCAL.txt` contém a senha inicial aleatória; ambos ficam fora do Git. Proteja esses arquivos e o banco com as permissões da sua conta Windows. A inicialização preserva contas existentes e não habilita acesso pela rede. Não exponha o Vite nem os scripts locais na internet.

Os testes e as auditorias automatizadas reduzem regressões e detectam vulnerabilidades conhecidas; não são uma certificação nem garantia de ausência de falhas. Não há MFA nem isolamento por organização nesta versão. Proteja a conta administrativa e restrinja o acesso à hospedagem e aos backups.

O repositório inicial continha uma chave Django de desenvolvimento no código. Qualquer instalação que tenha usado essa chave deve gerar uma nova chave e encerrar as sessões antigas antes de publicar. Segredos antigos continuam no histórico Git, por isso removê-los do código não substitui a rotação.

Para atualizar dependências, mantenha os arquivos de requisitos e locks consistentes, execute os testes, `pip-audit -r Backend/requirements.lock` e `npm audit --prefix Frontend`. Promova `dev` para `main` somente após os checks. Configure proteção de branches e revisão conforme as permissões da sua conta GitHub.
