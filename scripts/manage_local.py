"""Run Django maintenance against the same isolated settings as SERVIDORES.bat."""
import sys

from local_runtime import BACKEND, configure

configure()
sys.path.insert(0, str(BACKEND))

from django.core.management import execute_from_command_line

execute_from_command_line(sys.argv)
