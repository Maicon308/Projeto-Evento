from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from unittest import skipUnless

from django.contrib.auth import get_user_model
from django.db import connection, connections
from django.test import TransactionTestCase, override_settings
from rest_framework.test import APIClient

from .models import AuditLog, Convidado, Evento


@skipUnless(connection.vendor == 'postgresql', 'Requires PostgreSQL row/advisory locks')
@override_settings(AXES_ENABLED=False)
class ConcurrentWritesTests(TransactionTestCase):
    def setUp(self):
        self.user = get_user_model().objects.create_user('concurrent', is_staff=True)

    def run_parallel(self, path, payload):
        barrier = Barrier(2)

        def request():
            try:
                client = APIClient()
                client.force_authenticate(self.user)
                barrier.wait(timeout=10)
                result = client.post(path, payload, format='json')
                return result.status_code, result.data
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            return list(pool.map(lambda _: request(), range(2)))

    def test_overlapping_events_cannot_be_created_concurrently(self):
        results = self.run_parallel('/api/eventos/', {
            'nome': 'Concorrente', 'local': 'Sala A', 'data': '2027-02-01',
            'hora_inicio': '09:00', 'hora_fim': '11:00',
        })
        self.assertEqual(sorted(status for status, _ in results), [201, 400])
        self.assertEqual(Evento.objects.count(), 1)

    def test_simultaneous_check_in_keeps_first_arrival(self):
        event = Evento.objects.create(nome='Encontro', local='Sala A', data='2027-02-01', hora_inicio='09:00', hora_fim='11:00')
        guest = Convidado.objects.create(nome='Pessoa', evento=event)
        results = self.run_parallel(f'/api/convidados/{guest.pk}/presenca/', {'presente': True})
        self.assertEqual([status for status, _ in results], [200, 200])
        self.assertEqual(results[0][1]['hora_chegada'], results[1][1]['hora_chegada'])
        self.assertEqual(AuditLog.objects.filter(action='check_in').count(), 1)
