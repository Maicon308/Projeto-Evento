from django.urls import path, include
from rest_framework.routers import DefaultRouter
from .views import EventoViewSet, ConvidadoViewSet, SessionView, LoginView, LogoutView, HealthView

router = DefaultRouter()
router.register(r'eventos', EventoViewSet)
router.register(r'convidados', ConvidadoViewSet)

urlpatterns = [
    path('health/', HealthView.as_view()),
    path('auth/session/', SessionView.as_view()),
    path('auth/login/', LoginView.as_view()),
    path('auth/logout/', LogoutView.as_view()),
    path('', include(router.urls)),
]
