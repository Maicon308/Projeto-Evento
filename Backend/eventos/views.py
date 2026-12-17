from datetime import date

from django.contrib.auth import authenticate, login, logout
from django.db import transaction, connection
from django.core.cache import cache
from django.db.utils import DatabaseError
from django.db.models import Count, Q
from django.middleware.csrf import get_token
from django.utils import timezone
from django.utils.decorators import method_decorator
from django.views.decorators.csrf import csrf_protect
from rest_framework import serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import BasePermission, AllowAny
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework.views import APIView
from rest_framework.filters import SearchFilter

from .models import AuditLog, Convidado, Evento
from .serializers import ConvidadoSerializer, EventoSerializer


class EventPermissions(BasePermission):
    def has_permission(self, request, view):
        return bool(request.user.is_authenticated and (
            request.method in ('GET', 'HEAD', 'OPTIONS') or request.user.is_staff
            or getattr(view, 'action', None) == 'presenca'
        ))


class SessionView(APIView):
    permission_classes = [AllowAny]

    def get(self, request):
        return Response({
            'csrfToken': get_token(request),
            'user': {'username': request.user.username, 'is_staff': request.user.is_staff}
            if request.user.is_authenticated else None,
        })


@method_decorator(csrf_protect, name='dispatch')
class LoginView(APIView):
    permission_classes = [AllowAny]
    throttle_classes = [ScopedRateThrottle]
    throttle_scope = 'login'

    def post(self, request):
        username, password = request.data.get('username'), request.data.get('password')
        if (not isinstance(username, str) or not isinstance(password, str)
                or not 1 <= len(username) <= 150 or not 1 <= len(password) <= 1024):
            return Response({'detail': 'Informe usuário e senha.'}, status=status.HTTP_400_BAD_REQUEST)
        # Axes middleware observes the original HttpRequest, not DRF's wrapper.
        user = authenticate(request._request, username=username, password=password)
        if user is None:
            return Response({'detail': 'Usuário ou senha inválidos.'}, status=status.HTTP_400_BAD_REQUEST)
        login(request._request, user)
        return Response({'user': {'username': user.username, 'is_staff': user.is_staff}, 'csrfToken': get_token(request)})


class LogoutView(APIView):
    def post(self, request):
        logout(request)
        return Response(status=status.HTTP_204_NO_CONTENT)


class AuditedViewSet(viewsets.ModelViewSet):
    def record(self, action, instance):
        AuditLog.objects.create(actor=self.request.user, action=action,
                                entity=instance._meta.model_name, entity_id=instance.pk)

    def perform_create(self, serializer):
        self.record('create', serializer.save())

    def perform_update(self, serializer):
        self.record('update', serializer.save())

    def perform_destroy(self, instance):
        self.record('delete', instance)
        instance.delete()


@method_decorator(transaction.non_atomic_requests, name='dispatch')
class HealthView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []
    throttle_classes = []

    def get(self, request):
        try:
            with connection.cursor() as cursor:
                cursor.execute('SELECT 1')
            cache.get('health-probe')
        except (DatabaseError, ConnectionError, TimeoutError):
            return Response({'status': 'unavailable'}, status=503)
        except Exception:
            # Redis connection errors must not expose internal configuration.
            return Response({'status': 'unavailable'}, status=503)
        return Response({'status': 'ok'})


class EventoViewSet(AuditedViewSet):
    queryset = Evento.objects.all()
    serializer_class = EventoSerializer
    permission_classes = [EventPermissions]
    filter_backends = [SearchFilter]
    search_fields = ['nome', 'local', 'palestrante']

    def update(self, request, *args, **kwargs):
        # Read the current record only after earlier scheduling writes commit.
        if connection.vendor == 'postgresql':
            with connection.cursor() as cursor:
                cursor.execute('SELECT pg_advisory_xact_lock(847201)')
        return super().update(request, *args, **kwargs)

    @action(detail=False, methods=['get'])
    def resumo(self, request):
        events = self.filter_queryset(self.get_queryset())
        guests = Convidado.objects.filter(evento__in=events.values('pk'))
        return Response({'eventos': events.count(), 'convidados': guests.count(),
                         'presentes': guests.filter(presente=True).count()})

    def get_queryset(self):
        queryset = super().get_queryset().annotate(
            total_convidados=Count('convidados'),
            total_presentes=Count('convidados', filter=Q(convidados__presente=True)),
        )
        selected_date = self.request.query_params.get('data')
        if selected_date:
            try:
                selected_date = date.fromisoformat(selected_date)
            except ValueError:
                raise serializers.ValidationError({'data': 'Use uma data válida no formato AAAA-MM-DD.'})
            queryset = queryset.filter(data=selected_date)
        return queryset.order_by('data', 'hora_inicio', 'id')


class ConvidadoViewSet(AuditedViewSet):
    queryset = Convidado.objects.select_related('evento').all()
    serializer_class = ConvidadoSerializer
    permission_classes = [EventPermissions]
    filter_backends = [SearchFilter]
    search_fields = ['nome']

    def get_queryset(self):
        queryset = super().get_queryset()
        event_id = self.request.query_params.get('evento')
        if event_id is not None:
            if not event_id.isascii() or not event_id.isdigit() or len(event_id) > 18:
                raise serializers.ValidationError({'evento': 'Informe um identificador de evento válido.'})
            queryset = queryset.filter(evento_id=int(event_id))
        attendance = self.request.query_params.get('presente')
        if attendance is not None:
            if attendance not in ('true', 'false'):
                raise serializers.ValidationError({'presente': 'Informe true ou false.'})
            queryset = queryset.filter(presente=attendance == 'true')
        return queryset

    @action(detail=True, methods=['post'])
    def presenca(self, request, pk=None):
        presente = request.data.get('presente')
        if not isinstance(presente, bool):
            raise serializers.ValidationError({'presente': 'Informe true ou false.'})
        with transaction.atomic():
            convidado = self.get_object()
            # Evita alterar a primeira chegada em cliques simultâneos.
            changed = Convidado.objects.filter(pk=convidado.pk, presente=not presente).update(
                presente=presente, hora_chegada=timezone.now() if presente else None,
            )
            convidado.refresh_from_db()
            if changed:
                self.record('check_in' if presente else 'undo_check_in', convidado)
        return Response(self.get_serializer(convidado).data)
