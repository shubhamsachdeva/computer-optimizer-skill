<#
.SYNOPSIS
  Applies individual, reversible optimizations on Windows 10/11. PREVIEW BY DEFAULT.

.DESCRIPTION
  Each -Action runs in preview (dry-run) mode unless -Apply is given. Every applied change
  records its previous state in %LOCALAPPDATA%\ComputerOptimizer\ledger.jsonl so undo.ps1 can
  reverse it. Actions that need admin are skipped (with a message) when not elevated.
  Cleanup actions delete regenerable files only; they are marked irreversible in the ledger.

.PARAMETER Action   One or more action names (see -List).
.PARAMETER Target   Action argument(s): startup item name(s), exe path, package names, cache names, plan name...
.PARAMETER Value    Secondary argument, e.g. 'high'/'power'/'auto' for gpu-pref, '8GB' for wsl-memory.
.PARAMETER Apply    Actually make the change. Without it, only shows what would happen.
.PARAMETER List     Print the action catalog.

.EXAMPLE
  .\optimize.ps1 -List
  .\optimize.ps1 -Action clean-temp,storage-sense            # preview
  .\optimize.ps1 -Action clean-temp,storage-sense -Apply     # do it
  .\optimize.ps1 -Action startup-disable -Target 'Spotify','Discord' -Apply
  .\optimize.ps1 -Action gpu-pref -Target 'C:\Games\game.exe' -Value high -Apply
