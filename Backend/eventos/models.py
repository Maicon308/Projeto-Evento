from django.db import models

class Evento(models.Model):
    nome = models.CharField("Nome do Evento", max_length=255)
    local = models.CharField("Local", max_length=255)
    data = models.DateField("Data do Evento")
    hora = models.TimeField("Hora do Evento")
    palestrante = models.CharField("Palestrante", max_length=255)

    def __str__(self):
        return f"{self.nome} - {self.data}"

class Convidado(models.Model):
    nome = models.CharField("Nome do Convidado", max_length=255)
    evento = models.ForeignKey(Evento, on_delete=models.CASCADE, related_name='convidados', verbose_name="Evento")
    presente = models.BooleanField("Presença Confirmada", default=False)
    hora_chegada = models.DateTimeField("Hora da Chegada", null=True, blank=True)

    def __str__(self):
        return self.nome