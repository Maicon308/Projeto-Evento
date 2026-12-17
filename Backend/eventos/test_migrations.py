from django.db import connection
from django.db.migrations.executor import MigrationExecutor
from django.test import TransactionTestCase


class LegacyMigrationTests(TransactionTestCase):
    old_target = [('eventos', '0002_alter_convidado_evento_alter_convidado_hora_chegada_and_more')]
    new_target = [('eventos', '0004_auditlog_convidado_eventos_con_evento__55c56f_idx_and_more')]

    def test_existing_event_keeps_time_and_unknown_end(self):
        executor = MigrationExecutor(connection)
        executor.migrate(self.old_target)
        try:
            apps = executor.loader.project_state(self.old_target).apps
            event = apps.get_model('eventos', 'Evento').objects.create(
                nome='Evento legado', local='Sala antiga', data='2025-10-28', hora='09:30', palestrante='Nome',
            )
            guest = apps.get_model('eventos', 'Convidado').objects.create(nome='Convidado legado', evento_id=event.pk)
            executor = MigrationExecutor(connection)
            executor.migrate(self.new_target)
            current = executor.loader.project_state(self.new_target).apps
            migrated = current.get_model('eventos', 'Evento').objects.get(pk=event.pk)
            self.assertEqual(str(migrated.hora_inicio), '09:30:00')
            self.assertIsNone(migrated.hora_fim)
            self.assertTrue(current.get_model('eventos', 'Convidado').objects.filter(pk=guest.pk, evento_id=event.pk).exists())
        finally:
            MigrationExecutor(connection).migrate(self.new_target)
