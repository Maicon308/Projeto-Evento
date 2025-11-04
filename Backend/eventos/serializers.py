from rest_framework import serializers
from .models import Evento, Convidado 

class EventoSerializer(serializers.ModelSerializer):
    class Meta:
        model = Evento
        fields = '__all__'

    def validate(self, data):
        """
        Verifica se há conflito de agendamento: o mesmo local não pode ser ocupado
        na mesma data e horário por eventos diferentes.
        """
        
        # 1. Captura os dados que serão validados, priorizando os dados do form (data)
        # Se for PUT/PATCH, usa o dado existente (self.instance) se o campo não estiver no 'data'
        data_evento = data.get('data', self.instance.data if self.instance else None)
        local = data.get('local', self.instance.local if self.instance else None)
        hora_inicio = data.get('hora_inicio', self.instance.hora_inicio if self.instance else None)
        hora_fim = data.get('hora_fim', self.instance.hora_fim if self.instance else None)

        # 2. Verifica se as horas de início e fim são válidas
        if hora_inicio >= hora_fim:
            raise serializers.ValidationError(
                {"hora_inicio": "A hora de início deve ser anterior à hora de término."}
            )

        # 3. Busca eventos existentes com a mesma data e local
        conflitos = Evento.objects.filter(
            data=data_evento,
            local=local
        ).exclude(
            # Exclui o próprio evento que está sendo editado (se self.instance for True)
            pk=self.instance.pk if self.instance else None
        )

        # 4. Itera e verifica a sobreposição de tempo (Colisão)
        for evento_existente in conflitos:
            
            # Condição de Conflito: O novo período se sobrepõe ao existente
            # (Novo Início < Existente Fim) E (Novo Fim > Existente Início)
            ha_conflito = (
                hora_inicio < evento_existente.hora_fim and 
                hora_fim > evento_existente.hora_inicio
            )
            
            if ha_conflito:
                # 💡 Formata as horas para a mensagem de erro (HH:MM)
                hora_existente_inicio = evento_existente.hora_inicio.strftime('%H:%M')
                hora_existente_fim = evento_existente.hora_fim.strftime('%H:%M')
                
                raise serializers.ValidationError({
                    "local": (
                        f"Conflito! O local '{local}' já está ocupado por "
                        f"'{evento_existente.nome}' das {hora_existente_inicio} "
                        f"às {hora_existente_fim}."
                    )
                })

        # 5. Se não houver erros, retorna os dados validados
        return data

class ConvidadoSerializer(serializers.ModelSerializer):
    class Meta:
        model = Convidado
        fields = '__all__'