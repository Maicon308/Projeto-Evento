$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw 'Instale e inicie o Docker Desktop com Docker Compose. Consulte README.md.'
}
docker info --format '{{.ServerVersion}}'
if ($LASTEXITCODE -ne 0) { throw 'Inicie o Docker Desktop antes de continuar.' }
if (-not (Test-Path -LiteralPath '.env')) {
    $random = [Security.Cryptography.RandomNumberGenerator]::Create()
    $keyBytes = New-Object byte[] 48
    $passwordBytes = New-Object byte[] 32
    $random.GetBytes($keyBytes)
    $random.GetBytes($passwordBytes)
    $key = [Convert]::ToBase64String($keyBytes)
    $password = [Convert]::ToBase64String($passwordBytes)
    $random.GetBytes($passwordBytes)
    $adminPassword = [Convert]::ToBase64String($passwordBytes)
    $content = (Get-Content -LiteralPath '.env.example' -Raw).Replace('DJANGO_SECRET_KEY=', "DJANGO_SECRET_KEY=$key").Replace('DB_PASSWORD=', "DB_PASSWORD=$password").Replace('POSTGRES_ADMIN_PASSWORD=', "POSTGRES_ADMIN_PASSWORD=$adminPassword")
    [IO.File]::WriteAllText((Join-Path (Get-Location) '.env'), $content)
    $random.Dispose()
}
docker compose up -d --build --wait
if ($LASTEXITCODE -ne 0) { throw 'A inicialização falhou. Consulte docker compose logs.' }
Write-Host 'Flowork iniciado. Configuração local: http://localhost:8080'
Write-Host 'Primeiro acesso: docker compose exec backend python manage.py createsuperuser'
