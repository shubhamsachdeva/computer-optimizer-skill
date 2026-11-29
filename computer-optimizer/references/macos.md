# macOS playbook (macOS 12 → 27, Intel and Apple silicon, current to late 2026)

Tags: **[Impact H/M/L · Risk Safe/Mod/Risky · Undo]**. `action` = `bash optimize.sh <name>`. AS = Apple silicon.
`guide:<id>` = manual procedure in section 9.

## Contents
1. Context checks first
2. Memory
3. Storage
4. Login & background items
5. Responsiveness
6. Power, battery, thermals
7. Workload profiles
8. Things never to do on a Mac
9. Manual procedures (guide:* ids)

---

## 1. Context checks first

- **Version landscape**: macOS 27 (current, Apple silicon only). Tahoe 26 is the **last macOS for Intel Macs**.
  macOS 27 is the last release with full Rosetta 2. Tahoe 26.4+ already warns about Intel-only apps.
- **Chip**: `sysctl -n hw.optional.arm64` = 1 means AS, even if the shell itself runs under Rosetta. The diagnostic flags a translated Terminal.
- **Backup**: no recent Time Machine backup → recommend one before deleting anything substantial. Local snapshots are not backups.
- **Managed Mac** (configuration profiles present, MDM): user-level changes only.
- **sudo**: `pmset` writes, `mdutil`, `sfltool`, `powermetrics`, `sysctl` writes, deleting snapshots and `/Library` items need it.
  The user runs those commands in their own Terminal and types their password. You never handle it.
- **Full Disk Access**: without it `du` undercounts Mail/Messages/Safari containers. Don't work around TCC.

## 2. Memory

macOS uses free RAM as file cache, then compresses, then swaps. "Memory used ≈ 100%" is normal. The real signals are
**memory pressure** (green/yellow/red; `memory_pressure` free %), **swap that keeps growing during work**
(`sysctl vm.swapusage`), and active swapout deltas (`vm_stat 5`). On AS, memory is *unified*: GPU, Neural Engine and
media engines share it, so games, LLMs and Final Cut compete with apps directly.

| Fix | Tag | How |
|---|---|---|
| Quit/replace the biggest apps | [H under pressure · Safe] | The diagnostic groups helper processes by app. Electron apps (Slack, Teams, Discord, Notion, VS Code) are each a full Chromium. Use web versions or quit idle ones. |
| Browser | [H · Safe] | guide:browser-memory. Safari is generally lighter on Mac (ignore exaggerated "10×" claims). Chrome Memory Saver. Fewer extensions. Close tab hoards. |
| Login & background items | [M · Safe · Y] | Section 4. |
| User's own tools | [M-H · Safe] | IDEs, language servers, AI desktop apps and Docker are often the top users on dev Macs. They're not bloat. Quit them while gaming or exporting; disable unused editor extensions; add `node_modules`/`.venv`/build output to the editor's watcher/search excludes; cap Docker memory. If pressure stays yellow with the normal toolset, the next Mac needs more memory. |
| Leaks | [M] | Memory that doesn't come back after closing a document = leak. Quit the app, update it, report it. |
| Restart | [M · Safe] | Swap and leaked memory reset on restart. Long uptime + big swap → guide:restart. |
| WindowServer high | [M] | Many windows, several 4K/5K displays, transparency effects. Close windows, Reduce Transparency, disconnect idle displays, update macOS. **Never kill WindowServer** (logs the user out). |
| Hardware | [H] | 8 GB AS Macs are fine for office use and tight for heavy browsers + Electron + creative/AI. Memory isn't upgradeable; this informs the next purchase only. |

**Myths:** `sudo purge` and "RAM cleaner" apps. They flush the file cache, which macOS then rebuilds from disk, so things get slower.
Also `memory_pressure -l critical` *simulates* pressure. Never run it as a "fix".

## 3. Storage

Diagnose with the script (`--deep` for big-folder and >2 GB file lists), `df -h /`, `diskutil info /` (purgeable).
Report both "free" and "free + purgeable". Freed space can take minutes to appear. Keep **≥10–15% / 20 GB free**,
or 30–50 GB+ for Xcode, Docker, video or LLM users.

**"System Data"** is a bucket, not a blob. Typical contents: Time Machine local snapshots, caches, logs, VM/Docker images,
iOS backups, simulator runtimes, AI model stores. Explain this to users. It removes a lot of anxiety.

Order of attack (biggest & safest first):

