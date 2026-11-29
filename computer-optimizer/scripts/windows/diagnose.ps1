<#
.SYNOPSIS
  Read-only health and performance scan for Windows 10/11. Changes nothing.

.DESCRIPTION
  Collects hardware, memory, GPU, storage, startup, power, security and stability
  data, then applies heuristics to produce a prioritized list of findings.
  Works without admin (some checks are skipped and say so). Compatible with
  Windows PowerShell 5.1 and PowerShell 7+.

.PARAMETER Json
  Also write the full result as JSON to this path (default: a file next to the
  report in %LOCALAPPDATA%\ComputerOptimizer\).

.PARAMETER Quick
  Skip folder-size measurements (faster on huge profiles).

.PARAMETER Deep
  Also measure the size of every top-level folder in the user profile.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\diagnose.ps1
  powershell -ExecutionPolicy Bypass -File .\diagnose.ps1 -Deep
#>
[CmdletBinding()]
param(
    [string]$Json,
    [switch]$Quick,
    [switch]$Deep
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
$started = Get-Date

$stateDir = Join-Path $env:LOCALAPPDATA 'ComputerOptimizer'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
if (-not $Json) { $Json = Join-Path $stateDir ("diagnose-{0:yyyyMMdd-HHmmss}.json" -f $started) }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$findings = New-Object System.Collections.ArrayList
$skipped  = New-Object System.Collections.ArrayList

function Add-Finding {
    param([ValidateSet('high','medium','low','info')][string]$Severity, [string]$Area, [string]$Message, [string]$Action = '')
    [void]$findings.Add([pscustomobject]@{ severity = $Severity; area = $Area; message = $Message; action = $Action })
}
function GB([double]$bytes) { [math]::Round($bytes / 1GB, 2) }
function MB([double]$bytes) { [math]::Round($bytes / 1MB, 0) }
function Get-FolderBytes([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return 0 }
    # robocopy in list-only mode is ~10x faster than Get-ChildItem on big trees; /XJ skips junction loops
    $rc = & robocopy.exe $Path 'NUL' /L /S /NJH /BYTES /NFL /NDL /NC /XJ /R:0 /W:0 2>$null
    $line = $rc | Where-Object { $_ -match '^\s*Bytes\s*:\s*(\d+)' } | Select-Object -First 1
    if ($line -and $line -match '^\s*Bytes\s*:\s*(\d+)') { return [double]$Matches[1] }
    # fallback (non-English robocopy output)
    $sum = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    if ($sum) { return [double]$sum } else { return 0 }
}
function Get-RegValue([string]$Path, [string]$Name) {
    $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $item) { return $item.$Name } else { return $null }
}