#>
[CmdletBinding()]
param(
    [string[]]$Action,
    [string[]]$Target,
    [string]$Value,
    [switch]$Apply,
    [switch]$List
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# "powershell -File" passes "a,b" as one string - split so both calling styles work
if ($Action) { $Action = @($Action | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
if ($Target) { $Target = @($Target | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().Trim("'").Trim('"') } | Where-Object { $_ }) }
$stateDir = Join-Path $env:LOCALAPPDATA 'ComputerOptimizer'
New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
$ledger = Join-Path $stateDir 'ledger.jsonl'
$backupDir = Join-Path $stateDir 'backups'
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$mode = if ($Apply) { 'APPLY' } else { 'PREVIEW' }
$script:rebootNeeded = $false
$script:freedBytes = 0

# ------------------------------------------------------------------ catalog
$catalog = [ordered]@{
    'restore-point'        = 'admin | Create a System Restore point (enables System Restore on C: if off). Run before other system changes.'
    'clean-temp'           = 'user/admin | Delete temp files older than 2 days (%TEMP%; C:\Windows\Temp if admin). Irreversible, regenerable.'
    'clean-update-cache'   = 'admin | Clear Windows Update download cache + Delivery Optimization cache. Irreversible, re-downloads if needed.'
    'component-cleanup'    = 'admin | DISM StartComponentCleanup (superseded update files). Safe; no /ResetBase.'
    'clean-crash-dumps'    = 'user/admin | Delete crash dumps and Windows Error Reporting archives.'
    'clean-shader-cache'   = 'user | Delete DirectX/NVIDIA/AMD shader caches. Causes one-time stutter while games recompile - only for corruption or space.'
    'clean-dev-caches'     = 'user | -Target npm,pip,yarn,pnpm,nuget,gradle,conda (only the ones named) using each tool''s own clean command.'
    'empty-recycle-bin'    = 'user | Permanently empty the Recycle Bin. Irreversible - confirm with the user first.'
    'storage-sense'        = 'user | Turn on Storage Sense (automatic temp/Recycle Bin cleanup).'
    'hibernate-reduced'    = 'admin | Shrink hiberfil.sys to the "reduced" size; keeps Fast Startup, drops full hibernate.'
    'hibernate-off'        = 'admin | Remove hiberfil.sys entirely (desktops). Disables hibernate and Fast Startup.'
    'power-plan'           = 'user | -Target balanced|high|ultimate. Balanced + Best-performance slider is the recommended default.'
    'game-mode'            = 'user | Ensure Game Mode is on.'
    'hags'                 = 'admin | -Value on|off  Hardware-accelerated GPU scheduling (reboot). Keep on for DLSS Frame Generation.'
    'windowed-opt'         = 'user | -Value on|off  "Optimizations for windowed games" (flip-model for DX10/11 borderless).'
    'gpu-pref'             = 'user | -Target <exe path> -Value high|power|auto  Per-app GPU choice (laptop dGPU vs iGPU).'
    'visual-effects'       = 'user | -Value lean|default  lean = no window/taskbar animations, no transparency; keeps font smoothing and thumbnails.'
    'startup-disable'      = 'user/admin | -Target <name(s)>  Disable startup items the same way Task Manager does (reversible).'
    'startup-enable'       = 'user/admin | -Target <name(s)>  Re-enable startup items.'
    'remove-appx'          = 'user | -Target <exact package name(s)>  Remove preinstalled apps for this user. Protected system packages are refused.'
    'fix-pagefile'         = 'admin | Restore a system-managed page file (reboot).'
    'restore-service'      = 'admin | -Target wuauserv|BITS|WSearch|SysMain|UsoSvc  Undo a bad "disable services" tweak.'
    'fix-tcp-autotuning'   = 'admin | Restore TCP receive auto-tuning to normal.'
    'fix-bcdedit'          = 'admin | -Target useplatformclock|disabledynamictick|tscsyncpolicy|useplatformtick  Remove timer tweaks (reboot).'
    'enable-trim'          = 'admin | Re-enable TRIM for NTFS/ReFS.'
    'retrim'               = 'admin | Optimize-Volume -ReTrim on SSD volumes (what Windows does weekly).'
    'wsl-memory'           = 'user | -Value 8GB  Cap WSL2 VM memory in %USERPROFILE%\.wslconfig (and enable sparse VHD + memory reclaim).'
    'defender-exclusion'   = 'admin | -Target <folder>  Exclude a build/cache folder from real-time scanning. Security trade-off; prefer Dev Drive.'
    'edge-background-off'  = 'user | Turn off Edge Startup Boost and background running (per-user policy; Edge will show "managed by your organization").'
    'long-paths'           = 'admin | Enable Win32 long paths (developer quality-of-life).'
    'self-test'            = 'user | Write 3 values to HKCU\Software\ComputerOptimizer\SelfTest to verify the ledger/undo works.'
}
if ($List -or -not $Action) {
    "Actions (preview by default; add -Apply to change anything):"
    foreach ($k in $catalog.Keys) { "  {0,-22} {1}" -f $k, $catalog[$k] }
    "`nLedger: $ledger   Undo: .\undo.ps1 -List"
    return
}

# ------------------------------------------------------------------ helpers
function Say([string]$m) { Write-Output ("[{0}] {1}" -f $mode, $m) }
function Need-Admin([string]$what) {
    # Write-Host (not Write-Output) so the message never pollutes the boolean return value.
    # Previews only read state, so they run without admin; applying needs elevation.
    if ($isAdmin) { return $true }
    if (-not $Apply) { Write-Host "  (preview without admin - applying '$what' needs Administrator: use run-elevated.ps1)"; return $true }
    Write-Host "[SKIPPED] $what needs Administrator. Use run-elevated.ps1 (one UAC prompt the user approves) or an admin Terminal."
    return $false
}
function Write-Ledger([string]$act, [string]$desc, $undo, [bool]$reversible = $true, [bool]$reboot = $false) {
    $entry = [ordered]@{ id = [guid]::NewGuid().ToString('N').Substring(0, 8); time = (Get-Date).ToString('s'); action = $act; description = $desc; reversible = $reversible; reboot = $reboot; undo = $undo }
    ($entry | ConvertTo-Json -Depth 8 -Compress) | Add-Content -LiteralPath $ledger -Encoding UTF8
    if ($reboot) { $script:rebootNeeded = $true }
    Write-Output ("  logged change {0}{1}" -f $entry.id, $(if ($reversible) { '' } else { ' (not reversible)' }))
}
function Get-RegState([string]$Path, [string]$Name) {
    if (-not (Test-Path -LiteralPath $Path)) { return @{ existed = $false; keyExisted = $false } }
    $key = Get-Item -LiteralPath $Path
    if ($key.GetValueNames() -notcontains $Name) { return @{ existed = $false; keyExisted = $true } }
    $kind = $key.GetValueKind($Name).ToString()
    $val = $key.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
    if ($val -is [byte[]]) { $val = [Convert]::ToBase64String($val) }
    return @{ existed = $true; keyExisted = $true; kind = $kind; value = $val }
}
function Set-RegTracked([string]$act, [string]$Path, [string]$Name, $Data, [string]$Kind = 'DWord', [bool]$reboot = $false) {
    $before = Get-RegState $Path $Name
    $shown = if ($Data -is [byte[]]) { 'bytes:' + (($Data | Select-Object -First 4 | ForEach-Object { '{0:X2}' -f $_ }) -join ' ') + '...' } else { $Data }
    $was = if ($before.existed) { if ($before.kind -eq 'Binary') { 'binary' } else { $before.value } } else { '(absent)' }
    Say ("{0}\{1}: {2} -> {3}" -f $Path, $Name, $was, $shown)
    if (-not $Apply) { return }
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Data -PropertyType $Kind -Force | Out-Null
    Write-Ledger $act "set $Path\$Name" @{ type = 'reg'; path = $Path; name = $Name; before = $before } $true $reboot
}
function Remove-OldFiles([string]$Path, [int]$Days = 2) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $cut = (Get-Date).AddDays(-$Days)
    $files = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut })
    $bytes = ($files | Measure-Object Length -Sum).Sum; if (-not $bytes) { $bytes = 0 }
    $age = if ($Days -gt 0) { "older than $Days days" } else { '(all)' }
    Say ("{0}: {1} files, {2:N0} MB {3}" -f $Path, $files.Count, ($bytes / 1MB), $age)
    if (-not $Apply) { return }
    $freed = 0
    foreach ($f in $files) { try { $len = $f.Length; Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $freed += $len } catch { } }
    # remove now-empty folders
    Get-ChildItem -LiteralPath $Path -Recurse -Force -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending |
        Where-Object { -not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue) } | ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop } catch { } }
    $script:freedBytes += $freed
    Write-Output ("  freed {0:N0} MB (files in use were skipped)" -f ($freed / 1MB))
}
function Remove-FolderContents([string]$Path) { Remove-OldFiles $Path 0 }

