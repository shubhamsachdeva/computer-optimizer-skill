# Windows playbook (Windows 10 / 11 24H2–25H2, current to late 2026)

Tags: **[Impact H/M/L · Risk Safe/Mod/Risky · Undo]**. `action` = `optimize.ps1 -Action <name>`.
`guide:<id>` = manual procedure in section 10.

## Contents
1. Context checks first
2. Memory (RAM)
3. Storage
4. Startup & background
5. Responsiveness & power
6. Updates, drivers, firmware, malware
7. Security vs performance
8. Workload profiles
9. Harmful old tweaks to undo
10. Manual procedures (guide:* ids)

---

## 1. Context checks first

- **Windows 10** (build 19045) has been out of support since 14 Oct 2025. Consumer ESU runs to **12 Oct 2027**. It's free
  if the user syncs PC settings to a Microsoft account, costs 1,000 Rewards points, or $30, and needs 22H2 with the latest updates.
  Domain, Entra-joined, MDM and kiosk devices are excluded from consumer ESU. Tell the user before tuning.
- **Windows 11 25H2** is an enablement package on 24H2, so the same advice applies. The built-in app-removal *policy* works only on
  Enterprise/Education. Home/Pro use `remove-appx`.
- **Managed PC** (domain-joined, Intune, `HKLM\SOFTWARE\Policies` populated by IT): user-level changes only.
- **Laptop vs desktop**, and on battery vs plugged in: power and refresh rate conclusions depend on it.

## 2. Memory (RAM)

**Diagnose pressure, not "usage".** Standby/cached memory counts as available. Real pressure means:
committed memory near the commit limit or above installed RAM, Available MB below 5–10% of RAM,
and **Pages Input/sec** (hard faults) staying in the hundreds while the user works. `diagnose.ps1` samples these.
No pressure means freeing RAM changes nothing. Say so.

| Fix | Tag | How |
|---|---|---|
| Trim startup apps | [H on ≤16 GB · Safe · Y] | `startup-disable -Target <name>`. Uses StartupApproved like Task Manager, so it's reversible. Keep security, audio, touchpad/hotkey, GPU control and anything the user listed. Typical candidates: updaters, launchers (Steam/Epic/EA/Ubisoft), Spotify, Discord, Teams (personal), Cortana/Copilot, OEM "assistant" apps, Adobe/Creative Cloud helpers, Chrome/Edge autolaunch. |
| Browser memory | [H · Safe · Y] | guide:browser-memory. Edge: Sleeping tabs + Efficiency mode on, Startup boost off (`edge-background-off`). Chrome: Memory Saver. Prune extensions; each is a process. |
| Teams / OneDrive / Widgets / Copilot | [M · Safe · Y] | New Teams: Settings > General > Auto-start off. OneDrive: keep it if they rely on sync/backup. Otherwise turn off "Start OneDrive when I sign in", or `winget uninstall Microsoft.OneDrive`. Widgets: `winget uninstall "Windows Web Experience Pack"`. Copilot app: `winget uninstall --id Microsoft.Copilot_8wekyb3d8bbwe` (reinstall: `winget install -s msstore --id 9NHT9RB2F4HD`). Recall (Copilot+ PCs): `DISM /Online /Disable-Feature /FeatureName:Recall`. |
| Efficiency mode | [L-M · Safe · resets on restart] | Task Manager > right-click a background hog > Efficiency mode. Good for sync clients on laptops. |
| Page file | [Fix · Safe] | Must be system-managed (`fix-pagefile`). Never disable it: you get commit-limit crashes with RAM still "free", and no crash dumps. |
| Memory compression | leave on | On by default. It saves disk paging on 8–16 GB machines. Don't `Disable-MMAgent -mc`. |
| SysMain | leave on | No measurable gain from disabling it on SSDs (2026 benchmarks), and it hurts on HDDs. Re-enable it if a guide disabled it (`restore-service -Target SysMain`). |
| Hardware | [H] | ≤8 GB: 16 GB is the real fix if upgradeable (research:ram-upgrade). One stick + 2 slots = single-channel. A matching second stick is a big win for iGPUs and games. |

