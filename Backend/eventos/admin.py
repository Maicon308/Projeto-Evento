from django.contrib import admin
from .models import Evento, Convidado, AuditLog


@admin.register(Evento)
class EventoAdmin(admin.ModelAdmin):
    list_display = ['nome', 'data', 'hora_inicio', 'hora_fim', 'local']
    search_fields = ['nome', 'local']
    list_filter = ['data']


@admin.register(Convidado)
class ConvidadoAdmin(admin.ModelAdmin):
    list_display = ['nome', 'evento', 'presente', 'hora_chegada']
    search_fields = ['nome', 'evento__nome']
    list_filter = ['evento', 'presente']
    readonly_fields = ['presente', 'hora_chegada']


@admin.register(AuditLog)
class AuditLogAdmin(admin.ModelAdmin):
    list_display = ['created_at', 'actor', 'action', 'entity', 'entity_id']
    list_filter = ['action', 'entity', 'created_at']
    readonly_fields = ['actor', 'action', 'entity', 'entity_id', 'created_at']

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False
