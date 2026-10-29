<#
.SYNOPSIS
  Optimiza Windows 10 en equipos con disco duro (HDD): quita bloatware, telemetria y servicios innecesarios.

.DESCRIPTION
  Nivel "agresivo". NO toca Windows Update, Defender ni el plan de energia.
  Conserva: Store, Calculadora, Notas adhesivas, Captura (Snip & Sketch), Correo/Calendario y Fotos.

  Alcance real: probado en Windows 10 Pro 22H2 sobre un solo equipo (Dell Latitude 3480, HDD).
  Los ajustes especificos de HDD (SysMain, WSearch, ultimo acceso NTFS) solo se aplican si el disco
  del sistema es HDD. En Windows 11 pide confirmacion: la lista de apps y algunos ajustes son de Windows 10.

  Uso:
    .\optimize-windows.ps1 -DryRun    Muestra lo que haria, sin cambiar nada
    .\optimize-windows.ps1            Aplica los cambios (pide permisos de administrador)
    .\optimize-windows.ps1 -Revert    Deshace servicios, tareas, hosts y politicas
                                      (las apps eliminadas NO se restauran; se reinstalan desde la Store)

  Parametros:
    -Storage Auto|HDD|SSD   Tipo de disco del sistema (Auto lo detecta; si no puede, trata el equipo como SSD)
    -Yes                    No pregunta confirmaciones (util para scripts)
    -NoRestart              No ofrece reiniciar al final

  Registro y copias de seguridad: C:\ProgramData\OptimizeWindows
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$Revert,
    [ValidateSet('Auto', 'HDD', 'SSD')]
    [string]$Storage = 'Auto',
    [switch]$Yes,
    [switch]$NoRestart
)

$ErrorActionPreference = 'Continue'

# ---------------------------------------------------------------- Auto-elevacion
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Storage', $Storage)
    if ($DryRun)    { $argList += '-DryRun' }
    if ($Revert)    { $argList += '-Revert' }
    if ($Yes)       { $argList += '-Yes' }
    if ($NoRestart) { $argList += '-NoRestart' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    exit
}

$LogDir = Join-Path $env:ProgramData 'OptimizeWindows'
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null
Start-Transcript -Path (Join-Path $LogDir ("log_{0}.txt" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))) | Out-Null

$ServicesBackup = Join-Path $LogDir 'servicios_originales.csv'
$TasksBackup    = Join-Path $LogDir 'tareas_originales.csv'
$HostsFile      = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
$HostsBackup    = Join-Path $LogDir 'hosts.original'
$HostsBegin     = '# BEGIN OptimizeWindows'
$HostsEnd       = '# END OptimizeWindows'

