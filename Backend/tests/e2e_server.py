"""Isolated browser-test server. Never touches the configured application database."""
import os
import sys
from pathlib import Path

backend = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(backend))
artifacts = backend.parent / '.artifacts'
artifacts.mkdir(exist_ok=True)
os.environ.update({
    'DJANGO_SETTINGS_MODULE': 'evento_backend.settings', 'DJANGO_ENV': 'local',
    'DJANGO_DEBUG': 'true', 'DB_ENGINE': 'sqlite', 'REDIS_URL': '',
    'SQLITE_PATH': str(artifacts / 'flowork-e2e.sqlite3'),
    'DJANGO_ALLOWED_HOSTS': '127.0.0.1,localhost', 'TRUST_PROXY': 'false',
    'CORS_ALLOWED_ORIGINS': 'http://127.0.0.1:15731',
})
import django
django.setup()
from django.contrib.auth import get_user_model
from django.core.management import call_command
from django.utils import timezone
from eventos.models import Convidado, Evento

call_command('migrate', interactive=False, verbosity=0)
call_command('flush', interactive=False, verbosity=0)
for name, staff in [('e2e-admin', True), ('e2e-reception', False)]:
    get_user_model().objects.create_user(name, password='E2e-only-password!52', is_staff=staff)
for name, place, start, end in [
    ('Conexões que transformam', 'Auditório principal', '09:00', '11:00'),
    ('Design para o futuro', 'Sala Aurora', '14:00', '16:00'),
    ('Café com empreendedores', 'Espaço Jardim', '16:30', '18:00'),
]:
    event = Evento.objects.create(nome=name, local=place, data=timezone.localdate(), hora_inicio=start, hora_fim=end, palestrante='Equipe Flowork')
    for guest in ['Ana Lima', 'Bruno Costa', 'Carla Mendes']:
        Convidado.objects.create(nome=guest, evento=event)
call_command('runserver', '127.0.0.1:18765', use_reloader=False)