| Item | Tag | How |
|---|---|---|
| Local snapshots | [H when bloated · Safe · **N**, backups unaffected] | `thin-snapshots` (sudo) deletes all but the newest Time Machine snapshot. Non-TM snapshots (CCC etc.): Disk Utility > View > Show APFS Snapshots (guide:snapshots). macOS also auto-thins when space is needed. |
| AI models | [H · Safe] | `ollama list` → `ollama rm <name>`. LM Studio > My Models. `~/.cache/huggingface/hub` (delete specific model folders). Often 50–300 GB. |
| Docker | [H · Mod] | `clean-docker` (dangling images + build cache only). Docker.raw doesn't shrink by itself: Docker Desktop > Troubleshoot > Clean/Purge data deletes ALL images; ask first. Lowering the disk limit also wipes images. |
| Xcode | [H · Safe] | `clean-xcode`: DerivedData, unavailable simulators, old DeviceSupport. Keeps **Archives** (dSYMs for shipped builds). Old runtimes: `xcrun simctl runtime list` / `xcrun simctl runtime delete <id>`. |
| iOS/iPadOS backups | [H · **N**] | guide:ios-backups. Finder > device > Manage Backups. Keep the newest. |
| Downloads / large files | [varies · user decides] | `--deep` lists files >2 GB. **List, don't delete.** |
| Package caches | [M · Safe] | `clean-brew`, `clean-dev-caches --target npm,pnpm,yarn,pip,uv,conda,gradle`. `node_modules` across old projects: `npx npkill` (interactive; user chooses). |
| Mail downloads, Messages attachments | [M · **N**] | Messages: Settings > General > Keep messages: 1 year. Messages/Mail attachments via System Settings > General > Storage > Messages "Review". |
| Photos / iCloud Drive | [H · Safe] | Photos > Settings > iCloud > Optimize Mac Storage. iCloud Drive "Optimize Mac Storage". Needs internet to open evicted files. |
| Music/creative libraries | [H · Safe] | Logic/GarageBand: Sound Library > Relocate to an external SSD. Final Cut: File > Delete Generated Library Files. Premiere: Settings > Media Cache > Delete. |
| User caches | [L-M · Safe] | `clean-user-caches` (no target = list the biggest; then `--target <folder>` after quitting that app). Wiping *all* caches just slows the next launches. Never touch `/System` or `/Library/Caches` with sudo rm. |
| Trash | [varies · **N**] | `empty-trash`, with explicit confirmation. |
| Time Machine exclusions | [M backup size · Safe · Y] | `tm-exclude --target <path>` for regenerable folders (DerivedData, VM images, caches, model stores the user can re-download). |
| SSD health | [diagnostic] | `diskutil info /` SMART. Detailed: `brew install smartmontools && smartctl -a disk0` ("Percentage Used" = wear). Install needs the user's OK. |

## 4. Login & background items

- GUI (best for users): **System Settings > General > Login Items & Extensions**: "Open at Login" list plus
  "Allow in the Background" toggles. Some apps re-enable themselves after updates.
- The diagnostic lists LaunchAgents/Daemons in `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`
  (non-Apple), plus known adware names. Full inventory: `sudo sfltool dumpbtm`.
- Typical candidates: updaters (Google Keystone, Adobe, Microsoft AutoUpdate, which can stay if the user wants auto-updates),
  vendor helpers for hardware no longer owned, old VPNs, cleaner/"antivirus" suites, leftover agents from uninstalled apps.
- Scripted, reversible: `launchagent-disable --target <label>` boots it out and moves the plist to
  `~/Library/Application Support/ComputerOptimizer/quarantine/`. Undo restores it to the exact path. `/Library` needs sudo.
  Apple (`com.apple.*`) jobs are refused.
- Nuclear option (rarely justified): `sudo sfltool resetbtm` + restart removes all third-party background registrations.
  Save `sudo sfltool dumpbtm > ~/Desktop/btm.txt` first.
- Adware (Adload, Pirrit, Shlayer families) shows up as strange LaunchAgents, browser extensions, or configuration profiles
  (System Settings > Privacy & Security > Profiles). guide:adware.

## 5. Responsiveness

