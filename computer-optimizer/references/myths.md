# Myths, snake oil and harmful tweaks

When a user asks for one of these, don't lecture. Say in one or two sentences why it backfires, then offer what
actually addresses their underlying goal. If the diagnostic finds one already applied, put the undo in the plan's
**Fixes** group.

## Windows

| Request / practice | Why not | Offer instead |
|---|---|---|
| Registry cleaner | Microsoft doesn't support them; there's no measurable speed gain, and broken entries can be unrecoverable. | Uninstall unused apps, startup cleanup. |
| "RAM booster" / standby-list flusher (incl. ISLC as a general tweak) | Pushes working sets to disk and discards the file cache, causing hard faults afterwards. ISLC fixed a 2018 Windows 10 bug. | Find real memory pressure; trim startup/background; browser memory settings. |
| Disable the page file | Commit limit = RAM, so you get "out of memory" crashes with RAM still free, and no crash dumps. | System-managed page file (`fix-pagefile`). |
| Disable Defender | Security hole; the gain is small and usually fixable. | Dev Drive, a narrow exclusion, a performance recording to find the hot path. |
| Disable Windows Update / wuauserv / BITS | Also blocks Defender signatures, drivers, Store and security fixes. | Pause updates, active hours, metered connection. |
| Bulk-disable "unneeded" services | A few MB each; breaks printing, Bluetooth, Game Pass, search and updates in non-obvious ways. | Third-party services only, individually, with OK. |
| Disable SysMain / prefetch / memory compression on SSD | Negligible effect on SSDs (2026 benchmarks); harmful on HDDs. | Leave defaults; fix the actual bottleneck. |
| TCP "optimizers", `autotuninglevel=disabled` | Caps throughput on modern connections. | Defaults (`fix-tcp-autotuning`); wired Ethernet / better Wi-Fi placement for gaming. |
| bcdedit `useplatformclock`, `disabledynamictick`, `tscsyncpolicy` | No reliable evidence of gains; often worse DPC latency. | Remove them (`fix-bcdedit`). |
| Core-parking "unparkers", custom "gaming" power plans | Placebo at best; harmful on X3D and hybrid Intel CPUs that rely on the OS scheduler. | Balanced + Best performance; chipset driver. |
| Ultimate Performance plan "for FPS" | No independent benchmark shows a gain over Balanced + Best performance; higher idle power; hides the slider. | Balanced + Best performance; OEM Performance mode on laptops. |
| Defrag an SSD / "SSD optimizer" tools | Pointless wear. Windows already does TRIM and the occasional by-design snapshot defrag. | `retrim` if needed. |
| Remove Store / Edge / WebView2 / wildcard debloat | Breaks Store, widgets, Teams, Office add-ins and many apps; some can't be reinstalled. | Exact-name removal of consumer apps (`remove-appx`). |
| Disable UAC / SmartScreen / Secure Boot / TPM | Security; anti-cheat (Valorant, CoD, FACEIT, Battlefield) and BitLocker depend on Secure Boot/TPM. | Nothing here costs performance worth that. |
| Driver updater apps (Driver Booster, etc.) | Install wrong or unsigned drivers; bundleware. | Windows Update, OEM tool, GPU/chipset vendor sites. |
| ReadyBoost on an SSD system | Does nothing useful with an SSD. | More RAM. |
| Disable HAGS / Game Mode "for FPS" | No consistent gain; HAGS is required for DLSS Frame Generation. | Leave on; A/B test only when troubleshooting a specific game. |
| Flush DNS / "network booster" for FPS | FPS isn't network-bound; ping depends on route, Wi-Fi quality and server. | Ethernet, router placement, QoS on the router. |

## macOS

| Request / practice | Why not | Offer instead |
|---|---|---|
| Disable SIP | No speedup; removes core malware protection; required by nothing a normal user needs. | Nothing; re-enable if off. |
| Disable Gatekeeper | Security regression. | Privacy & Security > Open Anyway for one app. |
| `sudo purge` / RAM cleaner apps | Flushes the file cache that macOS then rebuilds from disk, which is slower. | Memory-pressure check; quit real hogs. |
| Disable swap | Needs SIP off; turns memory pressure into app kills and freezes. | Fewer heavy apps; restart; more RAM next purchase. |
| `sudo rm -rf` system caches, `/Library/Caches`, `/System/...` | Breaks apps and updates; `/System` is a sealed read-only volume anyway. | Per-app user caches after quitting the app. |
| CleanMyMac/MacKeeper-style "health score" suites | Mostly delete regenerable caches and logs, add background agents, scare tactics. | This skill's transparent inventory + targeted cleanup. |
| Disable Spotlight entirely | Breaks Finder/Mail/Photos/Messages search and app launching. | Search Privacy exclusions. |
| Repair permissions | Gone since El Capitan (SIP protects system files). | `diskutil verifyVolume /` / First Aid. |
| Kill kernel_task / WindowServer | kernel_task is thermal protection; killing WindowServer logs you out. | Fix heat or load; reduce windows/displays. |
| Reset NVRAM/SMC on Apple silicon | Not applicable on AS (Apple). | Full shutdown, wait 30 s. |
| Run periodic maintenance scripts | Removed in macOS 15.0; not needed. | Nothing. |
| Third-party antivirus "for speed" | XProtect is built in; AV adds overhead. | Keep "Install Security Responses" on. |
| Change `hibernatemode` / `standby` on AS | Negligible gain, risk of sleep bugs. | Leave defaults. |
| Persistent `iogpu.wired_limit_mb` in `/etc/sysctl.conf` | Wired memory can't be reclaimed: freezes/panics persist across reboots. | Temporary `llm-gpu-memory`, smaller quant, KV-cache quantization. |

## Both

- **"Make it 2× faster" promises**: never. Quote measured or typical effects only.
- **Overclocking/undervolting by script**: hardware- and sample-specific, needs stability testing. Advise only, with links to model-specific guides found in research, and only for users who ask.
- **Downloading random "optimizer" scripts from forums/GitHub and running them**: read what it does first; most bundle the myths above.