**When the user's own tools are the hog** (very common for the Coding goal): IDEs (VS Code, Cursor, JetBrains), language
servers (`node`, `pylance`, `tsserver`), AI desktop apps and Electron chat apps are often 1–3 GB each. These aren't bloat, so
don't put them in a removal list. Offer:
- Close or quit them while gaming or rendering. Use Efficiency mode for the ones that must stay open.
- VS Code family: disable unused extensions per workspace; `files.watcherExclude` / `search.exclude` for `node_modules`,
  `.venv`, `dist`, `build`; one window per project instead of many.
- JetBrains: lower the `-Xmx` heap only if it was raised needlessly; exclude build folders from indexing.
- Browser-based versions of chat apps (Slack/Discord/Teams in a tab) instead of desktop apps.
- If commit is still >80% of RAM with their normal toolset open, the honest answer is more RAM (research:ram-upgrade).

**Myth:** RAM cleaners / standby-list flushers. They push working sets to disk and throw away the cache, causing hard faults afterwards.

## 3. Storage

Keep **≥15–20% free** on the system SSD. The SLC cache shrinks as drives fill (sustained writes can drop
from ~4.5 GB/s to ~1 GB/s above 90%), and feature updates need tens of GB.

Order of return (biggest/safest first). Always show sizes from the diagnostic before deleting.

| Item | Tag | How |
|---|---|---|
| Windows.old | [H 10–30 GB · Safe · **N**, removes rollback] | Settings > System > Storage > Temporary files > Previous Windows installation(s). Confirm with the user. Windows deletes it after ~10 days anyway. |
| Update caches | [M-H · Safe] | `clean-update-cache` (admin): Delivery Optimization + SoftwareDistribution\Download. |
| Component store | [M · Safe] | `component-cleanup` (admin) = DISM StartComponentCleanup. Explorer overstates WinSxS size (hard links). Measure with `Dism /Online /Cleanup-Image /AnalyzeComponentStore`. `/ResetBase` makes updates permanent. Aggressive tier only, on a stable system. |
| Hibernation file (≈40% of RAM, full type) | [M-H · Safe/Mod · Y] | `hibernate-reduced` keeps Fast Startup. `hibernate-off` is for desktops only. On laptops hibernate is the critical-battery safety net. |
| Temp, crash dumps | [L-M · Safe] | `clean-temp`, `clean-crash-dumps`. |
| Storage Sense | [ongoing · Safe · Y] | `storage-sense`. |
| Dev & AI caches | [M-H on dev machines · Safe] | `clean-dev-caches -Target npm,pip,yarn,pnpm,nuget,gradle,conda`. Ollama models: `ollama list` / `ollama rm <model>`. Move with system env var `OLLAMA_MODELS=D:\ollama\models`. Docker: `docker system prune` (ask before `-a --volumes`), then compact the VHDX. |
| Move big libraries | [H · Safe] | Steam/Epic/Xbox libraries via each launcher's "move install folder". Ollama/LM Studio model folders. Never move Program Files or the user profile by hand. |
| Downloads / large files | [varies · user decides] | `diagnose.ps1 -Deep` sizes profile folders. Recommend WizTree (`winget install AntibodySoftware.WizTree`) for a visual map. **List, don't delete.** |
| OneDrive Files On-Demand | [H for synced folders · Safe] | Right-click folder > Free up space (cloud-only). Needs internet to open later. |
| Shader caches | [L · Mod] | `clean-shader-cache` only for suspected corruption (stutter that started after a driver update) or real space need. It causes one-time recompile stutter. On NVIDIA, prefer Control Panel > Shader Cache Size = 10 GB+ instead. |
| Compact OS | [M 1–3 GB · Safe · Y] | Only on 32–128 GB eMMC/small SSDs: `compact /compactos:always` (undo `:never`). Costs a little CPU. |
| TRIM / retrim | [Fix · Safe] | `enable-trim` if disabled. `retrim` runs what Windows does weekly. **Never** force a traditional defrag on an SSD. Windows' occasional SSD "defrag" with System Restore on is by design. |
| Disk health | [diagnostic] | Not Healthy, wear ≥80%, or disk I/O errors → guide:backup-now before anything else. |
| HDD system drive | [H] | research:ssd-upgrade. A SATA/NVMe SSD + clone is the single biggest speed upgrade for old PCs. |

## 4. Startup & background

- **Startup items**: registry Run keys (HKCU/HKLM/WOW6432Node), Startup folders and packaged-app startup tasks are
  all handled by `startup-disable`/`startup-enable`. Names come from the diagnostic.