| Item | Tag | How |
|---|---|---|
| Update macOS | [M-H · Safe] | Many "my Mac got slow" reports are bugs fixed in point releases (runaway `corespotlightd` in Tahoe 26.x, broken Reduce Transparency in 26.1). guide:update-macos. |
| Spotlight | [M · Safe] | After updates/migrations, hours of `mds_stores`/`mdworker` are normal. Leave the Mac plugged in. If it never settles: update → restart → `spotlight-rebuild` (sudo). Exclude code trees, VM/Docker folders, model stores, backup drives in System Settings > Spotlight > Search Privacy. External volumes: `spotlight-off-volume --target /Volumes/X`. `.metadata_never_index` no longer works. Never disable Spotlight entirely (breaks Mail/Finder/Photos search). |
| Reduce Transparency / Motion | [M on Intel/8 GB/Tahoe, L on modern AS · Safe · Y] | System Settings > Accessibility > Display. GUI only (writing `com.apple.universalaccess` needs Full Disk Access and is flaky). Biggest effect on older Macs with Liquid Glass. |
| Dock / Mission Control speed | [L, feel only · Safe · Y] | `dock-speed` (auto-hide delay 0, faster animations, no launch bounce). |
| Window animations | [L, feel · Safe · Y] | `window-animations`. |
| Intel-only apps | [M-H for those apps · Safe] | The diagnostic lists them (AS only). Update to Universal/arm64 builds. Common: old Homebrew in `/usr/local` (native is `/opt/homebrew`), x86 Python/Conda/Node, old Adobe and audio plugins, older Steam games. research:native-apps. |
| Displays | [L on AS, M on old Intel] | Scaled "Looks like" modes cost little on AS (<3%) but more on old Intel iGPUs and several high-refresh externals. Prefer the 2× default mode on old Intel, and disconnect idle displays. |
| Safe Mode | diagnostic | Does the problem vanish in Safe Mode? Then it's a login item, extension or font. Not a maintenance step. AS: hold power → select disk → Shift → Continue in Safe Mode. Intel: hold Shift at boot. |
| NVRAM/SMC reset | Intel only | For fan, power, display or kernel_task-without-heat oddities. On AS a full shutdown is the equivalent. Apple says resets "aren't needed". |
| Maintenance scripts | none | `periodic` was removed in Sequoia 15.0. Skip any "run maintenance scripts" advice. "Repair permissions" has been gone since El Capitan. Use `diskutil verifyVolume /` / First Aid instead. |

## 6. Power, battery, thermals

- **Power modes** (System Settings > Battery or Energy): *Low Power Mode* exists on all Mac laptops since Monterey, and on desktops
  from Sequoia 15.1–15.3+ depending on model. It also lowers fan noise. *High Power Mode* is on MacBook Pro (Max 2021–23, Pro/Max 2024+),
  Mac mini M4 Pro and Mac Studio 2026. It runs fans harder for sustained loads. Scripted: `low-power --value battery|always|off`,
  `high-power --value ac|off` (sudo). The script reads the current pmset key first and skips unsupported ones.
- **Battery** (laptops): health from the diagnostic (cycles, condition, max capacity). Tahoe 26.4+ adds a **Charge Limit** slider
  (80–100%) on AS laptops. Recommend 80% for always-plugged machines; otherwise Optimized Battery Charging. Remove third-party
  charge limiters (AlDente-style) if they conflict. Drain diagnosis: `pmset -g assertions` (what blocks sleep), Activity Monitor >
  Energy > "12 hr Power", `pmset -g log | grep -Ei "wake reason|DarkWake" | tail -50`. `powernap-battery-off` (sudo).
  Don't change `hibernatemode`, `standby` or `proximitywake` on AS: negligible gain, and it risks sleep bugs.
- **Thermals**: `kernel_task` with high CPU is macOS *throttling to cool down*. It's a symptom; never kill it. AS:
  `sudo powermetrics --samplers thermal -n 1` → pressure Nominal/Moderate/Heavy. Intel: `pmset -g therm` (CPU_Speed_Limit < 100 =
  throttled). Fixes: airflow and a hard surface, cut load, avoid charging while hot, clean the fans (Intel), SMC reset (Intel)
  if it throttles while cool. guide:thermals.
- **Intel MacBook Pro with AMD dGPU**: `gpu-switch --value integrated` on battery for life, `discrete` on charger for games,
  `auto` = default. External displays always force the dGPU.

## 7. Workload profiles

