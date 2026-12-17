from django.http import JsonResponse
from django.conf import settings
from ipaddress import ip_address


def client_ip(request):
    value = request.META.get('REMOTE_ADDR', '')
    if getattr(settings, 'SECURE_PROXY_SSL_HEADER', None):
        value = request.META.get('HTTP_X_FORWARDED_FOR', value).split(',')[-1].strip()
    try:
        return str(ip_address(value))
    except ValueError:
        return None


def lockout_response(request, credentials=None, *args, **kwargs):
    response = JsonResponse({'detail': 'Muitas tentativas. Tente novamente em 15 minutos.'}, status=429)
    response['Retry-After'] = '900'
    return response


class PrivateResponseMiddleware:
    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        if request.path.startswith(('/api/', '/admin/')):
            response['Cache-Control'] = 'no-store, private'
        response['Permissions-Policy'] = 'camera=(), microphone=(), geolocation=()'
        return response