- **Logon scheduled tasks** (third-party updaters). The diagnostic lists non-Microsoft logon/boot tasks. Disable a
  specific one with the user's OK: `Disable-ScheduledTask -TaskName '<name>' -TaskPath '<path>'` (undo `Enable-ScheduledTask`).
  Never touch `\Microsoft\` tasks.
- **Third-party services**: auto-start services whose binary is outside `C:\Windows`
  (`Get-CimInstance Win32_Service | ? { $_.StartMode -eq 'Auto' -and $_.PathName -notmatch '\\Windows\\' }`).
  OEM telemetry/updaters can go to Manual with the user's OK (record the original StartType, `Set-Service -StartupType Manual`).
  Never bulk-disable Microsoft services. Each saves a few MB and breaks printing, Bluetooth, Game Pass, search or updates.
- **Background apps**: per-app toggle at Settings > Apps > Installed apps > (app) > Advanced options > Background
  permissions. Avoid the global `LetAppsRunInBackground` policy. It breaks notifications.
- **Sysinternals Autoruns** (`winget install Microsoft.Sysinternals.Autoruns`) is the reference tool for anything
  the diagnostic can't see (shell extensions, drivers, codecs). Recommend it for stubborn cases; downloading needs the user's OK.

## 5. Responsiveness & power

| Item | Tag | Notes |
|---|---|---|
| Power plan + power mode | [M · Safe · Y] | Default and best: **Balanced plan + Power mode slider "Best performance"** when plugged in (Settings > System > Power & battery). The slider only works on Balanced-derived plans. `power-plan -Target high/ultimate` exists, but there's no independent evidence that Ultimate beats Balanced+Best performance, and it raises idle power. **Never** on dual-CCD X3D. Modern Standby laptops expose only Balanced. OEM modes (Lenovo/ASUS/MSI apps) override Windows. Use the vendor app's Performance mode when plugged in. |
| Fast Startup | [L-M · Safe · Y] | Leave it on unless dual-booting or debugging driver/update problems. "Restart" gives a clean kernel; "Shut down" doesn't. |
| Visual effects | [L modern GPU, M old iGPU · Safe · Y] | `visual-effects -Value lean` (animations + transparency off; keeps font smoothing and thumbnails). Undo with the ledger or `-Value default`. Mostly *feel*, not throughput. |
| Search indexing | [L on SSD · Safe] | Settings > Privacy & security > Searching Windows: Classic mode, exclude `node_modules`, build output, VM folders. Never disable WSearch. |
| Thermals | [H when throttling] | The diagnostic counts Kernel-Processor-Power event 37 (firmware speed limit). guide:thermals. |
| Refresh rate | [H when wrong · Safe] | guide:refresh-rate. A 144/165 Hz panel left at 60 Hz is a very common real problem. |
| Restart | [M · Safe] | guide:restart for uptime >7 days or pending updates. |
| Explorer lag | [varies] | Usually a broken shell extension (ShellExView/Autoruns) or an offline mapped network drive. Most Explorer "tweaks" are preference, not performance. |

## 6. Updates, drivers, firmware, malware

- **Windows Update** including Optional updates > Driver updates; **`winget upgrade --all`** (show the list first,
  let the user deselect); OEM tool (Lenovo Vantage, MyASUS, Dell Command Update, HP Support Assistant).
- **Chipset driver** (AMD or Intel) from the CPU/board vendor. Windows 11 24H2+ brought measured Ryzen gains (~10% in
  some workloads) over 23H2 together with current chipset drivers.
- **GPU driver**: see `gpu.md`. research:gpu-driver compares installed vs latest.
- **BIOS/UEFI** (research:bios): guide the user through the vendor's tool. Never flash on battery or during storms;
  power loss can brick the board. **Intel 13th/14th-gen desktop**: make sure BIOS microcode is 0x12B or later
  (the instability/degradation fix). This is high priority if they have crashes.
- **Malware**: `Update-MpSignature; Start-MpScan -ScanType QuickScan`. Offline scan: `Start-MpWDOScan` (reboots).
  Leftover AV trials (McAfee/Norton): remove via their official removal tool. Two real-time AVs = big slowdown.
  If Defender itself is heavy: `New-MpPerformanceRecording -RecordTo $env:TEMP\mp.etl` then `Get-MpPerformanceReport`
  to find the hot path. Then use a Dev Drive or a narrow exclusion, never "disable Defender".

## 7. Security vs performance (explain, let the user decide)

- **Memory Integrity / VBS (HVCI)** [M: ~5–10% in games · **Risky** · Y]: Tom's Hardware measured up to 10% even on an
  RTX 4090; ComputerBase ~8% on 24H2; HotHardware ~5% average. Microsoft's own support article says gamers may turn
  Memory Integrity and VMP off while playing and back on afterwards. Microsoft began auto-enabling it on eligible
  Windows 11 PCs via updates in Oct/Nov 2026 (it doesn't override a user who turned it off), so FPS drops can come from that.
  Toggle: Windows Security > Device security > Core isolation details > Memory integrity (restart). Aggressive tier
  or explicit request only. Offer "off while gaming, on afterwards" as the compromise.
- **Never** touch Secure Boot, TPM, BitLocker, SmartScreen, UAC or Defender real-time protection for performance.
- **Defender exclusions**: prefer **Dev Drive** (performance mode). `defender-exclusion` refuses drive roots, the profile,
  Desktop/Documents/Downloads.

## 8. Workload profiles

**Gaming.** Refresh rate/VRR (G-Sync/FreeSync on; DisplayPort or HDMI 2.1 cable) · GPU driver current (`gpu.md`) ·
XMP/EXPO on and dual-channel (guide:xmp) · Resizable BAR (`gpu.md`) · `game-mode` on · `hags -Value on` (needed for
DLSS Frame Generation on RTX 40/50) · `windowed-opt -Value on` (flip model for DX10/11 borderless; possible tearing
without VRR) · NVIDIA App overlay "Game filters and Photo mode" off · in-game Reflex / Anti-Lag 2 where supported ·
Balanced + Best performance (OEM Performance mode on laptops, plugged in) · laptop MUX/dGPU-only mode while plugged in
(0–15% depending on model) · close launchers/overlays/RGB suites while playing · optional VBS trade-off (section 7).
Per-game laptop dGPU choice: `gpu-pref -Target '<exe>' -Value high`.

**Video / 3D / photo.** NVIDIA Studio driver (stability) · cache/scratch/proxy folders on the fastest NVMe with ≥20%
free · 32 GB+ RAM for 4K timelines / heavy After Effects · Best performance while rendering and no sleep
(`powercfg /change standby-timeout-ac 0`, restore after; `powercfg /requests` shows blockers) · exclude only specific
media-cache folders from Defender if profiling shows Defender is the bottleneck.

**Software development.** **Dev Drive** [H for builds · Safe]: Settings > System > Storage > Disks & volumes >
Create Dev Drive (ReFS, ≥50 GB, Windows 11 only, can be a VHDX). Put repos and package caches on it via env vars
(`npm_config_cache`, `PIP_CACHE_DIR`, `CARGO_HOME`, `NUGET_PACKAGES`, `GRADLE_USER_HOME`, `MAVEN_OPTS=-Dmaven.repo.local=...`).
Keep SDKs/tools on C:. Defender runs in async performance mode there. Microsoft claims up to ~30% faster builds.
**WSL2**: `wsl-memory -Value <n>GB` writes `[wsl2] memory=` plus `autoMemoryReclaim=dropCache` and `sparseVhd=true`
(default memory is 50% of RAM). Only relevant when the diagnostic lists WSL distros, or the user runs Docker Desktop
on WSL2. Keep projects inside the Linux filesystem, not `/mnt/c`. Apply with `wsl --shutdown`.
Layout the script writes: `[wsl2]` gets `memory=`, and `[experimental]` gets `autoMemoryReclaim=dropCache` and
`sparseVhd=true`. That's where current WSL 2.x reads them; WSL ignores keys in the wrong section without an error.
**Docker Desktop**: Resources limits, `docker system prune` periodically. **`long-paths`** (admin). Exclude
`node_modules`/build dirs from indexing.

**Office / battery (laptops).** Power mode *Best power efficiency* on battery; Energy Saver (Settings > Power & battery);
dynamic refresh rate or 60 Hz on battery; per-app `gpu-pref -Value power` for apps that wake the dGPU
(browsers, Discord, Teams); hybrid (not dGPU-only) mode; Edge efficiency mode. Diagnostics: `powercfg /batteryreport`
(wear), `powercfg /sleepstudy` (Modern Standby drain), `powercfg /requests`, `powercfg /energy`.

**Local AI.** See `gpu.md` §Local AI.

**Laptop vendor control apps** (the diagnostic's "vendor tools"). They override Windows power settings, so use them:
- **Lenovo Legion / LOQ** (Vantage or Legion Space): Fn+Q cycles Quiet/Balanced/Performance (LED colour shows the mode); Performance
  needs AC. *Hybrid mode* off = dGPU-only/MUX (restart required; better FPS, worse battery). *Vantage > System Update* is the
  reliable way to get BIOS/driver updates for that exact model. *Conservation mode* caps charge (~60–80%) for always-plugged use;
  *Rapid Charge* fast-charges. Overdrive (panel response) can be toggled for gaming.
- **ASUS ROG/TUF** (Armoury Crate; G-Helper is a lightweight community alternative): Silent/Performance/Turbo, GPU mode
  (Eco/Standard/Ultimate = MUX), Battery Health Charging 60/80/100%.
- **MSI** (MSI Center): User Scenario (Extreme Performance/Balanced/Silent/Super Battery), GPU Switch (MUX), Battery Master.
- **HP OMEN/Victus** (OMEN Gaming Hub): Performance mode, Graphics switcher (Advanced Optimus), adaptive battery optimizer.
- **Dell/Alienware** (Alienware Command Center / Dell Optimizer / MyDell): thermal profiles, Advanced Optimus/MUX, battery charge settings.
- **Acer Nitro/Predator** (NitroSense/PredatorSense): Turbo/Performance, fan control, battery charge limit.
If two tools fight (e.g. Armoury Crate plus G-Helper, or Vantage plus Legion Space), keep one.

**Old / slow PC.** Check the HDD system drive, ≤8 GB RAM and single-channel first. An SSD + 16 GB are the only "high impact"
fixes. Then: undo harmful tweaks, startup cleanup, OEM bloat (`remove-appx`, uninstall trialware), `visual-effects
-Value lean`, keep SysMain **on** (helps HDDs), Compact OS on tiny drives, Windows 10 → ESU or 11.

**Removing preinstalled apps** (`remove-appx -Target <exact names>`). Commonly safe:
`Clipchamp.Clipchamp, Microsoft.BingNews, Microsoft.BingWeather, Microsoft.BingSearch, Microsoft.MicrosoftSolitaireCollection,
Microsoft.GetHelp, Microsoft.WindowsFeedbackHub, Microsoft.Todos, Microsoft.PowerAutomateDesktop, Microsoft.MicrosoftOfficeHub,
MSTeams (personal), Microsoft.OutlookForWindows (if unused), Microsoft.ZuneMusic, Microsoft.People, Microsoft.YourPhone (if no phone link),
SpotifyAB.SpotifyMusic / Disney / TikTok stubs, OEM trials`. Ask first about Photos, Notepad, Snipping Tool, Calculator,
Paint, and Xbox apps (Game Pass users need `Microsoft.GamingApp`, `Microsoft.Xbox.TCUI`, `Microsoft.XboxIdentityProvider`,
`Microsoft.GamingServices`). The script refuses Store, WinGet (DesktopAppInstaller), runtimes, codecs, security UI, WebView2
and wildcards. Removal is per user. Reinstall from the Store. List installed: `Get-AppxPackage | Select Name | Sort Name`.
Community debloaters (Win11Debloat Custom mode, WinUtil "Essential") are acceptable references. Their "Advanced/CAUTION"
items (remove Edge/WebView2, disable UAC, disable background apps globally) are not.

## 9. Harmful old tweaks to undo (diagnose.ps1 detects these)

Undoing these is often the most valuable thing you can do for a PC someone already "optimized".

| Found | Fix |
|---|---|
| Page file disabled / tiny fixed size | `fix-pagefile` (admin, restart) |
| wuauserv / UsoSvc / BITS disabled | `restore-service -Target wuauserv,UsoSvc,BITS`. Offer "Pause updates" / active hours instead. |
| WSearch disabled | `restore-service -Target WSearch`, then exclude folders instead |
| SysMain disabled | `restore-service -Target SysMain` (unless disabled to fix a measured problem) |
| TCP auto-tuning disabled | `fix-tcp-autotuning` |
| bcdedit useplatformclock / disabledynamictick / tscsyncpolicy / useplatformtick | `fix-bcdedit -Target <key>` (restart) |
| Global background-apps policy | Delete `HKLM\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy\LetAppsRunInBackground` (admin, with OK); use per-app toggles |
| Defender off with no other AV | guide:defender |
| Two antivirus products | guide:one-av |
| Registry cleaner / "PC booster" installed (CCleaner Registry, Advanced SystemCare, Driver Booster, Reimage/Restoro, etc.) | Recommend uninstalling. They add background load, and driver updaters install wrong drivers. |

## 10. Manual procedures (guide:* ids)

- **guide:restart**: Start > Power > *Restart* (not Shut down). Save work first.
- **guide:windows10-eol**: Run PC Health Check. If eligible, Settings > Windows Update > upgrade to Windows 11. If not,
  enroll in ESU: Settings > Windows Update > "Enroll now" (free option = sync settings with a Microsoft account).
- **guide:refresh-rate**: Settings > System > Display > Advanced display > Choose a refresh rate → highest. Turn on
  "Dynamic refresh rate" on laptops for battery. External monitors: use DisplayPort or HDMI 2.1, and enable the monitor's
  own high-refresh/Adaptive Sync in its on-screen menu. In NVIDIA Control Panel > Change resolution, pick the highest
  refresh. G-Sync: NVIDIA Control Panel > Set up G-SYNC. AMD: Adrenalin > Display > FreeSync.
- **guide:xmp**: Desktop only. Reboot into BIOS (Del/F2), enable XMP (Intel) / EXPO or DOCP (AMD) profile 1, save. If the
  PC won't POST, wait for memory training (can take minutes) or clear CMOS. Verify in Task Manager > Memory > Speed. Laptops
  generally can't change this.
- **guide:browser-memory**: Edge: Settings > System and performance → Startup boost off, "Continue running background
  extensions and apps" off, Efficiency mode on, Sleeping tabs on (5 min). Chrome: Settings > Performance > Memory Saver
  (Balanced/Maximum), Energy Saver on battery. Both: remove unused extensions (each one is a process), and pin rather than hoard tabs.
- **guide:backup-now**: Copy irreplaceable files to an external drive or cloud *now*, before cleanup or tuning. For
  internal-disk errors, check SMART with CrystalDiskInfo (download needs the user's OK) or the SSD vendor tool. For USB drives, try another
  port/cable and always eject before unplugging.
- **guide:review-downloads**: Sort Downloads by size. Old installers (.exe/.msi), ISOs and archives already extracted are usual
  candidates, but the user picks. Move keepers to Documents or cloud.
- **guide:battery**: `powercfg /batteryreport /output "%USERPROFILE%\battery.html"` and open it: compare Design vs Full Charge
  capacity. Below ~70–80% means replacement is the real fix. Vendor apps offer charge limits (e.g. Lenovo Conservation mode,
  ASUS Battery Health Charging 80%) for always-plugged laptops.
- **guide:defender**: Windows Security > Virus & threat protection > Manage settings > Real-time protection On. If it's
  greyed out, a third-party AV or a policy controls it.
- **guide:one-av**: Keep one real-time antivirus. Defender is enough for most people. Uninstall the others from
  Settings > Apps, using the vendor removal tool for McAfee/Norton leftovers.
- **guide:windows-update**: Settings > Windows Update > Check for updates. If stuck: `Get-WindowsUpdateLog`, the
  troubleshooter (Settings > System > Troubleshoot > Other troubleshooters > Windows Update), and make sure wuauserv/BITS
  aren't disabled (section 9).
- **guide:background-policy**: see section 9.
- **guide:thermals**: Check temperatures with HWiNFO (sensors-only mode) under load. Sustained CPU >95 °C or GPU hotspot
  >100 °C means cooling trouble. Laptops: hard flat surface, clean the vents, vendor fan/performance mode, a stand. Desktops: dust,
  fan curves in BIOS, case airflow. Repasting is for experienced users or a shop. Undervolting is model-specific, and stability
  must be verified; treat it as advanced.
- **research:* ids** → see `live-research.md`.