# ---------------------------------------------------------------- Ayudantes
function Step {
    param([string]$Description, [scriptblock]$Action)
    if ($DryRun) {
        Write-Host "[SIMULACION] $Description" -ForegroundColor Yellow
        return
    }
    try {
        & $Action
        Write-Host "[OK] $Description" -ForegroundColor Green
    } catch {
        Write-Host "[FALLO] $Description : $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Set-Reg {
    param($Path, $Name, $Value, $Type = 'DWord')
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

# Ejecuta un bloque sobre el registro de cada usuario local (cargado o no) y del usuario por defecto
function Invoke-ForEachUserHive {
    param([scriptblock]$Action)

    $targets = @()
    $profileList = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    foreach ($p in (Get-ChildItem $profileList | Where-Object { $_.PSChildName -match '^S-1-5-21-' })) {
        $dir = (Get-ItemProperty $p.PSPath).ProfileImagePath
        $targets += [pscustomobject]@{ Name = $p.PSChildName; Dat = (Join-Path $dir 'NTUSER.DAT') }
    }
    $targets += [pscustomobject]@{ Name = 'Default'; Dat = 'C:\Users\Default\NTUSER.DAT' }

    foreach ($t in $targets) {
        $root = "Registry::HKEY_USERS\$($t.Name)"
        $weLoaded = $false
        if ($t.Name -eq 'Default' -or -not (Test-Path $root)) {
            if (-not (Test-Path $t.Dat)) { continue }
            $root = "Registry::HKEY_USERS\TMP_$($t.Name)"
            reg load "HKU\TMP_$($t.Name)" $t.Dat | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Host "No se pudo cargar $($t.Dat)" -ForegroundColor Red; continue }
            $weLoaded = $true
        }
        try { & $Action $root }
        finally {
            if ($weLoaded) {
                [gc]::Collect(); [gc]::WaitForPendingFinalizers()
                Start-Sleep -Milliseconds 400
                reg unload "HKU\TMP_$($t.Name)" | Out-Null
            }
        }
    }
}

# Devuelve 'HDD', 'SSD' o 'Unknown' para el disco donde esta Windows
function Get-SystemDiskType {
    try {
        $disk = Get-Partition -DriveLetter $env:SystemDrive.TrimEnd(':') -ErrorAction Stop | Get-Disk -ErrorAction Stop
        $phys = Get-PhysicalDisk -ErrorAction Stop | Where-Object { $_.DeviceId -eq $disk.Number.ToString() } | Select-Object -First 1
        if ($phys -and $phys.MediaType -in 'HDD', 'SSD') { return [string]$phys.MediaType }
    } catch { }
    return 'Unknown'
}

function Confirm-Continue {
    param([string]$Question)
    if ($Yes -or $DryRun) { return $true }
    return ((Read-Host "$Question (S/N)") -match '^[sSyY]')
}

function Remove-HostsBlock {
    if (-not (Test-Path $HostsFile)) { return }
    $out = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($line in (Get-Content $HostsFile)) {
        if ($line -eq $HostsBegin) { $skip = $true; continue }
        if ($line -eq $HostsEnd)   { $skip = $false; continue }
        if (-not $skip) { $out.Add($line) }
    }
    Set-Content -Path $HostsFile -Value $out -Encoding ASCII
}

# ---------------------------------------------------------------- Definiciones
# Politicas de maquina (HKLM). En Revert se eliminan estos valores.
$Policies = @(
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowTelemetry', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'DoNotShowFeedbackNotifications', 1),
    @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection', 'AllowTelemetry', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo', 'DisabledByGroupPolicy', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsConsumerFeatures', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableWindowsSpotlightFeatures', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableSoftLanding', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent', 'DisableTailoredExperiencesWithDiagnosticData', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'AllowCortana', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'DisableWebSearch', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'ConnectedSearchUseWeb', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search', 'AllowSearchToUseLocation', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'EnableActivityFeed', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'PublishUserActivities', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\System', 'UploadUserActivities', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Error Reporting', 'Disabled', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'AITEnable', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppCompat', 'DisableInventory', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR', 'AllowGameDVR', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive', 'DisableFileSyncNGSC', 1),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization', 'DODownloadMode', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds', 'EnableFeeds', 0),
    @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors', 'DisableLocation', 1)
)

# Servicios que se desactivan (nivel agresivo). Windows Update, Defender y red NO estan aqui.
$ServicesToDisable = @(
    'DiagTrack', 'dmwappushservice', 'WerSvc', 'diagnosticshub.standardcollector.service',
    'MapsBroker', 'lfsvc', 'RetailDemo', 'WMPNetworkSvc', 'Fax',
    'XblAuthManager', 'XblGameSave', 'XboxGipSvc', 'XboxNetApiSvc', 'TrkWks', 'PhoneSvc',
    'wisvc', 'SEMgrSvc'
)
# Solo para HDD: Superfetch y el indexador castigan el disco mecanico. En SSD no aportan y empeoran la busqueda.
$HddOnlyServices = @('SysMain', 'WSearch')

