from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [('eventos', '0002_alter_convidado_evento_alter_convidado_hora_chegada_and_more')]
    operations = [
        migrations.RenameField(model_name='evento', old_name='hora', new_name='hora_inicio'),
        migrations.AlterField(model_name='evento', name='hora_inicio', field=models.TimeField(verbose_name='Horário de início')),
        migrations.AddField(model_name='evento', name='hora_fim', field=models.TimeField(null=True, blank=True, verbose_name='Horário de término')),
        migrations.AlterField(model_name='evento', name='palestrante', field=models.CharField(blank=True, max_length=255, verbose_name='Palestrante')),
        migrations.AlterField(model_name='evento', name='nome', field=models.CharField(max_length=255, verbose_name='Nome do evento')),
        migrations.AlterField(model_name='evento', name='data', field=models.DateField(verbose_name='Data do evento')),
        migrations.AlterField(model_name='convidado', name='nome', field=models.CharField(max_length=255, verbose_name='Nome do convidado')),
        migrations.AlterField(model_name='convidado', name='presente', field=models.BooleanField(default=False, verbose_name='Presença confirmada')),
        migrations.AlterField(model_name='convidado', name='hora_chegada', field=models.DateTimeField(null=True, blank=True, verbose_name='Hora da chegada')),
        migrations.AlterModelOptions(name='evento', options={'ordering': ['data', 'hora_inicio', 'id']}),
        migrations.AlterModelOptions(name='convidado', options={'ordering': ['nome', 'id']}),
        migrations.AddConstraint(model_name='evento', constraint=models.CheckConstraint(condition=models.Q(hora_fim__isnull=True) | models.Q(hora_fim__gt=models.F('hora_inicio')), name='evento_horarios_validos')),
    ]