# ---------------------------------------------------------------- OS
$os  = Get-CimInstance Win32_OperatingSystem
$cs  = Get-CimInstance Win32_ComputerSystem
$cv  = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$build = [int]$cv.CurrentBuildNumber
$isWin11 = $build -ge 22000
$uptime = (Get-Date) - $os.LastBootUpTime
$osInfo = [ordered]@{
    caption        = $os.Caption
    display_version= $cv.DisplayVersion
    build          = "$($cv.CurrentBuildNumber).$($cv.UBR)"
    is_windows11   = $isWin11
    install_date   = $os.InstallDate
    last_boot      = $os.LastBootUpTime
    uptime_days    = [math]::Round($uptime.TotalDays, 1)
    is_admin       = $isAdmin
    part_of_domain = [bool]$cs.PartOfDomain
}
if (-not $isWin11) {
    Add-Finding 'high' 'os' "Windows 10 is out of support (since 14 Oct 2025). Consumer ESU security updates run until 12 Oct 2027 (free via Microsoft-account settings sync, Rewards points, or paid) - or upgrade to Windows 11 if PC Health Check says it is eligible." 'guide:windows10-eol'
}
if ($uptime.TotalDays -gt 7) {
    Add-Finding 'medium' 'os' ("Uptime is {0:N0} days. A full restart (not shutdown, which uses Fast Startup) clears leaked memory and applies pending updates." -f $uptime.TotalDays) 'guide:restart'
}
$pendingReboot = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                 (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
$osInfo.pending_reboot = $pendingReboot
if ($pendingReboot) { Add-Finding 'medium' 'os' 'A reboot is pending to finish installing updates.' 'guide:restart' }
$managedPolicies = (Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate') -or $cs.PartOfDomain
$osInfo.looks_managed = [bool]$managedPolicies
if ($cs.PartOfDomain) { Add-Finding 'info' 'os' 'This PC is joined to a domain (work/school managed). Avoid changing policies, security settings or services that IT controls.' '' }

# ---------------------------------------------------------------- Hardware
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$encl = Get-CimInstance Win32_SystemEnclosure
$battery = Get-CimInstance Win32_Battery
$laptopChassis = @(8,9,10,11,12,14,18,21,30,31,32)
$isLaptop = ($cs.PCSystemType -eq 2) -or [bool]$battery -or (@($encl.ChassisTypes | Where-Object { $laptopChassis -contains $_ }).Count -gt 0)
$bios = Get-CimInstance Win32_BIOS
$hw = [ordered]@{
    manufacturer = $cs.Manufacturer
    model        = $cs.Model
    system_sku   = $cs.SystemSKUNumber
    is_laptop    = $isLaptop
    cpu          = $cpu.Name.Trim()
    cores        = $cpu.NumberOfCores
    threads      = $cpu.NumberOfLogicalProcessors
    cpu_max_mhz  = $cpu.MaxClockSpeed
    cpu_load_pct = $cpu.LoadPercentage
    bios_version = $bios.SMBIOSBIOSVersion
    bios_date    = $bios.ReleaseDate
}
if ($bios.ReleaseDate -and ((Get-Date) - $bios.ReleaseDate).TotalDays -gt 730) {
    Add-Finding 'low' 'firmware' ("BIOS/UEFI is from {0:yyyy-MM}. Check the {1} support page for model {2} for firmware and chipset updates (stability, power and sometimes performance fixes)." -f $bios.ReleaseDate, $cs.Manufacturer, $cs.Model) 'research:bios'
}

# OEM control apps own power modes, MUX/GPU mode, fan curves and charge limits on most laptops
$appxNames = @(Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
$uninst = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | ForEach-Object { $_.DisplayName } | Where-Object { $_ })
$installedText = ($appxNames + $uninst) -join "`n"
$vendorApps = [ordered]@{
    'Lenovo Vantage'          = 'LenovoUtility|LenovoCompanion|Lenovo Vantage'
    'Lenovo Legion Space'     = 'LegionSpace|Legion Space'
    'ASUS Armoury Crate'      = 'ArmouryCrate|Armoury Crate'
    'MyASUS'                  = 'ASUSPCAssistant|MyASUS'
    'MSI Center'              = 'MSICenter|MSI Center'
    'Dell/Alienware'          = 'Dell Optimizer|SupportAssist|Alienware Command Center|AWCC'
    'HP OMEN Gaming Hub'      = 'OMENCommandCenter|OMEN Gaming Hub'
    'HP Support Assistant'    = 'HPSupportAssistant|HP Support Assistant'
    'Acer NitroSense/Predator'= 'NitroSense|PredatorSense|Acer Care Center'
    'Razer Synapse'           = 'Razer Synapse'
}
$hw.vendor_tools = @($vendorApps.Keys | Where-Object { $installedText -match $vendorApps[$_] })

# ---------------------------------------------------------------- Memory
$totalRam = [double]$cs.TotalPhysicalMemory
$freeRam  = [double]$os.FreePhysicalMemory * 1KB
$commitLimit = [double]$os.TotalVirtualMemorySize * 1KB
$commitUsed  = $commitLimit - ([double]$os.FreeVirtualMemory * 1KB)
$modules = @(Get-CimInstance Win32_PhysicalMemory)
$arrays  = Get-CimInstance Win32_PhysicalMemoryArray
$slots   = ($arrays | Measure-Object -Property MemoryDevices -Sum).Sum
$moduleInfo = @($modules | ForEach-Object {
    [pscustomobject]@{
        slot = $_.DeviceLocator; bank = $_.BankLabel; size_gb = GB $_.Capacity; manufacturer = ($_.Manufacturer -as [string]).Trim()
        part = ($_.PartNumber -as [string]).Trim(); rated_mhz = $_.Speed; running_mhz = $_.ConfiguredClockSpeed
    }
})
$compression = Get-Process -Name 'Memory Compression' -ErrorAction SilentlyContinue
$pf = Get-CimInstance Win32_PageFileUsage
$pfAuto = $cs.AutomaticManagedPagefile
$pfSettings = @(Get-CimInstance Win32_PageFileSetting)
$hardFaults = $null
try {
    $c = Get-Counter '\Memory\Pages Input/sec','\Memory\Available MBytes' -SampleInterval 1 -MaxSamples 3 -ErrorAction Stop
    $hardFaults = [math]::Round((($c.CounterSamples | Where-Object { $_.Path -like '*pages input/sec' }) | Measure-Object CookedValue -Average).Average, 1)
} catch { [void]$skipped.Add('memory counters (Get-Counter unavailable or localized)') }

$mem = [ordered]@{
    total_gb          = GB $totalRam
    available_gb      = GB $freeRam
    used_pct          = [math]::Round((1 - $freeRam / $totalRam) * 100, 0)
    commit_used_gb    = GB $commitUsed
    commit_limit_gb   = GB $commitLimit
    commit_pct_of_ram = [math]::Round($commitUsed / $totalRam * 100, 0)
    compressed_mb     = if ($compression -and $compression.WorkingSet64) { MB $compression.WorkingSet64 } else { 'n/a (admin)' }
    hard_faults_per_s = $hardFaults
    slots_total       = $slots
    modules           = $moduleInfo
    pagefile_auto     = $pfAuto
    pagefile_in_use_mb= ($pf | Measure-Object -Property CurrentUsage -Sum).Sum
    pagefile_alloc_mb = ($pf | Measure-Object -Property AllocatedBaseSize -Sum).Sum
}
if (-not $pf -and -not $pfSettings) {
    Add-Finding 'high' 'memory' 'The page file appears to be disabled. This is a harmful old tweak: apps can crash with out-of-memory errors and crash dumps cannot be written. Restore a system-managed page file.' 'fix-pagefile'
} elseif (-not $pfAuto) {
    # Manual is only a problem when the maximum is small relative to RAM (commit-limit crashes); a generous manual size is fine
    $pfMaxMb = ($pfSettings | Measure-Object -Property MaximumSize -Sum).Sum
    if ($pfMaxMb -and $pfMaxMb -gt 0 -and $pfMaxMb -lt ($totalRam / 1MB * 0.5)) {
        Add-Finding 'medium' 'memory' ("The page file is manually capped at {0} MB - small for {1} GB RAM. Heavy workloads can hit the commit limit and crash. Restore system-managed." -f $pfMaxMb, $mem.total_gb) 'fix-pagefile'
    }
}
$mem.pagefile_max_mb = ($pfSettings | Measure-Object -Property MaximumSize -Sum).Sum
# Headroom: fine now, but adding a game/VM/build will push into paging
if ($mem.commit_pct_of_ram -gt 80 -and $mem.commit_pct_of_ram -le 100) {
    Add-Finding 'medium' 'memory' ("Committed memory is already {0}% of RAM before any heavy app. Starting a game, VM or big build will page to disk - that is the usual cause of 'laggy with many apps open'. Re-run this scan while the lag is happening to confirm." -f $mem.commit_pct_of_ram) 'startup-review'
}
if ($mem.commit_pct_of_ram -gt 100) {
    Add-Finding 'high' 'memory' ("Committed memory ({0} GB) exceeds installed RAM ({1} GB): the PC is relying on the page file, which feels like lag when switching apps. Trim startup/background apps; consider more RAM." -f $mem.commit_used_gb, $mem.total_gb) 'startup-review'
} elseif ($mem.used_pct -gt 85) {
    Add-Finding 'medium' 'memory' ("RAM is {0}% in use at the moment of the scan." -f $mem.used_pct) 'startup-review'
}
# Pages Input/sec also counts ordinary memory-mapped file reads, so only call it pressure when memory is also tight
$availPct = $freeRam / $totalRam * 100
if ($hardFaults -ne $null -and $hardFaults -gt 300 -and ($availPct -lt 15 -or $mem.commit_pct_of_ram -gt 90)) {
    Add-Finding 'medium' 'memory' ("Sustained hard page faults (~{0}/s): Windows is reading memory back from disk. That is real memory pressure." -f $hardFaults) 'startup-review'
}
if ($totalRam -lt 7.5GB) { Add-Finding 'high' 'memory' ("Only {0} GB RAM. Windows 11 plus a modern browser needs 8 GB minimum; 16 GB is the comfortable baseline. A RAM upgrade is the biggest win if the device allows it." -f $mem.total_gb) 'research:ram-upgrade' }
$underclocked = @($modules | Where-Object { $_.Speed -and $_.ConfiguredClockSpeed -and $_.ConfiguredClockSpeed -lt ($_.Speed * 0.9) })
if ($underclocked.Count -gt 0 -and -not $isLaptop) {
    Add-Finding 'medium' 'memory' ("RAM is running at {0} MHz but is rated {1} MHz. On desktops, enabling the XMP/EXPO profile in BIOS typically gives 5-15% more FPS in CPU-bound games." -f $underclocked[0].ConfiguredClockSpeed, $underclocked[0].Speed) 'guide:xmp'
} elseif (-not $isLaptop -and $modules.Count -gt 0) {
    # SMBIOS 'Speed' often reports the JEDEC speed, not the kit's XMP rating, so also flag JEDEC-default clocks
    $jedec = @(2133, 2400, 2666, 4800, 5600)
    $run = $modules[0].ConfiguredClockSpeed
    if ($jedec -contains $run) {
        Add-Finding 'low' 'memory' ("RAM runs at {0} MHz, a JEDEC default. If the kit (part {1}) is sold as faster, XMP/EXPO is probably off - confirm in BIOS or CPU-Z." -f $run, ($modules[0].PartNumber -as [string]).Trim()) 'guide:xmp'
    }
}
if ($modules.Count -eq 1 -and $slots -ge 2) {
    Add-Finding 'medium' 'memory' 'Only one RAM stick is installed while the board has 2+ slots: memory runs single-channel, which can cost integrated graphics and games a lot of performance. A matching second stick enables dual-channel.' 'research:ram-upgrade'
}

# Top processes, grouped by name
$procs = Get-Process | Where-Object { $_.Id -ne 0 -and $_.Id -ne 4 }
$topMem = @($procs | Group-Object ProcessName | ForEach-Object {
    [pscustomobject]@{ name = $_.Name; count = $_.Count; mem_mb = MB (($_.Group | Measure-Object WorkingSet64 -Sum).Sum); cpu_s = [math]::Round((($_.Group | Measure-Object CPU -Sum).Sum), 0) }
} | Sort-Object mem_mb -Descending | Select-Object -First 15)
$mem.top_processes = $topMem
$browserNames = 'chrome','msedge','firefox','brave','opera','vivaldi','arc'
$browserMb = ($topMem | Where-Object { $browserNames -contains $_.name } | Measure-Object mem_mb -Sum).Sum
if ($browserMb -gt ($totalRam / 1MB * 0.3)) {
    Add-Finding 'medium' 'memory' ("Browsers are using ~{0} MB ({1}% of RAM). Turn on Memory Saver / Sleeping tabs and prune extensions." -f $browserMb, [math]::Round($browserMb / ($totalRam / 1MB) * 100)) 'guide:browser-memory'
}

# ---------------------------------------------------------------- GPU
$gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Remote|Virtual|Basic Display|Parsec|Meta|Mirage' })
$gpuInfo = @()
$classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
$adapterKeys = Get-ChildItem $classKey -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' }
foreach ($g in $gpus) {
    $vram = $null
    foreach ($k in $adapterKeys) {
        $p = Get-ItemProperty $k.PSPath
        if ($p.DriverDesc -eq $g.Name -and $p.'HardwareInformation.qwMemorySize') { $vram = GB ([double]$p.'HardwareInformation.qwMemorySize'); break }
    }
    if (-not $vram -and $g.AdapterRAM) { $vram = GB ([double][uint32]$g.AdapterRAM) }
    $vendor = 'other'
    if ($g.Name -match 'NVIDIA') { $vendor = 'nvidia' } elseif ($g.Name -match 'AMD|Radeon') { $vendor = 'amd' } elseif ($g.Name -match 'Intel') { $vendor = 'intel' }
    $gpuInfo += [pscustomobject]@{
        name = $g.Name; vendor = $vendor; driver_version = $g.DriverVersion; driver_date = $g.DriverDate
        vram_gb = $vram; refresh_hz = $g.CurrentRefreshRate; max_refresh_hz = $g.MaxRefreshRate
        resolution = "$($g.CurrentHorizontalResolution)x$($g.CurrentVerticalResolution)"
    }
    if ($g.DriverDate -and ((Get-Date) - $g.DriverDate).TotalDays -gt 180 -and $vendor -ne 'other') {
        Add-Finding 'medium' 'gpu' ("{0} driver is from {1:yyyy-MM}. Check the vendor's latest driver for this GPU (game fixes and performance)." -f $g.Name, $g.DriverDate) 'research:gpu-driver'
    }
}
$nvsmi = $null
$nvsmiPath = Get-Command nvidia-smi -ErrorAction SilentlyContinue
if ($nvsmiPath) {
    $q = & $nvsmiPath.Source --query-gpu=name,driver_version,memory.total,memory.used,temperature.gpu,power.draw,pstate,pcie.link.gen.current,pcie.link.gen.max --format=csv,noheader,nounits 2>$null
    if ($q) { $nvsmi = $q }
}
$hags = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode'
$gameMode = Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled'
$dxGlobal = Get-RegValue 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings'
$gpuPrefs = @()
$ugp = Get-ItemProperty 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -ErrorAction SilentlyContinue
if ($ugp) {
    $gpuPrefs = @($ugp.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS|DirectXUserGlobalSettings' -and "$($_.Value)" -match 'GpuPreference=' } | ForEach-Object {
        $state = if (Test-Path -LiteralPath $_.Name) { '' } else { ' (exe missing - stale entry)' }
        "$($_.Name) => $($_.Value)$state"
    })
}
$gpuSection = [ordered]@{
    adapters          = $gpuInfo
    nvidia_smi        = $nvsmi
    hags              = switch ($hags) { 2 { 'on' } 1 { 'off' } default { 'default/unset' } }
    game_mode         = switch ($gameMode) { 0 { 'off' } 1 { 'on' } default { 'default (on)' } }
    windowed_opt      = if ($dxGlobal -match 'SwapEffectUpgradeEnable=1') { 'on' } elseif ($dxGlobal -match 'SwapEffectUpgradeEnable=0') { 'off' } else { 'default' }
    per_app_gpu_prefs = $gpuPrefs
}
foreach ($g in $gpuInfo) {
    if ($g.max_refresh_hz -and $g.refresh_hz -and $g.max_refresh_hz -gt ($g.refresh_hz + 5)) {
        $onBat = $battery -and $battery.BatteryStatus -ne 2
        $batNote = if ($onBat) { ' (Running on battery now: some laptops and "dynamic refresh rate" drop to 60 Hz on battery on purpose - check again when plugged in.)' } else { '' }
        Add-Finding $(if ($onBat) { 'low' } else { 'medium' }) 'display' ("{0} is driving the display at {1} Hz but reports up to {2} Hz. If the monitor supports it, set the higher rate in Settings > Display > Advanced display (free smoothness).{3}" -f $g.name, $g.refresh_hz, $g.max_refresh_hz, $batNote) 'guide:refresh-rate'
    }
}
if ($gameMode -eq 0) { Add-Finding 'low' 'gpu' 'Game Mode is off. On modern Windows it helps games keep CPU priority and suppresses update restarts during play.' 'game-mode' }

# ---------------------------------------------------------------- Storage
$vols = @(Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.Size -gt 1GB })
$volInfo = @($vols | ForEach-Object {
    $pct = [math]::Round($_.SizeRemaining / $_.Size * 100, 0)
    if ($pct -lt 10) { Add-Finding 'high' 'storage' ("Drive {0}: is {1}% free ({2} GB). Below ~10-15% free, SSDs slow down and updates can fail." -f $_.DriveLetter, $pct, (GB $_.SizeRemaining)) 'storage-cleanup' }
    elseif ($pct -lt 20) { Add-Finding 'medium' 'storage' ("Drive {0}: is only {1}% free ({2} GB)." -f $_.DriveLetter, $pct, (GB $_.SizeRemaining)) 'storage-cleanup' }
    [pscustomobject]@{ drive = "$($_.DriveLetter):"; label = $_.FileSystemLabel; fs = $_.FileSystemType; size_gb = GB $_.Size; free_gb = GB $_.SizeRemaining; free_pct = $pct }
})
$disks = @(Get-PhysicalDisk | ForEach-Object {
    $phys = $_; $rel = $null
    $letters = @(Get-Disk -Number $phys.DeviceId -ErrorAction SilentlyContinue | Get-Partition -ErrorAction SilentlyContinue | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter)" })
    $usedGb = 0
    foreach ($lt in $letters) { $vv = Get-Volume -DriveLetter $lt -ErrorAction SilentlyContinue; if ($vv) { $usedGb += GB ($vv.Size - $vv.SizeRemaining) } }
    if ($isAdmin) { $rel = $phys | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue }
    [pscustomobject]@{
        device_id = "$($phys.DeviceId)"; name = $phys.FriendlyName; media = "$($phys.MediaType)"; bus = "$($phys.BusType)"; size_gb = GB $phys.Size
        volumes = ($letters | ForEach-Object { "$($_):" }) -join ','; used_gb = $usedGb
        health = "$($phys.HealthStatus)"; op_status = "$($phys.OperationalStatus)"
        wear_pct = if ($rel) { $rel.Wear } else { $null }; temp_c = if ($rel) { $rel.Temperature } else { $null }
        read_errors = if ($rel) { $rel.ReadErrorsUncorrected } else { $null }
    }
})
if (-not $isAdmin) { [void]$skipped.Add('SSD wear/temperature (needs admin)') }
foreach ($d in $disks) {
    if ($d.health -and $d.health -ne 'Healthy') { Add-Finding 'high' 'storage' ("Disk '{0}' reports health '{1}'. Back up now and check the drive with the manufacturer's tool." -f $d.name, $d.health) 'guide:backup-now' }
    if ($d.wear_pct -ne $null -and $d.wear_pct -ge 80) { Add-Finding 'high' 'storage' ("SSD '{0}' wear is {1}%. Plan a replacement and keep backups current." -f $d.name, $d.wear_pct) 'guide:backup-now' }
    if ($d.media -eq 'HDD') {
        $sysDisk = (Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction SilentlyContinue | Get-Disk -ErrorAction SilentlyContinue).FriendlyName
        if ($sysDisk -eq $d.name) { Add-Finding 'high' 'storage' 'Windows is installed on a spinning hard drive. Moving to an SSD is the single biggest speed upgrade possible (boot and app launch 3-10x faster).' 'research:ssd-upgrade' }
    }
}
$trimRaw = (& fsutil behavior query DisableDeleteNotify 2>$null) -join ' '
$trim = if ($trimRaw -match 'NTFS DisableDeleteNotify = 0') { 'enabled' } elseif ($trimRaw -match 'NTFS DisableDeleteNotify = 1') { 'DISABLED' } else { 'unknown' }
if ($trim -eq 'DISABLED') { Add-Finding 'medium' 'storage' 'TRIM is disabled for NTFS. SSDs slow down over time without it.' 'enable-trim' }

