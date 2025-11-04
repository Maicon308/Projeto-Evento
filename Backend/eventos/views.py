from django.shortcuts import render

# Create your views here.
from rest_framework import viewsets
from .models import Evento, Convidado
from .serializers import EventoSerializer, ConvidadoSerializer

class EventoViewSet(viewsets.ModelViewSet):
    queryset = Evento.objects.all()
    serializer_class = EventoSerializer

class ConvidadoViewSet(viewsets.ModelViewSet):
    queryset = Convidado.objects.all()
    serializer_class = ConvidadoSerializer