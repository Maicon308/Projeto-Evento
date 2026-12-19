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
