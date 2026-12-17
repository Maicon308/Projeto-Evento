"""Configuration shared by local setup, maintenance and the Windows server."""
import json
import os
import secrets
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BACKEND = ROOT / 'Backend'
STATE = ROOT / '.local'
CONFIG = STATE / 'config.json'
DATABASE = BACKEND / 'db.sqlite3'


def load_config(frontend_port=None, backend_port=None):
    STATE.mkdir(exist_ok=True)
    if CONFIG.exists():
        config = json.loads(CONFIG.read_text(encoding='utf-8'))
    else:
        config = {'secret_key': secrets.token_urlsafe(64),
                  'frontend_port': 5187, 'backend_port': 8766}
    if frontend_port is not None:
        config['frontend_port'] = frontend_port
    if backend_port is not None:
        config['backend_port'] = backend_port
    for key in ('frontend_port', 'backend_port'):
        if type(config.get(key)) is not int or not 1024 <= config[key] <= 65535:
            raise ValueError(f'Porta inválida em {CONFIG.name}: {key}.')
    if config['frontend_port'] == config['backend_port']:
        raise ValueError('Frontend e backend precisam de portas diferentes.')
    if not isinstance(config.get('secret_key'), str) or len(config['secret_key']) < 50:
        raise ValueError('Chave local inválida. Restaure .local/config.json do backup.')
    content = json.dumps(config, indent=2) + '\n'
    if not CONFIG.exists() or CONFIG.read_text(encoding='utf-8') != content:
        temporary = CONFIG.with_suffix('.tmp')
        temporary.write_text(content, encoding='utf-8')
        temporary.replace(CONFIG)
    return config


def configure(config=None):
    config = config or load_config()
    port = config['frontend_port']
    # Explicit settings keep a local start away from production databases and proxies.
    os.environ.update({
        'DJANGO_SETTINGS_MODULE': 'evento_backend.settings',
        'DJANGO_ENV': 'local', 'DJANGO_DEBUG': 'false',
        'DJANGO_SECRET_KEY': config['secret_key'],
        'DJANGO_ALLOWED_HOSTS': 'localhost,127.0.0.1',
        'CORS_ALLOWED_ORIGINS': f'http://127.0.0.1:{port},http://localhost:{port}',
        'DB_ENGINE': 'sqlite', 'SQLITE_PATH': str(DATABASE),
        'REDIS_URL': '', 'TRUST_PROXY': 'false',
    })
    return config
