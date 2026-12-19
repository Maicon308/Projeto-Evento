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
param(
    [string]$Root = 'C:\Projetos',
    [ValidateSet('Menu','Worker','Check','Render','Library')][string]$Mode = 'Menu',
    [string]$Key,
    [string]$Runtime,
    [string]$PreviewPath
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Root = [IO.Path]::GetFullPath($Root).TrimEnd('\')
if (-not $Runtime) { $Runtime = Join-Path $Root '.central-servidores' }
$script:SelfPath = $PSCommandPath
$script:Notice = ''
$script:Profiles = @(
    [pscustomobject]@{ Key='barbearia'; Name='Barbearia'; Detail='Agenda, clientes e atendimento'; Folder='Barbearia'; Entry='iniciar-local.bat'; Web=3000; Api=8001; Page='/'; Health='/api/health/'; Type='barber' },
    [pscustomobject]@{ Key='erp'; Name='ERP Coopertinga'; Detail='Gestao e operacao da cooperativa'; Folder='ERP Coopertinga'; Entry='INICIAR_SISTEMA.bat'; Web=3100; Api=8100; Page='/login'; Health='/api/marketing/site/live/'; Type='bat' },
    [pscustomobject]@{ Key='evento'; Name='Projeto Evento'; Detail='Flowork | eventos e recepcao'; Folder='Projeto Evento'; Entry='scripts\Start-Local.ps1'; Web=5187; Api=8766; Page='/'; Health='/api/health/'; Type='ps1' },
    [pscustomobject]@{ Key='sdv'; Name='SDV Reciclagem'; Detail='Reciclagem e operacao local'; Folder='SDV Reciclagem'; Entry='scripts\dev.ps1'; Web=5186; Api=8765; Page='/'; Health='/api/health/'; Type='ps1' },
    [pscustomobject]@{ Key='iris'; Name='Sistema Oftalmologico'; Detail='Iris | consultorio e pacientes'; Folder='Sistema Oftalmologico'; Entry='scripts\start-dev.ps1'; Web=5173; Api=8017; Page='/'; Health='/api/health/'; Type='ps1' }
)
$eventConfig = Join-Path $Root 'Projeto Evento\.local\config.json'
if (Test-Path -LiteralPath $eventConfig) {
    $config = Get-Content -LiteralPath $eventConfig -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($field in @('frontend_port','backend_port')) {
        if ([int]$config.$field -lt 1 -or [int]$config.$field -gt 65535) { throw 'Portas invalidas no Projeto Evento.' }
    }
    $script:Profiles[2].Web = [int]$config.frontend_port
    $script:Profiles[2].Api = [int]$config.backend_port
    $config = $null
}
function Get-ProjectPath($Profile) { Join-Path $Root $Profile.Folder }
function Get-ProjectUrl($Profile) { 'http://127.0.0.1:{0}{1}' -f $Profile.Web,$Profile.Page }
function Get-StatePath($Profile) { Join-Path $Runtime ($Profile.Key + '.json') }
function Read-State($Profile) {
    $path = Get-StatePath $Profile
    if (Test-Path -LiteralPath $path) {
        try { return Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    }
    return $null
}
function Get-Worker($State) {
    if (-not $State -or -not $State.pid -or -not $State.started) { return $null }
    $p = Get-Process -Id ([int]$State.pid) -ErrorAction SilentlyContinue
    if ($p -and $p.StartTime.ToUniversalTime().ToString('o') -eq $State.started) { return $p }
    return $null
}
function Write-State($Profile, [string]$Status, [string]$Message = '') {
    $current = Get-Process -Id $PID
    $data = @{ pid=$PID; started=$current.StartTime.ToUniversalTime().ToString('o'); status=$Status; message=$Message; updated=[DateTime]::UtcNow.ToString('o') }
    $path = Get-StatePath $Profile
    $temp = $path + '.' + $PID + '.tmp'
    $data | ConvertTo-Json | Set-Content -LiteralPath $temp -Encoding UTF8
    Move-Item -LiteralPath $temp -Destination $path -Force
}
function Test-Port([int]$Port) {
    $client = New-Object Net.Sockets.TcpClient
    try {
        $pending = $client.BeginConnect('127.0.0.1',$Port,$null,$null)
        if (-not $pending.AsyncWaitHandle.WaitOne(100)) { return $false }
        $client.EndConnect($pending)
        return $true
    } catch { return $false } finally { $client.Dispose() }
}
function Assert-FreePorts($Profile) {
    foreach ($port in @($Profile.Web,$Profile.Api)) {
        $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,[int]$port)
        try { $listener.Server.ExclusiveAddressUse=$true; $listener.Start() }
        catch { throw "Porta $port ocupada. Encerre o iniciador anterior antes de usar esta central." }
        finally { $listener.Stop() }
    }
}
function Test-Ready($Profile) {
    if (-not (Test-Port $Profile.Web) -or -not (Test-Port $Profile.Api)) { return $false }
    try {
        $page = Invoke-WebRequest -Uri (Get-ProjectUrl $Profile) -UseBasicParsing -TimeoutSec 2
        $health = Invoke-WebRequest -Uri ('http://127.0.0.1:{0}{1}' -f $Profile.Api,$Profile.Health) -UseBasicParsing -TimeoutSec 2
        return ($page.StatusCode -eq 200 -and $health.StatusCode -eq 200)
    } catch { return $false }
}
function Get-Status($Profile) {
    $state = Read-State $Profile
    $worker = Get-Worker $state
    if ($worker) {
        switch ($state.status) {
            'ready' { return @{ Text='ONLINE'; Color='Green'; State=$state } }
            'stopping' { return @{ Text='PAUSANDO'; Color='Yellow'; State=$state } }
            default { return @{ Text='INICIANDO'; Color='Cyan'; State=$state } }
        }
    }
    if ((Test-Port $Profile.Web) -or (Test-Port $Profile.Api)) { return @{ Text='EM USO FORA'; Color='Yellow'; State=$state } }
    if ($state -and $state.status -eq 'error') { return @{ Text='VER LOG'; Color='Red'; State=$state } }
    return @{ Text='PAUSADO'; Color='DarkGray'; State=$state }
}

# A Windows Job Object owns only the descendants launched by this central.
# Suspended creation + assignment avoids losing fast-spawning child processes.
function Initialize-JobType {
    if ('LocalServerJob' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.ComponentModel;
public sealed class LocalServerJob : IDisposable {
    IntPtr job;
    [StructLayout(LayoutKind.Sequential)] struct BasicLimits {
        public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
        public uint LimitFlags;
        public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint PriorityClass, SchedulingClass;
    }
    [StructLayout(LayoutKind.Sequential)] struct IoCounters { public ulong a,b,c,d,e,f; }
    [StructLayout(LayoutKind.Sequential)] struct ExtendedLimits {
        public BasicLimits Basic; public IoCounters Io;
        public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
    }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] struct StartupInfo {
        public int cb; public string reserved, desktop, title;
        public uint x,y,xSize,ySize,xCount,yCount,fill,flags;
        public short show, reserved2; public IntPtr reservedPtr,input,output,error;
    }
    [StructLayout(LayoutKind.Sequential)] struct ProcessInfo { public IntPtr process,thread; public uint pid,tid; }
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr CreateJobObject(IntPtr attrs,string name);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetInformationJobObject(IntPtr job,int info,ref ExtendedLimits value,uint length);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateProcess(string app,StringBuilder command,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr env,string cwd,ref StartupInfo si,out ProcessInfo pi);
    [DllImport("kernel32.dll", SetLastError=true)] static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr process,uint code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll", SetLastError=true)] static extern bool IsProcessInJob(IntPtr process,IntPtr job,out bool result);
    public LocalServerJob() {
        job=CreateJobObject(IntPtr.Zero,null);
        if(job==IntPtr.Zero) throw new Win32Exception();
        var limits=new ExtendedLimits(); limits.Basic.LimitFlags=0x2000;
        if(!SetInformationJobObject(job,9,ref limits,(uint)Marshal.SizeOf(limits))) { var error=new Win32Exception(); Dispose(); throw error; }
    }
    public int Start(string exe,string arguments,string cwd) {
        var si=new StartupInfo(); si.cb=Marshal.SizeOf(si);
        ProcessInfo pi;
        if(!CreateProcess(exe,new StringBuilder("\""+exe+"\" "+arguments),IntPtr.Zero,IntPtr.Zero,false,0x08000004,IntPtr.Zero,cwd,ref si,out pi)) throw new Win32Exception();
        try {
            if(!AssignProcessToJobObject(job,pi.process)) throw new Win32Exception();
            if(ResumeThread(pi.thread)==0xffffffff) throw new Win32Exception();
            return (int)pi.pid;
        } catch { TerminateProcess(pi.process,1); throw; }
        finally { CloseHandle(pi.thread); CloseHandle(pi.process); }
    }
    public bool Contains(int pid) {
        try { using(var p=System.Diagnostics.Process.GetProcessById(pid)) { bool result; return IsProcessInJob(p.Handle,job,out result) && result; } }
        catch { return false; }
    }
    public void Dispose() { if(job!=IntPtr.Zero) { CloseHandle(job); job=IntPtr.Zero; } }
}
'@
}
function New-LaunchCommand($Profile) {
    $project = Get-ProjectPath $Profile
    $entry = Join-Path $project $Profile.Entry
    if (-not (Test-Path -LiteralPath $entry)) { throw "Iniciador ausente: $entry" }
    $log = Join-Path $Runtime ($Profile.Key + '.log')
    $env:BROWSER='none'
    $env:COOPERTINGA_NO_BROWSER='1'
    $env:COOPERTINGA_NO_PAUSE='1'
    if ($Profile.Type -eq 'barber') {
        # Adapt a runtime copy; keep the original project launcher untouched.
        $source = [IO.File]::ReadAllText($entry)
        if ($source -notmatch 'cmd /k' -or $source -notmatch 'start "" "http://localhost:3000"') { throw 'O iniciador da Barbearia mudou. Revise a integracao da central.' }
        $source = $source.Replace('%~dp0',($project + '\'))
        $source = $source.Replace('start "Barbearia MDM - API"','start /b "Barbearia MDM - API"').Replace('start "Barbearia MDM - Site"','start /b "Barbearia MDM - Site"').Replace('cmd /k','cmd /c')
        $source = $source.Replace('start "" "http://localhost:3000"','rem Navegador controlado pela central')
        $source = [regex]::Replace($source,'(?im)^pause\s*$','rem Pausa controlada pela central')
        $entry = Join-Path $Runtime 'barbearia-launch.bat'
        [IO.File]::WriteAllText($entry,$source,[Text.Encoding]::Default)
        $env:HOST='127.0.0.1'; $env:PORT='3000'; $env:HTTPS='false'
    }
    $runner = Join-Path $Runtime ($Profile.Key + '-run.cmd')
    if ($Profile.Type -eq 'ps1') {
        $extra = if ($Profile.Key -eq 'evento') { ' -NoBrowser' } else { '' }
        $command = '"{0}" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "{1}"{2}' -f (Join-Path $PSHOME 'powershell.exe'),$entry,$extra
    } else { $command = 'call "{0}"' -f $entry }
    $body = "@echo off`r`n$command <nul >`"$log`" 2>&1`r`nexit /b %errorlevel%`r`n"
    [IO.File]::WriteAllText($runner,$body,[Text.Encoding]::Default)
    return '/d /s /c ""{0}""' -f $runner
}
function Stop-OwnedDatabase($Profile,$Job) {
    if ($Profile.Key -ne 'sdv') { return }
    $project = Get-ProjectPath $Profile
    $pidFile = Join-Path $project '.local\postgres-data\postmaster.pid'
    if (-not (Test-Path -LiteralPath $pidFile)) { return }
    $databasePid = 0
    if (-not [int]::TryParse([string](Get-Content -LiteralPath $pidFile -TotalCount 1),[ref]$databasePid)) { return }
    if (-not $Job.Contains($databasePid)) { return }
    # Fast shutdown commits/checkpoints the local database before ending the job.
    $pgctl = Join-Path $project '.local\postgres-tools\node_modules\@embedded-postgres\windows-x64\native\bin\pg_ctl.exe'
    & $pgctl -D (Join-Path $project '.local\postgres-data') stop -m fast -t 20 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL nao encerrou normalmente. Consulte o log da SDV.' }
}
function Invoke-Worker($Profile) {
    $lock = $null; $job = $null; $failure = $null
    $stopFile = Join-Path $Runtime ($Profile.Key + '.stop')
    try {
        $lock = [IO.File]::Open((Join-Path $Runtime ($Profile.Key + '.lock')),'OpenOrCreate','ReadWrite','None')
    } catch { return }
    try {
        Write-State $Profile 'starting' 'Conferindo ambiente local'
        Assert-FreePorts $Profile
        Initialize-JobType
        $command = New-LaunchCommand $Profile
        $job = New-Object LocalServerJob
        $launchId = $job.Start($env:ComSpec,$command,(Get-ProjectPath $Profile))
        $launcher = Get-Process -Id $launchId -ErrorAction SilentlyContinue
        if (-not $launcher) { throw 'O iniciador encerrou antes de preparar o ambiente. Consulte o log.' }
        $null = $launcher.Handle
        $deadline = [DateTime]::UtcNow.AddMinutes(15)
        $ready = $false; $misses = 0
        while (-not (Test-Path -LiteralPath $stopFile)) {
            $launcher.Refresh()
            if ($launcher.HasExited -and $launcher.ExitCode -ne 0) { throw "O iniciador retornou erro $($launcher.ExitCode). Consulte o log." }
            if (-not $ready) {
                if ($launcher.HasExited -and (Test-Ready $Profile)) {
                    Write-State $Profile 'ready' 'Site e API respondendo'
                    $ready = $true
                } elseif ([DateTime]::UtcNow -gt $deadline) { throw 'Tempo de inicializacao excedido. Consulte o log.' }
            } else {
                if ((Test-Port $Profile.Web) -and (Test-Port $Profile.Api)) { $misses=0 } else { $misses++ }
                if ($misses -ge 3) { throw 'Um dos servidores foi encerrado. Consulte o log e inicie novamente.' }
            }
            Start-Sleep -Milliseconds 700
        }
        Write-State $Profile 'stopping' 'Encerrando os servicos'
    } catch { $failure = $_.Exception.Message }
    finally {
        if ($job) {
            try { Stop-OwnedDatabase $Profile $job } catch { $failure = $_.Exception.Message }
            $job.Dispose()
        }
        if (Test-Path -LiteralPath $stopFile) { Remove-Item -LiteralPath $stopFile -Force }
        if ($failure) { Write-State $Profile 'error' $failure }
        else { Write-State $Profile 'paused' 'Servicos encerrados; dados preservados' }
        if ($lock) { $lock.Dispose() }
    }
}


# Nonblocking actions shared by the desktop dashboard and integration tests.
$script:PendingWorkers=@{}
$script:RequestedStops=@{}
$script:RestartQueue=@{}
$script:ActionErrors=@{}
function Request-Start($Profile) {
    $state=Read-State $Profile
    if (Get-Worker $state) { return 'existing' }
    if ($script:PendingWorkers.ContainsKey($Profile.Key) -and -not $script:PendingWorkers[$Profile.Key].HasExited) { return 'existing' }
    $webInUse=Test-Port $Profile.Web; $apiInUse=Test-Port $Profile.Api
    if ($webInUse -and $apiInUse) { return 'external' }
    if ($webInUse -or $apiInUse) { throw 'Uma porta deste projeto está em uso. Confira o iniciador anterior.' }
    $entry=Join-Path (Get-ProjectPath $Profile) $Profile.Entry
    if (-not (Test-Path -LiteralPath $entry)) { throw ('Iniciador não encontrado: ' + $entry) }
    Assert-FreePorts $Profile
    foreach ($path in @((Get-StatePath $Profile),(Join-Path $Runtime ($Profile.Key+'.stop')))) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    $script:RequestedStops.Remove($Profile.Key)
    $script:ActionErrors.Remove($Profile.Key)
    $arguments='-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -Runtime "{2}" -Mode Worker -Key {3}' -f $script:SelfPath,$Root,$Runtime,$Profile.Key
    $process=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $Runtime ($Profile.Key+'-worker.log')) -RedirectStandardError (Join-Path $Runtime ($Profile.Key+'-worker-error.log'))
    $script:PendingWorkers[$Profile.Key]=$process
    return 'started'
}
function Request-Stop($Profile) {
    $worker=Get-Worker (Read-State $Profile)
    if (-not $worker -and $script:PendingWorkers.ContainsKey($Profile.Key)) { $worker=$script:PendingWorkers[$Profile.Key] }
    if (-not $worker -or $worker.HasExited) { return $false }
    Set-Content -LiteralPath (Join-Path $Runtime ($Profile.Key+'.stop')) -Value stop -Encoding ASCII
    $script:RequestedStops[$Profile.Key]=$true
    return $true
}
function Request-StartAll {
    $result=@{ Started=0; Existing=0; External=0; Failed=0 }
    foreach ($profile in $script:Profiles) {
        try {
            switch (Request-Start $profile) {
                'started' { $result.Started++ }
                'existing' { $result.Existing++ }
                'external' { $result.External++ }
            }
        } catch { $script:ActionErrors[$profile.Key]=$_.Exception.Message; $result.Failed++ }
    }
    return $result
}
function Request-StopAll {
    $count=0
    $script:RestartQueue.Clear()
    foreach ($profile in $script:Profiles) { if (Request-Stop $profile) { $count++ } }
    return $count
}
function Get-DashboardStates {
    $ports=@{}
    foreach ($endpoint in [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()) { $ports[[int]$endpoint.Port]=$true }
    $states=@{}
    foreach ($profile in $script:Profiles) {
        $key=$profile.Key
        $state=Read-State $profile
        $worker=Get-Worker $state
        if (-not $worker -and $script:PendingWorkers.ContainsKey($key)) {
            if (-not $script:PendingWorkers[$key].HasExited) { $worker=$script:PendingWorkers[$key] }
            else {
                $script:PendingWorkers.Remove($key)
                if (-not $state -or $state.status -notin @('paused','error')) { $script:ActionErrors[$key]='O iniciador encerrou. Consulte os logs.' }
            }
        }
        $status='paused'; $message='Pronto para iniciar'; $managed=$false
        if ($worker) {
            $managed=$true
            if ($script:RequestedStops.ContainsKey($key) -or $state.status -eq 'stopping') { $status='stopping'; $message='Encerrando os serviços com segurança' }
            elseif ($state.status -eq 'ready') { $status='online'; $message='Site e API disponíveis' }
            else { $status='starting'; $message='Preparando o ambiente e os serviços' }
        } else {
            $script:RequestedStops.Remove($key)
            if ($ports.ContainsKey([int]$profile.Web) -and $ports.ContainsKey([int]$profile.Api)) { $status='external'; $message='Já está em execução fora da central' }
            elseif ($ports.ContainsKey([int]$profile.Web) -or $ports.ContainsKey([int]$profile.Api)) { $status='conflict'; $message='Uma das portas já está em uso' }
            elseif ($script:ActionErrors.ContainsKey($key)) { $status='error'; $message=$script:ActionErrors[$key] }
            elseif ($state.status -eq 'error') { $status='error'; $message=$state.message }
            elseif ($script:PendingWorkers.ContainsKey($key)) { $status='error'; $message='Confira o log de inicialização' }
        }
        $states[$key]=@{ Status=$status; Message=$message; Managed=$managed; WebAvailable=$ports.ContainsKey([int]$profile.Web) }
    }
    return $states
}

function Show-Dashboard {
    Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
    [xml]$xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Nexus • Central de servidores" Width="1320" Height="900" MinWidth="1120" MinHeight="760"
        WindowStartupLocation="CenterScreen" Background="#0B0F17" Foreground="#F5F7FC" FontFamily="Segoe UI"
        WindowStyle="None" ResizeMode="CanResizeWithGrip" UseLayoutRounding="True" SnapsToDevicePixels="True">
 <Window.Resources>
  <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#F5F7FC"/></Style>
  <Style TargetType="ScrollBar">
   <Setter Property="Width" Value="8"/><Setter Property="Background" Value="#0B0F17"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
    <Grid Background="{TemplateBinding Background}"><Track x:Name="PART_Track" IsDirectionReversed="True">
     <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
     <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#34445A" CornerRadius="3" Margin="2"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
     <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
    </Track></Grid>
   </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Button" TargetType="Button">
   <Setter Property="Background" Value="#1C2637"/><Setter Property="Foreground" Value="#DDE5F4"/>
   <Setter Property="BorderBrush" Value="#2B374A"/><Setter Property="BorderThickness" Value="1"/>
   <Setter Property="Padding" Value="16,10"/><Setter Property="FontSize" Value="12"/><Setter Property="FontWeight" Value="SemiBold"/>
   <Setter Property="Cursor" Value="Hand"/><Setter Property="HorizontalContentAlignment" Value="Center"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
    <Border x:Name="Body" CornerRadius="9" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
     <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
    </Border><ControlTemplate.Triggers>
     <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Body" Property="Opacity" Value="0.78"/></Trigger>
     <Trigger Property="IsPressed" Value="True"><Setter TargetName="Body" Property="Opacity" Value="0.6"/></Trigger>
     <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Body" Property="Opacity" Value="0.3"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
     <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Body" Property="BorderBrush" Value="#B8FFF2"/></Trigger>
    </ControlTemplate.Triggers>
   </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Button}">
   <Setter Property="Background" Value="#6EE7CE"/><Setter Property="Foreground" Value="#09231F"/><Setter Property="BorderBrush" Value="#6EE7CE"/>
  </Style>
  <Style x:Key="Quiet" TargetType="Button" BasedOn="{StaticResource Button}">
   <Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Foreground" Value="#8C9AB2"/>
  </Style>
 </Window.Resources>
 <Border BorderBrush="#283246" BorderThickness="1" UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Grid>
   <Grid.RowDefinitions><RowDefinition Height="44"/><RowDefinition Height="*"/></Grid.RowDefinitions>
   <Grid x:Name="TitleBar" Background="#0C111B">
    <TextBlock Text="NEXUS   /   LOCAL WORKSPACE" Foreground="#71829D" FontSize="10" Margin="22,0" VerticalAlignment="Center"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
     <Button x:Name="MinimizeButton" Content="—" Width="45" Style="{StaticResource Quiet}"/>
     <Button x:Name="MaximizeButton" Content="□" Width="45" Style="{StaticResource Quiet}"/>
     <Button x:Name="CloseButton" Content="✕" Width="45" Style="{StaticResource Quiet}"/>
    </StackPanel>
   </Grid>
   <Grid Grid.Row="1">
    <Grid.ColumnDefinitions><ColumnDefinition Width="208"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Background="#0F1520" BorderBrush="#202B3B" BorderThickness="0,0,1,0">
     <Grid Margin="20,26,20,22">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <StackPanel>
       <StackPanel Orientation="Horizontal">
        <Border Width="36" Height="36" CornerRadius="11" Background="#6EE7CE"><TextBlock Text="N" FontSize="23" FontWeight="Bold" Foreground="#0D2723" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <StackPanel Margin="10,-1,0,0"><TextBlock Text="nexus" FontSize="24" FontWeight="Bold"/><TextBlock Text="SERVER STUDIO" FontSize="8" Foreground="#70829F"/></StackPanel>
       </StackPanel>
       <TextBlock Text="SEU WORKSPACE" FontSize="9" Foreground="#60718B" Margin="0,40,0,12"/>
      </StackPanel>
      <Border Grid.Row="1" CornerRadius="8" Background="#18302E" Padding="13,12">
       <DockPanel><TextBlock Text="▦" Foreground="#6EE7CE" FontSize="16" Margin="0,0,10,0"/><TextBlock Text="Servidores" FontWeight="SemiBold" Foreground="#9BF4E2" VerticalAlignment="Center"/><TextBlock Text="05" FontSize="11" Foreground="#6CB5A7" HorizontalAlignment="Right" VerticalAlignment="Center"/></DockPanel>
      </Border>
      <StackPanel Grid.Row="2" VerticalAlignment="Bottom" Margin="0,0,0,28">
       <TextBlock Text="TUDO SOB CONTROLE" FontSize="9" Foreground="#60718B" Margin="0,0,0,14"/>
       <TextBlock Text="01   Inicie um ou todos" FontSize="11" Foreground="#9AABC3" Margin="0,0,0,10"/>
       <TextBlock Text="02   Abra seus sistemas" FontSize="11" Foreground="#9AABC3" Margin="0,0,0,10"/>
       <TextBlock Text="03   Pause quando quiser" FontSize="11" Foreground="#9AABC3"/>
      </StackPanel>
      <Border Grid.Row="3" BorderBrush="#243044" BorderThickness="0,1,0,0" Padding="0,19,0,0">
       <StackPanel><TextBlock Text="●  Ambiente local" FontSize="11" Foreground="#6EE7CE"/><TextBlock Text="Seus projetos, no seu computador." FontSize="9" Foreground="#657792" Margin="0,7,0,0"/><TextBlock Text="NEXUS  /  2.0" FontSize="9" Foreground="#465873" Margin="0,16,0,0"/></StackPanel>
      </Border>
     </Grid>
    </Border>
    <ScrollViewer Grid.Column="1" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
     <Grid Margin="32,24,32,6">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Grid>
       <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
       <StackPanel><TextBlock Text="CONTROLE CENTRAL" FontSize="10" Foreground="#6EE7CE"/><TextBlock Text="Seus servidores." FontSize="34" FontWeight="SemiBold" Margin="0,5,0,8"/><TextBlock Text="Inicie, acompanhe e alterne entre seus projetos." Foreground="#8697AF" FontSize="12"/></StackPanel>
       <StackPanel Grid.Column="1" VerticalAlignment="Center" Orientation="Horizontal">
        <Button x:Name="PauseAllButton" Content="Ⅱ  Pausar todos" Style="{StaticResource Button}" Margin="0,0,10,0" Padding="16,13"/>
        <Button x:Name="StartAllButton" Content="▶  Iniciar todos" Style="{StaticResource Primary}" Padding="22,13"/>
       </StackPanel>
      </Grid>
      <Grid Grid.Row="1" Margin="0,27,0,26">
       <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
       <Border Background="#111C25" BorderBrush="#233B3E" BorderThickness="1" CornerRadius="12" Padding="20,16" Margin="0,0,12,0">
        <DockPanel><TextBlock x:Name="OnlineCount" Text="00" FontSize="30" FontWeight="SemiBold" Foreground="#6EE7CE" Margin="0,0,15,0"/><StackPanel VerticalAlignment="Center"><TextBlock Text="Em execução" FontSize="12"/><TextBlock Text="Sistemas com portas ativas" FontSize="10" Foreground="#6D8197" Margin="0,4,0,0"/></StackPanel></DockPanel>
       </Border>
       <Border Grid.Column="1" Background="#151927" BorderBrush="#303048" BorderThickness="1" CornerRadius="12" Padding="20,16" Margin="0,0,12,0">
        <DockPanel><TextBlock x:Name="StartingCount" Text="00" FontSize="30" FontWeight="SemiBold" Foreground="#B4A3FA" Margin="0,0,15,0"/><StackPanel VerticalAlignment="Center"><TextBlock Text="Inicializando" FontSize="12"/><TextBlock Text="Preparação em segundo plano" FontSize="10" Foreground="#7C7C9B" Margin="0,4,0,0"/></StackPanel></DockPanel>
       </Border>
       <Border Grid.Column="2" Background="#141B27" BorderBrush="#253147" BorderThickness="1" CornerRadius="12" Padding="20,16">
        <DockPanel><TextBlock x:Name="PausedCount" Text="05" FontSize="30" FontWeight="SemiBold" Foreground="#A8B8D2" Margin="0,0,15,0"/><StackPanel VerticalAlignment="Center"><TextBlock Text="Em espera" FontSize="12"/><TextBlock Text="Disponíveis para iniciar" FontSize="10" Foreground="#6D8197" Margin="0,4,0,0"/></StackPanel></DockPanel>
       </Border>
      </Grid>
      <Grid Grid.Row="2" Margin="0,0,0,12"><TextBlock Text="SEUS PROJETOS" FontSize="10" Foreground="#899AB3" VerticalAlignment="Center"/><Button x:Name="OpenAllButton" Content="Abrir sites em execução  ↗" Style="{StaticResource Quiet}" HorizontalAlignment="Right" Padding="10,5"/></Grid>
      <UniformGrid x:Name="CardsPanel" Grid.Row="3" Columns="3" Rows="2" Margin="-6,0,-6,0"/>
      <Border Grid.Row="4" Background="#101824" BorderBrush="#253046" BorderThickness="1" CornerRadius="10" Padding="14,12" Margin="0,18,0,0">
       <StackPanel><TextBlock x:Name="ActivityText" Text="Tudo pronto. Escolha um projeto ou inicie todos de uma vez." Foreground="#A0B2CA" FontSize="11" TextWrapping="Wrap"/><TextBlock Text="Ao fechar esta janela, os servidores continuam funcionando." Foreground="#536A86" FontSize="10" Margin="0,5,0,0"/></StackPanel>
      </Border>
     </Grid>
    </ScrollViewer>
   </Grid>
  </Grid>
 </Border>
</Window>
'@
    $reader=New-Object Xml.XmlNodeReader $xaml
    $script:Window=[Windows.Markup.XamlReader]::Load($reader)
    $script:Cards=@{}
    $script:ViewStates=@{}
    $script:Timer=$null
    $palette=@('#6EE7CE','#A99AFA','#7EB6FF','#9AD88B','#F2ACCF')
    $letters=@('BA','CO','FL','SD','IR')
    $names=@('Barbearia','ERP Coopertinga','Projeto Evento','SDV Reciclagem','Sistema Oftalmológico')
    $descriptions=@('Agenda, clientes e atendimento','Gestão e operação da cooperativa','Flowork · eventos e recepção','Reciclagem e operação local','Iris · consultório e pacientes')
    for ($i=0; $i -lt $script:Profiles.Count; $i++) {
        $profile=$script:Profiles[$i]
        $color=$palette[$i]
        $label=$letters[$i]
        $name=$names[$i]
        $description=$descriptions[$i]
        $number='{0:00}' -f ($i+1)
        [xml]$cardXml=@"
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Background="#141D2B" BorderBrush="#29354A" BorderThickness="1" CornerRadius="14" Margin="6" Padding="19" Height="233">
 <Grid>
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <Grid><Border Width="38" Height="38" CornerRadius="11" HorizontalAlignment="Left" Background="#222E42"><TextBlock Text="$label" Foreground="$color" FontSize="13" FontWeight="Bold" VerticalAlignment="Center" HorizontalAlignment="Center"/></Border><StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center"><Ellipse x:Name="Dot" Width="6" Height="6" Fill="#637590" Margin="0,0,6,0"/><TextBlock x:Name="Badge" Text="EM ESPERA" FontSize="9" FontWeight="SemiBold" Foreground="#8B9BB2"/></StackPanel></Grid>
  <StackPanel Grid.Row="1" Margin="0,14,0,0"><TextBlock Text="$name" FontSize="17" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/><TextBlock Text="$description" Foreground="#7C8EA8" FontSize="10" Margin="0,5,0,0" TextTrimming="CharacterEllipsis"/></StackPanel>
  <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,13,0,0"><Border Background="#0D1522" CornerRadius="5" Padding="7,4"><TextBlock Text="WEB  :$($profile.Web)" FontFamily="Consolas" FontSize="10" Foreground="#93A9C6"/></Border><Border Background="#0D1522" CornerRadius="5" Padding="7,4" Margin="6,0,0,0"><TextBlock Text="API  :$($profile.Api)" FontFamily="Consolas" FontSize="10" Foreground="#93A9C6"/></Border><TextBlock Text="#$number" Foreground="#3D536E" FontSize="10" HorizontalAlignment="Right" Margin="10,4,0,0"/></StackPanel>
  <Grid Grid.Row="3" Margin="0,10,0,8"><TextBlock x:Name="Message" Text="Pronto para iniciar" Foreground="#71859E" FontSize="10" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/><ProgressBar x:Name="Progress" Height="2" VerticalAlignment="Bottom" IsIndeterminate="True" Foreground="$color" Background="#253147" BorderThickness="0" Visibility="Collapsed"/></Grid>
  <Grid Grid.Row="4"><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions><Button x:Name="Toggle" Content="▶  Iniciar" Padding="12,8" FontSize="11"/><Button x:Name="Open" Grid.Column="1" Content="Abrir ↗" Padding="10,8" FontSize="11" Margin="6,0,0,0"/><Button x:Name="More" Grid.Column="2" Content="•••" Padding="9,8" FontSize="11" Margin="3,0,0,0" ToolTip="Reiniciar e consultar logs"/></Grid>
 </Grid>
</Border>
"@
        $card=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $cardXml))
        $controls=@{}
        foreach ($control in @('Dot','Badge','Message','Progress','Toggle','Open','More')) { $controls[$control]=$card.FindName($control) }
        foreach ($button in @('Toggle','Open','More')) { $controls[$button].Style=$script:Window.Resources['Button']; $controls[$button].Tag=$profile.Key }
        $controls['More'].Style=$script:Window.Resources['Quiet']
        $controls['Toggle'].Add_Click({ Invoke-UiAction 'toggle' ([string]$this.Tag) })
        $controls['Open'].Add_Click({ Invoke-UiAction 'open' ([string]$this.Tag) })
        $menu=New-Object Windows.Controls.ContextMenu
        foreach ($itemData in @(@('Reiniciar servidor','restart'),@('Ver logs','logs'),@('Abrir pasta do projeto','folder'))) {
            $item=New-Object Windows.Controls.MenuItem
            $item.Header=$itemData[0]; $item.Tag=$profile.Key+'|'+$itemData[1]
            $item.Add_Click({ $parts=([string]$this.Tag).Split('|'); Invoke-UiAction $parts[1] $parts[0] })
            $null=$menu.Items.Add($item)
        }
        $controls['More'].ContextMenu=$menu
        $controls['More'].Add_Click({ $this.ContextMenu.PlacementTarget=$this; $this.ContextMenu.IsOpen=$true })
        $script:Cards[$profile.Key]=$controls
        $null=$script:Window.FindName('CardsPanel').Children.Add($card)
    }
    [xml]$batchXml=@'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" CornerRadius="14" BorderBrush="#30534F" BorderThickness="1" Margin="6" Padding="22" Height="233">
 <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#193733" Offset="0"/><GradientStop Color="#10202D" Offset="1"/></LinearGradientBrush></Border.Background>
 <Grid><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <TextBlock Text="↗" FontSize="32" Foreground="#6EE7CE" Margin="0,-9,0,0"/>
  <StackPanel Grid.Row="1" Margin="0,9,0,0"><TextBlock Text="Todos ao mesmo tempo." FontSize="18" FontWeight="SemiBold"/><TextBlock Text="Portas diferentes. Projetos independentes.&#10;Seu ambiente completo, em um clique." TextWrapping="Wrap" FontSize="11" Foreground="#8DB7B2" Margin="0,10,0,0" LineHeight="18"/></StackPanel>
  <Button Name="BatchStart" Grid.Row="3" Content="Iniciar os 5 servidores   →" Padding="12,10"/>
 </Grid>
</Border>
'@
    $batchCard=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $batchXml))
    $batchCard.FindName('BatchStart').Style=$script:Window.Resources['Primary']
    $batchCard.FindName('BatchStart').Add_Click({ Invoke-UiAction 'startAll' })
    $null=$script:Window.FindName('CardsPanel').Children.Add($batchCard)
    $script:Window.FindName('StartAllButton').Add_Click({ Invoke-UiAction 'startAll' })
    $script:Window.FindName('PauseAllButton').Add_Click({ Invoke-UiAction 'stopAll' })
    $script:Window.FindName('OpenAllButton').Add_Click({ Invoke-UiAction 'openAll' })
    $script:Window.FindName('MinimizeButton').Add_Click({ $script:Window.WindowState='Minimized' })
    $script:Window.FindName('MaximizeButton').Add_Click({ if ($script:Window.WindowState -eq 'Maximized') { $script:Window.WindowState='Normal' } else { $script:Window.WindowState='Maximized' } })
    $script:Window.FindName('CloseButton').Add_Click({ $script:Window.Close() })
    $script:Window.FindName('TitleBar').Add_MouseLeftButtonDown({ if ($_.ClickCount -eq 2) { $script:Window.FindName('MaximizeButton').RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Button]::ClickEvent))) } else { $script:Window.DragMove() } })
    $script:Window.Add_Closing({ if ($script:Timer) { $script:Timer.Stop() } })
    Update-Dashboard
    if ($Mode -eq 'Render') {
        if (-not $PreviewPath) { throw 'Informe -PreviewPath para salvar a imagem.' }
        $surface=$script:Window.Content
        $script:Window.Content=$null
        $surface.Resources=$script:Window.Resources
        $surface.Background='#0B0F17'
        $surface.Measure((New-Object Windows.Size(1320,900)))
        $surface.Arrange((New-Object Windows.Rect(0,0,1320,900)))
        $surface.UpdateLayout()
        $image=New-Object Windows.Media.Imaging.RenderTargetBitmap(1320,900,96,96,[Windows.Media.PixelFormats]::Pbgra32)
        $image.Render($surface)
        $encoder=New-Object Windows.Media.Imaging.PngBitmapEncoder
        $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
        $stream=[IO.File]::Create($PreviewPath)
        try { $encoder.Save($stream) } finally { $stream.Dispose() }
        $script:Window.Close()
        return
    }
    $script:Timer=New-Object Windows.Threading.DispatcherTimer
    $script:Timer.Interval=[TimeSpan]::FromSeconds(1.2)
    $script:Timer.Add_Tick({ try { Update-Dashboard } catch { Set-Activity $_.Exception.Message } })
    $script:Timer.Start()
    $script:Window.Opacity=0
    $script:Window.Add_ContentRendered({
        $animation=New-Object Windows.Media.Animation.DoubleAnimation(0,1,[TimeSpan]::FromMilliseconds(380))
        $script:Window.BeginAnimation([Windows.UIElement]::OpacityProperty,$animation)
    })
    $null=$script:Window.ShowDialog()
}
function Set-Activity([string]$Text) {
    $script:Window.FindName('ActivityText').Text=$Text
}
function Update-Dashboard {
    $script:ViewStates=Get-DashboardStates
    $online=0; $starting=0; $waiting=0; $stoppable=0
    foreach ($profile in $script:Profiles) {
        $key=$profile.Key; $state=$script:ViewStates[$key]; $view=$script:Cards[$key]
        $status=$state.Status
        if (-not $state.Managed -and $script:RestartQueue.ContainsKey($key)) {
            $script:RestartQueue.Remove($key)
            try { $null=Request-Start $profile } catch { $script:ActionErrors[$key]=$_.Exception.Message }
        }
        $color='#8294AE'; $badge='EM ESPERA'; $toggle='▶  Iniciar'; $active=$true
        switch ($status) {
            'online' { $color='#6EE7CE'; $badge='ONLINE'; $toggle='Ⅱ  Pausar'; $online++ }
            'external' { $color='#6EE7CE'; $badge='EM EXECUÇÃO'; $toggle='Já iniciado'; $active=$false; $online++ }
            'starting' { $color='#B4A3FA'; $badge='INICIANDO'; $toggle='■  Cancelar'; $starting++ }
            'stopping' { $color='#EDC482'; $badge='PAUSANDO'; $toggle='Pausando...'; $active=$false; $starting++ }
            'error' { $color='#F09FAD'; $badge='VERIFICAR'; $toggle='↻  Tentar de novo'; $waiting++ }
            'conflict' { $color='#EDC482'; $badge='PORTA EM USO'; $toggle='Indisponível'; $active=$false; $waiting++ }
            default { $waiting++ }
        }
        if ($state.Managed -and $status -ne 'stopping') { $stoppable++ }
        $view.Badge.Text=$badge; $view.Badge.Foreground=$color; $view.Dot.Fill=$color
        $view.Message.Text=$state.Message; $view.Message.ToolTip=$state.Message
        $view.Toggle.Content=$toggle; $view.Toggle.IsEnabled=$active
        $view.Toggle.Style=if ($status -in @('paused','error')) { $script:Window.Resources['Primary'] } else { $script:Window.Resources['Button'] }
        $view.Open.IsEnabled=$state.WebAvailable
        $view.Progress.Visibility=if ($status -in @('starting','stopping')) { 'Visible' } else { 'Collapsed' }
        $view.More.ContextMenu.Items[0].IsEnabled=($state.Managed -and $status -eq 'online')
    }
    $script:Window.FindName('OnlineCount').Text='{0:00}' -f $online
    $script:Window.FindName('StartingCount').Text='{0:00}' -f $starting
    $script:Window.FindName('PausedCount').Text='{0:00}' -f $waiting
    $script:Window.FindName('PauseAllButton').IsEnabled=($stoppable -gt 0)
    $script:Window.FindName('OpenAllButton').IsEnabled=(@($script:ViewStates.Values | Where-Object WebAvailable).Count -gt 0)
}
function Invoke-UiAction([string]$Action,[string]$ProjectKey='') {
    try {
        $profile=$script:Profiles | Where-Object Key -eq $ProjectKey
        switch ($Action) {
            'startAll' {
                $result=Request-StartAll
                Set-Activity ('Iniciar todos: {0} iniciando · {1} já em execução · {2} precisam de atenção.' -f $result.Started,($result.Existing+$result.External),$result.Failed)
            }
            'stopAll' { $count=Request-StopAll; Set-Activity ('Pausa solicitada para {0} servidor(es) da central. Seus dados ficam preservados.' -f $count) }
            'toggle' {
                if ($script:ViewStates[$ProjectKey].Managed) { $null=Request-Stop $profile; Set-Activity ($profile.Name+' está sendo pausado.') }
                else { $null=Request-Start $profile; Set-Activity ($profile.Name+' está iniciando. Você pode usar os outros projetos enquanto aguarda.') }
            }
            'open' { Start-Process -FilePath (Get-ProjectUrl $profile) }
            'openAll' {
                $count=0
                foreach ($p in $script:Profiles) {
                    if ($script:ViewStates[$p.Key].WebAvailable) { Start-Process -FilePath (Get-ProjectUrl $p); $count++ }
                }
                Set-Activity ('{0} sistema(s) aberto(s) no navegador.' -f $count)
            }
            'restart' { $script:RestartQueue[$ProjectKey]=$true; $null=Request-Stop $profile; Set-Activity ($profile.Name+' será reiniciado.') }
            'folder' { Start-Process -FilePath explorer.exe -ArgumentList ('"{0}"' -f (Get-ProjectPath $profile)) }
            'logs' { Show-LogWindow $profile }
        }
        Update-Dashboard
    } catch {
        if ($ProjectKey) { $script:ActionErrors[$ProjectKey]=$_.Exception.Message }
        Set-Activity $_.Exception.Message
    }
}
function Show-LogWindow($Profile) {
    $dialog=New-Object Windows.Window
    $dialog.Title='Diagnóstico · '+$Profile.Name; $dialog.Width=850; $dialog.Height=540
    $dialog.Owner=$script:Window; $dialog.WindowStartupLocation='CenterOwner'
    $dialog.Background='#111A28'; $dialog.Foreground='#C4D2E8'
    $text=New-Object Windows.Controls.TextBox
    $text.IsReadOnly=$true; $text.TextWrapping='Wrap'; $text.VerticalScrollBarVisibility='Auto'
    $text.Background='#111A28'; $text.Foreground='#C4D2E8'; $text.BorderThickness=0; $text.Padding=22
    $text.FontFamily='Consolas'; $text.FontSize=12
    $state=Read-State $Profile
    $content=@($Profile.Name,('Site: '+(Get-ProjectUrl $Profile)),'', $state.message)
    foreach ($suffix in @('.log','-worker-error.log')) {
        $log=Join-Path $Runtime ($Profile.Key+$suffix)
        if (Test-Path -LiteralPath $log) { $content+=@('', $log, '') + @(Get-Content -LiteralPath $log -Tail 65) }
    }
    $content+=@('', 'Logs detalhados dos serviços: .local, .runtime ou local-*.log dentro da pasta do projeto.')
    $text.Text=$content -join "`r`n"; $dialog.Content=$text
    $null=$dialog.ShowDialog()
}

if ($Mode -eq 'Library') { return }
if ($Mode -eq 'Check') {
    $script:Profiles | ForEach-Object { [pscustomobject]@{ Projeto=$_.Name; Iniciador=(Test-Path -LiteralPath (Join-Path (Get-ProjectPath $_) $_.Entry)); Site=(Get-ProjectUrl $_); PortaAPI=$_.Api; Status=(Get-Status $_).Text } } | Format-Table -AutoSize
    exit 0
}
New-Item -ItemType Directory -Force -Path $Runtime | Out-Null
if ($Mode -eq 'Worker') {
    $profile=$script:Profiles | Where-Object Key -eq $Key
    if (-not $profile) { throw 'Projeto desconhecido.' }
    Invoke-Worker $profile
    exit 0
}
if ($Mode -eq 'Render') { Show-Dashboard; exit 0 }
$dashboardLock=$null
try {
    try { $dashboardLock=[IO.File]::Open((Join-Path $Runtime 'dashboard.lock'),'OpenOrCreate','ReadWrite','None') }
    catch {
        Add-Type -AssemblyName PresentationFramework
        $null=[Windows.MessageBox]::Show('A central já está aberta. Use a janela Nexus na barra de tarefas.','Nexus','OK','Information')
        exit 0
    }
    Show-Dashboard
} catch {
    $_ | Out-String | Set-Content -LiteralPath (Join-Path $Runtime 'dashboard-error.log') -Encoding UTF8
    Add-Type -AssemblyName PresentationFramework
    $null=[Windows.MessageBox]::Show($_.Exception.Message,'Nexus · Não foi possível abrir a central','OK','Error')
    exit 1
} finally { if ($dashboardLock) { $dashboardLock.Dispose() } }
