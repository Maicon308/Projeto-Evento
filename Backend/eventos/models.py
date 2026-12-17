from django.db import models
from django.conf import settings


class Evento(models.Model):
    nome = models.CharField('Nome do evento', max_length=255)
    local = models.CharField('Local', max_length=255)
    data = models.DateField('Data do evento')
    hora_inicio = models.TimeField('Horário de início')
    # Eventos antigos não informavam término; a migração preserva esse fato.
    hora_fim = models.TimeField('Horário de término', null=True, blank=True)
    palestrante = models.CharField('Palestrante', max_length=255, blank=True)

    class Meta:
        ordering = ['data', 'hora_inicio', 'id']
        indexes = [models.Index(fields=['data', 'hora_inicio'])]
        constraints = [models.CheckConstraint(
            condition=models.Q(hora_fim__isnull=True) | models.Q(hora_fim__gt=models.F('hora_inicio')),
            name='evento_horarios_validos',
        )]

    def __str__(self):
        return f'{self.nome} - {self.data}'


class Convidado(models.Model):
    nome = models.CharField('Nome do convidado', max_length=255)
    evento = models.ForeignKey(Evento, on_delete=models.CASCADE, related_name='convidados', verbose_name='Evento')
    presente = models.BooleanField('Presença confirmada', default=False)
    hora_chegada = models.DateTimeField('Hora da chegada', null=True, blank=True)

    class Meta:
        ordering = ['nome', 'id']
        indexes = [models.Index(fields=['evento', 'presente'])]
        constraints = [models.CheckConstraint(
            condition=(models.Q(presente=True, hora_chegada__isnull=False)
                       | models.Q(presente=False, hora_chegada__isnull=True)),
            name='convidado_presenca_consistente',
        )]

    def __str__(self):
        return self.nome


class AuditLog(models.Model):
    actor = models.ForeignKey(settings.AUTH_USER_MODEL, null=True, on_delete=models.SET_NULL)
    action = models.CharField(max_length=40)
    entity = models.CharField(max_length=30)
    entity_id = models.PositiveBigIntegerField()
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ['-created_at']
