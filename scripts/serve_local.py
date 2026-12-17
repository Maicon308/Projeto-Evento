"""Loopback-only Waitress server with one worker for SQLite transaction safety."""
import sys

from local_runtime import BACKEND, configure

config = configure()
sys.path.insert(0, str(BACKEND))

from django.core.wsgi import get_wsgi_application
from waitress import serve

serve(get_wsgi_application(), host='127.0.0.1', port=config['backend_port'],
      threads=1, max_request_body_size=1024 * 1024, channel_timeout=30,
      ident='Flowork', expose_tracebacks=False)
