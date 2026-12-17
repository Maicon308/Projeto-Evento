"""Idempotent local preparation; creates no shared or hard-coded credentials."""
import argparse
import importlib.metadata
import json
import secrets
import sqlite3
import sys
from datetime import datetime, timezone

from local_runtime import BACKEND, DATABASE, ROOT, STATE, configure, load_config


def dependencies_ready():
    for line in (BACKEND / 'requirements-local.lock').read_text(encoding='utf-8').splitlines():
        if not line or line.startswith('#'):
            continue
        name, version = line.split('==')
        try:
            if importlib.metadata.version(name) != version:
                return False
        except importlib.metadata.PackageNotFoundError:
            return False
    return True


def backup_database():
    if not DATABASE.exists() or not DATABASE.stat().st_size:
        return None
    destination = STATE / 'backups'
    destination.mkdir(exist_ok=True)
    name = f"flowork-{datetime.now(timezone.utc):%Y%m%d-%H%M%S-%f}.sqlite3"
    target = destination / name
    # sqlite3.backup includes committed data even when a WAL journal exists.
    with sqlite3.connect(str(DATABASE)) as source, sqlite3.connect(str(target)) as backup:
        source.backup(backup)
    print(f'Backup salvo em {target.relative_to(ROOT)}')
    return target


def prepare():
    import django
    django.setup()
    from django.contrib.auth import get_user_model
    from django.core.management import call_command
    from django.db import connection, transaction
    from django.db.migrations.executor import MigrationExecutor

    executor = MigrationExecutor(connection)
    pending = executor.migration_plan(executor.loader.graph.leaf_nodes())
    if pending:
        backup_database()
        call_command('migrate', interactive=False, verbosity=1)
    call_command('check')
    call_command('collectstatic', interactive=False, verbosity=0)

    users = get_user_model()
    if not users.objects.filter(is_superuser=True, is_active=True).exists():
        username = 'admin-local'
        while users.objects.filter(username=username).exists():
            username = f'admin-local-{secrets.token_hex(3)}'
        password = secrets.token_urlsafe(24)
        access = STATE / 'ACESSO-LOCAL.txt'
        with transaction.atomic():
            users.objects.create_superuser(username=username, password=password, email='')
            access.write_text(
                'Acesso exclusivo desta instalação local. Não publique este arquivo.\n'
                f'Usuário: {username}\nSenha: {password}\n'
                'Troque a senha no painel /admin/ se desejar.\n', encoding='utf-8',
            )
        print('Acesso inicial criado. Consulte .local/ACESSO-LOCAL.txt.')
    else:
        print('Conta administrativa existente preservada.')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check-dependencies', action='store_true')
    parser.add_argument('--configure-only', action='store_true')
    parser.add_argument('--backup', action='store_true')
    parser.add_argument('--frontend-port', type=int)
    parser.add_argument('--backend-port', type=int)
    args = parser.parse_args()
    if args.check_dependencies:
        return 0 if dependencies_ready() else 10
    config = load_config(args.frontend_port, args.backend_port)
    if args.configure_only:
        print(json.dumps({key: config[key] for key in ('frontend_port', 'backend_port')}))
        return 0
    configure(config)
    sys.path.insert(0, str(BACKEND))
    if args.backup:
        if backup_database() is None:
            print('Ainda não há banco local para copiar.')
    else:
        prepare()
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
