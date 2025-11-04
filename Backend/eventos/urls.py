from django.urls import path, include
from rest_framework.routers import DefaultRouter
from .views import EventoViewSet, ConvidadoViewSet

router = DefaultRouter()
router.register(r'eventos', EventoViewSet)
router.register(r'convidados', ConvidadoViewSet)

urlpatterns = [
    path('', include(router.urls)),
]