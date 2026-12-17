from datetime import timedelta
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.core.cache import cache
from django.db import IntegrityError, transaction
from django.test import TestCase, override_settings
from django.utils import timezone
from rest_framework.test import APIClient

from .models import AuditLog, Convidado, Evento


@override_settings(AXES_ENABLED=False)
class ApiTests(TestCase):
    @classmethod
    def setUpTestData(cls):
        cls.staff = get_user_model().objects.create_user('gestor', password='Test-only-password!52', is_staff=True)
        cls.reception = get_user_model().objects.create_user('recepcao', password='Test-only-password!52')
        cls.event = Evento.objects.create(nome='Encontro', local='Sala A', data='2026-12-17', hora_inicio='09:00', hora_fim='11:00')
        cls.guest = Convidado.objects.create(nome='Ana Lima', evento=cls.event)

    def setUp(self):
        cache.clear()
        self.client = APIClient()

    def test_anonymous_cannot_read_or_write(self):
        for path in ['/api/eventos/', '/api/convidados/', '/api/eventos/resumo/']:
            self.assertEqual(self.client.get(path).status_code, 403)
        self.assertEqual(self.client.post('/api/eventos/', {}).status_code, 403)

    def test_session_and_health_are_public_and_private_cache(self):
        response = self.client.get('/api/auth/session/')
        self.assertIsNone(response.data['user'])
        self.assertTrue(response.data['csrfToken'])
        self.assertIn('no-store', response['Cache-Control'])
        self.assertEqual(self.client.get('/api/health/').data, {'status': 'ok'})

    def test_health_does_not_leak_failure(self):
        with patch('eventos.views.cache.get', side_effect=ConnectionError('secret endpoint')):
            response = self.client.get('/api/health/')
        self.assertEqual(response.status_code, 503)
        self.assertNotIn('secret', str(response.data))

    def test_csrf_required_for_login(self):
        client = APIClient(enforce_csrf_checks=True)
        self.assertEqual(client.post('/api/auth/login/', {'username': 'gestor', 'password': 'Test-only-password!52'}).status_code, 403)

    def test_login_rotates_csrf_and_logout_requires_csrf(self):
        client = APIClient(enforce_csrf_checks=True)
        token = client.get('/api/auth/session/').data['csrfToken']
        result = client.post('/api/auth/login/', {'username': 'gestor', 'password': 'Test-only-password!52'}, HTTP_X_CSRFTOKEN=token)
        self.assertEqual(result.status_code, 200)
        self.assertNotEqual(token, result.data['csrfToken'])
        self.assertTrue(result.data['user']['is_staff'])
        self.assertEqual(client.post('/api/auth/logout/').status_code, 403)
        self.assertEqual(client.post('/api/auth/logout/', HTTP_X_CSRFTOKEN=result.data['csrfToken']).status_code, 204)
        self.assertIsNone(client.get('/api/auth/session/').data['user'])

    def test_write_requires_csrf(self):
        client = APIClient(enforce_csrf_checks=True)
        client.force_login(self.staff, backend='django.contrib.auth.backends.ModelBackend')
        self.assertEqual(client.post('/api/eventos/', {}).status_code, 403)

    def test_reception_can_read_but_cannot_manage(self):
        self.client.force_authenticate(self.reception)
        self.assertEqual(self.client.get('/api/eventos/').status_code, 200)
        for path in ['/api/eventos/', '/api/convidados/']:
            self.assertEqual(self.client.post(path, {}).status_code, 403)
        self.assertEqual(self.client.patch(f'/api/convidados/{self.guest.pk}/', {'nome': 'Outra'}).status_code, 403)
        self.assertEqual(self.client.delete(f'/api/eventos/{self.event.pk}/').status_code, 403)

    def test_check_in_idempotent_and_audited(self):
        self.client.force_authenticate(self.reception)
        path = f'/api/convidados/{self.guest.pk}/presenca/'
        first = self.client.post(path, {'presente': True}, format='json')
        second = self.client.post(path, {'presente': True}, format='json')
        self.assertEqual(first.status_code, 200)
        self.assertEqual(first.data['hora_chegada'], second.data['hora_chegada'])
        self.assertEqual(AuditLog.objects.filter(action='check_in').count(), 1)
        undo = self.client.post(path, {'presente': False}, format='json')
        self.assertFalse(undo.data['presente'])
        self.assertIsNone(undo.data['hora_chegada'])
        self.assertEqual(AuditLog.objects.filter(action='undo_check_in').count(), 1)

    def test_check_in_rejects_non_boolean(self):
        self.client.force_authenticate(self.reception)
        for value in ['true', 1, None, []]:
            self.assertEqual(self.client.post(f'/api/convidados/{self.guest.pk}/presenca/', {'presente': value}, format='json').status_code, 400)

    def test_filters_search_pagination_and_summary(self):
        self.client.force_authenticate(self.staff)
        other = Evento.objects.create(nome='Outro', local='Sala B', data='2026-12-18', hora_inicio='10:00', hora_fim='12:00')
        Convidado.objects.create(nome='Outra pessoa', evento=other)
        self.client.post(f'/api/convidados/{self.guest.pk}/presenca/', {'presente': True}, format='json')
        response = self.client.get('/api/convidados/', {'evento': self.event.pk, 'search': 'Ana', 'presente': 'true'})
        self.assertEqual(response.data['count'], 1)
        self.assertEqual(response.data['results'][0]['id'], self.guest.pk)
        summary = self.client.get('/api/eventos/resumo/', {'data': '2026-12-17'})
        self.assertEqual(summary.data, {'eventos': 1, 'convidados': 1, 'presentes': 1})
        page = self.client.get('/api/eventos/', {'page_size': 1})
        self.assertEqual(len(page.data['results']), 1)
        self.assertIsNotNone(page.data['next'])

    def test_invalid_filters_return_400(self):
        self.client.force_authenticate(self.staff)
        for path in ['/api/eventos/?data=invalid', '/api/convidados/?evento=-1', '/api/convidados/?evento=999999999999999999999', '/api/convidados/?presente=yes']:
            self.assertEqual(self.client.get(path).status_code, 400)

    def test_staff_creation_and_overlap_validation(self):
        self.client.force_authenticate(self.staff)
        payload = {'nome': 'Novo', 'local': 'sala a', 'data': '2026-12-17', 'hora_inicio': '10:00', 'hora_fim': '12:00'}
        self.assertEqual(self.client.post('/api/eventos/', payload).status_code, 400)
        payload['hora_inicio'] = '11:00'
        result = self.client.post('/api/eventos/', payload)
        self.assertEqual(result.status_code, 201)
        self.assertTrue(AuditLog.objects.filter(entity_id=result.data['id'], action='create').exists())

    def test_invalid_times_and_missing_end(self):
        self.client.force_authenticate(self.staff)
        payload = {'nome': 'Novo', 'local': 'Sala B', 'data': '2026-12-17', 'hora_inicio': '12:00', 'hora_fim': '11:00'}
        self.assertEqual(self.client.post('/api/eventos/', payload).status_code, 400)
        del payload['hora_fim']
        self.assertEqual(self.client.post('/api/eventos/', payload).status_code, 400)

    def test_guest_cannot_move_or_forge_arrival(self):
        self.client.force_authenticate(self.staff)
        other = Evento.objects.create(nome='Outro', local='Sala B', data='2026-12-18', hora_inicio='10:00', hora_fim='12:00')
        self.assertEqual(self.client.patch(f'/api/convidados/{self.guest.pk}/', {'evento': other.pk}).status_code, 400)
        response = self.client.patch(f'/api/convidados/{self.guest.pk}/', {'presente': True}, format='json')
        self.assertFalse(response.data['presente'])

    def test_database_rejects_inconsistent_attendance(self):
        with self.assertRaises(IntegrityError), transaction.atomic():
            Convidado.objects.filter(pk=self.guest.pk).update(presente=True, hora_chegada=None)

    def test_audit_survives_event_deletion(self):
        self.client.force_authenticate(self.staff)
        self.assertEqual(self.client.delete(f'/api/eventos/{self.event.pk}/').status_code, 204)
        self.assertTrue(AuditLog.objects.filter(entity_id=self.event.pk, action='delete').exists())


class LoginProtectionTests(TestCase):
    def setUp(self):
        cache.clear()
        get_user_model().objects.create_user('locked', password='Test-only-password!52')

    def test_lockout_blocks_correct_password_after_failures(self):
        client = APIClient()
        for _ in range(5):
            result = client.post('/api/auth/login/', {'username': 'locked', 'password': 'wrong'})
        self.assertEqual(result.status_code, 429)
        result = client.post('/api/auth/login/', {'username': 'locked', 'password': 'Test-only-password!52'})
        self.assertEqual(result.status_code, 429)
        self.assertEqual(result['Retry-After'], '900')

    def test_lockout_expires(self):
        from axes.models import AccessAttempt
        client = APIClient()
        for _ in range(5):
            client.post('/api/auth/login/', {'username': 'locked', 'password': 'wrong'})
        AccessAttempt.objects.update(attempt_time=timezone.now() - timedelta(minutes=16))
        self.assertEqual(client.post('/api/auth/login/', {'username': 'locked', 'password': 'Test-only-password!52'}).status_code, 200)