# Tareas programadas de telemetria
$TasksToDisable = @(
    @('\Microsoft\Windows\Application Experience\', 'Microsoft Compatibility Appraiser'),
    @('\Microsoft\Windows\Application Experience\', 'ProgramDataUpdater'),
    @('\Microsoft\Windows\Application Experience\', 'StartupAppTask'),
    @('\Microsoft\Windows\Customer Experience Improvement Program\', 'Consolidator'),
    @('\Microsoft\Windows\Customer Experience Improvement Program\', 'UsbCeip'),
    @('\Microsoft\Windows\Customer Experience Improvement Program\', 'KernelCeipTask'),
    @('\Microsoft\Windows\DiskDiagnostic\', 'Microsoft-Windows-DiskDiagnosticDataCollector'),
    @('\Microsoft\Windows\Feedback\Siuf\', 'DmClient'),
    @('\Microsoft\Windows\Feedback\Siuf\', 'DmClientOnScenarioDownload'),
    @('\Microsoft\Windows\Windows Error Reporting\', 'QueueReporting'),
    @('\Microsoft\Windows\Maps\', 'MapsToastTask'),
    @('\Microsoft\Windows\Maps\', 'MapsUpdateTask'),
    @('\Microsoft\XblGameSave\', 'XblGameSaveTask'),
    @('\Microsoft\Windows\NetTrace\', 'GatherNetworkInfo'),
    @('\Microsoft\Windows\Autochk\', 'Proxy'),
    @('\Microsoft\Windows\Device Information\', 'Device')
)

# Apps a eliminar (se conservan Store, Calculadora, Notas, Captura, Correo/Calendario, Fotos)
$AppsToRemove = @(
    'Microsoft.3DBuilder', 'Microsoft.Microsoft3DViewer', 'Microsoft.Print3D', 'Microsoft.MSPaint',
    'Microsoft.MixedReality.Portal', 'Microsoft.BingNews', 'Microsoft.BingWeather',
    'Microsoft.BingFinance', 'Microsoft.BingSports', 'Microsoft.GetHelp', 'Microsoft.Getstarted',
    'Microsoft.Messaging', 'Microsoft.MicrosoftOfficeHub', 'Microsoft.MicrosoftSolitaireCollection',
    'Microsoft.Office.OneNote', 'Microsoft.OneConnect', 'Microsoft.People', 'Microsoft.SkypeApp',
    'Microsoft.Wallet', 'Microsoft.WindowsAlarms', 'Microsoft.WindowsFeedbackHub',
    'Microsoft.WindowsMaps', 'Microsoft.WindowsSoundRecorder', 'Microsoft.YourPhone',
    'Microsoft.ZuneMusic', 'Microsoft.ZuneVideo', 'Microsoft.XboxApp', 'Microsoft.XboxGameOverlay',
    'Microsoft.XboxGamingOverlay', 'Microsoft.XboxIdentityProvider',
    'Microsoft.XboxSpeechToTextOverlay', 'Microsoft.Xbox.TCUI', 'Microsoft.GamingApp',
    'Microsoft.549981C3F5F10', 'Microsoft.MicrosoftTeams', 'MicrosoftTeams', 'Clipchamp.Clipchamp',
    'Microsoft.Todos', 'Microsoft.PowerAutomateDesktop',
    '*king.com*', '*CandyCrush*', '*Spotify*', '*Netflix*', '*Disney*', '*TikTok*', '*Facebook*',
    '*Instagram*', '*Twitter*', '*LinkedIn*', '*Amazon*', '*Hulu*', '*PicsArt*', '*Flipboard*',
    '*Pandora*', '*Duolingo*', '*EclipseManager*', '*ActiproSoftware*', '*AdobePhotoshopExpress*'
)
$AppsProtected = @(
    'Microsoft.WindowsStore*', 'Microsoft.StorePurchaseApp', 'Microsoft.Services.Store*',
    'Microsoft.DesktopAppInstaller', 'Microsoft.WindowsCalculator', 'Microsoft.MicrosoftStickyNotes',
    'Microsoft.ScreenSketch', 'Microsoft.Windows.Photos', 'microsoft.windowscommunicationsapps',
    'Microsoft.WindowsCamera', 'Microsoft.VCLibs*', 'Microsoft.NET*', 'Microsoft.UI.Xaml*',
    'Microsoft.HEIFImageExtension', 'Microsoft.WebpImageExtension', 'Microsoft.VP9VideoExtensions'
)

$TelemetryHosts = @(
    'vortex.data.microsoft.com', 'vortex-win.data.microsoft.com', 'telecommand.telemetry.microsoft.com',
    'oca.telemetry.microsoft.com', 'sqm.telemetry.microsoft.com', 'watson.telemetry.microsoft.com',
    'redir.metaservices.microsoft.com', 'choice.microsoft.com', 'df.telemetry.microsoft.com',
    'reports.wes.df.telemetry.microsoft.com', 'services.wes.df.telemetry.microsoft.com',
    'sqm.df.telemetry.microsoft.com', 'telemetry.microsoft.com', 'watson.ppe.telemetry.microsoft.com',
    'telemetry.appex.bing.net', 'telemetry.urs.microsoft.com'
)

# Ajustes por usuario (se aplican a cada perfil existente y al perfil por defecto)
$PerUserSettings = {
    param($r)
    $adv = "$r\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
    $cdm = "$r\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"

    # Rendimiento visual (se mantiene el suavizado de fuentes para que se lea bien)
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" 'VisualFXSetting' 2
    Set-Reg "$r\Control Panel\Desktop" 'UserPreferencesMask' ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00)) 'Binary'
    Set-Reg "$r\Control Panel\Desktop" 'MenuShowDelay' '0' 'String'
    Set-Reg "$r\Control Panel\Desktop" 'FontSmoothing' '2' 'String'
    Set-Reg "$r\Control Panel\Desktop\WindowMetrics" 'MinAnimate' '0' 'String'
    Set-Reg $adv 'TaskbarAnimations' 0
    Set-Reg $adv 'ListviewShadow' 0
    Set-Reg "$r\Software\Microsoft\Windows\DWM" 'EnableAeroPeek' 0

    # Barra de tareas y menu Inicio sin ruido
    Set-Reg $adv 'ShowTaskViewButton' 0
    Set-Reg $adv 'ShowSyncProviderNotifications' 0
    Set-Reg $adv 'Start_TrackProgs' 0
    Set-Reg "$adv\People" 'PeopleBand' 0
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\Feeds" 'ShellFeedsTaskbarViewMode' 2
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\Search" 'SearchboxTaskbarMode' 0
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\Search" 'BingSearchEnabled' 0
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\Search" 'CortanaConsent' 0

    # Anuncios, sugerencias y apps instaladas en silencio
    foreach ($n in 'ContentDeliveryAllowed', 'OemPreInstalledAppsEnabled', 'PreInstalledAppsEnabled',
                   'PreInstalledAppsEverEnabled', 'SilentInstalledAppsEnabled', 'SoftLandingEnabled',
                   'SystemPaneSuggestionsEnabled', 'RotatingLockScreenEnabled',
                   'RotatingLockScreenOverlayEnabled', 'FeatureManagementEnabled',
                   'SubscribedContent-310093Enabled', 'SubscribedContent-338381Enabled',
                   'SubscribedContent-338387Enabled', 'SubscribedContent-338388Enabled',
                   'SubscribedContent-338389Enabled', 'SubscribedContent-338393Enabled',
                   'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled') {
        Set-Reg $cdm $n 0
    }
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" 'Enabled' 0
    Set-Reg "$r\Software\Microsoft\Windows\CurrentVersion\Privacy" 'TailoredExperiencesWithDiagnosticDataEnabled' 0
    Set-Reg "$r\Software\Microsoft\Input\TIPC" 'Enabled' 0

    # Programas que se lanzan solos al iniciar sesion (OneDrive y el arranque en segundo plano de Edge)
    $run = "$r\Software\Microsoft\Windows\CurrentVersion\Run"
    if (Test-Path $run) {
        $props = (Get-Item $run).Property | Where-Object { $_ -eq 'OneDriveSetup' -or $_ -eq 'OneDrive' -or $_ -like 'MicrosoftEdgeAutoLaunch*' }
        foreach ($p in $props) { Remove-ItemProperty -Path $run -Name $p -ErrorAction SilentlyContinue }
    }
}

# ================================================================ REVERT
if ($Revert) {
    Write-Host "`n=== REVERTIR CAMBIOS ===" -ForegroundColor Cyan
    Step 'Restaurar servicios a su estado original' {
        if (-not (Test-Path $ServicesBackup)) { throw "No existe $ServicesBackup" }
        foreach ($s in (Import-Csv $ServicesBackup)) {
            $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)"
            if (Test-Path $key) {
                Set-ItemProperty -Path $key -Name Start -Value ([int]$s.Start)
                if ($s.DelayedAutostart -ne '') { Set-ItemProperty -Path $key -Name DelayedAutostart -Value ([int]$s.DelayedAutostart) }
            }
        }
    }
    Step 'Reactivar tareas programadas' {
        if (-not (Test-Path $TasksBackup)) { throw "No existe $TasksBackup" }
        foreach ($t in (Import-Csv $TasksBackup)) {
            Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction SilentlyContinue | Out-Null
        }
    }
    Step 'Quitar bloque de telemetria del archivo hosts' { Remove-HostsBlock }
    Step 'Eliminar politicas aplicadas por este script' {
        foreach ($p in $Policies) { Remove-ItemProperty -Path $p[0] -Name $p[1] -ErrorAction SilentlyContinue }
    }
    Write-Host "`nListo. Reinicia el equipo. Los ajustes visuales por usuario y las apps eliminadas no se revierten." -ForegroundColor Cyan
    Stop-Transcript | Out-Null
    exit
}

# ================================================================ APLICAR
Write-Host "`n=== OPTIMIZAR WINDOWS (agresivo) ===" -ForegroundColor Cyan
if ($DryRun) { Write-Host 'Modo simulacion: no se cambia nada.' -ForegroundColor Yellow }

$os = Get-CimInstance Win32_OperatingSystem
$build = [int]$os.BuildNumber
if ($build -lt 10240) {
    Write-Host "Este script es para Windows 10 (detectado: $($os.Caption), build $build). No se hace nada." -ForegroundColor Red
    Stop-Transcript | Out-Null
    exit 1
}

$diskType = if ($Storage -eq 'Auto') { Get-SystemDiskType } else { $Storage }
$isHdd = ($diskType -eq 'HDD')

Write-Host "Sistema : $($os.Caption) (build $build)"
Write-Host "Disco   : $diskType$(if ($Storage -eq 'Auto') { ' (detectado)' } else { ' (indicado con -Storage)' })"
if ($isHdd) {
    Write-Host 'Se aplican tambien los ajustes de HDD: SysMain, WSearch y ultimo acceso NTFS.'
} else {
    Write-Host 'Ajustes de HDD (SysMain, WSearch, ultimo acceso NTFS): se OMITEN. Usa -Storage HDD para forzarlos.' -ForegroundColor Yellow
}
if ($os.Caption -match 'Home') {
    Write-Host 'Aviso: en Windows Home la telemetria no baja del nivel basico y algunas politicas no aplican.' -ForegroundColor Yellow
}
if ($build -ge 22000) {
    Write-Host 'Aviso: esto es Windows 11. El script esta probado solo en Windows 10; la lista de apps y algunos ajustes de Inicio/barra no coinciden.' -ForegroundColor Yellow
    if (-not (Confirm-Continue 'Continuar de todos modos en Windows 11')) { Stop-Transcript | Out-Null; exit }
} elseif (-not (Confirm-Continue 'Continuar')) {
    Stop-Transcript | Out-Null
    exit
}

$ServicesToApply = @($ServicesToDisable)
if ($isHdd) { $ServicesToApply += $HddOnlyServices }

# 1. Punto de restauracion
Step 'Crear punto de restauracion "Antes de optimizar"' {
    Enable-ComputerRestore -Drive "$env:SystemDrive\"
    Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' 'SystemRestorePointCreationFrequency' 0
    Checkpoint-Computer -Description 'Antes de optimizar' -RestorePointType MODIFY_SETTINGS
}

# 2. Politicas de telemetria, anuncios y funciones innecesarias
foreach ($p in $Policies) {
    Step ("Politica {0} = {1}" -f $p[1], $p[2]) { Set-Reg $p[0] $p[1] $p[2] }
}

# 3. Servicios (se guarda el estado original para poder revertir)
Step 'Guardar estado original de los servicios' {
    if (-not (Test-Path $ServicesBackup)) {
        $rows = foreach ($n in $ServicesToApply) {
            $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$n"
            if (Test-Path $key) {
                $props = Get-ItemProperty $key
                [pscustomobject]@{ Name = $n; Start = $props.Start; DelayedAutostart = $props.DelayedAutostart }
            }
        }
        $rows | Export-Csv -Path $ServicesBackup -NoTypeInformation
    }
}
foreach ($n in $ServicesToApply) {
    Step "Desactivar servicio $n" {
        $svc = Get-Service -Name $n -ErrorAction SilentlyContinue
        if ($svc) {
            if ($svc.Status -eq 'Running') { Stop-Service -Name $n -Force -ErrorAction SilentlyContinue }
            Set-Service -Name $n -StartupType Disabled
        }
    }
}

# 4. Tareas programadas
Step 'Guardar estado original de las tareas programadas' {
    if (-not (Test-Path $TasksBackup)) {
        $rows = foreach ($t in $TasksToDisable) {
            $task = Get-ScheduledTask -TaskPath $t[0] -TaskName $t[1] -ErrorAction SilentlyContinue
            if ($task -and $task.State -ne 'Disabled') { [pscustomobject]@{ Path = $t[0]; Name = $t[1] } }
        }
        $rows | Export-Csv -Path $TasksBackup -NoTypeInformation
    }
}
foreach ($t in $TasksToDisable) {
    Step "Desactivar tarea $($t[1])" {
        Disable-ScheduledTask -TaskPath $t[0] -TaskName $t[1] -ErrorAction Stop | Out-Null
    }
}

# 5. Hosts: bloquear dominios de telemetria (no incluye dominios de Windows Update ni de la Store)
Step 'Bloquear dominios de telemetria en el archivo hosts' {
    if (-not (Test-Path $HostsBackup)) { Copy-Item $HostsFile $HostsBackup }
    Remove-HostsBlock
    $block = @($HostsBegin) + ($TelemetryHosts | ForEach-Object { "0.0.0.0 $_" }) + @($HostsEnd)
    Add-Content -Path $HostsFile -Value $block -Encoding ASCII
}

# 6. Apps de Microsoft Store (bloatware)
Step 'Eliminar apps preinstaladas innecesarias' {
    $removed = 0
    $installed = Get-AppxPackage -AllUsers
    foreach ($pkg in $installed) {
        $name = $pkg.Name
        if ($AppsProtected | Where-Object { $name -like $_ }) { continue }
        if ($AppsToRemove | Where-Object { $name -like $_ }) {
            try {
                Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
                Write-Host "   - $name"
                $removed++
            } catch {
                # Un paquete que falla (p. ej. 0x80070002 ya eliminado/huerfano) no debe cortar el resto
                Write-Host "   ! $name : omitido ($($_.Exception.Message.Split([Environment]::NewLine)[0]))" -ForegroundColor Yellow
            }
        }
    }
    foreach ($prov in (Get-AppxProvisionedPackage -Online)) {
        $name = $prov.DisplayName
        if ($AppsProtected | Where-Object { $name -like $_ }) { continue }
        if ($AppsToRemove | Where-Object { $name -like $_ }) {
            try { Remove-AppxProvisionedPackage -Online -PackageName $prov.PackageName -ErrorAction Stop | Out-Null }
            catch { Write-Host "   ! $name (aprovisionado): omitido" -ForegroundColor Yellow }
        }
    }
    Write-Host "   Paquetes eliminados: $removed"
}

# 7. OneDrive
Step 'Desinstalar OneDrive' {
    Get-Process OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force
    $setup = Join-Path $env:SystemRoot 'SysWOW64\OneDriveSetup.exe'
    if (-not (Test-Path $setup)) { $setup = Join-Path $env:SystemRoot 'System32\OneDriveSetup.exe' }
    if (Test-Path $setup) { Start-Process $setup -ArgumentList '/uninstall' -Wait }
}

# 8. Ajustes por usuario (perfiles actuales y futuros)
Step 'Aplicar ajustes visuales, de privacidad y de anuncios a todos los usuarios' {
    Invoke-ForEachUserHive $PerUserSettings
}

# 9. Disco y Defender
if ($isHdd) {
    Step 'Reducir escrituras en el HDD (no registrar ultimo acceso)' {
        fsutil behavior set disablelastaccess 1 | Out-Null
    }
}
Step 'Limitar el consumo de Defender durante los analisis (sigue activo)' {
    Set-MpPreference -ScanAvgCPULoadFactor 20 -EnableLowCpuPriority $true -ScanOnlyIfIdleEnabled $true
}

# 10. Limpieza
Step 'Limpiar archivos temporales' {
    Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$env:SystemRoot\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
}

Write-Host "`n=== TERMINADO ===" -ForegroundColor Cyan
Write-Host "Registro y copias de seguridad: $LogDir"
Write-Host 'Pendiente manual: en Edge, edge://settings/system -> desactivar "Aumento de rendimiento de inicio" y "Seguir ejecutando extensiones y aplicaciones en segundo plano".'
Stop-Transcript | Out-Null

if (-not $DryRun -and -not $NoRestart -and -not $Yes) {
    $answer = Read-Host 'Reiniciar ahora para aplicar todo? (S/N)'
    if ($answer -match '^[sSyY]') { Restart-Computer -Force }
}