$sizes = [ordered]@{}
if (-not $Quick) {
    $sizes.user_temp_mb         = MB (Get-FolderBytes $env:TEMP)
    $sizes.windows_temp_mb      = MB (Get-FolderBytes "$env:windir\Temp")
    $sizes.update_download_mb   = MB (Get-FolderBytes "$env:windir\SoftwareDistribution\Download")
    $sizes.delivery_opt_mb      = MB (Get-FolderBytes "$env:windir\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache")
    $sizes.d3d_shader_cache_mb  = MB (Get-FolderBytes "$env:LOCALAPPDATA\D3DSCache")
    $sizes.nvidia_cache_mb      = MB ((Get-FolderBytes "$env:LOCALAPPDATA\NVIDIA\DXCache") + (Get-FolderBytes "$env:LOCALAPPDATA\NVIDIA\GLCache"))
    $sizes.amd_cache_mb         = MB ((Get-FolderBytes "$env:LOCALAPPDATA\AMD\DxCache") + (Get-FolderBytes "$env:LOCALAPPDATA\AMD\DxcCache") + (Get-FolderBytes "$env:LOCALAPPDATA\AMD\VkCache"))
    $sizes.crash_dumps_mb       = MB ((Get-FolderBytes "$env:LOCALAPPDATA\CrashDumps") + (Get-FolderBytes "$env:windir\Minidump") + (Get-FolderBytes "$env:ProgramData\Microsoft\Windows\WER"))
    $sizes.downloads_mb         = MB (Get-FolderBytes (Join-Path $env:USERPROFILE 'Downloads'))
    $sizes.recycle_bin_mb       = MB (Get-FolderBytes "$env:SystemDrive\`$Recycle.Bin")
    $sizes.windows_old_mb       = if (Test-Path "$env:SystemDrive\Windows.old") { MB (Get-FolderBytes "$env:SystemDrive\Windows.old") } else { 0 }
    # Developer caches (only if present)
    $devPaths = [ordered]@{
        npm_cache_mb     = "$env:LOCALAPPDATA\npm-cache"
        pip_cache_mb     = "$env:LOCALAPPDATA\pip\Cache"
        yarn_cache_mb    = "$env:LOCALAPPDATA\Yarn\Cache"
        nuget_cache_mb   = "$env:USERPROFILE\.nuget\packages"
        gradle_cache_mb  = "$env:USERPROFILE\.gradle\caches"
        conda_pkgs_mb    = "$env:USERPROFILE\miniconda3\pkgs"
        docker_data_mb   = "$env:LOCALAPPDATA\Docker\wsl"
        ollama_models_mb = "$env:USERPROFILE\.ollama\models"
    }
    foreach ($k in $devPaths.Keys) { if (Test-Path -LiteralPath $devPaths[$k]) { $sizes[$k] = MB (Get-FolderBytes $devPaths[$k]) } }
    if ($Deep) {
        $sizes.profile_folders = @(Get-ChildItem -LiteralPath $env:USERPROFILE -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object {
            [pscustomobject]@{ folder = $_.Name; mb = MB (Get-FolderBytes $_.FullName) }
        } | Sort-Object mb -Descending | Select-Object -First 15)
    }
    $reclaimable = $sizes.user_temp_mb + $sizes.windows_temp_mb + $sizes.update_download_mb + $sizes.delivery_opt_mb + $sizes.crash_dumps_mb + $sizes.windows_old_mb
    $sizes.easily_reclaimable_mb = $reclaimable
    if ($reclaimable -gt 2048) { Add-Finding 'medium' 'storage' ("About {0:N1} GB is sitting in temp files, update caches, crash dumps and Windows.old - safe to clean." -f ($reclaimable / 1024)) 'clean-temp,clean-update-cache,component-cleanup' }
    if ($sizes.downloads_mb -gt 10240) { Add-Finding 'low' 'storage' ("Downloads folder holds {0:N1} GB. Review old installers and archives (user decision - never auto-delete)." -f ($sizes.downloads_mb / 1024)) 'guide:review-downloads' }
} else { [void]$skipped.Add('folder sizes (-Quick)') }
$hiber = Get-Item -LiteralPath "$env:SystemDrive\hiberfil.sys" -Force -ErrorAction SilentlyContinue
$storage = [ordered]@{
    volumes = $volInfo; physical_disks = $disks; trim = $trim
    hiberfil_gb = if ($hiber) { GB $hiber.Length } else { 0 }
    storage_sense = switch (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy' '01') { 1 { 'on' } 0 { 'off' } default { 'unset (off)' } }
    sizes = $sizes
}
if ($storage.storage_sense -ne 'on') { Add-Finding 'low' 'storage' 'Storage Sense is off. Turning it on keeps temp files and the Recycle Bin from piling up automatically.' 'storage-sense' }

# ---------------------------------------------------------------- Startup
$approvedPaths = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
)
$disabledNames = @{}
foreach ($ap in $approvedPaths) {
    $props = Get-ItemProperty -LiteralPath $ap -ErrorAction SilentlyContinue
    if ($props) { foreach ($pp in $props.PSObject.Properties) { if ($pp.Name -notmatch '^PS' -and $pp.Value -is [byte[]] -and ($pp.Value[0] % 2) -eq 1) { $disabledNames[$pp.Name] = $true } } }
}
$startup = @(Get-CimInstance Win32_StartupCommand | ForEach-Object {
    $n = $_.Name; $file = $null
    if ($_.Location -match 'Startup') { $file = Split-Path $_.Command -Leaf }
    $isDisabled = $disabledNames.ContainsKey($n) -or ($file -and $disabledNames.ContainsKey($file))
    [pscustomobject]@{ name = $n; command = $_.Command; location = $_.Location; user = $_.User; enabled = -not $isDisabled }
})
# Packaged (Store/MSIX) apps register startup tasks separately: State 2/4 = enabled, 0/1/3 = disabled
$appModel = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
foreach ($pkg in (Get-ChildItem -LiteralPath $appModel -ErrorAction SilentlyContinue)) {
    foreach ($task in (Get-ChildItem -LiteralPath $pkg.PSPath -ErrorAction SilentlyContinue)) {
        $st = (Get-ItemProperty -LiteralPath $task.PSPath -Name State -ErrorAction SilentlyContinue).State
        if ($st -ne $null) {
            $startup += [pscustomobject]@{ name = ($pkg.PSChildName -replace '_[a-z0-9]{13}$', ''); command = $task.PSChildName; location = 'PackagedApp'; user = $env:USERNAME; enabled = ($st -eq 2 -or $st -eq 4) }
        }
    }
}
$enabledStartup = @($startup | Where-Object { $_.enabled })
if ($enabledStartup.Count -gt 8) { Add-Finding 'medium' 'startup' ("{0} apps launch at sign-in. Each one costs boot time and background RAM; most can start on demand instead." -f $enabledStartup.Count) 'startup-review' }
$nonMsTasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' -and $_.TaskPath -notmatch '^\\Microsoft\\' -and ($_.Triggers | Where-Object { $_.CimClass.CimClassName -match 'Logon|Boot' }) } |
    Select-Object -First 30 | ForEach-Object { [pscustomobject]@{ name = $_.TaskName; path = $_.TaskPath; author = $_.Author } })