$protectedAppx = @('Microsoft.WindowsStore','Microsoft.StorePurchaseApp','Microsoft.DesktopAppInstaller','Microsoft.SecHealthUI','Microsoft.Windows.ShellExperienceHost',
    'Microsoft.Windows.StartMenuExperienceHost','Microsoft.AAD.BrokerPlugin','Microsoft.WebView2Runtime','Microsoft.Xbox.TCUI','Microsoft.XboxIdentityProvider','Microsoft.GamingServices',
    'Microsoft.HEVCVideoExtension','Microsoft.HEIFImageExtension','Microsoft.WebMediaExtensions','Microsoft.AV1VideoExtension','Microsoft.VP9VideoExtensions','Microsoft.RawImageExtension',
    'Microsoft.WindowsAppRuntime','Microsoft.Windows.CloudExperienceHost','Microsoft.AccountsControl','Microsoft.LockApp','Microsoft.Windows.Search','MicrosoftWindows.Client.CBS','Microsoft.UI.Xaml','Microsoft.VCLibs','Microsoft.NET.Native')

# ------------------------------------------------------------------ actions
function Invoke-Act([string]$a) {
    Write-Output ""
    Write-Output "=== $a ==="
    switch ($a) {

    'restore-point' {
        if (-not (Need-Admin $a)) { return }
        Say "Enable System Restore on $env:SystemDrive (if off) and create restore point 'ComputerOptimizer'"
        if (-not $Apply) { return }
        try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop } catch { Write-Output "  could not enable System Restore: $($_.Exception.Message)" }
        $freqKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        $prev = Get-RegState $freqKey 'SystemRestorePointCreationFrequency'
        New-ItemProperty -Path $freqKey -Name 'SystemRestorePointCreationFrequency' -Value 0 -PropertyType DWord -Force | Out-Null   # lift the 24 h limit temporarily
        try {
            Checkpoint-Computer -Description ("ComputerOptimizer {0:yyyy-MM-dd HH:mm}" -f (Get-Date)) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        } catch { Write-Output "  restore point failed: $($_.Exception.Message)" }
        finally {
            if ($prev.existed) { New-ItemProperty -Path $freqKey -Name 'SystemRestorePointCreationFrequency' -Value $prev.value -PropertyType DWord -Force | Out-Null }
            else { Remove-ItemProperty -Path $freqKey -Name 'SystemRestorePointCreationFrequency' -ErrorAction SilentlyContinue }
        }
        $rp = Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object SequenceNumber -Descending | Select-Object -First 1
        if ($rp -and $rp.Description -like 'ComputerOptimizer*') { Write-Output "  VERIFIED restore point #$($rp.SequenceNumber): $($rp.Description)" } else { Write-Output "  WARNING: could not verify a new restore point - do not continue with system changes until one exists." }
    }

    'clean-temp' {
        Remove-OldFiles $env:TEMP 2
        if ($isAdmin) { Remove-OldFiles "$env:windir\Temp" 2 } else { Write-Output "  (C:\Windows\Temp skipped - needs admin)" }
        if ($Apply) { Write-Ledger $a 'deleted old temp files' @{ type = 'none' } $false }
    }

    'clean-update-cache' {
        if (-not (Need-Admin $a)) { return }
        Say "Delete-DeliveryOptimizationCache; stop wuauserv/bits, empty SoftwareDistribution\Download, restart services"
        if (-not $Apply) { Remove-OldFiles "$env:windir\SoftwareDistribution\Download" 0; return }
        try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop } catch { Write-Output "  DO cache: $($_.Exception.Message)" }
        Stop-Service wuauserv, bits -Force -ErrorAction SilentlyContinue
        Remove-FolderContents "$env:windir\SoftwareDistribution\Download"
        Start-Service bits, wuauserv -ErrorAction SilentlyContinue
        Write-Ledger $a 'cleared update caches' @{ type = 'none' } $false
    }

    'component-cleanup' {
        if (-not (Need-Admin $a)) { return }
        Say "Dism /Online /Cleanup-Image /StartComponentCleanup  (can take 5-20 minutes; no /ResetBase, so updates stay uninstallable)"
        if (-not $Apply) { return }
        & dism.exe /Online /Cleanup-Image /StartComponentCleanup /Quiet
        Write-Output "  DISM exit code $LASTEXITCODE"
        Write-Ledger $a 'component store cleanup' @{ type = 'none' } $false
    }

    'clean-crash-dumps' {
        Remove-FolderContents "$env:LOCALAPPDATA\CrashDumps"
        Remove-FolderContents "$env:LOCALAPPDATA\Microsoft\Windows\WER\ReportArchive"
        if ($isAdmin) { Remove-FolderContents "$env:ProgramData\Microsoft\Windows\WER\ReportArchive"; Remove-FolderContents "$env:ProgramData\Microsoft\Windows\WER\ReportQueue"; Remove-FolderContents "$env:windir\Minidump" }
        if ($Apply) { Write-Ledger $a 'deleted crash dumps' @{ type = 'none' } $false }
    }

    'clean-shader-cache' {
        Write-Output "  Note: games will recompile shaders on next launch (brief stutter). Close games and GPU control panels first."
        foreach ($p in "$env:LOCALAPPDATA\D3DSCache", "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache", "$env:LOCALAPPDATA\AMD\DxCache", "$env:LOCALAPPDATA\AMD\DxcCache", "$env:LOCALAPPDATA\AMD\VkCache", "$env:LOCALAPPDATA\Intel\ShaderCache") { Remove-FolderContents $p }
        if ($Apply) { Write-Ledger $a 'deleted shader caches' @{ type = 'none' } $false }
    }

    'clean-dev-caches' {
        if (-not $Target) { Write-Output "  -Target required: npm,pip,yarn,pnpm,nuget,gradle,conda"; return }
        $cmds = @{
            npm    = @('npm', 'cache clean --force'); pip = @('pip', 'cache purge'); yarn = @('yarn', 'cache clean'); pnpm = @('pnpm', 'store prune')
            nuget  = @('dotnet', 'nuget locals all --clear'); conda = @('conda', 'clean --all -y')
        }
        foreach ($t in $Target) {
            if ($t -eq 'gradle') { Write-Output "  gradle: stop daemons (gradle --stop), then"; Remove-FolderContents "$env:USERPROFILE\.gradle\caches"; continue }
            if (-not $cmds.ContainsKey($t)) { Write-Output "  unknown cache '$t'"; continue }
            $exe = Get-Command $cmds[$t][0] -ErrorAction SilentlyContinue
            if (-not $exe) { Write-Output "  $t not installed - skipped"; continue }
            Say ("{0} {1}" -f $cmds[$t][0], $cmds[$t][1])
            if ($Apply) { & cmd.exe /c ("{0} {1}" -f $cmds[$t][0], $cmds[$t][1]) 2>&1 | Select-Object -Last 3 | ForEach-Object { "    $_" } }
        }
        if ($Apply) { Write-Ledger $a ("cleaned dev caches: " + ($Target -join ',')) @{ type = 'none' } $false }
    }

    'empty-recycle-bin' {
        $rb = (Get-ChildItem -LiteralPath "$env:SystemDrive\`$Recycle.Bin" -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        Say ("Permanently delete Recycle Bin contents (~{0:N0} MB on {1})" -f ($rb / 1MB), $env:SystemDrive)
        if (-not $Apply) { return }
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        $script:freedBytes += $rb
        Write-Ledger $a 'emptied recycle bin' @{ type = 'none' } $false
    }

    'storage-sense' {
        $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'
        Set-RegTracked $a $k '01' 1
    }

    'hibernate-reduced' {
        if (-not (Need-Admin $a)) { return }
        Say "powercfg /h /type reduced   (undo: powercfg /h /type full)"
        if ($Apply) { & powercfg /h on 2>$null; & powercfg /h /type reduced; Write-Ledger $a 'hiberfile reduced' @{ type = 'cmd'; command = 'powercfg /h /type full' } }
    }

    'hibernate-off' {
        if (-not (Need-Admin $a)) { return }
        if ((Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)) { Write-Output "  This is a laptop: hibernate is the safety net when the battery runs out. Prefer hibernate-reduced." }
        Say "powercfg /h off   (undo: powercfg /h on)"
        if ($Apply) { & powercfg /h off; Write-Ledger $a 'hibernate off' @{ type = 'cmd'; command = 'powercfg /h on' } }
    }

    'power-plan' {
        $guids = @{ balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'; high = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'; ultimate = 'e9a42b02-d5df-448d-aa00-03f14749eb61' }
        $t = if ($Target) { $Target[0].ToLower() } else { 'balanced' }
        if (-not $guids.ContainsKey($t)) { Write-Output "  -Target must be balanced|high|ultimate"; return }
        $cur = ((& powercfg /getactivescheme) -join ' ') -replace '.*GUID:\s*([0-9a-f-]+).*', '$1'
        $cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
        if ($t -ne 'balanced' -and $cpu -match 'X3D' -and $cpu -match '79\d0X3D|99\d0X3D') { Write-Output "  REFUSED: dual-CCD X3D CPUs rely on the Balanced plan to park the non-cache CCD. Stay on Balanced."; return }
        $plans = (& powercfg /list) -join "`n"
        $guid = $guids[$t]
        Say "active scheme $cur -> $t ($guid)"
        if (-not $Apply) { return }
        if ($plans -notmatch $guid) {
            $dup = (& powercfg -duplicatescheme $guid) -join ' '
            if ($dup -match '([0-9a-f]{8}-[0-9a-f-]{27})') { $guid = $Matches[1] }
        }
        & powercfg /setactive $guid
        Write-Ledger $a "power plan -> $t" @{ type = 'cmd'; command = "powercfg /setactive $cur" }
    }

    'game-mode' { Set-RegTracked $a 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 }

    'hags' {
        if (-not (Need-Admin $a)) { return }
        $v = if ($Value -eq 'off') { 1 } else { 2 }
        Set-RegTracked $a 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' $v 'DWord' $true
    }

    'windowed-opt' {
        $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
        $cur = (Get-RegState $k 'DirectXUserGlobalSettings').value
        if (-not $cur) { $cur = '' }
        $flag = if ($Value -eq 'off') { 'SwapEffectUpgradeEnable=0;' } else { 'SwapEffectUpgradeEnable=1;' }
        $new = ($cur -replace 'SwapEffectUpgradeEnable=\d;', '') + $flag
        Set-RegTracked $a $k 'DirectXUserGlobalSettings' $new 'String'
    }

    'gpu-pref' {
        if (-not $Target) { Write-Output "  -Target <full path to .exe> required"; return }
        $map = @{ auto = 0; power = 1; high = 2 }
        $v = if ($Value -and $map.ContainsKey($Value)) { $map[$Value] } else { 2 }
        $any = $false
        foreach ($exe in $Target) {
            if (-not (Test-Path -LiteralPath $exe)) { Write-Output "  not found: $exe"; continue }
            Set-RegTracked $a 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $exe ("GpuPreference={0};" -f $v) 'String'
            $any = $true
        }
        if ($any) { Write-Output "  Restart the app for this to take effect." }
    }

    'visual-effects' {
        if ($Value -eq 'default') {
            Set-RegTracked $a 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
            return
        }
        Set-RegTracked $a 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 3
        Set-RegTracked $a 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
        Set-RegTracked $a 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
        Set-RegTracked $a 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
        Set-RegTracked $a 'HKCU:\Software\Microsoft\Windows\DWM' 'EnableAeroPeek' 0
        Write-Output "  Sign out and back in for all animation changes to apply."
    }

    { $_ -eq 'startup-disable' -or $_ -eq 'startup-enable' } {
        if (-not $Target) { Write-Output "  -Target <startup item name(s)> required (names as shown by diagnose.ps1)"; return }
        $disable = $a -eq 'startup-disable'
        $roots = @(
            @{ run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; ap = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; admin = $false },
            @{ run = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; ap = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; admin = $true },
            @{ run = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; ap = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'; admin = $true }
        )
        $startupFolders = @(@{ dir = [Environment]::GetFolderPath('Startup'); ap = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; admin = $false },
                            @{ dir = [Environment]::GetFolderPath('CommonStartup'); ap = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; admin = $true })
        # 12-byte StartupApproved value: first byte 0x02 = enabled, 0x03 = disabled; bytes 4-11 = FILETIME of the change
        $bytes = New-Object byte[] 12
        $bytes[0] = if ($disable) { 3 } else { 2 }
        if ($disable) { [BitConverter]::GetBytes((Get-Date).ToFileTime()).CopyTo($bytes, 4) }
        foreach ($t in $Target) {
            $hit = $false
            foreach ($r in $roots) {
                $names = @()
                if (Test-Path -LiteralPath $r.run) { $names = (Get-Item -LiteralPath $r.run).GetValueNames() }
                foreach ($n in ($names | Where-Object { $_ -like $t })) {
                    $hit = $true
                    if ($r.admin -and -not $isAdmin) { Write-Output "  '$n' is a machine-wide entry - needs admin"; continue }
                    Set-RegTracked $a $r.ap $n $bytes 'Binary'
                }
            }
            foreach ($sf in $startupFolders) {
                foreach ($f in (Get-ChildItem -LiteralPath $sf.dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "$t*" -or $_.BaseName -like $t })) {
                    $hit = $true
                    if ($sf.admin -and -not $isAdmin) { Write-Output "  '$($f.Name)' is in the all-users Startup folder - needs admin"; continue }
                    Set-RegTracked $a $sf.ap $f.Name $bytes 'Binary'
                }
            }
            # Packaged (Store) apps: State 1 = disabled by user, 2 = enabled
            $appModel = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
            foreach ($pkg in (Get-ChildItem -LiteralPath $appModel -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like "*$t*" })) {
                foreach ($task in (Get-ChildItem -LiteralPath $pkg.PSPath -ErrorAction SilentlyContinue)) {
                    $st = (Get-ItemProperty -LiteralPath $task.PSPath -Name State -ErrorAction SilentlyContinue).State
                    if ($st -ne $null) { $hit = $true; Set-RegTracked $a ($task.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::HKEY_CURRENT_USER', 'HKCU:') 'State' $(if ($disable) { 1 } else { 2 }) }
                }
            }
            if (-not $hit) { Write-Output "  no startup entry matched '$t' (scheduled tasks and services are handled separately - see references/windows.md)" }
        }
    }

    'remove-appx' {
        if (-not $Target) { Write-Output "  -Target <exact package name(s)> required, e.g. Microsoft.BingNews"; return }
        foreach ($t in $Target) {
            if ($t -match '[\*\?]') { Write-Output "  REFUSED '$t': wildcards are not allowed - name packages exactly."; continue }
            if ($protectedAppx | Where-Object { $t -like "$_*" }) { Write-Output "  REFUSED '$t': protected package (Store, runtimes, codecs, security, Xbox identity)."; continue }
            $p = Get-AppxPackage -Name $t -ErrorAction SilentlyContinue
            if (-not $p) { Write-Output "  '$t' not installed for this user"; continue }
            Say "Remove-AppxPackage $($p.PackageFullName)"
            if ($Apply) {
                try { $p | Remove-AppxPackage -ErrorAction Stop; Write-Ledger $a "removed $t" @{ type = 'appx'; name = $t; hint = "Reinstall from Microsoft Store, or: winget search `"$t`" then winget install -s msstore <id>" } $false }
                catch { Write-Output "  failed: $($_.Exception.Message)" }
            }
        }
    }

    'fix-pagefile' {
        if (-not (Need-Admin $a)) { return }
        $cs = Get-CimInstance Win32_ComputerSystem
        $settings = @(Get-CimInstance Win32_PageFileSetting | ForEach-Object { @{ name = $_.Name; initial = $_.InitialSize; maximum = $_.MaximumSize } })
        Say "AutomaticManagedPagefile $($cs.AutomaticManagedPagefile) -> True (reboot required)"
        if (-not $Apply) { return }
        $cs | Set-CimInstance -Property @{ AutomaticManagedPagefile = $true }
        Write-Ledger $a 'pagefile system-managed' @{ type = 'pagefile'; automatic = [bool]$cs.AutomaticManagedPagefile; settings = $settings } $true $true
    }

    'restore-service' {
        if (-not (Need-Admin $a)) { return }
        $defaults = @{ wuauserv = 'Manual'; BITS = 'Manual'; WSearch = 'Automatic'; SysMain = 'Automatic'; UsoSvc = 'Automatic' }
        foreach ($t in $Target) {
            if (-not $defaults.ContainsKey($t)) { Write-Output "  '$t' is not in the restore list (wuauserv, BITS, WSearch, SysMain, UsoSvc)"; continue }
            $s = Get-Service -Name $t -ErrorAction SilentlyContinue
            if (-not $s) { Write-Output "  service $t not found"; continue }
            Say "$t StartType $($s.StartType) -> $($defaults[$t])"
            if ($Apply) {
                Set-Service -Name $t -StartupType $defaults[$t]
                if ($defaults[$t] -eq 'Automatic') { Start-Service -Name $t -ErrorAction SilentlyContinue }
                Write-Ledger $a "service $t" @{ type = 'service'; name = $t; startType = "$($s.StartType)" }
            }
        }
    }

    'fix-tcp-autotuning' {
        if (-not (Need-Admin $a)) { return }
        $cur = ((& netsh int tcp show global) -join "`n") -replace '(?s).*Receive Window Auto-Tuning Level\s*:\s*(\w+).*', '$1'
        Say "autotuninglevel $cur -> normal"
        if ($Apply) { & netsh int tcp set global autotuninglevel=normal | Out-Null; Write-Ledger $a 'tcp autotuning normal' @{ type = 'cmd'; command = "netsh int tcp set global autotuninglevel=$cur" } }
    }

    'fix-bcdedit' {
        if (-not (Need-Admin $a)) { return }
        $allowed = 'useplatformclock','disabledynamictick','tscsyncpolicy','useplatformtick'
        if (-not $isAdmin) { Say "bcdedit /deletevalue $($Target -join ', ')  (the boot configuration can only be read as admin, so the current values are not shown)"; return }
        $bcd = (& bcdedit /enum '{current}') -join "`n"
        foreach ($t in $Target) {
            if ($allowed -notcontains $t) { Write-Output "  '$t' not allowed"; continue }
            if ($bcd -notmatch "(?im)^$t\s+(\S+)") { Write-Output "  $t is not set - nothing to do"; continue }
            $old = $Matches[1]
            Say "bcdedit /deletevalue $t   (was $old; reboot)"
            if ($Apply) { & bcdedit /deletevalue $t | Out-Null; Write-Ledger $a "bcdedit $t" @{ type = 'cmd'; command = "bcdedit /set $t $old" } $true $true }
        }
    }

    'enable-trim' {
        if (-not (Need-Admin $a)) { return }
        Say "fsutil behavior set DisableDeleteNotify 0"
        if ($Apply) { & fsutil behavior set DisableDeleteNotify 0 | Out-Null; Write-Ledger $a 'TRIM enabled' @{ type = 'cmd'; command = 'fsutil behavior set DisableDeleteNotify 1' } }
    }

    'retrim' {
        if (-not (Need-Admin $a)) { return }
        $ssdVols = @(Get-PhysicalDisk | Where-Object MediaType -eq 'SSD' | Get-Disk | Get-Partition | Where-Object DriveLetter | Select-Object -ExpandProperty DriveLetter)
        foreach ($d in $ssdVols) { Say "Optimize-Volume -DriveLetter $d -ReTrim"; if ($Apply) { Optimize-Volume -DriveLetter $d -ReTrim } }
    }

    'wsl-memory' {
        $cfg = Join-Path $env:USERPROFILE '.wslconfig'
        if ($Value -notmatch '^\d+(GB|MB)$') { Write-Output "  -Value required, e.g. 6GB (WSL already defaults to 50% of RAM; pick a lower cap that still fits your containers/builds)"; return }
        $mem = $Value
        $old = if (Test-Path $cfg) { Get-Content $cfg -Raw } else { $null }
        $lines = if ($old) { @($old -split "`r?`n") } else { @() }
        $out = New-Object System.Collections.ArrayList
        $section = ''; $wrote = @{}
        foreach ($l in $lines) {
            if ($l -match '^\s*\[(.+)\]') {
                if ($section -eq 'wsl2' -and -not $wrote.mem) { [void]$out.Add("memory=$mem"); $wrote.mem = $true }
                if ($section -eq 'experimental' -and -not $wrote.exp) { [void]$out.Add('autoMemoryReclaim=dropCache'); [void]$out.Add('sparseVhd=true'); $wrote.exp = $true }
                $section = $Matches[1].ToLower()
            }
            if ($section -eq 'wsl2' -and $l -match '^\s*memory\s*=') { [void]$out.Add("memory=$mem"); $wrote.mem = $true; continue }
            if ($section -eq 'experimental' -and $l -match '^\s*(autoMemoryReclaim|sparseVhd)\s*=') { continue }
            [void]$out.Add($l)
        }
        if ($section -eq 'wsl2' -and -not $wrote.mem) { [void]$out.Add("memory=$mem"); $wrote.mem = $true }
        if ($section -eq 'experimental' -and -not $wrote.exp) { [void]$out.Add('autoMemoryReclaim=dropCache'); [void]$out.Add('sparseVhd=true'); $wrote.exp = $true }
        if (-not $wrote.mem) { [void]$out.Add('[wsl2]'); [void]$out.Add("memory=$mem") }
        if (-not $wrote.exp) { [void]$out.Add('[experimental]'); [void]$out.Add('autoMemoryReclaim=dropCache'); [void]$out.Add('sparseVhd=true') }
        $newText = ($out -join "`r`n").Trim() + "`r`n"
        Say "$cfg ->`n$newText"
        if (-not $Apply) { return }
        $bk = Join-Path $backupDir ("wslconfig-{0:yyyyMMddHHmmss}.bak" -f (Get-Date))
        if ($old) { Set-Content -LiteralPath $bk -Value $old -NoNewline -Encoding UTF8 }
        Set-Content -LiteralPath $cfg -Value $newText -NoNewline -Encoding ASCII
        Write-Ledger $a ".wslconfig memory=$mem" @{ type = 'file'; path = $cfg; backup = $(if ($old) { $bk } else { $null }) }
        Write-Output "  Run 'wsl --shutdown' to apply."
    }

    'defender-exclusion' {
        if (-not (Need-Admin $a)) { return }
        foreach ($t in $Target) {
            if (-not (Test-Path -LiteralPath $t)) { Write-Output "  not found: $t"; continue }
            $full = (Resolve-Path -LiteralPath $t).Path
            if ($full -match '^[A-Za-z]:\\?$' -or $full -eq $env:USERPROFILE -or $full -match '\\(Downloads|Desktop|Documents)\\?$') { Write-Output "  REFUSED: '$full' is too broad - malware lands there. Exclude a specific build/cache folder."; continue }
            Say "Add-MpPreference -ExclusionPath '$full'"
            if ($Apply) { Add-MpPreference -ExclusionPath $full; Write-Ledger $a "defender exclusion $full" @{ type = 'cmd'; command = "Remove-MpPreference -ExclusionPath '$full'" } }
        }
    }

    'edge-background-off' {
        Set-RegTracked $a 'HKCU:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
        Set-RegTracked $a 'HKCU:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
    }

    'long-paths' {
        if (-not (Need-Admin $a)) { return }
        Set-RegTracked $a 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1
    }

    'self-test' {
        # Exercises the ledger + undo path on a throwaway key; safe to run anywhere
        $k = 'HKCU:\Software\ComputerOptimizer\SelfTest'
        Set-RegTracked $a $k 'DwordValue' 42
        Set-RegTracked $a $k 'StringValue' 'hello' 'String'
        Set-RegTracked $a $k 'BinaryValue' ([byte[]](3, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8)) 'Binary'
        if ($Apply) { Write-Output "  now run: .\undo.ps1 -Last 3 -Apply   (the SelfTest key should disappear)" }
    }

    default { Write-Output "Unknown action '$a'. Use -List." }
    }
}

Write-Output ("ComputerOptimizer optimize.ps1 | mode: {0} | admin: {1}" -f $mode, $isAdmin)
if (-not $Apply) { Write-Output "Nothing will be changed. Re-run with -Apply after the user approves." }
foreach ($a in $Action) {
    try { Invoke-Act $a } catch { Write-Output "  ERROR in ${a}: $($_.Exception.Message)" }
}
Write-Output ""
if ($script:freedBytes -gt 0) { Write-Output ("Total freed: {0:N2} GB" -f ($script:freedBytes / 1GB)) }
if ($script:rebootNeeded) { Write-Output "A RESTART is needed for some changes to take effect." }
if ($Apply) { Write-Output "Undo any change: .\undo.ps1 -List   (ledger: $ledger)" }
