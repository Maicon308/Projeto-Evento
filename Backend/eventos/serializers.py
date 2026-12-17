from django.db.models import Q
from django.db import connection
from rest_framework import serializers

from .models import Convidado, Evento


class EventoSerializer(serializers.ModelSerializer):
    hora_fim = serializers.TimeField(required=True, allow_null=False)
    total_convidados = serializers.IntegerField(read_only=True)
    total_presentes = serializers.IntegerField(read_only=True)

    class Meta:
        model = Evento
        fields = ['id', 'nome', 'local', 'data', 'hora_inicio', 'hora_fim',
                  'palestrante', 'total_convidados', 'total_presentes']

    def validate(self, attrs):
        # ATOMIC_REQUESTS keeps this lock through validation and persistence.
        if connection.vendor == 'postgresql':
            with connection.cursor() as cursor:
                cursor.execute('SELECT pg_advisory_xact_lock(847201)')
        def value(field):
            return attrs.get(field, getattr(self.instance, field, None))

        inicio, fim = value('hora_inicio'), value('hora_fim')
        if fim is None:
            raise serializers.ValidationError({'hora_fim': 'Informe o horário de término deste evento.'})
        if inicio is not None and inicio >= fim:
            raise serializers.ValidationError({'hora_fim': 'O término deve ser depois do início, no mesmo dia.'})
        conflitos = Evento.objects.filter(
            data=value('data'), local__iexact=value('local'), hora_inicio__lt=fim,
        ).filter(Q(hora_fim__gt=inicio) | Q(hora_fim__isnull=True))
        if self.instance:
            conflitos = conflitos.exclude(pk=self.instance.pk)
        if conflitos.exists():
            raise serializers.ValidationError({'local': 'Já existe um evento nesse local durante o período informado.'})
        return attrs


class ConvidadoSerializer(serializers.ModelSerializer):
    class Meta:
        model = Convidado
        fields = ['id', 'nome', 'evento', 'presente', 'hora_chegada']
        read_only_fields = ['presente', 'hora_chegada']

    def validate_evento(self, value):
        if self.instance and self.instance.evento_id != value.pk:
            raise serializers.ValidationError('Não é possível transferir um convidado para outro evento.')
        return value