# Boot performance (Diagnostics-Performance log; needs admin on most systems)
$boot = $null
try {
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 5 -ErrorAction Stop
    $boot = @($ev | ForEach-Object {
        $x = [xml]$_.ToXml(); $d = @{}; foreach ($n in $x.Event.EventData.Data) { $d[$n.Name] = $n.'#text' }
        [pscustomobject]@{ when = $_.TimeCreated; boot_s = [math]::Round([double]$d['BootTime'] / 1000, 1); main_path_s = [math]::Round([double]$d['MainPathBootTime'] / 1000, 1); post_boot_s = [math]::Round([double]$d['BootPostBootTime'] / 1000, 1) }
    })
    if ($boot.Count -gt 0 -and $boot[0].boot_s -gt 60) { Add-Finding 'medium' 'startup' ("Last measured boot took {0}s (post-boot desktop settle {1}s). Startup apps and services are the usual cause." -f $boot[0].boot_s, $boot[0].post_boot_s) 'startup-review' }
} catch { [void]$skipped.Add('boot timing (Diagnostics-Performance log needs admin)') }

# ---------------------------------------------------------------- Power
$schemeRaw = (& powercfg /getactivescheme 2>$null) -join ' '
$schemeName = if ($schemeRaw -match '\((.+)\)') { $Matches[1] } else { $schemeRaw }
$overlay = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes' 'ActiveOverlayAcPowerScheme'
$overlayName = switch ($overlay) {
    'ded574b5-45a0-4f42-8737-46345c09c238' { 'Best performance' }
    '961cc777-2547-4f9d-8174-7d86181b8a7a' { 'Best power efficiency' }
    '00000000-0000-0000-0000-000000000000' { 'Balanced' }
    default { if ($overlay) { $overlay } else { 'unknown' } }
}
$fastStartup = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
$bat = $null
if ($battery) {
    $full = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1).FullChargedCapacity
    $design = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1).DesignedCapacity
    $healthPct = if ($full -and $design) { [math]::Round($full / $design * 100, 0) } else { $null }
    if (-not $healthPct) { [void]$skipped.Add('battery wear (needs admin, or run: powercfg /batteryreport)') }
    $bat = [ordered]@{ charge_pct = $battery.EstimatedChargeRemaining; on_ac = ($battery.BatteryStatus -eq 2); health_pct = $healthPct; full_mwh = $full; design_mwh = $design }
    if ($healthPct -and $healthPct -lt 70) { Add-Finding 'medium' 'battery' ("Battery holds {0}% of its design capacity. Short battery life is mostly hardware wear; a replacement is the real fix." -f $healthPct) 'guide:battery' }
}
$power = [ordered]@{ active_plan = $schemeName; power_mode_ac = $overlayName; fast_startup = switch ($fastStartup) { 1 { 'on' } 0 { 'off' } default { 'unknown' } }; battery = $bat }

