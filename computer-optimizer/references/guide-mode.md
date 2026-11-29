# Guide mode (chat-only: Claude.ai, ChatGPT, or any sandboxed agent)

In guide mode your code runs in a cloud sandbox, not on the user's computer. The workflow is the same (interview →
diagnose → research → plan → apply → verify), but the user is your hands. Make each step a single copy-paste with
clear instructions, and keep the number of round-trips small.

## 1. Hand over the scripts

Best option: give the user the script files from this skill's `scripts/` folder as downloads. In Claude.ai or ChatGPT,
copy them into the files you can return to the user (e.g. an outputs folder) and present them. Name them exactly:

- Windows: `diagnose.ps1`, `optimize.ps1`, `undo.ps1`, `run-elevated.ps1` (all four in one folder)
- macOS: `diagnose.sh`, `optimize.sh`, `undo.sh`

Tell them to save the files into one new folder, e.g. `Downloads\pc-optimizer` / `~/Downloads/mac-optimizer`.

If file download isn't possible, use the **one-liners** in section 4 for diagnosis, and give individual commands from the
playbooks for each change. Don't paste the 400-line scripts into chat unless the user asks.

## 2. Exact instructions to run the diagnostic

**Windows** (no admin needed):
1. Open the folder in File Explorer, click the address bar, type `powershell`, press Enter.
2. Paste: `powershell -NoProfile -ExecutionPolicy Bypass -File .\diagnose.ps1`
3. Wait ~1 minute, then copy everything from `=== COMPUTER OPTIMIZER` down to `Full JSON:` and paste it here.
   (Optional, more detail: right-click Start > Terminal (Admin), `cd` to the folder, and run the same command.)

**macOS**:
1. Open Terminal (Spotlight → "Terminal").
2. Paste: `cd ~/Downloads/mac-optimizer && bash diagnose.sh`
3. Copy everything from `=== COMPUTER OPTIMIZER` to `Report saved:` and paste it here.

`ExecutionPolicy Bypass` applies to that one run only. It doesn't change the system policy. Explain this if the user asks.
Files downloaded through a browser on Windows may need `Unblock-File .\*.ps1` first if PowerShell complains.

## 3. Applying changes in guide mode

- Give **one command per step group**, previewing first: e.g.
  `powershell -NoProfile -ExecutionPolicy Bypass -File .\optimize.ps1 -Action clean-temp,storage-sense,game-mode`
  → the user pastes the preview → you confirm → the same command with `-Apply`.
- Admin actions (Windows): ask the user to open **Terminal (Admin)** (right-click Start), `cd` to the folder, and run the command
  there. `run-elevated.ps1` also works, but its output lands in a log file, so the admin-terminal route is simpler for them.
- sudo actions (macOS): `sudo bash optimize.sh <action> --apply`. They type their Mac password. It doesn't show while typing; that's normal.
- GUI steps: numbered click paths from the playbooks, then "tell me when done".
- After all changes: restart if needed, re-run the diagnostic, and ask them to paste it so you can show the before/after table.

## 4. Fallback one-liners (diagnosis without downloading files)

**Windows PowerShell** (paste as one line; read-only):
```powershell
$o=Get-CimInstance Win32_OperatingSystem;$c=Get-CimInstance Win32_ComputerSystem;"OS: $($o.Caption) $($o.Version) | Uptime d: $([math]::Round(((Get-Date)-$o.LastBootUpTime).TotalDays,1))";"PC: $($c.Manufacturer) $($c.Model) | RAM GB: $([math]::Round($c.TotalPhysicalMemory/1GB,1)) free GB: $([math]::Round($o.FreePhysicalMemory/1MB,1)) | commit GB: $([math]::Round(($o.TotalVirtualMemorySize-$o.FreeVirtualMemory)/1MB,1))/$([math]::Round($o.TotalVirtualMemorySize/1MB,1))";"CPU: $((Get-CimInstance Win32_Processor).Name)";Get-CimInstance Win32_VideoController|%{"GPU: $($_.Name) drv $($_.DriverVersion) $($_.DriverDate) $($_.CurrentRefreshRate)Hz"};Get-CimInstance Win32_PhysicalMemory|%{"RAM stick: $([math]::Round($_.Capacity/1GB))GB $($_.ConfiguredClockSpeed)/$($_.Speed)MHz"};Get-PhysicalDisk|%{"Disk: $($_.FriendlyName) $($_.MediaType) $($_.BusType) $($_.HealthStatus)"};Get-Volume|?{$_.DriveLetter -and $_.Size}|%{"Vol $($_.DriveLetter): free $([math]::Round($_.SizeRemaining/1GB,1))/$([math]::Round($_.Size/1GB,1)) GB"};"Startup: "+((Get-CimInstance Win32_StartupCommand).Name -join ', ');"Power: "+(powercfg /getactivescheme);"Top RAM: "+((Get-Process|Group ProcessName|%{[pscustomobject]@{n=$_.Name;m=[math]::Round(($_.Group|Measure WorkingSet64 -Sum).Sum/1MB)}}|Sort m -Desc|Select -First 10|%{"$($_.n)=$($_.m)MB"}) -join ', ')
```

**macOS Terminal** (read-only):
```bash
sw_vers; sysctl -n machdep.cpu.brand_string hw.memsize hw.optional.arm64 2>/dev/null; system_profiler SPHardwareDataType | grep -E 'Model (Name|Identifier)|Chip|Memory'; memory_pressure | tail -1; sysctl vm.swapusage; df -h /; tmutil listlocalsnapshots / | wc -l; pmset -g | grep -Ei 'lowpowermode|powermode'; system_profiler SPDisplaysDataType | grep -E 'Chipset|Resolution|Refresh'; ps -axm -o rss=,comm= | sort -rn | head -12 | awk '{printf "%d MB %s\n",$1/1024,$2}'; ls ~/Library/LaunchAgents /Library/LaunchAgents /Library/LaunchDaemons 2>/dev/null | grep -v com.apple
```

## 5. Tone for non-technical users

- Say what each command does in one plain sentence before giving it. Mention it's read-only when it is.
- Never ask them to paste passwords, license keys or personal files. Diagnostic output contains hardware and app names only.
  Tell them they may redact the computer/user name if they like.
- If output is cut off or garbled, ask for the missing part. Don't guess values.
