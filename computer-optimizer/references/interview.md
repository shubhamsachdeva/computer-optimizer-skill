# Interview guide

The goal of the interview is to learn enough to choose the *right* changes. It is not a
questionnaire to get through. Ask one round, infer the rest from the diagnostic, and ask a
follow-up only when an answer changes the plan.

## Core round (from SKILL.md)

Present as multiple choice with short descriptions. Example wording for a structured question tool:

**Q1. What should this machine be best at? (choose up to 3)**
- Gaming: higher/steadier FPS, less stutter, lower input lag
- Creative work: video editing, photo, 3D, music production
- Coding & dev tools: builds, Docker, WSL, IDEs, many terminals
- Office, browsing & meetings: lots of tabs, Teams/Zoom, documents
- Battery life & quiet: longer unplugged time, cooler, quieter fans
- Local AI models: Ollama, LM Studio, Stable Diffusion
- Free up storage: reclaim disk space safely
- General snappiness: "it just feels slow"

**Q2. What's bugging you most right now?**
- Slow boot / slow to sign in
- Apps slow to open or switch between
- Lag with many tabs or apps open
- Game stutter or low FPS
- Hot, loud fans, or throttling
- Disk almost full
- Battery drains fast
- Nothing specific, just tune it up

**Q3. How bold should I be?**
- Safe: only reversible changes, no security trade-offs
- Balanced (recommended): reversible changes plus a few well-understood trade-offs, each explained first
- Aggressive: also security/convenience trade-offs (e.g. Memory Integrity off for games), each confirmed individually

**Q4. Anything I must not touch?** (free text, with examples)
- Sync apps (OneDrive / iCloud / Dropbox / Google Drive)
- Xbox app / Game Pass, Steam, Epic, Battle.net
- Work apps (Teams, Outlook, VPN, security agent)
- "This is a work or school computer"

## Optional follow-ups (only when relevant)

| Trigger | Ask |
|---|---|
| Gaming | Which 1–3 games matter most? Do you use the Xbox app / Game Pass? Monitor refresh rate if known? Any anti-cheat games (Valorant, CoD, Fortnite, FACEIT)? |
| Creative | Which apps (Premiere, Resolve, After Effects, Blender, Lightroom, Logic, Final Cut)? Where do project/cache files live? Any external SSD? |
| Dev | Docker / WSL2 / Android emulator / Xcode? Which package managers? Where are repos stored? |
| Local AI | Which runner (Ollama, LM Studio, llama.cpp, ComfyUI)? Model sizes you want to run? |
| Battery | Mostly plugged in, or mostly mobile? |
| Storage | Is there an external drive or cloud storage to move things to? Anything in Downloads you know you want to keep? |
| "Slow" with no detail | When is it slow: right after boot, after hours of use, or always? |
| Laptop plugged in | Does the laptop have a vendor control app (Lenovo Vantage/Legion Space, Armoury Crate, Dell Optimizer, HP Omen Gaming Hub, MSI Center)? Those control power modes, the MUX switch and fan curves. |

## Mapping goals to emphasis

Use this to decide what goes into "Recommended for your goals". The playbooks have the details.

| Goal | Emphasis (Windows) | Emphasis (macOS) |
|---|---|---|
| Gaming | Refresh rate/VRR, GPU driver, XMP/EXPO + dual-channel, ReBAR, Game Mode, HAGS (RTX 40/50), windowed optimizations, overlay cleanup, plugged-in power mode, MUX/dGPU mode, optional VBS trade-off | Full-screen Game Mode, native vs CrossOver vs Rosetta, High Power Mode where supported, quit Electron/browsers (unified memory), Metal HUD to measure |
| Creative | Studio driver, cache/scratch on fastest SSD with 20%+ free, sleep disabled during renders, RAM sizing, targeted Defender exclusions for media caches only if measured | App cache cleanup (FCP generated files, Premiere media cache), scratch disks on external SSD, Spotlight exclusions for media drives, High Power Mode for exports |
| Dev | Dev Drive (not blanket Defender exclusions), WSL `.wslconfig` limits, Docker prune, package-cache relocation, indexing exclusions, long paths | Native arm64 toolchain and Homebrew, Docker resource limits/prune, Xcode DerivedData/simulators, Spotlight + Time Machine exclusions for build output |
| Office / browsing | Startup apps, browser Memory Saver/Sleeping tabs, Edge Startup Boost off, Teams/OneDrive behaviour, Storage Sense | Login items, Safari over Chrome on battery, Chrome Memory Saver, Electron app hygiene |
| Battery & quiet | Best power efficiency on battery, Energy Saver, dynamic/60 Hz on battery, iGPU preference for apps, MUX to hybrid, battery report | Low Power Mode on battery, Charge Limit (Tahoe 26.4+), Power Nap off on battery, energy hogs, battery health |
| Local AI | VRAM fit (`nvidia-smi`, `ollama ps`), KV-cache quantization, model folder off C:, sysmem fallback policy, quit GPU-heavy apps | Unified-memory fit, MLX backend, KV-cache quantization, `iogpu.wired_limit_mb` only as risky last resort |
| Free storage | Biggest-first: Windows.old, update caches, hibernation file, temp, dev/AI caches, Downloads review (user decides), move game/model libraries | Snapshots, AI models, Docker, Xcode, iOS backups, Downloads/large files (user decides), caches |
| General snappiness | Undo harmful tweaks, startup/background trim, free space, updates/drivers, power mode, visual effects on weak GPUs, malware check, HDD→SSD / RAM advice | Login/background items, free space, updates, Reduce Transparency/Motion on older Macs, Rosetta apps, adware check |

## Boldness levels

- **Safe**: only Fixes + Quick wins + goal items rated Risk: Safe. No security changes, no
  policies, no permanent deletions except temp/regenerable caches.
- **Balanced**: Safe plus Moderate items with a clear benefit for the stated goals (e.g. hibernation
  file reduced, removing specific preinstalled apps, shader cache clear when stutter is the
  complaint). Security trade-offs are mentioned as an option, not included by default.
- **Aggressive**: Balanced plus opt-in trade-offs, each confirmed on its own: Memory
  Integrity/VBS off for gaming, hibernation off on desktops, `/ResetBase`, raising Apple GPU
  wired memory for LLMs. Even here, nothing from `myths.md` is ever done.