# ---------------------------------------------------------------- Security & background features
$dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue
$hvci = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
$mp = Get-MpComputerStatus -ErrorAction SilentlyContinue
$sec = [ordered]@{
    vbs_running            = if ($dg) { $dg.VirtualizationBasedSecurityStatus -eq 2 } else { $null }
    memory_integrity       = switch ($hvci) { 1 { 'on' } 0 { 'off' } default { 'unset' } }
    defender_realtime      = if ($mp) { $mp.RealTimeProtectionEnabled } else { $null }
    defender_sig_age_days  = if ($mp) { $mp.AntivirusSignatureAge } else { $null }
    defender_last_quick    = if ($mp) { $mp.QuickScanEndTime } else { $null }
    third_party_av         = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue | Where-Object { $_.displayName -notmatch 'Defender' } | ForEach-Object { $_.displayName })
    transparency           = switch (Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency') { 0 { 'off' } default { 'on' } }
    visual_fx_setting      = Get-RegValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting'
    recall_present         = [bool](Get-AppxPackage -Name 'MicrosoftWindows.Client.AIX' -ErrorAction SilentlyContinue)
    widgets_installed      = [bool](Get-AppxPackage -Name 'MicrosoftWindows.Client.WebExperience' -ErrorAction SilentlyContinue)
}
if ($mp -and -not $mp.RealTimeProtectionEnabled -and $sec.third_party_av.Count -eq 0) { Add-Finding 'high' 'security' 'Defender real-time protection is off and no other antivirus is registered. Turn it back on; disabling AV is not a performance tweak worth making.' 'guide:defender' }
if ($mp -and $mp.AntivirusSignatureAge -gt 7) { Add-Finding 'medium' 'security' ("Defender signatures are {0} days old - Windows Update may be stuck." -f $mp.AntivirusSignatureAge) 'guide:windows-update' }
if ($sec.third_party_av.Count -gt 1) { Add-Finding 'high' 'security' ("Multiple antivirus products registered ({0}). Two real-time scanners fight each other and slow everything." -f ($sec.third_party_av -join ', ')) 'guide:one-av' }

