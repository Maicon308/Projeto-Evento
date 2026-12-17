"""Read-only native-stack smoke test, with a login/logout using local credentials."""
import http.cookiejar
import json
import re
import urllib.error
import urllib.request

from local_runtime import STATE, load_config


def main():
    config = load_config()
    base = f"http://127.0.0.1:{config['frontend_port']}"
    client = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))

    def request(path, payload=None, token=None, expected=200):
        headers = {'Origin': base}
        if token:
            headers['X-CSRFToken'] = token
        if payload is not None:
            headers['Content-Type'] = 'application/json'
        req = urllib.request.Request(base + path, data=json.dumps(payload).encode() if payload is not None else None,
                                     headers=headers)
        try:
            response = client.open(req, timeout=10)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            assert response.status == expected, f'{path}: HTTP {response.status}, esperado {expected}'
            content = response.read().decode()
            return content, response.headers

    html, _ = request('/')
    assert 'Flowork' in html
    request('/admin')  # SPA route must stay distinct from Django's /admin/.
    health, _ = request('/api/health/')
    assert json.loads(health)['status'] == 'ok'
    request('/api/eventos/', expected=403)
    session, headers = request('/api/auth/session/')
    assert 'no-store' in headers['Cache-Control']
    token = json.loads(session)['csrfToken']
    credentials_file = STATE / 'ACESSO-LOCAL.txt'
    if not credentials_file.exists():
        print('Frontend, proxy e API aprovados. Sem arquivo de acesso local para testar login.')
        return
    access = credentials_file.read_text(encoding='utf-8')
    username = re.search(r'^Usuário: (.+)$', access, re.MULTILINE).group(1)
    password = re.search(r'^Senha: (.+)$', access, re.MULTILINE).group(1)
    credentials = {'username': username, 'password': password}
    request('/api/auth/login/', credentials, expected=403)
    result, _ = request('/api/auth/login/', credentials, token)
    session = json.loads(result)
    assert session['user']['is_staff']
    request('/api/eventos/')
    admin, _ = request('/admin/')
    asset = re.search(r'href="(/static/admin/css/[^"?]+)', admin)
    assert asset, 'CSS administrativo não encontrado'
    _, headers = request(asset.group(1))
    assert headers['Content-Type'].startswith('text/css')
    request('/api/auth/logout/', {}, session['csrfToken'], expected=204)
    request('/api/eventos/', expected=403)
    print('Modo local aprovado: frontend, API, CSRF, login, painel, CSS e logout.')


if __name__ == '__main__':
    main()
