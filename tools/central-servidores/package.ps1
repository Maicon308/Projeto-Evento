$ErrorActionPreference='Stop'
$header=@'
@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "NEXUS_FILE=%~f0"
set "NEXUS_ROOT=%~dp0"
title NEXUS - Central de servidores locais
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $text=[IO.File]::ReadAllText($env:NEXUS_FILE); $body=($text -split ('#==NEXUS_'+'POWERSHELL=='),2)[1]; if (-not $body) { throw 'Arquivo incompleto.' }; $dir=Join-Path $env:NEXUS_ROOT '.central-servidores'; $null=[IO.Directory]::CreateDirectory($dir); $file=Join-Path $dir 'central.ps1'; if (-not [IO.File]::Exists($file) -or [IO.File]::ReadAllText($file) -cne $body) { $temp=$file+'.'+$PID+'.tmp'; [IO.File]::WriteAllText($temp,$body,(New-Object Text.UTF8Encoding($true))); Move-Item -LiteralPath $temp -Destination $file -Force }"
if errorlevel 1 goto falha
if not "%~1"=="" goto comando
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$file=Join-Path $env:NEXUS_ROOT '.central-servidores\central.ps1'; $root=$env:NEXUS_ROOT.TrimEnd([char]92); $arguments='-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File '+[char]34+$file+[char]34+' -Root '+[char]34+$root+[char]34; Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WindowStyle Hidden"
if errorlevel 1 goto falha
exit /b 0
:comando
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0.central-servidores\central.ps1" -Root "%~dp0." %*
if errorlevel 1 goto falha
exit /b 0
:falha
echo.
echo Nao foi possivel abrir a central. Confira a mensagem acima.
pause
exit /b 1
#==NEXUS_POWERSHELL==
'@
$payload=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'core.ps1')) + "`r`n`r`n" + [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'dashboard.ps1'))
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'central.ps1'),$payload,(New-Object Text.UTF8Encoding($true)))
$content=($header + "`r`n" + $payload) -replace "(?<!`r)`n","`r`n"
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'iniciar servidor.bat'),$content,(New-Object Text.UTF8Encoding($false)))
Write-Output 'BAT independente gerado.'