# ---------------------------------------------------------------- Stability (last 30 days)
$since = (Get-Date).AddDays(-30)
function Count-Events($filter) { try { @(Get-WinEvent -FilterHashtable $filter -ErrorAction Stop).Count } catch { 0 } }
$diskEvents = @()
try { $diskEvents = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk','Ntfs','stornvme','storahci'; Id = 7,11,51,55,153; StartTime = $since } -MaxEvents 2000 -ErrorAction Stop) } catch { }
# Map "\Device\Harddisk1\DR1" style references to physical disks so the finding names the right drive
$diskErrByDisk = @{}
foreach ($e in $diskEvents) {
    $num = 'unknown'
    if ($e.Message -match 'Harddisk(\d+)') { $num = $Matches[1] } elseif ($e.Message -match '\\DR(\d+)') { $num = $Matches[1] } elseif ($e.Message -match '\bDisk (\d+)\b') { $num = $Matches[1] }
    elseif ($e.Properties.Count -gt 0) { $p0 = "$($e.Properties[0].Value)"; if ($p0 -match '(\d+)$') { $num = $Matches[1] } }
    if ($diskErrByDisk.ContainsKey($num)) { $diskErrByDisk[$num]++ } else { $diskErrByDisk[$num] = 1 }
}
$stab = [ordered]@{
    unexpected_shutdowns = Count-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since }
    whea_errors          = Count-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $since }
    disk_errors          = $diskEvents.Count
    disk_errors_by_disk  = $diskErrByDisk
    display_driver_resets= Count-Events @{ LogName = 'System'; Id = 4101; StartTime = $since }
    app_crashes          = Count-Events @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = $since }
}
# Which apps crash most (Event 1000 'Application Error': property 0 = faulting exe name)
$stab.top_crashing_apps = @()
try {
    $stab.top_crashing_apps = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = $since } -MaxEvents 500 -ErrorAction Stop |
        ForEach-Object { "$($_.Properties[0].Value)" } | Group-Object | Sort-Object Count -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Name) x$($_.Count)" })
} catch { }
if ($stab.unexpected_shutdowns -gt 2) { Add-Finding 'medium' 'stability' ("{0} unexpected shutdowns/freezes in 30 days. Check temperatures, PSU, and driver/BIOS updates before tuning anything." -f $stab.unexpected_shutdowns) 'research:stability' }
if ($stab.whea_errors -gt 0) { Add-Finding 'high' 'stability' ("{0} hardware (WHEA) errors in 30 days. Undo any overclock/undervolt and check RAM/CPU stability." -f $stab.whea_errors) 'research:stability' }
foreach ($num in $diskErrByDisk.Keys) {
    $pd = Get-PhysicalDisk | Where-Object { "$($_.DeviceId)" -eq "$num" } | Select-Object -First 1
    $label = if ($pd) { "disk $num '$($pd.FriendlyName)' ($($pd.BusType))" } else { "disk $num" }
    $isExternal = $pd -and ("$($pd.BusType)" -match 'USB|SD|MMC')
    $dInfo = $disks | Where-Object { $_.device_id -eq "$num" } | Select-Object -First 1
    $vols = if ($dInfo -and $dInfo.volumes) { " (volumes $($dInfo.volumes), $($dInfo.used_gb) GB used)" } else { '' }
    $label = "$label$vols"
    $sev = if ($isExternal) { if ($dInfo -and $dInfo.used_gb -lt 1) { 'low' } else { 'medium' } } else { 'high' }
    $hint = if ($isExternal) {
        if ($dInfo -and $dInfo.used_gb -lt 1) { 'It is an external/USB drive with almost nothing on it: likely a flaky cable, port, enclosure or flash drive. Try another port/cable; do not trust it for backups. Does not block other tuning.' }
        else { 'It is an external/USB drive: try another port or cable, always eject before unplugging, and copy anything important off it. Does not block tuning the internal disk.' }
    } else { 'It is an internal drive: back up now, then check it with the manufacturer tool. Fix this before any tuning.' }
    Add-Finding $sev 'storage' ("{0} I/O errors (retries/paging errors) on {1} in 30 days. {2}" -f $diskErrByDisk[$num], $label, $hint) 'guide:backup-now'
}
if ($stab.display_driver_resets -gt 2) { Add-Finding 'medium' 'gpu' ("Display driver reset {0} times in 30 days (TDR). A clean driver install (DDU) or a different driver version usually fixes it." -f $stab.display_driver_resets) 'research:gpu-driver' }

