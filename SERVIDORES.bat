@echo off
echo Iniciando servidor Django...
start cmd /k "cd /d C:\Users\maico\Desktop\Projeto Evento\BACKEND && py manage.py runserver"

echo Iniciando servidor React + Vite...
start cmd /k "cd /d C:\Users\maico\Desktop\Projeto Evento\FRONTEND && npm run dev"