**Gaming (AS).** Play full screen so Game Mode engages (Sonoma 14+; nothing to configure; it gives the game CPU/GPU priority and
doubles Bluetooth polling) · native > CrossOver (Windows games; anti-cheat titles generally won't run) > Rosetta · High Power
Mode where supported · quit browsers/Electron (shared memory) · lower in-game resolution + MetalFX upscaling rather than display
scaling · measure with `metal-hud --value on` (AS only), turn it off after · check `memory_pressure` while playing.
Intel: `gpu-switch --value discrete` on charger, clean vents, SMC reset if throttling looks wrong.

**Creative.** Final Cut: Delete Generated Library Files, and put libraries/caches on a fast external SSD · Premiere: clear the
Media Cache after app/OS updates · Photoshop: Scratch Disks → fast non-boot SSD · Lightroom Classic: cap the Camera Raw cache;
`Previews.lrdata` is regenerable · Logic: relocate the Sound Library · High Power Mode for exports · exclude media drives
from Spotlight · keep 50 GB+ free.

**Developer.** Docker Desktop Settings > Resources: memory ~25–50% of RAM, CPU cap, disk limit, Resource Saver on, VirtioFS,
Rosetta for amd64 images. Keep `node_modules` in named volumes, not bind mounts. OrbStack/colima are lighter
alternatives · `clean-xcode`, `clean-brew`, `clean-dev-caches` · add code folders to Spotlight Privacy and `tm-exclude` build
output · native arm64 toolchains (`file $(which python3)`, Homebrew in `/opt/homebrew`).

**Local AI.** See `gpu.md` §Local AI (Apple silicon).

**Office / battery.** Section 6 battery items, Safari on battery, Chrome Memory Saver, login items audit, Low Power Mode on battery.

**Old / slow Mac (Intel, older macOS).** Hardware first: HDD/Fusion → SSD is the biggest win; RAM if upgradeable (pre-2018 iMacs/minis).
Newest *supported* macOS for security, weighing Tahoe's visual-effects cost on 8 GB Intel machines · Reduce Transparency +
Motion · 2× display mode · prune login items/adware · Safari · NVRAM/SMC reset for fan/power oddities · keep 15–20% free.
OpenCore Legacy Patcher for unsupported Macs is **Risky** (unsupported, breaks with updates). Mention it only on request.
Be honest that some Macs are simply underpowered for today's workloads.

## 8. Things never to do on a Mac (refuse, explain, offer the real fix)

Disable SIP · disable Gatekeeper (`spctl --master-disable`) · `sudo rm -rf` in `/System`, `/Library/Caches`, `/private/var` ·
disable swap / dynamic pager · `sudo purge` / RAM cleaners · disable Spotlight entirely · kill kernel_task / WindowServer ·
"repair permissions" · NVRAM/SMC reset on AS · paid "cleaner" suites with scare-score dashboards · third-party antivirus
"for speed" · making `iogpu.wired_limit_mb` persistent in `/etc/sysctl.conf` by default. Details: `myths.md`.

## 9. Manual procedures (guide:* ids)

- **guide:restart**: Apple menu > Restart. Untick "Reopen windows" if an app keeps reopening in a bad state.
- **guide:native-terminal**: Quit Terminal. In Finder > Applications > Utilities > Terminal > Get Info, untick "Open using Rosetta". Reopen.
- **guide:native-homebrew**: Install native Homebrew to `/opt/homebrew` (official script from brew.sh, which the user runs), then
  `brew bundle dump` from the old one and reinstall the list. Retire `/usr/local` Homebrew afterwards. Advanced; do it with the user.
- **guide:sip** / **guide:gatekeeper**: SIP: boot into Recovery (AS: hold power) > Utilities > Terminal > `csrutil enable` > restart.
  Gatekeeper: `sudo spctl --master-enable`. To open a single blocked app: Privacy & Security > Open Anyway.
- **guide:browser-memory**: Chrome: Settings > Performance > Memory Saver + Energy Saver. Safari: Settings > Extensions, remove
  unused ones. Close tab hoards, use bookmarks/reading list.
- **guide:backup-now**: Connect a drive > System Settings > General > Time Machine > Add Backup Disk > Back Up Now. With a
  SMART failure, copy irreplaceable files first.
- **guide:snapshots**: Disk Utility > View > Show APFS Snapshots > select the startup volume. Delete third-party snapshots there,
  or in their app (Carbon Copy Cloner > snapshot retention).
- **guide:llm-models**: `ollama list` then `ollama rm <name>`. LM Studio > My Models > delete. Hugging Face:
  `~/.cache/huggingface/hub/models--<org>--<name>` folders, one per model.
- **guide:ios-backups**: Finder > select the iPhone/iPad (when connected) > Manage Backups, or System Settings > General > Storage >
  iOS Files. Delete old devices' backups; keep the newest per device. With iCloud Backup on, local backups may be unnecessary.
- **guide:adware**: Remove unknown profiles (Privacy & Security > Profiles), suspicious LaunchAgents (`launchagent-disable`),
  and browser extensions you didn't install. Run Malwarebytes for Mac (free scan) as a second opinion; download needs the user's OK.
  Change passwords if credentials may have been exposed.
- **guide:battery**: System Settings > Battery > (i) next to Battery Health. "Service Recommended" or <80% → Apple battery service.
  Turn on Charge Limit 80% (26.4+) or Optimized Charging.
- **guide:thermals**: see section 6.
- **guide:update-macos**: System Settings > General > Software Update. Also enable "Install Security Responses and system files".
  Back up first for major upgrades.
- **research:* ids** → see `live-research.md`.