$throttle = Count-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Processor-Power'; Id = 37; StartTime = $since }
$stab.firmware_throttle_events = $throttle
if ($throttle -gt 5) { Add-Finding 'medium' 'thermal' ("CPU speed was limited by firmware {0} times in 30 days (thermal/power limits). Check temperatures with HWiNFO, clean vents/fans, and use a hard surface for laptops." -f $throttle) 'guide:thermals' }

# ---------------------------------------------------------------- Harmful leftovers from old "tweak guides"
# Undoing these is often the single most valuable fix on a PC that someone already "optimized".
$bad = New-Object System.Collections.ArrayList
$svc = @{}
foreach ($n in 'wuauserv','BITS','WSearch','SysMain','UsoSvc','WinDefend') { $s = Get-Service -Name $n -ErrorAction SilentlyContinue; if ($s) { $svc[$n] = "$($s.StartType)" } }
if ($svc['wuauserv'] -eq 'Disabled' -or $svc['UsoSvc'] -eq 'Disabled') { [void]$bad.Add('Windows Update service disabled'); Add-Finding 'high' 'harmful-tweak' 'Windows Update service is disabled. That also blocks Defender signatures, drivers and Store updates. Re-enable it; use "Pause updates" instead.' 'restore-service:wuauserv' }
if ($svc['BITS'] -eq 'Disabled') { [void]$bad.Add('BITS disabled'); Add-Finding 'medium' 'harmful-tweak' 'BITS (Background Intelligent Transfer) is disabled - breaks updates and Store downloads.' 'restore-service:BITS' }
if ($svc['WSearch'] -eq 'Disabled') { [void]$bad.Add('Windows Search disabled'); Add-Finding 'medium' 'harmful-tweak' 'Windows Search service is disabled - Start menu, Outlook and Explorer search break. Exclude folders instead of disabling it.' 'restore-service:WSearch' }
if ($svc['SysMain'] -eq 'Disabled') { [void]$bad.Add('SysMain disabled'); Add-Finding 'low' 'harmful-tweak' 'SysMain (Superfetch) is disabled. Benchmarks show no gain from that on SSDs, and it hurts on HDDs. Restore unless it was disabled to fix a measured problem.' 'restore-service:SysMain' }
$bgPolicy = Get-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground'
if ($bgPolicy -eq 2) { [void]$bad.Add('background apps blocked by policy'); Add-Finding 'low' 'harmful-tweak' 'A policy blocks all apps from running in the background - this breaks notifications for Teams, Phone Link, etc. Per-app background permissions are the better tool.' 'guide:background-policy' }
$tcp = (& netsh int tcp show global 2>$null) -join "`n"
if ($tcp -match 'Receive Window Auto-Tuning Level\s*:\s*(disabled|highlyrestricted)') { [void]$bad.Add('TCP auto-tuning disabled'); Add-Finding 'medium' 'harmful-tweak' 'TCP receive auto-tuning is disabled (an old "internet optimizer" tweak). It caps download speed on fast connections.' 'fix-tcp-autotuning' }
if ($isAdmin) {
    $bcd = (& bcdedit /enum '{current}' 2>$null) -join "`n"
    foreach ($k in 'useplatformclock','disabledynamictick','tscsyncpolicy','useplatformtick') {
        if ($bcd -match "(?im)^$k\s") { [void]$bad.Add("bcdedit $k"); Add-Finding 'medium' 'harmful-tweak' ("Boot option '{0}' is set (a timer 'latency tweak'). There is no reliable evidence it helps and it often worsens latency. Remove it." -f $k) "fix-bcdedit:$k" }
    }
} else { [void]$skipped.Add('bcdedit timer tweaks (needs admin)') }
$wslcfg = Join-Path $env:USERPROFILE '.wslconfig'
$devInfo = [ordered]@{
    wsl_installed = [bool](Get-Command wsl.exe -ErrorAction SilentlyContinue)
    # registered distros live under Lxss (avoids calling wsl.exe, which can trigger an install prompt)
    wsl_distros   = @(Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss' -ErrorAction SilentlyContinue | ForEach-Object { (Get-ItemProperty $_.PSPath).DistributionName } | Where-Object { $_ })
    wsl_vm_running = [bool](Get-Process -Name 'vmmem', 'vmmemWSL' -ErrorAction SilentlyContinue)
    wslconfig     = if (Test-Path $wslcfg) { (Get-Content $wslcfg -Raw) } else { $null }
    dev_drives    = @($vols | Where-Object { $_.FileSystemType -eq 'ReFS' } | ForEach-Object { "$($_.DriveLetter):" })
    long_paths    = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled'
    docker        = [bool](Get-Command docker -ErrorAction SilentlyContinue)
    ollama        = [bool](Get-Command ollama -ErrorAction SilentlyContinue)
}

# ---------------------------------------------------------------- Restore point availability
$sr = $null
if ($isAdmin) {
    $rp = Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object CreationTime -Descending | Select-Object -First 1
    $sr = [ordered]@{ latest_restore_point = if ($rp) { $rp.ConvertToDateTime($rp.CreationTime) } else { $null } }
} else { [void]$skipped.Add('restore point list (needs admin)') }

# ---------------------------------------------------------------- Output
$result = [ordered]@{
    tool = 'computer-optimizer/diagnose.ps1'; version = '1.0'; scanned_at = $started; scan_seconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
    os = $osInfo; hardware = $hw; memory = $mem; gpu = $gpuSection; storage = $storage; startup = [ordered]@{ items = $startup; enabled_count = $enabledStartup.Count; logon_tasks_non_microsoft = $nonMsTasks; boot_history = $boot }
    power = $power; security = $sec; stability = $stab; restore = $sr
    harmful_tweaks_found = $bad; services = $svc; developer = $devInfo
    findings = @($findings | Sort-Object @{ Expression = { @{ high = 0; medium = 1; low = 2; info = 3 }[$_.severity] } })
    skipped_checks = $skipped
}
$result | ConvertTo-Json -Depth 6 | Out-File -FilePath $Json -Encoding utf8

# Human-readable summary (this is what to paste back into a chat)
$L = New-Object System.Collections.ArrayList
function W([string]$s = '') { [void]$L.Add($s) }
W "=== COMPUTER OPTIMIZER - WINDOWS DIAGNOSTIC (read-only) ==="
if ($bat -and -not $bat.on_ac) { W "!!! SCANNED ON BATTERY: power limits, refresh rate and GPU results are provisional. Plug in and re-run for performance conclusions. !!!" }
W ("{0} {1} build {2} | admin: {3} | uptime {4} d" -f $osInfo.caption, $osInfo.display_version, $osInfo.build, $isAdmin, $osInfo.uptime_days)
W ("Device: {0} {1} ({2}) | BIOS {3} ({4:yyyy-MM-dd}) | vendor tools: {5}" -f $hw.manufacturer, $hw.model, $(if ($isLaptop) { 'laptop' } else { 'desktop' }), $hw.bios_version, $hw.bios_date, $(if ($hw.vendor_tools.Count) { $hw.vendor_tools -join ', ' } else { 'none found' }))
W ("CPU: {0} | {1}C/{2}T | load {3}%" -f $hw.cpu, $hw.cores, $hw.threads, $hw.cpu_load_pct)
W ("RAM: {0} GB total, {1} GB free ({2}% used) | commit {3}/{4} GB | compressed {5} MB | hard faults/s {6}" -f $mem.total_gb, $mem.available_gb, $mem.used_pct, $mem.commit_used_gb, $mem.commit_limit_gb, $mem.compressed_mb, $hardFaults)
W ("RAM modules: " + (($moduleInfo | ForEach-Object { "$($_.size_gb)GB@$($_.running_mhz)/$($_.rated_mhz)MHz [$($_.bank) $($_.slot)]" }) -join ', ') + " | slots: $slots | pagefile auto: $pfAuto, max $($mem.pagefile_max_mb) MB, allocated $($mem.pagefile_alloc_mb) MB")
W "Top memory users (MB): " ; W ("  " + (($topMem | Select-Object -First 10 | ForEach-Object { "$($_.name)x$($_.count)=$($_.mem_mb)" }) -join ', '))
foreach ($g in $gpuInfo) { W ("GPU: {0} | driver {1} ({2:yyyy-MM-dd}) | VRAM {3} GB | {4} @ {5}/{6} Hz" -f $g.name, $g.driver_version, $g.driver_date, $g.vram_gb, $g.resolution, $g.refresh_hz, $g.max_refresh_hz) }
if ($nvsmi) { W ("nvidia-smi: $nvsmi") }
W ("HAGS: {0} | Game Mode: {1} | Windowed-game optimizations: {2}" -f $gpuSection.hags, $gpuSection.game_mode, $gpuSection.windowed_opt)
foreach ($v in $volInfo) { W ("Volume {0} {1}: {2}/{3} GB free ({4}%)" -f $v.drive, $v.fs, $v.free_gb, $v.size_gb, $v.free_pct) }
foreach ($d in $disks) { W ("Disk {0}: {1} | {2} {3} | {4} GB | volumes {5} ({6} GB used) | health {7} | wear {8}% | temp {9}C" -f $d.device_id, $d.name, $d.media, $d.bus, $d.size_gb, $d.volumes, $d.used_gb, $d.health, $d.wear_pct, $d.temp_c) }
if ($gpuSection.per_app_gpu_prefs.Count) { W ("Per-app GPU preferences: " + ($gpuSection.per_app_gpu_prefs -join '; ')) }
W ("TRIM: {0} | hiberfil {1} GB | Storage Sense: {2}" -f $trim, $storage.hiberfil_gb, $storage.storage_sense)
if ($sizes.Count) { W ("Sizes (MB): " + (($sizes.Keys | Where-Object { $_ -ne 'profile_folders' } | ForEach-Object { "$_=$($sizes[$_])" }) -join ', ')) }
if ($sizes.profile_folders) { W ("Profile folders (MB): " + (($sizes.profile_folders | ForEach-Object { "$($_.folder)=$($_.mb)" }) -join ', ')) }
W ("Startup apps enabled: {0} -> {1}" -f $enabledStartup.Count, (($enabledStartup | ForEach-Object { $_.name }) -join ', '))
if ($nonMsTasks.Count) { W ("Non-Microsoft logon/boot tasks: " + (($nonMsTasks | ForEach-Object { $_.name }) -join ', ')) }
if ($boot) { W ("Recent boots (s): " + (($boot | ForEach-Object { $_.boot_s }) -join ', ')) }
W ("Power: plan '{0}' | power mode (AC) {1} | Fast Startup {2}" -f $power.active_plan, $power.power_mode_ac, $power.fast_startup)
if ($bat) { W ("Battery: {0}% | on AC {1} | health {2}%" -f $bat.charge_pct, $bat.on_ac, $bat.health_pct) }
W ("Security: VBS running {0} | Memory Integrity {1} | Defender RT {2} (sig age {3} d) | other AV: {4}" -f $sec.vbs_running, $sec.memory_integrity, $sec.defender_realtime, $sec.defender_sig_age_days, ($sec.third_party_av -join ', '))
W ("Stability 30d: unexpected shutdowns {0}, WHEA {1}, disk errors {2}, GPU resets {3}, app crashes {4}, firmware CPU throttling {5}" -f $stab.unexpected_shutdowns, $stab.whea_errors, $stab.disk_errors, $stab.display_driver_resets, $stab.app_crashes, $stab.firmware_throttle_events)
if ($stab.top_crashing_apps.Count) { W ("Top crashing apps 30d: " + ($stab.top_crashing_apps -join ', ')) }
W ("Harmful old tweaks found: " + $(if ($bad.Count) { $bad -join ', ' } else { 'none' }))
W ("Dev: WSL distros: {0} (VM running {1}) | .wslconfig {2} | Dev Drives {3} | Docker {4} | Ollama {5}" -f $(if ($devInfo.wsl_distros.Count) { $devInfo.wsl_distros -join ',' } else { 'none' }), $devInfo.wsl_vm_running, $(if ($devInfo.wslconfig) { 'present' } else { 'none' }), ($devInfo.dev_drives -join ','), $devInfo.docker, $devInfo.ollama)
if ($sr) { W ("Latest restore point: {0}" -f $sr.latest_restore_point) }
W ""
W "--- FINDINGS (most important first) ---"
if ($result.findings.Count -eq 0) { W "No problems detected by heuristics." }
foreach ($f in $result.findings) { W ("[{0}] ({1}) {2}{3}" -f $f.severity.ToUpper(), $f.area, $f.message, $(if ($f.action) { "  -> $($f.action)" } else { '' })) }
if ($skipped.Count) { W ""; W ("Skipped: " + ($skipped -join '; ') + $(if (-not $isAdmin) { '  (re-run as Administrator for these)' } else { '' })) }
W ""
W ("Full JSON: $Json  | scan took {0}s" -f $result.scan_seconds)
$L -join "`r`n"
